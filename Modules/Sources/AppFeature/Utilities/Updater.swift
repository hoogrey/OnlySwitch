//
//  Updater.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2023/10/12.
//

import AppKit
import Dependencies
import Extensions
import OSLog
import Sparkle

/// An update found by Sparkle or the Local release checker.
struct AvailableUpdate: Equatable, Sendable {
    /// Sparkle build number, or the normalized Local release version.
    let build: String
    /// User-facing release version, e.g. "3.6.0".
    let displayVersion: String

    var displayText: String {
        displayVersion == build ? build : "\(displayVersion) (\(build))"
    }
}

enum UpdateProbeResult: Equatable, Sendable {
    case available(AvailableUpdate)
    case upToDate
    /// Another Sparkle session (for example the update window) is already running.
    case busy
    case failed
}

/// Only personal ad-hoc builds use the browser-only GitHub release checker.
@MainActor
final class Updater {
    static let shared = Updater(route: .current)

    private let delegate: UpdaterDelegate
    private let localCheck: (@Sendable () async -> UpdateProbeResult)?
    private let localPresenter: (@MainActor (UpdateProbeResult) -> Void)?
    private var localAlertVisible = false
    private(set) var localManualCheckInProgress = false
    private var localManualGeneration = 0
    private var localTask: Task<UpdateProbeResult, Never>?
    private let updaterController: SPUStandardUpdaterController?
    private var probeContinuations: [CheckedContinuation<UpdateProbeResult, Never>] = []
    private var probeTimeoutTask: Task<Void, Never>?
    private var showWindowAfterProbe = false

    /// Safety net in case Sparkle never reports the end of a probe.
    private static let probeTimeout: Duration = .seconds(60)

    init(route: LocalUpdatePolicy, localCheck: (@Sendable () async -> UpdateProbeResult)? = nil,
         localPresenter: (@MainActor (UpdateProbeResult) -> Void)? = nil) {
        self.localPresenter = localPresenter
        let signed = route == .signed
        delegate = UpdaterDelegate(signedLocal: signed)
        if route == .manual {
            @Dependency(\.localReleaseClient) var client
            let releaseClient = client
            self.localCheck = localCheck ?? { await releaseClient.check() }
        } else {
            self.localCheck = nil
        }
        guard signed || route == .official else {
            updaterController = nil
            return
        }
        let controller = SPUStandardUpdaterController(
            startingUpdater: !signed,
            updaterDelegate: delegate,
            userDriverDelegate: nil
        )
        if signed {
            // Disable even a persisted Sparkle scheduler preference before startup.
            controller.updater.automaticallyChecksForUpdates = false
            do {
                try controller.updater.start()
            } catch {
                Logger.app.error("Failed to start the Local updater")
                updaterController = nil
                return
            }
        }
        updaterController = controller
        delegate.retryManual = { [weak self] in self?.showUpdateWindow() }
        delegate.onProbeFinished = { [weak self] result in
            self?.finishProbe(with: result)
        }
    }

    func checkSignedLocalInBackground() {
        guard delegate.signedLocal, let updater = updaterController?.updater,
              updater.canCheckForUpdates, !updater.sessionInProgress else { return }
        delegate.backgroundPending = true
        LocalUpdateState.shared.recordCheck(at: Date())
        updater.checkForUpdatesInBackground()
    }

    /// Starts an interactive update check.
    nonisolated static func checkForUpdates() {
        Task { @MainActor in
            shared.showUpdateWindow()
        }
    }

    func showUpdateWindow() {
        if localCheck != nil {
            Task {
                _ = await checkAndPresentLocal()
            }
            return
        }
        guard let updaterController else {
            presentLocalResult(.failed)
            return
        }
        if delegate.backgroundPending {
            delegate.manualPending = true
            return
        }
        if delegate.signedLocal && !updaterController.updater.sessionInProgress {
            LocalUpdateState.shared.recordCheck(at: Date())
        }
        // Sparkle ignores `checkForUpdates` while a probe session runs; show it once the probe ends.
        guard probeContinuations.isEmpty else {
            showWindowAfterProbe = true
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        updaterController.checkForUpdates(nil)
    }

    /// Silently checks for updates. Sparkle does not report skipped builds.
    func probeForUpdate() async -> UpdateProbeResult {
        if let localCheck {
            if let localTask { return await localTask.value }
            let task = Task { await localCheck() }
            localTask = task
            let result = await task.value
            localTask = nil
            return result
        }
        guard let updater = updaterController?.updater else { return .failed }
        if probeContinuations.isEmpty {
            // Sparkle silently ignores the request when the updater failed to start or is busy.
            guard updater.canCheckForUpdates else {
                return updater.sessionInProgress ? .busy : .failed
            }
        }
        return await withCheckedContinuation { continuation in
            probeContinuations.append(continuation)
            guard probeContinuations.count == 1 else { return }
            updater.checkForUpdateInformation()
            probeTimeoutTask = Task { [weak self] in
                try? await Task.sleep(for: Self.probeTimeout)
                guard !Task.isCancelled else { return }
                Logger.app.error("Update check timed out")
                self?.finishProbe(with: .failed)
            }
        }
    }

    func probeForAutomaticUpdate() async -> UpdateProbeResult {
        guard localCheck != nil else { return await probeForUpdate() }
        guard !localManualCheckInProgress else { return .busy }
        let generation = localManualGeneration
        let result = await probeForUpdate()
        guard !localManualCheckInProgress, generation == localManualGeneration else { return .busy }
        return result
    }

    @discardableResult
    func checkAndPresentLocal() async -> UpdateProbeResult? {
        guard localCheck != nil, !localManualCheckInProgress, !localAlertVisible else { return nil }
        localManualCheckInProgress = true
        localManualGeneration &+= 1
        defer { localManualCheckInProgress = false }
        let result = await probeForUpdate()
        guard !Task.isCancelled else { return nil }
        presentLocalResult(result)
        return result
    }

    func presentLocalResult(_ result: UpdateProbeResult) {
        guard !localAlertVisible else { return }
        localAlertVisible = true
        defer { localAlertVisible = false }
        if let localPresenter {
            localPresenter(result)
            return
        }
        let alert = NSAlert()
        switch result {
        case let .available(update):
            alert.messageText = "Local Update Available".localized()
            alert.informativeText = "Local Update Available Message".localizeWithFormat(arguments: update.displayVersion)
            alert.addButton(withTitle: "Open Release Page".localized())
            alert.addButton(withTitle: "Cancel".localized())
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(LocalReleaseClient.releasePage)
            }
        case .upToDate:
            alert.messageText = "You’re up to date!".localized()
            alert.addButton(withTitle: "OK".localized())
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        case .failed, .busy:
            alert.messageText = "Update Check Failed".localized()
            alert.informativeText = "Local Update Check Failed Message".localized()
            alert.addButton(withTitle: "OK".localized())
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    func presentAutomaticUpdate(_ update: AvailableUpdate) {
        if localCheck != nil {
            guard !localManualCheckInProgress else { return }
            presentLocalResult(.available(update))
        }
        else { showUpdateWindow() }
    }

    private func finishProbe(with result: UpdateProbeResult) {
        probeTimeoutTask?.cancel()
        probeTimeoutTask = nil
        let continuations = probeContinuations
        probeContinuations.removeAll()
        continuations.forEach { $0.resume(returning: result) }

        guard showWindowAfterProbe else { return }
        showWindowAfterProbe = false
        // Let Sparkle finish tearing down the probe session first.
        DispatchQueue.main.async { [weak self] in
            self?.showUpdateWindow()
        }
    }
}

@MainActor
private final class UpdaterDelegate: NSObject, SPUUpdaterDelegate {
    let signedLocal: Bool
    var backgroundPending = false
    var manualPending = false
    var retryManual: (() -> Void)?
    private let reminders = UpdateReminders(defaults: .standard, policy: UpdateReminderPolicy())
    private var archive: LocalUpdateArchive?

    init(signedLocal: Bool) {
        self.signedLocal = signedLocal
    }

    func feedURLString(for updater: SPUUpdater) -> String? {
        signedLocal ? LocalUpdatePolicy.feed : nil
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem,
                 updateCheck: SPUUpdateCheck) throws {
        guard signedLocal else { return }
        guard let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String,
              let validated = LocalUpdateArchive.validated(item, installed: build) else {
            throw NSError(domain: SUSparkleErrorDomain, code: Int(SUError.appcastParseError.rawValue),
                          userInfo: [NSLocalizedDescriptionKey: "Update Check Failed".localized()])
        }
        if updateCheck == .updatesInBackground {
            guard !manualPending, PreferencesObserver.shared.preferences.checkUpdateOnLaunch,
                  reminders.claim(build: item.versionString, at: Date()) else { throw CancellationError() }
            LocalUpdateState.shared.prefetch(validated)
        }
        archive = validated
        backgroundPending = false
    }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice,
                 forUpdate item: SUAppcastItem, state: SPUUserUpdateState) {
        guard signedLocal else { return }
        if choice == .skip { LocalUpdateState.shared.cancelDownload() }
        if choice == .dismiss {
            // A manual “Remind Me Later” must also defer the next automatic prompt.
            reminders.record(build: item.versionString, at: Date())
        }
    }

    func updater(_ updater: SPUUpdater, willDownloadUpdate item: SUAppcastItem, with request: NSMutableURLRequest) {
        guard signedLocal, let archive else { return }
        LocalUpdateState.shared.prepareDownload(request, archive: archive)
    }

    func updater(_ updater: SPUUpdater, didDownloadUpdate item: SUAppcastItem) {
        if signedLocal { LocalUpdateState.shared.finishDownload() }
    }

    var onProbeFinished: ((UpdateProbeResult) -> Void)?
    private var foundUpdate: AvailableUpdate?

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        foundUpdate = AvailableUpdate(build: item.versionString, displayVersion: item.displayVersionString)
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        if signedLocal {
            LocalUpdateState.shared.finishDownload()
            archive = nil
            backgroundPending = false
            if manualPending {
                manualPending = false
                Task { @MainActor [weak self] in self?.retryManual?() }
            }
        }
        let found = foundUpdate
        foundUpdate = nil
        guard updateCheck == .updateInformation else { return }

        if let found {
            onProbeFinished?(.available(found))
        } else if let error = error as NSError?,
                  !(error.domain == SUSparkleErrorDomain && error.code == Int(SUError.noUpdateError.rawValue)) {
            Logger.app.error("Update check failed: \(error.localizedDescription)")
            onProbeFinished?(.failed)
        } else {
            onProbeFinished?(.upToDate)
        }
    }
}
