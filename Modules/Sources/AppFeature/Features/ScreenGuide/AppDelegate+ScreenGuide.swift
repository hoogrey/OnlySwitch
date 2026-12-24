import Foundation
import KeyboardShortcuts
import ScreenGuide

extension Notification.Name {
    static let screenGuideEnabledChanged = Notification.Name("OnlySwitch.screenGuideEnabledChanged")
}

extension AppDelegate {
    var askAboutScreenAction: (@MainActor () -> Void)? {
        guard #available(macOS 26.0, *) else { return nil }
        return { [weak self] in self?.toggleScreenGuide() }
    }

    func setupScreenGuide() {
        guard #available(macOS 26.0, *) else { return }
        NotificationCenter.default.addObserver(
            self, selector: #selector(updateScreenGuideAccess), name: .screenGuideEnabledChanged, object: nil
        )
        updateScreenGuideAccess()
    }

    @objc private func updateScreenGuideAccess() {
        let enabled = ScreenGuidePreferencesClient.app.isEnabled()
        desktopPetController?.setScreenGuideEnabled(enabled)
        KeyboardShortcuts.removeHandler(for: .askAboutScreen)
        if enabled {
            KeyboardShortcuts.onKeyDown(for: .askAboutScreen) { [weak self] in self?.toggleScreenGuide() }
        } else {
            screenGuideCoordinator?.dismiss()
        }
    }

    private func toggleScreenGuide() {
        guard ScreenGuidePreferencesClient.app.isEnabled() else { return }
        if screenGuideCoordinator == nil {
            screenGuideCoordinator = ScreenGuideCoordinator { [weak self] in self?.desktopPetController }
        }
        screenGuideCoordinator?.toggle()
    }
}
