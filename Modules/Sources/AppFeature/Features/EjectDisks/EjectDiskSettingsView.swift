import ComposableArchitecture
import Extensions
import SwiftUI

struct EjectDiskSettingsView: View {
    @State private var store = Store(initialState: EjectDiskFeature.State()) { EjectDiskFeature() }

    var body: some View {
        GroupBox("Eject Disk Settings".localized()) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Excluded volumes protect their entire disk".localized())
                    .font(.callout).foregroundStyle(.secondary)
                if let snapshot = store.snapshot {
                    Toggle("Only eject DMG disk images".localized(), isOn: Binding(
                        get: { store.snapshot?.preferences.diskImagesOnly ?? false },
                        set: { store.send(.imagesOnly($0)) }
                    )).disabled(store.busy)
                    ForEach(Array(snapshot.disks.enumerated()), id: \.offset) { _, disk in
                        HStack {
                            Toggle("\("Exclude".localized()): \(disk.displayName)", isOn: Binding(
                                get: { store.snapshot?.isExcluded(disk) ?? false },
                                set: { store.send(.exclude(disk.id, $0)) }
                            ))
                            .disabled(!snapshot.canIdentify(disk) || store.busy)
                            .privacySensitive()
                            Text((disk.eligible && snapshot.canIdentify(disk) ? (disk.isImage ? "Disk image" : "External disk") : "Protected or unavailable").localized())
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(snapshot.offlineExclusions, id: \.self) { id in
                        HStack {
                            Text("\("Offline exclusion".localized()): \(id)")
                                .textSelection(.enabled).privacySensitive()
                            Spacer()
                            Button("Remove".localized()) { store.send(.removeExclusion(id)) }.disabled(store.busy)
                        }
                    }
                    ForEach(snapshot.outcomes) { outcome in
                        Text("\(outcome.displayName): \((outcome.failure ?? "Ejected").localized())")
                            .foregroundStyle(outcome.failure == nil ? Color.secondary : Color.red)
                            .textSelection(.enabled).privacySensitive()
                    }
                }
                if let error = store.error {
                    Text(error.localized()).foregroundStyle(.red).textSelection(.enabled).privacySensitive()
                }
                HStack {
                    Button("Refresh disks".localized()) { store.send(.refresh) }.disabled(store.busy)
                    Button("Eject eligible disks".localized()) { store.send(.eject) }
                        .disabled(store.busy || store.snapshot == nil)
                    if store.busy { ProgressView().controlSize(.small) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
        .onAppear { store.send(.refresh) }
    }
}
