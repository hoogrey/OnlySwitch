import ComposableArchitecture
import Testing
import Foundation
import Extensions
@testable import AppFeature

@MainActor
struct PermissionsHealthTests {
    @Test(arguments: [false, true])
    func observationsDoNotInventDenial(reported: Bool) {
        #expect(PermissionObservation(reportedAvailable: reported) ==
                (reported ? .reportedAvailable : .needsChecking))
    }

    @Test func initialStateHasNoObservation() {
        #expect(PermissionsHealthFeature.State().snapshot == nil)
    }

    @Test func refreshReadsAndReplacesObservationWithoutOpeningSettings() async {
        let first = PermissionsHealthSnapshot(accessibility: .reportedAvailable, screenRecording: .needsChecking)
        let second = PermissionsHealthSnapshot(accessibility: .needsChecking, screenRecording: .reportedAvailable)
        let readings = LockIsolated([first, second])
        let store = TestStore(initialState: PermissionsHealthFeature.State()) {
            PermissionsHealthFeature()
        } withDependencies: {
            $0.permissionsHealth.inspect = { readings.withValue { $0.removeFirst() } }
            $0.permissionsHealth.openSettings = { _ in
                Issue.record("Inspection must not open System Settings")
                return false
            }
        }
        await store.send(.refresh)
        await store.receive(.snapshotLoaded(first)) { $0.snapshot = first }
        await store.send(.refresh)
        await store.receive(.snapshotLoaded(second)) { $0.snapshot = second }
    }

    @Test(arguments: [PermissionSettingsDestination.accessibility, .screenRecording])
    func settingsFailureAndSuccessfulRetry(destination: PermissionSettingsDestination) async {
        let calls = LockIsolated<[PermissionSettingsDestination]>([])
        let store = TestStore(initialState: PermissionsHealthFeature.State()) {
            PermissionsHealthFeature()
        } withDependencies: {
            $0.permissionsHealth.openSettings = { destination in
                calls.withValue { $0.append(destination); return $0.count > 1 }
            }
        }
        await store.send(.openSettings(destination))
        await store.receive(.settingsOpened(false)) { $0.openingFailure = true }
        await store.send(.openSettings(destination))
        await store.receive(.settingsOpened(true)) { $0.openingFailure = false }
        #expect(calls.value == [destination, destination])
    }

    @Test func settingsDestinationsAreFixed() {
        #expect(PermissionSettingsDestination.accessibility.url.absoluteString ==
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        #expect(PermissionSettingsDestination.screenRecording.url.absoluteString ==
                "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    }
}

extension PermissionsHealthTests {
    @Test(arguments: [true, false])
    func firstRunMigrationAndBuildChanges(existing: Bool) throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        if existing { defaults.set(["screenTest"], forKey: UserDefaults.Key.SwitchState) }
        let tracker = PermissionUpdateTracker(defaults: defaults)
        #expect(tracker.record("3.9.2-335") == existing)
        #expect(!tracker.record("3.9.2-335"))
        #expect(tracker.record("3.9.2-336"))
        #expect(!tracker.record("3.9.2-336"))
        #expect(tracker.record("3.9.3-336"))
    }

    @Test(arguments: [true, false])
    func updateReviewIsPassiveAndDismissible(access: Bool) async {
        let snapshot = PermissionsHealthSnapshot(accessibility: .init(reportedAvailable: access), screenRecording: .reportedAvailable)
        let store = TestStore(initialState: PermissionsHealthFeature.State()) {
            PermissionsHealthFeature()
        } withDependencies: {
            $0.permissionsHealth.inspect = { snapshot }
            $0.permissionsHealth.openSettings = { _ in Issue.record("Unexpected authorization UI"); return false }
        }
        await store.send(.updated) { $0.showUpdateReview = true }
        await store.receive(.snapshotLoaded(snapshot)) { $0.snapshot = snapshot }
        await store.send(.dismissReview) { $0.showUpdateReview = false }
        await store.send(.refresh)
        await store.receive(.snapshotLoaded(snapshot))
    }
}

extension PermissionsHealthTests {
    @Test func reviewOpensOnlyOnSelection() async {
        let count = LockIsolated(0)
        let store = TestStore(initialState: PermissionsHealthFeature.State(showUpdateReview: true)) {
            PermissionsHealthFeature()
        } withDependencies: {
            $0.permissionsHealth.showReview = { count.withValue { $0 += 1 } }
        }
        await store.send(.reviewPermissions) { $0.showUpdateReview = false }
        await store.finish()
        #expect(count.value == 1)
    }

    @Test func recordingAloneAffectsDockPreview() {
        let snapshot = PermissionsHealthSnapshot(accessibility: .reportedAvailable, screenRecording: .needsChecking)
        #expect(snapshot.reviewSummary.contains("Dock Preview".localized()))
        #expect(!snapshot.reviewSummary.contains("Screen Test".localized()))
    }
}
