import ComposableArchitecture
import Defines
import Testing
@testable import AppFeature

@MainActor
struct OnlyControlDashboardVisibilityTests {
    @Test func dashboardRefreshRequiresAVisibleWindow() async {
        let fetchCount = LockIsolated(0)
        let store = TestStore(initialState: OnlyControlReducer.State()) {
            OnlyControlReducer()
        } withDependencies: {
            $0.onlyControlClient.fetchShortcutsList = { [] }
            $0.onlyControlClient.fetchEvolutionList = { [] }
            $0.onlyControlClient.fetchSwitchList = {
                fetchCount.withValue { $0 += 1 }
                return []
            }
        }
        store.exhaustivity = .off

        await store.send(.refreshDashboard)
        await store.send(.refreshSingleSwitchType(.airPods))
        await store.finish()
        #expect(fetchCount.value == 0)

        var visible = OnlyControlReducer.State()
        visible.isWindowVisible = true
        let openStore = TestStore(initialState: visible) {
            OnlyControlReducer()
        } withDependencies: {
            $0.onlyControlClient.fetchSwitchList = {
                fetchCount.withValue { $0 += 1 }
                return []
            }
            $0.onlyControlClient.fetchShortcutsList = { [] }
            $0.onlyControlClient.fetchEvolutionList = { [] }
        }
        openStore.exhaustivity = .off
        await openStore.send(.refreshDashboard)
        await openStore.receive(\.updateItems)
        await openStore.finish()
        #expect(fetchCount.value == 1)
    }
}
