import AppKit
import Testing
@testable import AppFeature

struct OnlyControlWindowLevelTests {
    @Test @MainActor func globalStatusClickBeforeActionDoesNotConsumeToggle() throws {
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 200, height: 100),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let button = NSView(frame: NSRect(x: 40, y: 20, width: 20, height: 20))
        window.contentView?.addSubview(button)
        let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
        func event(_ point: NSPoint, type: NSEvent.EventType = .leftMouseDown) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                             windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        }
        let statusClick = try event(NSPoint(x: rect.midX, y: rect.midY))
        let outsideClick = try event(NSPoint(x: rect.maxX + 5, y: rect.midY))
        var showing = false
        var effects: [String] = []
        func global(_ event: NSEvent, prevented: Bool = false) {
            StatusBarController.handleOutsideClick(event, statusButton: button, isShowing: showing,
                                                   preventsDismissal: prevented) {
                effects.append("outsideHide")
                showing = false
            }
        }
        func action() {
            OnlyControlWindow.performClick(isShowing: showing, onActiveSpace: true, order: .front, hasModal: false,
                show: { effects.append("show"); showing = true },
                hide: { effects.append("hide"); showing = false }, focusModal: { effects.append("modal") })
        }
        global(statusClick)
        action()
        global(statusClick)
        action()
        #expect(effects == ["show", "hide"])
        action()
        global(try event(NSPoint(x: rect.midX, y: rect.midY), type: .rightMouseDown))
        #expect(showing)
        global(outsideClick, prevented: true)
        #expect(showing)
        global(outsideClick)
        #expect(!showing)
        #expect(effects == ["show", "hide", "show", "outsideHide"])

        showing = true
        let centerInWindow = window.convertPoint(fromScreen: NSPoint(x: rect.midX, y: rect.midY))
        let windowStatusEvent = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: centerInWindow,
            modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 2, clickCount: 1, pressure: 1))
        #expect(windowStatusEvent.window === window)
        global(windowStatusEvent)
        #expect(showing)
        let pointInWindow = window.convertPoint(fromScreen: NSPoint(x: rect.maxX + 5, y: rect.midY))
        let windowEvent = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: pointInWindow,
            modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 2, clickCount: 1, pressure: 1))
        #expect(windowEvent.window === window)
        global(windowEvent)
        #expect(!showing)
    }

    private func entry(_ id: Int, _ frame: CGRect, layer: Int = 0, alpha: Double = 1, owner: Int = 1) -> [String: Any] {
        [kCGWindowNumber as String: id, kCGWindowBounds as String: frame.dictionaryRepresentation as NSDictionary,
         kCGWindowLayer as String: layer, kCGWindowAlpha as String: alpha, kCGWindowOwnerPID as String: owner]
    }

    @Test @MainActor func snapshotRoutesClickAndOrderingEffects() {
        let frame = CGRect(x: 20, y: 30, width: 100, height: 100)
        let own = entry(42, frame, owner: 7)
        let covered = entry(2, frame, owner: 8)
        let sameProcess = entry(3, frame, owner: 7)
        let distant = entry(4, CGRect(x: 500, y: 500, width: 20, height: 20))
        let floating = entry(5, frame, layer: Int(NSWindow.Level.floating.rawValue))
        let invisible = entry(6, frame, alpha: 0)
        func order(_ windows: [[String: Any]]?) -> OnlyControlWindowOrder {
            OnlyControlWindowOrder.resolve(snapshot: windows, windowNumber: 42)
        }
        #expect(order([own]) == .front)
        #expect(order([covered, own]) == .covered)
        #expect(order([sameProcess, own]) == .covered)
        #expect(OnlyControlWindowOrder.resolve(snapshot: [sameProcess, own], windowNumber: 42,
                                               childWindowNumbers: [3]) == .front)
        #expect(order([distant, floating, invisible, own]) == .front)
        #expect(order([own, covered]) == .front)
        #expect(order([entry(9, CGRect(x: 120, y: 30, width: 10, height: 10)), own]) == .front)
        #expect(order([entry(9, CGRect(x: 30, y: 30, width: 0, height: 10)), own]) == .front)
        #expect(order([entry(9, CGRect(x: -90, y: -90, width: 20, height: 20)),
                       entry(42, CGRect(x: -100, y: -100, width: 20, height: 20))]) == .covered)
        #expect(order([covered]) == .missing)
        #expect(order(nil) == .unknown)
        #expect(order([[kCGWindowNumber as String: 42]]) == .unknown)

        var effects: [String] = []
        func click(_ showing: Bool, _ order: OnlyControlWindowOrder, modal: Bool = false) {
            OnlyControlWindow.performClick(isShowing: showing, onActiveSpace: true, order: order, hasModal: modal,
                show: { effects.append("show") }, hide: { effects.append("hide") },
                focusModal: { effects.append("modal") })
        }
        click(false, order([own]))
        click(true, order([own]))
        click(true, order([covered, own]))
        click(true, order([own]), modal: true)
        click(true, order(nil))
        click(true, order([covered]))
        #expect(effects == ["show", "hide", "show", "modal", "show", "show"])

        effects = []
        OnlyControlWindow.reveal(activate: { effects.append("activate") },
            makeKeyAndOrderFront: { effects.append("key") }, orderFrontRegardless: { effects.append("front") })
        #expect(effects == ["activate", "key", "front"])
    }

    @Test @MainActor func clickOnAnotherSpaceRecallsEvenWhenWindowOrderIsFront() {
        var effects: [String] = []
        func click(onActiveSpace: Bool, modal: Bool = false) {
            OnlyControlWindow.performClick(isShowing: true, onActiveSpace: onActiveSpace, order: .front, hasModal: modal,
                show: { effects.append("show") }, hide: { effects.append("hide") },
                focusModal: { effects.append("modal") })
        }
        click(onActiveSpace: false)
        click(onActiveSpace: true)
        click(onActiveSpace: false, modal: true)
        #expect(effects == ["show", "hide", "modal"])
    }

    @Test func pendingActivationOrderingIsOneShotAndCancelledByHideOrModal() {
        var ordering = OnlyControlActivationOrdering()
        ordering.begin(isActive: false)
        let first = ordering.consume(isShowing: true, hasModal: false)
        #expect(first)
        let repeated = ordering.consume(isShowing: true, hasModal: false)
        #expect(repeated == false)
        ordering.begin(isActive: false)
        ordering.cancel()
        let cancelled = ordering.consume(isShowing: true, hasModal: false)
        #expect(cancelled == false)
        ordering.begin(isActive: false)
        let hidden = ordering.consume(isShowing: false, hasModal: false)
        #expect(hidden == false)
        ordering.begin(isActive: false)
        let modal = ordering.consume(isShowing: true, hasModal: true)
        #expect(modal == false)
        ordering.begin(isActive: false)
        ordering.begin(isActive: true)
        let superseded = ordering.consume(isShowing: true, hasModal: false)
        #expect(superseded == false)
    }

    @Test @MainActor func recallDoesNotRepeatShowLifecycle() {
        var showing = false
        var effects: [String] = []
        func show() {
            StatusBarController.showControlWindow(wasShowing: showing, show: {
                effects.append(showing ? "reveal" : "show")
                showing = true
            }, didShow: { effects.append("notification") })
        }
        func hide() { effects.append("hide"); showing = false }
        func click(_ order: OnlyControlWindowOrder) {
            OnlyControlWindow.performClick(isShowing: showing, onActiveSpace: true, order: order, hasModal: false,
                show: show, hide: hide, focusModal: { effects.append("modal") })
        }
        click(.missing)
        click(.covered)
        click(.front)
        click(.missing)
        #expect(effects == ["show", "notification", "reveal", "hide", "show", "notification"])
    }

    @Test @MainActor func controlWindowJoinsFullScreenSpacesAndAcceptsKeyboardFocus() {
        let window = OnlyControlWindow.shared

        #expect(window.collectionBehavior.contains(.moveToActiveSpace))
        #expect(window.collectionBehavior.contains(.canJoinAllSpaces) == false)
        #expect(window.collectionBehavior.contains(.canJoinAllApplications))
        #expect(window.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(window.collectionBehavior.contains(.fullScreenPrimary) == false)
        #expect(window.canBecomeKey)
    }

    @Test @MainActor func controlWindowStaysBelowFloatingAndModalPanels() {
        let window = OnlyControlWindow.shared

        #expect(window.level == .normal)
        #expect(window.level.rawValue < NSWindow.Level.floating.rawValue)
        #expect(window.level.rawValue < NSWindow.Level.modalPanel.rawValue)
    }
}
