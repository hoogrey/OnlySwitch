import Foundation
import CoreFoundation

actor CodexUsageService {
    static let shared = CodexUsageService()

    private let session: URLSession
    private let credentialClient: CodexOAuthCredentialClient
    private let appServerClient: CodexAppServerClient

    init(
        session: URLSession = .shared,
        credentialClient: CodexOAuthCredentialClient = .init(),
        appServerClient: CodexAppServerClient = .init()
    ) {
        self.session = session
        self.credentialClient = credentialClient
        self.appServerClient = appServerClient
    }

    func fetch() async throws -> CodexUsageSnapshot {
        do {
            let token = try await credentialClient.accessToken()
            let oauthSnapshot = try await fetchUsingOAuth(token: token)
            if let cliSnapshot = try? await appServerClient.fetch() {
                return Self.merged(oauth: oauthSnapshot, cli: cliSnapshot)
            }
            return oauthSnapshot.snapshot
        } catch let error as CodexUsageError where error == .signedOut || error == .unauthorized {
            return try await appServerClient.fetch().snapshot
        } catch let error as CodexUsageError {
            throw error
        } catch {
            throw CodexUsageError.network
        }
    }

    static func merged(oauth: CodexUsageResult, cli: CodexUsageResult) -> CodexUsageSnapshot {
        let oauthSnapshot = oauth.snapshot
        let cliSnapshot = cli.snapshot
        // The active account may change between requests, or the CLI may use a different login.
        if let left = oauthSnapshot.account.email, let right = cliSnapshot.account.email,
           left.caseInsensitiveCompare(right) != .orderedSame {
            return oauthSnapshot
        }
        // Personal and organization workspaces can share the very same login.
        if let left = oauthSnapshot.account.plan, let right = cliSnapshot.account.plan,
           left != right || oauthSnapshot.account.usesUsageBilling != cliSnapshot.account.usesUsageBilling {
            return oauthSnapshot
        }
        // Prefer OAuth on equal evidence. Never combine windows from different responses.
        let result = cli.evidence > oauth.evidence ? cli : oauth
        let selected = result.snapshot
        let balance: CodexCreditBalance
        switch cliSnapshot.creditBalance {
        case .unavailable: balance = oauthSnapshot.creditBalance
        case .unlimited, .available: balance = cliSnapshot.creditBalance
        }
        let planID = oauthSnapshot.account.planID ?? cliSnapshot.account.planID
        return CodexUsageSnapshot(
            account: .init(email: oauthSnapshot.account.email ?? cliSnapshot.account.email,
                           plan: oauthSnapshot.account.plan ?? cliSnapshot.account.plan,
                           planID: planID),
            session: CodexUsageMapping.session(selected.session, plan: planID, evidence: result.evidence),
            weekly: selected.weekly,
            resetCredits: oauthSnapshot.resetCredits.isAvailable ? oauthSnapshot.resetCredits : cliSnapshot.resetCredits,
            creditBalance: balance,
            source: selected.source,
            fetchedAt: selected.fetchedAt,
            activity: selected.activity
        )
    }

    private func fetchUsingOAuth(token: String) async throws -> CodexUsageResult {
        let usage = try await response(for: "/backend-api/wham/usage", token: token)
        let creditsData: Data?
        do {
            creditsData = try await response(for: "/backend-api/wham/rate-limit-reset-credits", token: token)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            creditsData = nil
        }
        return try Self.decodeUsage(usage, creditsData: creditsData)
    }

    static func decodeUsage(_ usage: Data, creditsData: Data? = nil) throws -> CodexUsageResult {
        let decoded = try JSONDecoder().decode(CodexUsageResponse.self, from: usage)
        let quotas = CodexUsageMapping.classify(primary: decoded.rateLimit?.primaryWindow?.mapped,
                                                secondary: decoded.rateLimit?.secondaryWindow?.mapped)
        return CodexUsageResult(snapshot: CodexUsageSnapshot(
            account: .init(email: decoded.email, plan: CodexUsageMapping.planName(decoded.plan), planID: decoded.plan),
            session: CodexUsageMapping.session(quotas.session, plan: decoded.plan, evidence: quotas.evidence),
            weekly: quotas.weekly,
            resetCredits: creditsData.flatMap(CodexResetCreditsResponse.decode) ?? .unavailable,
            creditBalance: CodexCreditBalanceResponse.decodeUsage(usage) ?? .unavailable,
            source: .oauth,
            fetchedAt: .now
        ), evidence: quotas.evidence)
    }

    private func response(for path: String, token: String) async throws -> Data {
        guard let url = URL(string: "https://chatgpt.com\(path)") else {
            throw CodexUsageError.invalidResponse
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw CodexUsageError.network }
        switch http.statusCode {
        case 200 ..< 300: return data
        case 401, 403: throw CodexUsageError.unauthorized
        default: throw CodexUsageError.network
        }
    }
}

private struct CodexUsageResponse: Decodable {
    struct Window: Decodable {
        let usedPercent: Double?
        let resetAt: Date?
        let durationSeconds: Double?

        enum CodingKeys: String, CodingKey {
            case usedPercent = "used_percent", resetAt = "reset_at", durationSeconds = "limit_window_seconds"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            usedPercent = try? container.decode(Double.self, forKey: .usedPercent)
            let seconds = try? container.decode(Double.self, forKey: .resetAt)
            resetAt = seconds.flatMap { $0.isFinite ? Date(timeIntervalSince1970: $0) : nil }
            // A malformed explicit duration must not be treated as a missing legacy field.
            if container.contains(.durationSeconds), !((try? container.decodeNil(forKey: .durationSeconds)) ?? false) {
                durationSeconds = (try? container.decode(Double.self, forKey: .durationSeconds)) ?? -1
            } else {
                durationSeconds = nil
            }
        }

        var mapped: CodexUsageMapping.Window? {
            guard let usedPercent, usedPercent.isFinite else { return nil }
            return .init(quota: .init(remainingPercent: CodexQuotaWindow.remainingPercent(fromUsedPercent: min(max(usedPercent, 0), 100)),
                                     resetAt: resetAt), durationSeconds: durationSeconds)
        }
    }

    struct RateLimit: Decodable {
        let primaryWindow: Window?
        let secondaryWindow: Window?
        let planType: String?

        enum CodingKeys: String, CodingKey {
            case primaryWindow = "primary_window", secondaryWindow = "secondary_window", planType = "plan_type"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            primaryWindow = try? container.decode(Window.self, forKey: .primaryWindow)
            secondaryWindow = try? container.decode(Window.self, forKey: .secondaryWindow)
            planType = try? container.decode(String.self, forKey: .planType)
        }
    }

    let rateLimit: RateLimit?
    let email: String?
    let planType: String?

    enum CodingKeys: String, CodingKey { case rateLimit = "rate_limit", email, planType = "plan_type" }

    var plan: String? { planType ?? rateLimit?.planType }
}

private enum CodexResetCreditsResponse {
    static func decode(_ data: Data) -> CodexResetCredits? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if root["unlimited"] as? Bool == true { return .unlimited }
        if let value = root["available"] as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
           value.doubleValue >= 0, value.doubleValue < Double(Int.max),
           value.doubleValue.rounded() == value.doubleValue { return .available(count: value.intValue, expiresAt: nil) }
        if let credits = root["credits"] as? [Any] { return .available(count: credits.count, expiresAt: nil) }
        return nil
    }
}

private enum CodexCreditBalanceResponse {
    static func decodeUsage(_ data: Data) -> CodexCreditBalance? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let credits = root["credits"] as? [String: Any] else { return nil }
        if credits["unlimited"] as? Bool == true { return .unlimited }
        guard let remaining = number(credits["balance"] ?? credits["remaining_balance"]) else { return nil }
        let limit = number(credits["credit_limit"] ?? credits["monthly_limit"])
        let unit = credits["currency"] as? String ?? "credits"
        return .available(remaining: remaining, limit: limit, unit: unit)
    }

    private static func number(_ value: Any?) -> Double? {
        guard let value else { return nil }
        let result: Double?
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            result = number.doubleValue
        } else if let string = value as? String {
            result = Double(string)
        } else { result = nil }
        guard let result, result.isFinite, result >= 0 else { return nil }
        return result
    }
}
