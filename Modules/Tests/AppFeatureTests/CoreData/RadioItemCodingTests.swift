import Foundation
import Testing
@testable import AppFeature

struct RadioItemCodingTests {
    @Test func legacyAndNewJSONPreserveBackupRoutes() throws {
        let old = try JSONDecoder().decode(RadioItem.self, from: Data(#"{"name":"Old","url":"https://old.example/live"}"#.utf8))
        #expect(old.backupURLs.isEmpty)
        let item = RadioItem(name: "New", url: "https://main.example/live", backupURLs: ["https://one.example/live", "https://two.example/live"])
        let decoded = try JSONDecoder().decode(RadioItem.self, from: JSONEncoder().encode(item))
        #expect(decoded.backupURLs == item.backupURLs)
    }
}
