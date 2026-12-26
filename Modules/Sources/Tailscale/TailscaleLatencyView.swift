#if os(macOS)
import Extensions
import SwiftUI

/// Missing samples break the line. A CLI failure has no current measurement.
struct TailscaleLatencyView: View {
    let history: TailscaleProbeHistory
    let current: TailscaleProbe?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\("Tailscale Probe Window".localized()): \(history.total) / \(TailscaleProbeHistory.capacity)")
                    .fontWeight(.medium)
                Spacer(minLength: 4)
                Text(history.updatedAt, format: .dateTime.hour().minute().second())
                    .foregroundStyle(.secondary)
            }
            if history.total != 0 {
                graph
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { statistics }
                    LazyVGrid(columns: [.init(.adaptive(minimum: 110), alignment: .leading)], alignment: .leading, spacing: 4) {
                        statistics
                    }
                }
                .monospacedDigit()
                Divider()
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { ratios }
                    VStack(alignment: .leading, spacing: 4) { ratios }
                }.monospacedDigit()
            }
            Text("Tailscale Probe Explanation".localized())
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
        .padding(10)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }

    private var graph: some View {
        let values = history.samples
        let maximum = max(values.compactMap { $0 }.max() ?? 0, 1)
        return Canvas { context, size in
            var path = Path()
            var drawing = false
            for (index, value) in values.enumerated() {
                let x = values.count > 1 ? (size.width - 4) * CGFloat(index) / CGFloat(values.count - 1) + 2 : size.width / 2
                guard let value else {
                    drawing = false
                    let mark = CGRect(x: x - 1.5, y: size.height - 6, width: 3, height: 6)
                    context.fill(Path(roundedRect: mark, cornerRadius: 1.5), with: .color(.orange))
                    continue
                }
                let point = CGPoint(x: x, y: 2 + (size.height - 4) * (1 - CGFloat(value / maximum)))
                if drawing { path.addLine(to: point) } else { path.move(to: point) }
                drawing = true
                let dot = CGRect(x: point.x - 1.5, y: point.y - 1.5, width: 3, height: 3)
                context.fill(Path(ellipseIn: dot), with: .color(.accentColor))
            }
            context.stroke(path, with: .color(.accentColor), lineWidth: 1.5)
        }
        .frame(height: 38)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var ratios: some View {
        Text("\("Tailscale Probe Timeouts".localized()): \(TailscaleDiagnostics.ratio(history.timeoutCount, of: history.total, rate: history.timeoutRate))")
        Text("\("Tailscale Direct Replies".localized()): \(TailscaleDiagnostics.ratio(history.directCount, of: history.replyCount, rate: history.directRate))")
        if let region = current?.relayRegion { Text("\("Tailscale DERP Region".localized()): \(region)") }
    }

    @ViewBuilder private var statistics: some View {
        statistic("Tailscale Current", current?.milliseconds)
        statistic("Tailscale Average", history.average)
        statistic("Tailscale Minimum", history.minimum)
        statistic("Tailscale Maximum", history.maximum)
        statistic("Tailscale Jitter", history.jitter)
    }

    private func statistic(_ key: String, _ value: Double?) -> some View {
        Text(key.localized() + " " + (value.map { TailscaleDiagnostics.number($0) + " ms" } ?? "—"))
    }
}
#endif
