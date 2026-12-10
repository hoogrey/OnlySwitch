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

/// Routes official builds through Sparkle and Local builds through GitHub Releases.
/// Sparkle compares build numbers; Local compares numeric marketing versions.
@MainActor
final class Updater {
    static let shared = Updater(configuration: .current)

    private let delegate = UpdaterDelegate()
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

    init(configuration: AppBuildConfiguration, localCheck: (@Sendable () async -> UpdateProbeResult)? = nil,
         localPresenter: (@MainActor (UpdateProbeResult) -> Void)? = nil) {
        self.localPresenter = localPresenter
        @Dependency(\.localReleaseClient) var client
        let releaseClient = client
        self.localCheck = configuration.isLocal ? (localCheck ?? { await releaseClient.check() }) : nil
        guard !configuration.isLocal else {
            updaterController = nil
            return
        }
        updaterController = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: delegate,
            userDriverDelegate: nil
        )
        delegate.onProbeFinished = { [weak self] result in
            self?.finishProbe(with: result)
        }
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
        guard let updaterController else { return }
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
    var onProbeFinished: ((UpdateProbeResult) -> Void)?
    private var foundUpdate: AvailableUpdate?

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        foundUpdate = AvailableUpdate(build: item.versionString, displayVersion: item.displayVersionString)
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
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
