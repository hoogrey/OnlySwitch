import Foundation

package struct CodexUsagePresentation {
    package enum Card: Equatable, Sendable {
        case weekly(CodexQuotaWindow), session(CodexQuotaWindow)
        case balance(CodexCreditBalance), resets(CodexResetCredits), unavailable
    }
    package let primary: [Card]
    package let extras: [Card]

    package init(_ snapshot: CodexUsageSnapshot) {
        let kind = CodexUsageMapping.planKind(snapshot.account.planID)
        var primary: [Card] = []
        var extras: [Card] = []
        let balance: Card? = snapshot.creditBalance == .unavailable ? nil : .balance(snapshot.creditBalance)
        if kind == .usage, let balance { primary.append(balance) }
        if kind == .pro {
            if let weekly = snapshot.weekly { primary.append(.weekly(weekly)) }
            if let session = snapshot.session { primary.append(.session(session)) }
        } else {
            if let session = snapshot.session { primary.append(.session(session)) }
            if let weekly = snapshot.weekly { primary.append(.weekly(weekly)) }
        }
        if kind != .usage, let balance {
            if kind == .unknown && primary.isEmpty { primary.append(balance) }
            else { extras.append(balance) }
        }
        if snapshot.resetCredits.isAvailable { extras.append(.resets(snapshot.resetCredits)) }
        if primary.isEmpty { primary.append(.unavailable) }
        self.primary = primary
        self.extras = extras
    }
}
