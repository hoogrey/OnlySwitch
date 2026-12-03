import Foundation
import Dependencies

/// Checks the fork's latest stable release without using Sparkle or credentials.
struct LocalReleaseClient: Sendable {
    static let endpoint = URL(string: "https://api.github.com/repos/hoogrey/OnlySwitch/releases/latest")!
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
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("OnlySwitch-Local", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await fetch(request)
            guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode),
                  let release = try? JSONDecoder().decode(Release.self, from: data),
                  !release.draft, !release.prerelease,
                  let latest = Version(release.tagName), let current = Version(currentVersion)
            else { return .failed }
            guard latest > current else { return .upToDate }
            return .available(AvailableUpdate(build: latest.normalized, displayVersion: release.tagName.hasPrefix("v") ? String(release.tagName.dropFirst()) : release.tagName))
        } catch {
            return .failed
        }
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
