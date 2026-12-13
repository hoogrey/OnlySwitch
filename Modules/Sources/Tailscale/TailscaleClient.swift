#if os(macOS)
import AppKit
import Dependencies

public struct TailscaleClient: Sendable {
    public var snapshot: @Sendable () async throws -> TailscaleSnapshot
    private var readSettings: (@Sendable () async throws -> TailscaleSnapshot)?
    public func settingsSnapshot() async throws -> TailscaleSnapshot {
        try await (readSettings ?? snapshot)()
    }
    public var probe: @Sendable (String, String, String) async throws -> TailscaleProbe?
    public var copyAddress: @MainActor @Sendable (String) -> Bool
    public var loadPins: @Sendable (String) -> Set<String>
    public var savePins: @Sendable (String, Set<String>) -> Void
    public var perform: @Sendable (TailscaleOperation) async throws -> Void
    public var waitForIdle: @Sendable () async -> Void
    public var openApplication: @MainActor @Sendable () -> Void
    public var openDownload: @MainActor @Sendable () -> Void
    public init(
        snapshot: @escaping @Sendable () async throws -> TailscaleSnapshot,
        perform: @escaping @Sendable (TailscaleOperation) async throws -> Void,
        settingsSnapshot: (@Sendable () async throws -> TailscaleSnapshot)? = nil,
        probe: @escaping @Sendable (String, String, String) async throws -> TailscaleProbe? = { _, _, _ in nil },
        copyAddress: @escaping @MainActor @Sendable (String) -> Bool = { _ in false },
        loadPins: @escaping @Sendable (String) -> Set<String> = { _ in [] },
        savePins: @escaping @Sendable (String, Set<String>) -> Void = { _, _ in },
        waitForIdle: @escaping @Sendable () async -> Void = {},
        openApplication: @escaping @MainActor @Sendable () -> Void = {},
        openDownload: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.snapshot = snapshot
        self.readSettings = settingsSnapshot
        self.perform = perform
        self.probe = probe
        self.copyAddress = copyAddress
        self.loadPins = loadPins
        self.savePins = savePins
        self.waitForIdle = waitForIdle
        self.openApplication = openApplication
        self.openDownload = openDownload
    }
}

extension TailscaleClient: DependencyKey {
    public static let liveValue: Self = {
        let coordinator = TailscaleCoordinator()
        let pinsKey = "TailscalePinnedDeviceIDs"
        return Self(
            snapshot: { try await coordinator.snapshot() },
            perform: { try await coordinator.perform($0) },
            settingsSnapshot: { try await coordinator.snapshot(includeDevices: true) },
            probe: { try await coordinator.probe(accountID: $0, deviceID: $1, expectedAddress: $2) },
            copyAddress: { address in
                NSPasteboard.general.clearContents()
                return NSPasteboard.general.setString(address, forType: .string)
            }, loadPins: { account in
                let values = UserDefaults.standard.dictionary(forKey: pinsKey) as? [String: [String]] ?? [:]
                return Set(values[account] ?? [])
            }, savePins: { account, pins in
                var values = UserDefaults.standard.dictionary(forKey: pinsKey) as? [String: [String]] ?? [:]
                values[account] = pins.sorted()
                UserDefaults.standard.set(values, forKey: pinsKey)
            }, waitForIdle: { await coordinator.waitForIdle() }, openApplication: {
                let workspace = NSWorkspace.shared
                if let app = workspace.urlForApplication(withBundleIdentifier: "io.tailscale.ipn.macsys") ?? workspace.urlForApplication(withBundleIdentifier: "io.tailscale.ipn.macos") {
                    workspace.openApplication(at: app, configuration: .init())
                } else if FileManager.default.fileExists(atPath: "/Applications/Tailscale.app") {
                    workspace.open(URL(fileURLWithPath: "/Applications/Tailscale.app"))
                } else if let url = URL(string: "https://tailscale.com/download/mac") { workspace.open(url) }
            }, openDownload: {
                if let url = URL(string: "https://tailscale.com/download/mac") { NSWorkspace.shared.open(url) }
            }
        )
    }()
    public static let testValue = Self(snapshot: { throw TailscaleError.unavailable }, perform: { _ in throw TailscaleError.unavailable })
}
public extension DependencyValues {
    var tailscaleClient: TailscaleClient { get { self[TailscaleClient.self] } set { self[TailscaleClient.self] = newValue } }
}
#endif
