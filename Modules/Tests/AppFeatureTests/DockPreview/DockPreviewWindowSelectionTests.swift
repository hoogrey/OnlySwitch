import CoreGraphics
import Testing
@testable import AppFeature

struct DockPreviewWindowSelectionTests {
    private func candidate(_ title: String, onScreen: Bool = true, opaque: Bool = true, x: CGFloat = 10) -> DockPreviewWindowCandidate {
        .init(frame: CGRect(x: x, y: 20, width: 800, height: 600), title: title, isWindowServerOpaque: opaque, isOnScreen: onScreen)
    }

    @Test func untitledCrossSpaceWindowUsesUniqueAccessibilityTitle() {
        let result = DockPreviewWindowSelection.select(
            sources: [candidate("", onScreen: false)], accessibility: [candidate("Browser")], fallbackTitle: "App"
        )
        #expect(result == [.init(source: 0, accessibility: 0, title: "Browser")])
    }

    @Test func ambiguousFramesAndConflictingTitlesAreExcluded() {
        let duplicate = DockPreviewWindowSelection.select(
            sources: [candidate(""), candidate("")], accessibility: [candidate("Window")], fallbackTitle: "App"
        )
        #expect(duplicate.isEmpty)
        let conflict = DockPreviewWindowSelection.select(
            sources: [candidate("A", opaque: false)], accessibility: [candidate("B"), candidate("C")], fallbackTitle: "App"
        )
        #expect(conflict.isEmpty)
    }

    @Test func uniqueFrameMatchesDynamicBrowserTitles() {
        let result = DockPreviewWindowSelection.select(
            sources: [candidate("Page - Google Chrome")], accessibility: [candidate("Page")], fallbackTitle: "Chrome"
        )
        #expect(result == [.init(source: 0, accessibility: 0, title: "Page - Google Chrome")])
    }

    @Test func conflictingTitlesWithAmbiguousFramesAreRejected() {
        let result = DockPreviewWindowSelection.select(
            sources: [candidate("One"), candidate("Two")], accessibility: [candidate("Changed")], fallbackTitle: "App"
        )
        #expect(result.isEmpty)
    }

    @Test func untitledAndChangedTitleCompeteWithoutGuessing() {
        let result = DockPreviewWindowSelection.select(
            sources: [candidate(""), candidate("Changed")], accessibility: [candidate("Real")], fallbackTitle: "App"
        )
        #expect(result.isEmpty)
    }

    @Test func multipleAccessibilityCandidatesAreAmbiguous() {
        let result = DockPreviewWindowSelection.select(
            sources: [candidate("")], accessibility: [candidate("A"), candidate("B")], fallbackTitle: "App"
        )
        #expect(result.isEmpty)
    }

    @Test func exactTitleWinsOverUntitledCandidateAtSameFrame() {
        let result = DockPreviewWindowSelection.select(
            sources: [candidate("Real"), candidate("")], accessibility: [candidate("Real")], fallbackTitle: "App"
        )
        #expect(result == [.init(source: 0, accessibility: 0, title: "Real")])
    }

    @Test func unmatchedBackgroundAndInternalWindowsAreExcluded() {
        let result = DockPreviewWindowSelection.select(
            sources: [candidate("Internal", opaque: false, x: 300), candidate("", onScreen: false)],
            accessibility: [candidate("Real")], fallbackTitle: "App"
        )
        #expect(result == [.init(source: 1, accessibility: 0, title: "Real")])
    }

    @Test func unavailableOrEmptyAccessibilityFallsBackOnlyToOpaqueTitledWindows() {
        let sources = [candidate("Visible"), candidate("", x: 100), candidate("Other", onScreen: false, opaque: false, x: 200)]
        for ax: [DockPreviewWindowCandidate]? in [nil, []] {
            let result = DockPreviewWindowSelection.select(sources: sources, accessibility: ax, fallbackTitle: "App")
            #expect(result == [.init(source: 0, accessibility: nil, title: "Visible")])
        }
    }

    @Test func fallbackRequiresMatchingWindowServerFrame() {
        let frame = CGRect(x: 10, y: 20, width: 800, height: 600)
        #expect(DockPreviewWindowServer.corroborates(frame, serverFrame: frame.offsetBy(dx: 4, dy: 0)))
        #expect(!DockPreviewWindowServer.corroborates(frame, serverFrame: frame.offsetBy(dx: 5, dy: 0)))
        #expect(!DockPreviewWindowServer.corroborates(frame, serverFrame: nil))
        let corroborated = DockPreviewWindowServer.corroborates(frame, serverFrame: frame.offsetBy(dx: 5, dy: 0))
        let result = DockPreviewWindowSelection.select(
            sources: [candidate("Window", opaque: corroborated)], accessibility: nil, fallbackTitle: "App"
        )
        #expect(result.isEmpty)
    }

    @Test func fallbackRejectsOpaqueOtherSpaceWindow() {
        let result = DockPreviewWindowSelection.select(
            sources: [candidate("Other Space", onScreen: false)], accessibility: nil, fallbackTitle: "App"
        )
        #expect(result.isEmpty)
    }

    @Test func limitAppliesAfterMatching() {
        let sources = (0..<13).map { candidate("Internal", opaque: false, x: CGFloat(1000 + $0 * 900)) } + [candidate("")]
        let result = DockPreviewWindowSelection.select(sources: sources, accessibility: [candidate("Real")], fallbackTitle: "App")
        #expect(result == [.init(source: 13, accessibility: 0, title: "Real")])
    }

    @Test func partialAccessibilityFallsBackOnlyForUnmatchedOpaqueWindows() {
        let sources = [candidate("Real"), candidate("Other Space", onScreen: true, x: 1000),
                       candidate("Transparent", opaque: false, x: 2000)]
        let result = DockPreviewWindowSelection.select(
            sources: sources, accessibility: [candidate("Real")], fallbackTitle: "App"
        )
        #expect(result == [.init(source: 0, accessibility: 0, title: "Real"),
                           .init(source: 1, accessibility: nil, title: "Other Space")])
    }

    @Test func ambiguousMatchesNeverFallBack() {
        let result = DockPreviewWindowSelection.select(
            sources: [candidate("Real"), candidate("Real")], accessibility: [candidate("Real")], fallbackTitle: "App"
        )
        #expect(result.isEmpty)
    }
}
