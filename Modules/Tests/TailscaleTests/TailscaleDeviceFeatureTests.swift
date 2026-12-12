#if os(macOS)
import ComposableArchitecture
import Foundation
import Testing
@testable import Tailscale

@MainActor
struct TailscaleDeviceFeatureTests {
    private func fixture() -> TailscaleFeature.State {
        var state = TailscaleFeature.State()
        var snapshot = TailscaleFixtures.snapshot()
        snapshot.devicesAvailable = true
        snapshot.devices = [
            .init(id: "a", name: "First", ipAddress: nil, online: nil),
            .init(id: "b", name: "Second", ipAddress: "100.64.0.2", online: true)
        ]
        state.snapshot = snapshot
        state.selectedAccountID = "home"
        return state
    }

    @Test func pinnedPeerSurvivesRefreshAndIsIsolatedByAccount() async throws {
        let pins = LockIsolated<[String: Set<String>]>([:])
        let copies = LockIsolated<[String]>([])
        let initial = fixture()
        let store = TestStore(initialState: initial) { TailscaleFeature() } withDependencies: {
            $0.tailscaleClient.savePins = { account, ids in pins.withValue { $0[account] = ids } }
            $0.tailscaleClient.loadPins = { account in pins.value[account] ?? [] }
            $0.tailscaleClient.copyAddress = { address in copies.withValue { $0.append(address) } }
            $0.tailscaleClient.perform = { _ in Issue.record("Device actions must not mutate the VPN") }
            $0.tailscaleClient.probe = { _, _ in Issue.record("Only an explicit check can ping"); return nil }
        }
        await store.send(.togglePin("b")) { $0.pinnedDeviceIDs = ["b"] }
        #expect(pins.value == ["home": ["b"]])
        #expect(store.state.sortedDevices.map(\.id) == ["b", "a"])
        await store.send(.copyDeviceAddress("a"))
        await store.send(.copyDeviceAddress("missing"))
        await store.send(.copyDeviceAddress("b")).finish()
        #expect(copies.value == ["100.64.0.2"])
        let home = try #require(initial.snapshot)
        var work = home
        work.accounts = [TailscaleFixtures.account("work")]
        await store.send(.snapshotResponse(0, .success(work))) {
            $0.snapshot = work
            $0.selectedAccountID = "work"
            $0.pinnedDeviceIDs = []
        }
        await store.send(.snapshotResponse(0, .success(home))) {
            $0.snapshot = home
            $0.selectedAccountID = "home"
            $0.pinnedDeviceIDs = ["b"]
        }
        await store.send(.togglePin("b")) { $0.pinnedDeviceIDs = [] }
    }

    @Test func disappearanceCancelsProbeAndIgnoresLateResponse() async {
        let (started, signal) = AsyncStream<Void>.makeStream()
        defer { signal.finish() }
        let store = TestStore(initialState: fixture()) { TailscaleFeature() } withDependencies: {
            $0.tailscaleClient.probe = { account, device in
                #expect(account == "home" && device == "b")
                signal.yield()
                try await Task.sleep(for: .seconds(60))
                Issue.record("The probe should have been cancelled")
                return nil
            }
        }
        await store.send(.probeDevice("b")) { $0.probingDeviceID = "b" }
        for await _ in started { break }
        await store.send(.disappeared) {
            $0.generation = 1
            $0.probingDeviceID = nil
        }
        await store.send(.probeResponse(0, "home", "b", .success(.init(route: .direct, latency: "1ms"))))
        await store.finish()
    }

    @Test func failedRefreshBlocksStalePeerActions() async {
        let store = TestStore(initialState: fixture()) { TailscaleFeature() } withDependencies: {
            $0.tailscaleClient.copyAddress = { _ in Issue.record("stale copy") }
            $0.tailscaleClient.savePins = { _, _ in Issue.record("stale pin") }
            $0.tailscaleClient.probe = { _, _ in Issue.record("stale probe"); return nil }
        }
        await store.send(.snapshotResponse(0, .failure(.timedOut))) {
            $0.error = .timedOut
            $0.snapshot?.devicesAvailable = false
            $0.snapshot?.devices = []
        }
        await store.send(.copyDeviceAddress("b"))
        await store.send(.togglePin("b"))
        await store.send(.probeDevice("b"))
    }

    @Test func latestReplyWinsAndUnknownRoutesKeepTheirLatency() {
        let first = "pong from peer (100.64.0.2) via DERP(fra) in 44ms\n"
        let direct = "pong from peer (100.64.0.2) via [2001:db8::1]:12345 in 3ms"
        let other = "pong from peer (100.64.0.2) via disco in 0s"
        #expect(TailscaleCLI.decodePing(first + direct) == .init(route: .direct, latency: "3ms"))
        #expect(TailscaleCLI.decodePing(first + other) == .init(route: .unknown, latency: "0s"))
        #expect(TailscaleCLI.decodePing("pong from peer via DERP(fra) in invalid") == nil)
    }
}
#endif
