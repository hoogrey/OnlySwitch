#if os(macOS)
import Extensions
import Foundation

extension TailscaleProbeResult {
    var reply: TailscaleProbe? {
        guard case let .connected(probe) = self else { return nil }
        return probe
    }
}

extension TailscaleProbe {
    var status: String {
        let path = route == .unknown ? "Tailscale Connected".localized() + " · " + route.localizationKey.localized()
            : route.localizationKey.localized()
        return isHighLatency ? path + " · " + "Tailscale High Latency".localized() : path
    }

    var displayedLatency: String {
        guard isHighLatency else { return latency }
        return TailscaleDiagnostics.number(milliseconds) + " ms"
    }
}

/// The report deliberately never receives a device, account, address or CLI output.
enum TailscaleDiagnostics {
    static func number(_ value: Double?) -> String {
        value.map { $0.formatted(.number.grouping(.never).precision(.fractionLength(0...1))) } ?? "—"
    }

    static func percentage(_ value: Double?) -> String {
        value.map { ($0 * 100).formatted(.number.precision(.fractionLength(0...1))) + "%" } ?? "—"
    }

    static func ratio(_ count: Int, of total: Int, rate: Double?) -> String {
        guard total > 0 else { return "—" }
        return "\(count) / \(total) (\(percentage(rate)))"
    }

    static func report(_ history: TailscaleProbeHistory, result: TailscaleProbeResult?, online: Bool? = nil) -> String {
        let status: String
        switch result {
        case .connected(let probe): status = probe.status
        case .noConnection: status = "Tailscale Probe Timeout".localized()
        case .failed: status = "Tailscale Probe CLI Failure".localized()
        case nil: status = "Tailscale Unknown".localized()
        }
        return [
            "Tailscale Diagnostics".localized(),
            "\("Tailscale Status".localized()): \((online == true ? "Tailscale Online" : online == false ? "Tailscale Offline" : "Tailscale Unknown").localized())",
            "\("Tailscale Probe Result".localized()): \(status)",
            "\("Tailscale Probe Window".localized()): \(history.total) / 30",
            "\("Tailscale Probe Timeouts".localized()): \(ratio(history.timeoutCount, of: history.total, rate: history.timeoutRate))",
            "\("Tailscale Direct Replies".localized()): \(ratio(history.directCount, of: history.replyCount, rate: history.directRate))",
            "\("Tailscale DERP Region".localized()): \(result?.reply?.relayRegion ?? "—")",
            "\("Tailscale Current".localized()): \(number(result?.reply?.milliseconds)) ms",
            "\("Tailscale Average".localized()): \(number(history.average)) ms",
            "\("Tailscale Minimum".localized()): \(number(history.minimum)) ms",
            "\("Tailscale Maximum".localized()): \(number(history.maximum)) ms",
            "\("Tailscale Jitter".localized()): \(number(history.jitter)) ms (n=\(history.jitterPairCount))",
            "Tailscale Probe Explanation".localized()
        ].joined(separator: "\n")
    }
}
#endif
