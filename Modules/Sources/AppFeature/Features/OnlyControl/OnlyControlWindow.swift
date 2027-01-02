//
//  OnlyControlWindow.swift
//  OnlySwitch
//

import AppKit
import ComposableArchitecture
import Extensions
import OSLog
import SwiftUI

@MainActor
final class OnlyControlWindow: NSPanel, NSWindowDelegate {
    private(set) static var existing: OnlyControlWindow?
    static var shared: OnlyControlWindow {
        if let existing { return existing }
        let window = OnlyControlWindow(store: .init(initialState: .init()) {
            OnlyControlReducer()
        } withDependencies: {
            $0.systemMonitor = MacSystemMonitorCollector.liveClient(includeBatteryHealth: true)
            $0.nowPlaying = .appLive
        })
        existing = window
        return window
    }

    private static let contentSize = NSSize(width: 820, height: 620)
    private static let frameAutosaveName = "OnlyControlWindow"

    private(set) var isShowing = false
    var onVisibilityChanged: ((Bool) -> Void)?
    var outsideClickExclusionWindowNumbers = Set<Int>()
    var statusBarWindowNumber: Int?
    /// A press on a menu bar item that opens, switches or closes this window itself.
    var isOwnStatusItemClick: ((NSEvent) -> Bool)?

    private let onlyControlStore: StoreOf<OnlyControlReducer>
    var preventsOutsideClickDismissal: Bool {
        // Editing the layout must not be lost to a stray click while dragging modules from the gallery.
        NSApp.modalWindow != nil || attachedSheet != nil || onlyControlStore.layout.isEditing || !onlyControlStore.selectedSection.allowsOutsideClickDismissal(
            screenshotsAutoClose: SettingsVM.shared.screenshotsStore.autoClosesWindow
        )
    }
    var selectedSection: SectionBar.Section {
        onlyControlStore.selectedSection
    }

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var hideTask: Task<Void, Never>?
    private var activationOrdering = OnlyControlActivationOrdering()

    override var canBecomeKey: Bool {
        true
    }

    init(store: StoreOf<OnlyControlReducer>) {
        onlyControlStore = store
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        setupWindow()
    }

    private func setupWindow() {
        let view = OnlyControlHostingView(rootView: OnlyControlView(store: onlyControlStore))
        setContentSize(Self.contentSize)
        view.frame = contentRect(forFrameRect: frame)
        view.canDrawSubviewsIntoLayer = true
        contentView = view

        isMovable = true
        collectionBehavior = [.participatesInCycle, .moveToActiveSpace, .canJoinAllApplications, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        level = .normal
        ignoresMouseEvents = false
        hasShadow = true
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isMovableByWindowBackground = true
        isOpaque = false
        delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(applicationDidBecomeActive),
                                               name: NSApplication.didBecomeActiveNotification, object: NSApp)

        center()
    }

    func show(monitorsOutsideClicks: Bool = false, takesKeyboard: Bool = true) {
        hideTask?.cancel()
        hideTask = nil
        if isShowing {
            reveal(takesKeyboard: takesKeyboard)
            return
        }
        restoreFrame()
        setShowing(true)
        reveal(takesKeyboard: takesKeyboard)
        if monitorsOutsideClicks {
            startOutsideClickMonitoring()
        } else {
            stopOutsideClickMonitoring()
        }
        onlyControlStore.send(.showControl)
    }

    func hide(completion: (() -> Void)? = nil) {
        activationOrdering.cancel()
        Logger.statusBar.info("OnlyControl hide requested showing=\(self.isShowing, privacy: .public)")
        guard isShowing else {
            completion?()
            return
        }

        setShowing(false)
        stopOutsideClickMonitoring()
        onlyControlStore.send(.hideControl)

        hideTask?.cancel()
        hideTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(510))
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.close()
            self.hideTask = nil
            completion?()
        }
    }

    func toggle(monitorsOutsideClicks: Bool = false) {
        performClick(show: { self.show(monitorsOutsideClicks: monitorsOutsideClicks) }, hide: { self.hide() })
    }

    func performClick(show: () -> Void, hide: () -> Void) {
        let modal = NSApp.modalWindow ?? attachedSheet
        let order: OnlyControlWindowOrder = isShowing && modal == nil
            ? OnlyControlWindowOrder.current(windowNumber: windowNumber, childWindowNumbers: descendantWindowNumbers) : .unknown
        let onActiveSpace = isOnActiveSpace
        let action = modal != nil ? "modal" : (isShowing && onActiveSpace && order == .front ? "hide" : "show")
        Logger.statusBar.info("OnlyControl click action=\(action, privacy: .public) showing=\(self.isShowing, privacy: .public) order=\(order.rawValue, privacy: .public) onActiveSpace=\(onActiveSpace, privacy: .public) visible=\(self.isVisible, privacy: .public) active=\(NSApp.isActive, privacy: .public) key=\(self.isKeyWindow, privacy: .public)")
        Self.performClick(
            isShowing: isShowing, onActiveSpace: onActiveSpace, order: order, hasModal: modal != nil,
            show: show, hide: hide,
            focusModal: {
                self.activationOrdering.cancel()
                NSApp.activate()
                modal?.makeKeyAndOrderFront(nil)
                modal?.orderFrontRegardless()
            }
        )
    }

    private var descendantWindowNumbers: Set<Int> {
        func descendants(of window: NSWindow) -> Set<Int> {
            (window.childWindows ?? []).reduce(into: Set<Int>()) { numbers, child in
                numbers.insert(child.windowNumber)
                numbers.formUnion(descendants(of: child))
            }
        }
        return descendants(of: self)
    }

    static func performClick(
        isShowing: Bool, onActiveSpace: Bool, order: OnlyControlWindowOrder, hasModal: Bool,
        show: () -> Void, hide: () -> Void, focusModal: () -> Void
    ) {
        if hasModal {
            focusModal()
        } else if isShowing && onActiveSpace && order == .front {
            hide()
        } else {
            show()
        }
    }

    private func reveal(takesKeyboard: Bool) {
        let inFullScreen = NSApp.currentSystemPresentationOptions.contains(.fullScreen)
        activationOrdering.cancel()
        Self.reveal(
            takesKeyboard: takesKeyboard, inFullScreen: inFullScreen,
            activate: {
                self.activationOrdering.begin(isActive: NSApp.isActive)
                NSApp.activate()
            },
            makeKeyAndOrderFront: { self.makeKeyAndOrderFront(nil) },
            orderFrontRegardless: { self.orderFrontRegardless() }
        )
        Logger.statusBar.info("OnlyControl reveal requested orderFrontRegardless")
    }

    @objc private func applicationDidBecomeActive() {
        guard activationOrdering.consume(isShowing: isShowing,
                                         hasModal: NSApp.modalWindow != nil || attachedSheet != nil) else { return }
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }

    static func reveal(
        takesKeyboard: Bool = true, inFullScreen: Bool = false,
        activate: () -> Void, makeKeyAndOrderFront: () -> Void, orderFrontRegardless: () -> Void
    ) {
        if takesKeyboard {
            // Activating the app can switch away from another app's full-screen Space.
            if !inFullScreen { activate() }
            makeKeyAndOrderFront()
        }
        orderFrontRegardless()
    }

    private func setShowing(_ newValue: Bool) {
        guard isShowing != newValue else { return }
        isShowing = newValue
        onVisibilityChanged?(newValue)
    }

    private func restoreFrame() {
        let restoredSavedFrame = setFrameUsingName(Self.frameAutosaveName)
        setContentSize(Self.contentSize)
        guard let screen = screenContainingWindow ?? NSScreen.main else {
            center()
            setFrameAutosaveName(Self.frameAutosaveName)
            return
        }

        if restoredSavedFrame {
            setFrame(constrainFrameRect(frame, to: screen), display: false)
        } else {
            center()
        }

        setFrameAutosaveName(Self.frameAutosaveName)
    }

    private var screenContainingWindow: NSScreen? {
        NSScreen.screens.first { $0.visibleFrame.intersects(frame) }
    }

    private func startOutsideClickMonitoring() {
        guard globalMouseMonitor == nil, localMouseMonitor == nil else { return }

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            // Read now: the item can move before the task runs.
            guard MainActor.assumeIsolated({ self?.isOwnStatusItemClick?(event) != true }) else { return }
            Task { @MainActor in
                self?.dismissForOutsideClick()
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            guard MainActor.assumeIsolated({ self?.isOwnStatusItemClick?(event) != true }) else { return event }
            Task { @MainActor in
                self?.handleLocalMouseDown(event)
            }
            return event
        }
    }

    private func stopOutsideClickMonitoring() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
    }

    private func handleLocalMouseDown(_ event: NSEvent) {
        // A confirmation sheet of this window has its own window number.
        guard event.windowNumber != windowNumber, event.window?.sheetParent !== self,
              event.windowNumber != statusBarWindowNumber,
              !outsideClickExclusionWindowNumbers.contains(event.windowNumber) else {
            return
        }
        dismissForOutsideClick()
    }

    private func dismissForOutsideClick() {
        Logger.statusBar.info("OnlyControl own outside monitor prevented=\(self.preventsOutsideClickDismissal, privacy: .public)")
        guard !preventsOutsideClickDismissal else { return }
        hide()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        true
    }
}

/// Tracks the one ordering request that may be completed when the app becomes active.
struct OnlyControlActivationOrdering {
    private var pending = false

    mutating func begin(isActive: Bool) { pending = !isActive }
    mutating func cancel() { pending = false }

    mutating func consume(isShowing: Bool, hasModal: Bool) -> Bool {
        let shouldOrder = pending && isShowing && !hasModal
        pending = false
        return shouldOrder
    }
}

/// Lets AppKit handle window movement for every non-control portion of the
/// hosting hierarchy. Native controls and scroll views still receive their
/// normal events before the background drag behavior applies.
private final class OnlyControlHostingView: NSHostingView<OnlyControlView> {
    override var mouseDownCanMoveWindow: Bool { true }
}
