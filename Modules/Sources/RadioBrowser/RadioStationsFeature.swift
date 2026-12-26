import ComposableArchitecture
import Foundation

/// The Radio settings page: saved stations plus the radio-browser.info catalog.
@Reducer
public struct RadioStationsFeature {
    public enum Tab: String, CaseIterable, Equatable, Sendable {
        case favorites, browse
    }

    @ObservableState
    public struct State: Equatable {
        public var tab: Tab = .favorites
        public var favorites = RadioFavoritesFeature.State()
        public var browse = RadioBrowseFeature.State()
        public var message: RadioMessage?
        /// Browser stations currently being saved, so their buttons can show progress.
        public var addingStationIDs: Set<String> = []

        public init() {}
    }

    public enum Action: BindableAction, Sendable {
        case binding(BindingAction<State>)
        case task
        case browseTapped
        case revealSetting(String)
        case revealStation(edit: Bool, [RadioFavorite], RadioPlaybackStatus)
        case playbackChanged(RadioPlaybackStatus)
        case favoriteAdded(stationID: String, Result<RadioMessage, RadioLibraryError>)
        case messageExpired
        case favorites(RadioFavoritesFeature.Action)
        case browse(RadioBrowseFeature.Action)
    }

    private enum CancelID { case message }
    public static let messageDuration = Duration.seconds(3)

    @Dependency(\.radioLibraryClient) private var library
    @Dependency(\.continuousClock) private var clock

    public init() {}

    public var body: some ReducerOf<Self> {
        BindingReducer()
        Scope(state: \.favorites, action: \.favorites) { RadioFavoritesFeature() }
        Scope(state: \.browse, action: \.browse) { RadioBrowseFeature() }
        Reduce { state, action in
            switch action {
            case .task:
                // Lives as long as the hosting view's `.task`, which cancels it on disappearance.
                return .merge(
                    .send(.favorites(.reload)),
                    .run { [library] send in
                        await send(.playbackChanged(await library.playbackStatus()))
                        for await status in library.playbackUpdates() {
                            await send(.playbackChanged(status))
                        }
                    }
                )

            case let .revealSetting(key):
                guard state.favorites.editor == nil, state.favorites.routes == nil else { return .none }
                switch key {
                case "Radio Browse": state.tab = .browse
                case "Radio Favorites", "Radio Add Manually": state.tab = .favorites
                case "Radio Backup URLs", "Radio Routes", "Radio Route Test", "Radio Route Select", "Radio Route History":
                    state.tab = .favorites
                    // Resolve the selection only after an explicit jump, never while indexing or typing.
                    return .run { @MainActor [library] send in
                        do {
                            try Task.checkCancellation()
                            if library.playbackStatus().previewingStationID != nil { library.stopPreview() }
                            send(.revealStation(edit: key == "Radio Backup URLs", try library.favorites(), library.playbackStatus()))
                        } catch is CancellationError {
                            return
                        } catch {
                            send(.favorites(.loadFailed(RadioLibraryError(error))))
                        }
                    }
                default: break
                }
                return .none

            case let .revealStation(edit, favorites, playback):
                guard state.tab == .favorites, state.favorites.editor == nil, state.favorites.routes == nil else { return .none }
                state.favorites.favorites = favorites
                state.favorites.loadPhase = .loaded
                state.favorites.playback = playback
                guard let station = favorites.first(where: { $0.id == playback.currentID }) ?? favorites.first else {
                    return .send(.favorites(.addTapped))
                }
                return .send(.favorites(edit ? .editTapped(station.id) : .routesTapped(station.id)))

            case .browseTapped:
                state.tab = .browse
                return .none

            case let .playbackChanged(status):
                state.favorites.playback = status
                state.browse.previewingStationID = status.previewingStationID
                guard state.favorites.routes != nil else { return .none }
                return .send(.favorites(.routePlaybackChanged(status)))

            case let .favorites(.delegate(.favoritesChanged(favorites))):
                return .send(.browse(.favoriteURLsChanged(favorites.map(\.streamURL))))

            case let .favorites(.delegate(.notify(message))):
                return show(message, in: &state)

            case let .browse(.delegate(.addFavorite(station))):
                guard !state.addingStationIDs.contains(station.id) else { return .none }
                let draft = RadioFavoriteDraft(name: station.name, streamURL: station.streamURL.absoluteString)
                switch draft.validate(existing: state.favorites.favorites, editingID: nil) {
                case .failure(.duplicateURL):
                    return show(.alreadyInFavorites(station.name), in: &state)
                case let .failure(issue):
                    return show(.failure(issue.text), in: &state)
                case let .success(valid):
                    state.addingStationIDs.insert(station.id)
                    return .run { [library] send in
                        do {
                            _ = try await library.add(valid, station.favicon, station.id)
                            await send(.favoriteAdded(stationID: station.id, .success(.added(valid.name))))
                        } catch {
                            await send(.favoriteAdded(stationID: station.id, .failure(RadioLibraryError(error))))
                        }
                    }
                }

            case let .favoriteAdded(stationID, result):
                state.addingStationIDs.remove(stationID)
                switch result {
                case let .success(message):
                    return .merge(show(message, in: &state), .send(.favorites(.reload)))
                case let .failure(error):
                    return show(error.message, in: &state)
                }

            case .messageExpired:
                state.message = nil
                return .none

            case .binding, .favorites, .browse:
                return .none
            }
        }
    }

    private func show(_ message: RadioMessage, in state: inout State) -> Effect<Action> {
        state.message = message
        return .run { [clock] send in
            try await clock.sleep(for: Self.messageDuration)
            await send(.messageExpired)
        }
        .cancellable(id: CancelID.message, cancelInFlight: true)
    }
}
