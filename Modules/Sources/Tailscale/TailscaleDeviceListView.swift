#if os(macOS)
import ComposableArchitecture
import Extensions
import SwiftUI

struct TailscaleDeviceListView: View {
    let store: StoreOf<TailscaleFeature>
    let snapshot: TailscaleSnapshot
    let compact: Bool
    let openAccounts: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Tailscale Devices".localized()).font(.headline)
                Spacer()
                if store.displayedStatus == .running && snapshot.devicesAvailable {
                    Text("\(snapshot.devices.filter { $0.online == true }.count) / \(snapshot.devices.count) \("Tailscale Online".localized())")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if store.activeAccountID == nil {
                Text((snapshot.accounts.isEmpty ? "Tailscale No Accounts" : "Tailscale Login Required").localized()).foregroundStyle(.secondary)
                Button("Tailscale Accounts".localized(), action: openAccounts)
            } else if store.displayedStatus != .running {
                Text(store.displayedStatus.localizationKey.localized()).foregroundStyle(.secondary)
            } else if !snapshot.devicesAvailable {
                Text("Tailscale Client Unavailable".localized()).foregroundStyle(.secondary)
            } else if snapshot.devices.isEmpty {
                Text("Tailscale No Devices".localized()).foregroundStyle(.secondary)
            } else {
                let sortedDevices = store.sortedDevices
                ForEach(sortedDevices) { device in
                    deviceRow(device)
                    if device.id != sortedDevices.last?.id { Divider() }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func deviceRow(_ device: TailscaleDevice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    deviceIdentity(device)
                    Spacer(minLength: 8)
                    deviceActions(device)
                }
                VStack(alignment: .leading, spacing: 8) {
                    deviceIdentity(device)
                    deviceActions(device)
                }
            }
            if store.probingDeviceID == device.id && store.probeResults[device.id] == nil {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Tailscale Checking".localized())
                }.font(.caption).foregroundStyle(.secondary)
            }
            if let result = store.probeResults[device.id] { probeResult(result) }
            if let history = store.histories[device.id] { TailscaleLatencyView(history: history) }
        }.padding(.vertical, 4)
    }

    private func deviceIdentity(_ device: TailscaleDevice) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(device.name).font(.subheadline.weight(.medium)).lineLimit(1).privacySensitive()
                Label((device.online == true ? "Tailscale Online" : device.online == false ? "Tailscale Offline" : "Tailscale Unknown").localized(),
                      systemImage: device.online == true ? "circle.fill" : "circle")
                    .font(.caption).foregroundStyle(device.online == true ? Color.green : Color.secondary)
                    .fixedSize()
            }
            if let address = device.ipAddress {
                TailscaleAddressButton(store: store, address: address, deviceID: device.id)
            }
        }
    }

    private func deviceActions(_ device: TailscaleDevice) -> some View {
        HStack(spacing: 8) {
            if device.ipAddress != nil {
                if store.probingDeviceID == device.id {
                    Button("Tailscale Stop Check".localized(), systemImage: "stop.circle") { store.send(.stopProbe) }
                        .modifier(TailscaleCompactLabel(compact: compact))
                        .help("Tailscale Stop Check".localized())
                } else {
                    Button("Tailscale Check Connection".localized(), systemImage: "waveform.path") { store.send(.probeDevice(device.id)) }
                        .modifier(TailscaleCompactLabel(compact: compact))
                        .help("Tailscale Check Connection".localized())
                        .disabled(store.isBusy || store.probingDeviceID != nil)
                }
            }
            Button { store.send(.togglePin(device.id)) } label: {
                Image(systemName: store.pinnedDeviceIDs.contains(device.id) ? "pin.fill" : "pin")
            }.help((store.pinnedDeviceIDs.contains(device.id) ? "Tailscale Unpin" : "Tailscale Pin").localized())
                .accessibilityLabel((store.pinnedDeviceIDs.contains(device.id) ? "Tailscale Unpin" : "Tailscale Pin").localized())
                .disabled(store.isBusy)
        }.fixedSize()
    }

    @ViewBuilder private func probeResult(_ result: TailscaleProbeResult) -> some View {
        switch result {
        case .failed(let error):
            Text(error.localizationKey.localized()).font(.caption).foregroundStyle(.secondary)
        case .noConnection:
            Text("Tailscale No Connection".localized()).font(.caption).foregroundStyle(.secondary)
        case .connected(let probe):
            Text("\(probe.route.localizationKey.localized()) · \(probe.latency)")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

}

private struct TailscaleCompactLabel: ViewModifier {
    let compact: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if compact { content.labelStyle(.iconOnly) }
        else { content.labelStyle(.titleAndIcon) }
    }
}
#endif
