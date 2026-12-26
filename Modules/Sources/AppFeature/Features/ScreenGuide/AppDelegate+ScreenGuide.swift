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
        KeyboardShortcuts.removeHandler(for: .talkAboutScreen)
        if enabled {
            KeyboardShortcuts.onKeyDown(for: .askAboutScreen) { [weak self] in
                guard KeyboardShortcuts.getShortcut(for: .askAboutScreen) != KeyboardShortcuts.getShortcut(for: .talkAboutScreen) else { return }
                self?.toggleScreenGuide()
            }
            KeyboardShortcuts.onKeyDown(for: .talkAboutScreen) { [weak self] in self?.talkScreenGuide(down: true) }
            KeyboardShortcuts.onKeyUp(for: .talkAboutScreen) { [weak self] in self?.talkScreenGuide(down: false) }
        } else {
            screenGuideCoordinator?.dismiss()
        }
    }

    private func talkScreenGuide(down: Bool) {
        guard ScreenGuidePreferencesClient.app.isEnabled() else { return }
        if screenGuideCoordinator == nil {
            screenGuideCoordinator = ScreenGuideCoordinator { [weak self] in self?.desktopPetController }
        }
        if down { screenGuideCoordinator?.talkKeyDown() } else { screenGuideCoordinator?.talkKeyUp() }
    }

    private func toggleScreenGuide() {
        guard ScreenGuidePreferencesClient.app.isEnabled() else { return }
        if screenGuideCoordinator == nil {
            screenGuideCoordinator = ScreenGuideCoordinator { [weak self] in self?.desktopPetController }
        }
        screenGuideCoordinator?.toggle()
    }
}
