import Foundation

struct EjectDiskPreferences: Equatable, Codable, Sendable {
    var diskImagesOnly = false
    var excludedIdentifiers: Set<String> = []
}

struct EjectDisk: Equatable, Sendable, Identifiable {
    let id: String
    let displayName: String
    let device: String
    let group: String
    let isImage: Bool
    let eligible: Bool
}

struct EjectDiskOutcome: Equatable, Sendable, Identifiable {
    let id: String
    let displayName: String
    let failure: String?
}

enum EjectDiskPolicy {
    static func targets(_ disks: [EjectDisk], preferences: EjectDiskPreferences) -> [EjectDisk] {
        let groups = Dictionary(grouping: disks, by: \.group)
        let identities = Dictionary(grouping: disks, by: \.id)
        return groups.values.compactMap { group in
            guard !group.isEmpty,
                  group.allSatisfy({ $0.eligible && !$0.id.isEmpty && !$0.group.isEmpty }),
                  group.allSatisfy({ !preferences.excludedIdentifiers.contains($0.id) }),
                  !preferences.diskImagesOnly || group.allSatisfy(\.isImage),
                  group.allSatisfy({ identities[$0.id]?.count == 1 }) else { return nil }
            return group.sorted { $0.id < $1.id }.first
        }.sorted { $0.id < $1.id }
    }
}

struct EjectDiskSnapshot: Equatable, Sendable {
    var disks: [EjectDisk]
    var preferences: EjectDiskPreferences
    var outcomes: [EjectDiskOutcome]

    func isExcluded(_ disk: EjectDisk) -> Bool {
        disks.contains { $0.group == disk.group && preferences.excludedIdentifiers.contains($0.id) }
    }

    func canIdentify(_ disk: EjectDisk) -> Bool {
        !disk.id.isEmpty && disks.filter { $0.id == disk.id }.count == 1
    }

    var offlineExclusions: [String] {
        preferences.excludedIdentifiers.subtracting(Set(disks.map(\.id))).sorted()
    }
}
