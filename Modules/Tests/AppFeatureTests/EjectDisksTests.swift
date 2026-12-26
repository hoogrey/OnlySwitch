import Foundation
import ComposableArchitecture
import Testing
@testable import AppFeature

private final class DiskFixture: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshots: [[EjectDisk]]
    private var calls: [String] = []
    private var preferences = EjectDiskPreferences()
    private let failing: Set<String>

    init(_ snapshots: [[EjectDisk]], failing: Set<String> = []) {
        self.snapshots = snapshots
        self.failing = failing
    }
    func enumerate() -> [EjectDisk] {
        lock.withLock {
            if snapshots.count > 1 { return snapshots.removeFirst() }
            return snapshots.first ?? []
        }
    }
    func eject(_ device: String) throws {
        try lock.withLock {
            calls.append(device)
            if failing.contains(device) { throw FixtureError.failed }
        }
    }
    func load() -> EjectDiskPreferences { lock.withLock { preferences } }
    func save(_ value: EjectDiskPreferences) { lock.withLock { preferences = value } }
    func performed() -> [String] { lock.withLock { calls } }
    enum FixtureError: Error { case failed }
    func service() -> EjectDiskService {
        EjectDiskService(enumerate: { self.enumerate() }, perform: { try self.eject($0) },
                         load: { self.load() }, save: { self.save($0) })
    }
}

@MainActor
struct EjectDiskFeatureTests {
    @Test func exclusionPersistsEveryKnownSibling() async {
        let disks = [
            EjectDisk(id: "a", displayName: "A", device: "disk4", group: "disk4", isImage: false, eligible: true),
            EjectDisk(id: "b", displayName: "B", device: "disk4", group: "disk4", isImage: false, eligible: true)
        ]
        let snapshot = EjectDiskSnapshot(disks: disks, preferences: .init(), outcomes: [])
        let saved = LockIsolated<EjectDiskPreferences?>(nil)
        var preferences = EjectDiskPreferences()
        preferences.excludedIdentifiers = ["a", "b"]
        let store = TestStore(initialState: EjectDiskFeature.State(snapshot: snapshot)) {
            EjectDiskFeature()
        } withDependencies: {
            $0.ejectDisk.save = { value in saved.setValue(value) }
        }
        await store.send(.exclude("a", true)) { $0.busy = true }
        await store.receive(.saved(preferences)) {
            $0.busy = false
            $0.snapshot?.preferences = preferences
        }
        #expect(saved.value == preferences)
    }

    @Test func failedSaveDoesNotChangeVisiblePreferences() async {
        let snapshot = EjectDiskSnapshot(disks: [], preferences: .init(), outcomes: [])
        let store = TestStore(initialState: EjectDiskFeature.State(snapshot: snapshot)) {
            EjectDiskFeature()
        } withDependencies: {
            $0.ejectDisk.save = { _ in throw EjectDiskSystemError(message: "save failed") }
            $0.ejectDisk.snapshot = { snapshot }
        }
        await store.send(.imagesOnly(true)) { $0.busy = true }
        await store.receive(.failed("save failed")) {
            $0.busy = false
            $0.error = "save failed"
        }
        await store.send(.refresh) {
            $0.busy = true
            $0.error = nil
        }
        await store.receive(.loaded(snapshot)) { $0.busy = false }
    }
}

struct EjectDisksTests {
    private func disk(_ id: String, _ group: String, image: Bool = false, eligible: Bool = true) -> EjectDisk {
        .init(id: id, displayName: id, device: group, group: group, isImage: image, eligible: eligible)
    }

    @Test func exclusionProtectsEveryVolumeInPhysicalGroup() {
        let disks = [disk("a", "disk4"), disk("b", "disk4"), disk("c", "disk5")]
        var preferences = EjectDiskPreferences()
        preferences.excludedIdentifiers = ["b"]
        #expect(EjectDiskPolicy.targets(disks, preferences: preferences).map(\.id) == ["c"])
    }

    @Test func duplicateIdentitiesCannotSelectOrEjectTheWrongDisk() {
        let disks = [disk("a", "disk4"), disk("a", "disk5"), disk("b", "disk5")]
        let snapshot = EjectDiskSnapshot(disks: disks, preferences: .init(excludedIdentifiers: ["b"]), outcomes: [])
        #expect(!snapshot.canIdentify(disks[0]))
        #expect(!snapshot.isExcluded(disks[0]))
        #expect(snapshot.isExcluded(disks[1]))
        #expect(EjectDiskPolicy.targets(disks, preferences: .init()).isEmpty)
    }

    @Test func externalAPFSBootSnapshotProtectsAllSiblingVolumes() throws {
        for includeSnapshot in [true, false] {
            var volumes: [[String: Any]] = [
                ["DeviceIdentifier": "disk3s1", "VolumeUUID": "base",
                 "MountedSnapshots": [["SnapshotBSD": "disk3s1s1", "SnapshotMountPoint": "/"]]],
                ["DeviceIdentifier": "disk3s2", "VolumeUUID": "other"]
            ]
            if includeSnapshot { volumes.append(["DeviceIdentifier": "disk3s1s1", "MountPoint": "/"]) }
            let list: [String: Any] = [
                "AllDisks": ["disk0", "disk0s2", "disk3", "disk3s1", "disk3s2"] + (includeSnapshot ? ["disk3s1s1"] : []),
                "AllDisksAndPartitions": [
                    ["DeviceIdentifier": "disk0", "Partitions": [["DeviceIdentifier": "disk0s2"]]],
                    ["DeviceIdentifier": "disk3", "APFSPhysicalStores": [["DeviceIdentifier": "disk0s2"]],
                     "APFSVolumes": volumes]
                ]
            ]
            let inventory = try EjectDiskInventory.read(list, dmgRoots: []) { id in
                ["DeviceIdentifier": id, "WholeDisk": true, "Internal": false, "Ejectable": true]
            }
            #expect(inventory.isEmpty)
        }
    }

    @Test func driveNumberReusedDuringHardwareLookupFailsClosed() throws {
        var swapped = false
        func list() -> [String: Any] {
            ["AllDisks": ["disk4", "disk4s1"],
             "AllDisksAndPartitions": [["DeviceIdentifier": "disk4", "Partitions": [
                ["DeviceIdentifier": "disk4s1", "VolumeUUID": swapped ? "excluded" : "original",
                 "MountPoint": "/Volumes/SameName"]
             ]]]]
        }
        let hardware: [String: Any] = ["DeviceIdentifier": "disk4", "WholeDisk": true,
                                        "Internal": false, "Ejectable": true]
        let stable = try EjectDiskInventory.verified(dmgRoots: [], list: list, driveInfo: { _ in hardware })
        #expect(stable.map(\.id) == ["original"])
        #expect(throws: EjectDiskSystemError.self) {
            try EjectDiskInventory.verified(dmgRoots: [], list: list) { _ in
                swapped = true
                return hardware
            }
        }
    }

    @Test func unreadableExclusionsPreventEjection() async {
        let fixture = DiskFixture([[disk("a", "disk4")]])
        let service = EjectDiskService(enumerate: { fixture.enumerate() }, perform: { try fixture.eject($0) },
                                       load: { throw CocoaError(.fileReadNoPermission) })
        await #expect(throws: CocoaError.self) { try await service.eject() }
        #expect(fixture.performed().isEmpty)
    }

    @Test func diskFailureCategoriesOmitNamesAndProcessDetails() {
        #expect(EjectDiskSystem.failureKey(for: "Unmount was dissented by PID 1234 (Example)") == "Disk is in use")
        #expect(EjectDiskSystem.failureKey(for: "Not permitted: /Volumes/Private") == "Disk permission denied")
        #expect(EjectDiskSystem.failureKey(for: "Could not find disk: disk5") == "Disk changed or is protected")
        #expect(EjectDiskSystem.failureKey(for: "Private disk could not eject") == "Disk operation failed")
    }

    @Test func onlyImagesAndIncompleteIdentityAreConservative() {
        let disks = [disk("a", "disk4", image: true), disk("b", "disk5"),
                     disk("", "disk6", image: true), disk("c", "disk6", image: true),
                     disk("d", "disk7", image: true, eligible: false)]
        var preferences = EjectDiskPreferences()
        preferences.diskImagesOnly = true
        #expect(EjectDiskPolicy.targets(disks, preferences: preferences).map(\.id) == ["a"])
    }

    @Test func rechecksIdentityAndTopologyBeforeEachEject() async throws {
        let initial = [disk("a", "disk4"), disk("b", "disk4")]
        let changed = [disk("new", "disk4")]
        let fixture = DiskFixture([initial, changed])
        let outcomes = try await fixture.service().eject()
        #expect(outcomes.count == 1)
        #expect(outcomes[0].failure != nil)
        #expect(fixture.performed().isEmpty)
    }

    @Test func partialFailureDoesNotStopOtherDisks() async throws {
        let fixture = DiskFixture([[disk("a", "disk4"), disk("b", "disk5")]], failing: ["disk4"])
        let outcomes = try await fixture.service().eject()
        #expect(outcomes.count == 2)
        #expect(outcomes[0].failure != nil)
        #expect(outcomes[1].failure == nil)
        #expect(fixture.performed() == ["disk4", "disk5"])
    }

    @Test func preferencesRemainUntilExplicitlyRemoved() async throws {
        let fixture = DiskFixture([[]])
        let service = fixture.service()
        var preferences = EjectDiskPreferences()
        preferences.excludedIdentifiers = ["offline-uuid"]
        try await service.save(preferences)
        #expect(try await service.snapshot().preferences == preferences)
        #expect(try await service.eject().isEmpty)
    }

    @Test func cancellationStopsBeforeAnyEject() async {
        let fixture = DiskFixture([[disk("a", "disk4")]])
        let service = fixture.service()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await service.eject()
        }
        do {
            _ = try await task.value
            Issue.record("A cancelled operation should throw")
        } catch is CancellationError {
            #expect(fixture.performed().isEmpty)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func apfsTopologyUsesPhysicalStoreAndProtectsSiblings() throws {
        let devices = ["disk4", "disk4s1", "disk4s2", "disk8", "disk8s1", "disk8s2"]
        let apfs: [String: Any] = ["Containers": [[
            "ContainerReference": "disk8",
            "PhysicalStores": [["DeviceIdentifier": "disk4s2"]],
            "Volumes": [["DeviceIdentifier": "disk8s1"], ["DeviceIdentifier": "disk8s2"]]
        ]]]
        let infos: [String: [String: Any]] = [
            "disk4": ["Internal": false, "Ejectable": true],
            "disk4s1": ["Content": "EFI", "FilesystemType": "msdos"],
            "disk4s2": ["FilesystemType": "apfs"],
            "disk8": [:],
            "disk8s1": ["VolumeUUID": "a", "VolumeName": "A", "APFSContainerReference": "disk8"],
            "disk8s2": ["VolumeUUID": "b", "VolumeName": "B", "APFSContainerReference": "disk8"]
        ]
        let disks = try EjectDiskInventory.parse(devices: devices, apfs: apfs, infos: infos, dmgRoots: [])
        #expect(disks.count == 2)
        #expect(disks.allSatisfy { $0.group == "disk4" && $0.eligible })
        var preferences = EjectDiskPreferences()
        preferences.excludedIdentifiers = ["a"]
        #expect(EjectDiskPolicy.targets(disks, preferences: preferences).isEmpty)
    }

    @Test func incompleteAPFSMappingIsRejected() {
        let infos: [String: [String: Any]] = [
            "disk8": ["Internal": false, "Ejectable": true],
            "disk8s1": ["VolumeUUID": "a", "APFSContainerReference": "disk8"]
        ]
        #expect(throws: EjectDiskSystemError.self) {
            try EjectDiskInventory.parse(devices: ["disk8", "disk8s1"], apfs: ["Containers": []], infos: infos, dmgRoots: [])
        }
    }

    @Test func apfsWithMultiplePhysicalStoresIsProtected() throws {
        let apfs: [String: Any] = ["Containers": [[
            "ContainerReference": "disk8",
            "PhysicalStores": [["DeviceIdentifier": "disk4s2"], ["DeviceIdentifier": "disk5s2"]],
            "Volumes": [["DeviceIdentifier": "disk8s1"]]
        ]]]
        let infos: [String: [String: Any]] = [
            "disk4": ["Internal": false, "Ejectable": true],
            "disk5": ["Internal": false, "Ejectable": true],
            "disk4s2": [:], "disk5s2": [:],
            "disk8": ["Internal": false, "Ejectable": true],
            "disk8s1": ["VolumeUUID": "a", "APFSContainerReference": "disk8"]
        ]
        let disks = try EjectDiskInventory.parse(
            devices: ["disk4", "disk5", "disk4s2", "disk5s2", "disk8", "disk8s1"],
            apfs: apfs, infos: infos, dmgRoots: []
        )
        #expect(EjectDiskPolicy.targets(disks, preferences: .init()).isEmpty)
    }

    @Test func imageFormatsAreDistinguishedAndInternalDisksHidden() throws {
        #expect(EjectDiskInventory.isDMGFormat("UDZO"))
        #expect(!EjectDiskInventory.isDMGFormat("UDSP"))
        #expect(!EjectDiskInventory.isDMGFormat("UDTO"))
        #expect(!EjectDiskInventory.isDMGFormat(nil))
        let infos: [String: [String: Any]] = [
            "disk0": ["Internal": true, "Ejectable": false],
            "disk0s1": ["VolumeUUID": "system", "MountPoint": "/"],
            "disk4": ["Internal": true, "Ejectable": false, "BusProtocol": "Disk Image"],
            "disk4s1": ["VolumeUUID": "image", "MountPoint": "/image"]
        ]
        let disks = try EjectDiskInventory.parse(
            devices: ["disk0", "disk0s1", "disk4", "disk4s1"],
            apfs: ["Containers": []], infos: infos, dmgRoots: ["disk4"]
        )
        #expect(disks.map(\.id) == ["image"])
        #expect(disks[0].isImage && disks[0].eligible)
    }
}

extension EjectDisksTests {
    @Test func systemSnapshotIsNotAnIndependentVolumeAndDoesNotBlockDMG() throws {
        let info: [String: [String: Any]] = [
            "disk0": ["Internal": true], "disk0s2": [:], "disk3": [:],
            "disk3s1": ["VolumeUUID": "system", "FilesystemType": "apfs"],
            "disk3s1s1": ["APFSSnapshot": true, "MountPoint": "/", "FilesystemType": "apfs"],
            "disk6": ["Internal": false, "Ejectable": true, "BusProtocol": "Disk Image"],
            "disk6s1": ["VolumeUUID": "demo", "FilesystemType": "hfs", "MountPoint": "/Volumes/Demo"]
        ]
        let containers: [String: Any] = ["Containers": [[
            "ContainerReference": "disk3", "PhysicalStores": [["DeviceIdentifier": "disk0s2"]],
            "Volumes": [["DeviceIdentifier": "disk3s1"]]
        ]]]
        let disks = try EjectDiskInventory.parse(devices: Array(info.keys), apfs: containers,
                                                 infos: info, dmgRoots: ["disk6"])
        #expect(disks.map(\.id) == ["demo"])
        #expect(disks.first?.isImage == true)
        #expect(EjectDiskInventory.wholeDisk("disk3ss") == nil)
        #expect(EjectDiskInventory.wholeDisk("/dev/disk3s1s1") == "disk3")
    }
}

extension EjectDisksTests {
    @Test func nestedInventoryIncludesTheMountedSnapshotTwice() throws {
        let list: [String: Any] = [
            "AllDisks": ["disk0", "disk0s2", "disk3", "disk3s1", "disk3s1s1", "disk6", "disk6s1"],
            "AllDisksAndPartitions": [
                ["DeviceIdentifier": "disk0", "Partitions": [["DeviceIdentifier": "disk0s2"]]],
                ["DeviceIdentifier": "disk3", "APFSPhysicalStores": [["DeviceIdentifier": "disk0s2"]],
                 "APFSVolumes": [
                    ["DeviceIdentifier": "disk3s1", "VolumeUUID": "base",
                     "MountedSnapshots": [["SnapshotBSD": "disk3s1s1"]]],
                    ["DeviceIdentifier": "disk3s1s1", "MountPoint": "/"]
                 ]],
                ["DeviceIdentifier": "disk6", "Partitions": [
                    ["DeviceIdentifier": "disk6s1", "VolumeUUID": "image", "MountPoint": "/Volumes/Demo"]
                ]]
            ]
        ]
        let inventory = try EjectDiskInventory.read(list, dmgRoots: ["disk6"]) { id in
            ["DeviceIdentifier": id, "WholeDisk": true, "Internal": id == "disk0",
             "BusProtocol": id == "disk6" ? "Disk Image" : "PCI"]
        }
        #expect(inventory.map(\.id) == ["image"])
        #expect(inventory.first?.isImage == true)
    }

    @Test @MainActor func switchUsesInjectedPolicyAndReportsPartialFailure() async {
        let calls = LockIsolated(0)
        await withDependencies {
            $0.ejectDisk.eject = {
                calls.withValue { $0 += 1 }
                return [.init(id: "a", displayName: "Demo A", failure: nil),
                        .init(id: "b", displayName: "Demo B", failure: "Disk is in use")]
            }
        } operation: {
            let provider = EjectDiscsSWitch()
            do {
                try await provider.operateSwitch(isOn: false)
                #expect(calls.value == 0)
                try await provider.operateSwitch(isOn: true)
                Issue.record("Expected a partial failure")
            } catch {
                #expect(error.localizedDescription.contains("Demo B"))
                #expect(!error.localizedDescription.contains("Demo A"))
            }
        }
        #expect(calls.value == 1)
    }
}
