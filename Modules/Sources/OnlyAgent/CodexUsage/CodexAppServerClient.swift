import Foundation
import CoreFoundation

actor CodexAppServerClient {
    func fetch() async throws -> CodexUsageResult {
        guard let executableURL = executableURL() else { throw CodexUsageError.unsupported }

        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = executableURL
        process.arguments = ["-s", "read-only", "-a", "never", "app-server"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        defer {
            input.fileHandleForWriting.closeFile()
            if process.isRunning { process.terminate() }
        }

        try write([
            "id": 1,
            "method": "initialize",
            "params": ["clientInfo": ["name": "OnlySwitch", "version": "1.0"]]
        ], to: input)
        try write(["method": "initialized", "params": [:]], to: input)
        try write(["id": 2, "method": "account/read", "params": [:]], to: input)
        try write(["id": 3, "method": "account/rateLimits/read", "params": [:]], to: input)

        var messages: [Int: [String: Any]] = [:]
        for try await line in output.fileHandleForReading.bytes.lines {
            try Task.checkCancellation()
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = object["id"] as? Int else { continue }
            messages[id] = object
            if messages[2] != nil && messages[3] != nil { break }
        }

        guard let account = messages[2], let rateLimits = messages[3] else {
            throw CodexUsageError.signedOut
        }
        return Self.snapshot(account: account, rateLimits: rateLimits)
    }

    private func executableURL() -> URL? {
        let fileManager = FileManager.default
        let pathEntries = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":")
        let paths = pathEntries.map { URL(fileURLWithPath: String($0)).appending(path: "codex") } + [
            URL(fileURLWithPath: "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"),
            URL(fileURLWithPath: "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"),
            URL(fileURLWithPath: "/Applications/Codex.app/Contents/Resources/codex")
        ]
        return paths.first(where: { fileManager.isExecutableFile(atPath: $0.path) })
    }

    private func write(_ object: [String: Any], to input: Pipe) throws {
        var data = try JSONSerialization.data(withJSONObject: object)
        data.append(0x0A)
        try input.fileHandleForWriting.write(contentsOf: data)
    }

    static func snapshot(account: [String: Any], rateLimits: [String: Any]) -> CodexUsageResult {
        let accountResult = account["result"] as? [String: Any] ?? [:]
        let limitsResult = rateLimits["result"] as? [String: Any] ?? [:]
        // Only the default rateLimits bucket belongs to this snapshot. Do not recursively
        // combine windows from unrelated per-model or per-limit buckets.
        let buckets = (limitsResult["rateLimitsByLimitId"] ?? limitsResult["rate_limits_by_limit_id"]) as? [String: Any]
        let limits = limitsResult["rateLimits"] as? [String: Any]
            ?? limitsResult["rate_limits"] as? [String: Any]
            ?? buckets?["codex"] as? [String: Any]
            ?? limitsResult
        let email = firstString(named: "email", in: accountResult)
        let plan = (limits["planType"] as? String) ?? (limits["plan_type"] as? String)
            ?? firstString(named: "planType", in: accountResult)
            ?? firstString(named: "plan_type", in: accountResult)
            ?? firstString(named: "plan", in: accountResult)
        let primary = window(limits["primary"] ?? limits["primary_window"])
        let secondary = window(limits["secondary"] ?? limits["secondary_window"])
        let quotas = CodexUsageMapping.classify(primary: primary, secondary: secondary)

        return CodexUsageResult(snapshot: CodexUsageSnapshot(
            account: .init(email: email, plan: CodexUsageMapping.planName(plan), planID: plan),
            session: CodexUsageMapping.session(quotas.session, plan: plan, evidence: quotas.evidence),
            weekly: quotas.weekly,
            resetCredits: resetCredits(in: limits),
            creditBalance: creditBalance(in: limits),
            source: .cli,
            fetchedAt: .now
        ), evidence: quotas.evidence)
    }

    private static func window(_ value: Any?) -> CodexUsageMapping.Window? {
        guard let values = value as? [String: Any],
              let used = directNumber(values["usedPercent"] ?? values["used_percent"]), used.isFinite else { return nil }
        let reset = directNumber(values["resetsAt"] ?? values["reset_at"] ?? values["resets_at"])
        let rawDuration = values["windowDurationMins"] ?? values["window_duration_mins"]
        let duration = rawDuration is NSNull ? nil : rawDuration.map { (directNumber($0) ?? -1) * 60 }
        return .init(quota: CodexQuotaWindow(
            remainingPercent: CodexQuotaWindow.remainingPercent(fromUsedPercent: min(max(used, 0), 100)),
            resetAt: reset.flatMap { $0.isFinite ? Date(timeIntervalSince1970: $0) : nil }
        ), durationSeconds: duration)
    }

    private static func directNumber(_ value: Any?) -> Double? {
        guard let value else { return nil }
        if let number = value as? NSNumber {
            guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
            return number.doubleValue
        }
        if let string = value as? String { return Double(string) }
        return nil
    }

    private static func firstString(named name: String, in object: [String: Any]) -> String? {
        if let value = object[name] as? String { return value }
        for value in object.values {
            if let nested = value as? [String: Any], let found = firstString(named: name, in: nested) { return found }
        }
        return nil
    }

    private static func resetCredits(in object: [String: Any]) -> CodexResetCredits {
        guard let values = (object["rateLimitResetCredits"] ?? object["rate_limit_reset_credits"]) as? [String: Any] else { return .unavailable }
        if values["unlimited"] as? Bool == true { return .unlimited }
        guard let count = directNumber(values["available"]), count.isFinite,
              count >= 0, count < Double(Int.max), count.rounded() == count else { return .unavailable }
        return .available(count: Int(count), expiresAt: nil)
    }

    private static func creditBalance(in object: [String: Any]) -> CodexCreditBalance {
        let values = object["credits"] as? [String: Any] ?? object
        if values["unlimited"] as? Bool == true { return .unlimited }
        guard let remaining = directNumber(values["balance"] ?? values["remaining_balance"]),
              remaining.isFinite, remaining >= 0 else { return .unavailable }
        let limit = directNumber(values["monthlyLimit"] ?? values["monthly_limit"] ?? values["credit_limit"])
        return .available(remaining: remaining, limit: limit.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }, unit: values["currency"] as? String ?? "credits")
    }
}
