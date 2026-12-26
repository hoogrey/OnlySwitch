import ComposableArchitecture
import Foundation
import RadioBrowser
import Testing
@testable import AppFeature

@MainActor
@Suite(.serialized)
struct HostedRadioReconnectTests {
    @Test func manualSelectionCancelsPendingRetryAndRejectsOldEvents() async {
        let clock = TestClock()
        var attempts: [(UUID, Int)] = []
        let recovery = HostedRadioReconnect(clock: clock, phaseChanged: { _ in },
                                             retry: { attempts.append(($0, $1)) }, exhausted: {})
        let first = UUID()
        recovery.start(first, routeCount: 2)
        recovery.receive(.failed, id: first)
        recovery.selectRoute(1)
        #expect(attempts.count == 1)
        #expect(attempts.first?.1 == 1)
        #expect(attempts.first?.0 != first)
        recovery.receive(.failed, id: first)
        await Task.megaYield()
        await clock.advance(by: .seconds(1))
        #expect(attempts.count == 1)
        recovery.selectRoute(2)
        #expect(attempts.count == 1)
        recovery.cancel()
    }

    @Test func manualSelectionWaitsForNetworkAndCannotOutliveCancellation() async {
        let clock = TestClock()
        var attempts: [(UUID, Int)] = []
        var phases: [RadioPlaybackPhase] = []
        let recovery = HostedRadioReconnect(clock: clock, phaseChanged: { phases.append($0) },
                                             retry: { attempts.append(($0, $1)) }, exhausted: {})
        recovery.start(UUID(), routeCount: 2)
        recovery.networkChanged(available: false)
        recovery.selectRoute(1)
        #expect(phases.last == .waitingForNetwork)
        #expect(attempts.isEmpty)
        recovery.networkChanged(available: true)
        await Task.megaYield()
        await clock.advance(by: .zero)
        #expect(attempts.last?.1 == 1)
        recovery.cancel()
        recovery.networkChanged(available: true)
        await clock.advance(by: .seconds(30))
        #expect(attempts.count == 1)
    }

    @Test func repeatedFailuresAreDeduplicatedAndOldEventsIgnored() async {
        let clock = TestClock()
        var phases: [RadioPlaybackPhase] = []
        var retries: [UUID] = []
        var failures = 0
        let recovery = HostedRadioReconnect(clock: clock, phaseChanged: { phases.append($0) },
                                             retry: { id, _ in retries.append(id) }, exhausted: { failures += 1 })
        let first = UUID()
        recovery.start(first)
        recovery.receive(.stalled, id: first)
        recovery.receive(.failed, id: first)
        #expect(phases == [.waitingToRetry(attempt: 1, total: 5)])
        await Task.megaYield()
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
                                             retry: { id, _ in retries.append(id) }, exhausted: {})
        let first = UUID()
        recovery.start(first)
        recovery.receive(.ended, id: first)
        await Task.megaYield()
        recovery.cancel()
        let second = UUID()
        recovery.start(second)
        recovery.receive(.playing, id: second)
        recovery.receive(.failed, id: first)
        await Task.megaYield()
        await clock.advance(by: .seconds(60))
        #expect(retries.isEmpty)
        #expect(!recovery.isRetryPending)
        recovery.cancel()
    }

    @Test func playingAgainCancelsWaitingRetry() async {
        let clock = TestClock()
        var retries: [UUID] = []
        let recovery = HostedRadioReconnect(clock: clock, phaseChanged: { _ in },
                                             retry: { id, _ in retries.append(id) }, exhausted: {})
        let id = UUID()
        recovery.start(id)
        recovery.receive(.stalled, id: id)
        await Task.megaYield()
        recovery.receive(.playing, id: id)
        await clock.advance(by: .seconds(1))
        #expect(retries.isEmpty)
        recovery.cancel()
    }

    @Test func routesAdvanceInOrderAndEventuallyExhaust() async {
        let clock = TestClock()
        var attempts: [(UUID, Int)] = []
        var failures = 0
        let recovery = HostedRadioReconnect(clock: clock, phaseChanged: { _ in },
                                             retry: { attempts.append(($0, $1)) }, exhausted: { failures += 1 })
        var id = UUID()
        recovery.start(id, routeCount: 3)
        for expectedRoute in [0, 1, 2] {
            for delay in [1, 2, 4, 8, 16] {
                recovery.receive(.failed, id: id)
                await Task.megaYield()
                await clock.advance(by: .seconds(delay))
                guard let latest = attempts.last else { Issue.record("Missing retry"); return }
                #expect(latest.1 == expectedRoute)
                id = latest.0
            }
        }
        recovery.receive(.failed, id: id)
        #expect(failures == 1)
        #expect(attempts.count == 15)
        recovery.receive(.failed, id: id)
        #expect(failures == 1)
    }

    @Test func connectionTimeoutRetriesAndCancellationRejectsLateWork() async {
        let clock = TestClock()
        var attempts: [UUID] = []
        let recovery = HostedRadioReconnect(clock: clock, phaseChanged: { _ in },
                                             retry: { id, _ in attempts.append(id) }, exhausted: {})
        let id = UUID()
        recovery.start(id)
        await Task.megaYield()
        await clock.advance(by: .seconds(20))
        #expect(recovery.isRetryPending)
        recovery.receive(.playing, id: id)
        await clock.advance(by: .seconds(1))
        #expect(attempts.isEmpty)
        recovery.receive(.failed, id: id)
        await Task.megaYield()
        recovery.cancel()
        await clock.advance(by: .seconds(30))
        #expect(attempts.isEmpty)
    }

    @Test func oldRouteRecoveringWhileSwitchPendingDoesNotResetItsBudget() async {
        let clock = TestClock()
        var attempts: [(UUID, Int)] = []
        let recovery = HostedRadioReconnect(clock: clock, phaseChanged: { _ in },
                                             retry: { attempts.append(($0, $1)) }, exhausted: {})
        var id = UUID()
        recovery.start(id, routeCount: 2)
        for delay in [1, 2, 4, 8, 16] {
            recovery.receive(.failed, id: id)
            await Task.megaYield()
            await clock.advance(by: .seconds(delay))
            guard let latest = attempts.last else { Issue.record("Missing retry"); return }
            id = latest.0
        }
        recovery.receive(.failed, id: id)
        await Task.megaYield()
        recovery.receive(.playing, id: id)
        await clock.advance(by: .seconds(1))
        #expect(attempts.count == 5)
        recovery.receive(.failed, id: id)
        await Task.megaYield()
        await clock.advance(by: .seconds(1))
        #expect(attempts.last?.1 == 1)
        recovery.cancel()
    }

    @Test func offlineWaitPreservesBudgetAndStopRejectsNetworkRecovery() async {
        let clock = TestClock()
        var phases: [RadioPlaybackPhase] = []
        var attempts: [UUID] = []
        let recovery = HostedRadioReconnect(clock: clock, phaseChanged: { phases.append($0) },
                                             retry: { id, _ in attempts.append(id) }, exhausted: { Issue.record("Exhausted") })
        let id = UUID()
        recovery.start(id, routeCount: 2)
        recovery.networkChanged(available: false)
        recovery.receive(.failed, id: id)
        recovery.systemDidWake(id: id)
        await clock.advance(by: .seconds(600))
        #expect(phases == [.waitingForNetwork])
        #expect(attempts.isEmpty)
        recovery.networkChanged(available: true)
        recovery.networkChanged(available: true)
        await Task.megaYield()
        await clock.advance(by: .seconds(1))
        #expect(attempts.count == 1)
        #expect(phases.last == .reconnecting(attempt: 1, total: 5))
        guard let nextID = attempts.first else { return }
        recovery.networkChanged(available: false)
        recovery.receive(.failed, id: nextID)
        recovery.cancel()
        recovery.networkChanged(available: true)
        await clock.advance(by: .seconds(600))
        #expect(attempts.count == 1)
    }

    @Test(arguments: [false, true])
    func offlineDuringQueuedDelayKeepsTheReservedAttempt(wake: Bool) async {
        let clock = TestClock()
        var phases: [RadioPlaybackPhase] = []
        var attempts: [UUID] = []
        let recovery = HostedRadioReconnect(clock: clock, phaseChanged: { phases.append($0) },
                                             retry: { id, _ in attempts.append(id) }, exhausted: { Issue.record("Exhausted") })
        let id = UUID()
        recovery.start(id)
        if wake { recovery.systemDidWake(id: id) } else { recovery.receive(.failed, id: id) }
        await Task.megaYield()
        recovery.networkChanged(available: false)
        await clock.advance(by: .seconds(120))
        #expect(attempts.isEmpty)
        #expect(phases.last == .waitingForNetwork)
        recovery.networkChanged(available: true)
        await Task.megaYield()
        await clock.advance(by: .seconds(wake ? 2 : 1))
        #expect(attempts.count == 1)
        #expect(phases.last == .reconnecting(attempt: 1, total: 5))
        if let next = attempts.first { recovery.receive(.failed, id: next) }
        #expect(phases.last == .waitingToRetry(attempt: wake ? 1 : 2, total: 5))
        recovery.cancel()
    }

    @Test func finalAttemptLostOfflineGetsOnlyOnePathRecovery() async throws {
        let clock = TestClock()
        var attempts: [UUID] = []
        var failures = 0
        let recovery = HostedRadioReconnect(clock: clock, phaseChanged: { _ in },
                                             retry: { id, _ in attempts.append(id) }, exhausted: { failures += 1 })
        var id = UUID()
        recovery.start(id)
        for (index, delay) in StreamReconnectPolicy.delays.enumerated() {
            recovery.receive(.failed, id: id)
            await Task.megaYield()
            await clock.advance(by: delay)
            try #require(attempts.count == index + 1)
            id = try #require(attempts.last)
        }
        recovery.receive(.playing, id: id)
        recovery.networkChanged(available: false)
        recovery.receive(.stalled, id: id)
        #expect(failures == 0)
        #expect(recovery.isRetryPending)
        recovery.networkChanged(available: true)
        await Task.megaYield()
        await clock.advance(by: .seconds(2))
        #expect(attempts.count == 6)
        let last = try #require(attempts.last)
        recovery.networkChanged(available: false)
        recovery.receive(.failed, id: last)
        recovery.networkChanged(available: true)
        #expect(failures == 1)
        #expect(!recovery.isRetryPending)
    }
}
