#if os(macOS)
import AppKit
import SwiftUI

/// The settings NSWindow retains its content when closed and can reopen it.
struct TailscaleWindowObserver: NSViewRepresentable {
    let onVisibilityChange: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.onVisibilityChange = onVisibilityChange
        return view
    }

    func updateNSView(_ view: ObserverView, context: Context) {
        view.onVisibilityChange = onVisibilityChange
    }

    final class ObserverView: NSView {
        var onVisibilityChange: (@MainActor (Bool) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(windowClosed), name: NSWindow.willCloseNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(windowOpened), name: NSWindow.didBecomeKeyNotification, object: window)
            // Defer state changes until SwiftUI has completed its view update.
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                self.onVisibilityChange?(window.isVisible)
            }
        }

        @objc private func windowClosed() { onVisibilityChange?(false) }
        @objc private func windowOpened() { onVisibilityChange?(true) }

        deinit { NotificationCenter.default.removeObserver(self) }
    }
}
#endif
