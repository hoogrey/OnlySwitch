//
//  AboutVM.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/2/5.
//

import Foundation
import Dependencies
import Alamofire
import Networking
import OSLog
import Extensions

@MainActor
class AboutVM:ObservableObject {
    @Published var downloadCount: Int = 0
    @Published var updateHistoryInfo: String = ""
    @Published var updateHistoryList = [String]()
    
    let isLocal: Bool
    @Published private(set) var isLocalHistoryLoading = false
    @Published private(set) var localHistoryLoaded = false
    @Dependency(\.localReleaseClient) private var localReleaseClient
    private var presenter = GitHubPresenter()

    init(isLocal: Bool = AppBuildConfiguration.current.isLocal) {
        self.isLocal = isLocal
    }

    private var localHistoryRequestID: UUID?

    func loadLocalHistory() async {
        let requestID = UUID()
        localHistoryRequestID = requestID
        isLocalHistoryLoading = true
        defer {
            if localHistoryRequestID == requestID { isLocalHistoryLoading = false }
        }
        do {
            let history = try await localReleaseClient.history()
            try Task.checkCancellation()
            guard localHistoryRequestID == requestID else { return }
            updateHistoryList = history.map(\.text)
            localHistoryLoaded = true
        } catch {
            guard !Task.isCancelled, localHistoryRequestID == requestID else { return }
            updateHistoryList = []
            localHistoryLoaded = true
            Logger.settings.warning("Local release history unavailable")
        }
    }

    func requestReleases() {
        presenter.requestReleases(releaseType: GitHubRelease.self) { [self] result in
            switch result {
            case .success:
                self.downloadCount = presenter.downloadCount
                self.updateHistoryInfo = presenter.updateHistoryInfo
                self.updateHistoryList = presenter.updateHistoryList
            case let .failure(error):
                Logger.settings.error("\(error.localizedDescription)")
            }
        }
    }
    
}
