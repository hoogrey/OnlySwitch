import Extensions
import SwiftUI
import SystemMonitor

/// A signed battery-power history. Missing readings and sampling pauses never join lines.
struct SystemMonitorBatteryPowerChartView: View {
    let history: SystemMonitorHistory

    var body: some View {
        let points = SystemMonitorBatteryHealthPresentation.powerPoints(history: history)
        if points.isEmpty {
            Text("No history available".localized())
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 28)
        } else {
            chart(points: points)
        }
    }

    private func chart(points: [SystemMonitorBatteryPowerPoint]) -> some View {
        let domain = SystemMonitorBatteryHealthPresentation.powerDomain(points: points)
        let currentIndex = SystemMonitorBatteryHealthPresentation.currentPowerPointIndex(history: history, points: points)
        let gapNote = points.first?.segment == points.last?.segment ? nil : "Sampling gaps compressed".localized()
        let description = [summary(points, currentIndex: currentIndex), gapNote].compactMap { $0 }.joined(separator: " · ")
        return VStack(spacing: 4) {
            Canvas { context, size in
                let left: CGFloat = 54
                let right = max(size.width - 4, left)
                let top: CGFloat = 6
                let bottom = max(size.height - 5, top + 1)
                let magnitude = max(abs(domain.lowerBound), abs(domain.upperBound), 1)
                let low = domain.lowerBound / magnitude
                let span = domain.upperBound / magnitude - low
                func y(_ watts: Double) -> CGFloat {
                    bottom - CGFloat((watts / magnitude - low) / span) * (bottom - top)
                }
                let layout = SystemMonitorBatteryPowerLayout.make(
                    points: points, plotWidth: Double(max(0, right - left))
                )
                func x(_ index: Int) -> CGFloat { left + CGFloat(layout.xPositions[index]) }

                for fraction in (points.count == 1 ? [0.0, 1.0] : [0.0, 0.5, 1.0]) {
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

                for range in layout.segments {
                    let start = range.lowerBound
                    let end = range.upperBound
                    let first = CGPoint(x: x(start), y: y(points[start].watts))
                    if end - start == 1 {
                        context.fill(Path(ellipseIn: CGRect(x: first.x - 2, y: first.y - 2, width: 4, height: 4)),
                                     with: .color(.accentColor))
                    } else {
                        var line = Path()
                        var area = Path()
                        line.move(to: first)
                        area.move(to: CGPoint(x: first.x, y: y(0)))
                        area.addLine(to: first)
                        for index in (start + 1)..<end {
                            let position = CGPoint(x: x(index), y: y(points[index].watts))
                            line.addLine(to: position)
                            area.addLine(to: position)
                        }
                        area.addLine(to: CGPoint(x: x(end - 1), y: y(0)))
                        area.closeSubpath()
                        context.fill(area, with: .color(.accentColor.opacity(0.13)))
                        context.stroke(line, with: .color(.accentColor), lineWidth: 1.5)
                    }
                }
                // Keep the marks inside the gap and away from its endpoint samples.
                for gap in layout.gaps {
                    let width = CGFloat(gap.upperBound - gap.lowerBound)
                    guard width >= 6 else { continue }
                    let center = left + CGFloat(gap.lowerBound) + width / 2
                    let halfWidth = min(3, (width - 4) / 2)
                    var marks = Path()
                    for offset in [-halfWidth / 2, halfWidth / 2] {
                        marks.move(to: CGPoint(x: center + offset - halfWidth / 3, y: bottom - 2))
                        marks.addLine(to: CGPoint(x: center + offset + halfWidth / 3, y: bottom - 6))
                    }
                    context.stroke(marks, with: .color(.secondary.opacity(0.7)), lineWidth: 1)
                }
                if let index = currentIndex {
                    let position = CGPoint(x: x(index), y: y(points[index].watts))
                    let marker = CGRect(x: position.x - 3, y: position.y - 3, width: 6, height: 6)
                    context.fill(Path(ellipseIn: marker), with: .color(.accentColor))
                }
            }
            .frame(height: points.count == 1 ? 40 : 78)
            timeLabels(points: points, gapNote: gapNote)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(Text("Battery power history".localized()))
        .accessibilityValue(Text(description))
    }

    private func timeLabels(points: [SystemMonitorBatteryPowerPoint], gapNote: String?) -> some View {
        let first = time(points[0].timestamp)
        let last = time(points[points.count - 1].timestamp)
        return ViewThatFits(in: .horizontal) {
            if let gapNote, first != last {
                HStack(spacing: 4) {
                    Text(first).fixedSize()
                    Spacer(minLength: 4)
                    Text(gapNote).fixedSize()
                    Spacer(minLength: 4)
                    Text(last).fixedSize()
                }
            }
            VStack(spacing: 2) {
                HStack {
                    Text(first).fixedSize()
                    if first != last {
                        Spacer(minLength: 4)
                        Text(last).fixedSize()
                    }
                }
                .frame(maxWidth: .infinity)
                if let gapNote { Text(gapNote).multilineTextAlignment(.center) }
            }
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.secondary)
        .padding(.leading, 54)
        .padding(.trailing, 4)
        // The Canvas always plots samples left to right, including in a mirrored panel.
        .environment(\.layoutDirection, .leftToRight)
    }

    private func time(_ date: Date) -> String {
        guard date.timeIntervalSinceReferenceDate.isFinite else { return "Unavailable".localized() }
        return date.formatted(Date.FormatStyle(date: .omitted, time: .standard).locale(SystemMonitorBatteryPresentation.appLocale))
    }

    private func summary(_ points: [SystemMonitorBatteryPowerPoint], currentIndex: Int?) -> String {
        guard let minimum = points.map(\.watts).min(), let maximum = points.map(\.watts).max() else {
            return "No history available".localized()
        }
        let latest = currentIndex
            .map { SystemMonitorBatteryHealthPresentation.powerText(points[$0].watts) } ?? "Unavailable".localized()
        return String(format: "Latest %@, minimum %@, maximum %@".localized(), latest,
                      SystemMonitorBatteryHealthPresentation.powerText(minimum),
                      SystemMonitorBatteryHealthPresentation.powerText(maximum))
    }
}
