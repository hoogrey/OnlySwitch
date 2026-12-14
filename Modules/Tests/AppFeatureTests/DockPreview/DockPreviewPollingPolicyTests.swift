import CoreGraphics
import Testing
@testable import AppFeature

struct DockPreviewPollingPolicyTests {
    @Test func slowsOnlyAfterStationaryAwaySamples() {
        var policy = DockPreviewPollingPolicy()
        let point = CGPoint(x: 500, y: 500)
        for _ in 0..<25 {
            #expect(policy.interval(pointer: point, nearDock: false, hasHover: false) == .milliseconds(40))
        }
        #expect(policy.interval(pointer: point, nearDock: false, hasHover: false) == .milliseconds(200))
        #expect(policy.interval(pointer: CGPoint(x: 501, y: 500), nearDock: false, hasHover: false) == .milliseconds(40))
    }

    @Test func edgeHoverAndUnknownPointerStayResponsive() {
        var policy = DockPreviewPollingPolicy()
        let point = CGPoint(x: 500, y: 500)
        for _ in 0..<30 { _ = policy.interval(pointer: point, nearDock: false, hasHover: false) }
        #expect(policy.interval(pointer: point, nearDock: true, hasHover: false) == .milliseconds(40))
        for _ in 0..<30 { _ = policy.interval(pointer: point, nearDock: false, hasHover: false) }
        #expect(policy.interval(pointer: point, nearDock: false, hasHover: true) == .milliseconds(40))
        #expect(policy.interval(pointer: nil, nearDock: false, hasHover: false) == .milliseconds(40))
    }

    @Test func recognizesEdgesOnEachScreenIncludingNegativeCoordinates() {
        let screens = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: -1000, y: 0, width: 1000, height: 800)]
        #expect(DockPreviewPollingPolicy.isNearDockEdge(CGPoint(x: -990, y: 500), screens: screens))
        #expect(DockPreviewPollingPolicy.isNearDockEdge(CGPoint(x: 500, y: 10), screens: screens))
        #expect(!DockPreviewPollingPolicy.isNearDockEdge(CGPoint(x: -500, y: 500), screens: screens))
        #expect(!DockPreviewPollingPolicy.isNearDockEdge(CGPoint(x: 2000, y: 10), screens: screens))
    }
}
