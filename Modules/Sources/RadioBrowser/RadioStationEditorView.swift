import ComposableArchitecture
import SwiftUI
import Extensions

/// The sheet for adding or editing a station by hand.
public struct RadioStationEditorView: View {
    @Bindable var store: StoreOf<RadioStationEditorFeature>
    @Environment(\.settingsReveal) private var reveal
    @FocusState private var focusedField: Field?

    private enum Field { case name, url, backups }

    /// Route navigation opens the add sheet when the library is empty.
    private var backupTarget: String {
        if store.editingID == nil, let key = reveal?.key,
           ["Radio Routes", "Radio Route Test", "Radio Route Select", "Radio Route History"].contains(key) {
            return key
        }
        return "Radio Backup URLs"
    }

    public init(store: StoreOf<RadioStationEditorFeature>) {
        self.store = store
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                RadioStationArtwork(name: store.name, url: nil, size: 40)
                Text(RadioStrings.text(store.editingID == nil ? "Radio Add Station" : "Radio Edit Station"))
                    .font(.title3.weight(.semibold))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(RadioStrings.text("Radio Station Name"))
                    .font(.callout.weight(.medium))
                TextField(RadioStrings.text("Radio Station Name Placeholder"), text: $store.name)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .name)
                    .onSubmit { focusedField = .url }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(RadioStrings.text("Radio Stream URL"))
                    .font(.callout.weight(.medium))
                TextField(RadioStrings.text("Radio Stream URL Placeholder"), text: $store.streamURL)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospaced())
                    .privacySensitive()
                    .focused($focusedField, equals: .url)
                    .onSubmit { store.send(.saveTapped) }
                Group {
                    if let issue = store.visibleIssue {
                        Label(issue.text, systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(.red)
                    } else {
                        Text(RadioStrings.text("Radio Stream URL Hint"))
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
                .animation(.easeOut(duration: 0.15), value: store.visibleIssue)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(RadioStrings.text("Radio Backup URLs"))
                    .font(.callout.weight(.medium))
                TextEditor(text: $store.backupURLsText)
                    .font(.body.monospaced())
                    .frame(height: 72)
                    .border(.quaternary)
                    .accessibilityLabel(RadioStrings.text("Radio Backup URLs"))
                    .privacySensitive()
                    .focused($focusedField, equals: .backups)
                    .settingsTarget(backupTarget)
            }

            HStack {
                Spacer()
                Button(RadioStrings.text("Radio Cancel"), role: .cancel) { store.send(.cancelTapped) }
                    .keyboardShortcut(.cancelAction)
                Button(RadioStrings.text("Radio Save")) { store.send(.saveTapped) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!store.canSave)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear { focusedField = reveal?.key == backupTarget ? .backups : .name }
    }
}
