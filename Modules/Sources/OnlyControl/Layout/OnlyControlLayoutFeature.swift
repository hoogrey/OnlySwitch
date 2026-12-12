import ComposableArchitecture
import Foundation
import Extensions

public struct OnlyControlGallerySection: Equatable, Identifiable, Sendable {
    public var id: OnlyControlModuleCategory { category }
    public let category: OnlyControlModuleCategory
    public let entries: [OnlyControlCatalogEntry]
}

/// Edit mode for the Controls page: add, remove, reorder and resize modules.
@Reducer
public struct OnlyControlLayoutFeature {
    @ObservableState
    public struct State: Equatable {
        public enum Storage: Equatable, Sendable { case notLoaded, loaded, pendingMigration, unreadable, futureVersion }

        public var layout: OnlyControlLayout
        public var layouts: OnlyControlLayouts?
        public var fileError: FileError?
        public enum FileError: Equatable { case importFailed, exportFailed }
        public var storage: Storage
        public var catalog: [OnlyControlCatalogEntry]
        public var isEditing: Bool
        public var searchQuery: String

        public init(
            layout: OnlyControlLayout = .init(),
            storage: Storage = .notLoaded,
            catalog: [OnlyControlCatalogEntry] = [],
            isEditing: Bool = false,
            searchQuery: String = ""
        ) {
            self.layout = layout
            self.layouts = nil
            self.fileError = nil
            self.storage = storage
            self.catalog = catalog
            self.isEditing = isEditing
            self.searchQuery = searchQuery
        }

        /// Editing is blocked until the stored layout is loaded, and never allowed over unreadable data.
        public var canEdit: Bool { storage == .loaded }

        /// Edit mode also opens over an unreadable layout, where the gallery offers only "Reset Layout".
        public var canEnterEditMode: Bool { storage == .loaded || storage == .unreadable }

        public var modules: [OnlyControlResolvedModule] { layout.resolved(catalog: catalog) }

        /// Catalog entries that are not placed yet, grouped by category and filtered by the search query.
        public var gallery: [OnlyControlGallerySection] {
            let placed = Set(modules.map(\.id))
            let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            let candidates = catalog
                .filter { !placed.contains($0.id) }
                .filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
            return OnlyControlModuleCategory.allCases.compactMap { category in
                let entries = candidates.filter { $0.kind.category == category }
                return entries.isEmpty ? nil : .init(category: category, entries: entries)
            }
        }
    }

    public enum Action: Equatable {
        case task
        case selectLayout(UUID), createLayout(String), duplicateLayout(String), renameLayout(String), deleteLayout
        case importLayout(Data)
        case importRequested, exportRequested, fileResult(OnlyControlLayoutFileResult), exportResult(OnlyControlLayoutFileResult), dismissFileError
        case catalogUpdated([OnlyControlCatalogEntry])
        case editTapped, doneTapped, resetTapped, moveEnded
        case searchQueryChanged(String)
        case addTapped(OnlyControlModuleKind)
        case removeTapped(id: String)
        case moveModules(fromOffsets: IndexSet, toOffset: Int)
        case moveByOne(id: String, forward: Bool)
        case resizeTapped(id: String, size: OnlyControlModuleSize)
        case moduleActivated(OnlyControlModuleKind)
        case delegate(Delegate)

        public enum Delegate: Equatable {
            case openDetails(OnlyControlModuleKind)
            case editingChanged(Bool)
        }
    }

    @Dependency(\.uuid) private var uuid
    @Dependency(\.onlyControlLayout) private var storage
    @Dependency(\.onlyControlLayoutFile) private var files

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                state.layouts = nil
                switch storage.loadCollection() {
                case let .loaded(collection):
                    state.layouts = collection
                    state.layout = collection.currentLayout
                    state.storage = .loaded
                    return .none
                case .futureVersion:
                    state.storage = .futureVersion
                    return .none
                case .unreadable:
                    // Keep the damaged collection intact until the user confirms a reset.
                    switch storage.load() {
                    case .futureVersion: state.storage = .futureVersion
                    case .loaded(let mirror):
                        state.storage = .unreadable
                        state.layout = mirror
                        state.layouts = OnlyControlLayouts(layout: mirror, name: "Default Layout".localized(), id: uuid())
                    case .unreadable, .missing: state.storage = .unreadable
                    }
                    return .none
                case .missing: break
                }
                switch storage.load() {
                case .missing:
                    state.storage = .pendingMigration
                case let .loaded(layout):
                    state.layout = layout
                    state.layouts = OnlyControlLayouts(layout: layout, name: "Default Layout".localized(), id: uuid())
                    state.storage = .loaded
                    persist(&state)
                case .unreadable:
                    state.storage = .unreadable
                case .futureVersion:
                    state.storage = .futureVersion
                }
                return .none

            case let .catalogUpdated(catalog):
                state.catalog = catalog
                switch state.storage {
                case .pendingMigration:
                    state.layout = .migrated(orderWeights: storage.legacyOrderWeights(), catalog: catalog)
                    state.storage = .loaded
                    state.layouts = OnlyControlLayouts(layout: state.layout, name: "Default Layout".localized(), id: uuid())
                    persist(&state)
                case .unreadable, .futureVersion:
                    // In-memory default only; the stored value is left untouched.
                    state.layout = state.layouts?.currentLayout ?? .migrated(orderWeights: [:], catalog: catalog)
                case .loaded, .notLoaded:
                    break
                }
                return .none

            case let .selectLayout(id):
                guard state.canEdit, var collection = state.layouts else { return .none }
                collection.currentLayout = state.layout
                guard collection.select(id) else { return .none }
                state.layouts = collection; state.layout = collection.currentLayout
                persist(&state)
                return .none

            case let .createLayout(name):
                guard state.canEdit, OnlyControlLayouts.validName(name), var collection = state.layouts, collection.canAdd else { return .none }
                collection.currentLayout = state.layout
                collection.create(name: name, layout: .migrated(orderWeights: [:], catalog: state.catalog))
                state.layouts = collection; state.layout = collection.currentLayout
                persist(&state); return .none

            case let .duplicateLayout(name):
                guard state.canEdit, OnlyControlLayouts.validName(name), var collection = state.layouts, collection.canAdd else { return .none }
                collection.currentLayout = state.layout
                collection.duplicateCurrent(name: name)
                state.layouts = collection; state.layout = collection.currentLayout
                persist(&state); return .none

            case let .renameLayout(name):
                guard state.canEdit, var collection = state.layouts else { return .none }
                collection.renameCurrent(name); state.layouts = collection
                persist(&state); return .none

            case .deleteLayout:
                guard state.canEdit, var collection = state.layouts, collection.deleteCurrent() else { return .none }
                state.layouts = collection; state.layout = collection.currentLayout
                persist(&state); return .none

            case .importRequested:
                guard state.canEdit else { return .none }
                return .run { [files] send in await send(.fileResult(files.importFile())) }

            case .exportRequested:
                guard state.canEdit, var collection = state.layouts else { return .none }
                collection.currentLayout = state.layout
                guard let data = try? collection.exportCurrent(), data.count <= OnlyControlLayouts.maximumImportBytes else {
                    state.fileError = .exportFailed; return .none
                }
                return .run { [files] send in await send(.exportResult(files.exportFile(data))) }

            case let .fileResult(result):
                switch result {
                case let .imported(data): return .send(.importLayout(data))
                case .failed: state.fileError = .importFailed
                case .cancelled, .exported: break
                }
                return .none

            case let .exportResult(result):
                if result == .failed { state.fileError = .exportFailed }
                return .none

            case .dismissFileError:
                state.fileError = nil; return .none

            case let .importLayout(data):
                guard state.canEdit, var collection = state.layouts else { return .none }
                collection.currentLayout = state.layout
                guard (try? collection.importLayout(data)) != nil else { state.fileError = .importFailed; return .none }
                state.layouts = collection; state.layout = collection.currentLayout
                persist(&state); return .none

            case .editTapped:
                guard state.canEnterEditMode, !state.isEditing else { return .none }
                state.isEditing = true
                return .send(.delegate(.editingChanged(true)))

            case .doneTapped:
                guard state.isEditing else { return .none }
                state.isEditing = false
                state.searchQuery = ""
                return .send(.delegate(.editingChanged(false)))

            case let .searchQueryChanged(query):
                state.searchQuery = query
                return .none

            case let .addTapped(kind):
                return mutate(&state) { $0.layout.add(kind) }

            case let .removeTapped(id):
                return mutate(&state) { $0.layout.remove(id: id) }

            case let .resizeTapped(id, size):
                return mutate(&state) { $0.layout.resize(id: id, to: size, catalog: $0.catalog) }

            case let .moveByOne(id, forward):
                let displayed = state.modules.map(\.id)
                guard let index = displayed.firstIndex(of: id) else { return .none }
                guard forward ? index + 1 < displayed.count : index > 0 else { return .none }
                // `toOffset` follows `Array.move` semantics: moving forward by one means `index + 2`.
                let target = forward ? index + 2 : index - 1
                return mutate(&state) { $0.layout.move(displayedIDs: displayed, fromOffsets: [index], toOffset: target) }

            case let .moveModules(from, to):
                guard state.canEdit, state.isEditing else { return .none }
                let ids = state.modules.map(\.id)
                guard from.allSatisfy(ids.indices.contains), (0...ids.count).contains(to) else { return .none }
                state.layout.move(displayedIDs: ids, fromOffsets: from, toOffset: to)
                return .none

            case .moveEnded:
                guard state.canEdit else { return .none }
                persist(&state)
                return .none

            case .resetTapped:
                guard state.canEnterEditMode else { return .none }
                // The only path that overwrites an unreadable stored layout.
                state.layout = state.storage == .unreadable && state.layouts != nil
                    ? state.layout : .migrated(orderWeights: [:], catalog: state.catalog)
                state.storage = .loaded
                if state.layouts == nil { state.layouts = OnlyControlLayouts(layout: state.layout, name: "Default Layout".localized(), id: uuid()) }
                persist(&state)
                return .none

            case let .moduleActivated(kind):
                guard !state.isEditing else { return .none }
                return .send(.delegate(.openDetails(kind)))

            case .delegate:
                return .none
            }
        }
    }

    private func persist(_ state: inout State) {
        if var collection = state.layouts {
            collection.currentLayout = state.layout
            state.layouts = collection
            storage.saveCollection(collection)
        } else {
            storage.save(state.layout)
        }
    }

    private func mutate(_ state: inout State, _ change: (inout State) -> Void) -> Effect<Action> {
        guard state.canEdit else { return .none }
        change(&state)
        persist(&state)
        return .none
    }
}
