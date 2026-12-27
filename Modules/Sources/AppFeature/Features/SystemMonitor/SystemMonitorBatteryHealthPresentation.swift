import Foundation
import SystemMonitor

struct SystemMonitorBatteryPowerPoint: Equatable, Sendable {
    let timestamp: Date
    let watts: Double
    let segment: Int
}

enum SystemMonitorBatteryHealthPresentation {
    static func powerText(_ watts: Double, locale: Locale = SystemMonitorBatteryPresentation.appLocale) -> String {
        guard abs(watts) >= 0.05 else { return "0 W" }
        let sign = watts > 0 ? "+" : "-"
        return sign + number(abs(watts), locale: locale) + " W"
    }

    static func temperatureText(_ celsius: Double, locale: Locale = SystemMonitorBatteryPresentation.appLocale) -> String {
        number(abs(celsius) < 0.05 ? 0 : celsius, locale: locale) + " °C"
    }

    static func adapterText(_ watts: Double, locale: Locale = SystemMonitorBatteryPresentation.appLocale) -> String {
        number(watts, locale: locale) + " W"
    }

    private static func number(_ value: Double, locale: Locale) -> String {
        String(format: "%.1f", locale: locale, value)
    }

    static func powerPoints(history: SystemMonitorHistory) -> [SystemMonitorBatteryPowerPoint] {
        var result: [SystemMonitorBatteryPowerPoint] = []
        var broken = false
        var previous: Date?
        var segment = 0
        for (index, snapshot) in history.snapshots.enumerated() {
            if history.segmentStartIndices.contains(index) { broken = true }
            guard let watts = snapshot.battery?.value?.health?.netPowerWatts, watts.isFinite else {
                broken = true
                previous = nil
                continue
            }
            if let previous {
                let elapsed = snapshot.timestamp.timeIntervalSince(previous)
                if elapsed <= 0 || elapsed > 5 || !elapsed.isFinite { broken = true }
            }
            if broken && !result.isEmpty { segment += 1 }
            result.append(.init(timestamp: snapshot.timestamp, watts: watts, segment: segment))
            previous = snapshot.timestamp
            broken = false
        }
        return result
    }

    static func currentPowerPointIndex(
        history: SystemMonitorHistory, points: [SystemMonitorBatteryPowerPoint]
    ) -> Int? {
        guard let watts = history.snapshots.last?.battery?.value?.health?.netPowerWatts, watts.isFinite else {
            return nil
        }
        return points.indices.last
    }

    static func powerDomain(points: [SystemMonitorBatteryPowerPoint]) -> ClosedRange<Double> {
        let values = points.map(\.watts).filter(\.isFinite)
        let lower = min(values.min() ?? 0, 0)
        let upper = max(values.max() ?? 0, 0)
        guard lower != 0 || upper != 0 else { return -1...1 }
        // Keep the zero tick centered across direction changes and on the edge for one-way flow.
        let peak = max(abs(lower), upper)
        let step: Double = peak <= 10 ? 1 : (peak <= 30 ? 2 : 10)
        let rounded = (peak / step).rounded(.up) * step
        let limit = rounded.isFinite ? max(1, peak, rounded) : peak
        return (lower < 0 ? -limit : 0)...(upper > 0 ? limit : 0)
    }
}
