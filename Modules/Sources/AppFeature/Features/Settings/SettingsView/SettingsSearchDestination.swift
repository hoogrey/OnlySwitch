import Foundation
import Tailscale

/// Restrict search to controls the running build can actually show. Pure search tests can supply any build.
struct SettingsSearchAvailability: Sendable {
    var signedUpdates = true
    var systemMajor = 27

    static var current: Self {
        Self(signedUpdates: LocalUpdatePolicy.current == .signed,
             systemMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    }

    func includes(_ key: String, on item: SettingsItem) -> Bool {
        switch (item, key) {
        case (.General, "Automatically Download Updates"), (.General, "Last Update Check"), (.General, "Open Release Page"), (.General, "Version History:"):
            signedUpdates
        case (.PermissionsHealth, "Screen Guide"), (.PermissionsHealth, "Screen Guide Microphone"), (.PermissionsHealth, "Open Microphone Settings"):
            systemMajor >= 26
        case (.PermissionsHealth, "Show hidden icons in a second row"), (.PermissionsHealth, "Use original menu bar icons"),
             (.HideMenubarIcons, "Show hidden icons in a second row"), (.HideMenubarIcons, "Use original menu bar icons"):
            systemMajor >= 15
        default: true
        }
    }
}

struct SettingsSearchDestination: Equatable, Sendable, Identifiable {
    let item: SettingsItem
    let key: String?
    var id: String { item.rawValue + "/" + (key ?? "") }

    var anchor: String? {
        guard let key else { return nil }
        switch item {
        case .General:
            switch key {
            case "Updates": return "Check For Update..."
            case "Automatically Download Updates", "Last Update Check", "Open Release Page", "Version History:",
                 "Check Updates on Launch", "Check For Update...", "Dock Preview Size", "Sound Wave Effect":
                return key
            default: return nil
            }
        case .Radio:
            switch key {
            case "Radio Backup Routes", "Radio Backup URLs": return "Radio Backup URLs"
            case "Radio Routes", "Radio Route Test", "Radio Route History", "Radio Route Select",
                 "Radio Favorites", "Radio Browse", "Radio Add Manually", "Volume", "Changing Station", "Soundtrack":
                return key
            default: return nil
            }
        case .Tailscale: return key
        case .PermissionsHealth:
            switch key {
            case "Open Microphone Settings": return "Screen Guide Microphone"
            case "Open Accessibility Settings", "Accessibility": return "Screen Test"
            case "Open Screen Recording Settings", "Screen Recording": return "Dock Preview"
            default: return key
            }
        case .Customize:
            switch key {
            case "Eject Discs", "Eject Disk Settings", "Only eject DMG disk images", "Exclude", "Eject eligible disks":
                return "Eject Disk Settings"
            default: return nil
            }
        case .HideMenubarIcons:
            return key == "Use original menu bar icons" || key == "Show hidden icons in a second row" ? key : nil
        default: return nil
        }
    }

    var tailscaleTab: TailscaleFeature.Tab? {
        guard item == .Tailscale, let key else { return nil }
        switch key {
        case "Tailscale Accounts", "Tailscale Add Account", "Tailscale Tailnet": return .accounts
        case "Tailscale Connection": return nil
        case "Tailscale Devices", "Tailscale Pin", "Tailscale Unpin", "Tailscale Check Connection": return .devices
        default: return .network
        }
    }
}

extension SettingsSearchResult {
    /// One actionable row per destination. Keep existing page results for settings without deep links.
    var destinations: [SettingsSearchDestination] {
        var anchors = Set<String>()
        var result = [SettingsSearchDestination]()
        for key in matchedKeys {
            let destination = SettingsSearchDestination(item: item, key: key)
            if let anchor = destination.anchor {
                if anchors.insert(anchor).inserted { result.append(destination) }
            } else if anchors.insert("").inserted {
                result.append(destination)
            }
        }
        return result.isEmpty ? [.init(item: item, key: nil)] : result
    }
}
