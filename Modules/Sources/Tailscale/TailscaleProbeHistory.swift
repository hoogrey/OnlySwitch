#if os(macOS)
import Foundation

extension TailscaleProbe {
    // A slow pong is still a reply. This threshold only affects its label.
    var isHighLatency: Bool { milliseconds.map { $0 >= 1_000 } ?? false }

    var milliseconds: Double? {
        let units: [(String, Double)] = [
            ("ms", 1), ("µs", 0.001), ("us", 0.001), ("ns", 0.000001), ("s", 1_000)
        ]
        guard let (suffix, factor) = units.first(where: { latency.hasSuffix($0.0) }),
              let value = Double(latency.dropLast(suffix.count)), value >= 0,
              (value * factor).isFinite else { return nil }
        return value * factor
    }
}

struct TailscaleProbeHistory: Equatable, Sendable {
    static let capacity = 30
    private(set) var results: [TailscaleProbe?] = []
    private(set) var updatedAt: Date
    var samples: [Double?] { results.map { $0?.milliseconds } }

    init(updatedAt: Date) { self.updatedAt = updatedAt }

    // Only completed probes enter the window; a timeout breaks the graph.
    mutating func record(_ probe: TailscaleProbe?, at date: Date) {
        updatedAt = date
        if results.count == Self.capacity { results.removeFirst() }
        results.append(probe)
    }

    var total: Int { results.count }
    var timeoutCount: Int { results.filter { $0 == nil }.count }
    var replyCount: Int { total - timeoutCount }
    var directCount: Int { results.compactMap { $0 }.filter { $0.route == .direct }.count }
    var timeoutRate: Double? { total == 0 ? nil : Double(timeoutCount) / Double(total) }
    var directRate: Double? { replyCount == 0 ? nil : Double(directCount) / Double(replyCount) }
    var current: Double? { results.last.flatMap { $0?.milliseconds } }
    var currentRegion: String? { results.last.flatMap { $0?.relayRegion } }
    private var replies: [Double] { samples.compactMap { $0 } }
    var minimum: Double? { replies.min() }
    var maximum: Double? { replies.max() }
    var average: Double? {
        let values = replies
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
    // Adjacent successful probes only; a timeout interrupts the sequence.
    private var adjacentDifferences: [Double] {
        let values = samples
        return zip(values, values.dropFirst()).compactMap { a, b -> Double? in
            guard let a, let b else { return nil }
            return abs(a - b)
        }
    }
    var jitterPairCount: Int { adjacentDifferences.count }
    var jitter: Double? {
        let differences = adjacentDifferences
        return differences.isEmpty ? nil : differences.reduce(0, +) / Double(differences.count)
    }
}
#endif
