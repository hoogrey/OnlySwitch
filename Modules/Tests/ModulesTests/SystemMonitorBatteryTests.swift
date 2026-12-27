import Foundation
import OnlyControl
import RemoteCore
import Testing

struct SystemMonitorBatteryTests {
    private let english = Locale(identifier: "en_US")

    @Test func snapshotWithoutABatteryKeyDecodesAsNil() throws {
        let data = try JSONEncoder().encode(SystemMonitorSnapshot(timestamp: Date(timeIntervalSince1970: 1)))
        #expect(String(decoding: data, as: UTF8.self).contains("battery") == false)
        #expect(try JSONDecoder().decode(SystemMonitorSnapshot.self, from: data).battery == nil)
    }

    @Test func existingRemoteSnapshotDoesNotExposeLocalBattery() throws {
        let snapshot = SystemMonitorSnapshot(timestamp: .now, battery: .available(.init(charge: 0.8, state: .charging)))
        let remote = snapshot.withoutBattery()
        #expect(remote.battery == nil)
        #expect(!String(decoding: try JSONEncoder().encode(remote), as: UTF8.self).contains("battery"))
    }

    @Test(arguments: [
        MetricAvailability<SystemMonitorBattery>.unavailable,
        .available(.init(charge: 0.8, state: .charging, minutesRemaining: 80)),
    ])
    func batteryRoundTripsInARemoteMessage(battery: MetricAvailability<SystemMonitorBattery>) throws {
        let message = RemoteMessage.systemMonitorSnapshot(.init(timestamp: Date(timeIntervalSince1970: 1), battery: battery))
        #expect(try JSONDecoder().decode(RemoteMessage.self, from: JSONEncoder().encode(message)) == message)
    }

    @Test func healthStaysLocalAndOldPayloadsRemainCompatible() throws {
        let health = SystemMonitorBatteryHealth(estimatedMaximumCapacity: 1, cycleCount: 19)
        let old = SystemMonitorBattery(charge: 0.8, state: .charging)
        #expect(old.health == nil)
        let battery = SystemMonitorBattery(charge: 0.8, state: .charging, minutesRemaining: 30, health: health)
        let data = try JSONEncoder().encode(battery)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["health"] == nil)
        let decoded = try JSONDecoder().decode(SystemMonitorBattery.self, from: data)
        #expect(decoded.health == nil)
        #expect(decoded.charge == battery.charge)
        #expect(decoded.state == battery.state)
        #expect(decoded.minutesRemaining == battery.minutesRemaining)
        let future = Data(#"{"charge":0.8,"state":"charging","minutesRemaining":30,"health":{"cycleCount":99}}"#.utf8)
        #expect(try JSONDecoder().decode(SystemMonitorBattery.self, from: future) == decoded)
    }

    @Test func healthRejectsInvalidValuesAndPreservesRealZero() {
        let invalid = SystemMonitorBatteryHealth(estimatedMaximumCapacity: .nan, cycleCount: -1, netPowerWatts: .infinity, adapterPowerWatts: 0, temperatureCelsius: -.infinity)
        #expect(invalid == SystemMonitorBatteryHealth())
        let bounded = SystemMonitorBatteryHealth(estimatedMaximumCapacity: 1.2, cycleCount: 0, netPowerWatts: 0, adapterPowerWatts: 65, temperatureCelsius: -2)
        #expect(bounded.estimatedMaximumCapacity == 1)
        #expect(bounded.cycleCount == 0)
        #expect(bounded.netPowerWatts == 0)
        #expect(bounded.adapterPowerWatts == 65)
        #expect(bounded.temperatureCelsius == -2)
        #expect(SystemMonitorBatteryHealth(estimatedMaximumCapacity: -1, netPowerWatts: -12).estimatedMaximumCapacity == 0)
        #expect(SystemMonitorBatteryHealth(netPowerWatts: -12).netPowerWatts == -12)
    }

    @Test func aStateFromANewerMacDecodesAsUnknown() throws {
        let json = Data(#"{"charge":0.05,"state":"limited","minutesRemaining":30}"#.utf8)
        let battery = try JSONDecoder().decode(SystemMonitorBattery.self, from: json)
        #expect(battery == .init(charge: 0.05, state: .unknown))
        #expect(battery.stateTitleKey == nil)
        #expect(battery.isLow == false)
    }

    @Test(arguments: [-1, 0, 65_535])
    func impossibleTimesAreDropped(minutes: Int) {
        let battery = SystemMonitorBattery(charge: 0.5, state: .discharging, minutesRemaining: minutes)
        #expect(battery.minutesRemaining == nil)
        #expect(battery.durationText(locale: english) == nil)
    }

    @Test(arguments: [SystemMonitorBattery.State.full, .pluggedIn, .unknown])
    func onlyChargingAndDischargingHaveATime(state: SystemMonitorBattery.State) {
        #expect(SystemMonitorBattery(charge: 1, state: state, minutesRemaining: 60).minutesRemaining == nil)
    }

    @Test func durationsAreCompact() {
        #expect(SystemMonitorBattery(charge: 0.5, state: .discharging, minutesRemaining: 155).durationText(locale: english) == "2h 35m")
        #expect(SystemMonitorBattery(charge: 0.5, state: .charging, minutesRemaining: 5).durationText(locale: english) == "5m")
    }

    @Test func lowMeansNearlyEmptyAndOnBattery() {
        #expect(SystemMonitorBattery(charge: 0.1, state: .discharging).isLow)
        #expect(SystemMonitorBattery(charge: 0.11, state: .discharging).isLow == false)
        #expect(SystemMonitorBattery(charge: 1, state: .discharging).isLow == false)
        for state in [SystemMonitorBattery.State.charging, .pluggedIn, .full, .unknown] {
            #expect(SystemMonitorBattery(charge: 0.02, state: state).isLow == false)
        }
    }

    @Test func chargeIsBoundedAndSymbolsFollowIt() {
        #expect(SystemMonitorBattery(charge: 1.4, state: .full).charge == 1)
        #expect(SystemMonitorBattery(charge: .nan, state: .full).charge == 0)
        #expect(SystemMonitorBattery(charge: 0.05, state: .discharging).symbolName == "battery.0percent")
        #expect(SystemMonitorBattery(charge: 0.5, state: .pluggedIn).symbolName == "battery.50percent")
        #expect(SystemMonitorBattery(charge: 0.05, state: .charging).symbolName == "battery.100percent.bolt")
    }

    @Test func preferencesSkipMetricsFromANewerVersion() throws {
        let json = Data(#"{"enabledPanelMetrics":["cpu","fan"],"menuBarMetrics":["fan","disk"],"refreshInterval":2,"isCompactMode":true}"#.utf8)
        let preferences = try JSONDecoder().decode(SystemMonitorPreferences.self, from: json)
        #expect(preferences == .init(enabledPanelMetrics: [.cpu], menuBarMetrics: [.disk], refreshInterval: 2, isCompactMode: true))
    }

    @Test func macStringsAreTranslatedInEveryLanguage() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: repository.appending(path: "Localization/Localizable.xcstrings"))
        let catalog = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        let languages = ["cs", "de", "en", "es", "fil", "fr", "hr", "it", "ja", "ko", "nl", "pl", "pt-BR", "ru", "sk", "so", "tr", "uk", "zh-Hans", "zh-Hant"]
        for key in [
            "Battery", "Battery %@", "Charging", "On Battery", "Charged", "Not Charging", "%@ remaining", "%@ until full",
            "Battery Health", "Estimated Maximum Capacity", "Cycle Count", "Net Battery Power", "Adapter Power",
            "Battery Temperature", "Battery power history", "Positive values mean charging, negative values mean discharging.",
            "Power reported by the adapter, not the current draw.", "Sampling gaps compressed",
        ] {
            let entry = try #require(strings[key], "Missing \(key)")
            #expect(entry["extractionState"] as? String == "manual")
            let localizations = try #require(entry["localizations"] as? [String: [String: Any]])
            for language in languages {
                let unit = localizations[language]?["stringUnit"] as? [String: String]
                let value = unit?["value"] ?? ""
                #expect(unit?["state"] == "translated" && value.isEmpty == false, "\(key) [\(language)]")
                #expect(value.contains("%@") == key.contains("%@"), "\(key) [\(language)]")
            }
        }
    }

    @Test func statusMetricsMatchTheSystemMonitor() {
        // SystemStatusModuleView converts by raw value and falls back to CPU.
        #expect(OnlyControlStatusMetric.allCases.map(\.rawValue) == SystemMonitorMetric.allCases.map(\.rawValue))
        #expect(SystemMonitorMetric.allCases.last == .battery)
        #expect(SystemMonitorMetric.battery.supportsDisclosure)
    }

    @Test func batteryIsOfferedOnlyWhenTheMacReportsOne() {
        let desktop = SystemMonitorSnapshot(timestamp: .now)
        let laptop = SystemMonitorSnapshot(timestamp: .now, battery: .unavailable)
        #expect(SystemMonitorMetric.allCases.filter(desktop.offers) == [.cpu, .gpu, .memory, .disk, .network])
        #expect(SystemMonitorMetric.allCases.allSatisfy(laptop.offers))
        let preferences = SystemMonitorPreferences(enabledPanelMetrics: [.battery, .cpu])
        #expect(preferences.panelMetrics(for: desktop) == [.cpu])
        #expect(preferences.panelMetrics(for: laptop) == [.cpu, .battery])
    }

    @Test func criticalIsInvertedForTheBattery() {
        func snapshot(_ charge: Double, _ state: SystemMonitorBattery.State) -> SystemMonitorSnapshot {
            .init(timestamp: .now, cpuUsage: .available(0.95), battery: .available(.init(charge: charge, state: state)))
        }
        #expect(snapshot(1, .discharging).isCritical(.battery) == false)
        #expect(snapshot(0.08, .discharging).isCritical(.battery))
        #expect(snapshot(0.08, .charging).isCritical(.battery) == false)
        #expect(snapshot(0.08, .charging).isCritical(.cpu))
        #expect(snapshot(0.08, .charging).fraction(of: .battery) == 0.08)
        #expect(snapshot(0.08, .charging).fraction(of: .network) == nil)
    }
}
