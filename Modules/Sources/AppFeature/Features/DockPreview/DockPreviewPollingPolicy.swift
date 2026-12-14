import AppKit
import Foundation

/// Retain the fast cadence while approaching or interacting with the Dock.
/// A stationary pointer away from every Dock edge can be sampled less often.
struct DockPreviewPollingPolicy {
    private var previousPointer: CGPoint?
    private var stationarySamples = 0

    mutating func interval(pointer: CGPoint?, nearDock: Bool, hasHover: Bool) -> Duration {
        guard let pointer, !nearDock, !hasHover else {
            previousPointer = pointer
            stationarySamples = 0
            return .milliseconds(40)
        }
        if pointer == previousPointer {
            stationarySamples += 1
        } else {
            stationarySamples = 0
        }
        previousPointer = pointer
        return stationarySamples >= 25 ? .milliseconds(200) : .milliseconds(40)
    }

    static func isNearDockEdge(_ pointer: CGPoint, screens: [CGRect]) -> Bool {
        let margin: CGFloat = 200
        return screens.contains { frame in
            guard NSMouseInRect(pointer, frame, false) else { return false }
            return pointer.y - frame.minY <= margin ||
                pointer.x - frame.minX <= margin ||
                frame.maxX - pointer.x <= margin
        }
    }
}
