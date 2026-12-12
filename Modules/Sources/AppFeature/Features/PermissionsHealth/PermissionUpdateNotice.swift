import ComposableArchitecture
import Extensions
import SwiftUI

struct PermissionUpdateNotice: View {
    let store: StoreOf<PermissionsHealthFeature>

    var body: some View {
        if store.showUpdateReview, let snapshot = store.snapshot {
            HStack(alignment: .top) {
                Button {
                    store.send(.reviewPermissions)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Review permissions after update".localized(), systemImage: "checkmark.shield")
                            .font(.headline)
                        Text(snapshot.reviewSummary)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button {
                    store.send(.dismissReview)
                } label: {
                    Label("Dismiss notification".localized(), systemImage: "xmark")
                        .labelStyle(.iconOnly)
                        .padding(4)
                }
                .buttonStyle(.borderless)
            }
            .padding(10)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 14)
            .padding(.top, 10)
        }
    }
}
