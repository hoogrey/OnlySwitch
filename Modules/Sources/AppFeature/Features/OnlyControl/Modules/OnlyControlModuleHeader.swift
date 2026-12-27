import AppKit
import Extensions
import OnlyControl
import SwiftUI

/// Title row of a summary module. The whole row opens the module's full tab.
struct OnlyControlModuleHeader: View {
    let entry: OnlyControlCatalogEntry
    var showsDetails = true
    let onShowDetails: () -> Void

    var body: some View {
        if showsDetails {
            Button(action: onShowDetails) {
                headerLabel.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Show Details".localized())
            .accessibilityHint(Text("Show Details".localized()))
        } else {
            headerLabel
        }
    }

    private var headerLabel: some View {
        HStack(spacing: 6) {
            icon
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
            Text(entry.title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            Spacer(minLength: 0)
            if showsDetails {
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private var icon: some View {
        if let data = entry.iconData, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFit()
        } else if let assetName = entry.assetName {
            Image(assetName).renderingMode(.template).resizable().scaledToFit().foregroundStyle(.secondary)
        } else if let symbol = entry.symbolName {
            Image(systemName: symbol).foregroundStyle(.secondary)
        }
    }
}
