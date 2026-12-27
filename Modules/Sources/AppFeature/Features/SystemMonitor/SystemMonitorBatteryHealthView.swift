import Extensions
import SwiftUI
import SystemMonitor

/// Shared by the regular and compact System Monitor cards.
struct SystemMonitorBatteryHealthView: View {
    let health: SystemMonitorBatteryHealth?
    let history: SystemMonitorHistory
    @Binding var isExpanded: Bool

    private typealias Format = SystemMonitorBatteryHealthPresentation
    private var capacity: String? {
        health?.estimatedMaximumCapacity.map(SystemMonitorFormatter.percentage)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 10) {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow {
                        fact("Estimated Maximum Capacity", value: capacity)
                        fact("Cycle Count", value: health?.cycleCount.map { $0.formatted() })
                    }
                    GridRow {
                        fact("Battery Temperature", value: health?.temperatureCelsius.map { Format.temperatureText($0) })
                        fact("Adapter Power", value: health?.adapterPowerWatts.map { Format.adapterText($0) })
                            .help("Power reported by the adapter, not the current draw.".localized())
                    }
                }
                Divider()
                LabeledContent("Net Battery Power".localized()) {
                    Text(health?.netPowerWatts.map { Format.powerText($0) } ?? "Unavailable".localized())
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .bold()
                }
                .font(.subheadline)
                SystemMonitorBatteryPowerChartView(history: history)
                Text("Positive values mean charging, negative values mean discharging.".localized())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 6)
        } label: {
            HStack {
                Text("Battery Health".localized())
                    .fontWeight(.medium)
                Spacer(minLength: 6)
                if !isExpanded, let capacity {
                    Text("≈\(capacity)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text(verbatim: "\("Estimated Maximum Capacity".localized()) \(capacity)"))
                }
            }
            .accessibilityElement(children: .combine)
        }
        .disclosureGroupStyle(FullWidthDisclosureGroupStyle())
    }

    private func fact(_ key: String, value: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(key.localized())
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(value ?? "Unavailable".localized())
                .font(.body.monospacedDigit())
                .fontWeight(.medium)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
