import ComposableArchitecture
import Foundation
import Extensions
import Testing
@testable import OnlyControl

@MainActor
struct OnlyControlLayoutFeatureTests {
    private let darkMode = OnlyControlCatalogEntry(kind: .control(.init(unit: .builtIn, id: "2")), title: "Dark Mode",
                                                   symbolName: nil, iconData: nil, legacyOrderKey: "switch-2", defaultWeight: 1)
    private let mute = OnlyControlCatalogEntry(kind: .control(.init(unit: .builtIn, id: "8")), title: "Mute",
                                               symbolName: nil, iconData: nil, legacyOrderKey: "switch-8", defaultWeight: 0)
    private let cpu = OnlyControlCatalogEntry(kind: .systemStatus(.cpu), title: "CPU", symbolName: "cpu",
                                              iconData: nil, legacyOrderKey: nil, defaultWeight: 0)

    private let layoutID = UUID(uuidString: "00000000-0000-0000-0000-000000000123")!

    // MARK: Loading and migration

    @Test func storedLayoutLoadsOnTask() async {
        let stored = OnlyControlLayout(entries: [.init(id: "status.cpu", size: .large)])
        let store = TestStore(initialState: OnlyControlLayoutFeature.State()) { OnlyControlLayoutFeature() } withDependencies: {
            $0.uuid = .constant(self.layoutID)
            $0.onlyControlLayout = .init(load: { .loaded(stored) }, save: { _ in })
        }
        await store.send(.task) {
            $0.layout = stored
            $0.layouts = OnlyControlLayouts(layout: stored, name: "Default Layout".localized(), id: self.layoutID)
            $0.storage = .loaded
        }
        await store.send(.catalogUpdated([cpu])) { $0.catalog = [self.cpu] }
    }

    @Test func missingLayoutMigratesOnFirstCatalogAndSaves() async {
        let saved = LockIsolated<[OnlyControlLayout]>([])
        let store = TestStore(initialState: OnlyControlLayoutFeature.State()) { OnlyControlLayoutFeature() } withDependencies: {
            $0.uuid = .constant(self.layoutID)
            $0.onlyControlLayout = .init(load: { .missing }, save: { layout in saved.withValue { $0.append(layout) } },
                                         legacyOrderWeights: { ["switch-2": 0, "switch-8": 1] }, saveCollection: { collection in saved.withValue { $0.append(collection.currentLayout) } })
        }
        await store.send(.task) { $0.storage = .pendingMigration }
        await store.send(.catalogUpdated([mute, darkMode, cpu])) {
            $0.catalog = [self.mute, self.darkMode, self.cpu]
            $0.layout = OnlyControlLayout(entries: [.init(id: "control.switch.2", size: .small), .init(id: "control.switch.8", size: .small)])
            $0.layouts = OnlyControlLayouts(layout: $0.layout, name: "Default Layout".localized(), id: self.layoutID)
            $0.storage = .loaded
        }
        #expect(saved.value == [OnlyControlLayout(entries: [.init(id: "control.switch.2", size: .small), .init(id: "control.switch.8", size: .small)])])
        // Later catalogs do not migrate or save again.
        await store.send(.catalogUpdated([mute])) { $0.catalog = [self.mute] }
        #expect(saved.value.count == 1)
    }

    @Test func catalogBeforeTaskDoesNotMigrate() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State()) { OnlyControlLayoutFeature() } withDependencies: {
            $0.onlyControlLayout = .init(save: { _ in Issue.record("must not save before the layout is loaded") })
        }
        await store.send(.catalogUpdated([mute])) { $0.catalog = [self.mute] }
        #expect(store.state.canEdit == false)
    }

    @Test func unreadableLayoutIsNeverSavedAndOnlyOffersReset() async {
        let saved = LockIsolated(0)
        let store = TestStore(initialState: OnlyControlLayoutFeature.State()) { OnlyControlLayoutFeature() } withDependencies: {
            $0.onlyControlLayout = .init(load: { .unreadable }, save: { _ in saved.withValue { $0 += 1 } },
                                         legacyOrderWeights: { ["switch-2": 0, "switch-8": 1] })
        }
        await store.send(.task) { $0.storage = .unreadable }
        // The in-memory default ignores legacy weights and is rebuilt for every catalog.
        await store.send(.catalogUpdated([mute, darkMode])) {
            $0.catalog = [self.mute, self.darkMode]
            $0.layout = OnlyControlLayout(entries: [.init(id: "control.switch.8", size: .small), .init(id: "control.switch.2", size: .small)])
        }
        // Edit mode opens so the gallery can offer "Reset Layout", but nothing else changes the layout.
        await store.send(.editTapped) { $0.isEditing = true }
        await store.receive(.delegate(.editingChanged(true)))
        await store.send(.addTapped(.systemStatus(.cpu)))
        await store.send(.removeTapped(id: "control.switch.8"))
        await store.send(.resizeTapped(id: "control.switch.8", size: .large))
        await store.send(.moveByOne(id: "control.switch.8", forward: true))
        await store.send(.moveModules(fromOffsets: [1], toOffset: 0))
        await store.send(.moveEnded)
        #expect(saved.value == 0)
        #expect(store.state.canEdit == false)
    }

    @Test func resetOverwritesUnreadableOnlyOnExplicitTap() async {
        let saved = LockIsolated<[OnlyControlLayout]>([])
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(storage: .unreadable, catalog: [mute])) {
            OnlyControlLayoutFeature()
        } withDependencies: {
            $0.uuid = .constant(self.layoutID)
            $0.onlyControlLayout = .init(save: { layout in saved.withValue { $0.append(layout) } },
                                         legacyOrderWeights: { Issue.record("reset must not use legacy weights"); return [:] }, saveCollection: { collection in saved.withValue { $0.append(collection.currentLayout) } })
        }
        await store.send(.resetTapped) {
            $0.layout = OnlyControlLayout(entries: [.init(id: "control.switch.8", size: .small)])
            $0.layouts = OnlyControlLayouts(layout: $0.layout, name: "Default Layout".localized(), id: self.layoutID)
            $0.storage = .loaded
        }
        #expect(saved.value == [OnlyControlLayout(entries: [.init(id: "control.switch.8", size: .small)])])
        #expect(store.state.canEdit)
    }

    @Test func resetFromLoadedRestoresDefaultsAndClearsRemovals() async {
        let saved = LockIsolated(0)
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "status.cpu", size: .large)], removedIDs: ["control.switch.8"]),
            storage: .loaded, catalog: [mute, cpu])) {
            OnlyControlLayoutFeature()
        } withDependencies: {
            $0.uuid = .constant(self.layoutID)
            $0.onlyControlLayout = .init(save: { _ in saved.withValue { $0 += 1 } }, saveCollection: { _ in saved.withValue { $0 += 1 } })
        }
        await store.send(.resetTapped) {
            $0.layout = OnlyControlLayout(entries: [.init(id: "control.switch.8", size: .small)])
            $0.layouts = OnlyControlLayouts(layout: $0.layout, name: "Default Layout".localized(), id: self.layoutID)
        }
        #expect(saved.value == 1)
    }

    // MARK: Editing

    @Test func editingAddRemoveResizeSaveImmediately() async {
        let saved = LockIsolated<[OnlyControlLayout]>([])
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(storage: .loaded, catalog: [mute, cpu])) {
            OnlyControlLayoutFeature()
        } withDependencies: {
            $0.onlyControlLayout = .init(save: { layout in saved.withValue { $0.append(layout) } })
        }
        await store.send(.editTapped) { $0.isEditing = true }
        await store.receive(.delegate(.editingChanged(true)))
        await store.send(.addTapped(.systemStatus(.cpu))) { $0.layout.entries = [.init(id: "status.cpu", size: .small)] }
        #expect(saved.value.last == OnlyControlLayout(entries: [.init(id: "status.cpu", size: .small)]))
        await store.send(.resizeTapped(id: "status.cpu", size: .large)) { $0.layout.entries = [.init(id: "status.cpu", size: .large)] }
        await store.send(.removeTapped(id: "control.switch.8")) {
            $0.layout.removedIDs = ["control.switch.8"]
        }
        #expect(saved.value.count == 3)
        #expect(saved.value.last == store.state.layout)
        await store.send(.doneTapped) { $0.isEditing = false }
        await store.receive(.delegate(.editingChanged(false)))
    }

    @Test func editTappedTwiceSendsOneDelegate() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(storage: .loaded)) { OnlyControlLayoutFeature() }
        await store.send(.editTapped) { $0.isEditing = true }
        await store.receive(.delegate(.editingChanged(true)))
        await store.send(.editTapped)
    }

    @Test func doneOutsideEditModeIsIgnored() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(storage: .loaded)) { OnlyControlLayoutFeature() }
        await store.send(.doneTapped)
    }

    @Test func doneClearsTheSearch() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(storage: .loaded, isEditing: true)) { OnlyControlLayoutFeature() }
        await store.send(.searchQueryChanged("cp")) { $0.searchQuery = "cp" }
        await store.send(.doneTapped) {
            $0.isEditing = false
            $0.searchQuery = ""
        }
        await store.receive(.delegate(.editingChanged(false)))
    }

    @Test func invalidResizeDoesNotChangeTheLayout() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "status.cpu", size: .small)]), storage: .loaded, catalog: [cpu], isEditing: true)) {
            OnlyControlLayoutFeature()
        }
        await store.send(.resizeTapped(id: "status.cpu", size: .banner))
    }

    @Test func dragMovesSaveOnlyWhenTheDragEnds() async {
        let saved = LockIsolated(0)
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "control.switch.8", size: .small), .init(id: "control.switch.2", size: .small)]),
            storage: .loaded, catalog: [mute, darkMode], isEditing: true)) {
            OnlyControlLayoutFeature()
        } withDependencies: {
            $0.onlyControlLayout = .init(save: { _ in saved.withValue { $0 += 1 } })
        }
        await store.send(.moveModules(fromOffsets: [1], toOffset: 0)) {
            $0.layout.entries = [.init(id: "control.switch.2", size: .small), .init(id: "control.switch.8", size: .small)]
        }
        #expect(saved.value == 0)
        await store.send(.moveEnded)
        #expect(saved.value == 1)
    }

    @Test func dragMovesAreIgnoredOutsideEditMode() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "control.switch.8", size: .small), .init(id: "control.switch.2", size: .small)]),
            storage: .loaded, catalog: [mute, darkMode])) {
            OnlyControlLayoutFeature()
        }
        await store.send(.moveModules(fromOffsets: [1], toOffset: 0))
    }

    @Test func moveByOneSupportsAccessibilityReordering() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "control.switch.8", size: .small), .init(id: "control.switch.2", size: .small)]),
            storage: .loaded, catalog: [mute, darkMode], isEditing: true)) { OnlyControlLayoutFeature() }
        await store.send(.moveByOne(id: "control.switch.8", forward: true)) {
            $0.layout.entries = [.init(id: "control.switch.2", size: .small), .init(id: "control.switch.8", size: .small)]
        }
        await store.send(.moveByOne(id: "control.switch.8", forward: true)) // already last: no change
        await store.send(.moveByOne(id: "control.switch.8", forward: false)) {
            $0.layout.entries = [.init(id: "control.switch.8", size: .small), .init(id: "control.switch.2", size: .small)]
        }
        await store.send(.moveByOne(id: "control.switch.8", forward: false)) // already first: no change
        await store.send(.moveByOne(id: "control.switch.404", forward: true)) // not displayed: no change
    }

    @Test func moveByOneMaterializesAutoAppendedModules() async {
        let saved = LockIsolated(0)
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "status.cpu", size: .wide)]),
            storage: .loaded, catalog: [cpu, mute], isEditing: true)) {
            OnlyControlLayoutFeature()
        } withDependencies: {
            $0.onlyControlLayout = .init(save: { _ in saved.withValue { $0 += 1 } })
        }
        await store.send(.moveByOne(id: "control.switch.8", forward: false)) {
            $0.layout.entries = [.init(id: "control.switch.8", size: .small), .init(id: "status.cpu", size: .wide)]
        }
        #expect(saved.value == 1)
    }

    @Test func switchEditsAndReloadKeepsLayoutsIndependent() async {
        let original = OnlyControlLayout(entries: [.init(id: "status.cpu", size: .wide)], removedIDs: ["missing"])
        var initial = OnlyControlLayouts(layout: original, name: "First")
        let first = initial.currentID
        let second = initial.duplicateCurrent(name: "Second")
        let starting = initial
        let saved = LockIsolated(starting)
        let store = TestStore(initialState: OnlyControlLayoutFeature.State()) { OnlyControlLayoutFeature() } withDependencies: {
            $0.onlyControlLayout = .init(loadCollection: { .loaded(saved.value) }, saveCollection: { value in saved.setValue(value) })
        }
        await store.send(.task) {
            $0.layouts = starting; $0.layout = original; $0.storage = .loaded
        }
        var edited = original
        edited.entries.removeAll()
        var expected = initial
        expected.currentLayout = edited
        await store.send(.removeTapped(id: "status.cpu")) { $0.layout = edited; $0.layouts = expected }
        _ = expected.select(first)
        await store.send(.selectLayout(first)) { $0.layout = original; $0.layouts = expected }
        _ = expected.select(second)
        await store.send(.selectLayout(second)) { $0.layout = edited; $0.layouts = expected }
        #expect(saved.value == expected)
        let reloaded = TestStore(initialState: OnlyControlLayoutFeature.State()) { OnlyControlLayoutFeature() } withDependencies: {
            $0.onlyControlLayout = .init(loadCollection: { .loaded(saved.value) })
        }
        await reloaded.send(.task) { $0.layouts = expected; $0.layout = edited; $0.storage = .loaded }
    }

    @Test func invalidImportDoesNotAlterCollection() async {
        let collection = OnlyControlLayouts(layout: .init(), name: "First")
        let saved = LockIsolated(0)
        let store = TestStore(initialState: OnlyControlLayoutFeature.State()) { OnlyControlLayoutFeature() } withDependencies: {
            $0.onlyControlLayout = .init(loadCollection: { .loaded(collection) }, saveCollection: { _ in saved.withValue { $0 += 1 } })
        }
        await store.send(.task) { $0.layouts = collection; $0.storage = .loaded }
        await store.send(.importLayout(Data("{}".utf8))) { $0.fileError = .importFailed }
        await store.send(.dismissFileError) { $0.fileError = nil }
        await store.send(.fileResult(.cancelled))
        #expect(saved.value == 0)
    }

    @Test func damagedCollectionUsesMirrorOnlyAfterExplicitReset() async {
        let mirror = OnlyControlLayout(entries: [.init(id: "future.module", size: .wide)])
        let saved = LockIsolated<OnlyControlLayouts?>(nil)
        let store = TestStore(initialState: OnlyControlLayoutFeature.State()) { OnlyControlLayoutFeature() } withDependencies: {
            $0.uuid = .constant(self.layoutID)
            $0.onlyControlLayout = .init(load: { .loaded(mirror) }, loadCollection: { .unreadable },
                                          saveCollection: { saved.setValue($0) })
        }
        await store.send(.task) {
            $0.storage = .unreadable
            $0.layout = mirror
            $0.layouts = .init(layout: mirror, name: "Default Layout".localized(), id: self.layoutID)
        }
        await store.send(.catalogUpdated([cpu])) { $0.catalog = [self.cpu] }
        #expect(saved.value == nil)
        await store.send(.resetTapped) { $0.storage = .loaded }
        #expect(saved.value?.currentLayout == mirror)
    }

    @Test func futureCollectionCannotBeReset() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State()) { OnlyControlLayoutFeature() } withDependencies: {
            $0.onlyControlLayout = .init(loadCollection: { .futureVersion }, saveCollection: { _ in Issue.record("unreadable collection must not be overwritten") })
        }
        await store.send(.task) { $0.storage = .futureVersion }
        await store.send(.resetTapped)
        #expect(!store.state.canEnterEditMode)
    }

    @Test func fileErrorsAndCancellationAreHandled() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(storage: .loaded)) { OnlyControlLayoutFeature() }
        await store.send(.fileResult(.cancelled))
        await store.send(.fileResult(.failed)) { $0.fileError = .importFailed }
        await store.send(.dismissFileError) { $0.fileError = nil }
        await store.send(.exportResult(.failed)) { $0.fileError = .exportFailed }
        await store.send(.dismissFileError) { $0.fileError = nil }
    }

    @Test func futureLegacyLayoutCannotBeReset() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State()) { OnlyControlLayoutFeature() } withDependencies: {
            $0.onlyControlLayout = .init(load: { .futureVersion }, save: { _ in Issue.record("future data must not be overwritten") })
        }
        await store.send(.task) { $0.storage = .futureVersion }
        await store.send(.resetTapped)
        #expect(!store.state.canEnterEditMode)
    }

    // MARK: Derived state

    @Test func modulesAreTheResolvedLayout() {
        let state = OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "status.cpu", size: .wide)], removedIDs: ["control.switch.2"]),
            storage: .loaded, catalog: [mute, darkMode, cpu])
        #expect(state.modules.map(\.id) == ["status.cpu", "control.switch.8"])
        #expect(state.modules == state.layout.resolved(catalog: state.catalog))
    }

    @Test func galleryShowsOnlyUnplacedEntriesFilteredBySearch() {
        var state = OnlyControlLayoutFeature.State(
            layout: .init(entries: [.init(id: "control.switch.8", size: .small)]),
            storage: .loaded, catalog: [mute, darkMode, cpu])
        state.layout.removedIDs = ["control.switch.2"]
        #expect(state.gallery.flatMap(\.entries).map(\.id) == ["control.switch.2", "status.cpu"])
        #expect(state.gallery.map(\.category) == [.controls, .systemStatus])
        state.searchQuery = "cp"
        #expect(state.gallery.map(\.category) == [.systemStatus])
        state.searchQuery = "  DARK "
        #expect(state.gallery.flatMap(\.entries).map(\.id) == ["control.switch.2"])
        state.searchQuery = "zzz"
        #expect(state.gallery.isEmpty)
    }

    @Test func galleryGroupsInCategoryOrderRegardlessOfCatalogOrder() {
        let brightness = OnlyControlCatalogEntry(kind: .brightness, title: "Brightness", symbolName: nil, iconData: nil, legacyOrderKey: nil, defaultWeight: 0)
        let claude = OnlyControlCatalogEntry(kind: .agentUsage(.claude), title: "Claude Usage", symbolName: nil, iconData: nil, legacyOrderKey: nil, defaultWeight: 0)
        let state = OnlyControlLayoutFeature.State(storage: .loaded, catalog: [cpu, claude, brightness])
        #expect(state.gallery.map(\.category) == [.display, .agentUsage, .systemStatus])
    }

    @Test func editModeOpensWhenLoadedOrUnreadable() {
        #expect(OnlyControlLayoutFeature.State(storage: .loaded).canEnterEditMode)
        #expect(OnlyControlLayoutFeature.State(storage: .unreadable).canEnterEditMode)
        #expect(!OnlyControlLayoutFeature.State(storage: .notLoaded).canEnterEditMode)
        #expect(!OnlyControlLayoutFeature.State(storage: .pendingMigration).canEnterEditMode)
    }

    @Test func canEditOnlyWhenLoaded() {
        #expect(OnlyControlLayoutFeature.State(storage: .loaded).canEdit)
        #expect(!OnlyControlLayoutFeature.State(storage: .notLoaded).canEdit)
        #expect(!OnlyControlLayoutFeature.State(storage: .pendingMigration).canEdit)
        #expect(!OnlyControlLayoutFeature.State(storage: .unreadable).canEdit)
    }

    // MARK: Activation

    @Test func activationOpensDetailsOnlyOutsideEditMode() async {
        let store = TestStore(initialState: OnlyControlLayoutFeature.State(storage: .loaded)) { OnlyControlLayoutFeature() }
        await store.send(.moduleActivated(.brightness))
        await store.receive(.delegate(.openDetails(.brightness)))
        await store.send(.editTapped) { $0.isEditing = true }
        await store.receive(.delegate(.editingChanged(true)))
        await store.send(.moduleActivated(.brightness)) // ignored while editing
    }
}
