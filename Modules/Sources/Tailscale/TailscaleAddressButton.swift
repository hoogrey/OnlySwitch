#if os(macOS)
import ComposableArchitecture
import Extensions
import SwiftUI

struct TailscaleAddressButton: View {
    let store: StoreOf<TailscaleFeature>
    let address: String
    var deviceID: String? = nil

    var body: some View {
        Button {
            if deviceID == nil { store.send(.copyLocalAddress) }
            else if let deviceID { store.send(.copyDeviceAddress(deviceID)) }
        } label: {
            HStack(spacing: 5) {
                if deviceID == nil { Text("Tailscale Local IP".localized()).foregroundStyle(.secondary) }
                Text(address).fontDesign(.monospaced).privacySensitive()
                Image(systemName: store.copiedAddress == address ? "checkmark" : "doc.on.doc")
                    .foregroundStyle(store.copiedAddress == address ? Color.green : Color.secondary)
                    .accessibilityHidden(true)
                if store.copiedAddress == address {
                    Text("Tailscale Copied".localized()).foregroundStyle(.secondary)
                }
            }.font(.caption)
        }.buttonStyle(.plain)
            .disabled(store.isBusy)
            .help((store.copiedAddress == address ? "Tailscale Copied" : "Tailscale Copy IP").localized())
            .accessibilityLabel("\((deviceID == nil ? "Tailscale Local IP" : "Tailscale Copy IP").localized()) \(address)")
    }

}
#endif
