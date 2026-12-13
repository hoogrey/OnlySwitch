#if os(macOS)
import Foundation

extension TailscaleProbe {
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
    private(set) var samples: [Double?] = []
    private(set) var updatedAt: Date

    init(updatedAt: Date) { self.updatedAt = updatedAt }

    // A missing reply leaves a gap in the graph and never counts as zero latency.
    mutating func record(_ probe: TailscaleProbe?, at date: Date) {
        updatedAt = date
        if samples.count == Self.capacity { samples.removeFirst() }
        samples.append(probe?.milliseconds)
    }

    private var replies: [Double] { samples.compactMap { $0 } }
    var minimum: Double? { replies.min() }
    var maximum: Double? { replies.max() }
    var average: Double? {
        let values = replies
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}
#endif
