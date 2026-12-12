import ComposableArchitecture
import Extensions
import OnlyControl
import SwiftUI
import Utilities

/// Time, date, Pomodoro countdown, AirPods battery and the edit button.
struct OnlyControlHeaderView: View {
    let store: StoreOf<OnlyControlReducer>
    @State private var layoutName = ""
    @State private var nameAction: NameAction?
    @State private var showNameAlert = false
    @State private var confirmDelete = false
    @ObservedObject private var languageManager = LanguageManager.sharedManager

    var body: some View {
        WithPerceptionTracking {
            HStack(alignment: .top, spacing: 16) {
                clock
                Spacer(minLength: 16)
                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 12) {
                        TimerCountDownView(ptswitch: PomodoroTimerSwitch.shared, showImage: true)
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                        layoutMenu
                        editButton
                    }
                    if store.isAirPodsConnected && !store.airPodsLevels.isEmpty {
                        AirPodsBatteryGaugeView(levels: store.airPodsLevels)
                            .fixedSize()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .alert(nameAction?.title.localized() ?? "", isPresented: $showNameAlert) {
                TextField("Layout Name".localized(), text: $layoutName)
                Button("Cancel".localized(), role: .cancel) { nameAction = nil }
                Button("Save".localized()) {
                    switch nameAction {
                    case .create: store.send(.layout(.createLayout(layoutName)))
                    case .duplicate: store.send(.layout(.duplicateLayout(layoutName)))
                    case .rename: store.send(.layout(.renameLayout(layoutName)))
                    case nil: break
                    }
                    nameAction = nil
                }.disabled(!OnlyControlLayouts.validName(layoutName))
            }
            .alert("Delete This Layout?".localized(), isPresented: $confirmDelete) {
                Button("Cancel".localized(), role: .cancel) {}
                Button("Delete".localized(), role: .destructive) { store.send(.layout(.deleteLayout)) }
            }
            .alert(store.layout.fileError == .exportFailed ? "This layout cannot be exported.".localized() : "This layout cannot be imported.".localized(), isPresented: Binding(
                get: { store.layout.fileError != nil }, set: { if !$0 { store.send(.layout(.dismissFileError)) } }
            )) { Button("OK".localized()) { store.send(.layout(.dismissFileError)) } }
        }
    }

    private enum NameAction {
        case create, duplicate, rename
        var title: String {
            switch self {
            case .create: "New Layout"
            case .duplicate: "Duplicate Layout"
            case .rename: "Rename Layout"
            }
        }
    }

    @ViewBuilder private var layoutMenu: some View {
        if store.layout.canEdit, let layouts = store.layout.layouts {
            Menu {
                ForEach(layouts.layouts) { item in
                    Button {
                        store.send(.layout(.selectLayout(item.id)))
                    } label: {
                        if item.id == layouts.currentID { Label(item.name, systemImage: "checkmark") }
                        else { Text(item.name) }
                    }
                }
                Divider()
                Button("New Layout".localized()) { layoutName = ""; nameAction = .create; showNameAlert = true }
                    .disabled(!layouts.canAdd)
                Button("Duplicate Layout".localized()) {
                    layoutName = String(String(format: "Copy of %@".localized(), layouts.currentName).prefix(100))
                    nameAction = .duplicate; showNameAlert = true
                }.disabled(!layouts.canAdd)
                Button("Rename Layout".localized()) { layoutName = layouts.currentName; nameAction = .rename; showNameAlert = true }
                Button("Delete Layout".localized(), role: .destructive) { confirmDelete = true }
                    .disabled(layouts.layouts.count <= 1)
                Divider()
                Button("Import Layout".localized()) { store.send(.layout(.importRequested)) }
                    .disabled(!layouts.canAdd)
                Button("Export Layout".localized()) { store.send(.layout(.exportRequested)) }
            } label: {
                Label(layouts.currentName, systemImage: "square.grid.2x2")
                    .lineLimit(1).frame(maxWidth: 130)
            }
            .help("Layouts".localized())
        }
    }

    /// `.everyMinute` fires on the minute boundary, unlike a free-running 60 s timer.
    private var clock: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 2) {
                Text(context.date, style: .time)
                    .font(.system(size: 60, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(context.date, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .environment(\.locale, Locale(identifier: languageManager.currentLang))
        }
        .layoutPriority(1)
    }

    @ViewBuilder
    private var editButton: some View {
        if store.layout.isEditing {
            Button("Done".localized()) { store.send(.layout(.doneTapped)) }
                .buttonStyle(.borderedProminent)
        } else if store.layout.canEnterEditMode {
            Button("Edit Controls".localized(), systemImage: "slider.horizontal.3") {
                store.send(.layout(.editTapped))
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .font(.title3)
            .help("Edit Controls".localized())
        }
    }
}
