import Combine
import Foundation

/// Owns one main-run-loop subscription only while a switch has scheduled work.
/// Reapplying the same settings must not shift the next tick or duplicate it.
struct SwitchSecondTimer {
    private let subscribe: (@escaping () -> Void) -> AnyCancellable
    private var subscription: AnyCancellable?

    init(subscribe: @escaping (@escaping () -> Void) -> AnyCancellable = { tick in
        Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { _ in tick() }
    }) {
        self.subscribe = subscribe
    }

    mutating func update(active: Bool, tick: @escaping () -> Void) {
        if !active {
            subscription = nil
        } else if subscription == nil {
            subscription = subscribe(tick)
        }
    }

    static func needsKeepAwakeTicks(afterTime: Bool, isOn: Bool, minutes: Int) -> Bool {
        !afterTime || (isOn && minutes > 0)
    }
}
