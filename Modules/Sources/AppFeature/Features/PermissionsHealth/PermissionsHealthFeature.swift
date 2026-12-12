import ComposableArchitecture

@Reducer
struct PermissionsHealthFeature {
    @ObservableState
    struct State: Equatable {
        var snapshot: PermissionsHealthSnapshot?
        var showUpdateReview = false
        var openingFailure = false
    }
    enum Action: Equatable {
        case updated, dismissReview, reviewPermissions
        case refresh
        case snapshotLoaded(PermissionsHealthSnapshot)
        case openSettings(PermissionSettingsDestination)
        case settingsOpened(Bool)
    }
    @Dependency(\.permissionsHealth) var client
    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .dismissReview:
                state.showUpdateReview = false
                return .none
            case .reviewPermissions:
                state.showUpdateReview = false
                return .run { _ in await client.showReview() }
            case .updated:
                state.showUpdateReview = true
                fallthrough
            case .refresh:
                return .run { send in await send(.snapshotLoaded(client.inspect())) }
            case let .snapshotLoaded(snapshot):
                state.snapshot = snapshot
                return .none
            case let .openSettings(destination):
                return .run { send in await send(.settingsOpened(client.openSettings(destination))) }
            case let .settingsOpened(success):
                state.openingFailure = !success
                return .none
            }
        }
    }
}
