import ComposableArchitecture
import Foundation
import AppKit
import Extensions

struct EjectDiskClient: Sendable {
    var presentFailure: @MainActor @Sendable (String) -> Void = { _ in }
    var snapshot: @Sendable () async throws -> EjectDiskSnapshot
    var save: @Sendable (EjectDiskPreferences) async throws -> Void
    var eject: @Sendable () async throws -> [EjectDiskOutcome]
}

extension EjectDiskClient: DependencyKey {
    static let testValue = Self(
        snapshot: { .init(disks: [], preferences: .init(), outcomes: []) },
        save: { _ in },
        eject: { [] }
    )

    static let liveValue: Self = {
        let service = EjectDiskService()
        return Self(
            presentFailure: { message in
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Eject Discs".localized()
                alert.informativeText = message
                alert.runModal()
            },
            snapshot: { try await service.snapshot() },
            save: { try await service.save($0) },
            eject: { try await service.eject() }
        )
    }()
}
extension DependencyValues {
    var ejectDisk: EjectDiskClient {
        get { self[EjectDiskClient.self] }
        set { self[EjectDiskClient.self] = newValue }
    }
}

actor EjectDiskService {
    private var outcomes: [EjectDiskOutcome] = []
    private var running = false
    private let enumerate: @Sendable () throws -> [EjectDisk]
    private let perform: @Sendable (String) throws -> Void
    private let loadPreferences: @Sendable () throws -> EjectDiskPreferences
    private let savePreferences: @Sendable (EjectDiskPreferences) throws -> Void

    init(enumerate: @escaping @Sendable () throws -> [EjectDisk] = EjectDiskSystem.enumerate,
         perform: @escaping @Sendable (String) throws -> Void = EjectDiskSystem.eject,
         load: (@Sendable () throws -> EjectDiskPreferences)? = nil,
         save: (@Sendable (EjectDiskPreferences) throws -> Void)? = nil) {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "OnlySwitch", isDirectory: true)
        let url = directory.appendingPathComponent("EjectDiskPreferences.json")
        self.enumerate = enumerate
        self.perform = perform
        self.loadPreferences = load ?? {
            do {
                return try JSONDecoder().decode(EjectDiskPreferences.self, from: Data(contentsOf: url))
            } catch CocoaError.fileReadNoSuchFile {
                return .init()
            } catch {
                // Unreadable preferences must never disable previously saved exclusions.
                throw EjectDiskSystemError(message: "Disk information unavailable")
            }
        }
        self.savePreferences = save ?? { value in
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
        }
    }

    func snapshot() throws -> EjectDiskSnapshot {
        try .init(disks: enumerate(), preferences: loadPreferences(), outcomes: outcomes)
    }
    func save(_ preferences: EjectDiskPreferences) throws { try savePreferences(preferences) }

    func eject() async throws -> [EjectDiskOutcome] {
        guard !running else { throw EjectDiskSystemError(message: "Disk operation in progress") }
        running = true
        defer { running = false }
        let initial = try enumerate()
        let initialTargets = EjectDiskPolicy.targets(initial, preferences: try loadPreferences())
        var result: [EjectDiskOutcome] = []
        for target in initialTargets {
            await Task.yield()
            try Task.checkCancellation()
            let current: [EjectDisk]
            let preferences: EjectDiskPreferences
            do {
                current = try enumerate()
                preferences = try loadPreferences()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                result.append(.init(id: target.id, displayName: target.displayName, failure: error.localizedDescription))
                continue
            }
            let oldGroup = initial.filter { $0.group == target.group }
            let newGroup = current.filter { $0.group == target.group }
            guard Set(oldGroup.map(\.id)) == Set(newGroup.map(\.id)),
                  let match = EjectDiskPolicy.targets(current, preferences: preferences)
                    .first(where: { $0.id == target.id && $0.group == target.group && $0.device == target.device && $0.isImage == target.isImage }) else {
                result.append(.init(id: target.id, displayName: target.displayName, failure: "Disk changed or is protected"))
                continue
            }
            do {
                try Task.checkCancellation()
                try perform(match.device)
                result.append(.init(id: target.id, displayName: target.displayName, failure: nil))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                result.append(.init(id: target.id, displayName: target.displayName, failure: error.localizedDescription))
            }
        }
        outcomes = result
        return result
    }
}
