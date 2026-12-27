import ComposableArchitecture
import Extensions
import OnlyAgent
import OnlyControl
import SwiftUI

/// Cached Claude or Codex usage. It never starts a refresh, which could show a Keychain prompt.
struct AgentUsageModuleView: View {
    let agent: OnlyControlAgent
    let size: OnlyControlModuleSize
    let entry: OnlyControlCatalogEntry
    let store: StoreOf<OnlyControlReducer>
    let onShowDetails: () -> Void

    var body: some View {
        WithPerceptionTracking {
            OnlyControlModuleSurface(title: entry.title) {
                switch agent {
                case .claude: claudeContent
                case .codex: codexContent
                }
            }
        }
    }

    @ViewBuilder
    private var claudeContent: some View {
        let snapshot = store.claudeUsage.snapshot
        let windows = (
            session: snapshot?.session.map { AgentUsageWindow(percent: $0.remainingPercent, resetAt: $0.resetAt) },
            weekly: snapshot?.weekly.map { AgentUsageWindow(percent: $0.remainingPercent, resetAt: $0.resetAt) },
            hasFailure: store.claudeUsage.failure != nil
        )
        if size == .small {
            smallContent(title: entry.title) { ring(windows.session) }
        } else {
            OnlyControlModuleHeader(entry: entry, onShowDetails: onShowDetails)
            if size != .wide { Spacer(minLength: 0) }
            if windows.session == nil, windows.weekly == nil {
                Label("Unavailable".localized(), systemImage: windows.hasFailure ? "exclamationmark.triangle" : "ellipsis")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if size == .large {
                AgentUsageBar(title: "Session (5-hour)".localized(), window: windows.session, showsReset: true)
                AgentUsageBar(title: "Weekly".localized(), window: windows.weekly, showsReset: true)
            } else {
                // A wide cell is one grid row tall, so the two windows sit side by side under the header.
                HStack(alignment: .top, spacing: 12) {
                    AgentUsageCompactBar(title: "Session (5-hour)".localized(), window: windows.session)
                    AgentUsageCompactBar(title: "Weekly".localized(), window: windows.weekly)
                }
            }
            if size != .wide { Spacer(minLength: 0) }
        }
    }

    @ViewBuilder
    private var codexContent: some View {
        let cards = CodexUsageModulePresentation(store.codexUsage.snapshot).cards
        if size == .small {
            let first = cards.first ?? .unavailable
            smallContent(title: first.shortTitle) {
                switch first {
                case .session(let quota), .weekly(let quota):
                    ring(AgentUsageWindow(percent: quota.remainingPercent, resetAt: quota.resetAt))
                        .accessibilityLabel(first.shortTitle)
                        .accessibilityValue("%@ left".localizeWithFormat(arguments: (Double(quota.remainingPercent) / 100).formatted(.percent)))
                case .balance(let balance):
                    creditView(balance)
                case .resets, .unavailable:
                    Text("Unavailable".localized()).font(.caption2)
                }
            }
        } else {
            OnlyControlModuleHeader(entry: entry, onShowDetails: onShowDetails)
            if size == .wide {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(cards.indices, id: \.self) { index in
                        codexCard(cards[index], compact: true)
                    }
                }
            } else {
                Spacer(minLength: 0)
                ForEach(cards.indices, id: \.self) { index in
                    codexCard(cards[index], compact: false)
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private func codexCard(_ card: CodexUsagePresentation.Card, compact: Bool) -> some View {
        switch card {
        case .session(let quota), .weekly(let quota):
            let window = AgentUsageWindow(percent: quota.remainingPercent, resetAt: quota.resetAt)
            if compact {
                AgentUsageCompactBar(title: card.shortTitle, window: window)
            } else {
                AgentUsageBar(title: card.shortTitle, window: window, showsReset: true)
            }
        case .balance(let balance):
            creditView(balance)
        case .resets, .unavailable:
            Label("Unavailable".localized(), systemImage: store.codexUsage.failureMessage != nil ? "exclamationmark.triangle" : "ellipsis")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func creditView(_ balance: CodexCreditBalance) -> some View {
        switch balance {
        case .available(let remaining, _, let unit):
            let amount = remaining.formatted(.number.precision(.fractionLength(0 ... 2)))
            VStack(spacing: 3) {
                Text(unit == "credits" ? amount : "\(amount) \(unit)")
                    .font(.callout.bold().monospacedDigit())
                Text("Credit balance".localized())
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .accessibilityElement(children: .combine)
        case .unlimited:
            Text("Unlimited credits".localized()).font(.caption2)
        case .unavailable:
            Text("Unavailable".localized()).font(.caption2)
        }
    }

    private func ring(_ window: AgentUsageWindow?) -> some View {
        OnlyControlUsageRing(
            fraction: window.map { Double($0.percent) / 100 },
            valueText: window.map { "\($0.percent)" } ?? "–",
            tint: (window?.percent ?? 100) < 20 ? .red : .accentColor
        )
    }

    private func smallContent(title: String, @ViewBuilder value: () -> some View) -> some View {
        Button(action: onShowDetails) {
            VStack(spacing: 2) {
                value()
                HStack(spacing: 4) {
                    OnlyControlEntryIcon(entry: entry)
                        .frame(width: 12, height: 12)
                    Text(title).font(.caption2).lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
        .help("Show Details".localized())
    }
}

private extension CodexUsagePresentation.Card {
    var shortTitle: String {
        switch self {
        case .weekly: "Weekly".localized()
        case .session: "Session (5-hour)".localized()
        case .balance, .resets, .unavailable: "Codex".localized()
        }
    }
}

struct AgentUsageWindow: Equatable {
    let percent: Int
    let resetAt: Date?
}

private struct AgentUsageBar: View {
    let title: String
    let window: AgentUsageWindow?
    let showsReset: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let window {
                Text("%@ %@%% left".localizeWithFormat(arguments: title, window.percent.formatted()))
                    .font(.caption2)
                    .lineLimit(1)
                ProgressView(value: Double(window.percent), total: 100)
                    .progressViewStyle(.linear)
                    .tint(window.percent < 20 ? .red : .accentColor)
                if showsReset, let resetAt = window.resetAt {
                    Text(resetAt, style: .relative).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Compact column for wide modules: percentage, a 4 pt bar, then the window name.
private struct AgentUsageCompactBar: View {
    let title: String
    let window: AgentUsageWindow?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(window.map { (Double($0.percent) / 100).formatted(.percent.precision(.fractionLength(0))) } ?? "–")
                .font(.callout.bold().monospacedDigit())
                .lineLimit(1)
            Capsule()
                .fill(.quaternary)
                .frame(height: 4)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(tint)
                            .frame(width: proxy.size.width * fraction)
                    }
                }
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(window.map { "%@ %@%% left".localizeWithFormat(arguments: title, $0.percent.formatted()) } ?? "")
    }

    private var fraction: Double { min(max(Double(window?.percent ?? 0) / 100, 0), 1) }
    private var tint: Color { (window?.percent ?? 100) < 20 ? .red : .accentColor }
}
