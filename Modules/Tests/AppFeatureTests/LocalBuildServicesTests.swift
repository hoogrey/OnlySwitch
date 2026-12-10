import AppKit
import Extensions
import Testing
@testable import AppFeature

struct LocalBuildServicesTests {
    @Test
    func localHelperReportsUnavailableForEveryOperation() async throws {
        let client = PrivilegedOperationClient.live(configuration: AppBuildConfiguration(isLocal: true))
        try #require(await client.status() == .unavailable)
        await #expect(throws: PrivilegedOperationClientError.unavailable) {
            try await client.installFromInteractiveUI()
        }
        await #expect(throws: PrivilegedOperationClientError.unavailable) {
            try await client.removeFromInteractiveUI()
        }
        await #expect(throws: PrivilegedOperationClientError.unavailable) {
            try await client.perform(.lowPowerMode, true)
        }
    }

    @Test @MainActor
    func localUpdaterUsesInjectedReleaseClient() async {
        let expected = UpdateProbeResult.available(AvailableUpdate(build: "3.9", displayVersion: "3.9.0"))
        let updater = Updater(configuration: AppBuildConfiguration(isLocal: true), localCheck: { expected })
        #expect(await updater.probeForUpdate() == expected)
    }
    @Test @MainActor
    func cancelledManualCheckDoesNotPresent() async {
        var presented = false
        let updater = Updater(configuration: AppBuildConfiguration(isLocal: true), localCheck: {
            try? await Task.sleep(for: .milliseconds(100))
            return .failed
        }, localPresenter: { _ in presented = true })
        let task = Task { await updater.checkAndPresentLocal() }
        await Task.yield()
        task.cancel()
        _ = await task.value
        #expect(!presented)
    }

    private actor ProbeGate {
        var continuation: CheckedContinuation<UpdateProbeResult, Never>?
        var count = 0
        func wait() async -> UpdateProbeResult {
            count += 1
            return await withCheckedContinuation { continuation = $0 }
        }
        func release() { continuation?.resume(returning: .available(AvailableUpdate(build: "4", displayVersion: "4.0"))) }
    }

    @Test @MainActor
    func automaticProbeDoesNotRepeatConcurrentManualPrompt() async {
        let gate = ProbeGate()
        var presentations = 0
        let updater = Updater(configuration: AppBuildConfiguration(isLocal: true), localCheck: {
            await gate.wait()
        }, localPresenter: { _ in presentations += 1 })
        let automatic = Task { await updater.probeForAutomaticUpdate() }
        while await gate.count == 0 { await Task.yield() }
        let manual = Task { await updater.checkAndPresentLocal() }
        while !updater.localManualCheckInProgress { await Task.yield() }
        await gate.release()
        #expect(await automatic.value == .busy)
        #expect(await manual.value != nil)
        #expect(await gate.count == 1)
        #expect(presentations == 1)
    }

    @Test @MainActor
    func automaticProbeSkipsWhenManualCheckAlreadyRunning() async {
        let gate = ProbeGate()
        var presentations = 0
        let updater = Updater(configuration: AppBuildConfiguration(isLocal: true), localCheck: {
            await gate.wait()
        }, localPresenter: { _ in presentations += 1 })
        let manual = Task { await updater.checkAndPresentLocal() }
        while await gate.count == 0 { await Task.yield() }
        #expect(await updater.probeForAutomaticUpdate() == .busy)
        await gate.release()
        #expect(await manual.value != nil)
        #expect(await gate.count == 1)
        #expect(presentations == 1)
    }

}
