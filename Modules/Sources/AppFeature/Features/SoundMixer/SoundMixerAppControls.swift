import Extensions
import SwiftUI

/// The independent EQ disclosure, volume slider, and mute controls for an app.
struct SoundMixerAppControls: View {
    let row: SoundMixerVM.AppRow
    let isExpanded: Bool
    let onToggleExpanded: () -> Void
    let onToggleMute: () -> Void
    let onChange: (Double) -> Void
    let onCommit: (Double) -> Void

    var body: some View {
        VStack(spacing: 2) {
            Button(action: onToggleExpanded) {
                HStack(spacing: 10) {
                    Text(row.name)
                        .font(.system(size: 11))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.forward")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 20)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(String(format: "Equalizer for %@".localized(), row.name))
            .accessibilityLabel(Text(String(format: "Equalizer for %@".localized(), row.name)))
            .accessibilityValue(Text(isExpanded ? "Expanded".localized() : "Collapsed".localized()))

            HStack(spacing: 10) {
                MixerSlider(value: row.volume, height: 12, leadingSymbol: nil, trailingSymbol: nil,
                            label: row.name, onChange: onChange, onCommit: onCommit)
                Button(action: onToggleMute) {
                    Image(systemName: speakerSymbol)
                        .font(.system(size: 10))
                        .foregroundStyle(row.isMuted ? .secondary : .primary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(row.isMuted ? "Unmute".localized() : "Mute".localized()))
            }
            .frame(height: 20)
        }
    }

    private var speakerSymbol: String {
        if row.isMuted { return "speaker.slash.fill" }
        if row.volume <= 0 { return "speaker.fill" }
        if row.volume < 34 { return "speaker.wave.1.fill" }
        if row.volume < 67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}
