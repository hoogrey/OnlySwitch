import AppKit
import Testing
@testable import AppFeature

@MainActor
struct DisplayShadeControllerTests {
    private let frame = NSRect(x: 10, y: 20, width: 800, height: 600)

    @Test func shadeUsesTransparentClickThroughPanelWithBlackContent() throws {
        var presented: [NSPanel] = []
        let controller = DisplayShadeController(screenFrame: { _ in self.frame }, present: { presented.append($0) })

        #expect(controller.apply(0.375, to: 1))
        let panel = try #require(presented.first)
        let view = try #require(panel.contentView)
        #expect(panel.frame == frame)
        #expect(panel.isOpaque == false)
        #expect(panel.backgroundColor == .clear)
        #expect(panel.alphaValue == 1)
        #expect(view.alphaValue == 0.625)
        #expect(view.layer?.backgroundColor == NSColor.black.cgColor)
        #expect(panel.ignoresMouseEvents)
        #expect(panel.level.rawValue == Int(CGShieldingWindowLevel()))
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(controller.factor(for: 1) == 0.375)
    }

    @Test func reusesPanelAndRestoresBrightness() throws {
        var presented: [NSPanel] = []
        let controller = DisplayShadeController(screenFrame: { _ in self.frame }, present: { presented.append($0) })

        #expect(controller.apply(0.5, to: 1))
        #expect(controller.apply(0.25, to: 1))
        #expect(presented.count == 2)
        let first = try #require(presented.first)
        let last = try #require(presented.last)
        #expect(first === last)
        #expect(last.alphaValue == 1)
        #expect(last.contentView?.alphaValue == 0.75)
        #expect(controller.apply(1, to: 1))
        #expect(controller.factor(for: 1) == 1)
        #expect(controller.apply(0.5, to: 1))
        #expect(presented.last !== first)
        controller.reset()
        #expect(controller.factor(for: 1) == 1)
    }

    @Test func rejectsInvalidInputsAndClampsLowValues() {
        var presented: [NSPanel] = []
        let controller = DisplayShadeController(screenFrame: { $0 == 1 ? self.frame : nil }, present: { presented.append($0) })

        #expect(controller.apply(.nan, to: 1) == false)
        #expect(controller.apply(.infinity, to: 1) == false)
        #expect(controller.apply(0.5, to: 2) == false)
        #expect(presented.isEmpty)
        #expect(controller.apply(-1, to: 1))
        #expect(controller.factor(for: 1) == 0)
        #expect(presented.last?.contentView?.alphaValue == 1)
        #expect(controller.apply(2, to: 1))
        #expect(controller.factor(for: 1) == 1)
    }
}
