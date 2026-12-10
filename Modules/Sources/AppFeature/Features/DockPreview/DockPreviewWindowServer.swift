import CoreGraphics
import Foundation

enum DockPreviewWindowServer {
    static func nonTransparentFrames(pid: pid_t) -> [CGWindowID: CGRect] {
        guard let entries = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] else {
            return [:]
        }
        let pairs = entries.compactMap { entry -> (CGWindowID, CGRect)? in
            guard let owner = entry[kCGWindowOwnerPID as String] as? NSNumber, owner.int32Value == pid,
                  let number = entry[kCGWindowNumber as String] as? NSNumber,
                  let alpha = entry[kCGWindowAlpha as String] as? NSNumber, alpha.doubleValue > 0,
                  let bounds = entry[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.width > 1, frame.height > 1 else { return nil }
            return (number.uint32Value, frame)
        }
        return Dictionary(pairs, uniquingKeysWith: { first, _ in first })
    }
    static func corroborates(_ frame: CGRect, serverFrame: CGRect?) -> Bool {
        guard let serverFrame else { return false }
        return abs(frame.minX - serverFrame.minX) <= 4 &&
            abs(frame.minY - serverFrame.minY) <= 4 &&
            abs(frame.width - serverFrame.width) <= 4 &&
            abs(frame.height - serverFrame.height) <= 4
    }

}
