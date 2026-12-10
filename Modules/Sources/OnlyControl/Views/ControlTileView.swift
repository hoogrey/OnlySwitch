import Extensions
import SwiftUI

/// A control (switch, button, Shortcut, Evolution) at any module size.
public struct ControlTileView: View {
    let viewState: ControlItemViewState
    let size: OnlyControlModuleSize
    let onActivate: () -> Void
    let onCopySubtitle: (() -> Void)?

    public init(
        viewState: ControlItemViewState,
        size: OnlyControlModuleSize,
        onActivate: @escaping () -> Void,
        onCopySubtitle: (() -> Void)? = nil
    ) {
        self.viewState = viewState
        self.size = size
        self.onActivate = onActivate
        self.onCopySubtitle = onCopySubtitle
    }

    public var body: some View {
        switch size {
        case .small:
            ControlItemView(
                viewState: viewState,
                onActivate: onActivate,
                onCopySubtitle: onCopySubtitle,
                fillsAvailableSpace: true
            )
        case .wide, .banner, .large:
            let isActive = viewState.status && viewState.controlType == .Switch
            Button(action: onActivate) {
                ControlTileLabel(viewState: viewState, isLarge: size == .large, isActive: isActive,
                                 hidesSubtitle: viewState.copyableSubtitle && onCopySubtitle != nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: size == .large ? .topLeading : .leading)
                    .padding(12)
                    .contentShape(.rect(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .onlyControlModuleBackground(isActive: isActive)
            .accessibilityLabel(viewState.title)
            .accessibilityValue(viewState.subtitle ?? "")
            .accessibilityAddTraits(viewState.status ? .isSelected : [])
            .overlay(alignment: .bottomTrailing) {
                if viewState.copyableSubtitle, let subtitle = viewState.subtitle, let onCopySubtitle {
                    Button(action: onCopySubtitle) {
                        Text(subtitle).font(.caption).lineLimit(1).minimumScaleFactor(0.65)
                            .padding(6).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(isActive ? .white : .secondary)
                    .help("Copy".localized())
                    .accessibilityLabel("Copy".localized())
                    .accessibilityValue(subtitle)
                    .padding(6)
                }
            }
        }
    }
}
