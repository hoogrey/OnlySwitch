#if os(macOS)
import Foundation

public struct TailscaleDevice: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let ipAddress: String?
    public let online: Bool?

    static func pinTarget(in devices: [Self], pinnedIDs: Set<String>, unpin: Bool) -> String? {
        devices.first { pinnedIDs.contains($0.id) == unpin }?.id
    }
}

public struct TailscaleProbe: Equatable, Sendable {
    public enum Route: Equatable, Sendable {
        case direct, relay, unknown
        var localizationKey: String {
            switch self {
            case .direct: "Tailscale Direct"
            case .relay: "Tailscale Relayed"
            case .unknown: "Tailscale Unknown"
            }
        }
    }
    public let route: Route
    public let latency: String
    public let relayRegion: String?

    public init(route: Route, latency: String, relayRegion: String? = nil) {
        self.route = route
        self.latency = latency
        if route == .relay, let relayRegion, (1...32).contains(relayRegion.utf8.count),
           relayRegion.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }) {
            self.relayRegion = relayRegion
        } else {
            self.relayRegion = nil
        }
    }
}

/// The exact read-only probe accepted by the runner's early-completion path.
enum TailscalePingCommand {
    static func arguments(address: String) -> [String] {
        ["ping", "--c", "1", "--timeout", "3s", "--until-direct=false", address]
    }

    static func matches(_ arguments: [String]) -> Bool {
        guard arguments.first == "ping", let address = arguments.last,
              TailscaleConnection.validatedIPAddress(address) != nil else { return false }
        return arguments == self.arguments(address: address)
    }

    static func reply(from result: TailscaleCommandResult, address: String) throws -> TailscaleProbe? {
        let failure: TailscaleError = result.exitCode == 0 ? .invalidResponse : .commandFailed
        var pong: TailscaleProbe?
        var timedOut = false
        for output in [result.stdout, result.stderr] {
            for line in output.split(whereSeparator: \.isNewline) {
                let text = line.trimmingCharacters(in: .whitespaces)
                if text.isEmpty || text.hasPrefix("Warning: client version ") { continue }
                if let reply = TailscaleCLI.decodePing(text) {
                    pong = reply
                } else if text == "no reply" || text == "ping \"\(address)\" timed out" || text == "ping \(address) timed out" {
                    timedOut = true
                } else if text != "direct connection not established" {
                    throw failure
                }
            }
        }
        // A relay pong may be followed by a nonzero exit or our own early termination.
        // The direct-connection diagnostic on its own is not evidence of a reply.
        if let pong { return pong }
        if timedOut { return nil }
        throw failure
    }
}

public extension TailscaleCLI {
    static func decodeDevices(_ data: Data) throws -> [TailscaleDevice] {
        struct Node: Decodable {
            var ID: String?
            var HostName: String?
            var DNSName: String?
            var TailscaleIPs: [String]?
            var Online: Bool?
        }
        struct Status: Decodable { var BackendState: String; var Peer: [String: Node]? }
        do {
            let status = try JSONDecoder().decode(Status.self, from: data)
            guard status.BackendState == "Running" else { throw TailscaleError.unavailable }
            var ids = Set<String>()
            return try (status.Peer ?? [:]).values.map { node in
                guard let id = node.ID, !id.isEmpty, id.utf8.count <= 1024,
                      !id.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }), ids.insert(id).inserted else {
                    throw TailscaleError.invalidResponse
                }
                let addresses = (node.TailscaleIPs ?? []).compactMap(TailscaleConnection.validatedIPAddress)
                let address = addresses.first(where: { !$0.contains(":") }) ?? addresses.first
                let name = node.HostName.flatMap { $0.isEmpty ? nil : $0 } ?? node.DNSName.flatMap { $0.isEmpty ? nil : $0 } ?? id
                return TailscaleDevice(id: id, name: name, ipAddress: address, online: node.Online)
            }
        } catch let error as TailscaleError { throw error }
        catch { throw TailscaleError.invalidResponse }
    }

    static func decodePing(_ output: String) -> TailscaleProbe? {
        // Only a completed pong is evidence of a path; status.Relay is a preference.
        for line in output.split(whereSeparator: \.isNewline).reversed() {
            let text = String(line)
            guard text.hasPrefix("pong from "), let via = text.range(of: " via ", options: .backwards),
                  let duration = text.range(of: " in ", options: .backwards), via.upperBound < duration.lowerBound else { continue }
            let path = String(text[via.upperBound..<duration.lowerBound])
            let latency = String(text[duration.upperBound...]).trimmingCharacters(in: .whitespaces)
            guard !path.isEmpty, latency.range(of: #"^[0-9]+(?:\.[0-9]+)?(?:ns|µs|us|ms|s)$"#, options: .regularExpression) != nil,
                  TailscaleProbe(route: .unknown, latency: latency).milliseconds != nil else { continue }
            if path.hasPrefix("DERP("), path.hasSuffix(")") {
                let region = String(path.dropFirst(5).dropLast())
                let probe = TailscaleProbe(route: .relay, latency: latency, relayRegion: region)
                if probe.relayRegion != nil { return probe }
            }
            if let separator = path.lastIndex(of: ":"), let port = UInt16(path[path.index(after: separator)...]), port > 0 {
                let host = String(path[..<separator]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                if TailscaleConnection.validatedIPAddress(host) != nil {
                    return .init(route: .direct, latency: latency)
                }
            }
            // A successful reply may describe a newer path, such as a peer relay.
            return .init(route: .unknown, latency: latency)
        }
        return nil
    }
}
#endif
