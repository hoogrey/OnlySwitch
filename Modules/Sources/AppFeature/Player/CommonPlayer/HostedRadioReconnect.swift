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
    private var playingSince: ContinuousClock.Instant?
    var isRetryPending: Bool { retryTask != nil }
    var hasRetried: Bool { policy.attempt > 0 }
    private let clock: any Clock<Duration>
    private let now: @Sendable () -> ContinuousClock.Instant
    private let phaseChanged: (RadioPlaybackPhase) -> Void
    private let retry: (UUID) -> Void
    private let exhausted: () -> Void

    init(clock: any Clock<Duration> = ContinuousClock(),
         now: @escaping @Sendable () -> ContinuousClock.Instant = { .now },
         phaseChanged: @escaping (RadioPlaybackPhase) -> Void,
         retry: @escaping (UUID) -> Void, exhausted: @escaping () -> Void) {
        self.clock = clock
        self.now = now
        self.phaseChanged = phaseChanged
        self.retry = retry
        self.exhausted = exhausted
    }

    func start(_ id: UUID) {
        cancel()
        policy.reset()
        playbackID = id
    }

    func cancel() {
        retryTask?.cancel()
        stableTask?.cancel()
        retryTask = nil
        stableTask = nil
        playbackID = nil
        playingSince = nil
    }

    func receive(_ phase: PlaybackHelperEvent.Phase, id: UUID) {
        guard playbackID == id else { return }
        switch phase {
        case .playing:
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
            }
        case .stalled, .failed, .ended:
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
        retryTask?.cancel()
        stableTask?.cancel()
        stableTask = nil
        playingSince = nil
        phaseChanged(.waitingToRetry(attempt: max(1, policy.attempt), total: StreamReconnectPolicy.delays.count))
        retryTask = Task { [weak self, clock] in
            try? await clock.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, self.playbackID == id else { return }
            self.retryTask = nil
            let nextID = UUID()
            self.playbackID = nextID
            self.phaseChanged(.reconnecting(attempt: max(1, self.policy.attempt), total: StreamReconnectPolicy.delays.count))
            self.retry(nextID)
        }
    }

    func helperTerminated(id: UUID) {
        guard playbackID == id else { return }
        guard policy.allowHelperRestart(now: now()) else { fail(); return }
        playingSince = nil
        stableTask?.cancel()
        stableTask = nil
        scheduleRetry(for: id)
    }

    private func scheduleRetry(for id: UUID) {
        guard retryTask == nil else { return }
        guard let delay = policy.nextDelay() else { fail(); return }
        phaseChanged(.waitingToRetry(attempt: policy.attempt, total: StreamReconnectPolicy.delays.count))
        retryTask = Task { [weak self, clock] in
            try? await clock.sleep(for: delay)
            guard !Task.isCancelled, let self, self.playbackID == id else { return }
            self.retryTask = nil
            let nextID = UUID()
            self.playbackID = nextID
            self.phaseChanged(.reconnecting(attempt: self.policy.attempt, total: StreamReconnectPolicy.delays.count))
            self.retry(nextID)
        }
    }

    private func fail() {
        cancel()
        exhausted()
    }

    deinit {
        retryTask?.cancel()
        stableTask?.cancel()
    }
}
