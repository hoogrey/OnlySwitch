import Foundation
import Testing
@testable import OnlyControl

struct OnlyControlLayoutsTests {
    @Test func migrationAndIndependentCopies() throws {
        let original = OnlyControlLayout(entries: [.init(id: "unknown", size: .wide)], removedIDs: ["removed"])
        var collection = OnlyControlLayouts(layout: original, name: "Default")
        let first = collection.currentID
        let second = collection.duplicateCurrent(name: "Copy")
        collection.currentLayout.entries[0].size = .small
        let selectedFirst = collection.select(first)
        #expect(selectedFirst)
        #expect(collection.currentLayout == original)
        let selectedSecond = collection.select(second)
        #expect(selectedSecond)
        #expect(collection.currentLayout.removedIDs == ["removed"])
        let deleted = collection.deleteCurrent()
        let deletedLast = collection.deleteCurrent()
        #expect(deleted)
        #expect(!deletedLast)
    }

    @Test func collectionStorageMirrorsCurrentAndProtectsFutureVersions() throws {
        let suite = "OnlyControlLayoutsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = OnlyControlLayoutClient.userDefaults(defaults, key: "old", collectionKey: "new")
        let original = OnlyControlLayout(entries: [.init(id: "unavailable", size: .banner)], removedIDs: ["removed"])
        let collection = OnlyControlLayouts(layout: original, name: "Default")
        client.saveCollection(collection)
        #expect(client.loadCollection() == .loaded(collection))
        #expect(client.load() == .loaded(original))
        let future = Data(#"{"version":999,"currentID":"00000000-0000-0000-0000-000000000000","layouts":[]}"#.utf8)
        defaults.set(future, forKey: "new")
        #expect(client.loadCollection() == .futureVersion)
        #expect(defaults.data(forKey: "new") == future)
    }

    @Test(arguments: [
        #"{"id":"status.cpu","size":"future"}"#,
        #"{"id":"status.cpu"}"#,
        #"{"id":"","size":"wide"}"#,
        #"{"id":"x","size":"wide"},{"id":"x","size":"small"}"#
    ])
    func invalidEntriesCannotReplaceCurrentLayout(_ entries: String) {
        var collection = OnlyControlLayouts(layout: .init(), name: "Daily")
        let original = collection
        let data = Data(#"{"version":1,"name":"X","layout":{"version":1,"entries":[\#(entries)],"removedIDs":[]}}"#.utf8)
        #expect(throws: OnlyControlLayouts.ImportError.invalid) { try collection.importLayout(data) }
        #expect(collection == original)
    }

    @Test func createRenameAndDeletionKeepIndependentSelections() {
        let layout = OnlyControlLayout(entries: [.init(id: "brightness", size: .banner)])
        var collection = OnlyControlLayouts(layout: layout, name: "Daily")
        let daily = collection.currentID
        collection.create(name: "Office", layout: .init())
        #expect(collection.currentLayout.entries.isEmpty)
        collection.renameCurrent("office")
        #expect(collection.currentName == "office")
        collection.renameCurrent("  ")
        #expect(collection.currentName == "office")
        collection.renameCurrent("Daily")
        #expect(collection.currentName == "Daily (2)")
        collection.deleteCurrent()
        #expect(collection.currentID == daily)
        #expect(collection.currentLayout == layout)
    }

    @Test func exportImportNeverOverwritesAndRejectsInvalid() throws {
        var collection = OnlyControlLayouts(layout: .init(entries: [.init(id: "a", size: .wide)]), name: "One")
        let oldID = collection.currentID
        let data = try collection.exportCurrent()
        try collection.importLayout(data)
        #expect(collection.layouts.count == 2)
        #expect(collection.currentName == "One (2)")
        #expect(collection.currentID != oldID)
        #expect(collection.layouts[0].layout == collection.currentLayout)
        #expect(throws: (any Error).self) { try collection.importLayout(Data("{}".utf8)) }
        #expect(throws: (any Error).self) { try collection.importLayout(Data(repeating: 0, count: 1_000_001)) }
    }
}
