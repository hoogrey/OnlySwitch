import Dependencies
import Foundation
import Testing
@testable import AppFeature

@MainActor
struct LocalUpdateStateTests {
    @Test("Download preference and last check survive a new settings instance")
    func persistsPreferences() {
        let suiteName = "LocalUpdateStateTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let first = LocalUpdateState(defaults: defaults)
        #expect(!first.automaticallyDownloads)
        #expect(first.lastCheck == nil)

        let checkedAt = Date(timeIntervalSince1970: 1_000_000)
        first.automaticallyDownloads = true
        first.recordCheck(at: checkedAt)

        let restored = LocalUpdateState(defaults: defaults)
        #expect(restored.automaticallyDownloads)
        #expect(restored.lastCheck == checkedAt)

        restored.automaticallyDownloads = false
        #expect(!LocalUpdateState(defaults: defaults).automaticallyDownloads)
    }
}

extension LocalUpdateStateTests {
    @Test func backgroundCheckReplacesProbeAndHonorsPreference() async {
        var calls = 0
        @MainActor final class Preference { var enabled = false }
        let preference = Preference()
        let scheduler = UpdateCheckScheduler(
            backgroundCheck: { calls += 1 },
            isEnabled: { preference.enabled },
            probe: { Issue.record("Duplicate probe"); return .failed },
            presentUpdate: { _ in Issue.record("Duplicate presentation") }
        )
        await scheduler.runCheck()
        #expect(calls == 0)
        preference.enabled = true
        await scheduler.runCheck()
        #expect(calls == 1)
    }

    @Test func invalidConfigurationCannotReachGitHubOrOfficialUpdater() async {
        let updater = Updater(route: .invalid, localCheck: { Issue.record("Unexpected fallback"); return .upToDate })
        #expect(await updater.probeForUpdate() == .failed)
    }

    @Test func cancelledPrefetchCanRetryAndOnlyMatchingArchiveEntersCache() async throws {
        let suite = "LocalUpdateStateTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let url = URL(string: "https://example.invalid/\(UUID().uuidString).zip")!
        let archive = LocalUpdateArchive(url: url, size: 3, signature: Data([1]))
        let other = LocalUpdateArchive(url: url, size: 3, signature: Data([2]))
        let payload = Data("zip".utf8)
        let state = withDependencies {
            $0.localUpdateDownload = LocalUpdateDownload { _, progress in
                progress(0.3)
                return payload
            }
        } operation: { LocalUpdateState(defaults: defaults) }
        state.prefetch(archive)
        #expect(state.download == nil)
        state.automaticallyDownloads = true
        state.prefetch(archive)
        let first = try #require(state.download)
        state.cancelDownload()
        state.prefetch(archive)
        await first.value
        await state.download?.value
        #expect(first.isCancelled)
        #expect(state.downloadProgress == nil)
        let request = NSMutableURLRequest(url: url)
        state.prepareDownload(request, archive: other)
        #expect(URLCache.shared.cachedResponse(for: request as URLRequest) == nil)
        state.prefetch(archive)
        await state.download?.value
        #expect(URLCache.shared.cachedResponse(for: request as URLRequest) == nil)
        state.prepareDownload(request, archive: archive)
        #expect(request.cachePolicy == .returnCacheDataElseLoad)
        #expect(URLCache.shared.cachedResponse(for: request as URLRequest)?.data == payload)
        state.finishDownload()
        // URLCache can complete removal on its internal disk queue.
        let deadline = ContinuousClock.now + .seconds(2)
        while URLCache.shared.cachedResponse(for: request as URLRequest) != nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(URLCache.shared.cachedResponse(for: request as URLRequest) == nil)
    }
}
