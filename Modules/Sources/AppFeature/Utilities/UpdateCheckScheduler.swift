//
//  UpdateCheckScheduler.swift
//  OnlySwitch
//

import Extensions
import Foundation

/// Decides whether a found update should be shown to the user again.
struct UpdateReminderPolicy: Equatable, Sendable {
    struct Prompt: Equatable, Sendable {
        let build: String
        let date: Date
    }

    /// The same build is shown at most once within this interval.
    var remindInterval: TimeInterval = 24 * 60 * 60

    func shouldPrompt(build: String, lastPrompt: Prompt?, now: Date) -> Bool {
        guard let lastPrompt, lastPrompt.build == build else { return true }
        return now.timeIntervalSince(lastPrompt.date) >= remindInterval
    }
}

/// Checks for a newer build on launch and then every hour, and brings up the update
/// window when one is found.
@MainActor
final class UpdateCheckScheduler {
    static let checkInterval: Duration = .seconds(60 * 60)

    private let reminders: UpdateReminders
    private let backgroundCheck: (@MainActor () -> Void)?
    private let isEnabled: @MainActor () -> Bool
    private let probe: @MainActor () async -> UpdateProbeResult
    private let presentUpdate: @MainActor (AvailableUpdate) -> Void
    private let now: @MainActor () -> Date
    private var task: Task<Void, Never>?

    init(
        defaults: UserDefaults = .standard,
        policy: UpdateReminderPolicy = UpdateReminderPolicy(),
        backgroundCheck: (@MainActor () -> Void)? = nil,
        isEnabled: @escaping @MainActor () -> Bool,
        probe: @escaping @MainActor () async -> UpdateProbeResult,
        presentUpdate: @escaping @MainActor (AvailableUpdate) -> Void,
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.reminders = UpdateReminders(defaults: defaults, policy: policy)
        self.backgroundCheck = backgroundCheck
        self.isEnabled = isEnabled
        self.probe = probe
        self.presentUpdate = presentUpdate
        self.now = now
    }

    static func live() -> UpdateCheckScheduler {
        let background: (@MainActor () -> Void)?
        if LocalUpdatePolicy.current == .signed {
            background = { Updater.shared.checkSignedLocalInBackground() }
        } else {
            background = nil
        }
        return UpdateCheckScheduler(
            backgroundCheck: background,
            isEnabled: { PreferencesObserver.shared.preferences.checkUpdateOnLaunch },
            probe: { await Updater.shared.probeForAutomaticUpdate() },
            presentUpdate: { Updater.shared.presentAutomaticUpdate($0) }
        )
    }

    func start(initialDelay: Duration = .seconds(10)) {
        guard task == nil else { return }
        task = Task { [weak self] in
            try? await Task.sleep(for: initialDelay)
            while !Task.isCancelled {
                guard await self?.runCheck() != nil else { return }
                try? await Task.sleep(for: Self.checkInterval)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    func runCheck() async {
        guard isEnabled() else { return }
        // Sparkle handles skipped builds and presentation in one background
        // session. Its delegate applies the same reminder policy before showing.
        if let backgroundCheck {
            backgroundCheck()
            return
        }
        guard case let .available(update) = await probe() else { return }
        // The preference may have been turned off while the network request was running.
        guard !Task.isCancelled, isEnabled() else { return }

        guard reminders.claim(build: update.build, at: now()) else { return }
        presentUpdate(update)
    }
}

@MainActor
struct UpdateReminders {
    let defaults: UserDefaults
    let policy: UpdateReminderPolicy

    func claim(build: String, at date: Date) -> Bool {
        guard policy.shouldPrompt(build: build, lastPrompt: lastPrompt, now: date) else { return false }
        record(build: build, at: date)
        return true
    }

    func record(build: String, at date: Date) {
        defaults.set(build, forKey: UserDefaults.Key.lastPromptedUpdateBuild)
        defaults.set(date, forKey: UserDefaults.Key.lastPromptedUpdateDate)
    }

    private var lastPrompt: UpdateReminderPolicy.Prompt? {
        guard let build = defaults.string(forKey: UserDefaults.Key.lastPromptedUpdateBuild),
              let date = defaults.object(forKey: UserDefaults.Key.lastPromptedUpdateDate) as? Date
        else { return nil }
        return UpdateReminderPolicy.Prompt(build: build, date: date)
    }
}
