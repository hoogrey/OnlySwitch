import Foundation
import MediaPlayer
import Testing
@testable import AppFeature

struct PlayerMediaSessionTests {
    @Test func explicitRadioCanTakePausedMusicButDoesNotReclaimAfterMusicPlays() {
        var policy = RadioMusicControlPolicy()
        let initial = policy.startRadio(explicit: true)
        policy.observe(.paused, generation: initial)
        #expect(policy.allowsRadioControls)
        policy.observe(.playing, generation: initial)
        #expect(!policy.allowsRadioControls)
        policy.observe(.paused, generation: initial)
        #expect(!policy.allowsRadioControls)
        let resumed = policy.startRadio(explicit: true)
        policy.observe(.paused, generation: resumed)
        #expect(policy.allowsRadioControls)
    }

    @Test func automaticRestartsCannotOverrideMusicAndStaleQueriesCannotRestore() {
        var policy = RadioMusicControlPolicy()
        let first = policy.startRadio(explicit: true)
        policy.observe(.playing, generation: first)
        policy.stopRadio()
        let automatic = policy.startRadio(explicit: false)
        policy.observe(.paused, generation: automatic)
        #expect(!policy.allowsRadioControls)
        policy.observe(.stopped, generation: first)
        #expect(!policy.allowsRadioControls)
        policy.observe(.unknown, generation: automatic)
        #expect(!policy.allowsRadioControls)
        policy.observe(.stopped, generation: automatic)
        #expect(policy.allowsRadioControls)
    }

    @Test func unknownClearsPermissionEvenIfMusicLaterAppearsPaused() {
        var policy = RadioMusicControlPolicy()
        let generation = policy.startRadio(explicit: true)
        policy.observe(.stopped, generation: generation)
        #expect(policy.allowsRadioControls)
        policy.observe(.unknown, generation: generation)
        policy.observe(.paused, generation: generation)
        #expect(!policy.allowsRadioControls)
    }

    @Test func stopDiscardsPriorPermissionToDisplacePausedMusic() {
        var policy = RadioMusicControlPolicy()
        let explicit = policy.startRadio(explicit: true)
        policy.observe(.paused, generation: explicit)
        #expect(policy.allowsRadioControls)
        policy.stopRadio()
        let automatic = policy.startRadio(explicit: false)
        policy.observe(.paused, generation: automatic)
        #expect(!policy.allowsRadioControls)
    }

    @Test func backgroundSessionIgnoresRadioAndMusicPolicy() {
        #expect(PlayerMediaSession.target(itemType: .BackNoises, backgroundEnabled: true,
            radioEnabled: true, radioActive: false, radioControlsAllowed: false) == .background)
        #expect(PlayerMediaSession.target(itemType: .Radio, backgroundEnabled: true,
            radioEnabled: true, radioActive: false, radioControlsAllowed: true) == nil)
    }

    @Test func sourceChangesClearThePreviousSession() {
        var session = PlayerMediaSession()
        #expect(session.transition(to: .background)?.current == .background)
        #expect(session.transition(to: .background) == nil)
        let yielded = session.transition(to: nil)
        #expect(yielded?.previous == .background)
        #expect(yielded?.current == nil)
        let radio = session.transition(to: .radio)
        #expect(radio?.previous == nil)
        #expect(radio?.current == .radio)
    }
}

@MainActor
struct HostedAudioPlayerMediaSessionTests {
    @Test func remoteStationChangesKeepSessionUntilMusicStartsPlaying() throws {
        var sessionActions: [String] = []
        var commands: [PlaybackHelperCommand.Action] = []
        var titles: [String] = []
        var musicObserver: ((MusicPlaybackObservation) -> Void)?
        var monitorStarts = 0
        let presenter = RadioNowPlayingPresenter(publishInfo: { info in
            if let title = info[MPMediaItemPropertyTitle] as? String { titles.append(title) }
        })
        let player = HostedAudioPlayer(
            mediaSessionHooks: .init(isEnabled: { true }, configure: {
                sessionActions.append("configure")
                presenter.resume()
            }, clear: { sessionActions.append("clear") }, pause: {}),
            playbackHooks: .init(startHelper: { true }, send: { commands.append($0.action) },
                                 startMusicMonitor: { observer in monitorStarts += 1; musicObserver = observer }),
            presenter: presenter
        )
        let radio = MediaSessionTestItem(type: .Radio)
        radio.isPlaying = true
        radio.url = URL(string: "https://example.com/radio")
        radio.title = "First"
        radio.onNext = { [weak radio, weak player] in
            guard let radio, let player else { return }
            radio.title = "Second"
            player.play(stream: radio)
        }
        radio.onPrevious = { [weak radio, weak player] in
            guard let radio, let player else { return }
            radio.title = "First"
            player.play(stream: radio)
        }
        player.noteRadioUserIntent()
        player.play(stream: radio)
        let observe = try #require(musicObserver)
        observe(.paused)
        #expect(sessionActions == ["configure"])
        player.changeRemoteTrack(next: true)
        player.changeRemoteTrack(next: false)
        player.changeRemoteTrack(next: true)
        #expect(sessionActions == ["configure"])
        #expect(monitorStarts == 1)
        #expect(commands.filter { $0 == .play }.count == 4)
        #expect(!commands.contains(.stop))
        #expect(titles == ["First", "Second", "First", "Second"])
        observe(.playing)
        #expect(sessionActions == ["configure", "clear"])
        observe(.paused)
        player.changeRemoteTrack(next: false)
        #expect(commands.filter { $0 == .play }.count == 4)
        // An in-app station change while Music owns the controls must not reclaim them.
        radio.onPrevious?()
        #expect(commands.filter { $0 == .play }.count == 5)
        #expect(monitorStarts == 1)
        #expect(titles == ["First", "Second", "First", "Second"])
        #expect(sessionActions == ["configure", "clear"])
        player.stop()
        observe(.stopped)
        #expect(sessionActions == ["configure", "clear"])
    }

    @Test func pausedRadioKeepsControlsUntilMusicPlaysAndStopRejectsOldObservations() throws {
        var actions: [String] = []
        var commands: [PlaybackHelperCommand.Action] = []
        var info: [[String: Any]] = []
        var observer: ((MusicPlaybackObservation) -> Void)?
        let presenter = RadioNowPlayingPresenter(publishInfo: { info.append($0) })
        let player = HostedAudioPlayer(
            mediaSessionHooks: .init(isEnabled: { true }, configure: { actions.append("configure"); presenter.resume() },
                                     clear: { actions.append("clear") }, pause: { actions.append("pause") }),
            playbackHooks: .init(startHelper: { true }, send: { commands.append($0.action) },
                                 startMusicMonitor: { observer = $0 }), presenter: presenter
        )
        let radio = MediaSessionTestItem(type: .Radio)
        radio.url = URL(string: "https://example.com/radio")
        radio.isPlaying = true
        player.noteRadioUserIntent()
        player.play(stream: radio)
        let observe = try #require(observer)
        observe(.paused)
        radio.isPlaying = false
        player.pause()
        #expect(actions == ["configure", "pause"])
        #expect(info.last?[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 0)
        #expect(commands.contains(.pause))
        radio.onPlayingChanged = { [weak radio, weak player] playing in
            guard playing, let radio, let player else { return }
            player.play(stream: radio)
        }
        player.setRemotePlaying(true)
        #expect(radio.isPlaying)
        #expect(commands.filter { $0 == .play }.count == 2)
        radio.isPlaying = false
        player.pause()
        observe(.playing)
        #expect(actions == ["configure", "pause", "pause", "clear"])
        observe(.paused)
        player.setRemotePlaying(true)
        #expect(!radio.isPlaying)
        player.stop()
        observe(.stopped)
        #expect(actions == ["configure", "pause", "pause", "clear"])
    }

    @Test func switchingToRadioClearsBackgroundSessionAndPausingDoesNotRepublish() {
        var actions: [String] = []
        let player = HostedAudioPlayer(mediaSessionHooks: .init(
            isEnabled: { true },
            configure: { actions.append("configure") },
            clear: { actions.append("clear") },
            pause: { actions.append("pause") }
        ))
        let noise = MediaSessionTestItem(type: .BackNoises)
        let radio = MediaSessionTestItem(type: .Radio)
        player.currentPlayerItem = noise
        player.synchronizeMediaSession()
        player.pause()
        player.currentPlayerItem = radio
        player.synchronizeMediaSession()
        player.pause()
        player.stop()
        player.synchronizeMediaSession()
        #expect(actions == ["configure", "pause", "clear"])
    }
}

private final class MediaSessionTestItem: CommonPlayerItem {
    var onPlayingChanged: ((Bool) -> Void)?
    var isPlaying = false { didSet { onPlayingChanged?(isPlaying) } }
    var title = "Test"
    var trackInfo = ""
    var url: URL?
    let type: PlayerType
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?
    init(type: PlayerType) { self.type = type }
    func nextTrack() { onNext?() }
    func previousTrack() { onPrevious?() }
}

@MainActor
struct RadioPresentationYieldTests {
    @Test func yieldingRetainsMetadataWithoutPublishingAndRejectsOldEventsAfterStop() {
        var titles: [String] = []
        let presenter = RadioNowPlayingPresenter(publishInfo: { info in
            if let title = info[MPMediaItemPropertyTitle] as? String { titles.append(title) }
        })
        let id = UUID()
        presenter.start(id: id, station: "Station", icon: nil, publishing: false)
        presenter.receive(.init(trackInfo: "First program", playbackID: id))
        #expect(titles.isEmpty)
        presenter.resume()
        #expect(titles == ["First program"])
        presenter.suspend()
        presenter.receive(.init(trackInfo: "Second program", playbackID: id))
        #expect(titles == ["First program"])
        presenter.resume()
        #expect(titles == ["First program", "Second program"])
        let nextID = UUID()
        presenter.start(id: nextID, station: "Next station", icon: nil)
        presenter.receive(.init(trackInfo: "Old program", playbackID: id))
        #expect(titles == ["First program", "Second program", "Next station"])
        presenter.invalidate()
        presenter.receive(.init(trackInfo: "Old program", playbackID: nextID))
        presenter.resume()
        #expect(titles == ["First program", "Second program", "Next station"])
    }
}
