#if os(macOS)
import ComposableArchitecture
import Extensions
import SwiftUI

struct TailscaleConnectionView: View {
    let store: StoreOf<TailscaleFeature>

    var body: some View {
        if let snapshot = store.snapshot {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Label(store.displayedStatus.localizationKey.localized(), systemImage: store.displayedStatus == .running ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(store.displayedStatus == .running ? Color.green : Color.secondary)
                        if let active = snapshot.accounts.first(where: \.isActive) {
                            Text("·")
                            Text(active.title).lineLimit(1).privacySensitive()
                        }
                    }.font(.callout)
                    if let address = store.localAddress {
                        TailscaleAddressButton(store: store, address: address)
                    }
                }
                Spacer(minLength: 8)
                if !store.snapshotFailed, store.activeAccountID != nil {
                    Toggle("Tailscale Connection".localized(), isOn: Binding(get: { store.displayedStatus == .running }, set: { store.send(.connectChanged($0)) }))
                        .labelsHidden().toggleStyle(.switch).disabled(store.isBusy)
                        .accessibilityLabel("Tailscale Connection".localized())
                }
            }
        }
    }
}
#endif
