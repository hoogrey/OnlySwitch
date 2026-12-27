import Foundation
import Testing
@testable import OnlyAgent

struct CodexUsageMappingTests {
    private func cli(_ json: String) throws -> CodexUsageResult {
        let object = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        return CodexAppServerClient.snapshot(account: [:], rateLimits: object)
    }

    private func oauth(_ json: String) throws -> CodexUsageResult {
        try CodexUsageService.decodeUsage(Data(json.utf8))
    }

    @Test func cliWeeklyOnlyPrimary() throws {
        let result = try cli(#"{"result":{"rateLimits":{"planType":"prolite","primary":{"usedPercent":17,"windowDurationMins":10080,"resetsAt":1800000000},"secondary":null}}}"#)
        #expect(result.snapshot.account.plan == "Pro")
        #expect(result.snapshot.session == nil)
        #expect(result.snapshot.weekly?.remainingPercent == 83)
        #expect(result.snapshot.weekly?.resetAt == Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test func oauthWeeklyOnlyPrimary() throws {
        let result = try oauth(#"{"plan_type":"prolite","rate_limit":{"primary_window":{"used_percent":23,"limit_window_seconds":604800,"reset_at":1800000000},"secondary_window":null}}"#)
        #expect(result.snapshot.account.plan == "Pro")
        #expect(result.snapshot.session == nil)
        #expect(result.snapshot.weekly?.remainingPercent == 77)
        #expect(result.snapshot.weekly?.resetAt == Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test func reversedWindowsAndOtherBuckets() throws {
        let result = try cli(#"{"result":{"rateLimits":{"primary":{"usedPercent":10,"windowDurationMins":10080},"secondary":{"usedPercent":30,"windowDurationMins":300}},"rateLimitsByLimitId":{"other":{"primary":{"usedPercent":99,"windowDurationMins":300}}}}}"#)
        #expect(result.snapshot.weekly?.remainingPercent == 90)
        #expect(result.snapshot.session?.remainingPercent == 70)
    }

    @Test func ambiguousAndLegacyWindows() throws {
        let single = try oauth(#"{"rate_limit":{"primary_window":{"used_percent":10}}}"#)
        #expect(single.snapshot.session == nil && single.snapshot.weekly == nil)
        let unknown = try oauth(#"{"rate_limit":{"primary_window":{"used_percent":10,"limit_window_seconds":3600}}}"#)
        #expect(unknown.snapshot.session == nil && unknown.snapshot.weekly == nil)
        let legacy = try oauth(#"{"rate_limit":{"primary_window":{"used_percent":10},"secondary_window":{"used_percent":20}}}"#)
        #expect(legacy.snapshot.session?.remainingPercent == 90)
        #expect(legacy.snapshot.weekly?.remainingPercent == 80)
    }

    @Test func mergeSelectsWholeQualifiedResponseAndPreservesCredits() throws {
        let old = try oauth(#"{"rate_limit":{"primary_window":{"used_percent":10},"secondary_window":{"used_percent":20}}}"#)
        let current = try cli(#"{"result":{"rateLimits":{"primary":{"usedPercent":17,"windowDurationMins":10080},"credits":{"balance":12}}}}"#)
        let merged = CodexUsageService.merged(oauth: old, cli: current)
        #expect(merged.session == nil)
        #expect(merged.weekly?.remainingPercent == 83)
        #expect(merged.source == .cli)
        #expect(merged.fetchedAt == current.snapshot.fetchedAt)
        #expect(merged.creditBalance == .available(remaining: 12, limit: nil, unit: "credits"))
    }

    @Test func qualifiedTiePrefersOAuthAndFallsBackToOAuthCredits() throws {
        let data = Data(#"{"credits":{"balance":"42"},"rate_limit":{"primary_window":{"used_percent":25,"limit_window_seconds":18000},"secondary_window":{"used_percent":40,"limit_window_seconds":604800}}}"#.utf8)
        let oauth = try CodexUsageService.decodeUsage(data, creditsData: Data(#"{"balance":42}"#.utf8))
        let cli = try cli(#"{"result":{"rateLimits":{"primary":{"usedPercent":17,"windowDurationMins":10080}}}}"#)
        let merged = CodexUsageService.merged(oauth: oauth, cli: cli)
        #expect(merged.source == .oauth)
        #expect(merged.session?.remainingPercent == 75)
        #expect(merged.weekly?.remainingPercent == 60)
        #expect(merged.creditBalance == .available(remaining: 42, limit: nil, unit: "credits"))
    }

    @Test func malformedValuesAndUnrelatedBucketsAreIgnored() throws {
        let result = try cli(#"{"result":{"rateLimits":{"primary":{"usedPercent":true,"windowDurationMins":300}},"rateLimitsByLimitId":{"other":{"secondary":{"usedPercent":5,"windowDurationMins":10080}}}}}"#)
        #expect(result.snapshot.session == nil && result.snapshot.weekly == nil)
        let malformed = try oauth(#"{"rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":"bad"},"secondary_window":{"used_percent":7}}}"#)
        #expect(malformed.snapshot.session == nil && malformed.snapshot.weekly == nil)
    }

    @Test func differentLoginsNeverShareWindowsOrCredits() throws {
        let primary = try oauth(#"{"email":"first@example.com","plan_type":"prolite"}"#)
        let other = CodexAppServerClient.snapshot(
            account: ["result": ["account": ["email": "second@example.com"]]],
            rateLimits: ["result": ["rateLimits": [
                "primary": ["usedPercent": 7, "windowDurationMins": 300], "credits": ["balance": 25]
            ]]]
        )
        #expect(CodexUsageService.merged(oauth: primary, cli: other) == primary.snapshot)
    }

    @Test func codexBucketFallbackIgnoresOtherModels() throws {
        let result = try cli(#"{"result":{"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":23,"windowDurationMins":10080}},"other":{"secondary":{"usedPercent":4,"windowDurationMins":300},"credits":{"balance":9}}}}}"#)
        #expect(result.snapshot.session == nil)
        #expect(result.snapshot.weekly?.remainingPercent == 77)
        #expect(result.snapshot.creditBalance == .unavailable)
    }

    @Test func weeklyResetApproachingDoesNotChangeTheWindow() throws {
        let result = try cli(#"{"result":{"rate_limits":{"plan_type":"prolite","primary_window":{"used_percent":23,"window_duration_mins":10080,"resets_at":1}}}}"#)
        #expect(result.snapshot.session == nil)
        #expect(result.snapshot.weekly == .init(remainingPercent: 77, resetAt: Date(timeIntervalSince1970: 1)))
    }
}
