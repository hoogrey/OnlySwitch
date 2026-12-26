import Foundation
import RadioBrowser

/// Retry decisions are tied to one user-visible session. Each actual helper play receives a
/// fresh ID, so delayed events from an earlier attempt cannot change the current state.
@MainActor
final class HostedRadioReconnect {
    private var policy = StreamReconnectPolicy()
    private var playbackID: UUID?
    private var retryTask: Task<Void, Never>?
    private var stableTask: Task<Void, Never>?
    private var connectionTask: Task<Void, Never>?
    private var networkTask: Task<Void, Never>?
    private var networkAvailable = true
    private struct PendingRetry {
        let route: Int
        let attempt: Int
        let delay: Duration
    }
    private var pending: PendingRetry?
    private var routeCount = 1
    private(set) var routeIndex = 0
    private var didRetry = false
    private var usedOfflineRecovery = false
    private var playingSince: ContinuousClock.Instant?
    var isRetryPending: Bool { pending != nil }
    var hasRetried: Bool { didRetry }
    private let clock: any Clock<Duration>
    private let now: @Sendable () -> ContinuousClock.Instant
    private let phaseChanged: (RadioPlaybackPhase) -> Void
    private let retry: (UUID, Int) -> Void
    private let exhausted: () -> Void

    init(clock: any Clock<Duration> = ContinuousClock(),
         now: @escaping @Sendable () -> ContinuousClock.Instant = { .now },
         phaseChanged: @escaping (RadioPlaybackPhase) -> Void,
         retry: @escaping (UUID, Int) -> Void, exhausted: @escaping () -> Void) {
        self.clock = clock
        self.now = now
        self.phaseChanged = phaseChanged
        self.retry = retry
        self.exhausted = exhausted
    }

    func start(_ id: UUID, routeCount: Int = 1, initialRoute: Int = 0, network: AsyncStream<Bool>? = nil) {
        cancel()
        policy.reset()
        self.routeCount = max(1, routeCount)
        routeIndex = (0..<self.routeCount).contains(initialRoute) ? initialRoute : 0
        didRetry = false
        usedOfflineRecovery = false
        playbackID = id
        watchConnection(id: id)
        if let network {
            networkTask = Task { [weak self] in
                for await available in network {
                    guard !Task.isCancelled else { return }
                    self?.networkChanged(available: available)
                }
            }
        }
    }

    /// Switch within the current session while retaining the network observer.
    func selectRoute(_ index: Int) {
        guard playbackID != nil, (0..<routeCount).contains(index), index != routeIndex else { return }
        retryTask?.cancel(); stableTask?.cancel(); connectionTask?.cancel()
        retryTask = nil; stableTask = nil; connectionTask = nil
        pending = nil; playingSince = nil
        policy.resetAttempts(); usedOfflineRecovery = false; didRetry = false
        routeIndex = index
        let id = UUID()
        playbackID = id
        if networkAvailable {
            phaseChanged(.connecting)
            watchConnection(id: id)
            retry(id, index)
        } else {
            pending = PendingRetry(route: index, attempt: 1, delay: .zero)
            phaseChanged(.waitingForNetwork)
        }
    }

    func networkChanged(available: Bool) {
        guard let id = playbackID, available != networkAvailable else { return }
        networkAvailable = available
        guard pending != nil else { return }
        // Keep the reserved attempt and target route across path changes.
        armRetry(for: id)
    }

    func cancel() {
        networkTask?.cancel()
        networkTask = nil
        networkAvailable = true
        pending = nil
        retryTask?.cancel()
        stableTask?.cancel()
        connectionTask?.cancel()
        retryTask = nil
        stableTask = nil
        connectionTask = nil
        playbackID = nil
        playingSince = nil
    }

    func receive(_ phase: PlaybackHelperEvent.Phase, id: UUID) {
        guard playbackID == id else { return }
        switch phase {
        case .playing:
            pending = nil
            connectionTask?.cancel()
            connectionTask = nil
            retryTask?.cancel()
            retryTask = nil
            guard playingSince == nil else { return }
            let start = now()
            playingSince = start
            stableTask?.cancel()
            stableTask = Task { [weak self, clock] in
                try? await clock.sleep(for: StreamReconnectPolicy.stableAfter)
                guard !Task.isCancelled, let self, self.playbackID == id,
                      self.playingSince == start else { return }
                self.policy.markStablePlayback(since: start, now: self.now())
                if self.policy.attempt == 0 { self.usedOfflineRecovery = false }
            }
        case .stalled, .failed, .ended:
            connectionTask?.cancel()
            connectionTask = nil
            playingSince = nil
            stableTask?.cancel()
            stableTask = nil
            scheduleRetry(for: id)
        case .connecting, .buffering:
            break
        }
    }

    /// A suspended live stream may never emit an error on wake. Reconnect after the same
    /// short delay as upstream without consuming an error retry.
    func systemDidWake(id: UUID) {
        guard playbackID == id else { return }
        connectionTask?.cancel()
        connectionTask = nil
        stableTask?.cancel()
        stableTask = nil
        playingSince = nil
        if pending != nil && !networkAvailable { return }
        pending = PendingRetry(route: pending?.route ?? routeIndex, attempt: pending?.attempt ?? max(1, policy.attempt),
                               delay: .seconds(2))
        armRetry(for: id)
    }

    func helperTerminated(id: UUID) {
        guard playbackID == id else { return }
        connectionTask?.cancel()
        connectionTask = nil
        guard policy.allowHelperRestart(now: now()) else { fail(); return }
        playingSince = nil
        stableTask?.cancel()
        stableTask = nil
        scheduleRetry(for: id)
    }

    private func scheduleRetry(for id: UUID) {
        guard pending == nil else { return }
        if let delay = policy.nextDelay() {
            pending = PendingRetry(route: routeIndex, attempt: policy.attempt, delay: delay)
        } else if !networkAvailable && !usedOfflineRecovery {
            // The final attempt may have lost its network before reaching the stability window.
            // Reserve just one path recovery per route so flapping cannot restart the budget.
            usedOfflineRecovery = true
            pending = PendingRetry(route: routeIndex, attempt: policy.attempt, delay: .seconds(2))
        } else if routeIndex + 1 < routeCount {
            pending = PendingRetry(route: routeIndex + 1, attempt: 1, delay: StreamReconnectPolicy.delays[0])
        } else {
            fail()
            return
        }
        armRetry(for: id)
    }

    private func armRetry(for id: UUID) {
        retryTask?.cancel()
        retryTask = nil
        guard let pending else { return }
        guard networkAvailable else { phaseChanged(.waitingForNetwork); return }
        phaseChanged(.waitingToRetry(attempt: pending.attempt, total: StreamReconnectPolicy.delays.count))
        retryTask = Task { [weak self, clock] in
            do { try await clock.sleep(for: pending.delay) } catch { return }
            guard !Task.isCancelled, let self, self.playbackID == id, self.networkAvailable else { return }
            self.retryTask = nil
            self.pending = nil
            let nextID = UUID()
            self.playbackID = nextID
            if pending.route != self.routeIndex {
                self.usedOfflineRecovery = false
                self.policy.resetAttempts()
                _ = self.policy.nextDelay()
            }
            self.routeIndex = pending.route
            self.didRetry = true
            self.phaseChanged(.reconnecting(attempt: pending.attempt, total: StreamReconnectPolicy.delays.count))
            self.watchConnection(id: nextID)
            self.retry(nextID, self.routeIndex)
        }
    }

    /// AVPlayer can remain connecting indefinitely without reporting a failure.
    private func watchConnection(id: UUID) {
        connectionTask?.cancel()
        connectionTask = Task { [weak self, clock] in
            try? await clock.sleep(for: .seconds(20))
            guard !Task.isCancelled, let self, self.playbackID == id else { return }
            self.connectionTask = nil
            self.scheduleRetry(for: id)
        }
    }

    private func fail() {
        cancel()
        exhausted()
    }

    deinit {
        networkTask?.cancel()
        retryTask?.cancel()
        stableTask?.cancel()
        connectionTask?.cancel()
    }
}
