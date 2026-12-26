import Foundation

// Parses only system-provided topology. BSD names are used transiently, never persisted.
enum EjectDiskInventory {
    static func wholeDisk(_ device: String) -> String? {
        let value = device.hasPrefix("/dev/") ? String(device.dropFirst(5)) : device
        guard value.range(of: #"^disk[0-9]+(?:s[0-9]+)*$"#, options: .regularExpression) != nil else { return nil }
        let digits = value.dropFirst(4).prefix(while: { $0.isNumber })
        return "disk" + digits
    }

    // UDIF image formats; sparse, sparsebundle and CD/DVD images are deliberately excluded.
    static func isDMGFormat(_ format: String?) -> Bool {
        guard let format else { return false }
        return ["UDRO", "UDRW", "UDZO", "UDBZ", "ULFO", "ULMO", "UDCO"].contains(format)
    }

    /// Bound the slow hardware lookups with two independent topology snapshots.
    /// A BSD name can be reused while a lookup is in progress. Never combine an
    /// old list of volumes with a different drive that now has the same name.
    static func verified(dmgRoots: Set<String>, list: () throws -> [String: Any],
                         driveInfo: (String) throws -> [String: Any]) throws -> [EjectDisk] {
        let before = try list()
        var hardware: [String: [String: Any]] = [:]
        let initial = try read(before, dmgRoots: dmgRoots) { device in
            let info = try driveInfo(device)
            hardware[device] = info
            return info
        }
        let after = try list()
        guard let first = before["AllDisks"] as? [String], let last = after["AllDisks"] as? [String],
              Set(first) == Set(last) else { throw changed() }
        let confirmed = try read(after, dmgRoots: dmgRoots) { device in
            guard let info = hardware[device] else { throw changed() }
            return info
        }
        guard confirmed == initial else { throw changed() }
        return confirmed
    }

    private static func changed() -> EjectDiskSystemError {
        .init(message: "Disk changed or is protected")
    }

    /// A single list snapshot contains partitions, APFS stores, volumes and mounted
    /// snapshots. Only the backing drives need an additional hardware inquiry.
    static func read(_ list: [String: Any], dmgRoots: Set<String>,
                     driveInfo: (String) throws -> [String: Any]) throws -> [EjectDisk] {
        guard let devices = list["AllDisks"] as? [String],
              let drives = list["AllDisksAndPartitions"] as? [[String: Any]] else { throw unavailable() }
        var infos = [String: [String: Any]]()
        var containers = [[String: Any]]()
        func insert(_ identifier: String, _ value: [String: Any]) throws {
            guard wholeDisk(identifier) != nil, infos[identifier] == nil else { throw unavailable() }
            infos[identifier] = value
        }
        for drive in drives {
            guard let id = drive["DeviceIdentifier"] as? String, wholeDisk(id) == id else { throw unavailable() }
            if let volumes = drive["APFSVolumes"] as? [[String: Any]] {
                guard let stores = drive["APFSPhysicalStores"] as? [[String: Any]] else { throw unavailable() }
                try insert(id, drive)
                // Some macOS releases also include MountedSnapshots in the flat APFSVolumes array.
                let snapshots = Set(volumes.flatMap { $0["MountedSnapshots"] as? [[String: Any]] ?? [] }
                    .compactMap { $0["SnapshotBSD"] as? String })
                let baseVolumes = volumes.filter { !snapshots.contains($0["DeviceIdentifier"] as? String ?? "") }
                containers.append(["ContainerReference": id, "Volumes": baseVolumes, "PhysicalStores": stores])
                for volume in baseVolumes {
                    guard let identifier = volume["DeviceIdentifier"] as? String else { throw unavailable() }
                    var parent = volume
                    for snap in volume["MountedSnapshots"] as? [[String: Any]] ?? [] {
                        guard let snapshotID = snap["SnapshotBSD"] as? String else { throw unavailable() }
                        guard snapshotID.hasPrefix(identifier + "s") else { throw unavailable() }
                        // A Mac can boot from a snapshot of an external APFS disk. Its
                        // underlying system volume may have no mount point of its own.
                        if snap["SnapshotMountPoint"] as? String == "/" || snap["MountPoint"] as? String == "/"
                            || volumes.contains(where: { $0["DeviceIdentifier"] as? String == snapshotID && $0["MountPoint"] as? String == "/" }) {
                            parent["MountPoint"] = "/"
                        }
                        if devices.contains(snapshotID) {
                            try insert(snapshotID, ["APFSSnapshot": true])
                        }
                    }
                    try insert(identifier, parent)
                }
            } else {
                guard drive["Content"] as? String != "Apple_APFS_Container" else { throw unavailable() }
                let hardware = try driveInfo(id)
                guard hardware["DeviceIdentifier"] as? String == id, hardware["WholeDisk"] as? Bool == true else {
                    throw unavailable()
                }
                // A non-partitioned medium may itself contain the volume.
                if let uuid = drive["VolumeUUID"] as? String,
                   hardware["VolumeUUID"] as? String != uuid { throw changed() }
                try insert(id, hardware)
            }
            for partition in drive["Partitions"] as? [[String: Any]] ?? [] {
                guard let part = partition["DeviceIdentifier"] as? String else { throw unavailable() }
                try insert(part, partition)
            }
        }
        guard Set(infos.keys) == Set(devices) else { throw unavailable() }
        return try parse(devices: devices, apfs: ["Containers": containers], infos: infos, dmgRoots: dmgRoots)
    }

    static func parse(devices: [String], apfs: [String: Any], infos: [String: [String: Any]], dmgRoots: Set<String>) throws -> [EjectDisk] {
        guard let containers = apfs["Containers"] as? [[String: Any]] else { throw unavailable() }
        let listedDevices = Set(devices)
        guard listedDevices.count == devices.count else { throw unavailable() }
        var physicalByVolume: [String: String] = [:]
        var physicalStores: Set<String> = []
        var containerDevices: Set<String> = []
        var ambiguousRoots: Set<String> = []
        var ambiguousVolumes: Set<String> = []
        for container in containers {
            if let reference = container["ContainerReference"] as? String { containerDevices.insert(reference) }
            guard let rawStores = container["PhysicalStores"] as? [[String: Any]], !rawStores.isEmpty,
                  let volumes = container["Volumes"] as? [[String: Any]] else { throw unavailable() }
            let storeIDs = rawStores.compactMap { $0["DeviceIdentifier"] as? String }
            let stores = storeIDs.compactMap(wholeDisk)
            guard stores.count == rawStores.count, storeIDs.allSatisfy(listedDevices.contains) else {
                throw unavailable()
            }
            physicalStores.formUnion(storeIDs)
            if stores.count != 1 { ambiguousRoots.formUnion(stores) }
            for volume in volumes {
                guard let id = volume["DeviceIdentifier"] as? String, listedDevices.contains(id), physicalByVolume[id] == nil,
                      !ambiguousVolumes.contains(id) else { throw unavailable() }
                if stores.count == 1 { physicalByVolume[id] = stores[0] }
                else { ambiguousVolumes.insert(id) }
            }
        }
        var disks: [EjectDisk] = []
        for device in devices {
            guard let info = infos[device] else { throw unavailable() }
            if physicalStores.contains(device) || containerDevices.contains(device) { continue }
            // diskutil list includes mounted system snapshots (diskNsMsK).
            // They are views of their parent volume, not additional ejectable volumes.
            if info["APFSSnapshot"] as? Bool == true, let separator = device.lastIndex(of: "s"),
               let underlying = physicalByVolume[String(device[..<separator])] {
                if info["MountPoint"] as? String == "/" { ambiguousRoots.insert(underlying) }
                continue
            }
            let uuid = (info["VolumeUUID"] as? String) ?? ""
            let mounted = (info["MountPoint"] as? String).map { !$0.isEmpty } ?? false
            let filesystem = (info["FilesystemType"] as? String).map { !$0.isEmpty } ?? false
            let content = (info["Content"] as? String) ?? ""
            let roles = (info["APFSVolumeRoles"] as? [String] ?? []).map { $0.lowercased() }
            if !mounted && uuid.isEmpty && (content == "EFI" || content == "Apple_Boot" || roles.contains("recovery")) { continue }
            let partitionWithUnknownIdentity = wholeDisk(device) != device
            guard mounted || !uuid.isEmpty || filesystem || partitionWithUnknownIdentity else { continue }
            // Synthetic APFS devices must be mapped to a physical store or be protected.
            let isAPFS = info["APFSContainerReference"] != nil || info["APFSContainerUUID"] != nil
                || (info["FilesystemType"] as? String)?.lowercased() == "apfs"
            if isAPFS && physicalByVolume[device] == nil && !ambiguousVolumes.contains(device) {
                throw unavailable()
            }
            let root = physicalByVolume[device] ?? wholeDisk(device) ?? ""
            guard let rootInfo = infos[root] else { throw unavailable() }
            let image = dmgRoots.contains(root) && rootInfo["BusProtocol"] as? String == "Disk Image"
            if info["MountPoint"] as? String == "/" { ambiguousRoots.insert(root) }
            if rootInfo["Internal"] as? Bool == true && !image { continue }
            let isExternal = rootInfo["Internal"] as? Bool == false || image
            let ejectable = rootInfo["Ejectable"] as? Bool == true || image
            let eligible = !uuid.isEmpty && isExternal && ejectable && !ambiguousRoots.contains(root) && !ambiguousVolumes.contains(device)
            disks.append(.init(id: uuid, displayName: (info["VolumeName"] as? String) ?? device,
                               device: root, group: root, isImage: image, eligible: eligible))
        }
        return disks.filter { !ambiguousRoots.contains($0.group) }
    }

    private static func unavailable() -> EjectDiskSystemError {
        .init(message: "Disk information unavailable")
    }
}
