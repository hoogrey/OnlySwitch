import ComposableArchitecture
import Extensions
import Foundation
import OSLog

public enum OnlyControlLayoutLoadResult: Equatable, Sendable {
    case missing
    case loaded(OnlyControlLayout)
    /// Stored data this build cannot read (corrupt or newer). Never overwrite it automatically.
    case unreadable
    case futureVersion
}

public enum OnlyControlLayoutsLoadResult: Equatable, Sendable {
    case missing, loaded(OnlyControlLayouts), unreadable, futureVersion
}

public struct OnlyControlLayoutClient: Sendable {
    public var loadCollection: @Sendable () -> OnlyControlLayoutsLoadResult
    public var saveCollection: @Sendable (OnlyControlLayouts) -> Void
    public var load: @Sendable () -> OnlyControlLayoutLoadResult
    public var save: @Sendable (OnlyControlLayout) -> Void
    /// Read-only: the legacy order weights are only used for the one-time migration.
    public var legacyOrderWeights: @Sendable () -> [String: Int]

    public init(
        load: @escaping @Sendable () -> OnlyControlLayoutLoadResult = { .missing },
        save: @escaping @Sendable (OnlyControlLayout) -> Void = { _ in },
        legacyOrderWeights: @escaping @Sendable () -> [String: Int] = { [:] },
        loadCollection: @escaping @Sendable () -> OnlyControlLayoutsLoadResult = { .missing },
        saveCollection: (@Sendable (OnlyControlLayouts) -> Void)? = nil
    ) {
        self.loadCollection = loadCollection
        self.saveCollection = saveCollection ?? { save($0.currentLayout) }
        self.load = load
        self.save = save
        self.legacyOrderWeights = legacyOrderWeights
    }

    private struct Version: Decodable { let version: Int }

    private static func decodeCollection(_ value: Any) -> OnlyControlLayoutsLoadResult {
        guard let data = value as? Data else { return .unreadable }
        let decoder = JSONDecoder()
        if let header = try? decoder.decode(Version.self, from: data),
           header.version > OnlyControlLayouts.currentVersion { return .futureVersion }
        guard let collection = try? decoder.decode(OnlyControlLayouts.self, from: data) else { return .unreadable }
        if collection.layouts.contains(where: { $0.layout.version > OnlyControlLayout.currentVersion }) {
            return .futureVersion
        }
        return collection.isValid ? .loaded(collection) : .unreadable
    }

    /// Validate before SettingsBackup.replace clears any of the user's existing preferences.
    public static func validateBackup(_ preferences: [String: Any]) throws {
        if let value = preferences[UserDefaults.Key.onlyControlLayouts] {
            guard case .loaded = decodeCollection(value) else { throw SettingsBackupError.invalidFile }
        } else if let value = preferences[UserDefaults.Key.onlyControlLayout] {
            guard let data = value as? Data,
                  let layout = try? JSONDecoder().decode(OnlyControlLayout.self, from: data),
                  layout.version == OnlyControlLayout.currentVersion else { throw SettingsBackupError.invalidFile }
        }
    }

    public static func userDefaults(
        _ defaults: UserDefaults,
        key: String = UserDefaults.Key.onlyControlLayout,
        legacyKey: String = UserDefaults.Key.onlyControlOrderWeight,
        collectionKey: String = UserDefaults.Key.onlyControlLayouts
    ) -> Self {
        // `UserDefaults` is documented as thread-safe but not declared `Sendable`.
        let defaults = UncheckedSendable(defaults)
        return Self(
            load: {
                guard let value = defaults.value.object(forKey: key) else { return .missing }
                guard let data = value as? Data else { return .unreadable }
                if let header = try? JSONDecoder().decode(Version.self, from: data),
                   header.version > OnlyControlLayout.currentVersion { return .futureVersion }
                guard let layout = try? JSONDecoder().decode(OnlyControlLayout.self, from: data),
                      layout.version == OnlyControlLayout.currentVersion
                else {
                    Logger.settings.warning("Only Control layout is unreadable; keeping the stored value")
                    return .unreadable
                }
                return .loaded(layout)
            },
            save: { layout in
                do {
                    defaults.value.set(try JSONEncoder().encode(layout), forKey: key)
                } catch {
                    Logger.settings.error("Failed to encode the Only Control layout")
                }
            },
            legacyOrderWeights: {
                defaults.value.dictionary(forKey: legacyKey) as? [String: Int] ?? [:]
            },
            loadCollection: {
                guard let value = defaults.value.object(forKey: collectionKey) else { return .missing }
                return decodeCollection(value)
            },
            saveCollection: { collection in
                guard collection.isValid, let data = try? JSONEncoder().encode(collection),
                      let mirror = try? JSONEncoder().encode(collection.currentLayout) else { return }
                defaults.value.set(data, forKey: collectionKey)
                defaults.value.set(mirror, forKey: key)
            }
        )
    }
}

extension OnlyControlLayoutClient: DependencyKey {
    public static let liveValue = Self.userDefaults(.standard)
    /// Inert on purpose, so reducer tests need no override.
    public static let testValue = Self()
}

public extension DependencyValues {
    var onlyControlLayout: OnlyControlLayoutClient {
        get { self[OnlyControlLayoutClient.self] }
        set { self[OnlyControlLayoutClient.self] = newValue }
    }
}
