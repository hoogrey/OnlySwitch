import AppKit
import AVFoundation
import ScreenGuide
import ApplicationServices
import CoreGraphics
import Dependencies
import Extensions

enum PermissionSettingsDestination: Equatable, Sendable {
    case accessibility, screenRecording, microphone

    var buttonKey: String {
        switch self {
        case .accessibility: "Open Accessibility Settings"
        case .screenRecording: "Open Screen Recording Settings"
        case .microphone: "Open Microphone Settings"
        }
    }

    var url: URL {
        switch self {
        case .accessibility: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        case .microphone: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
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
            let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
            let guide = ScreenGuidePreferencesClient.app
            let preferences = Preferences.shared
            return PermissionsHealthSnapshot(
                accessibility: .init(reportedAvailable: AXIsProcessTrusted()),
                screenRecording: .init(reportedAvailable: CGPreflightScreenCaptureAccess()),
                microphone: major >= 26 ? .init(microphone: AVCaptureDevice.authorizationStatus(for: .audio)) : .needsChecking,
                systemMajor: major,
                dockEnabled: preferences.dockPreviewEnabled,
                skywalkEnabled: guide.isEnabled(),
                skywalkActEnabled: guide.allowsAct(),
                secondRowEnabled: preferences.resolvedMenuBarStyle == .secondRow,
                originalIconsEnabled: preferences.showLiveMenuBarIcons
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
