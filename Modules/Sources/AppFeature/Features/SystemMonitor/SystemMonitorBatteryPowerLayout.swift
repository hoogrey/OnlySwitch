import Foundation

/// Keeps sample order and one time scale for all measured intervals. Coordinates are relative to the plot.
struct SystemMonitorBatteryPowerLayout: Equatable, Sendable {
    let xPositions: [Double]
    let gaps: [ClosedRange<Double>]
    let segments: [Range<Int>]

    static func make(points: [SystemMonitorBatteryPowerPoint], plotWidth: Double) -> Self {
        let width = plotWidth.isFinite ? max(0, plotWidth) : 0
        guard !points.isEmpty else { return .init(xPositions: [], gaps: [], segments: []) }
        guard points.count > 1 else { return .init(xPositions: [width / 2], gaps: [], segments: [0..<1]) }

        var segments: [Range<Int>] = []
        var start = 0
        for index in 1..<points.count where points[index].segment != points[index - 1].segment {
            segments.append(start..<index)
            start = index
        }
        segments.append(start..<points.count)

        let durations = segments.map { range -> Double in
            let first = points[range.lowerBound].timestamp.timeIntervalSince1970
            let last = points[range.upperBound - 1].timestamp.timeIntervalSince1970
            let duration = last - first
            return first.isFinite && last.isFinite && duration.isFinite ? max(0, duration) : 0
        }
        let total = durations.reduce(0, +)
        // A pause occupies at most 12 points. Together all pauses get at most a fifth of the plot.
        let gapWidth = min(12, width * 0.2 / Double(max(1, segments.count - 1)))
        if !total.isFinite || total == 0 {
            // With only isolated samples there is no measured time to scale. Space the dots evenly.
            let positions = points.indices.map { width * (Double($0) / Double(points.count - 1)) }
            let gaps = segments.dropFirst().map { range -> ClosedRange<Double> in
                let left = positions[range.lowerBound - 1]
                let midpoint = left + (positions[range.lowerBound] - left) / 2
                return max(0, midpoint - gapWidth / 2)...min(width, midpoint + gapWidth / 2)
            }
            return .init(xPositions: positions, gaps: gaps, segments: segments)
        }

        let available = max(0, width - gapWidth * Double(segments.count - 1))
        var positions = Array(repeating: 0.0, count: points.count)
        var gaps: [ClosedRange<Double>] = []
        var cursor = 0.0
        for (segmentIndex, range) in segments.enumerated() {
            let duration = durations[segmentIndex]
            let segmentWidth = available * (duration / total)
            let first = points[range.lowerBound].timestamp.timeIntervalSince1970
            var previous = cursor
            for index in range {
                let elapsed = points[index].timestamp.timeIntervalSince1970 - first
                let fraction = duration > 0 && elapsed.isFinite ? min(1, max(0, elapsed / duration)) : 0
                let position = min(width, max(previous, cursor + segmentWidth * fraction))
                positions[index] = position
                previous = position
            }
            cursor = min(width, cursor + segmentWidth)
            if segmentIndex < segments.count - 1 {
                let end = min(width, cursor + gapWidth)
                gaps.append(cursor...end)
                cursor = end
            }
        }
        return .init(xPositions: positions, gaps: gaps, segments: segments)
    }
}
