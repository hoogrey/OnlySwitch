#if os(macOS)
import Extensions
import SwiftUI

/// A bounded history supplied by the feature. Missing samples break the line.
struct TailscaleLatencyView: View {
    let history: TailscaleProbeHistory

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if history.samples.contains(where: { $0 != nil }) {
                GeometryReader { geometry in
                    let values = history.samples.compactMap { $0 }
                    let maximum = max(values.max() ?? 0, 1)
                    Path { path in
                        var drawing = false
                        for (index, value) in history.samples.enumerated() {
                            guard let value else { drawing = false; continue }
                            let x = history.samples.count > 1
                                ? geometry.size.width * CGFloat(index) / CGFloat(history.samples.count - 1)
                                : geometry.size.width / 2
                            let y = geometry.size.height * (1 - CGFloat(value / maximum))
                            let point = CGPoint(x: x, y: y)
                            if drawing { path.addLine(to: point) }
                            else {
                                path.move(to: point)
                                path.addLine(to: CGPoint(x: x + 0.01, y: y))
                                drawing = true
                            }
                        }
                    }
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
                .frame(height: 32)
                .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { statistics }
                    VStack(alignment: .leading, spacing: 3) { statistics }
                }.font(.caption).foregroundStyle(.secondary)
            }
            Text(history.updatedAt, format: .dateTime.hour().minute().second())
                .font(.caption2).foregroundStyle(.secondary)
                .accessibilityLabel("\("Tailscale Latency".localized()) \(history.updatedAt.formatted(date: .omitted, time: .standard))")
        }
    }

    @ViewBuilder private var statistics: some View {
        if let value = history.minimum { statistic("Tailscale Minimum", value) }
        if let value = history.average { statistic("Tailscale Average", value) }
        if let value = history.maximum { statistic("Tailscale Maximum", value) }
    }

    private func statistic(_ key: String, _ value: Double) -> some View {
        Text("\(key.localized()) \(value.formatted(.number.precision(.fractionLength(0...1)))) ms")
            .monospacedDigit()
    }
}
#endif
