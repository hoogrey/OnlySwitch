import Combine
import Testing
@testable import AppFeature

struct SwitchSecondTimerTests {
    @Test func subscribesOnlyDuringDemandAndRestartsAfterDisabling() {
        var starts = 0
        var stops = 0
        var timer = SwitchSecondTimer { _ in
            starts += 1
            return AnyCancellable { stops += 1 }
        }
        timer.update(active: false) {}
        #expect(starts == 0)
        timer.update(active: true) {}
        timer.update(active: true) {}
        #expect(starts == 1)
        timer.update(active: false) {}
        timer.update(active: false) {}
        #expect(stops == 1)
        timer.update(active: true) {}
        #expect(starts == 2)
        #expect(stops == 1)
    }

    @Test func keepAwakeSchedulesCanTurnOnWhileCountdownRequiresAnActiveAssertion() {
        #expect(SwitchSecondTimer.needsKeepAwakeTicks(afterTime: false, isOn: false, minutes: 0))
        #expect(!SwitchSecondTimer.needsKeepAwakeTicks(afterTime: true, isOn: false, minutes: 1))
        #expect(!SwitchSecondTimer.needsKeepAwakeTicks(afterTime: true, isOn: true, minutes: 0))
        #expect(SwitchSecondTimer.needsKeepAwakeTicks(afterTime: true, isOn: true, minutes: 1))
    }
}
