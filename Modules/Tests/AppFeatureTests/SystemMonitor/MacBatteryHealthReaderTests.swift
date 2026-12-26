import ComposableArchitecture
import Foundation
import IOKit.ps
import SystemMonitor
import Testing
@testable import AppFeature

struct MacBatteryHealthReaderTests {
    @Test func invalidRootValuesDoNotHideValidNestedMeasurements() throws {
        let reader = MacBatteryHealthReader(registryProperties: { [
            "DesignCapacity": 0, "NominalChargeCapacity": -1, "CycleCount": -1,
            "BatteryData": ["DesignCapacity": 5000, "NominalChargeCapacity": 4250, "CycleCount": 21],
            "Voltage": 12000, "InstantAmperage": Int64.min, "Amperage": -500
        ] })
        let health = try #require(reader.read())
        #expect(health.estimatedMaximumCapacity == 0.85)
        #expect(health.cycleCount == 21)
        #expect(health.netPowerWatts == -6)
    }

    @Test func missingRegistryPreservesChargeAndSkipsUnavailableFallback() async throws {
        let collector = MacSystemMonitorCollector(
            batteryReader: .init { [MacBatteryReaderTests.source(toEmpty: 100)] },
            batteryHealthReader: .init(registryProperties: { nil }),
            includeBatteryHealth: true, batteryTemperature: { nil }
        )
        let snapshot = await collector.sample(metrics: [.battery])
        let battery = try #require(snapshot.battery?.value)
        #expect(battery.health == nil)
        #expect(battery.charge == 0.8)
        #expect(battery.minutesRemaining == 100)
    }

    @Test func adapterIsIgnoredWhenRegistryReportsDisconnection() {
        let reader = MacBatteryHealthReader(registryProperties: { [
            "ExternalConnected": false, "AdapterDetails": ["Watts": 60]
        ] })
        let source = MacBatteryReaderTests.source(power: kIOPSACPowerValue)
        #expect(reader.read(source: source)?.adapterPowerWatts == nil)
    }

    @Test func readsM5NestedCapacityAndSignedCurrent() throws {
        let reader = MacBatteryHealthReader(registryProperties: { [
            "CycleCount": 19, "BatteryData": ["NominalChargeCapacity": 4778, "DesignCapacity": 4629],
            "Voltage": 12000, "InstantAmperage": NSNumber(value: UInt64(bitPattern: Int64(-1000)))
        ] })
        let health = try #require(reader.read())
        #expect(health.estimatedMaximumCapacity == 1)
        #expect(health.cycleCount == 19)
        #expect(health.netPowerWatts == -12)
    }

    @Test func rootCapacityAndRawFallbackAreInMilliampHours() throws {
        let nominal = MacBatteryHealthReader(registryProperties: { [
            "NominalChargeCapacity": 4000, "AppleRawMaxCapacity": 3000, "DesignCapacity": 5000
        ] })
        #expect(try #require(nominal.read()).estimatedMaximumCapacity == 0.8)
        let raw = MacBatteryHealthReader(registryProperties: { [
            "AppleRawMaxCapacity": 3000, "DesignCapacity": 5000, "MaxCapacity": 100
        ] })
        #expect(try #require(raw.read()).estimatedMaximumCapacity == 0.6)
        let normalized = MacBatteryHealthReader(registryProperties: { [
            "MaxCapacity": 100, "DesignCapacity": 5000, "CycleCount": 0
        ] })
        let health = try #require(normalized.read())
        #expect(health.estimatedMaximumCapacity == nil)
        #expect(health.cycleCount == 0)
    }

    @Test func powerPreservesSignAndZeroAndFallsBackToAmperage() throws {
        let positive = MacBatteryHealthReader(registryProperties: { ["Voltage": 12000, "InstantAmperage": 500] })
        let zero = MacBatteryHealthReader(registryProperties: { ["Voltage": 12000, "InstantAmperage": 0] })
        let negative = MacBatteryHealthReader(registryProperties: { ["Voltage": 12000, "Amperage": Int64(-1000)] })
        #expect(try #require(positive.read()).netPowerWatts == 6)
        #expect(try #require(zero.read()).netPowerWatts == 0)
        #expect(try #require(negative.read()).netPowerWatts == -12)
    }

    @Test func invalidNumericValuesDoNotBecomeReadings() throws {
        let reader = MacBatteryHealthReader(registryProperties: { [
            "CycleCount": true, "NominalChargeCapacity": Double.nan, "DesignCapacity": 0,
            "Voltage": true, "InstantAmperage": 1000, "Temperature": Double.infinity
        ] })
        let value = reader.read()
        #expect(value?.cycleCount == nil)
        #expect(value?.estimatedMaximumCapacity == nil)
        #expect(value?.netPowerWatts == nil)
        #expect(value?.temperatureCelsius == nil)
        let extreme = MacBatteryHealthReader(registryProperties: { [
            "Voltage": 12000, "InstantAmperage": NSNumber(value: UInt64.max)
        ] })
        #expect(try #require(extreme.read()).netPowerWatts == -0.012)
        let none = MacBatteryHealthReader(registryProperties: { nil })
        #expect(none.read() == nil)
    }

    @Test func batterySMCDecodingUsesBatteryBoundsWithoutChangingCPUBounds() {
        let sp78: UInt32 = 0x73703738
        #expect(SMCTemperatureCodec.decodeBattery(dataType: sp78, bytes: [0x05, 0x00]) == 5)
        #expect(SMCTemperatureCodec.decodeBattery(dataType: sp78, bytes: [0xEC, 0x00]) == -20)
        #expect(SMCTemperatureCodec.decodeBattery(dataType: sp78, bytes: [0x64, 0x00]) == 100)
        #expect(SMCTemperatureCodec.decodeBattery(dataType: sp78, bytes: [0xEB, 0x00]) == nil)
        #expect(SMCTemperatureCodec.decodeBattery(dataType: sp78, bytes: [0x65, 0x00]) == nil)
        #expect(SMCTemperatureCodec.decodeBattery(dataType: sp78, bytes: [0x05]) == nil)
        #expect(SMCTemperatureCodec.isPlausible(5) == false)
        #expect(SMCTemperatureCodec.isPlausible(10))
        #expect(SMCTemperatureCodec.isPlausible(125) == false)
    }

    @Test func temperaturesUseTheirSourceUnitsAndRejectImplausibleValues() throws {
        let iops = MacBatteryHealthReader(registryProperties: { ["Temperature": 3000] })
        #expect(try #require(iops.read(source: [kIOPSTemperatureKey: 29])).temperatureCelsius == 29)
        let registry = MacBatteryHealthReader(registryProperties: { ["Temperature": 3050] })
        #expect(try #require(registry.read()).temperatureCelsius == 30.5)
        let invalid = MacBatteryHealthReader(registryProperties: { ["Temperature": 90000, "CycleCount": 1] })
        #expect(try #require(invalid.read()).temperatureCelsius == nil)
    }

    @Test func staleAdapterPowerIsSuppressedOnBattery() throws {
        let reader = MacBatteryHealthReader(registryProperties: {
            ["AdapterDetails": ["Watts": 20], "CycleCount": 1]
        })
        let battery = MacBatteryReaderTests.source()
        #expect(try #require(reader.read(source: battery)).adapterPowerWatts == nil)
        let ac = MacBatteryReaderTests.source(power: kIOPSACPowerValue)
        #expect(try #require(reader.read(source: ac)).adapterPowerWatts == 20)
    }

    @Test func adapterAPIWorksWithoutRegistryAndOnlyReadsOnAC() throws {
        let calls = LockIsolated(0)
        let reader = MacBatteryHealthReader(registryProperties: { nil }, adapterWatts: {
            calls.withValue { $0 += 1 }
            return 96
        })
        #expect(reader.read(source: MacBatteryReaderTests.source()) == nil)
        #expect(calls.value == 0)
        let ac = MacBatteryReaderTests.source(power: kIOPSACPowerValue)
        #expect(try #require(reader.read(source: ac)).adapterPowerWatts == 96)
        #expect(calls.value == 1)
    }

    @Test func collectorReadsOnlyForOptedInAvailableBatteryDetailsAndReusesSources() async throws {
        let reads = LockIsolated(0)
        let sourceReads = LockIsolated(0)
        let healthReader = MacBatteryHealthReader(registryProperties: {
            reads.withValue { $0 += 1 }
            return ["CycleCount": 19, "Temperature": 2900]
        })
        let batteryReader = MacBatteryReader {
            sourceReads.withValue { $0 += 1 }
            return [MacBatteryReaderTests.source()]
        }
        let disabled = MacSystemMonitorCollector(batteryReader: batteryReader, batteryHealthReader: healthReader)
        _ = await disabled.sample(metrics: [.battery], includeDetails: true)
        let enabled = MacSystemMonitorCollector(batteryReader: batteryReader, batteryHealthReader: healthReader, includeBatteryHealth: true)
        _ = await enabled.sample(metrics: [.cpu], includeDetails: false)
        _ = await enabled.sample(metrics: [.battery], includeDetails: false)
        #expect(reads.value == 0)
        let before = sourceReads.value
        let snapshot = await enabled.sample(metrics: [.battery], includeDetails: true)
        #expect(reads.value == 1)
        #expect(sourceReads.value == before + 1)
        #expect(snapshot.battery?.value?.health?.cycleCount == 19)
        _ = await enabled.sample(metrics: [.battery], includeDetails: true)
        #expect(reads.value == 1)
        let absent = MacSystemMonitorCollector(batteryReader: .init { [] }, batteryHealthReader: healthReader, includeBatteryHealth: true)
        #expect(await absent.sample(metrics: [.battery], includeDetails: true).battery == nil)
        #expect(reads.value == 1)
    }

    @Test func collectorUsesInjectedSMCOnlyWhenTemperatureIsMissing() async {
        let calls = LockIsolated(0)
        let fallback: @Sendable () -> Double? = { calls.withValue { $0 += 1 }; return 29 }
        let battery = MacBatteryReader { [MacBatteryReaderTests.source()] }
        let missing = MacSystemMonitorCollector(
            batteryReader: battery,
            batteryHealthReader: .init(registryProperties: { ["CycleCount": 19] }),
            includeBatteryHealth: true, batteryTemperature: fallback
        )
        let first = await missing.sample(metrics: [.battery], includeDetails: true)
        #expect(first.battery?.value?.health?.temperatureCelsius == 29)
        #expect(calls.value == 1)
        let present = MacSystemMonitorCollector(
            batteryReader: battery,
            batteryHealthReader: .init(registryProperties: { ["Temperature": 3000] }),
            includeBatteryHealth: true, batteryTemperature: fallback
        )
        let second = await present.sample(metrics: [.battery], includeDetails: true)
        #expect(second.battery?.value?.health?.temperatureCelsius == 30)
        #expect(calls.value == 1)
    }
}
