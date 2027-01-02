import ComposableArchitecture
import SwiftUI
import SystemMonitor
import Utilities

struct SystemMonitorPanelContainer: View {
    let isVisible: Bool
    // Defer the collector and its memory-pressure source until SwiftUI installs this host.
    @StateObject private var store: StoreOf<SystemMonitorReducer>

    init(isVisible: Bool) {
        self.isVisible = isVisible
        _store = StateObject(wrappedValue: Store(initialState: SystemMonitorReducer.State()) {
            SystemMonitorReducer()
        } withDependencies: {
            $0.systemMonitor = MacSystemMonitorCollector.liveClient(includeBatteryHealth: true)
        })
    }

    init(isVisible: Bool, store: @autoclosure @escaping () -> StoreOf<SystemMonitorReducer>) {
        self.isVisible = isVisible
        _store = StateObject(wrappedValue: store())
    }

    var body: some View {
        SystemMonitorPanelView(store: store)
            .onChange(of: isVisible, initial: true) { _, visible in
                store.send(.visibilityChanged(visible))
            }
            .onDisappear { store.send(.visibilityChanged(false)) }
    }
}

/// Only shows the monitor. The owner of the store starts and stops sampling.
struct SystemMonitorPanelView: View {
    let store: StoreOf<SystemMonitorReducer>
    @State private var preferences: SystemMonitorPreferences

    init(
        store: StoreOf<SystemMonitorReducer>,
        preferences: SystemMonitorPreferences = Preferences.shared.systemMonitorPreferences
    ) {
        self.store = store
        _preferences = State(initialValue: preferences)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: preferences.isCompactMode ? 6 : SystemMonitorTileMetrics.spacing) {
            if let snapshot = store.snapshot {
                if preferences.isCompactMode {
                    ForEach(preferences.panelMetrics(for: snapshot), id: \.self) { metric in
                        SystemMonitorCompactMetricView(
                            metric: metric, snapshot: snapshot,
                            batteryDetails: metric == .battery ? batteryDetails(snapshot.battery) : nil
                        )
                    }
                } else {
                    SystemMonitorTileGrid(
                        layout: SystemMonitorPanelLayout(metrics: preferences.panelMetrics(for: snapshot)),
                        snapshot: snapshot,
                        store: store
                    )
                }
            } else if let failure = store.lastFailure {
                ContentUnavailableView(
                    "System Monitor Unavailable".localized(), systemImage: "exclamationmark.triangle",
                    description: Text(failure)
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
            } else {
                ProgressView("Loading system status…".localized())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
            }
        }
        .padding(15)
        .onReceive(NotificationCenter.default.publisher(for: .systemMonitorPreferencesChanged)) { notification in
            guard let updated = notification.object as? SystemMonitorPreferences else { return }
            preferences = updated
        }
        .alert(
            "Application unavailable".localized(),
            isPresented: Binding(
                get: { store.processActivationFailure != nil },
                set: { if !$0 { store.send(.dismissProcessActivationFailure) } }
            )
        ) {
            Button("OK".localized()) { store.send(.dismissProcessActivationFailure) }
        } message: {
            Text("The application for this process is no longer available.".localized())
        }
    }

    private func batteryDetails(_ battery: MetricAvailability<SystemMonitorBattery>?) -> SystemMonitorBatteryHealthView? {
        guard let battery else { return nil }
        return SystemMonitorBatteryHealthView(
            health: battery.value?.health,
            history: store.history,
            isExpanded: Binding(
                get: { store.expandedMetrics.contains(.battery) },
                set: { if $0 != store.expandedMetrics.contains(.battery) { store.send(.toggleExpandedMetric(.battery)) } }
            )
        )
    }
}
