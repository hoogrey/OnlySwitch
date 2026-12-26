import ComposableArchitecture
import Foundation

@Reducer
struct EjectDiskFeature {
    @ObservableState
    struct State: Equatable {
        var snapshot: EjectDiskSnapshot?
        var busy = false
        var error: String?
    }
    enum Action: Equatable {
        case refresh, loaded(EjectDiskSnapshot), failed(String), saved(EjectDiskPreferences)
        case imagesOnly(Bool), exclude(String, Bool), removeExclusion(String)
        case eject, finished([EjectDiskOutcome])
    }
    @Dependency(\.ejectDisk) var client
    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .refresh:
                guard !state.busy else { return .none }
                state.error = nil
                state.busy = true
                return refresh()
            case let .loaded(snapshot):
                state.snapshot = snapshot
                state.busy = false
                return .none
            case let .failed(message):
                state.busy = false
                state.error = message
                return .none
            case let .saved(preferences):
                state.error = nil
                state.snapshot?.preferences = preferences
                state.busy = false
                return .none
            case let .imagesOnly(value):
                guard !state.busy, var preferences = state.snapshot?.preferences else { return .none }
                preferences.diskImagesOnly = value
                state.busy = true
                return save(preferences)
            case let .exclude(id, excluded):
                guard !state.busy, !id.isEmpty, var preferences = state.snapshot?.preferences else { return .none }
                guard let disks = state.snapshot?.disks,
                      let selected = disks.first(where: { $0.id == id }),
                      state.snapshot?.canIdentify(selected) == true else { return .none }
                let identities = disks.filter { $0.group == selected.group }.map(\.id).filter { !$0.isEmpty }
                if excluded { preferences.excludedIdentifiers.formUnion(identities) }
                else { preferences.excludedIdentifiers.subtract(identities) }
                state.busy = true
                return save(preferences)
            case let .removeExclusion(id):
                guard !state.busy, var preferences = state.snapshot?.preferences else { return .none }
                guard state.snapshot?.offlineExclusions.contains(id) == true else { return .none }
                preferences.excludedIdentifiers.remove(id)
                state.busy = true
                return save(preferences)
            case .eject:
                guard !state.busy, state.snapshot != nil else { return .none }
                state.busy = true
                state.error = nil
                return .run { send in
                    do { await send(.finished(try await client.eject())) }
                    catch { await send(.failed(error.localizedDescription)) }
                }
            case let .finished(outcomes):
                state.snapshot?.outcomes = outcomes
                if outcomes.isEmpty { state.error = "No eligible disks" }
                return refresh()
            }
        }
    }
    private func refresh() -> Effect<Action> {
        .run { send in
            do { await send(.loaded(try await client.snapshot())) }
            catch { await send(.failed(error.localizedDescription)) }
        }
    }

    private func save(_ preferences: EjectDiskPreferences) -> Effect<Action> {
        .run { send in
            do { try await client.save(preferences); await send(.saved(preferences)) }
            catch { await send(.failed(error.localizedDescription)) }
        }
    }
}
