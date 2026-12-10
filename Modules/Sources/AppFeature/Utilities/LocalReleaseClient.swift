import Foundation
import Dependencies
import Extensions
import OSLog

/// Checks the fork's latest stable release without using Sparkle or credentials.
struct LocalReleaseClient: Sendable {
    static let endpoint = URL(string: "https://api.github.com/repos/hoogrey/OnlySwitch/releases/latest")!
    static let historyEndpoint = URL(string: "https://api.github.com/repos/hoogrey/OnlySwitch/releases?per_page=100")!
    static let repositoryPage = URL(string: "https://github.com/hoogrey/OnlySwitch")!
    static let releasePage = URL(string: "https://github.com/hoogrey/OnlySwitch/releases/latest")!
    var fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)
    var currentVersion: String

    static var live: Self {
        Self(fetch: { request in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.urlCredentialStorage = nil
            configuration.httpCookieStorage = nil
            let session = URLSession(configuration: configuration)
            defer { session.finishTasksAndInvalidate() }
            return try await session.data(for: request)
        },
             currentVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
    }

    func check() async -> UpdateProbeResult {
        guard let current = Version(currentVersion) else {
            Logger.app.error("Local update API check failed: invalid installed version")
            return .failed
        }
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("OnlySwitch-Local", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await fetch(request)
            guard !Task.isCancelled else { return .failed }
            guard let response = response as? HTTPURLResponse else {
                Logger.app.error("Local update API check failed: non-HTTP response")
                return .failed
            }
            guard (200..<300).contains(response.statusCode) else {
                Logger.app.warning("Local update API HTTP status: \(response.statusCode, privacy: .public)")
                if response.statusCode == 403 || response.statusCode == 429 || (500..<600).contains(response.statusCode) {
                    return await checkFallback(current: current)
                }
                return .failed
            }
            guard let release = try? JSONDecoder().decode(Release.self, from: data) else {
                Logger.app.error("Local update API check failed: invalid release data")
                return .failed
            }
            guard !release.draft, !release.prerelease else {
                Logger.app.error("Local update API check failed: non-stable release")
                return .failed
            }
            guard let latest = Version(release.tagName) else {
                Logger.app.error("Local update API check failed: invalid release version")
                return .failed
            }
            Logger.app.info("Local update check succeeded via API")
            return result(latest: latest, tag: release.tagName, current: current)
        } catch {
            let error = error as NSError
            Logger.app.warning("Local update API network error: domain \(error.domain), code \(error.code, privacy: .public)")
            guard !Task.isCancelled, error.domain == NSURLErrorDomain,
                  Self.transientNetworkErrors.contains(error.code) else { return .failed }
            return await checkFallback(current: current)
        }
    }

    private static let transientNetworkErrors: Set<Int> = [
        URLError.timedOut.rawValue, URLError.cannotFindHost.rawValue, URLError.cannotConnectToHost.rawValue,
        URLError.networkConnectionLost.rawValue, URLError.dnsLookupFailed.rawValue,
        URLError.notConnectedToInternet.rawValue, URLError.resourceUnavailable.rawValue
    ]

    private func checkFallback(current: Version) async -> UpdateProbeResult {
        guard !Task.isCancelled else { return .failed }
        var request = URLRequest(url: Self.releasePage, timeoutInterval: 15)
        request.httpMethod = "HEAD"
        request.setValue("OnlySwitch-Local", forHTTPHeaderField: "User-Agent")
        do {
            let (_, response) = try await fetch(request)
            guard !Task.isCancelled else { return .failed }
            guard let response = response as? HTTPURLResponse else {
                Logger.app.error("Local update fallback failed: non-HTTP response")
                return .failed
            }
            guard (200..<300).contains(response.statusCode) else {
                Logger.app.warning("Local update fallback HTTP status: \(response.statusCode, privacy: .public)")
                return .failed
            }
            guard let url = response.url, let tag = Self.trustedTag(from: url), let latest = Version(tag) else {
                Logger.app.error("Local update fallback failed: invalid release redirect")
                return .failed
            }
            Logger.app.info("Local update check succeeded via fallback")
            return result(latest: latest, tag: tag, current: current)
        } catch {
            let error = error as NSError
            Logger.app.warning("Local update fallback network error: domain \(error.domain), code \(error.code, privacy: .public)")
            return .failed
        }
    }

    static func trustedTag(from url: URL) -> String? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "https", parts.host == "github.com", parts.user == nil,
              parts.password == nil, parts.port == nil, parts.query == nil, parts.fragment == nil,
              !parts.percentEncodedPath.contains("%") else { return nil }
        let prefix = "/hoogrey/OnlySwitch/releases/tag/"
        guard parts.percentEncodedPath.hasPrefix(prefix) else { return nil }
        let tag = String(parts.percentEncodedPath.dropFirst(prefix.count))
        guard Version(tag) != nil else { return nil }
        return tag
    }

    private func result(latest: Version, tag: String, current: Version) -> UpdateProbeResult {
        guard latest > current else { return .upToDate }
        let display = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return .available(AvailableUpdate(build: latest.normalized, displayVersion: display))
    }

    struct HistoryEntry: Decodable, Equatable, Sendable {
        let tagName: String
        let name: String?
        let body: String?
        let draft: Bool
        let prerelease: Bool
        enum CodingKeys: String, CodingKey { case tagName = "tag_name", name, body, draft, prerelease }

        var text: String {
            let title = name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let heading = (title?.isEmpty == false ? title : nil) ?? tagName
            let notes = body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return notes.isEmpty ? heading : "\(heading)\n\n\(notes)"
        }
    }

    func history() async throws -> [HistoryEntry] {
        var request = URLRequest(url: Self.historyEndpoint, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("OnlySwitch-Local", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await fetch(request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode([HistoryEntry].self, from: data)
            .filter { !$0.draft && !$0.prerelease }
    }

    private struct Release: Decodable {
        let tagName: String
        let draft: Bool
        let prerelease: Bool
        enum CodingKeys: String, CodingKey { case tagName = "tag_name", draft, prerelease }
    }

    struct Version: Comparable {
        let components: [Int]
        var normalized: String { components.map(String.init).joined(separator: ".") }
        init?(_ value: String) {
            let value = value.hasPrefix("v") ? String(value.dropFirst()) : value
            let parts = value.split(separator: ".", omittingEmptySubsequences: false)
            guard !parts.isEmpty, parts.count <= 8 else { return nil }
            var numbers: [Int] = []
            for part in parts {
                guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }),
                      let number = Int(part) else { return nil }
                numbers.append(number)
            }
            while numbers.count > 1 && numbers.last == 0 { numbers.removeLast() }
            components = numbers
        }
        static func < (lhs: Self, rhs: Self) -> Bool {
            for index in 0..<max(lhs.components.count, rhs.components.count) {
                let a = index < lhs.components.count ? lhs.components[index] : 0
                let b = index < rhs.components.count ? rhs.components[index] : 0
                if a != b { return a < b }
            }
            return false
        }
    }
}

extension LocalReleaseClient: DependencyKey {
    static var liveValue: Self { .live }
    static var testValue: Self { Self(fetch: { _ in throw URLError(.notConnectedToInternet) }, currentVersion: "0") }
}

extension DependencyValues {
    var localReleaseClient: LocalReleaseClient {
        get { self[LocalReleaseClient.self] }
        set { self[LocalReleaseClient.self] = newValue }
    }
}
