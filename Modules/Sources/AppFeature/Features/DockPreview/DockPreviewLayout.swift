import Combine
import CoreGraphics
import Foundation

struct DockPreviewLayout: Equatable, Sendable {
    static let defaultWidth: Double = 260
    static let widthRange: ClosedRange<Double> = 180...360
    let width: Double

    init(width: Double) {
        self.width = width.isFinite ? min(max(width, Self.widthRange.lowerBound), Self.widthRange.upperBound) : Self.defaultWidth
    }

    var thumbnailSize: CGSize {
        CGSize(width: width, height: width * 112 / 180)
    }

    func captureSize(for windowSize: CGSize) -> CGSize {
        let target = thumbnailSize
        let scale = min(2, target.width * 2 / max(windowSize.width, 1), target.height * 2 / max(windowSize.height, 1))
        return CGSize(width: max(1, Int(windowSize.width * scale)), height: max(1, Int(windowSize.height * scale)))
    }
}

@MainActor
final class DockPreviewLayoutSettings: ObservableObject {
    static let shared = DockPreviewLayoutSettings(
        load: { Preferences.shared.dockPreviewWidth },
        save: { Preferences.shared.dockPreviewWidth = $0 }
    )
    static let didChange = Notification.Name("DockPreviewSizeChanged")

    @Published private(set) var width: Double
    private let save: (Double) -> Void

    init(load: () -> Double?, save: @escaping (Double) -> Void) {
        self.save = save
        width = DockPreviewLayout(width: load() ?? DockPreviewLayout.defaultWidth).width
    }

    func setWidth(_ value: Double) {
        let sanitized = DockPreviewLayout(width: value).width
        guard width != sanitized else { return }
        save(sanitized)
        width = sanitized
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}
