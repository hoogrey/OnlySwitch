#if os(macOS)
import ComposableArchitecture
import Extensions
import SwiftUI

struct TailscaleDeviceListView: View {
    @Environment(\.settingsReveal) private var reveal
    let store: StoreOf<TailscaleFeature>
    let snapshot: TailscaleSnapshot
    let compact: Bool
    let openAccounts: @MainActor () -> Void

    private var pinKey: String {
        reveal?.key == "Tailscale Unpin" ? "Tailscale Unpin" : "Tailscale Pin"
    }

    private func deviceHeadingTarget(pinTarget: String?) -> String {
        guard let key = reveal?.key, key == pinKey || key == "Tailscale Check Connection" else { return "Tailscale Devices" }
        let available = store.activeAccountID != nil && store.displayedStatus == .running && snapshot.devicesAvailable
        let hasTarget = key == pinKey ? pinTarget != nil : snapshot.devices.contains { $0.ipAddress != nil }
        return available && hasTarget ? "Tailscale Devices" : key
    }

    var body: some View {
        let sortedDevices = store.sortedDevices
        let pinTarget = TailscaleDevice.pinTarget(in: sortedDevices, pinnedIDs: store.pinnedDeviceIDs,
                                                 unpin: pinKey == "Tailscale Unpin")
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Tailscale Devices".localized()).font(.headline)
                    .settingsTarget(deviceHeadingTarget(pinTarget: pinTarget))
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
                let firstAddress = sortedDevices.first { $0.ipAddress != nil }?.id
                ForEach(sortedDevices) { device in
                    deviceRow(device, first: device.id == pinTarget, firstAddress: device.id == firstAddress)
                    if device.id != sortedDevices.last?.id { Divider() }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func deviceRow(_ device: TailscaleDevice, first: Bool, firstAddress: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    deviceIdentity(device)
                    Spacer(minLength: 8)
                    deviceActions(device, first: first, firstAddress: firstAddress)
                }
                VStack(alignment: .leading, spacing: 8) {
                    deviceIdentity(device)
                    deviceActions(device, first: first, firstAddress: firstAddress)
                }
            }
            if store.probingDeviceID == device.id && store.probeResults[device.id] == nil {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Tailscale Checking".localized())
                }.font(.caption).foregroundStyle(.secondary)
            }
            if let result = store.probeResults[device.id] { probeResult(result) }
            if let history = store.histories[device.id] {
                TailscaleLatencyView(history: history, current: store.probeResults[device.id]?.reply)
                let copied = store.copiedDiagnosticsID == device.id
                Button((copied ? "Tailscale Copied" : "Tailscale Copy Diagnostics").localized(),
                       systemImage: copied ? "checkmark" : "doc.on.doc") {
                    store.send(.copyDiagnostics(device.id))
                }
                .font(.caption)
                .disabled(store.isBusy)
            }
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

    private func deviceActions(_ device: TailscaleDevice, first: Bool, firstAddress: Bool) -> some View {
        HStack(spacing: 8) {
            if device.ipAddress != nil {
                if store.probingDeviceID == device.id {
                    Button("Tailscale Restart Check".localized(), systemImage: "arrow.clockwise") { store.send(.restartProbe(device.id)) }
                        .modifier(TailscaleCompactLabel(compact: compact))
                        .help("Tailscale Restart Check".localized())
                        .settingsTarget("Tailscale Check Connection", enabled: !compact)
                    Button("Tailscale Stop Check".localized(), systemImage: "stop.circle") { store.send(.stopProbe) }
                        .modifier(TailscaleCompactLabel(compact: compact))
                        .help("Tailscale Stop Check".localized())
                } else {
                    let title = store.histories[device.id] == nil ? "Tailscale Check Connection" : "Tailscale Restart Check"
                    Button(title.localized(), systemImage: "waveform.path") { store.send(.probeDevice(device.id)) }
                        .modifier(TailscaleCompactLabel(compact: compact))
                        .help(title.localized())
                        .settingsTarget("Tailscale Check Connection", enabled: !compact && firstAddress && store.probingDeviceID == nil)
                        .disabled(store.isBusy || store.probingDeviceID != nil)
                }
            }
            Button { store.send(.togglePin(device.id)) } label: {
                Image(systemName: store.pinnedDeviceIDs.contains(device.id) ? "pin.fill" : "pin")
            }.help((store.pinnedDeviceIDs.contains(device.id) ? "Tailscale Unpin" : "Tailscale Pin").localized())
                .accessibilityLabel((store.pinnedDeviceIDs.contains(device.id) ? "Tailscale Unpin" : "Tailscale Pin").localized())
                .disabled(store.isBusy)
                .settingsTarget(pinKey, enabled: !compact && first)
        }.fixedSize()
    }

    @ViewBuilder private func probeResult(_ result: TailscaleProbeResult) -> some View {
        switch result {
        case .failed(let error):
            Text("\("Tailscale Probe CLI Failure".localized()): \(error.localizationKey.localized())").font(.caption).foregroundStyle(.secondary)
        case .noConnection:
            Label("Tailscale Probe Timeout".localized(), systemImage: "clock.badge.exclamationmark")
                .font(.caption).foregroundStyle(.orange)
        case .connected(let probe):
            Label("\(probe.status) · \(probe.displayedLatency)", systemImage: "checkmark.circle")
                .font(.caption.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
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
