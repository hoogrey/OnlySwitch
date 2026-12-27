import Foundation
import Testing
@testable import OnlyAgent

struct CodexUsagePresentationTests {
    let session = CodexQuotaWindow(remainingPercent: 80, resetAt: nil)
    let week = CodexQuotaWindow(remainingPercent: 60, resetAt: nil)
    let zero = CodexCreditBalance.available(remaining: 0, limit: nil, unit: "credits")
    let resets = CodexResetCredits.available(count: 0, expiresAt: nil)

    func snapshot(_ plan: String?, session: CodexQuotaWindow? = nil, weekly: CodexQuotaWindow? = nil,
                  balance: CodexCreditBalance = .unavailable, resets: CodexResetCredits = .unavailable) -> CodexUsageSnapshot {
        .init(account: .init(email: nil, plan: plan), session: session, weekly: weekly,
              resetCredits: resets, creditBalance: balance, source: .oauth, fetchedAt: .now)
    }

    @Test func subscriptionOrderAndExtras() {
        for plan in ["prolite", "PRO-MAX", "Pro", " Pro-Lite "] {
            let cards = CodexUsagePresentation(snapshot(plan, session: session, weekly: week, balance: zero, resets: resets))
            #expect(cards.primary == [.weekly(week), .session(session)])
            #expect(cards.extras == [.balance(zero), .resets(resets)])
        }
        for plan in ["Plus", "team", "business"] {
            let cards = CodexUsagePresentation(snapshot(plan, session: session, weekly: week))
            #expect(cards.primary == [.session(session), .weekly(week)])
            #expect(cards.extras.isEmpty)
        }
    }

    @Test func usageAndUnknown() {
        for plan in ["self_serve_business_usage_based", "enterprise_cbp_usage_based", "flex"] {
            let cards = CodexUsagePresentation(snapshot(plan, weekly: week, balance: zero, resets: .unlimited))
            #expect(cards.primary == [.balance(zero), .weekly(week)])
            #expect(cards.extras == [.resets(.unlimited)])
        }
        #expect(CodexUsagePresentation(snapshot("unknown")).primary == [.unavailable])
        #expect(CodexUsagePresentation(snapshot(nil, balance: .unlimited)).primary == [.balance(.unlimited)])
    }

    @Test func proLegacyDoesNotFabricateSession() throws {
        let data = Data(#"{"plan_type":"prolite","credits":{"balance":"0"},"rate_limit":{"primary_window":{"used_percent":10},"secondary_window":{"used_percent":20}}}"#.utf8)
        let snapshot = try CodexUsageService.decodeUsage(data).snapshot
        #expect(snapshot.session == nil)
        #expect(snapshot.weekly?.remainingPercent == 80)
        #expect(snapshot.creditBalance == zero)
        #expect(CodexUsageMapping.planName(" ProMax ") == "Pro (Max)")
    }

    @Test func planIdentitySurvivesDisplayNormalization() throws {
        for (raw, display) in [("self_serve_business_usage_based", "Business"), ("enterprise_cbp_usage_based", "Enterprise"), ("flex", "Flex")] {
            let json = "{\"plan_type\":\"\(raw)\",\"credits\":{\"balance\":\"12.5\"}}"
            let result = try CodexUsageService.decodeUsage(Data(json.utf8)).snapshot
            #expect(result.account.plan == display)
            #expect(result.account.usesUsageBilling)
            #expect(CodexUsagePresentation(result).primary == [.balance(.available(remaining: 12.5, limit: nil, unit: "credits"))])
        }
    }

    @Test func creditDecodingRejectsInvalidValues() throws {
        for value in ["true", "-1", "\"invalid\""] {
            let json = "{\"credits\":{\"balance\":\(value)}}"
            let snapshot = try CodexUsageService.decodeUsage(Data(json.utf8), creditsData: Data(#"{"available":-1}"#.utf8)).snapshot
            #expect(snapshot.creditBalance == .unavailable)
            #expect(snapshot.resetCredits == .unavailable)
        }
        let empty = try CodexUsageService.decodeUsage(Data(#"{}"#.utf8)).snapshot
        #expect(empty.creditBalance == .unavailable && empty.resetCredits == .unavailable)
        let unlimited = try CodexUsageService.decodeUsage(Data(#"{"credits":{"unlimited":true}}"#.utf8)).snapshot
        #expect(unlimited.creditBalance == .unlimited)
        let resetOnly = try CodexUsageService.decodeUsage(Data(#"{}"#.utf8), creditsData: Data(#"{"unlimited":true}"#.utf8)).snapshot
        #expect(resetOnly.resetCredits == .unlimited && resetOnly.creditBalance == .unavailable)
    }

    @Test func sameAccountLegacyMergeDoesNotGuessProSession() throws {
        let oauth = try CodexUsageService.decodeUsage(Data(#"{"email":"same@example.test","plan_type":"prolite"}"#.utf8))
        let json = #"{"result":{"rateLimits":{"primary":{"usedPercent":10},"secondary":{"usedPercent":20}}}}"#
        let object = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let cli = CodexAppServerClient.snapshot(account: ["result": ["email": "same@example.test"]], rateLimits: object)
        let merged = CodexUsageService.merged(oauth: oauth, cli: cli)
        #expect(merged.session == nil)
        #expect(merged.weekly?.remainingPercent == 80)
    }

    @Test func incompatibleWorkspacesDoNotShareAllowances() throws {
        let oauth = try CodexUsageService.decodeUsage(Data(#"{"email":"workspace@example.test","plan_type":"business"}"#.utf8))
        for plan in ["self_serve_business_usage_based", "prolite"] {
            let cli = CodexAppServerClient.snapshot(
                account: ["result": ["email": "workspace@example.test", "plan_type": plan]],
                rateLimits: ["result": ["rateLimits": [
                    "primary": ["usedPercent": 20, "windowDurationMins": 10080], "credits": ["balance": 42]
                ]]]
            )
            #expect(CodexUsageService.merged(oauth: oauth, cli: cli) == oauth.snapshot)
        }
    }

    @Test func explicitSessionOnProIsShownOnlyWhenReported() throws {
        let oauth = try CodexUsageService.decodeUsage(Data(#"{"plan_type":"prolite","rate_limit":{"primary_window":{"used_percent":20,"limit_window_seconds":18000}}}"#.utf8))
        #expect(CodexUsagePresentation(oauth.snapshot).primary == [.session(session)])
        #expect(CodexUsageMapping.planName("  PRO_LITE  ") == "Pro")
        #expect(CodexUsageMapping.planName("edu_plus") == "Edu Plus")
        #expect(CodexUsageMapping.planName("   ") == nil)
    }
}
