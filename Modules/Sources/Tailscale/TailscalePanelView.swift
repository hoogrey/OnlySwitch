#if os(macOS)
import ComposableArchitecture
import Extensions
import SwiftUI

/// Device controls for embedding in a host-managed panel and scroll view.
public struct TailscalePanelView: View {
    private let store: StoreOf<TailscaleFeature>
    private let compact: Bool
    private let openSettings: @MainActor () -> Void

    public init(store: StoreOf<TailscaleFeature>, compact: Bool, openSettings: @escaping @MainActor () -> Void) {
        self.store = store
        self.compact = compact
        self.openSettings = openSettings
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: compact ? 12 : 16) {
            HStack(spacing: 8) {
                Label("Tailscale".localized(), systemImage: "network").font(.headline)
                Spacer(minLength: 4)
                if store.isBusy { ProgressView().controlSize(.small) }
                Button("Tailscale Refresh".localized(), systemImage: "arrow.clockwise") { store.send(.refresh) }
                    .labelStyle(.iconOnly)
                    .help("Tailscale Refresh".localized())
                    .disabled(store.isBusy)
                Button("Tailscale Settings".localized(), systemImage: "gearshape", action: openSettings)
                    .labelStyle(.iconOnly)
                    .help("Tailscale Settings".localized())
            }
            TailscaleConnectionView(store: store)
            if let error = store.error { errorView(error) }
            if let snapshot = store.snapshot {
                Divider()
                TailscaleDeviceListView(store: store, snapshot: snapshot, compact: compact, openAccounts: openSettings)
            } else if store.isLoading {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
            } else if store.error == nil {
                Text("Tailscale No Accounts".localized()).foregroundStyle(.secondary)
                Button("Tailscale Accounts".localized(), action: openSettings)
            }
        }
        .padding(compact ? 12 : 20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func errorView(_ error: TailscaleError) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(error.localizationKey.localized(), systemImage: "exclamationmark.triangle")
                .fixedSize(horizontal: false, vertical: true)
            if error == .notInstalled {
                Button("Tailscale Install".localized()) { store.send(.openDownload) }
            } else if error == .authenticationRequired || error == .invalidAccount {
                Button("Tailscale Accounts".localized(), action: openSettings)
            } else {
                Button("Tailscale Open App".localized()) { store.send(.openApplication) }
            }
        }
        .font(.callout)
    }
}
#endif
