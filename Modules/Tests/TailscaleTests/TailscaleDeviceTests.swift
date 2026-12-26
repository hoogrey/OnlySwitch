#if os(macOS)
import Foundation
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
        let coordinator = TailscaleCoordinator(candidates: [URL(fileURLWithPath: "/fixture")], exists: { _ in true }, run: { _, args, _, _ in await daemon.response(args) })
        let result = try await coordinator.probe(accountID: "account", deviceID: "peer", expectedAddress: "100.1.2.3")
        #expect(result == .init(route: .relay, latency: "12ms", relayRegion: "sfo"))
        let calls = await daemon.calls
        #expect(calls.contains(["ping", "--c", "1", "--timeout", "1s", "100.1.2.3"]))
        #expect(!calls.contains { ["up", "down", "set", "login", "logout"].contains($0.first ?? "") })
    }
    @Test func noResponseIsDifferentFromMalformedOutput() async throws {
        func coordinator(reply: String) -> TailscaleCoordinator {
            let daemon = DeviceDaemon()
            return TailscaleCoordinator(candidates: [URL(fileURLWithPath: "/fixture")], exists: { _ in true },
                                         run: { _, args, _, _ in
                if args.first == "ping" { return .init(exitCode: 1, stderr: reply) }
                return await daemon.response(args)
            })
        }
        let silent = coordinator(reply: "no reply")
        let result = try await silent.probe(accountID: "account", deviceID: "peer", expectedAddress: "100.1.2.3")
        #expect(result == nil)
        let invalid = coordinator(reply: "unknown command")
        await #expect(throws: TailscaleError.commandFailed) {
            try await invalid.probe(accountID: "account", deviceID: "peer", expectedAddress: "100.1.2.3")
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
private actor DeviceDaemon {
    private(set) var calls: [[String]] = []
    func response(_ args: [String]) -> TailscaleCommandResult {
        calls.append(args)
        switch args {
        case ["status", "--json", "--peers=false"]: return .init(exitCode: 0, stdout: #"{"BackendState":"Running"}"#)
        case ["status", "--json"]: return .init(exitCode: 0, stdout: #"{"BackendState":"Running","Peer":{"key":{"ID":"peer","TailscaleIPs":["100.1.2.3"]}}}"#)
        case ["switch", "--list", "--json"]: return .init(exitCode: 0, stdout: #"[{"id":"account","tailnet":"example","account":"a@example.com","selected":true}]"#)
        case ["ping", "--c", "1", "--timeout", "1s", "100.1.2.3"]: return .init(exitCode: 1, stdout: "pong from peer (100.1.2.3) via DERP(sfo) in 12ms")
        default: return .init(exitCode: 1)
        }
    }
}
#endif
