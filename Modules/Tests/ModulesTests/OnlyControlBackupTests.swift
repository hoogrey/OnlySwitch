import Extensions
import Foundation
import OnlyControl
import Testing

struct OnlyControlBackupTests {
    @Test func collectionAndLegacyMirrorRoundTripWithoutDevicePins() throws {
        let suite = "OnlyControlBackup.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = OnlyControlLayoutClient.userDefaults(defaults)
        let layout = OnlyControlLayout(entries: [.init(id: "status.cpu", size: .wide)],
                                       removedIDs: ["control.switch.1"])
        var collection = OnlyControlLayouts(layout: .init(), name: "Daily")
        collection.create(name: "Studio", layout: layout)
        client.saveCollection(collection)
        let pins = "TailscalePinnedDeviceIDs"
        defaults.set(["profile": ["peer"]], forKey: pins)
        let backup = SettingsBackup(
            preferences: SettingsBackup.collectPreferences(from: defaults),
            sharedPreferences: [:], radioStations: [], evolution: .init(preExecution: nil, commands: [])
        )
        let restored = try SettingsBackup(data: backup.encoded())
        #expect(restored.preferences[pins] == nil)
        defaults.removePersistentDomain(forName: suite)
        defaults.set(["local": ["keep"]], forKey: pins)
        try OnlyControlLayoutClient.validateBackup(restored.preferences)
        SettingsBackup.replace(restored.preferences, in: defaults, isAllowed: SettingsBackup.isExportablePreference)
        #expect(client.loadCollection() == .loaded(collection))
        #expect(client.load() == .loaded(layout))
        #expect(defaults.dictionary(forKey: pins) as? [String: [String]] == ["local": ["keep"]])
    }

    @Test func damagedAndNewerBackupLayoutsAreRejectedBeforeRestore() {
        for key in [UserDefaults.Key.onlyControlLayout, UserDefaults.Key.onlyControlLayouts] {
            for data in [Data("{}".utf8), Data(#"{"version":42}"#.utf8)] {
                #expect(throws: SettingsBackupError.invalidFile) {
                    try OnlyControlLayoutClient.validateBackup([key: data])
                }
            }
        }
    }

    @Test func restoringOldBackupClearsNewerSelectionBeforeMigration() throws {
        let suite = "OnlyControlBackup.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = OnlyControlLayoutClient.userDefaults(defaults)
        client.saveCollection(.init(layout: .init(), name: "Recent"))
        let original = OnlyControlLayout(entries: [.init(id: "future.module", size: .large)])
        let old = SettingsBackup(
            preferences: [UserDefaults.Key.onlyControlLayout: try JSONEncoder().encode(original)],
            sharedPreferences: [:], radioStations: [], evolution: .init(preExecution: nil, commands: [])
        )
        let restored = try SettingsBackup(data: old.encoded())
        try OnlyControlLayoutClient.validateBackup(restored.preferences)
        SettingsBackup.replace(restored.preferences, in: defaults, isAllowed: SettingsBackup.isExportablePreference)
        #expect(defaults.object(forKey: UserDefaults.Key.onlyControlLayouts) == nil)
        #expect(client.load() == .loaded(original))
    }
}
