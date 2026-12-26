import AVFoundation
import Extensions

enum PermissionObservation: Equatable, Sendable {
    case reportedAvailable, needsChecking, notDetermined, denied, restricted

    init(reportedAvailable: Bool) {
        self = reportedAvailable ? .reportedAvailable : .needsChecking
    }

    init(microphone: AVAuthorizationStatus) {
        switch microphone {
        case .authorized: self = .reportedAvailable
        case .notDetermined: self = .notDetermined
        case .denied: self = .denied
        case .restricted: self = .restricted
        @unknown default: self = .needsChecking
        }
    }

    var titleKey: String {
        switch self {
        case .reportedAvailable: "System reports access available"
        case .needsChecking: "Permission needs checking"
        case .notDetermined: "Permission Not Requested"
        case .denied: "Permission Denied"
        case .restricted: "Permission Restricted"
        }
    }
}

/// Availability and configuration are independent of what macOS reports about access.
struct PermissionsHealthSnapshot: Equatable, Sendable {
    var accessibility: PermissionObservation
    var screenRecording: PermissionObservation
    var microphone: PermissionObservation = .needsChecking
    var systemMajor = 14
    var dockEnabled = false
    var skywalkEnabled = false
    var skywalkActEnabled = false
    var secondRowEnabled = false
    var originalIconsEnabled = false

    var supportsSkywalk: Bool { systemMajor >= 26 }
    var supportsSecondRow: Bool { systemMajor >= 15 }
    var usesOriginalIcons: Bool { supportsSecondRow && secondRowEnabled && originalIconsEnabled }
    var requiresSkywalkAccessibility: Bool { supportsSkywalk && skywalkEnabled && skywalkActEnabled }

    /// Optional voice support never triggers a post-update warning.
    var reviewSummary: String {
        let checkAX = accessibility != .reportedAvailable
        let checkRecording = screenRecording != .reportedAvailable
        var features = [String]()
        var missing = [String]()
        if checkAX {
            features.append("Screen Test".localized())
            missing.append("Accessibility".localized())
        }
        if checkRecording { missing.append("Screen Recording".localized()) }
        if missing.isEmpty { return "Permission status explanation".localized() }

        features.append("Dock Preview".localized())
        if supportsSkywalk && skywalkEnabled && (checkRecording || (requiresSkywalkAccessibility && checkAX)) {
            features.append("Screen Guide".localized())
        }
        if supportsSecondRow && secondRowEnabled && (checkAX || (usesOriginalIcons && checkRecording)) {
            features.append("Show hidden icons in a second row".localized())
        }
        return features.joined(separator: " · ") + "\n" +
            (["Permission needs checking".localized()] + missing).joined(separator: " · ")
    }
}
