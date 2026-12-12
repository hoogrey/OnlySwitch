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
        #expect(TailscaleCLI.decodePing("pong from device (100.1.2.3) via DERP(sfo) in 12ms") == .init(route: .relay, latency: "12ms"))
        #expect(TailscaleCLI.decodePing("pong from device (100.1.2.3) via 192.0.2.1:1234 in 3ms") == .init(route: .direct, latency: "3ms"))
        #expect(TailscaleCLI.decodePing("no reply; preferred DERP(sfo)") == nil)
        #expect(TailscaleCLI.decodePing("pong from device via mystery in 3ms") == .init(route: .unknown, latency: "3ms"))
        #expect(TailscaleCLI.decodePing("pong from device via DERP(sfo) in 12ms\npong from device via 192.0.2.1:1234 in 3ms") == .init(route: .direct, latency: "3ms"))
    }
    @Test func probeUsesReadOnlyCommandsAndAcceptsRelayPongOnNonzeroExit() async throws {
        let daemon = DeviceDaemon()
        let coordinator = TailscaleCoordinator(candidates: [URL(fileURLWithPath: "/fixture")], exists: { _ in true }, run: { _, args, _, _ in await daemon.response(args) })
        let result = try await coordinator.probe(accountID: "account", deviceID: "peer")
        #expect(result == .init(route: .relay, latency: "12ms"))
        let calls = await daemon.calls
        #expect(calls.contains(["ping", "--c", "3", "--timeout", "2s", "100.1.2.3"]))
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
        let result = try await silent.probe(accountID: "account", deviceID: "peer")
        #expect(result == nil)
        let invalid = coordinator(reply: "unknown command")
        await #expect(throws: TailscaleError.commandFailed) {
            try await invalid.probe(accountID: "account", deviceID: "peer")
        }
    }

    @Test func probeRejectsChangedAccountBeforeSendingPing() async throws {
        let daemon = DeviceDaemon()
        let coordinator = TailscaleCoordinator(candidates: [URL(fileURLWithPath: "/fixture")], exists: { _ in true }, run: { _, args, _, _ in await daemon.response(args) })
        await #expect(throws: TailscaleError.invalidAccount) { try await coordinator.probe(accountID: "other", deviceID: "peer") }
        #expect(!(await daemon.calls).contains { $0.first == "ping" })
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
        case ["ping", "--c", "3", "--timeout", "2s", "100.1.2.3"]: return .init(exitCode: 1, stdout: "pong from peer (100.1.2.3) via DERP(sfo) in 12ms")
        default: return .init(exitCode: 1)
        }
    }
}
#endif
