import Foundation
import Testing
@testable import AppFeature

struct RadioPlaybackSessionTests {
    @Test func aSessionIgnoresLateAndUnscopedEvents() throws {
        let current = UUID()
        let station = UUID()
        var session = RadioPlaybackSession(id: current, stationID: station, streamURL: "https://example.com", phase: .paused)

        let stale = PlaybackHelperEvent(radioPhase: .failed, playbackID: UUID())
        let acceptedStale = session.receive(stale)
        let acceptedUnscoped = session.receive(.init(radioPhase: .recovered))
        #expect(!acceptedStale)
        #expect(!acceptedUnscoped)
        #expect(session.phase == .paused)
        let start = PlaybackHelperEvent(radioPhase: .reconnecting(attempt: 2, total: 3), playbackID: current)
        let decoded = try JSONDecoder().decode(PlaybackHelperEvent.self, from: JSONEncoder().encode(start))
        let acceptedCurrent = session.receive(decoded)
        #expect(acceptedCurrent)
        #expect(session.phase == .reconnecting(attempt: 2, total: 3))
        let changedURL = RadioPlayerItem(streamUrl: "https://different.example.com", id: station)
        #expect(!session.matches(changedURL))
    }
}
