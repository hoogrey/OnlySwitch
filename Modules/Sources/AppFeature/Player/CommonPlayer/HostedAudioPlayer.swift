import AppKit
import AVFoundation
import Foundation
import Extensions
import OSLog
import Darwin
import MediaPlayer
import RadioBrowser
import Switches

/// Legacy AudioPlayer callers are main-thread UI code. Playback itself lives in a child
/// process so the mixer can tap it without capturing the main app's processed replay.
@MainActor
final class HostedAudioPlayer: NSObject, @preconcurrency AudioPlayer {
    nonisolated static let helperArgument = "--onlyswitch-audio-helper"
    weak var currentPlayerItem: CommonPlayerItem?
    var bufferring = false
    private var process: Process?
    private var commandInput: PlaybackHelperCommandWriter?
    private(set) var helperGeneration: UUID?
    private var isVisible = false
    lazy var radioReconnect = makeRadioReconnect()
    var playbackID: UUID?
    var radioSession: RadioPlaybackSession?
    private var mediaSession = PlayerMediaSession()
    private var musicPolicy = RadioMusicControlPolicy()
    private var musicMonitor: Task<Void, Never>?
    private var radioAudioActive = false
    private var pendingRadioUserIntent = false
    var radioPresentation = RadioNowPlayingPresenter()
    private var playbackHooks: HostedPlaybackHooks?
    private var mediaSessionHooks: MediaSessionHooks?
    private let radioNotifications = RadioNotificationCoordinator()
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []
    nonisolated(unsafe) private var wakeObserver: NSObjectProtocol?

    var helperProcessIdentifier: pid_t? {
        guard let process, process.isRunning else { return nil }
        return process.processIdentifier
    }

    func ownsHelperProcess(_ pid: pid_t) -> Bool { helperProcessIdentifier == pid }

    /// MediaPlayer may invoke handlers off the main thread. Only user intent crosses that boundary.
    func configureRemoteCommands() {
        guard let item = availableRemotePlayerItem else { return }
        if item.type == .Radio {
            radioPresentation.resume()
            MPNowPlayingInfoCenter.default().playbackState = item.isPlaying ? .playing : .paused
        } else {
            setupNowPlaying()
            MPNowPlayingInfoCenter.default().playbackState = .paused
        }
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.setRemotePlaying(true) }
            return .success
        }
        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.setRemotePlaying(false) }
            return .success
        }
        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let item = self.availableRemotePlayerItem else { return }
                self.setRemotePlaying(!item.isPlaying)
            }
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.changeRemoteTrack(next: true) }
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.changeRemoteTrack(next: false) }
            return .success
        }
    }

    func synchronizeMediaSession() {
        let target = PlayerMediaSession.target(
            itemType: currentPlayerItem?.type,
            backgroundEnabled: backgroundMediaSessionEnabled,
            radioEnabled: mediaSessionHooks?.isRadioEnabled() ?? PlayerAvailabilityPreferences().isEnabled(.Radio),
            radioActive: radioAudioActive,
            radioControlsAllowed: musicPolicy.allowsRadioControls
        )
        guard let change = mediaSession.transition(to: target) else { return }
        if change.previous != nil {
            if change.previous == .radio {
                Logger.player.info("Radio yielded system media controls")
                radioPresentation.suspend()
            }
            if let mediaSessionHooks { mediaSessionHooks.clear() } else { clearCommandCenter() }
        }
        if change.current != nil {
            if change.current == .radio { Logger.player.info("Radio acquired system media controls") }
            if let mediaSessionHooks { mediaSessionHooks.configure() } else { configureRemoteCommands() }
        }
    }

    func noteRadioUserIntent() {
        pendingRadioUserIntent = true
    }

    private func startMusicMonitor(explicit: Bool) {
        musicMonitor?.cancel()
        let generation = musicPolicy.startRadio(explicit: explicit)
        synchronizeMediaSession()
        if let startMonitor = playbackHooks?.startMusicMonitor {
            startMonitor { [weak self] observation in
                self?.musicPolicy.observe(observation, generation: generation)
                self?.synchronizeMediaSession()
            }
            return
        }
        musicMonitor = Task { @MainActor [weak self] in
            var allowPrompt = explicit
            var lastResult: MusicPlaybackProbeResult?
            var hasObservedPID = false
            var lastPID: pid_t?
            while !Task.isCancelled {
                let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
                    .first?.processIdentifier
                let result: MusicPlaybackProbeResult
                if let pid {
                    let prompt = allowPrompt
                    result = await Task.detached(priority: .utility) {
                        MusicPlaybackProbe.read(processID: pid, allowPrompt: prompt)
                    }.value
                } else {
                    result = .init(observation: .stopped, errorCode: nil)
                }
                if pid != nil { allowPrompt = false }
                guard !Task.isCancelled, self?.radioAudioActive == true else { return }
                // If Music changed processes during the query, discard the stale reply.
                let currentPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
                    .first?.processIdentifier
                let currentResult = currentPID == pid ? result : .init(observation: .unknown, errorCode: nil)
                if currentResult != lastResult {
                    Logger.player.info("Music playback state: \(String(describing: currentResult.observation), privacy: .public); error code: \(currentResult.errorCode.map(String.init) ?? "none", privacy: .public)")
                    lastResult = currentResult
                }
                if hasObservedPID && currentPID != lastPID {
                    self?.musicPolicy.observe(.unknown, generation: generation)
                }
                hasObservedPID = true
                lastPID = currentPID
                self?.musicPolicy.observe(currentResult.observation, generation: generation)
                self?.synchronizeMediaSession()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func endRadioMediaSession() {
        radioAudioActive = false
        musicPolicy.stopRadio()
        musicMonitor?.cancel()
        musicMonitor = nil
        radioPresentation.invalidate()
        synchronizeMediaSession()
    }

    private var backgroundMediaSessionEnabled: Bool {
        mediaSessionHooks?.isEnabled() ?? PlayerAvailabilityPreferences().isEnabled(.BackNoises)
    }

    private var availableRemotePlayerItem: CommonPlayerItem? {
        guard let item = currentPlayerItem else { return nil }
        switch (item.type, mediaSession.current) {
        case (.BackNoises, .background) where backgroundMediaSessionEnabled: return item
        case (.Radio, .radio) where radioAudioActive && musicPolicy.allowsRadioControls: return item
        default: return nil
        }
    }

    func setRemotePlaying(_ playing: Bool) {
        guard let item = availableRemotePlayerItem else { return }
        if !playing, let radio = item as? RadioPlayerItemViewModel {
            radio.pauseFromUser()
        } else {
            item.isPlaying = playing
        }
        if mediaSessionHooks == nil, availableRemotePlayerItem === item {
            MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused
        }
        NotificationCenter.default.post(name: .refreshSingleSwitchStatus,
                                        object: item.type == .Radio ? SwitchType.radioStation : .backNoises)
    }

    func changeRemoteTrack(next: Bool) {
        guard let item = availableRemotePlayerItem else { return }
        if next { item.nextTrack() } else { item.previousTrack() }
        if item.type == .Radio { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyTitle] = item.title
        MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyAlbumTitle] = nil
    }

    func isHelperRunning(pid: pid_t, sessionID: UUID) -> Bool {
        helperGeneration == sessionID && ownsHelperProcess(pid)
    }

    override init() {
        super.init()
        isVisible = RadioSpectrumHub.shared.hasDemand
        let center = NotificationCenter.default
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let id = self.playbackID, self.currentPlayerItem?.type == .Radio,
                      self.currentPlayerItem?.isPlaying == true else { return }
                self.radioReconnect.systemDidWake(id: id)
            }
        }
        observers.append(center.addObserver(forName: .volumeChange, object: nil, queue: .main) { [weak self] note in
            guard let volume = note.userInfo?["newValue"] as? Float else { return }
            DispatchQueue.main.async { [weak self] in self?.send(.init(action: .volume, volume: volume)) }
        })
    }

    func synchronizeRadioPresentation() {
        if mediaSession.current == .radio { radioPresentation.resume() }
    }

    func setSpectrumDemand(_ enabled: Bool) {
        isVisible = enabled
        send(.init(action: .visible, isVisible: enabled))
    }

    convenience init(mediaSessionHooks: MediaSessionHooks, playbackHooks: HostedPlaybackHooks? = nil,
                     presenter: RadioNowPlayingPresenter? = nil) {
        self.init()
        self.mediaSessionHooks = mediaSessionHooks
        self.playbackHooks = playbackHooks
        if let presenter { radioPresentation = presenter }
    }

    func play(stream item: CommonPlayerItem) {
        let radio = item as? RadioPlayerItemViewModel
        let explicitRadioStart = item.type == .Radio && pendingRadioUserIntent
        let continuingRadio = item.type == .Radio && currentPlayerItem === item
            && radioAudioActive && (musicMonitor != nil || playbackHooks != nil) && !explicitRadioStart
        pendingRadioUserIntent = false
        let url = item.url
        let validURL = url.flatMap { url in
            url.absoluteString.utf8.count <= 8_192
                && ["http", "https", "file"].contains(url.scheme?.lowercased() ?? "") ? url : nil
        }
        if radio == nil, validURL == nil { item.isPlaying = false; return }
        if let previous = currentPlayerItem, previous !== item {
            previous.isPlaying = false
            previous.trackInfo = ""
        }
        if item.type != .Radio { endRadioMediaSession() }
        currentPlayerItem = item
        synchronizeMediaSession()
        let playbackID = UUID()
        radioReconnect.cancel()
        self.playbackID = playbackID
        if radio != nil { radioReconnect.start(playbackID) }
        radioSession = radio.map {
            .init(id: playbackID, stationID: $0.id, streamURL: $0.streamUrl, phase: .connecting)
        }
        guard let url = validURL, playbackHooks?.startHelper() ?? startHelper() else {
            if radio != nil { endRadioPlayback(at: .failed) } else { item.isPlaying = false }
            return
        }
        if let radio {
            radioNotifications.playbackStarted(
                identity: .init(id: radio.id, streamURL: radio.streamUrl),
                title: radio.title, enabled: Preferences.shared.allNotificationChangingStation
            )
        }
        bufferring = item.type == .Radio
        send(.init(action: .play, url: url.absoluteString, isNoise: item.type == .BackNoises,
                   volume: Preferences.shared.volume, usesWaveform: Preferences.shared.soundWaveEffectDisplay,
                   playbackID: playbackID))
        send(.init(action: .visible, isVisible: isVisible))
        if item.type == .Radio {
            radioPresentation.start(id: playbackID, station: item.title,
                                    icon: (item as? RadioPlayerItemViewModel)?.model.artworkURL,
                                    publishing: continuingRadio && mediaSession.current == .radio, playing: true)
            radioAudioActive = true
            if !continuingRadio { startMusicMonitor(explicit: explicitRadioStart) }
        } else if availableRemotePlayerItem != nil {
            setupNowPlaying()
        }
        NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: nil)
        if let generation = helperGeneration {
            for delay in [0.3, 1.0, 2.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, self.helperGeneration == generation,
                          self.currentPlayerItem?.isPlaying == true else { return }
                    NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: nil)
                }
            }
        }
    }

    func updatePausedRadioStation(_ item: RadioPlayerItemViewModel) {
        guard currentPlayerItem === item, radioAudioActive, !item.isPlaying else { return }
        radioPresentation.start(id: UUID(), station: item.title, icon: item.model.artworkURL,
                                publishing: mediaSession.current == .radio, playing: false)
    }

    func pause() {
        markRadioPaused()
        guard currentPlayerItem?.type == .Radio, radioAudioActive else {
            halt(.pause)
            return
        }
        // Reject any late ready/timing events from the paused playback generation.
        radioReconnect.cancel()
        playbackID = nil
        send(.init(action: .pause))
        bufferring = false
        radioPresentation.setPlaying(false)
        if mediaSession.current == .radio {
            if let mediaSessionHooks { mediaSessionHooks.pause() }
            else { pauseCommandCenter() }
        }
        NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: nil)
    }

    func stop() {
        markRadioPaused()
        halt(.stop)
    }

    private func markRadioPaused() {
        guard let radio = currentPlayerItem as? RadioPlayerItemViewModel,
              radioSession?.matches(radio.model) == true else { return }
        radioSession?.phase = .paused
    }

    func endRadioPlayback(at phase: RadioPlaybackPhase) {
        radioSession?.phase = phase
        (currentPlayerItem as? RadioPlayerItemViewModel)?.clearPlaybackIntent()
        halt(.stop)
        NotificationCenter.default.post(name: .refreshSingleSwitchStatus, object: SwitchType.radioStation)
    }

    private func halt(_ action: PlaybackHelperCommand.Action) {
        radioReconnect.cancel()
        playbackID = nil
        endRadioMediaSession()
        send(.init(action: action))
        bufferring = false
        if availableRemotePlayerItem != nil {
            if let mediaSessionHooks { mediaSessionHooks.pause() }
            else { pauseCommandCenter() }
        }
        NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: nil)
    }

    func startHelper() -> Bool {
        if process?.isRunning == true { return true }
        guard let executable = Bundle.main.executableURL else { return false }
        let child = Process()
        let input = Pipe()
        let output = Pipe()
        child.executableURL = executable
        child.arguments = [Self.helperArgument]
        child.environment = ProcessInfo.processInfo.environment.filter { key, _ in
            !key.hasPrefix("XCTest") && !key.hasPrefix("XCInject") && key != "DYLD_INSERT_LIBRARIES"
        }
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        let generation = UUID()
        child.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.helperGeneration == generation else { return }
                self.commandInput?.close()
                self.commandInput = nil
                self.process = nil
                self.helperGeneration = nil
                if let active = PlayerManager.shared.player as? HostedAudioPlayer, active === self,
                   let id = self.playbackID, self.currentPlayerItem?.isPlaying == true,
                   self.currentPlayerItem?.type == .Radio {
                    self.radioReconnect.helperTerminated(id: id)
                    return
                }
                if let active = PlayerManager.shared.player as? HostedAudioPlayer, active === self,
                   self.playbackID != nil, self.currentPlayerItem?.isPlaying == true {
                    if self.currentPlayerItem?.type == .Radio {
                        let phase: RadioPlaybackPhase
                        switch self.radioSession?.phase {
                        case .reconnecting, .waitingToRetry, .recoveryFailed: phase = .recoveryFailed
                        case .playing, .recovered, .interrupted: phase = .interrupted
                        default: phase = .failed
                        }
                        self.endRadioPlayback(at: phase)
                    } else {
                        self.currentPlayerItem?.isPlaying = false
                    }
                }
                self.playbackID = nil
                self.endRadioMediaSession()
                self.bufferring = false
                NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: nil)
            }
        }
        do { try child.run() } catch { return false }
        process = child
        helperGeneration = generation
        guard let writer = PlaybackHelperCommandWriter(handle: input.fileHandleForWriting, onFailure: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.helperGeneration == generation else { return }
                self.process?.terminate()
            }
        }) else { child.terminate(); return false }
        commandInput = writer
        // The parent must not retain the child ends: closing our input is the helper's EOF signal.
        try? input.fileHandleForReading.close()
        try? output.fileHandleForWriting.close()
        Self.readLines(output.fileHandleForReading, onLine: { [weak self] data in
            guard let event = try? JSONDecoder().decode(PlaybackHelperEvent.self, from: data) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.helperGeneration == generation else { return }
                guard let eventID = event.playbackID else {
                    if event.isReady == true {
                        NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: nil)
                    }
                    return
                }
                guard eventID == self.playbackID else { return }
                self.radioPresentation.receive(event)
                if let phase = event.phase, self.currentPlayerItem?.type == .Radio {
                    self.radioReconnect.receive(phase, id: eventID)
                }
                let phaseChanged = self.updateRadioSession(from: event)
                if let info = event.trackInfo {
                    self.currentPlayerItem?.trackInfo = info
                }
                if let spectrum = event.spectrum { RadioSpectrumHub.shared.publish(spectrum) }
                let bufferingChanged = event.isBuffering.map { $0 != self.bufferring } ?? false
                if let buffering = event.isBuffering { self.bufferring = buffering }
                if event.hasFailed == true, self.currentPlayerItem?.type != .Radio {
                    self.currentPlayerItem?.isPlaying = false
                } else if phaseChanged || bufferingChanged || event.isReady == true {
                    NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: nil)
                }
            }
        }, onEnd: { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.helperGeneration == generation, self.process?.isRunning == true else { return }
                self.process?.terminate()
            }
        })
        NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: nil)
        return true
    }

    func send(_ command: PlaybackHelperCommand) {
        if let playbackHooks { playbackHooks.send(command) }
        else { commandInput?.send(command) }
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        musicMonitor?.cancel()
        commandInput?.close()
        if process?.isRunning == true { process?.terminate() }
    }

}
