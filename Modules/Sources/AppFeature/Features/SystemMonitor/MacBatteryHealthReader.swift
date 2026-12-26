import CoreFoundation
import Foundation
import IOKit
import IOKit.ps
import SystemMonitor

/// Extra data for a confirmed internal battery. No registry object leaves the sampling actor.
struct MacBatteryHealthReader: Sendable {
    var registryProperties: @Sendable () -> [String: Any]?
    var adapterWatts: @Sendable () -> Double? = { nil }

    static let live = Self(registryProperties: {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS
        else { return nil }
        return properties?.takeRetainedValue() as? [String: Any]
    }, adapterWatts: {
        let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any]
        return number(adapter?[kIOPSPowerAdapterWattsKey])
    })

    func read(
        source: [String: Any] = [:],
        fallbackTemperature: () -> Double? = { nil }
    ) -> SystemMonitorBatteryHealth? {
        let root = registryProperties() ?? [:]
        // Recent Macs move some fields into BatteryData. Validate each candidate before falling back.
        let nested = root["BatteryData"] as? [String: Any] ?? [:]
        func field<T>(_ key: String, _ decode: (Any?) -> T?) -> T? {
            decode(root[key]) ?? decode(nested[key])
        }
        func capacity(_ key: String) -> Double? {
            field(key) { Self.number($0).flatMap { (1...100_000).contains($0) ? $0 : nil } }
        }

        // MaxCapacity is often normalized to 100. Only compare capacities in mAh.
        let design = capacity("DesignCapacity")
        let full = capacity("NominalChargeCapacity") ?? capacity("AppleRawMaxCapacity") ?? capacity("FullChargeCapacity")
        let estimate = design.flatMap { design in full.map { $0 / design } }
        let cycles = field("CycleCount") { raw -> Int? in
            guard let count = Self.number(raw), count >= 0 else { return nil }
            return Int(exactly: count)
        }
        let voltage = field("Voltage") { Self.number($0).flatMap { (1...30_000).contains($0) ? $0 : nil } }
        let current = field("InstantAmperage", Self.milliamps) ?? field("Amperage", Self.milliamps)
        // Millivolts × milliamps gives microwatts. External power alone says nothing about the sign.
        let power = voltage.flatMap { voltage in current.map { voltage * $0 / 1_000_000 } }
        // IOPS reports degrees Celsius. The AppleSmartBattery registry uses hundredths of a degree.
        let temperature = SMCTemperatureCodec.batteryCelsius(Self.number(source[kIOPSTemperatureKey]))
            ?? field("Temperature") { SMCTemperatureCodec.batteryCelsius(Self.number($0).map { $0 / 100 }) }
            ?? SMCTemperatureCodec.batteryCelsius(fallbackTemperature())
        let adapter = adapterPower(source: source, registry: root)
        guard estimate != nil || cycles != nil || power != nil || adapter != nil || temperature != nil else { return nil }
        return SystemMonitorBatteryHealth(
            estimatedMaximumCapacity: estimate, cycleCount: cycles, netPowerWatts: power,
            adapterPowerWatts: adapter, temperatureCelsius: temperature
        )
    }

    private func adapterPower(source: [String: Any], registry: [String: Any]) -> Double? {
        guard source[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
              registry["ExternalConnected"] as? Bool != false else { return nil }
        if let watts = adapterWatts(), watts.isFinite, watts > 0 { return watts }
        let details = registry["AdapterDetails"] as? [String: Any]
        return Self.number(details?[kIOPSPowerAdapterWattsKey]).flatMap { $0 > 0 ? $0 : nil }
    }

    private static func number(_ raw: Any?) -> Double? {
        guard let value = raw as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
        return value.doubleValue.isFinite ? value.doubleValue : nil
    }

    private static func milliamps(_ raw: Any?) -> Double? {
        guard let value = raw as? NSNumber, let numeric = number(value) else { return nil }
        // IOKit can bridge the signed current as a two's-complement UInt64.
        let signed = String(cString: value.objCType) == "Q" ? Double(Int64(bitPattern: value.uint64Value)) : numeric
        guard abs(signed) <= 100_000, signed.rounded(.towardZero) == signed else { return nil }
        return signed
    }

}
