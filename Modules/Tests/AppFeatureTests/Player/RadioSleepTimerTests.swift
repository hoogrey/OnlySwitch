import ComposableArchitecture
import Foundation
import RadioBrowser
import Testing
@testable import AppFeature

@MainActor
struct RadioSleepTimerTests {
    @Test func replacingAndCancellingInvalidateOlderDeadlines() async throws {
        let clock = TestClock()
        let start = Date()
        var now = start
        var stops = 0
        let timer = RadioSleepTimer(clock: clock, now: { now })
        timer.schedule(minutes: 1) { stops += 1 }
        let first = try #require(timer.deadline)
        timer.schedule(minutes: 5) { stops += 1 }
        now = first
        await clock.advance(by: .seconds(60))
        #expect(stops == 0)
        #expect(timer.deadline == start.addingTimeInterval(300))
        timer.cancel()
        now = start.addingTimeInterval(300)
        await clock.advance(by: .seconds(240))
        #expect(timer.deadline == nil)
        #expect(stops == 0)
    }

    @Test func timerFiresOnceWithoutAView() async {
        let clock = TestClock()
        var now = Date()
        var stops = 0
        let timer = RadioSleepTimer(clock: clock, now: { now })
        timer.schedule(minutes: 1) { stops += 1 }
        await Task.megaYield()
        now.addTimeInterval(60)
        await clock.advance(by: .seconds(60))
        #expect(stops == 1)
        #expect(!timer.expireIfNeeded())
        #expect(timer.deadline == nil)
    }

    @Test(arguments: [true, false])
    func wakeChecksDeadlineBeforeRetryAndNeverStopsNoise(radioStillActive: Bool) async throws {
        let clock = TestClock()
        var now = Date()
        var commands: [PlaybackHelperCommand.Action] = []
        let host = HostedAudioPlayer(
            mediaSessionHooks: .init(isEnabled: { false }, configure: {}, clear: {}, pause: {}),
            playbackHooks: .init(startHelper: { true }, send: { commands.append($0.action) }, startMusicMonitor: { _ in })
        )
        host.radioTimer = RadioSleepTimer(clock: clock, now: { now })
        let station = RadioTimerItem(type: .Radio)
        let noise = RadioTimerItem(type: .BackNoises)
        host.play(stream: station)
        let id = try #require(host.playbackID)
        host.radioSession = .init(id: id, stationID: UUID(), streamURL: "", phase: .connecting)
        host.radioReconnect.start(id)
        host.radioReconnect.receive(.stalled, id: id)
        var mayRestorePreview = true
        host.setRadioTimer(.set(minutes: 1, sessionID: UUID())) {}
        #expect(host.radioTimer.deadline == nil)
        host.setRadioTimer(.set(minutes: 1, sessionID: id)) { mayRestorePreview = false }
        if !radioStillActive { host.play(stream: noise) }
        now.addTimeInterval(80)
        host.radioDidWake()
        await clock.advance(by: .seconds(90))
        #expect(host.radioTimer.deadline == nil)
        #expect(!host.radioReconnect.isRetryPending)
        #expect(commands.filter { $0 == .stop }.count == (radioStillActive ? 1 : 0))
        #expect(commands.filter { $0 == .play }.count == (radioStillActive ? 1 : 2))
        if radioStillActive {
            #expect(host.playbackID == nil)
            #expect(!mayRestorePreview)
            #expect(host.radioSession?.phase == .idle)
        } else {
            #expect(host.currentPlayerItem === noise)
            #expect(noise.isPlaying)
        }
    }
}

private final class RadioTimerItem: CommonPlayerItem {
    var isPlaying = true
    var title = "Station"
    var trackInfo = ""
    var url = URL(string: "https://example.org/stream")
    let type: PlayerType
    init(type: PlayerType) { self.type = type }
    func nextTrack() {}
    func previousTrack() {}
}
