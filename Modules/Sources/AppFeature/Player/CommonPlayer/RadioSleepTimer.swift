import Foundation
import RadioBrowser

/// Lives with the player, including when no Radio view is mounted. The date also gates wake and retry.
@MainActor
final class RadioSleepTimer {
    private let clock: any Clock<Duration>
    private let now: () -> Date
    private var task: Task<Void, Never>?
    private var stop: (() -> Void)?
    private(set) var deadline: Date?

    init(clock: any Clock<Duration> = ContinuousClock(), now: @escaping () -> Date = { Date() }) {
        self.clock = clock
        self.now = now
    }

    func schedule(minutes: Int, stop: @escaping () -> Void) {
        cancel()
        deadline = now().addingTimeInterval(Double(minutes) * 60)
        self.stop = stop
        task = Task { [weak self, clock] in
            while !Task.isCancelled, let remaining = self?.remaining {
                if remaining <= 0 {
                    _ = self?.expireIfNeeded()
                    return
                }
                do { try await clock.sleep(for: .seconds(min(60, remaining))) }
                catch { return }
            }
        }
    }

    private var remaining: TimeInterval? { deadline?.timeIntervalSince(now()) }

    func expireIfNeeded() -> Bool {
        guard let remaining, remaining <= 0, let stop else { return false }
        cancel()
        stop()
        return true
    }

    func cancel() {
        task?.cancel()
        task = nil
        deadline = nil
        stop = nil
    }

    deinit { task?.cancel() }
}

extension HostedAudioPlayer {
    func setRadioTimer(_ request: RadioTimerRequest, onExpiry: @escaping () -> Void) {
        switch request {
        case let .set(minutes, id):
            guard RadioTimerRequest.presets.contains(minutes), currentPlayerItem?.type == .Radio,
                  currentPlayerItem?.isPlaying == true, radioSession?.id == id else { return }
            radioTimer.schedule(minutes: minutes) { [weak self] in
                guard let self, self.currentPlayerItem?.type == .Radio else { return }
                onExpiry()
                self.endRadioPlayback(at: .idle)
            }
        case let .cancel(deadline):
            guard radioTimer.deadline == deadline else { return }
            radioTimer.cancel()
        }
        NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: nil)
    }

    @discardableResult
    func expireRadioTimerIfNeeded() -> Bool {
        radioTimer.expireIfNeeded()
    }

    func radioDidWake() {
        guard !expireRadioTimerIfNeeded(), let id = playbackID,
              currentPlayerItem?.type == .Radio, currentPlayerItem?.isPlaying == true else { return }
        radioReconnect.systemDidWake(id: id)
    }
}
