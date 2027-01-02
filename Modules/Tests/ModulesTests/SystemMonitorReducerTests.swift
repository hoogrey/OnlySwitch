import ComposableArchitecture
import Foundation
import SystemMonitor
import Testing

struct SystemMonitorReducerTests {
    @MainActor
    @Test func independentRootMonitorsDoNotCancelEachOther() async throws {
        let firstStarts = LockIsolated(0)
        let firstEnds = LockIsolated(0)
        let secondStarts = LockIsolated(0)
        let secondEnds = LockIsolated(0)
        func makeStore(_ starts: LockIsolated<Int>, _ ends: LockIsolated<Int>) -> StoreOf<SystemMonitorReducer> {
            Store(initialState: .init()) { SystemMonitorReducer() } withDependencies: {
                $0.systemMonitor.snapshots = {
                    starts.withValue { $0 += 1 }
                    return AsyncThrowingStream { continuation in
                        continuation.onTermination = { _ in ends.withValue { $0 += 1 } }
                    }
                }
            }
        }
        func waitUntil(_ condition: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(5)
            while !condition() {
                try #require(ContinuousClock.now < deadline, "Timed out waiting for monitor stream")
                try await Task.sleep(for: .milliseconds(5))
            }
        }
        let first = makeStore(firstStarts, firstEnds)
        let second = makeStore(secondStarts, secondEnds)
        first.send(.visibilityChanged(true))
        try await waitUntil { firstStarts.value == 1 }
        second.send(.visibilityChanged(true))
        try await waitUntil { secondStarts.value == 1 }
        #expect(firstEnds.value == 0, "Starting another host must not cancel the first")
        first.send(.visibilityChanged(false))
        try await waitUntil { firstEnds.value == 1 }
        #expect(secondEnds.value == 0, "Hiding one host must not cancel the other")
        second.send(.visibilityChanged(false))
        try await waitUntil { secondEnds.value == 1 }
    }

    @Test func formatsNetworkRateUsingBinaryUnits() {
        #expect(SystemMonitorFormatter.rate(bytesPerSecond: 1_536) == "1.5 KB/s")
    }

    @Test func disabledMenuBarMetricsDoNotNeedBackgroundSampling() {
        #expect(SystemMonitorPreferences(menuBarMetrics: []).requiresBackgroundSampling == false)
    }

    @Test func historyRetainsTheMostRecentSixtySnapshots() {
        var history = SystemMonitorHistory()

        for second in 0 ... 60 {
            history.append(SystemMonitorSnapshot(timestamp: Date(timeIntervalSinceReferenceDate: Double(second))))
        }

        #expect(history.snapshots.count == 60)
        #expect(history.snapshots.first?.timestamp == Date(timeIntervalSinceReferenceDate: 1))
    }

    @Test func historyKeepsDiscontinuitiesByIndexAndPrunesThem() {
        let time = Date(timeIntervalSince1970: 0)
        var history = SystemMonitorHistory()
        history.append(batteryFixture(time, power: -12))
        history.markDiscontinuity()
        history.append(batteryFixture(time, power: 8))
        #expect(history.segmentStartIndices == [1])
        for second in 1 ... 59 {
            history.append(batteryFixture(Date(timeIntervalSince1970: Double(second)), power: 0))
        }
        #expect(history.snapshots.count == 60)
        #expect(history.segmentStartIndices == [0])
        history.append(batteryFixture(Date(timeIntervalSince1970: 60), power: 0))
        #expect(history.segmentStartIndices.isEmpty)
    }

    @MainActor
    @Test func hidingAndReopeningStartsANewBatteryPowerSegment() async {
        let first = batteryFixture(Date(timeIntervalSince1970: 1), power: -12)
        let next = batteryFixture(first.timestamp, power: 8)
        let store = TestStore(initialState: .init(isVisible: true, history: .init(snapshots: [first]), isSampling: true)) {
            SystemMonitorReducer()
        } withDependencies: {
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        await store.send(.visibilityChanged(false)) {
            $0.isVisible = false
            $0.isSampling = false
            $0.history.markDiscontinuity()
        }
        await store.send(.visibilityChanged(true)) {
            $0.isVisible = true
            $0.isSampling = true
        }
        await store.send(.snapshotReceived(next)) {
            $0.snapshot = next
            $0.history.append(next)
        }
        #expect(store.state.history.segmentStartIndices == [1])
        await store.send(.visibilityChanged(false)) {
            $0.isVisible = false
            $0.isSampling = false
            $0.history.markDiscontinuity()
        }
        await store.finish()
    }

    @MainActor
    @Test(arguments: [false, true])
    func failureAndEndStartANewBatteryPowerSegment(failed: Bool) async {
        let first = batteryFixture(Date(timeIntervalSince1970: 1), power: -12)
        let next = batteryFixture(Date(timeIntervalSince1970: 2), power: 0)
        let store = TestStore(initialState: .init(history: .init(snapshots: [first]))) {
            SystemMonitorReducer()
        }
        if failed {
            await store.send(.streamFailed("failed")) {
                $0.lastFailure = "failed"
                $0.history.markDiscontinuity()
            }
            // Completion following a failure must preserve the same pending break.
            await store.send(.streamEnded)
        } else {
            await store.send(.streamEnded) {
                $0.history.markDiscontinuity()
            }
        }
        await store.send(.snapshotReceived(next)) {
            $0.snapshot = next
            $0.lastFailure = nil
            $0.history.append(next)
        }
        #expect(store.state.history.segmentStartIndices == [1])
    }

    private func batteryFixture(_ timestamp: Date, power: Double) -> SystemMonitorSnapshot {
        SystemMonitorSnapshot(timestamp: timestamp, battery: .available(.init(charge: 0.5, state: .charging, health: .init(netPowerWatts: power))))
    }

    @MainActor
    @Test func visibleMonitorStartsSamplingAndTrimsHistory() async {
        let clock = TestClock()
        let snapshots = (0 ... 60).map(fixture)
        let store = TestStore(initialState: SystemMonitorReducer.State()) {
            SystemMonitorReducer()
        } withDependencies: {
            $0.continuousClock = clock
            $0.systemMonitor.snapshots = {
                AsyncThrowingStream { continuation in
                    for snapshot in snapshots {
                        continuation.yield(snapshot)
                    }
                    continuation.finish()
                }
            }
        }

        await store.send(.visibilityChanged(true)) {
            $0.isVisible = true
            $0.isSampling = true
        }

        for snapshot in snapshots {
            await store.receive(.snapshotReceived(snapshot)) {
                $0.snapshot = snapshot
                $0.history.append(snapshot)
            }
        }

        #expect(store.state.history.snapshots.count == 60)
        #expect(store.state.history.snapshots.first?.timestamp == fixture(1).timestamp)
        await store.receive(.streamEnded) {
            $0.isSampling = false
        }
        await store.send(.visibilityChanged(false)) {
            $0.isVisible = false
        }
        await store.finish()
    }

    @MainActor
    @Test func hidingTheLastConsumerCancelsTheStream() async {
        let store = TestStore(initialState: .init()) {
            SystemMonitorReducer()
        } withDependencies: {
            $0.systemMonitor.snapshots = {
                AsyncThrowingStream { _ in }
            }
        }

        await store.send(.visibilityChanged(true)) {
            $0.isVisible = true
            $0.isSampling = true
        }
        await store.send(.visibilityChanged(false)) {
            $0.isVisible = false
            $0.isSampling = false
        }
        await store.finish()
    }

    @MainActor
    @Test func unavailableMetricsCannotBeExpanded() async {
        let store = TestStore(initialState: .init()) {
            SystemMonitorReducer()
        }

        await store.send(.toggleExpandedMetric(.cpu)) {
            $0.expandedMetrics = [.cpu]
        }
        await store.send(.toggleExpandedMetric(.gpu))
        await store.send(.toggleExpandedMetric(.disk))
        await store.send(.toggleExpandedMetric(.cpu)) {
            $0.expandedMetrics = []
        }
    }

    @MainActor
    @Test func streamErrorsPreserveTheLastGoodSnapshot() async {
        let clock = TestClock()
        let snapshot = fixture(0)
        let store = TestStore(initialState: .init()) {
            SystemMonitorReducer()
        } withDependencies: {
            $0.continuousClock = clock
            $0.systemMonitor.snapshots = {
                AsyncThrowingStream { continuation in
                    continuation.yield(snapshot)
                    continuation.finish(throwing: MonitorTestError.failed)
                }
            }
        }

        await store.send(.visibilityChanged(true)) {
            $0.isVisible = true
            $0.isSampling = true
        }
        await store.receive(.snapshotReceived(snapshot)) {
            $0.snapshot = snapshot
            $0.history.append(snapshot)
        }
        await store.receive(.streamFailed(MonitorTestError.failed.localizedDescription)) {
            $0.lastFailure = MonitorTestError.failed.localizedDescription
        }
        await store.receive(.streamEnded) {
            $0.isSampling = false
        }
        #expect(store.state.snapshot == snapshot)
        await store.send(.visibilityChanged(false)) {
            $0.isVisible = false
        }
        await store.finish()
    }

    @MainActor
    @Test func endedStreamRestartsWhileSamplingIsRequired() async {
        let clock = TestClock()
        let streamCalls = LockIsolated(0)
        let store = TestStore(initialState: .init()) {
            SystemMonitorReducer()
        } withDependencies: {
            $0.continuousClock = clock
            $0.systemMonitor.snapshots = {
                let call = streamCalls.withValue {
                    $0 += 1
                    return $0
                }
                return AsyncThrowingStream { continuation in
                    if call == 1 {
                        continuation.finish()
                    }
                }
            }
        }

        await store.send(.visibilityChanged(true)) {
            $0.isVisible = true
            $0.isSampling = true
        }
        await store.receive(.streamEnded) {
            $0.isSampling = false
        }
        await clock.advance(by: .seconds(1))
        await store.receive(.restartRequested) {
            $0.isSampling = true
        }
        #expect(streamCalls.value == 2)

        await store.send(.visibilityChanged(false)) {
            $0.isVisible = false
            $0.isSampling = false
        }
        await store.finish()
    }

    @MainActor
    @Test func failedStreamRestartsWhileSamplingIsRequired() async {
        let clock = TestClock()
        let streamCalls = LockIsolated(0)
        let store = TestStore(initialState: .init()) {
            SystemMonitorReducer()
        } withDependencies: {
            $0.continuousClock = clock
            $0.systemMonitor.snapshots = {
                let call = streamCalls.withValue {
                    $0 += 1
                    return $0
                }
                return AsyncThrowingStream { continuation in
                    if call == 1 {
                        continuation.finish(throwing: MonitorTestError.failed)
                    }
                }
            }
        }

        await store.send(.visibilityChanged(true)) {
            $0.isVisible = true
            $0.isSampling = true
        }
        await store.receive(.streamFailed(MonitorTestError.failed.localizedDescription)) {
            $0.lastFailure = MonitorTestError.failed.localizedDescription
        }
        await store.receive(.streamEnded) {
            $0.isSampling = false
        }
        await clock.advance(by: .seconds(1))
        await store.receive(.restartRequested) {
            $0.isSampling = true
        }
        #expect(streamCalls.value == 2)

        await store.send(.visibilityChanged(false)) {
            $0.isVisible = false
            $0.isSampling = false
        }
        await store.finish()
    }

    @MainActor
    @Test func repeatedConsumerUpdatesDoNotStartAnotherStream() async {
        let snapshot = fixture(0)
        let streamCalls = LockIsolated(0)
        let store = TestStore(initialState: .init()) {
            SystemMonitorReducer()
        } withDependencies: {
            $0.systemMonitor.snapshots = {
                streamCalls.withValue { $0 += 1 }
                return AsyncThrowingStream { continuation in
                    continuation.yield(snapshot)
                }
            }
        }

        await store.send(.visibilityChanged(true)) {
            $0.isVisible = true
            $0.isSampling = true
        }
        await store.receive(.snapshotReceived(snapshot)) {
            $0.snapshot = snapshot
            $0.history.append(snapshot)
        }
        await store.send(.visibilityChanged(true))
        #expect(streamCalls.value == 1)
        await store.send(.visibilityChanged(false)) {
            $0.isVisible = false
            $0.isSampling = false
        }
        await store.finish()
    }

    @MainActor
    @Test func tappingProcessWithoutTargetShowsFailureWithoutCallingDependency() async {
        let process = SystemMonitorProcess(pid: 10, name: "daemon")
        let snapshot = SystemMonitorSnapshot(timestamp: .now, processes: [process])
        let activationCalls = LockIsolated(0)
        let store = TestStore(initialState: SystemMonitorReducer.State(snapshot: snapshot)) {
            SystemMonitorReducer()
        } withDependencies: {
            $0.systemMonitor.activateProcess = { _ in
                activationCalls.withValue { $0 += 1 }
                return .activated
            }
        }

        await store.send(.processTapped(process)) {
            $0.processActivationFailure = .applicationUnavailable
        }

        #expect(activationCalls.value == 0)
        #expect(store.state.snapshot == snapshot)
    }

    @MainActor
    @Test func successfulActivationForwardsExactTargetAndPreservesSnapshot() async {
        let target = processActivationTarget()
        let process = SystemMonitorProcess(pid: 10, name: "Helper", activationTarget: target)
        let snapshot = SystemMonitorSnapshot(timestamp: .now, processes: [process])
        let receivedTargets = LockIsolated<[SystemMonitorProcessActivationTarget]>([])
        let store = TestStore(initialState: SystemMonitorReducer.State(snapshot: snapshot)) {
            SystemMonitorReducer()
        } withDependencies: {
            $0.systemMonitor.activateProcess = { target in
                receivedTargets.withValue { $0.append(target) }
                return .activated
            }
        }

        await store.send(.processTapped(process))
        await store.receive(.processActivationFinished(.activated))

        #expect(receivedTargets.value == [target])
        #expect(store.state.processActivationFailure == nil)
        #expect(store.state.snapshot == snapshot)
    }

    @MainActor
    @Test func unavailableActivationShowsDismissibleFailureAndPreservesSnapshot() async {
        let target = processActivationTarget()
        let process = SystemMonitorProcess(pid: 10, name: "Helper", activationTarget: target)
        let snapshot = SystemMonitorSnapshot(timestamp: .now, processes: [process])
        let store = TestStore(initialState: SystemMonitorReducer.State(snapshot: snapshot)) {
            SystemMonitorReducer()
        } withDependencies: {
            $0.systemMonitor.activateProcess = { _ in .unavailable }
        }

        await store.send(.processTapped(process))
        await store.receive(.processActivationFinished(.unavailable)) {
            $0.processActivationFailure = .applicationUnavailable
        }
        #expect(store.state.snapshot == snapshot)
        await store.send(.dismissProcessActivationFailure) {
            $0.processActivationFailure = nil
        }
    }

    private func fixture(_ second: Int) -> SystemMonitorSnapshot {
        SystemMonitorSnapshot(timestamp: Date(timeIntervalSinceReferenceDate: Double(second)))
    }

    private func processActivationTarget() -> SystemMonitorProcessActivationTarget {
        .init(
            sampledProcess: .init(pid: 10, startTimeMicroseconds: 100),
            owningApplication: .init(pid: 20, startTimeMicroseconds: 200)
        )
    }
}

private enum MonitorTestError: LocalizedError {
    case failed

    var errorDescription: String? { "The monitor stream failed." }
}
