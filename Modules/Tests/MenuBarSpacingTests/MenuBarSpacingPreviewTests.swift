#if os(macOS)
import ComposableArchitecture
import SwiftUI
import Testing
@testable import MenuBarSpacing

@MainActor
struct MenuBarSpacingPreviewTests {
    @Test(arguments: [0, 16, 24])
    func compactPanelFitsAtBothEndsOfTheSliderAndAtDefault(spacing: Int) throws {
        var state = MenuBarSpacingFeature.State()
        state.spacing = spacing
        state.savedSpacing = spacing
        state.owners = .init(status: .needsAccessibility)
        let store = Store(initialState: state) { MenuBarSpacingFeature() }
        let panel = MenuBarSpacingView(store: store, compact: true, managesScrolling: false)
        let renderer = ImageRenderer(content: panel)
        renderer.proposedSize = ProposedViewSize(width: 290, height: nil)
        let image = try #require(renderer.cgImage)
        #expect(image.width <= 290)
        #expect(store.spacing == spacing)
    }
}
#endif
