import SwiftUI
import ComposableArchitecture
import Extensions

struct PermissionsHealthView: View {
    let store: StoreOf<PermissionsHealthFeature>

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Permission status explanation".localized())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Recheck permissions".localized()) { store.send(.refresh) }
                        .settingsTarget("Recheck permissions")
                }
                if let snapshot = store.snapshot {
                    GroupBox("Screen Test".localized()) {
                        permissionRow("Accessibility", snapshot.accessibility, .accessibility)
                    }
                    .settingsTarget("Screen Test")
                    GroupBox {
                        VStack(spacing: 12) {
                            permissionRow("Accessibility", snapshot.accessibility, .accessibility)
                            Divider()
                            permissionRow("Screen Recording", snapshot.screenRecording, .screenRecording)
                        }
                    } label: {
                        featureTitle("Dock Preview", enabled: snapshot.dockEnabled)
                    }
                    .settingsTarget("Dock Preview")
                    skywalk(snapshot)
                    secondRow(snapshot)
                }
                Text("Permission troubleshooting".localized())
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .settingsScrollContainer()
        .safeAreaInset(edge: .bottom) {
            if store.openingFailure {
                Label("Permission settings open failed".localized(), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .padding(10)
                    .background(.regularMaterial, in: .rect(cornerRadius: 10))
            }
        }
        .onAppear {
            store.send(.dismissReview)
            store.send(.refresh)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.send(.refresh)
        }
    }

    @ViewBuilder
    private func skywalk(_ snapshot: PermissionsHealthSnapshot) -> some View {
        if snapshot.supportsSkywalk {
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    permissionRow("Screen Recording", snapshot.screenRecording, .screenRecording)
                    Divider()
                    permissionRow(snapshot.requiresSkywalkAccessibility ? "Accessibility" : "Screen Guide Accessibility",
                                  snapshot.accessibility, .accessibility)
                    Text("Screen Guide Permissions Footer".localized())
                        .font(.callout).foregroundStyle(.secondary)
                    Divider()
                    permissionRow("Permission Voice Microphone", snapshot.microphone, .microphone)
                        .settingsTarget("Screen Guide Microphone")
                }
            } label: {
                featureTitle("Screen Guide", enabled: snapshot.skywalkEnabled)
            }
            .settingsTarget("Screen Guide")
        } else {
            unsupported("Screen Guide", minimum: "26")
        }
    }

    @ViewBuilder
    private func secondRow(_ snapshot: PermissionsHealthSnapshot) -> some View {
        if snapshot.supportsSecondRow {
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    permissionRow("Accessibility", snapshot.accessibility, .accessibility)
                    Text("Second Row uses Accessibility to find and open menu bar icons.".localized())
                        .font(.callout).foregroundStyle(.secondary)
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        featureTitle("Use original menu bar icons", enabled: snapshot.usesOriginalIcons)
                        permissionRow("Permission Optional Icon Capture", snapshot.screenRecording, .screenRecording)
                    }
                    .settingsTarget("Use original menu bar icons")
                }
            } label: {
                featureTitle("Show hidden icons in a second row", enabled: snapshot.secondRowEnabled)
            }
            .settingsTarget("Show hidden icons in a second row")
        } else {
            unsupported("Show hidden icons in a second row", minimum: "15")
        }
    }

    private func unsupported(_ title: String, minimum: String) -> some View {
        GroupBox(title.localized()) {
            Text("Permission Minimum macOS %@".localizeWithFormat(arguments: minimum))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func featureTitle(_ title: String, enabled: Bool) -> some View {
        HStack {
            Text(title.localized())
            Spacer()
            Text((enabled ? "Enabled" : "Permission Feature Disabled").localized())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func permissionRow(_ title: String, _ observation: PermissionObservation,
                               _ destination: PermissionSettingsDestination) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                observationLabel(title, observation)
                Spacer(minLength: 8)
                settingsButton(destination)
            }
            VStack(alignment: .leading, spacing: 6) {
                observationLabel(title, observation)
                settingsButton(destination)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(4)
    }

    private func observationLabel(_ title: String, _ observation: PermissionObservation) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.localized()).fontWeight(.medium)
            Label(observation.titleKey.localized(),
                  systemImage: observation == .reportedAvailable ? "checkmark.circle" : "questionmark.circle")
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func settingsButton(_ destination: PermissionSettingsDestination) -> some View {
        Button(destination.buttonKey.localized()) { store.send(.openSettings(destination)) }
    }
}
