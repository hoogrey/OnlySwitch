import AppKit

/// A shade never changes gamma/calibration, intercepts input, or survives process exit.
@MainActor
final class DisplayShadeController {
    private var panels: [CGDirectDisplayID: NSPanel] = [:]
    private var factors: [CGDirectDisplayID: Double] = [:]
    private let screenFrame: (CGDirectDisplayID) -> NSRect?
    private let present: (NSPanel) -> Void

    init(
        screenFrame: @escaping (CGDirectDisplayID) -> NSRect? = { id in
            NSScreen.screens.first(where: { $0.displayID == id })?.frame
        },
        present: @escaping (NSPanel) -> Void = { $0.orderFrontRegardless() }
    ) {
        self.screenFrame = screenFrame
        self.present = present
    }

    func factor(for id: CGDirectDisplayID) -> Double { factors[id] ?? 1 }

    func apply(_ factor: Double, to id: CGDirectDisplayID) -> Bool {
        guard factor.isFinite, let frame = screenFrame(id) else { return false }
        guard factor < 0.999 else { remove(id); return true }
        let panel: NSPanel
        if let existing = panels[id] { panel = existing } else {
            panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            let content = NSView(frame: NSRect(origin: .zero, size: frame.size))
            content.wantsLayer = true
            content.layer?.backgroundColor = NSColor.black.cgColor
            panel.contentView = content
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            // Issue #240: levels inside the Space-managed range (e.g. below the menu bar) are briefly
            // dropped by WindowServer on Space/full-screen transitions, flashing the display to full
            // brightness. The shielding level sits outside that range. The panel stays click-through
            // and transmits at least 10% by default, so menu/status UI remains usable, just dimmed.
            panel.level = .init(rawValue: Int(CGShieldingWindowLevel()))
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panels[id] = panel
        }
        let clampedFactor = max(0, min(1, factor))
        factors[id] = clampedFactor
        // Keep window alpha at 1 so macOS retains the shade during Spaces transitions.
        panel.contentView?.alphaValue = 1 - clampedFactor
        panel.setFrame(frame, display: true)
        present(panel)
        return true
    }

    func remove(_ id: CGDirectDisplayID) {
        panels.removeValue(forKey: id)?.orderOut(nil)
        factors.removeValue(forKey: id)
    }
    func reset() {
        panels.values.forEach { $0.orderOut(nil) }
        panels.removeAll(); factors.removeAll()
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0 }
}
