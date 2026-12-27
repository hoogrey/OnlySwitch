import Foundation
import Testing
import OnlyAgent
@testable import AppFeature

struct CodexUsageModulePresentationTests {
    let week = CodexQuotaWindow(remainingPercent: 77, resetAt: nil)
    let session = CodexQuotaWindow(remainingPercent: 65, resetAt: nil)

    func snapshot(_ plan: String, session: CodexQuotaWindow? = nil, week: CodexQuotaWindow? = nil,
                  balance: CodexCreditBalance = .unavailable) -> CodexUsageSnapshot {
        .init(account: .init(email: nil, plan: plan), session: session, weekly: week,
              resetCredits: .unavailable, creditBalance: balance, source: .cli, fetchedAt: .now)
    }

    @Test func weeklyOnlyAndStandardOrder() {
        let weekly = CodexUsageModulePresentation(snapshot("Pro", week: week)).cards
        #expect(weekly == [.weekly(week)])
        #expect(weekly.first == .weekly(week))
        #expect(CodexUsageModulePresentation(snapshot("Plus", session: session, week: week)).cards == [.session(session), .weekly(week)])
    }

    @Test func usageBalanceAndMissingData() {
        for amount in [0.0, 12.5] {
            let balance = CodexCreditBalance.available(remaining: amount, limit: nil, unit: "credits")
            #expect(CodexUsageModulePresentation(snapshot("flex", week: week, balance: balance)).cards == [.balance(balance), .weekly(week)])
        }
        #expect(CodexUsageModulePresentation(nil).cards == [.unavailable])
    }
}
