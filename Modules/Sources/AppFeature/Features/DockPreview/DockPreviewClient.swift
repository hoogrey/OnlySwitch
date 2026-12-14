import OSLog
import ApplicationServices
import AppKit
import CoreGraphics
import Dependencies
import Extensions
import ScreenCaptureKit

struct DockPreviewClient: Sendable {
    var authorizationStatus: @MainActor @Sendable () -> DockPreviewAuthorization
    var requestAuthorization: @MainActor @Sendable () -> DockPreviewAuthorization
    var hoverEvents: @MainActor @Sendable () -> AsyncStream<DockHoverEvent?>
    var windows: @MainActor @Sendable (pid_t) async throws -> [DockPreviewWindow]
    var capture: @MainActor @Sendable (DockPreviewWindow) async throws -> Data
    var activate: @MainActor @Sendable (DockPreviewWindow) async throws -> Void
    var updatePreviewFrame: @MainActor @Sendable (CGRect?) -> Void
    var isMediaPlaying: @MainActor @Sendable (DockPreviewMediaPlayer) -> Bool
    var sendMediaCommand: @MainActor @Sendable (DockPreviewMediaPlayer, DockPreviewMediaCommand) -> Void
    var persistEnabled: @MainActor @Sendable (Bool) -> Void
    var stop: @MainActor @Sendable () async -> Void
}

extension DockPreviewClient: DependencyKey, TestDependencyKey {
    static let testValue = Self(
        authorizationStatus: { .unknown },
        requestAuthorization: { .unknown },
        hoverEvents: { AsyncStream { $0.finish() } },
        windows: { _ in [] },
        capture: { _ in Data() },
        activate: { _ in },
        updatePreviewFrame: { _ in },
        isMediaPlaying: { _ in false },
        sendMediaCommand: { _, _ in },
        persistEnabled: { _ in },
        stop: {}
    )

    static let liveValue = Self(
        authorizationStatus: { DockPreviewRuntime.shared.authorizationStatus() },
        requestAuthorization: { DockPreviewRuntime.shared.requestAuthorization() },
        hoverEvents: { DockPreviewRuntime.shared.hoverEvents() },
        windows: { try await DockPreviewRuntime.shared.windows(pid: $0) },
        capture: { try await DockPreviewRuntime.shared.capture($0) },
        activate: { try await DockPreviewRuntime.shared.activate($0) },
        updatePreviewFrame: { DockPreviewRuntime.shared.updatePreviewFrame($0) },
        isMediaPlaying: { DockPreviewMediaRuntime.isPlaying($0) },
        sendMediaCommand: { DockPreviewMediaRuntime.send($1, to: $0) },
        persistEnabled: { Preferences.shared.dockPreviewEnabled = $0 },
        stop: { await DockPreviewRuntime.shared.stop() }
    )
}

extension DependencyValues {
    var dockPreview: DockPreviewClient {
        get { self[DockPreviewClient.self] }
        set { self[DockPreviewClient.self] = newValue }
    }
}

@MainActor
private final class DockPreviewRuntime {
    static let shared = DockPreviewRuntime()

    private var diagnostics = DockPreviewDiagnostics()
    private var windowsRequestGeneration: UInt64 = 0
    private var observationTask: Task<Void, Never>?
    private var activationTargets: [CGWindowID: AXUIElement] = [:]
    /// Windows from the latest listing, reused by captures to skip a second
    /// `SCShareableContent` query per thumbnail.
    private var shareableWindows: [CGWindowID: SCWindow] = [:]
    private var previousActivationTargets: [CGWindowID: AXUIElement] = [:]
    private var previousShareableWindows: [CGWindowID: SCWindow] = [:]
    private var lastHover: DockHoverEvent?
    private var previewFrame: CGRect?
    private var pendingExitSince: ContinuousClock.Instant?

    private init() {}

    func authorizationStatus() -> DockPreviewAuthorization {
        let status = DockPreviewAuthorization(accessibility: AXIsProcessTrusted(), screenRecording: CGPreflightScreenCaptureAccess())
        diagnostics.authorization(status)
        return status
    }

    func requestAuthorization() -> DockPreviewAuthorization {
        let accessibility = AXIsProcessTrustedWithOptions(
            ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        )
        let screenRecording = CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
        return .init(accessibility: accessibility, screenRecording: screenRecording)
    }

    func hoverEvents() -> AsyncStream<DockHoverEvent?> {
        observationTask?.cancel()
        lastHover = nil
        diagnostics.reset()

        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task { @MainActor [weak self] in
                defer { continuation.finish() }
                var stabilizer = DockHoverStabilizer()
                var polling = DockPreviewPollingPolicy()
                while !Task.isCancelled {
                    let appKitPointer = NSEvent.mouseLocation
                    let nearDock = DockPreviewPollingPolicy.isNearDockEdge(appKitPointer, screens: NSScreen.screens.map(\.frame))
                    let directHit = nearDock ? self?.dockHover(at: CGEvent(source: nil)?.location) : nil
                    let event = self?.resolvedHover(dockHover: directHit)
                    self?.lastHover = event
                    if case let .changed(event) = stabilizer.update(
                        event,
                        isDirectHit: directHit != nil
                    ) {
                        self?.diagnostics.hover(event)
                        continuation.yield(event)
                    }
                    do {
                        try await Task.sleep(for: polling.interval(pointer: appKitPointer, nearDock: nearDock, hasHover: event != nil))
                    } catch {
                        return
                    }
                }
            }
            observationTask = task
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    func windows(pid: pid_t) async throws -> [DockPreviewWindow] {
        windowsRequestGeneration &+= 1
        let generation = windowsRequestGeneration
        let target = DockPreviewDiagnostics.target(NSRunningApplication(processIdentifier: pid)?.bundleIdentifier)
        // Include windows on other Spaces, where running apps may still have previews.
        let content = try await SCShareableContent.excludingDesktopWindows(
            true,
            onScreenWindowsOnly: false
        )
        try Task.checkCancellation()
        guard generation == windowsRequestGeneration else { return [] }
        let owned = content.windows.filter { $0.owningApplication?.processID == pid }
        let layered = owned.filter { $0.windowLayer == 0 }
        let sized = layered.filter { $0.frame.width > 1 && $0.frame.height > 1 }
        let titled = sized.filter {
            !($0.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let axWindows = DockPreviewAccessibilityReader.read(pid: pid)
        let serverFrames = DockPreviewWindowServer.nonTransparentFrames(pid: pid)
        let sources = sized.map {
            DockPreviewWindowCandidate(frame: $0.frame, title: $0.title ?? "", isWindowServerOpaque: DockPreviewWindowServer.corroborates($0.frame, serverFrame: serverFrames[$0.windowID]), isOnScreen: $0.isOnScreen)
        }
        let axCandidates = axWindows.map {
            DockPreviewWindowCandidate(frame: $0.frame, title: $0.title, isWindowServerOpaque: true)
        }
        let appName = NSRunningApplication(processIdentifier: pid)?.localizedName ?? ""
        let matches = DockPreviewWindowSelection.select(
            sources: sources, accessibility: axCandidates, fallbackTitle: appName
        )
        let summary = DockPreviewWindowSelection.summary(
            sources: sources, accessibility: axCandidates, selected: matches.filter { $0.accessibility != nil }.count
        )
        Logger.dockPreview.info("window matching \(summary, privacy: .public)")
        diagnostics.windows(
            pid: pid, target: target, total: content.windows.count, owned: owned.count,
            layered: layered.count, sized: sized.count, titled: titled.count,
            eligible: matches.count, axCount: axWindows.count,
            matched: matches.filter { $0.accessibility != nil }.count,
            axRaw: -1, axMissing: 0, axOther: 0, axFrames: 0
        )
        if !sized.isEmpty && matches.isEmpty { throw DockPreviewFailure.windowListing }
        previousActivationTargets = activationTargets
        previousShareableWindows = shareableWindows
        activationTargets = [:]
        shareableWindows = [:]
        return matches.map { match in
            let window = sized[match.source]
            shareableWindows[window.windowID] = window
            if let index = match.accessibility {
                activationTargets[window.windowID] = axWindows[index].element
            }
            return DockPreviewWindow(
                id: window.windowID, title: match.title, pid: pid,
                frame: window.frame, isActivatable: match.accessibility != nil
            )
        }
    }

    func capture(_ window: DockPreviewWindow) async throws -> Data {
        try Task.checkCancellation()
        let source: SCWindow
        if let cached = shareableWindows[window.id] ?? previousShareableWindows[window.id],
           cached.owningApplication?.processID == window.pid {
            source = cached
        } else {
            // Match the listing so cache misses can find windows on other Spaces.
            let content = try await SCShareableContent.excludingDesktopWindows(
                true,
                onScreenWindowsOnly: false
            )
            guard let fresh = content.windows.first(where: {
                $0.windowID == window.id && $0.owningApplication?.processID == window.pid
            }) else {
                throw DockPreviewFailure.capture
            }
            source = fresh
        }

        try Task.checkCancellation()
        let filter = SCContentFilter(desktopIndependentWindow: source)
        let configuration = SCStreamConfiguration()
        let size = DockPreviewLayout(width: Preferences.shared.dockPreviewWidth).captureSize(for: source.frame.size)
        configuration.width = Int(size.width)
        configuration.height = Int(size.height)
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )
        try Task.checkCancellation()
        let content = DockPreviewImageInspection.classify(image)
        let classification = content?.rawValue ?? "unavailable"
        Logger.dockPreview.info("capture pid=\(window.pid, privacy: .private) width=\(image.width) height=\(image.height) content=\(classification, privacy: .public)")
        if content == .allTransparent { throw DockPreviewFailure.capture }
        try Task.checkCancellation()
        let representation = NSBitmapImageRep(cgImage: image)
        guard let data = representation.representation(using: .png, properties: [:]) else {
            throw DockPreviewFailure.capture
        }
        return data
    }

    func activate(_ window: DockPreviewWindow) async throws {
        guard window.isActivatable,
              let target = activationTargets[window.id] ?? previousActivationTargets[window.id],
              let application = NSRunningApplication(processIdentifier: window.pid)
        else {
            throw DockPreviewFailure.activation
        }
        var targetPID: pid_t = 0
        guard AXUIElementGetPid(target, &targetPID) == .success, targetPID == window.pid else {
            throw DockPreviewFailure.activation
        }
        guard application.activate() else {
            throw DockPreviewFailure.activation
        }
        guard AXUIElementPerformAction(target, kAXRaiseAction as CFString) == .success else {
            throw DockPreviewFailure.activation
        }
    }

    func stop() async {
        windowsRequestGeneration &+= 1
        observationTask?.cancel()
        observationTask = nil
        lastHover = nil
        previewFrame = nil
        pendingExitSince = nil
        activationTargets.removeAll(keepingCapacity: false)
        shareableWindows.removeAll(keepingCapacity: false)
        previousActivationTargets.removeAll(keepingCapacity: false)
        previousShareableWindows.removeAll(keepingCapacity: false)
    }

    func updatePreviewFrame(_ frame: CGRect?) {
        previewFrame = frame
        if frame == nil {
            pendingExitSince = nil
        }
    }

    private func resolvedHover(dockHover: DockHoverEvent?) -> DockHoverEvent? {
        if let hover = dockHover {
            pendingExitSince = nil
            return hover
        }
        guard let lastHover else { return nil }

        let pointer = NSEvent.mouseLocation
        if let previewFrame {
            let corridor = lastHover.itemFrame
                .union(previewFrame)
                .insetBy(dx: -12, dy: -12)
            if previewFrame.contains(pointer) || corridor.contains(pointer) {
                pendingExitSince = nil
                return lastHover
            }
        }

        let clock = ContinuousClock()
        guard let pendingExitSince else {
            self.pendingExitSince = clock.now
            return lastHover
        }
        return pendingExitSince.duration(to: clock.now) < .milliseconds(300) ? lastHover : nil
    }

    private func dockHover(at point: CGPoint?) -> DockHoverEvent? {
        guard let point else {
            diagnostics.stage("away")
            return nil
        }
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            diagnostics.stage("dockMissing")
            return nil
        }
        let dockElement = AXUIElementCreateApplication(dock.processIdentifier)
        var rawElement: AXUIElement?
        let hit = AXUIElementCopyElementAtPosition(
            dockElement, Float(point.x), Float(point.y), &rawElement
        )
        guard hit == .success, let hitElement = rawElement else {
            diagnostics.stage("hitError:\(hit.rawValue)")
            return nil
        }
        guard let element = dockItem(containing: hitElement) else {
            diagnostics.stage("itemMissing")
            return nil
        }
        guard axString(element, kAXSubroleAttribute as CFString) == (kAXApplicationDockItemSubrole as String) else {
            diagnostics.stage("notApplication")
            return nil
        }
        guard let url = axURL(element, kAXURLAttribute as CFString) else {
            diagnostics.stage("urlMissing")
            return nil
        }

        let normalizedURL = url.standardizedFileURL.resolvingSymlinksInPath()
        guard let application = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleURL?.standardizedFileURL.resolvingSymlinksInPath() == normalizedURL
        }) else {
            diagnostics.stage("applicationMissing")
            return nil
        }
        guard let itemFrame = axRect(element) else {
            diagnostics.stage("frameMissing")
            return nil
        }

        let mouseLocation = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: {
            NSMouseInRect(mouseLocation, $0.frame, false)
        }) else {
            diagnostics.stage("screenMissing")
            return nil
        }

        diagnostics.stage("matched:\(DockPreviewDiagnostics.target(application.bundleIdentifier))")
        return .init(
            pid: application.processIdentifier,
            appName: application.localizedName ?? url.deletingPathExtension().lastPathComponent,
            itemFrame: appKitRect(fromAccessibilityRect: itemFrame),
            screenFrame: screen.visibleFrame,
            mediaPlayer: DockPreviewMediaPlayer(bundleIdentifier: application.bundleIdentifier)
        )
    }

    private func dockItem(containing element: AXUIElement) -> AXUIElement? {
        var current = element
        for _ in 0..<6 {
            if axString(current, kAXRoleAttribute as CFString) == (kAXDockItemRole as String) {
                return current
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(
                current,
                kAXParentAttribute as CFString,
                &parent
            ) == .success,
            let parent,
            CFGetTypeID(parent) == AXUIElementGetTypeID()
            else { return nil }
            current = parent as! AXUIElement
        }
        return nil
    }

    private func axString(_ element: AXUIElement, _ attribute: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? String
    }

    private func axURL(_ element: AXUIElement, _ attribute: CFString) -> URL? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? URL
    }

    private func axRect(_ element: AXUIElement) -> CGRect? {
        var rawPosition: CFTypeRef?
        var rawSize: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            kAXPositionAttribute as CFString,
            &rawPosition
        ) == .success,
        AXUIElementCopyAttributeValue(
            element,
            kAXSizeAttribute as CFString,
            &rawSize
        ) == .success,
        let rawPosition,
        let rawSize,
        CFGetTypeID(rawPosition) == AXValueGetTypeID(),
        CFGetTypeID(rawSize) == AXValueGetTypeID()
        else { return nil }

        let positionValue = rawPosition as! AXValue
        let sizeValue = rawSize as! AXValue
        guard
        AXValueGetType(positionValue) == .cgPoint,
        AXValueGetType(sizeValue) == .cgSize
        else { return nil }

        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue, .cgPoint, &position),
              AXValueGetValue(sizeValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: position, size: size)
    }

    private func appKitRect(fromAccessibilityRect rect: CGRect) -> CGRect {
        guard let primaryHeight = NSScreen.screens.first?.frame.maxY else { return rect }
        return CGRect(
            x: rect.minX,
            y: primaryHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }
}
