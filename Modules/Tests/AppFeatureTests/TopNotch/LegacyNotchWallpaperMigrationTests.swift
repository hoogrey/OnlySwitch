import Foundation
import Extensions
import Testing
@testable import AppFeature

struct LegacyNotchWallpaperMigrationTests {
    private let appDirectory = URL(fileURLWithPath: "/Users/test/Library/Application Support/OnlySwitch")
    private var processed: URL { appDirectory.appendingPathComponent("processed/A.jpg") }
    private var cached: URL { appDirectory.appendingPathComponent("original/A.jpg") }
    private let userWallpaper = URL(fileURLWithPath: "/Users/test/Pictures/beach.jpg")

    private func makeMigration(existing: Set<String>) -> LegacyNotchWallpaperMigration {
        let suite = "LegacyNotchWallpaperMigrationTests.\(UUID().uuidString)"
        let store = TopNotchWallpaperStore(appDirectory: appDirectory, defaults: UserDefaults(suiteName: suite)!,
                                           fileExists: { existing.contains($0.path) })
        return LegacyNotchWallpaperMigration(store: store)
    }

    @Test("Restores only screens that show a processed wallpaper")
    func restoresProcessedScreens() {
        let migration = makeMigration(existing: [cached.path])
        let wallpapers = [1: processed, 2: userWallpaper]
        var applied: [Int: URL] = [:]

        let found = migration.run(screens: [1, 2], currentURL: { wallpapers[$0] },
                                  setURL: { url, screen in applied[screen] = url; return true })

        #expect(found)
        #expect(applied == [1: cached])
    }

    @Test("Tries the next candidate when setting one fails")
    func fallsThroughFailedCandidates() {
        let systemDefault = TopNotchWallpaperStore.systemDefaultWallpaper
        let migration = makeMigration(existing: [cached.path, systemDefault.path])
        var attempts: [URL] = []

        let found = migration.run(screens: [1], currentURL: { _ in processed },
                                  setURL: { url, _ in attempts.append(url); return url == systemDefault })

        #expect(found)
        #expect(attempts == [cached, systemDefault])
    }

    @Test("Reports nothing when no screen shows a processed wallpaper")
    func nothingToMigrate() {
        let migration = makeMigration(existing: [])
        var setCalled = false

        let found = migration.run(screens: [1], currentURL: { _ in userWallpaper },
                                  setURL: { _, _ in setCalled = true; return true })

        #expect(!found)
        #expect(!setCalled)
    }

    @Test("Local migration does not restore the official app's wallpaper")
    func localAndOfficialWallpapersAreIsolated() {
        let localDirectory = appDirectory.deletingLastPathComponent().appendingPathComponent("OnlySwitchLocal")
        let localWallpaper = localDirectory.appendingPathComponent("processed/A.jpg")
        let localCached = localDirectory.appendingPathComponent("original/A.jpg")
        let suite = "LegacyNotchWallpaperMigrationTests.\(UUID().uuidString)"
        let store = TopNotchWallpaperStore(
            appDirectory: localDirectory,
            defaults: UserDefaults(suiteName: suite)!,
            fileExists: { $0 == localCached }
        )
        let migration = LegacyNotchWallpaperMigration(store: store)
        var applied: [Int: URL] = [:]

        let found = migration.run(
            screens: [1, 2],
            currentURL: { $0 == 1 ? localWallpaper : processed },
            setURL: { url, screen in applied[screen] = url; return true }
        )

        #expect(found)
        #expect(applied == [1: localCached])
    }

    @Test("An explicit off survives a restart while another Space's old wallpaper is restored")
    func explicitOffSurvivesRestart() throws {
        let suite = "LegacyNotchWallpaperMigrationTests.\(UUID().uuidString)"
        let beforeRestart = try #require(UserDefaults(suiteName: suite))
        defer { beforeRestart.removePersistentDomain(forName: suite) }
        beforeRestart.set(try JSONEncoder().encode(false), forKey: UserDefaults.Key.hideTopNotch)
        let afterRestart = try #require(UserDefaults(suiteName: suite))
        let store = TopNotchWallpaperStore(appDirectory: appDirectory, defaults: afterRestart,
                                           fileExists: { $0 == cached })
        var restored = false
        let found = LegacyNotchWallpaperMigration(store: store).run(
            screens: [1], currentURL: { _ in processed },
            setURL: { url, _ in restored = url == cached; return true }
        )

        #expect(restored)
        #expect(!LegacyNotchWallpaperMigration.shouldAdoptLegacyState(found: found, defaults: afterRestart))
        let data = try #require(afterRestart.data(forKey: UserDefaults.Key.hideTopNotch))
        #expect(try JSONDecoder().decode(Bool.self, from: data) == false)
    }

    @Test("A legacy wallpaper enables the overlay only before any preference was stored")
    func adoptsLegacyOnlyWithoutStoredPreference() throws {
        let suite = "LegacyNotchWallpaperMigrationTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(!LegacyNotchWallpaperMigration.shouldAdoptLegacyState(found: false, defaults: defaults))
        #expect(LegacyNotchWallpaperMigration.shouldAdoptLegacyState(found: true, defaults: defaults))
        defaults.set(try JSONEncoder().encode(true), forKey: UserDefaults.Key.hideTopNotch)
        #expect(!LegacyNotchWallpaperMigration.shouldAdoptLegacyState(found: true, defaults: defaults))
    }
}
