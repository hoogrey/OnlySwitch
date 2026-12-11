import Foundation

/// Preferences stores this toggle as JSON-encoded Data, including in settings backups.
enum RadioVisualizerPreference {
    static func isEnabled(_ stored: Data) -> Bool {
        (try? JSONDecoder().decode(Bool.self, from: stored)) ?? true
    }
}
