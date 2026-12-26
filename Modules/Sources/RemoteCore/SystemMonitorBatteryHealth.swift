/// Local-only battery readings. Missing or invalid measurements remain unavailable.
public struct SystemMonitorBatteryHealth: Equatable, Sendable {
    /// Estimated fraction of design capacity, bounded to 0...1.
    public let estimatedMaximumCapacity: Double?
    public let cycleCount: Int?
    /// Positive while charging, negative while discharging.
    public let netPowerWatts: Double?
    public let adapterPowerWatts: Double?
    public let temperatureCelsius: Double?

    public init(
        estimatedMaximumCapacity: Double? = nil,
        cycleCount: Int? = nil,
        netPowerWatts: Double? = nil,
        adapterPowerWatts: Double? = nil,
        temperatureCelsius: Double? = nil
    ) {
        self.estimatedMaximumCapacity = estimatedMaximumCapacity.flatMap { $0.isFinite ? min(max($0, 0), 1) : nil }
        self.cycleCount = cycleCount.flatMap { $0 >= 0 ? $0 : nil }
        self.netPowerWatts = netPowerWatts.flatMap { $0.isFinite ? $0 : nil }
        self.adapterPowerWatts = adapterPowerWatts.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        self.temperatureCelsius = temperatureCelsius.flatMap { $0.isFinite ? $0 : nil }
    }
}
