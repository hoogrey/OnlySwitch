import ApplicationServices
import CoreGraphics
import Extensions
import Foundation
import OSLog

struct DockPreviewAccessibilityWindow {
    let element: AXUIElement
    let title: String
    let frame: CGRect
}

@MainActor
enum DockPreviewAccessibilityReader {
    static func read(pid: pid_t) -> [DockPreviewAccessibilityWindow] {
        let app = AXUIElementCreateApplication(pid)
        var collected: [AXUIElement] = []
        func add(_ elements: [AXUIElement], path: String, error: AXError) {
            let before = collected.count
            if error == .success {
                for element in elements.prefix(64) {
                    guard collected.count < 64 else { break }
                    if !collected.contains(where: { CFEqual($0, element) }) { collected.append(element) }
                }
            }
            Logger.dockPreview.info("ax path=\(path, privacy: .public) error=\(error.rawValue) raw=\(error == .success ? elements.count : 0) newUnique=\(collected.count - before)")
        }
        var raw: CFTypeRef?
        let windowsError = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &raw)
        add((raw as? [AXUIElement]).map { Array($0.prefix(64)) } ?? [], path: "windows", error: windowsError)
        var count: CFIndex = 0
        let countError = AXUIElementGetAttributeValueCount(app, kAXWindowsAttribute as CFString, &count)
        var page: CFArray?
        let pageError = countError == .success && count > 0
            ? AXUIElementCopyAttributeValues(app, kAXWindowsAttribute as CFString, 0, min(count, 64), &page)
            : countError
        Logger.dockPreview.info("ax path=count error=\(countError.rawValue) raw=\(count)")
        add(page as? [AXUIElement] ?? [], path: "paged", error: pageError)
        for (attribute, path) in [(kAXMainWindowAttribute, "main"), (kAXFocusedWindowAttribute, "focused")] {
            var value: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(app, attribute as CFString, &value)
            let elements: [AXUIElement]
            if let value, CFGetTypeID(value) == AXUIElementGetTypeID() { elements = [unsafeDowncast(value, to: AXUIElement.self)] }
            else { elements = [] }
            add(elements, path: path, error: error)
        }
        var children: CFTypeRef?
        let childrenError = AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &children)
        add((children as? [AXUIElement]).map { Array($0.prefix(64)) } ?? [], path: "children", error: childrenError)
        let excluded = ["AXFloatingWindow", "AXSystemFloatingWindow", "AXTooltip", "AXPopover"]
        let windows: [DockPreviewAccessibilityWindow] = collected.compactMap { element in
            guard string(element, kAXRoleAttribute as CFString) == (kAXWindowRole as String),
                  !excluded.contains(string(element, kAXSubroleAttribute as CFString) ?? ""), let frame = rect(element) else { return nil }
            return .init(element: element, title: string(element, kAXTitleAttribute as CFString) ?? "", frame: frame)
        }
        Logger.dockPreview.info("ax unique=\(collected.count) usable=\(windows.count)")
        return windows
    }

    private static func string(_ element: AXUIElement, _ name: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name, &value) == .success else { return nil }
        return value as? String
    }

    private static func rect(_ element: AXUIElement) -> CGRect? {
        var position: CFTypeRef?, size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success,
              let position, let size, CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        let p = unsafeDowncast(position, to: AXValue.self), s = unsafeDowncast(size, to: AXValue.self)
        var point = CGPoint.zero, dimensions = CGSize.zero
        guard AXValueGetValue(p, .cgPoint, &point), AXValueGetValue(s, .cgSize, &dimensions), dimensions.width > 1, dimensions.height > 1 else { return nil }
        return CGRect(origin: point, size: dimensions)
    }
}
