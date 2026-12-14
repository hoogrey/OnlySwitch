import ComposableArchitecture
import Defines
import SwiftUI
import Tailscale

/// Mounted only for the selected tab of a visible host. The settings window
/// owns a separate store so its account selection and login survive dismissal.
struct TailscalePanelContainer: View {
    let compact: Bool
    @StateObject private var store = Store(initialState: TailscaleFeature.State()) {
        TailscaleFeature()
    }

    var body: some View {
        TailscalePanelView(store: store, compact: compact) {
            if store.snapshot?.accounts.contains(where: \.isActive) == false ||
                store.error == .authenticationRequired || store.error == .invalidAccount {
                SettingsVM.shared.tailscaleStore.send(.tabChanged(.accounts))
            }
            SettingsVM.shared.selection = .Tailscale
            SettingsWindow.shared.show()
        }
        .onAppear { store.send(.appeared) }
        .task { await store.send(.monitorDevices).finish() }
        .onDisappear { store.send(.disappeared) }
        .onReceive(NotificationCenter.default.publisher(for: .changeSettings)) { event in
            guard event.object as? StoreOf<TailscaleFeature> !== store else { return }
            store.send(.refresh)
        }
        .onChange(of: store.snapshot?.connection) { previous, _ in
            if previous != nil { NotificationCenter.default.post(name: .changeSettings, object: store) }
        }
    }
}
