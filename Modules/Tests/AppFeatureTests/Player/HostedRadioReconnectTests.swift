import ComposableArchitecture
import Foundation
import RadioBrowser
import Testing
@testable import AppFeature

@MainActor
struct HostedRadioReconnectTests {
    @Test func repeatedFailuresAreDeduplicatedAndOldEventsIgnored() async {
        let clock = TestClock()
        var phases: [RadioPlaybackPhase] = []
        var retries: [UUID] = []
        var failures = 0
        let recovery = HostedRadioReconnect(clock: clock, phaseChanged: { phases.append($0) },
                                             retry: { retries.append($0) }, exhausted: { failures += 1 })
        let first = UUID()
        recovery.start(first)
        recovery.receive(.stalled, id: first)
        recovery.receive(.failed, id: first)
        #expect(phases == [.waitingToRetry(attempt: 1, total: 5)])
        await Task.yield()
        await clock.advance(by: .seconds(1))
        #expect(retries.count == 1)
        guard let second = retries.first else { return }
        #expect(second != first)
        recovery.receive(.ended, id: first)
        #expect(phases.count == 2)
        recovery.receive(.ended, id: second)
        #expect(phases.last == .waitingToRetry(attempt: 2, total: 5))
        #expect(failures == 0)
        recovery.cancel()
    }

    @Test func stopCancelsAQueuedRetryAndNewSessionRejectsOldEvents() async {
        let clock = TestClock()
        var retries: [UUID] = []
        let recovery = HostedRadioReconnect(clock: clock, phaseChanged: { _ in },
                                             retry: { retries.append($0) }, exhausted: {})
        let first = UUID()
        recovery.start(first)
        recovery.receive(.ended, id: first)
        await Task.yield()
        recovery.cancel()
        recovery.start(UUID())
        recovery.receive(.failed, id: first)
        await clock.advance(by: .seconds(20))
        #expect(retries.isEmpty)
        #expect(!recovery.isRetryPending)
        recovery.cancel()
    }

    @Test func playingAgainCancelsWaitingRetry() async {
        let clock = TestClock()
        var retries: [UUID] = []
        let recovery = HostedRadioReconnect(clock: clock, phaseChanged: { _ in },
                                             retry: { retries.append($0) }, exhausted: {})
        let id = UUID()
        recovery.start(id)
        recovery.receive(.stalled, id: id)
        await Task.yield()
        recovery.receive(.playing, id: id)
        await clock.advance(by: .seconds(1))
        #expect(retries.isEmpty)
        recovery.cancel()
    }
}
