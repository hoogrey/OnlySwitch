import Extensions
import Foundation

@MainActor
struct PermissionUpdateTracker {
    let defaults: UserDefaults
    private let key = "localPermissionCheckVersion"

    func record(_ version: String) -> Bool {
        let previous = defaults.string(forKey: key)
        guard previous != version else { return false }
        defaults.set(version, forKey: key)
        // Earlier Local builds saved switch preferences but had no version marker.
        return previous != nil || defaults.object(forKey: UserDefaults.Key.SwitchState) != nil
    }

    static func recordLaunch() -> Bool {
        guard AppBuildConfiguration.current.isLocal,
              let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
              let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String else { return false }
        return Self(defaults: .standard).record("\(version)-\(build)")
    }
}
