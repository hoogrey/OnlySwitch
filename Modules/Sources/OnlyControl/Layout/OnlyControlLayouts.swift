import Foundation

/// Versioned collection. Unknown module IDs are deliberately retained in each layout.
public struct OnlyControlLayouts: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var name: String
        public var layout: OnlyControlLayout
    }
    public static let currentVersion = 1
    public static let maximumCount = 100
    public var canAdd: Bool { layouts.count < Self.maximumCount }
    public static let maximumImportBytes = 1_000_000
    public private(set) var version = currentVersion
    public private(set) var currentID: UUID
    public private(set) var layouts: [Item]

    public init(layout: OnlyControlLayout, name: String, id: UUID = UUID()) {
        let item = Item(id: id, name: name, layout: layout)
        currentID = item.id
        layouts = [item]
    }
    public var isValid: Bool {
        version == Self.currentVersion && !layouts.isEmpty && layouts.count <= Self.maximumCount &&
        Set(layouts.map(\.id)).count == layouts.count && layouts.contains { $0.id == currentID } &&
        layouts.allSatisfy { Self.validName($0.name) && $0.layout.version == OnlyControlLayout.currentVersion }
    }
    public var currentLayout: OnlyControlLayout {
        get { layouts.first { $0.id == currentID }?.layout ?? .init() }
        set { if let index = layouts.firstIndex(where: { $0.id == currentID }) { layouts[index].layout = newValue } }
    }
    public var currentName: String { layouts.first { $0.id == currentID }?.name ?? "" }
    public static func validName(_ name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 100 &&
        name.rangeOfCharacter(from: .controlCharacters) == nil
    }
    private static func validLayout(_ layout: OnlyControlLayout) -> Bool {
        layout.version == OnlyControlLayout.currentVersion && layout.entries.count <= 2000 && layout.removedIDs.count <= 2000 &&
        Set(layout.entries.map(\.id)).count == layout.entries.count &&
        layout.entries.allSatisfy { !$0.id.isEmpty && $0.id.count <= 512 } &&
        layout.removedIDs.allSatisfy { !$0.isEmpty && $0.count <= 512 }
    }
    @discardableResult public mutating func select(_ id: UUID) -> Bool {
        guard layouts.contains(where: { $0.id == id }) else { return false }
        currentID = id; return true
    }
    @discardableResult public mutating func duplicateCurrent(name: String) -> UUID {
        let item = Item(id: UUID(), name: uniqueName(name), layout: currentLayout)
        layouts.append(item); currentID = item.id; return item.id
    }
    private func uniqueName(_ name: String, excluding id: UUID? = nil) -> String {
        let base = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = Set(layouts.filter { $0.id != id }.map { $0.name.lowercased() })
        guard names.contains(base.lowercased()) else { return base }
        var number = 2
        while true {
            let suffix = " (\(number))"
            let candidate = String(base.prefix(100 - suffix.count)) + suffix
            if !names.contains(candidate.lowercased()) { return candidate }
            number += 1
        }
    }
    public mutating func create(name: String, layout: OnlyControlLayout) {
        let item = Item(id: UUID(), name: uniqueName(name), layout: layout)
        layouts.append(item); currentID = item.id
    }
    public mutating func renameCurrent(_ name: String) {
        guard Self.validName(name), let index = layouts.firstIndex(where: { $0.id == currentID }) else { return }
        if layouts[index].name != name { layouts[index].name = uniqueName(name, excluding: currentID) }
    }
    @discardableResult public mutating func deleteCurrent() -> Bool {
        guard layouts.count > 1, let index = layouts.firstIndex(where: { $0.id == currentID }) else { return false }
        layouts.remove(at: index); currentID = layouts[min(index, layouts.count - 1)].id; return true
    }
    private struct Export: Codable { let version: Int; let name: String; let layout: OnlyControlLayout }
    public enum ImportError: Error, Equatable { case invalid }
    public func exportCurrent() throws -> Data {
        guard Self.validLayout(currentLayout) else { throw ImportError.invalid }
        let data = try JSONEncoder().encode(Export(version: Self.currentVersion, name: currentName, layout: currentLayout))
        guard data.count <= Self.maximumImportBytes else { throw ImportError.invalid }
        return data
    }
    public mutating func importLayout(_ data: Data) throws {
        guard data.count <= Self.maximumImportBytes, canAdd,
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawLayout = raw["layout"] as? [String: Any],
              let entries = rawLayout["entries"] as? [[String: Any]],
              entries.allSatisfy({ ($0["id"] as? String) != nil && ($0["size"] as? String).flatMap(OnlyControlModuleSize.init(rawValue:)) != nil }),
              let value = try? JSONDecoder().decode(Export.self, from: data),
              value.version == Self.currentVersion, Self.validName(value.name), Self.validLayout(value.layout)
        else { throw ImportError.invalid }
        create(name: value.name, layout: value.layout)
    }
}
