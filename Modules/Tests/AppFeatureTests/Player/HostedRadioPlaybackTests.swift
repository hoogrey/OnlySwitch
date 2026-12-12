import ComposableArchitecture
import Foundation
import RadioBrowser
import Testing
@testable import AppFeature

@MainActor
struct HostedRadioPlaybackTests {
    @Test func failoverKeepsIdentityAndExpiryBeatsRetryAndWake() async throws {
        let clock = TestClock()
        var now = Date()
        var commands: [PlaybackHelperCommand] = []
        var musicStarts = 0
        let host = HostedAudioPlayer(
            mediaSessionHooks: .init(isEnabled: { false }, configure: {}, clear: {}, pause: {}),
            playbackHooks: .init(startHelper: { true }, send: { commands.append($0) },
                                 startMusicMonitor: { observe in musicStarts += 1; observe(.playing) })
        )
        host.radioReconnect = host.makeRadioReconnect(clock: clock)
        host.radioTimer = RadioSleepTimer(clock: clock, now: { now })
        let primary = "https://example.org/main"
        let backup = "https://example.org/backup"
        let radio = RadioPlayerItemViewModel(isPlaying: true, title: "Test", streamUrl: primary, streamInfo: "", id: UUID())
        radio.model.backupURLs = [backup]
        host.play(stream: radio)
        let session = try #require(host.radioSession?.id)
        host.setRadioTimer(.set(minutes: 1, sessionID: session)) {}
        let initial = RadioAudioInfo(bitrateKbps: 192, format: "MP3")
        host.receiveHelperEvent(.init(audioInfo: initial, trackInfo: "Current", playbackID: session))
        #expect(host.radioSession?.audioInfo == initial)
        for seconds in [1, 2, 4, 8, 16, 1] {
            let id = try #require(host.playbackID)
            host.receiveHelperEvent(.init(playbackID: id, phase: .failed))
            await Task.megaYield()
            await clock.advance(by: .seconds(seconds))
            #expect(host.playbackID != id)
        }
        let id = try #require(host.playbackID)
        let plays = commands.filter { $0.action == .play }
        #expect(plays.compactMap(\.url) == Array(repeating: primary, count: 6) + [backup])
        #expect(Set(plays.compactMap(\.playbackID)).count == 7)
        #expect(musicStarts == 1)
        #expect(host.radioSession?.id == session)
        #expect(host.radioSession?.routeIndex == 1)
        #expect(radio.streamUrl == primary)
        host.receiveHelperEvent(.init(audioInfo: initial, trackInfo: "Old", playbackID: session, phase: .playing))
        #expect(host.radioSession?.audioInfo == nil)
        #expect(host.radioSession?.currentProgram == "")
        #expect(radio.trackInfo == "Current")
        host.receiveHelperEvent(.init(radioPhase: .playing, playbackID: id, phase: .playing))
        #expect(host.radioSession?.phase == .recovered)
        host.receiveHelperEvent(.init(playbackID: id, phase: .stalled))
        // Simulate the system clock crossing the deadline before the retry task resumes.
        await Task.megaYield()
        now.addTimeInterval(65)
        await clock.advance(by: .seconds(2))
        host.radioDidWake()
        host.receiveHelperEvent(.init(trackInfo: "Late", playbackID: id, phase: .playing))
        await clock.advance(by: .seconds(120))
        #expect(!radio.isPlaying)
        #expect(radio.trackInfo.isEmpty)
        #expect(host.playbackID == nil)
        #expect(host.radioTimer.deadline == nil)
        #expect(commands.filter { $0.action == .play }.count == 7)
        #expect(commands.filter { $0.action == .stop }.count == 1)
    }
}
