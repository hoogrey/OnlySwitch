import Foundation
import SystemMonitor
import Testing
@testable import AppFeature

struct SystemMonitorBatteryHealthPresentationTests {
    private let english = Locale(identifier: "en_US")
    private let german = Locale(identifier: "de_DE")

    @Test func formatsSignedPowerAndAvoidsNegativeZero() {
        #expect(SystemMonitorBatteryHealthPresentation.powerText(12, locale: english) == "+12.0 W")
        #expect(SystemMonitorBatteryHealthPresentation.powerText(-12, locale: english) == "-12.0 W")
        #expect(SystemMonitorBatteryHealthPresentation.powerText(0, locale: english) == "0 W")
        #expect(SystemMonitorBatteryHealthPresentation.powerText(-0.01, locale: english) == "0 W")
        #expect(SystemMonitorBatteryHealthPresentation.powerText(12.5, locale: german) == "+12,5 W")
    }

    @Test func formatsTemperatureAndAdapterUsingLocale() {
        #expect(SystemMonitorBatteryHealthPresentation.temperatureText(29.5, locale: english) == "29.5 °C")
        #expect(SystemMonitorBatteryHealthPresentation.temperatureText(29.5, locale: german) == "29,5 °C")
        #expect(SystemMonitorBatteryHealthPresentation.adapterText(67.5, locale: english) == "67.5 W")
        #expect(SystemMonitorBatteryHealthPresentation.adapterText(67.5, locale: german) == "67,5 W")
    }

    @Test func missingValuesAndExplicitBreaksSplitSegments() {
        var history = SystemMonitorHistory()
        history.append(snapshot(0, watts: -12))
        history.append(snapshot(1, watts: nil))
        history.append(snapshot(2, watts: 8))
        history.markDiscontinuity()
        history.append(snapshot(3, watts: 0))
        #expect(SystemMonitorBatteryHealthPresentation.powerPoints(history: history) == [
            .init(timestamp: date(0), watts: -12, segment: 0),
            .init(timestamp: date(2), watts: 8, segment: 1),
            .init(timestamp: date(3), watts: 0, segment: 2),
        ])
    }

    @Test func missingBatteryAndNonfiniteReadingsSplitSegments() {
        var history = SystemMonitorHistory()
        history.append(snapshot(0, watts: 1))
        history.append(SystemMonitorSnapshot(timestamp: date(1), battery: .unavailable))
        history.append(snapshot(2, watts: 2))
        history.append(snapshot(3, watts: .infinity))
        history.append(snapshot(4, watts: 3))
        #expect(SystemMonitorBatteryHealthPresentation.powerPoints(history: history).map(\.segment) == [0, 1, 2])
    }

    @Test func nonIncreasingTimestampsAndLongGapsSplitSegments() {
        var history = SystemMonitorHistory()
        history.append(snapshot(10, watts: 1))
        history.append(snapshot(10, watts: 2))
        history.append(snapshot(9, watts: 3))
        history.append(snapshot(14, watts: 4))
        history.append(snapshot(20, watts: 5))
        let points = SystemMonitorBatteryHealthPresentation.powerPoints(history: history)
        #expect(points.map(\.watts) == [1, 2, 3, 4, 5])
        #expect(points.map(\.segment) == [0, 1, 2, 2, 3])
    }

    @Test func explicitBreakDistinguishesSamplesWithIdenticalTimestamps() {
        var history = SystemMonitorHistory()
        history.append(snapshot(10, watts: 1))
        history.markDiscontinuity()
        history.append(snapshot(10, watts: 2))
        history.append(snapshot(11, watts: 3))
        #expect(SystemMonitorBatteryHealthPresentation.powerPoints(history: history).map(\.segment) == [0, 1, 1])
    }

    @Test(arguments: [[-12.0, 8.0], [3.0, 8.0], [-8.0, -3.0]])
    func domainIncludesZeroAndAllReadings(values: [Double]) {
        let points = values.enumerated().map { index, value in
            SystemMonitorBatteryPowerPoint(timestamp: date(index), watts: value, segment: 0)
        }
        let domain = SystemMonitorBatteryHealthPresentation.powerDomain(points: points)
        #expect(domain.contains(0))
        for value in values { #expect(domain.contains(value)) }
        #expect(domain.lowerBound < domain.upperBound)
    }

    @Test func emptyAndZeroDomainsAreStable() {
        #expect(SystemMonitorBatteryHealthPresentation.powerDomain(points: []) == -1...1)
        let zero = SystemMonitorBatteryPowerPoint(timestamp: date(0), watts: 0, segment: 0)
        #expect(SystemMonitorBatteryHealthPresentation.powerDomain(points: [zero]) == -1...1)
    }

    @Test func theZeroAxisStaysCenteredWhenDirectionChanges() {
        var history = SystemMonitorHistory()
        history.append(snapshot(1, watts: -2.3))
        history.append(snapshot(2, watts: 9))
        let points = SystemMonitorBatteryHealthPresentation.powerPoints(history: history)
        let domain = SystemMonitorBatteryHealthPresentation.powerDomain(points: points)
        #expect(domain.upperBound == -domain.lowerBound)
        #expect(domain.upperBound >= 9)
        #expect(domain.upperBound <= 12)
    }

    @Test func historyKeepsOnlyTheMostRecentSixtySamples() {
        var history = SystemMonitorHistory()
        for index in 0...60 { history.append(snapshot(index, watts: Double(index))) }
        let points = SystemMonitorBatteryHealthPresentation.powerPoints(history: history)
        #expect(points.count == 60)
        #expect(points.first?.timestamp == date(1))
        #expect(points.last?.watts == 60)
    }

    private func date(_ second: Int) -> Date { Date(timeIntervalSince1970: Double(second)) }

    private func snapshot(_ second: Int, watts: Double?) -> SystemMonitorSnapshot {
        SystemMonitorSnapshot(timestamp: date(second), battery: .available(
            SystemMonitorBattery(charge: 0.8, state: .charging,
                                 health: .init(netPowerWatts: watts))
        ))
    }
}
