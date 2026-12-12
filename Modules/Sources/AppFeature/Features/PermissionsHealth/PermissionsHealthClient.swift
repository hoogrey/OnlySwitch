import AppKit
import ApplicationServices
import CoreGraphics
import Dependencies
import Extensions

enum PermissionObservation: Equatable, Sendable {
    case reportedAvailable, needsChecking
    init(reportedAvailable: Bool) {
        self = reportedAvailable ? .reportedAvailable : .needsChecking
    }
}

struct PermissionsHealthSnapshot: Equatable, Sendable {
    var accessibility: PermissionObservation
    var screenRecording: PermissionObservation
}

enum PermissionSettingsDestination: Equatable, Sendable {
    case accessibility, screenRecording
    var url: URL {
        switch self {
        case .accessibility: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        case .screenRecording: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        }
    }
}

struct PermissionsHealthClient: Sendable {
    var showReview: @MainActor @Sendable () -> Void = {}
    var inspect: @MainActor @Sendable () -> PermissionsHealthSnapshot
    var openSettings: @MainActor @Sendable (PermissionSettingsDestination) -> Bool
}

extension PermissionsHealthClient: DependencyKey {
    static let liveValue = Self(
        showReview: {
            SettingsVM.shared.selection = .PermissionsHealth
            SettingsWindow.shared.show()
        },
        inspect: {
            PermissionsHealthSnapshot(
                accessibility: .init(reportedAvailable: AXIsProcessTrusted()),
                screenRecording: .init(reportedAvailable: CGPreflightScreenCaptureAccess())
            )
        },
        openSettings: { NSWorkspace.shared.open($0.url) }
    )
    static let testValue = Self(
        inspect: { .init(accessibility: .needsChecking, screenRecording: .needsChecking) },
        openSettings: { _ in false }
    )
}

extension DependencyValues {
    var permissionsHealth: PermissionsHealthClient {
        get { self[PermissionsHealthClient.self] }
        set { self[PermissionsHealthClient.self] = newValue }
    }
}

extension PermissionsHealthSnapshot {
    var reviewSummary: String {
        let features = ["Screen Test".localized(), "Dock Preview".localized()].joined(separator: " · ")
        if accessibility == .needsChecking {
            let missing = screenRecording == .needsChecking
                ? ["Accessibility".localized(), "Screen Recording".localized()]
                : ["Accessibility".localized()]
            return features + "\n" + "Permission needs checking".localized() + " · " + missing.joined(separator: " · ")
        }
        if screenRecording == .needsChecking {
            return "Dock Preview".localized() + " · " + "Screen Recording".localized() + "\n" + "Permission needs checking".localized()
        }
        return features + "\n" + "Permission status explanation".localized()
    }
}
