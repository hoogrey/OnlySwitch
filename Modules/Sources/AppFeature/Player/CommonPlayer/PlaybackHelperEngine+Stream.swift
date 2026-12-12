import AudioVisualizer
import AVFoundation
import Extensions
import Foundation
import os
import RadioBrowser

extension PlaybackHelperEngine {
    func startStream(url: URL) {
        let generation = streamGeneration
        stallTracker = StreamStallTracker()
        emit(.init(isBuffering: true, radioPhase: .connecting, phase: .connecting))
        streamTask = Task { [weak self] in
            await self?.runStream(url: url, generation: generation)
        }
    }

    private func runStream(url: URL, generation: Int) async {
        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .spectral
        item.allowedAudioSpatializationFormats = .monoStereoAndMultichannel
        let metadata = AVPlayerItemMetadataOutput(identifiers: nil)
        metadata.setDelegate(self, queue: .main)
        item.add(metadata)

        var supportsMixedOutput = false
        if #available(macOS 27, *) { supportsMixedOutput = true }
        var audioTrack: AVAssetTrack?
        var trackLoadTimedOut = false
        if !supportsMixedOutput {
            let loaded = await Self.loadFirstAudioTrack(of: asset, timeout: .seconds(3))
            audioTrack = loaded.track?.value
            trackLoadTimedOut = loaded.timedOut
        }
        guard !Task.isCancelled, generation == streamGeneration, desiredPlaybackActive else { return }

        let reader = RadioStreamMetadataReader { [weak self] event in
            guard let self, generation == self.streamGeneration, self.desiredPlaybackActive else { return }
            self.emit(event)
        }
        metadataReader = reader
        assetMetadataTask = Task { [weak reader] in
            guard let common = try? await asset.load(.commonMetadata), !Task.isCancelled else { return }
            reader?.read(common, timed: false)
        }

        let plan = SpectrumTapPlan.decide(audioTrackCount: audioTrack == nil ? 0 : 1,
                                         timedOut: trackLoadTimedOut, supportsMixedOutput: supportsMixedOutput)
        var analysisAvailable = false
        if plan != .unavailable {
            let tap = PlaybackSpectrumTap { [weak self] frame in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.emitSpectrum(frame, generation: generation) }
                }
            }
            let mix = plan == .mixedOutput ? tap.makeMixedAudioMix() : audioTrack.flatMap { tap.makeAudioMix(for: $0) }
            if let mix {
                item.audioMix = mix
                spectrumTap = tap
                tap.setEnabled(analysisDemand)
                analysisAvailable = true
            } else {
                tap.invalidate()
            }
        }
        emit(.init(analysisAvailable: analysisAvailable))

        observe(item, generation: generation)
        player.volume = volume
        player.replaceCurrentItem(with: item)
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 5, preferredTimescale: 600),
                                                       queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateTiming(generation: generation)
                self?.updateAudioInfo(generation: generation)
            }
        }
        player.play()
    }

    private func emitSpectrum(_ frame: SpectrumFrame, generation: Int) {
        guard generation == streamGeneration, desiredPlaybackActive else { return }
        emit(.init(spectrum: frame))
    }

    // MARK: - Observation

    private func observe(_ item: AVPlayerItem, generation: Int) {
        streamObservations.append(item.observe(\.status, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.itemStatusChanged(generation: generation) }
            }
        })
        streamObservations.append(player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.timeControlChanged(generation: generation) }
            }
        })
        let center = NotificationCenter.default
        let events: [(Notification.Name, PlaybackHelperEvent.Phase)] = [
            (AVPlayerItem.playbackStalledNotification, .stalled),
            (AVPlayerItem.didPlayToEndTimeNotification, .ended),
            (AVPlayerItem.failedToPlayToEndTimeNotification, .failed)
        ]
        for (name, phase) in events {
            streamNotifications.append(center.addObserver(forName: name, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.report(phase, generation: generation) }
            })
        }
    }

    private func itemStatusChanged(generation: Int) {
        guard generation == streamGeneration, desiredPlaybackActive,
              let item = player.currentItem, item.status == .failed else { return }
        if let error = item.error {
            Logger.player.error("helper stream failed: \(error.localizedDescription)")
        }
        report(.failed, generation: generation)
    }

    private func timeControlChanged(generation: Int) {
        guard generation == streamGeneration, desiredPlaybackActive else { return }
        switch player.timeControlStatus {
        case .waitingToPlayAtSpecifiedRate:
            report(stallTracker.waitingPhase, generation: generation)
        case .playing:
            stallTracker.didPlay()
            report(.playing, generation: generation)
            updateAudioInfo(generation: generation)
        default: break
        }
        updateTiming(generation: generation)
    }

    /// Emits the v2 phase together with the v1 fields so an older host still follows along.
    private func report(_ phase: PlaybackHelperEvent.Phase, generation: Int) {
        guard generation == streamGeneration, desiredPlaybackActive else { return }
        var event = PlaybackHelperEvent(phase: phase)
        switch phase {
        case .connecting, .buffering, .stalled: event.isBuffering = true
        case .playing, .ended: event.isBuffering = false
        case .failed:
            event.isBuffering = false
            event.hasFailed = true
        }
        switch phase {
        case .connecting: event.radioPhase = .connecting
        case .buffering: event.radioPhase = .buffering
        case .playing: event.radioPhase = .playing
        case .stalled: event.radioPhase = .interrupted
        case .failed, .ended: break // The host decides whether retry succeeds or fails.
        }
        if phase == .failed, let error = player.currentItem?.error as NSError? {
            event.failureReason = "\(error.domain) \(error.code)"
        }
        emit(event)
    }

    func teardownStream() {
        metadataReader?.invalidate()
        metadataReader = nil
        assetMetadataTask?.cancel()
        assetMetadataTask = nil
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        lastTiming = nil
        audioFormatTask?.cancel()
        audioFormatTask = nil
        audioInfoTrack = nil
        audioFormat = nil
        lastAudioInfo = nil
        stallTracker = StreamStallTracker()
        streamObservations.removeAll()
        for token in streamNotifications { NotificationCenter.default.removeObserver(token) }
        streamNotifications.removeAll()
        spectrumTap?.invalidate()
        spectrumTap = nil
        lastTrackInfo = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    // MARK: - Metadata

    func metadataOutput(_ output: AVPlayerItemMetadataOutput,
                        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
                        from track: AVPlayerItemTrack?) {
        guard desiredPlaybackActive,
              player.currentItem?.outputs.contains(where: { $0 === output }) == true else { return }
        for group in groups { metadataReader?.read(group.items, timed: true) }
    }

    private func updateTiming(generation: Int) {
        guard generation == streamGeneration, desiredPlaybackActive, let item = player.currentItem else { return }
        var timing = RadioPlaybackTiming(isPlaying: player.timeControlStatus == .playing)
        let playbackType = item.accessLog()?.events.last?.playbackType?.uppercased()
        let isFiniteMedia = playbackType == "VOD" || playbackType == "FILE"
        let ext = (item.asset as? AVURLAsset)?.url.pathExtension.lowercased() ?? ""
        let directAudio = ["mp3", "aac", "m4a", "wav", "aif", "aiff", "flac"].contains(ext)
            && playbackType != "LIVE" && item.currentDate() == nil
        let duration = item.duration.seconds
        let elapsed = item.currentTime().seconds
        if (isFiniteMedia || directAudio), duration.isFinite, duration > 0,
           elapsed.isFinite, (0...duration).contains(elapsed) {
            timing.duration = duration
            timing.elapsed = elapsed
        }
        guard timing != lastTiming else { return }
        lastTiming = timing
        emit(.init(timing: timing))
    }

    // MARK: - Actual audio information

    private func updateAudioInfo(generation: Int) {
        guard generation == streamGeneration, desiredPlaybackActive, let item = player.currentItem,
              player.timeControlStatus == .playing else { return }
        // Multiple enabled tracks do not identify a single format reliably.
        let tracks = item.tracks.filter { $0.isEnabled && $0.assetTrack?.mediaType == .audio }
        let track = tracks.count == 1 ? tracks.first : nil
        if audioInfoTrack !== track {
            audioFormatTask?.cancel()
            audioFormatTask = nil
            audioInfoTrack = track
            audioFormat = nil
        }
        if audioFormatTask == nil, let track, let assetTrack = track.assetTrack {
            audioFormatTask = Task { [weak self, weak track] in
                let descriptions = try? await assetTrack.load(.formatDescriptions)
                guard !Task.isCancelled, let self, let track, generation == self.streamGeneration,
                      self.desiredPlaybackActive, self.player.currentItem === item,
                      self.audioInfoTrack === track, track.isEnabled else { return }
                self.audioFormatTask = nil
                let formats = Set((descriptions ?? []).map { CMFormatDescriptionGetMediaSubType($0) })
                self.audioFormat = formats.count == 1 ? formats.first.flatMap(RadioAudioInfo.formatName) : nil
                self.publishAudioInfo(for: item)
            }
        }
        publishAudioInfo(for: item)
    }

    private func publishAudioInfo(for item: AVPlayerItem) {
        let info = RadioAudioInfo(
            bitrateKbps: RadioAudioInfo.bitrateKbps(averageAudioBitrate: item.accessLog()?.events.last?.averageAudioBitrate),
            format: audioFormat
        )
        guard info != lastAudioInfo else { return }
        lastAudioInfo = info
        emit(.init(audioInfo: info))
    }

    // MARK: - Track loading

    /// `AVAssetTrack` crosses isolation once, immediately consumed by the engine on the main actor.
    struct LoadedTrack: @unchecked Sendable { let value: AVAssetTrack }

    /// Races `loadTracks` against `timeout`. A task group is deliberately not used: `loadTracks` is not
    /// cancellation-aware, and a group would wait for it on scope exit, defeating the timeout.
    nonisolated static func loadFirstAudioTrack(of asset: AVURLAsset, timeout: Duration)
        async -> (track: LoadedTrack?, timedOut: Bool) {
        await withCheckedContinuation { continuation in
            let pending = OSAllocatedUnfairLock<CheckedContinuation<(track: LoadedTrack?, timedOut: Bool), Never>?>(
                initialState: continuation)
            let finish: @Sendable ((track: LoadedTrack?, timedOut: Bool)) -> Void = { result in
                pending.withLock { state -> CheckedContinuation<(track: LoadedTrack?, timedOut: Bool), Never>? in
                    defer { state = nil }
                    return state
                }?.resume(returning: result)
            }
            let loader = Task {
                let tracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
                finish((tracks.first.map(LoadedTrack.init), false))
            }
            Task {
                try? await Task.sleep(for: timeout)
                if !Task.isCancelled { finish((nil, true)) }
                loader.cancel()
            }
        }
    }
}

/// Only a wait after actual playback represents a stalled stream, not initial connection.
struct StreamStallTracker {
    private(set) var hasPlayed = false
    mutating func didPlay() { hasPlayed = true }
    var waitingPhase: PlaybackHelperEvent.Phase { hasPlayed ? .stalled : .buffering }
}
