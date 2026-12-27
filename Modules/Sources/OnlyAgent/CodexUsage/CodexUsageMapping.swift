import Foundation

/// Classifies only known durations; positional fallback is limited to the legacy two-window schema.
enum CodexUsageMapping {
    enum Evidence: Comparable, Sendable {
        case unavailable, legacyPosition, duration
    }

    struct Window: Sendable {
        let quota: CodexQuotaWindow
        let durationSeconds: Double?
    }

    struct Quotas: Sendable {
        var session: CodexQuotaWindow?
        var weekly: CodexQuotaWindow?
        // Explicit durations outrank legacy positional interpretation when selecting a response.
        var evidence: Evidence = .unavailable
    }

    enum PlanKind { case pro, standard, usage, unknown }

    static func planKey(_ raw: String?) -> String {
        (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "-", with: "_").replacingOccurrences(of: " ", with: "_")
    }

    static func planKind(_ raw: String?) -> PlanKind {
        switch planKey(raw) {
        case "pro", "prolite", "pro_lite", "promax", "pro_max", "pro_(max)", "pro_(more)": return .pro
        case "free", "go", "plus", "team", "business", "self_serve_business", "self_serve_business_prolite": return .standard
        case "self_serve_business_usage_based", "enterprise_cbp_usage_based", "business_usage_based", "enterprise_usage_based", "flex", "business_flex": return .usage
        default: return .unknown
        }
    }

    static func planName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        switch planKey(raw) {
        case "prolite", "pro_lite", "pro": return "Pro"
        case "promax", "pro_max", "pro_(max)": return "Pro (Max)"
        case "team": return "Team"
        case "business", "self_serve_business", "self_serve_business_prolite",
             "self_serve_business_usage_based", "business_usage_based", "business_flex": return "Business"
        case "enterprise", "hc", "hc_consumption", "law", "finserv", "ent26",
             "enterprise_cbp_usage_based", "enterprise_usage_based": return "Enterprise"
        case "enterprise_cbp_automation": return "Enterprise (Automation)"
        case "edu", "education": return "Edu"
        case "edu_plus": return "Edu Plus"
        case "edu_pro": return "Edu Pro"
        case "flex": return "Flex"
        case "plus": return "Plus"
        case "": return nil
        default: return raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func session(_ session: CodexQuotaWindow?, plan: String?, evidence: Evidence) -> CodexQuotaWindow? {
        planKind(plan) == .pro && evidence == .legacyPosition ? nil : session
    }

    static func classify(primary: Window?, secondary: Window?) -> Quotas {
        var result = Quotas()
        for window in [primary, secondary].compactMap({ $0 }) {
            switch window.durationSeconds {
            case 18_000:
                if result.session == nil { result.session = window.quota }
                result.evidence = .duration
            case 604_800:
                if result.weekly == nil { result.weekly = window.quota }
                result.evidence = .duration
            default: break
            }
        }
        // Old responses identified both windows by position without durations. A lone
        // secondary also has an unambiguous weekly position; a lone primary does not.
        if let primary, let secondary, primary.durationSeconds == nil, secondary.durationSeconds == nil {
            result.session = primary.quota
            result.weekly = secondary.quota
            result.evidence = .legacyPosition
        } else if primary == nil, let secondary, secondary.durationSeconds == nil {
            result.weekly = secondary.quota
            result.evidence = .legacyPosition
        } else if let primary, let secondary, primary.durationSeconds == 18_000, secondary.durationSeconds == nil {
            result.weekly = secondary.quota
        }
        return result
    }
}

struct CodexUsageResult: Sendable {
    let snapshot: CodexUsageSnapshot
    let evidence: CodexUsageMapping.Evidence
}
