import AppKit
import CoreGraphics

/// Examines one front-to-back WindowServer snapshot without accessing window titles or pixels.
enum OnlyControlWindowOrder: String {
    case front, covered, missing, unknown

    static func current(windowNumber: Int, childWindowNumbers: Set<Int>) -> Self {
        let snapshot = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        return resolve(snapshot: snapshot as? [[String: Any]], windowNumber: windowNumber, childWindowNumbers: childWindowNumbers)
    }

    static func resolve(snapshot: [[String: Any]]?, windowNumber: Int, childWindowNumbers: Set<Int> = []) -> Self {
        guard let snapshot else { return .unknown }
        let numberKey = kCGWindowNumber as String
        let boundsKey = kCGWindowBounds as String
        let layerKey = kCGWindowLayer as String
        let alphaKey = kCGWindowAlpha as String
        guard let index = snapshot.firstIndex(where: { ($0[numberKey] as? NSNumber)?.intValue == windowNumber }) else {
            return .missing
        }
        guard let bounds = snapshot[index][boundsKey] as? [String: Any],
              let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary), !frame.isNull,
              frame.width > 0, frame.height > 0 else { return .unknown }
        for window in snapshot[..<index] {
            if let number = (window[numberKey] as? NSNumber)?.intValue, childWindowNumbers.contains(number) { continue }
            guard let layer = (window[layerKey] as? NSNumber)?.intValue else { return .unknown }
            guard layer == NSWindow.Level.normal.rawValue else { continue }
            guard let alpha = (window[alphaKey] as? NSNumber)?.doubleValue else { return .unknown }
            guard alpha > 0 else { continue }
            guard let bounds = window[boundsKey] as? [String: Any],
                  let otherFrame = CGRect(dictionaryRepresentation: bounds as CFDictionary), !otherFrame.isNull else { return .unknown }
            let overlap = frame.intersection(otherFrame)
            if !overlap.isNull && overlap.width > 0 && overlap.height > 0 { return .covered }
        }
        return .front
    }
}
