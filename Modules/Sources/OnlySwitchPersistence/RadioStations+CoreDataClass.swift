import CoreData
import Foundation
import Extensions

/// Hand-written replacement for Xcode's Core Data `class` code generation,
/// which a Swift package cannot rely on. Mirrors "OnlySwitch 4.xcdatamodel".
@objc(RadioStations)
public final class RadioStations: NSManagedObject {
    @nonobjc public class func fetchRequest() -> NSFetchRequest<RadioStations> {
        NSFetchRequest<RadioStations>(entityName: "RadioStations")
    }

    @NSManaged public var backupURLsJSON: String?
    @NSManaged public var browserStationID: String?
    @NSManaged public var favicon: String?
    @NSManaged public var id: UUID?
    @NSManaged public var timestamp: Date?
    @NSManaged public var title: String?
    @NSManaged public var url: String?

    public var backupURLs: [String] {
        get {
            guard let data = backupURLsJSON?.data(using: .utf8),
                  let values = try? JSONDecoder().decode([String].self, from: data) else { return [] }
            return RadioBackupURLs.cleaned(values, primary: url ?? "")
        }
        set {
            let values = RadioBackupURLs.cleaned(newValue, primary: url ?? "")
            backupURLsJSON = (try? JSONEncoder().encode(values)).flatMap { String(data: $0, encoding: .utf8) }
        }
    }
}

extension RadioStations: Identifiable {}
