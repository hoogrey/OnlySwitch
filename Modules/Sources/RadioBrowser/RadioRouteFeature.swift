import ComposableArchitecture
import Foundation

public struct RadioRouteChange: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let date: Date
    public let routeIndex: Int
    public let manual: Bool
    public init(id: UUID = UUID(), date: Date = Date(), routeIndex: Int, manual: Bool) {
        self.id = id; self.date = date; self.routeIndex = routeIndex; self.manual = manual
    }
}

@Reducer
public struct RadioRouteFeature {
    @ObservableState
    public struct State: Equatable {
        public let favorite: RadioFavorite
        public var playback: RadioPlaybackStatus
        public var measurements: [RadioRouteMeasurement] = []
        public var testing = false
        public var generation = UUID()
        public init(favorite: RadioFavorite, playback: RadioPlaybackStatus) {
            self.favorite = favorite; self.playback = playback
        }
        public var addresses: [String] { [favorite.streamURL] + favorite.backupURLs }
        public var isCurrent: Bool { playback.previewingStationID == nil && playback.currentID == favorite.id && playback.sessionID != nil }
    }
    public enum Action: Sendable {
        case testTapped, cancelTapped, disappeared
        case measured(UUID, RadioRouteMeasurement)
        case finished(UUID)
        case playbackChanged(RadioPlaybackStatus)
        case selectTapped(Int)
    }
    private enum CancelID { case probe }
    @Dependency(\.radioRouteProbe) var probe
    @Dependency(\.radioLibraryClient) var library
    public init() {}
    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .testTapped:
                state.testing = true
                state.measurements = []
                state.generation = UUID()
                let generation = state.generation
                let addresses = state.addresses
                return .run { [probe] send in
                    for (index, address) in addresses.enumerated() {
                        try Task.checkCancellation()
                        let result: RadioRouteMeasurement
                        do {
                            result = try await probe.measure(index, address)
                        } catch {
                            try Task.checkCancellation()
                            result = .init(routeIndex: index, milliseconds: nil, failed: true)
                        }
                        try Task.checkCancellation()
                        await send(.measured(generation, result))
                    }
                    await send(.finished(generation))
                }.cancellable(id: CancelID.probe, cancelInFlight: true)
            case .cancelTapped, .disappeared:
                state.testing = false
                state.generation = UUID()
                return .cancel(id: CancelID.probe)
            case let .measured(generation, result):
                guard state.testing, state.generation == generation, state.addresses.indices.contains(result.routeIndex) else { return .none }
                state.measurements.removeAll { $0.routeIndex == result.routeIndex }
                state.measurements.append(result)
                return .none
            case let .finished(generation):
                guard state.generation == generation else { return .none }
                state.testing = false
                return .none
            case let .playbackChanged(playback):
                let changedStation = state.playback.currentID != playback.currentID
                    || state.playback.previewingStationID != playback.previewingStationID
                state.playback = playback
                guard changedStation, state.testing else { return .none }
                state.testing = false
                state.generation = UUID()
                return .cancel(id: CancelID.probe)
            case let .selectTapped(index):
                guard state.isCurrent, state.addresses.indices.contains(index), let session = state.playback.sessionID else { return .none }
                return .run { @MainActor [library, station = state.favorite.id] _ in
                    library.selectRoute(station, session, index)
                }
            }
        }
    }
}
