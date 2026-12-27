import AppKit
import ComposableArchitecture
import Testing
@testable import AppFeature

@MainActor
struct OnlyControlWindowTests {
    // An inert store: the shared window's live one reacts to notifications that other tests post.
    private let window: NSWindow = OnlyControlWindow(store: Store(initialState: .init()) { EmptyReducer() })

    /// OnlySwitch launches as `.regular`, so a plain `NSWindow` never shows over another app's full-screen Space.
    @Test func theWindowIsANonactivatingPanel() {
        #expect(window is NSPanel)
        #expect(window.styleMask.contains(.nonactivatingPanel))
    }

    @Test func theWindowFollowsTheActiveSpaceIncludingFullScreenOnes() {
        #expect(window.collectionBehavior.isSuperset(of: [.moveToActiveSpace, .canJoinAllApplications, .fullScreenAuxiliary]))
        #expect(window.collectionBehavior.contains(.fullScreenPrimary) == false)
    }

    @Test func theWindowStaysOpenWithoutActivationAndTakesTheKeyboard() {
        #expect(window.hidesOnDeactivate == false)
        #expect(window.canBecomeKey)
    }

    @Test(arguments: [true, false])
    func screenshotPresentationLeavesKeyboardInFrontApp(inFullScreen: Bool) {
        var effects: [String] = []
        OnlyControlWindow.reveal(
            takesKeyboard: false, inFullScreen: inFullScreen,
            activate: { effects.append("activate") }, makeKeyAndOrderFront: { effects.append("key") },
            orderFrontRegardless: { effects.append("front") }
        )
        #expect(effects == ["front"])
    }

    @Test func keyboardPresentationKeepsTheFullScreenSpace() {
        var effects: [String] = []
        OnlyControlWindow.reveal(
            takesKeyboard: true, inFullScreen: true,
            activate: { effects.append("activate") }, makeKeyAndOrderFront: { effects.append("key") },
            orderFrontRegardless: { effects.append("front") }
        )
        #expect(effects == ["key", "front"])
    }
}
