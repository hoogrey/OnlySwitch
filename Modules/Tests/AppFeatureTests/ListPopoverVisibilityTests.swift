import AppKit
import Combine
import Defines
import Testing
@testable import AppFeature

@MainActor
struct ListPopoverVisibilityTests {
    @Test func ignoresOtherHostsAndDuplicateTransitions() {
        let center = NotificationCenter()
        let list = NSPopover()
        let other = NSPopover()
        var values: [Bool] = []
        let subscription = SwitchListVM.visibility(of: list, center: center).sink { values.append($0) }
        defer { subscription.cancel() }
        center.post(name: .showPopover, object: nil)
        center.post(name: NSPopover.willShowNotification, object: other)
        #expect(values.isEmpty)
        center.post(name: NSPopover.willShowNotification, object: list)
        center.post(name: NSPopover.willShowNotification, object: list)
        center.post(name: NSPopover.didCloseNotification, object: other)
        #expect(values == [true])
        center.post(name: NSPopover.didCloseNotification, object: list)
        center.post(name: NSPopover.willShowNotification, object: list)
        #expect(values == [true, false, true])
    }
}
