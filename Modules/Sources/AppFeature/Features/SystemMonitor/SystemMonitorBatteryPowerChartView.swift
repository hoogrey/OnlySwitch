import Extensions
import SwiftUI
import SystemMonitor

/// A signed battery-power history. Missing readings and sampling pauses never join lines.
struct SystemMonitorBatteryPowerChartView: View {
    let history: SystemMonitorHistory

    private var points: [SystemMonitorBatteryPowerPoint] {
        SystemMonitorBatteryHealthPresentation.powerPoints(history: history)
    }

    var body: some View {
        let points = points
        let domain = SystemMonitorBatteryHealthPresentation.powerDomain(points: points)
        let dates = history.snapshots.map(\.timestamp)
        if points.isEmpty {
            Text("No history available".localized())
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 60)
        } else {
            chart(points: points, domain: domain, dates: dates)
        }
    }

    private func chart(
        points: [SystemMonitorBatteryPowerPoint],
        domain: ClosedRange<Double>,
        dates: [Date]
    ) -> some View {
        VStack(spacing: 4) {
            Canvas { context, size in
                let left: CGFloat = 54
                let right = max(size.width - 4, left + 1)
                let top: CGFloat = 6
                let bottom = max(size.height - 5, top + 1)
                let magnitude = max(abs(domain.lowerBound), abs(domain.upperBound), 1)
                let low = domain.lowerBound / magnitude
                let span = domain.upperBound / magnitude - low
                func y(_ watts: Double) -> CGFloat {
                    bottom - CGFloat((watts / magnitude - low) / span) * (bottom - top)
                }
                let earliest = dates.min()?.timeIntervalSinceReferenceDate ?? 0
                let latest = dates.max()?.timeIntervalSinceReferenceDate ?? earliest
                let timeSpan = latest - earliest
                func x(_ date: Date) -> CGFloat {
                    guard timeSpan > 0, timeSpan.isFinite else { return (left + right) / 2 }
                    return left + CGFloat((date.timeIntervalSinceReferenceDate - earliest) / timeSpan) * (right - left)
                }

                for fraction in [0.0, 0.5, 1.0] {
                    let value = (low + (span * fraction)) * magnitude
                    let position = y(value)
                    var grid = Path()
                    grid.move(to: CGPoint(x: left, y: position))
                    grid.addLine(to: CGPoint(x: right, y: position))
                    context.stroke(grid, with: .color(.primary.opacity(0.10)), lineWidth: 0.5)
                    let label = Text(SystemMonitorBatteryHealthPresentation.powerText(value))
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    context.draw(label, at: CGPoint(x: left - 4, y: position), anchor: .trailing)
                }
                var zero = Path()
                zero.move(to: CGPoint(x: left, y: y(0)))
                zero.addLine(to: CGPoint(x: right, y: y(0)))
                context.stroke(zero, with: .color(.secondary.opacity(0.55)), lineWidth: 0.8)

                for group in Dictionary(grouping: points, by: \.segment).sorted(by: { $0.key < $1.key }) {
                    guard let first = group.value.first, let last = group.value.last else { continue }
                    var line = Path()
                    var area = Path()
                    let start = CGPoint(x: x(first.timestamp), y: y(first.watts))
                    if group.value.count == 1 {
                        let dot = CGRect(x: start.x - 2, y: start.y - 2, width: 4, height: 4)
                        context.fill(Path(ellipseIn: dot), with: .color(.accentColor))
                        continue
                    }
                    line.move(to: start)
                    area.move(to: CGPoint(x: start.x, y: y(0)))
                    area.addLine(to: start)
                    for point in group.value.dropFirst() {
                        let position = CGPoint(x: x(point.timestamp), y: y(point.watts))
                        line.addLine(to: position)
                        area.addLine(to: position)
                    }
                    area.addLine(to: CGPoint(x: x(last.timestamp), y: y(0)))
                    area.closeSubpath()
                    context.fill(area, with: .color(.accentColor.opacity(0.13)))
                    context.stroke(line, with: .color(.accentColor), lineWidth: 1.5)
                }
                if let latestPoint = points.last, latestPoint.timestamp == dates.last {
                    let position = CGPoint(x: x(latestPoint.timestamp), y: y(latestPoint.watts))
                    let marker = CGRect(x: position.x - 3, y: position.y - 3, width: 6, height: 6)
                    context.fill(Path(ellipseIn: marker), with: .color(.accentColor))
                }
            }
            .frame(height: 78)
            if let first = dates.min(), let last = dates.max() {
                HStack {
                    Text(time(first))
                    Spacer(minLength: 4)
                    if first != last { Text(time(last)) }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.leading, 54)
                .padding(.trailing, 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Battery power history".localized()))
        .accessibilityValue(Text(summary(points)))
    }

    private func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .standard).locale(SystemMonitorBatteryPresentation.appLocale))
    }

    private func summary(_ points: [SystemMonitorBatteryPowerPoint]) -> String {
        guard let minimum = points.map(\.watts).min(), let maximum = points.map(\.watts).max() else {
            return "No history available".localized()
        }
        let latest = history.snapshots.last?.battery?.value?.health?.netPowerWatts
            .map { SystemMonitorBatteryHealthPresentation.powerText($0) } ?? "Unavailable".localized()
        return String(format: "Latest %@, minimum %@, maximum %@".localized(), latest,
                      SystemMonitorBatteryHealthPresentation.powerText(minimum),
                      SystemMonitorBatteryHealthPresentation.powerText(maximum))
    }
}
