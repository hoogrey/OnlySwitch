import Testing
@testable import AppFeature

struct DockPreviewDiagnosticsTests {
    @Test func stateChangesAndRestartAreObservable() {
        var values = DockPreviewDiagnosticDeduplicator<String>()
        let first = values.accepts("away")
        let duplicate = values.accepts("away")
        let changed = values.accepts("matched")
        values.reset()
        let restarted = values.accepts("matched")
        #expect(first)
        #expect(!duplicate)
        #expect(changed)
        #expect(restarted)
    }
}
