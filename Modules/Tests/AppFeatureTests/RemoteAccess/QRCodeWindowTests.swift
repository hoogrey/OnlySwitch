import AppKit
import Testing
@testable import AppFeature

@MainActor
struct QRCodeWindowTests {
    @Test
    func qrCodeWindowAppearsAboveExistingPanelsAndDemotesWhenFocusEnds() throws {
        let app = NSApplication.shared
        let frame = NSRect(x: 80, y: 80, width: 320, height: 240)
        let coveringPanel = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        let qrCodeWindow = QRCodeWindow(
            contentRect: frame,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        coveringPanel.isReleasedWhenClosed = false
        qrCodeWindow.isReleasedWhenClosed = false
        defer {
            qrCodeWindow.close()
            coveringPanel.close()
        }
        coveringPanel.level = .mainMenu
        coveringPanel.orderFrontRegardless()

        qrCodeWindow.bringToFront()

        #expect(qrCodeWindow.level == .mainMenu)
        #expect(qrCodeWindow.isVisible)
        #expect(qrCodeWindow.canBecomeKey)
        let orderedWindows = app.orderedWindows
        let qrCodeIndex = try #require(orderedWindows.firstIndex { $0 === qrCodeWindow })
        let coveringIndex = try #require(orderedWindows.firstIndex { $0 === coveringPanel })
        #expect(qrCodeIndex < coveringIndex,
                "The QR code window must appear above an existing OnlySwitch panel at the same level.")

        qrCodeWindow.resignKey()
        #expect(qrCodeWindow.level == .normal)

        qrCodeWindow.bringToFront()
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: app)
        #expect(qrCodeWindow.level == .normal,
                "App deactivation must demote the window even if it never became key.")

        qrCodeWindow.bringToFront()
        qrCodeWindow.close()
        #expect(qrCodeWindow.level == .normal)
        #expect(qrCodeWindow.isVisible == false)
    }
}
