import OSLog
import AppKit
import ComposableArchitecture
import Extensions
import Observation
import SwiftUI

struct DockPreviewScreenFrame: Equatable, Sendable {
    let frame: CGRect
    let visibleFrame: CGRect
}

@MainActor
final class DockPreviewPanelController: NSObject {
    private let store: StoreOf<DockPreviewFeature>
    private let panel: DockPreviewPanel
    private let updatePreviewFrame: @MainActor (CGRect?) -> Void
    private var isObserving = false
    private var diagnosticState = DockPreviewDiagnosticDeduplicator<String>()

    init(
        store: StoreOf<DockPreviewFeature>,
        updatePreviewFrame: @escaping @MainActor (CGRect?) -> Void
    ) {
        self.store = store
        self.updatePreviewFrame = updatePreviewFrame
        panel = DockPreviewPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()
        panel.backgroundColor = .clear
        panel.isOpaque = false
        if #available(macOS 26.0, *) {
            // Glass supplies its own depth; a window shadow adds an offset contour.
            panel.hasShadow = false
        } else {
            panel.hasShadow = true
        }
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentViewController = NSHostingController(rootView: DockPreviewView(store: store))
    }

    func start() {
        guard !isObserving else { return }
        isObserving = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(layoutChanged), name: DockPreviewLayoutSettings.didChange, object: nil
        )
        render()
    }

    func stop() {
        isObserving = false
        NotificationCenter.default.removeObserver(self, name: DockPreviewLayoutSettings.didChange, object: nil)
        diagnosticState.reset()
        panel.orderOut(nil)
        updatePreviewFrame(nil)
    }

    @objc private func layoutChanged() { render() }

    private func render() {
        guard isObserving else { return }
        let (preview, status, showPermissionHelp) = withObservationTracking {
            (store.preview, store.status, store.showPermissionHelp)
        } onChange: { [weak self] in
            Task { @MainActor in self?.render() }
        }

        if showPermissionHelp {
            store.send(.permissionHelpPresented)
            panel.orderOut(nil)
            updatePreviewFrame(nil)
            let alert = NSAlert()
            alert.messageText = "Dock Preview".localized()
            alert.informativeText = "Dock Preview requires Accessibility and Screen Recording permissions.".localized()
            alert.addButton(withTitle: "Open System Settings".localized())
            alert.addButton(withTitle: "Cancel".localized())
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
            }
        }

        let diagnostic = "preview=\(preview != nil) settled=\(preview?.isPositionSettled ?? false) presentable=\(preview.map { Self.isPresentable($0, status: status) } ?? false)"
        if diagnosticState.accepts(diagnostic) { Logger.dockPreview.info("panel \(diagnostic, privacy: .public)") }
        guard let preview, Self.isPresentable(preview, status: status) else {
            panel.orderOut(nil)
            updatePreviewFrame(nil)
            return
        }

        let size = Self.size(for: preview, status: status, layout: DockPreviewLayout(width: DockPreviewLayoutSettings.shared.width))
        let frame = Self.frame(
            size: size,
            item: preview.itemFrame,
            visibleScreen: Self.currentVisibleScreen(
                for: preview.itemFrame,
                fallback: preview.screenFrame
            )
        )
        // Keep glass rendering away from the transparent window's backing edge.
        let inset = DockPreviewView.renderingInset
        panel.setFrame(frame.insetBy(dx: -inset, dy: -inset), display: true)
        updatePreviewFrame(frame)
        panel.makeKeyAndOrderFront(nil)
    }

    static func isPresentable(
        _ preview: DockPreviewFeature.State.Preview,
        status: DockPreviewFeature.State.Status
    ) -> Bool {
        // Never place the panel from a Dock frame that may still be animating.
        preview.isPositionSettled &&
            (!preview.windows.isEmpty || status == .captureFailed || preview.mediaPlayer != nil)
    }

    static func size(
        for preview: DockPreviewFeature.State.Preview,
        status: DockPreviewFeature.State.Status,
        layout: DockPreviewLayout = DockPreviewLayout(width: DockPreviewLayout.defaultWidth)
    ) -> CGSize {
        let hasMedia = preview.mediaPlayer != nil
        guard !preview.windows.isEmpty else {
            guard status == .captureFailed else { return CGSize(width: 240, height: 52) }
            return CGSize(width: 240, height: hasMedia ? 52 + DockPreviewView.mediaControlsHeight : 52)
        }
        let itemWidth = layout.thumbnailSize.width + 10
        let width = min(CGFloat(preview.windows.count) * itemWidth + 24, 4 * itemWidth + 24)
        var height: CGFloat = layout.thumbnailSize.height + (status == .activationFailed ? 78 : 52)
        if hasMedia { height += DockPreviewView.mediaControlsHeight }
        return CGSize(width: width, height: height)
    }

    static func frame(size: CGSize, item: CGRect, visibleScreen: CGRect) -> CGRect {
        let size = CGSize(
            width: min(size.width, visibleScreen.width),
            height: min(size.height, visibleScreen.height)
        )
        let gap: CGFloat = 8
        let bottomDistance = abs(item.midY - visibleScreen.minY)
        let leftDistance = abs(item.midX - visibleScreen.minX)
        let rightDistance = abs(item.midX - visibleScreen.maxX)
        let isLeftDock = item.maxX <= visibleScreen.minX ||
            (leftDistance < bottomDistance && leftDistance < rightDistance)
        let isRightDock = item.minX >= visibleScreen.maxX ||
            (rightDistance < bottomDistance && rightDistance < leftDistance)

        var origin: CGPoint
        if isLeftDock {
            origin = CGPoint(x: item.maxX + gap, y: item.midY - size.height / 2)
        } else if isRightDock {
            origin = CGPoint(x: item.minX - size.width - gap, y: item.midY - size.height / 2)
        } else {
            origin = CGPoint(x: item.midX - size.width / 2, y: item.maxY + gap)
        }

        origin.x = min(max(origin.x, visibleScreen.minX), visibleScreen.maxX - size.width)
        origin.y = min(max(origin.y, visibleScreen.minY), visibleScreen.maxY - size.height)
        return CGRect(origin: origin, size: size)
    }

    static func currentVisibleScreen(for item: CGRect, fallback: CGRect) -> CGRect {
        resolvedVisibleScreen(
            for: item,
            fallback: fallback,
            screens: NSScreen.screens.map {
                DockPreviewScreenFrame(frame: $0.frame, visibleFrame: $0.visibleFrame)
            }
        )
    }

    static func resolvedVisibleScreen(
        for item: CGRect,
        fallback: CGRect,
        screens: [DockPreviewScreenFrame]
    ) -> CGRect {
        let itemCenter = CGPoint(x: item.midX, y: item.midY)
        return screens.first(where: { $0.frame.contains(itemCenter) })?.visibleFrame ?? fallback
    }
}

private final class DockPreviewPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
