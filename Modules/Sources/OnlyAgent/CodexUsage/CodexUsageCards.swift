import Extensions
import SwiftUI

@available(macOS 14.0, *)
struct CodexUsageCards: View {
    let presentation: CodexUsagePresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(presentation.primary.indices, id: \.self) { index in
                card(presentation.primary[index], prominent: true)
            }

            if !presentation.extras.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Extra usage".localized())
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(presentation.extras.indices, id: \.self) { index in
                                card(presentation.extras[index], prominent: false)
                                    .frame(minWidth: 220, maxWidth: .infinity)
                            }
                        }
                        VStack(spacing: 12) {
                            ForEach(presentation.extras.indices, id: \.self) { index in
                                card(presentation.extras[index], prominent: false)
                            }
                        }
                    }
                }
            }
        }
    }

    private func card(_ card: CodexUsagePresentation.Card, prominent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch card {
            case let .session(window):
                quota(window, title: "Session (5-hour)".localized(), icon: "clock", tint: .teal)
            case let .weekly(window):
                quota(window, title: "Weekly".localized(), icon: "calendar", tint: .blue)
            case let .balance(balance):
                Label("Credit balance".localized(), systemImage: "creditcard")
                    .font(.headline)
                creditBalance(balance, prominent: prominent)
            case let .resets(resets):
                Label("Limit resets".localized(), systemImage: "arrow.counterclockwise")
                    .font(.headline)
                resetCredits(resets)
            case .unavailable:
                Label("Codex usage unavailable".localized(), systemImage: "chart.bar.xaxis")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func quota(_ window: CodexQuotaWindow, title: String, icon: String, tint: Color) -> some View {
        let remaining = (Double(window.remainingPercent) / 100).formatted(.percent.precision(.fractionLength(0)))
        let heading = HStack(spacing: 12) {
            Label(title, systemImage: icon)
                .font(.headline)
            Text("%@ left".localizeWithFormat(arguments: remaining))
                .font(.title3.weight(.semibold).monospacedDigit())
        }
        let reset = Text(resetText(window.resetAt))
            .foregroundStyle(.secondary)
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                heading
                Spacer(minLength: 12)
                reset
            }
            VStack(alignment: .leading, spacing: 6) {
                heading
                reset
            }
        }
        ProgressView(value: Double(window.remainingPercent), total: 100)
            .tint(tint)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func creditBalance(_ balance: CodexCreditBalance, prominent: Bool) -> some View {
        switch balance {
        case .unavailable:
            EmptyView()
        case .unlimited:
            Label("Unlimited credits".localized(), systemImage: "infinity")
        case let .available(remaining, limit, unit):
            let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0 ... 2))
            let amount = remaining.formatted(format)
            let value = unit == "credits" ? amount : "\(amount) \(unit)"
            Text("%@ left".localizeWithFormat(arguments: value))
                .font((prominent ? Font.title : .title3).weight(.semibold).monospacedDigit())
            if let limit, limit > 0 {
                ProgressView(value: min(max(remaining, 0), limit), total: limit)
                    .tint(.teal)
                    .accessibilityHidden(true)
                Text("of %@ %@".localizeWithFormat(
                    arguments: limit.formatted(format), unit == "credits" ? "Credits".localized() : unit
                ))
                .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func resetCredits(_ credits: CodexResetCredits) -> some View {
        switch credits {
        case .unavailable:
            EmptyView()
        case .unlimited:
            Label("Unlimited resets".localized(), systemImage: "infinity")
        case let .available(count, expiresAt):
            Text("%@ available".localizeWithFormat(arguments: count.formatted()))
                .font(.title3.weight(.semibold).monospacedDigit())
            if let expiresAt {
                Text("Expires %@".localizeWithFormat(
                    arguments: expiresAt.formatted(date: .abbreviated, time: .shortened)
                ))
                .foregroundStyle(.secondary)
            }
        }
    }

    private func resetText(_ date: Date?) -> String {
        let now = Date.now
        guard let date, date > now else { return "Reset time unavailable".localized() }
        let components = Calendar.current.dateComponents([.day, .hour, .minute], from: now, to: date)
        guard let day = components.day, let hour = components.hour, let minute = components.minute else {
            return "Reset time unavailable".localized()
        }
        if day > 0 {
            return "Resets in %@d %@h".localizeWithFormat(arguments: day.formatted(), hour.formatted())
        }
        return "Resets in %@h %@m".localizeWithFormat(arguments: hour.formatted(), minute.formatted())
    }
}
