import CoreGraphics
import Testing
@testable import AppFeature

@MainActor
struct DockPreviewLayoutTests {
    @Test func invalidAndOutOfRangeValuesAreSafe() {
        #expect(DockPreviewLayout(width: .nan).width == 260)
        #expect(DockPreviewLayout(width: .infinity).width == 260)
        #expect(DockPreviewLayout(width: 10).width == 180)
        #expect(DockPreviewLayout(width: 500).width == 360)
    }

    @Test func settingsLoadDefaultAndSaveOnlyClampedChanges() {
        var saved: [Double] = []
        let settings = DockPreviewLayoutSettings(load: { nil }, save: { saved.append($0) })
        #expect(settings.width == 260)
        settings.setWidth(500)
        #expect(settings.width == 360)
        #expect(saved == [360])
        settings.setWidth(.infinity)
        #expect(settings.width == 260)
        settings.setWidth(260)
        #expect(saved == [360, 260])
    }

    @Test func captureSizeFollowsDisplaySizeWithoutOverscaling() {
        let layout = DockPreviewLayout(width: 360)
        let result = layout.captureSize(for: CGSize(width: 1800, height: 1120))
        #expect(result == CGSize(width: 720, height: 448))
        #expect(layout.captureSize(for: CGSize(width: 100, height: 100)) == CGSize(width: 200, height: 200))
    }

    @Test func panelGrowsAndRemainsOnSmallScreen() {
        let preview = DockPreviewFeature.State.Preview(
            generation: 1, appName: "App", itemFrame: .zero, screenFrame: .zero,
            windows: [.init(id: 1, title: "Window", pid: 1, frame: .zero, isActivatable: true)]
        )
        let small = DockPreviewPanelController.size(for: preview, status: .idle, layout: .init(width: 180))
        let large = DockPreviewPanelController.size(for: preview, status: .idle, layout: .init(width: 360))
        #expect(large.width > small.width && large.height > small.height)
        let screen = CGRect(x: 0, y: 0, width: 320, height: 240)
        let frame = DockPreviewPanelController.frame(size: large, item: .zero, visibleScreen: screen)
        #expect(screen.contains(frame))
    }
}
