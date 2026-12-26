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
        snapshot.connection.primaryIPAddress = "100.64.0.1"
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
        let initial = fixture()
        let store = TestStore(initialState: initial) { TailscaleFeature() } withDependencies: {
            $0.tailscaleClient.savePins = { account, ids in pins.withValue { $0[account] = ids } }
            $0.tailscaleClient.loadPins = { account in pins.value[account] ?? [] }
            $0.tailscaleClient.perform = { _ in Issue.record("Device actions must not mutate the VPN") }
            $0.tailscaleClient.probe = { _, _, _ in Issue.record("Only an explicit check can ping"); return nil }
        }
        await store.send(.togglePin("b")) { $0.pinnedDeviceIDs = ["b"] }
        #expect(pins.value == ["home": ["b"]])
        #expect(store.state.sortedDevices.map(\.id) == ["b", "a"])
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

    @Test func copiesOnlyValidatedCurrentAddressesAndClearsConfirmation() async {
        let clock = TestClock()
        let copies = LockIsolated<[String]>([])
        let store = TestStore(initialState: fixture()) { TailscaleFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.tailscaleClient.copyAddress = { address in copies.withValue { $0.append(address) }; return true }
        }
        store.exhaustivity = .off
        await store.send(.copyDeviceAddress("a"))
        await store.send(.copyDeviceAddress("missing"))
        await store.send(.copyLocalAddress)
        await store.receive(\.copied)
        #expect(store.state.copiedAddress == "100.64.0.1")
        await store.send(.copyDeviceAddress("b"))
        await store.receive(\.copied)
        #expect(store.state.copiedAddress == "100.64.0.2")
        #expect(copies.value == ["100.64.0.1", "100.64.0.2"])
        await clock.advance(by: .seconds(2))
        await store.receive(\.clearCopy)
        #expect(store.state.copiedAddress == nil)
        await store.finish()
    }

    @Test func diagnosticsConfirmationDoesNotStoreReportOrRevealPrivateData() async throws {
        let clock = TestClock()
        let copies = LockIsolated<[String]>([])
        var state = fixture()
        let ping = TailscaleProbe(route: .relay, latency: "42ms", relayRegion: "hkg")
        var history = TailscaleProbeHistory(updatedAt: .distantPast)
        history.record(ping, at: .distantPast)
        state.histories["b"] = history
        state.probeResults["b"] = .connected(ping)
        let store = TestStore(initialState: state) { TailscaleFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.tailscaleClient.copyAddress = { value in copies.withValue { $0.append(value) }; return true }
        }
        await store.send(.copyDiagnostics("unknown"))
        await store.send(.copyDiagnostics("b"))
        await store.receive(\.diagnosticsCopied) { $0.copiedDiagnosticsID = "b" }
        let report = try #require(copies.value.first)
        #expect(copies.value.count == 1)
        #expect(report.contains("hkg") && report.contains("42 ms"))
        #expect(!report.contains("100.64.0.2") && !report.contains("Second") && !report.contains("home"))
        #expect(store.state.copiedAddress == nil)
        await clock.advance(by: .seconds(2))
        await store.receive(\.clearCopy) { $0.copiedDiagnosticsID = nil }
    }

    @Test func disappearanceCancelsProbeAndIgnoresLateResponse() async {
        let (started, signal) = AsyncStream<Void>.makeStream()
        defer { signal.finish() }
        let clock = TestClock()
        let store = TestStore(initialState: fixture()) { TailscaleFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.date.now = Date(timeIntervalSince1970: 0)
            $0.tailscaleClient.probe = { account, device, address in
                #expect(account == "home" && device == "b" && address == "100.64.0.2")
                signal.yield()
                try await Task.sleep(for: .seconds(60))
                Issue.record("The probe should have been cancelled")
                return nil
            }
        }
        await store.send(.probeDevice("b")) { $0.probingDeviceID = "b"; $0.probeGeneration = 1 }
        for await _ in started { break }
        await store.send(.disappeared) {
            $0.generation = 1
            $0.probingDeviceID = nil
        }
        await store.send(.probeResponse(1, "home", "b", .success(.init(route: .direct, latency: "1ms"))))
        await store.finish()
    }

    @Test func failedRefreshBlocksStalePeerActionsUntilRecovery() async throws {
        let initial = fixture()
        let confirmed = try #require(initial.snapshot)
        let store = TestStore(initialState: initial) { TailscaleFeature() } withDependencies: {
            $0.tailscaleClient.copyAddress = { _ in Issue.record("stale copy"); return false }
            $0.tailscaleClient.savePins = { _, _ in Issue.record("stale pin") }
            $0.tailscaleClient.probe = { _, _, _ in Issue.record("stale probe"); return nil }
        }
        await store.send(.snapshotResponse(0, .failure(.timedOut))) {
            $0.error = .timedOut
            $0.snapshotFailed = true
            $0.snapshot?.devicesAvailable = false
            $0.snapshot?.devices = []
        }
        await store.send(.copyLocalAddress)
        await store.send(.copyDeviceAddress("b"))
        await store.send(.togglePin("b"))
        await store.send(.probeDevice("b"))
        #expect(store.state.displayedStatus == .unavailable)
        #expect(store.state.localAddress == nil)
        await store.send(.snapshotResponse(0, .success(confirmed))) {
            $0.snapshot = confirmed
            $0.snapshotFailed = false
            $0.error = nil
        }
        #expect(store.state.displayedStatus == .running)
        #expect(store.state.localAddress == "100.64.0.1")
    }

    @Test func searchNeverHighlightsTheOppositePinAction() {
        let devices = fixture().sortedDevices
        #expect(TailscaleDevice.pinTarget(in: devices, pinnedIDs: [], unpin: true) == nil)
        #expect(TailscaleDevice.pinTarget(in: devices, pinnedIDs: ["a", "b"], unpin: false) == nil)
        #expect(TailscaleDevice.pinTarget(in: devices, pinnedIDs: ["b"], unpin: true) == "b")
        #expect(TailscaleDevice.pinTarget(in: devices, pinnedIDs: ["b"], unpin: false) == "a")
        #expect(TailscaleDevice.pinTarget(in: [], pinnedIDs: ["a"], unpin: true) == nil)
    }

    @Test func onlineDevicesSortAfterPinnedDevices() {
        var state = fixture()
        state.snapshot?.devices.append(.init(id: "c", name: "Third", ipAddress: nil, online: false))
        #expect(state.sortedDevices.map(\.id) == ["b", "a", "c"])
        state.pinnedDeviceIDs = ["c"]
        #expect(state.sortedDevices.map(\.id) == ["c", "b", "a"])
    }

    @Test func continuousSamplesStopAndOldRunCannotOverwriteNewRun() async {
        let clock = TestClock()
        let calls = LockIsolated(0)
        let store = TestStore(initialState: fixture()) { TailscaleFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.date.now = Date(timeIntervalSince1970: 0)
            $0.tailscaleClient.probe = { _, _, _ in
                let number = calls.withValue { count in count += 1; return count }
                return .init(route: number == 1 ? .relay : .direct, latency: "\(number)ms")
            }
        }
        store.exhaustivity = .off
        await store.send(.probeDevice("b"))
        await store.receive(\.probeResponse)
        #expect(store.state.probeResults["b"] == .connected(.init(route: .relay, latency: "1ms")))
        await clock.advance(by: .seconds(1))
        await store.receive(\.probeResponse)
        #expect(store.state.probeResults["b"] == .connected(.init(route: .direct, latency: "2ms")))
        #expect(store.state.histories["b"]?.samples == [1, 2])
        await store.send(.stopProbe)
        await clock.advance(by: .seconds(5))
        #expect(calls.value == 2)
        await store.send(.probeDevice("b"))
        await store.receive(\.probeResponse)
        #expect(store.state.histories["b"]?.samples == [3])
        await store.send(.probeResponse(1, "home", "b", .success(.init(route: .relay, latency: "99ms"))))
        #expect(store.state.probeResults["b"] == .connected(.init(route: .direct, latency: "3ms")))
        await store.send(.stopProbe)
        await store.finish()
    }

    @Test func restartResetsWindowAndRejectsOldResponses() async {
        let clock = TestClock()
        let calls = LockIsolated(0)
        let store = TestStore(initialState: fixture()) { TailscaleFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.date.now = Date(timeIntervalSince1970: 123)
            $0.tailscaleClient.probe = { _, _, _ in
                let count = calls.withValue { $0 += 1; return $0 }
                return .init(route: .direct, latency: "\(count)ms")
            }
        }
        store.exhaustivity = .off
        await store.send(.probeDevice("b"))
        await store.receive(\.probeResponse)
        await store.send(.restartProbe("b"))
        await store.receive(\.probeDevice)
        await store.receive(\.probeResponse)
        #expect(store.state.histories["b"]?.samples == [2])
        await store.send(.probeResponse(1, "home", "b", .success(nil)))
        #expect(store.state.histories["b"]?.samples == [2])
        await store.send(.stopProbe)
        await store.finish()
    }

    @Test func manuallyProbingOfflinePeerPreservesStatusOnlineValue() async {
        let clock = TestClock()
        var initial = fixture()
        initial.snapshot?.devices[1] = .init(id: "b", name: "Second", ipAddress: "100.64.0.2", online: false)
        let store = TestStore(initialState: initial) { TailscaleFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.date.now = Date(timeIntervalSince1970: 0)
            $0.tailscaleClient.probe = { _, _, _ in .init(route: .direct, latency: "2.821s") }
        }
        store.exhaustivity = .off
        await store.send(.probeDevice("b"))
        await store.receive(\.probeResponse)
        #expect(store.state.snapshot?.devices.last?.online == false)
        #expect(store.state.histories["b"]?.samples == [2821])
        await store.send(.stopProbe)
        await store.finish()
    }

    @Test func runnerTimeoutDoesNotEnterProbeHistory() async throws {
        let clock = TestClock()
        let snapshot = try #require(fixture().snapshot)
        let calls = LockIsolated(0)
        let store = TestStore(initialState: fixture()) { TailscaleFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.date.now = Date(timeIntervalSince1970: 0)
            $0.tailscaleClient.snapshot = { snapshot }
            $0.tailscaleClient.probe = { _, _, _ in
                let call = calls.withValue { $0 += 1; return $0 }
                if call == 1 { return .init(route: .relay, latency: "2.821s", relayRegion: "sfo") }
                throw TailscaleError.timedOut
            }
        }
        store.exhaustivity = .off
        await store.send(.probeDevice("b"))
        await store.receive(\.probeResponse)
        await clock.advance(by: .seconds(1))
        await store.receive(\.probeResponse)
        await store.receive(\.snapshotResponse)
        #expect(store.state.probeResults["b"] == .failed(.timedOut))
        #expect(store.state.histories["b"]?.samples == [2821])
        #expect(store.state.histories["b"]?.timeoutRate == 0)
        await store.finish()
    }

    @Test func slowTimeoutDoesNotOverlapAndSamplingResumesUntilACommandFails() async throws {
        let clock = TestClock()
        let calls = LockIsolated(0)
        let (started, signal) = AsyncStream<Void>.makeStream()
        defer { signal.finish() }
        let snapshot = try #require(fixture().snapshot)
        let store = TestStore(initialState: fixture()) { TailscaleFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.date.now = Date(timeIntervalSince1970: 123)
            $0.tailscaleClient.snapshot = { snapshot }
            $0.tailscaleClient.probe = { _, _, _ in
                let call = calls.withValue { value in value += 1; return value }
                switch call {
                case 1:
                    signal.yield()
                    try await clock.sleep(for: .seconds(4))
                    return nil
                case 2: return .init(route: .direct, latency: "16ms")
                default: throw TailscaleError.commandFailed
                }
            }
        }
        store.exhaustivity = .off
        await store.send(.probeDevice("b"))
        for await _ in started { break }
        await clock.advance(by: .seconds(3))
        #expect(calls.value == 1)
        await clock.advance(by: .seconds(1))
        await store.receive(\.probeResponse)
        #expect(store.state.probeResults["b"] == .noConnection)
        #expect(store.state.snapshot?.devices.last?.online == true)
        await store.receive(\.probeResponse)
        #expect(calls.value == 2)
        #expect(store.state.histories["b"]?.samples == [nil, 16])
        await clock.advance(by: .seconds(1))
        await store.receive(\.probeResponse)
        await store.receive(\.snapshotResponse)
        #expect(store.state.probingDeviceID == nil)
        #expect(store.state.probeResults["b"] == .failed(.commandFailed))
        #expect(store.state.probeResults["b"]?.reply == nil)
        #expect(store.state.histories["b"]?.total == 2)
        #expect(store.state.histories["b"]?.timeoutRate == 0.5)
        await store.finish()
    }

    @Test func periodicRefreshPreservesProbeAndAddressChangeStopsIt() async throws {
        let clock = TestClock()
        let (started, signal) = AsyncStream<Void>.makeStream()
        defer { signal.finish() }
        let snapshot = try #require(fixture().snapshot)
        let store = TestStore(initialState: fixture()) { TailscaleFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.date.now = Date(timeIntervalSince1970: 0)
            $0.tailscaleClient.snapshot = { snapshot }
            $0.tailscaleClient.probe = { _, _, _ in
                signal.yield()
                try await Task.sleep(for: .seconds(60))
                return nil
            }
        }
        store.exhaustivity = .off
        await store.send(.probeDevice("b"))
        for await _ in started { break }
        await store.send(.monitorDevices)
        await clock.advance(by: .seconds(10))
        await store.receive(\.pollDevices)
        await store.receive(\.snapshotResponse)
        #expect(store.state.probingDeviceID == "b")
        var changed = snapshot
        changed.devices = [.init(id: "b", name: "Second", ipAddress: "100.64.0.3", online: true)]
        await store.send(.snapshotResponse(store.state.generation, .success(changed)))
        #expect(store.state.probingDeviceID == nil)
        await store.send(.probeResponse(1, "home", "b", .success(.init(route: .direct, latency: "1ms"))))
        #expect(store.state.probeResults["b"] == nil)
        await store.send(.disappeared)
        await store.finish()
    }

    @Test func leavingTabAndChangingAccountInvalidateProbe() async throws {
        let (started, signal) = AsyncStream<Void>.makeStream()
        defer { signal.finish() }
        let clock = TestClock()
        let store = TestStore(initialState: fixture()) { TailscaleFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.date.now = Date(timeIntervalSince1970: 0)
            $0.tailscaleClient.probe = { _, _, _ in
                signal.yield()
                try await Task.sleep(for: .seconds(60))
                return nil
            }
        }
        store.exhaustivity = .off
        await store.send(.probeDevice("b"))
        for await _ in started { break }
        await store.send(.tabChanged(.accounts))
        #expect(store.state.probingDeviceID == nil)
        await store.send(.probeResponse(1, "home", "b", .success(.init(route: .direct, latency: "1ms"))))
        #expect(store.state.probeResults.isEmpty)
        var work = try #require(store.state.snapshot)
        work.accounts = [TailscaleFixtures.account("work")]
        await store.send(.snapshotResponse(store.state.generation, .success(work)))
        #expect(store.state.activeAccountID == "work")
        #expect(store.state.histories.isEmpty)
        await store.finish()
    }

    @Test func changedActiveAccountCancelsProbeAndRejectsPreviousReply() async throws {
        let clock = TestClock()
        let (started, signal) = AsyncStream<Void>.makeStream()
        defer { signal.finish() }
        let store = TestStore(initialState: fixture()) { TailscaleFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.date.now = Date(timeIntervalSince1970: 0)
            $0.tailscaleClient.probe = { _, _, _ in
                signal.yield()
                try await Task.sleep(for: .seconds(60))
                return nil
            }
        }
        store.exhaustivity = .off
        await store.send(.probeDevice("b"))
        for await _ in started { break }
        var work = try #require(store.state.snapshot)
        work.accounts = [TailscaleFixtures.account("work")]
        await store.send(.snapshotResponse(store.state.generation, .success(work)))
        #expect(store.state.probingDeviceID == nil)
        #expect(store.state.activeAccountID == "work")
        await store.send(.probeResponse(1, "home", "b", .success(.init(route: .direct, latency: "1ms"))))
        #expect(store.state.histories.isEmpty)
        await store.finish()
    }

    @Test func closingOneHostLeavesOtherHostsProbeAndMonitorRunning() async throws {
        let clock = TestClock()
        let snapshot = try #require(fixture().snapshot)
        let firstCalls = LockIsolated(0)
        let secondCalls = LockIsolated(0)
        let first = TestStore(initialState: fixture()) { TailscaleFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.date.now = Date(timeIntervalSince1970: 0)
            $0.tailscaleClient.snapshot = { snapshot }
            $0.tailscaleClient.probe = { _, _, _ in
                firstCalls.withValue { $0 += 1 }
                return .init(route: .direct, latency: "1ms")
            }
        }
        let second = TestStore(initialState: fixture()) { TailscaleFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.date.now = Date(timeIntervalSince1970: 0)
            $0.tailscaleClient.snapshot = { snapshot }
            $0.tailscaleClient.probe = { _, _, _ in
                secondCalls.withValue { $0 += 1 }
                return .init(route: .relay, latency: "2ms")
            }
        }
        first.exhaustivity = .off
        second.exhaustivity = .off

        await first.send(.monitorDevices)
        await first.send(.probeDevice("b"))
        await first.receive(\.probeResponse)
        await second.send(.monitorDevices)
        await second.send(.probeDevice("b"))
        await second.receive(\.probeResponse)
        await clock.advance(by: .seconds(1))
        await first.receive(\.probeResponse)
        await second.receive(\.probeResponse)
        #expect(firstCalls.value == 2)
        #expect(secondCalls.value == 2)

        await first.send(.disappeared)
        await clock.advance(by: .seconds(1))
        await second.receive(\.probeResponse)
        #expect(firstCalls.value == 2)
        #expect(secondCalls.value == 3)
        #expect(second.state.probingDeviceID == "b")
        await second.send(.stopProbe)
        await clock.advance(by: .seconds(8))
        await second.receive(\.pollDevices)
        await second.receive(\.snapshotResponse)
        #expect(second.state.snapshot == snapshot)
        #expect(first.state.generation == 1)
        await second.send(.disappeared)
        await first.finish()
        await second.finish()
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
