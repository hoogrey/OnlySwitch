#if os(macOS)
import Foundation
import Extensions
import Testing
@testable import Tailscale

struct TailscaleDeviceTests {
    @Test func peersHaveStableIDsAndUnknownOnlineState() throws {
        let json = #"{"BackendState":"Running","Peer":{"nodekey:a":{"ID":"stable-a","HostName":"laptop","TailscaleIPs":["100.1.2.3"],"Online":true,"Relay":"derp-1"},"nodekey:b":{"ID":"stable-b","HostName":"phone","TailscaleIPs":["invalid"]}}}"#
        let peers = try TailscaleCLI.decodeDevices(Data(json.utf8))
        #expect(peers.count == 2)
        #expect(peers.first { $0.id == "stable-a" }?.online == true)
        #expect(peers.first { $0.id == "stable-b" }?.online == nil)
        #expect(peers.first { $0.id == "stable-b" }?.ipAddress == nil)
    }
    @Test func pingRequiresActualPongAndUnderstandsRelay() throws {
        #expect(TailscaleCLI.decodePing("pong from device (100.1.2.3) via DERP(sfo) in 12ms") == .init(route: .relay, latency: "12ms", relayRegion: "sfo"))
        #expect(TailscaleCLI.decodePing("pong from device (100.1.2.3) via 192.0.2.1:1234 in 3ms") == .init(route: .direct, latency: "3ms"))
        #expect(TailscaleCLI.decodePing("no reply; preferred DERP(sfo)") == nil)
        #expect(TailscaleCLI.decodePing("pong from device via mystery in 3ms") == .init(route: .unknown, latency: "3ms"))
        #expect(TailscaleCLI.decodePing("pong from device via DERP(sfo) in 12ms\npong from device via 192.0.2.1:1234 in 3ms") == .init(route: .direct, latency: "3ms"))
    }
    @Test func probeUsesReadOnlyCommandsAndAcceptsRelayPongOnNonzeroExit() async throws {
        let daemon = DeviceDaemon()
        let coordinator = TailscaleCoordinator(candidates: [URL(fileURLWithPath: "/fixture")], exists: { _ in true }, run: { _, args, timeout, _ in
            if args.first == "ping" { #expect(timeout == .seconds(5)) }
            return await daemon.response(args)
        })
        let result = try await coordinator.probe(accountID: "account", deviceID: "peer", expectedAddress: "100.1.2.3")
        #expect(result == .init(route: .relay, latency: "12ms", relayRegion: "sfo"))
        let calls = await daemon.calls
        #expect(calls.contains(["ping", "--c", "1", "--timeout", "3s", "--until-direct=false", "100.1.2.3"]))
        #expect(!calls.contains { ["up", "down", "set", "login", "logout"].contains($0.first ?? "") })
    }
    private static func probe(
        _ ping: @escaping @Sendable () async throws -> TailscaleCommandResult
    ) async throws -> TailscaleProbe? {
        let daemon = DeviceDaemon()
        let coordinator = TailscaleCoordinator(candidates: [URL(fileURLWithPath: "/fixture")], exists: { _ in true }, run: { _, args, _, _ in
            if args.first == "ping" { return try await ping() }
            return await daemon.response(args)
        })
        return try await coordinator.probe(accountID: "account", deviceID: "peer", expectedAddress: "100.1.2.3")
    }

    @Test(arguments: [
        TailscaleCommandResult(exitCode: 1, stdout: "pong from peer via DERP(sfo) in 2.821s\ndirect connection not established"),
        TailscaleCommandResult(exitCode: 1, stdout: "pong from peer via DERP(sfo) in 2.821s", stderr: "direct connection not established"),
        TailscaleCommandResult(exitCode: 1, stderr: "pong from peer via DERP(sfo) in 2.821s\ndirect connection not established"),
        TailscaleCommandResult(exitCode: 1, stdout: "pong from peer via DERP(sfo) in 2.821s"),
        TailscaleCommandResult(exitCode: 15, stdout: "pong from peer via DERP(sfo) in 2.821s\n")
    ])
    func nonzeroRelayPongWithExpectedWarningIsSuccessful(reply: TailscaleCommandResult) async throws {
        let result = try await Self.probe { reply }
        #expect(result == .init(route: .relay, latency: "2.821s", relayRegion: "sfo"))
        #expect(result?.milliseconds == 2821)
        #expect(result?.displayedLatency == "2821 ms")
    }

    @Test func directReplySurvivesClientVersionWarning() async throws {
        let result = try await Self.probe {
            .init(exitCode: 0, stdout: "pong from peer via 192.0.2.1:1234 in 7ms",
                  stderr: "Warning: client version differs from server version")
        }
        #expect(result == .init(route: .direct, latency: "7ms"))
        #expect(result?.displayedLatency == "7ms")
    }

    @Test(arguments: [
        TailscaleCommandResult(exitCode: 1, stdout: "ping \"100.1.2.3\" timed out", stderr: "no reply"),
        TailscaleCommandResult(exitCode: 1, stdout: "ping 100.1.2.3 timed out"),
        TailscaleCommandResult(exitCode: 1, stderr: "no reply"),
        TailscaleCommandResult(exitCode: 1, stdout: "ping \"100.1.2.3\" timed out",
                               stderr: "Warning: client version differs from server version\nno reply")
    ])
    func genuineSingleProbeTimeoutHasNoReply(reply: TailscaleCommandResult) async throws {
        let result = try await Self.probe { reply }
        #expect(result == nil)
    }

    @Test(arguments: [
        TailscaleCommandResult(exitCode: 1, stderr: "unknown command"),
        TailscaleCommandResult(exitCode: 1, stderr: "direct connection not established"),
        TailscaleCommandResult(exitCode: 1, stdout: "pong from peer via DERP(sfo) in 12ms", stderr: "fatal: permission denied"),
        TailscaleCommandResult(exitCode: 1, stdout: "ping \"100.1.2.4\" timed out")
    ])
    func commandErrorsAreNotSamples(reply: TailscaleCommandResult) async {
        await #expect(throws: TailscaleError.commandFailed) { try await Self.probe { reply } }
    }

    @Test func malformedOutputIsNotATimeout() async {
        await #expect(throws: TailscaleError.invalidResponse) {
            try await Self.probe { .init(exitCode: 0, stdout: "pong from peer via DERP(hkg) in ???") }
        }
    }

    @Test func runnerTimeoutIsACommandFailureRatherThanAProbeTimeout() async {
        await #expect(throws: TailscaleError.timedOut) { try await Self.probe { throw TailscaleError.timedOut } }
    }

    @Test func cancellationRejectsPongReturnedByUncooperativeRunner() async throws {
        let gate = PingGate()
        let (started, signal) = AsyncStream<Void>.makeStream()
        defer { signal.finish() }
        let task = Task { try await Self.probe { await gate.wait(signal: signal) } }
        for await _ in started { break }
        task.cancel()
        await gate.release()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func accountSwitchWhileWaitingInvalidatesPong() async {
        let daemon = DeviceDaemon()
        let coordinator = TailscaleCoordinator(candidates: [URL(fileURLWithPath: "/fixture")], exists: { _ in true }, run: { _, args, _, _ in
            if args.first == "switch", await daemon.calls.contains(where: { $0.first == "ping" }) {
                return .init(exitCode: 0, stdout: #"[{"id":"switched","tailnet":"example","account":"b@example.com","selected":true}]"#)
            }
            return await daemon.response(args)
        })
        await #expect(throws: TailscaleError.busy) {
            try await coordinator.probe(accountID: "account", deviceID: "peer", expectedAddress: "100.1.2.3")
        }
    }

    @Test func probeRejectsChangedAccountBeforeSendingPing() async throws {
        let daemon = DeviceDaemon()
        let coordinator = TailscaleCoordinator(candidates: [URL(fileURLWithPath: "/fixture")], exists: { _ in true }, run: { _, args, _, _ in await daemon.response(args) })
        await #expect(throws: TailscaleError.invalidAccount) { try await coordinator.probe(accountID: "other", deviceID: "peer", expectedAddress: "100.1.2.3") }
        #expect(!(await daemon.calls).contains { $0.first == "ping" })
    }
    @Test func changedPeerAddressIsNeverProbedUnderTheOldLabel() async {
        let daemon = DeviceDaemon()
        let coordinator = TailscaleCoordinator(candidates: [URL(fileURLWithPath: "/fixture")], exists: { _ in true },
                                               run: { _, args, _, _ in await daemon.response(args) })
        await #expect(throws: TailscaleError.invalidResponse) {
            try await coordinator.probe(accountID: "account", deviceID: "peer", expectedAddress: "100.1.2.4")
        }
        #expect(!(await daemon.calls).contains { $0.first == "ping" })
    }

    @Test func historyConvertsUnitsAndKeepsTimeoutGapsOutOfStatistics() {
        let date = Date(timeIntervalSince1970: 123)
        var history = TailscaleProbeHistory(updatedAt: date)
        for latency in ["1s", "5ms", "500µs", "250us", "250000ns"] {
            history.record(.init(route: .direct, latency: latency), at: date)
        }
        history.record(nil, at: date.addingTimeInterval(1))
        #expect(history.samples == [1_000, 5, 0.5, 0.25, 0.25, nil])
        #expect(history.minimum == 0.25)
        #expect(history.maximum == 1_000)
        #expect(history.average == 201.2)
        #expect(history.updatedAt == date.addingTimeInterval(1))
        for _ in 0..<30 { history.record(nil, at: date) }
        #expect(history.samples.count == 30)
        #expect(history.minimum == nil)
        #expect(history.maximum == nil)
        #expect(history.average == nil)
    }


    @Test(arguments: [
        ("999.999ms", false), ("1s", true), ("2.821s", true),
        ("1000000us", true), ("invalid", false)
    ])
    func highLatencyThresholdUsesMilliseconds(latency: String, expected: Bool) {
        let probe = TailscaleProbe(route: .direct, latency: latency)
        #expect(probe.isHighLatency == expected)
    }

    @Test func highLatencyReplyRemainsSuccessfulInWindowAndDiagnostics() {
        let date = Date(timeIntervalSince1970: 0)
        var history = TailscaleProbeHistory(updatedAt: date)
        for _ in 0..<29 { history.record(.init(route: .direct, latency: "10ms"), at: date) }
        history.record(nil, at: date)
        let slow = TailscaleProbe(route: .relay, latency: "2.821s", relayRegion: "sfo")
        history.record(slow, at: date)
        #expect(slow.isHighLatency == true)
        #expect(history.total == 30)
        #expect(history.samples.last == 2821)
        #expect(history.timeoutCount == 1)
        #expect(history.timeoutRate == 1.0 / 30.0)
        #expect(history.directRate == 28.0 / 29.0)
        #expect(history.average == 3101.0 / 29.0)
        #expect(history.jitter == 0)
        #expect(history.currentRegion == "sfo")
        let report = TailscaleDiagnostics.report(history, result: .connected(slow))
        #expect(report.contains("Tailscale High Latency".localized()))
        #expect(report.contains("Tailscale Relayed".localized()))
        #expect(report.contains("sfo"))
        #expect(report.contains(TailscaleDiagnostics.number(2821)))
    }

    @Test func diagnosticsWindowAndRedactedReport() {
        let date = Date(timeIntervalSince1970: 0)
        var history = TailscaleProbeHistory(updatedAt: date)
        history.record(.init(route: .direct, latency: "10ms"), at: date)
        history.record(nil, at: date)
        history.record(.init(route: .relay, latency: "30ms", relayRegion: "hkg"), at: date)
        #expect(history.total == 3)
        #expect(history.timeoutCount == 1)
        #expect(history.timeoutRate == 1.0 / 3.0)
        #expect(history.average == 20)
        #expect(history.directRate == 0.5)
        #expect(history.jitter == nil)
        #expect(history.currentRegion == "hkg")
        #expect(history.samples == [10, nil, 30])
        history.record(.init(route: .unknown, latency: "40ms"), at: date)
        #expect(history.jitter == 10)
        #expect(history.directRate == 1.0 / 3.0)
        let report = TailscaleDiagnostics.report(history, result: .noConnection)
        #expect(!report.contains("100.1.2.3"))
        #expect(!report.contains("peer"))
        #expect(!report.contains("pong from"))
        let empty = TailscaleProbeHistory(updatedAt: date)
        #expect(empty.timeoutRate == nil && empty.directRate == nil && empty.jitter == nil)
        #expect(TailscaleCLI.decodePing("pong from peer via DERP(hkg) in 2ms")?.relayRegion == "hkg")
        #expect(TailscaleCLI.decodePing("pong from peer via DERP(secret.example) in 2ms")?.relayRegion == nil)
    }

    @Test func diagnosticsDiscardInvalidRegionsAndDoNotShowStaleRepliesAfterCLIError() {
        let ping = TailscaleProbe(route: .relay, latency: "16ms", relayRegion: "hkg")
        for route in ["a@b.c", "device.local", "100.1.2.3", "hkg\nextra", String(repeating: "a", count: 33)] {
            #expect(TailscaleProbe(route: .relay, latency: "1ms", relayRegion: route).relayRegion == nil)
        }
        #expect(TailscaleProbe(route: .direct, latency: "1ms", relayRegion: "hkg").relayRegion == nil)
        var history = TailscaleProbeHistory(updatedAt: .distantPast)
        history.record(ping, at: .distantPast)
        history.record(.init(route: .direct, latency: "4ms"), at: .distantPast)
        history.record(ping, at: .distantPast)
        #expect(history.jitter == 12)
        #expect(!TailscaleDiagnostics.report(history, result: .failed(.commandFailed)).contains("hkg"))
        #expect(TailscaleDiagnostics.ratio(0, of: 0, rate: nil) == "—")
    }

    @Test func rejectsMissingAndDuplicateStableIDs() throws {
        let json = #"{"BackendState":"Running","Peer":{"a":{"ID":"same"},"b":{"ID":"same"}}}"#
        #expect(throws: TailscaleError.invalidResponse) { try TailscaleCLI.decodeDevices(Data(json.utf8)) }
    }
}
private actor PingGate {
    private var continuation: CheckedContinuation<TailscaleCommandResult, Never>?
    func wait(signal: AsyncStream<Void>.Continuation) async -> TailscaleCommandResult {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            signal.yield()
        }
    }
    func release() {
        continuation?.resume(returning: .init(exitCode: 0, stdout: "pong from peer via 192.0.2.1:1234 in 1ms"))
        continuation = nil
    }
}

private actor DeviceDaemon {
    private(set) var calls: [[String]] = []
    func response(_ args: [String]) -> TailscaleCommandResult {
        calls.append(args)
        switch args {
        case ["status", "--json", "--peers=false"]: return .init(exitCode: 0, stdout: #"{"BackendState":"Running"}"#)
        case ["status", "--json"]: return .init(exitCode: 0, stdout: #"{"BackendState":"Running","Peer":{"key":{"ID":"peer","TailscaleIPs":["100.1.2.3"]}}}"#)
        case ["switch", "--list", "--json"]: return .init(exitCode: 0, stdout: #"[{"id":"account","tailnet":"example","account":"a@example.com","selected":true}]"#)
        case let args where args.first == "ping": return .init(exitCode: 1, stdout: "pong from peer (100.1.2.3) via DERP(sfo) in 12ms")
        default: return .init(exitCode: 1)
        }
    }
}
#endif
