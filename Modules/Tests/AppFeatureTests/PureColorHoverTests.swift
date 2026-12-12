import Testing
@testable import PureColorView

@MainActor
struct PureColorHoverTests {
    @Test func overlappingRegionsAndRepeatedEntry() {
        let vm = PureColorVM()
        vm.setHover(.close, active: true)
        vm.setHover(.guide, active: true)
        vm.setHover(.guide, active: false)
        #expect(vm.tipAlpha == 1)
        vm.setHover(.close, active: false)
        #expect(vm.tipAlpha == 0)
        vm.setHover(.close, active: true)
        #expect(vm.tipAlpha == 1)
        vm.setHover(.close, active: false)
        vm.setHover(.close, active: true)
        #expect(vm.tipAlpha == 1)
    }

    @Test func exitActionIsInvoked() {
        var exited = false
        let vm = PureColorVM { exited = true }
        vm.exitScreenTestMode()
        #expect(exited)
    }
}

extension PureColorHoverTests {
    @Test func wakeAfterTimeoutAndStayVisibleWhileHovering() {
        let vm = PureColorVM()
        vm.hideIfIdle()
        #expect(vm.tipAlpha == 0)
        vm.setHover(.close, active: true)
        vm.hideIfIdle()
        #expect(vm.tipAlpha == 1)
        vm.setHover(.close, active: false)
        #expect(vm.tipAlpha == 0)
    }
}
