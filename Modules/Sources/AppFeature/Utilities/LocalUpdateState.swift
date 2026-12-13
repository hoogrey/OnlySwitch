import Combine
import Dependencies
import Foundation
import OSLog
import Extensions

/// A download is never an instruction to install. Sparkle's own automatic download
/// option schedules installation on quit, so it stays disabled for Local releases.
@MainActor
final class LocalUpdateState: ObservableObject {
    static let shared = LocalUpdateState(defaults: .standard)

    @Published var automaticallyDownloads: Bool {
        didSet {
            defaults.set(automaticallyDownloads, forKey: Self.downloadKey)
            if !automaticallyDownloads { cancelDownload() }
        }
    }
    @Published private(set) var lastCheck: Date?
    @Published private(set) var downloadProgress: Double?

    private static let downloadKey = "localUpdateAutomaticallyDownloads"
    private static let lastCheckKey = "localUpdateLastCheck"
    private let defaults: UserDefaults
    private(set) var download: Task<Void, Never>?
    private var generation = 0
    private var pending: LocalUpdateArchive?
    private var cached: (archive: LocalUpdateArchive, data: Data)?
    private var activeRequest: URLRequest?
    @Dependency(\.localUpdateDownload) private var client

    init(defaults: UserDefaults) {
        self.defaults = defaults
        automaticallyDownloads = defaults.bool(forKey: Self.downloadKey)
        lastCheck = defaults.object(forKey: Self.lastCheckKey) as? Date
    }

    func recordCheck(at date: Date) {
        lastCheck = date
        defaults.set(date, forKey: Self.lastCheckKey)
    }

    func cancelDownload() {
        generation &+= 1
        download?.cancel()
        download = nil
        pending = nil
        cached = nil
        downloadProgress = nil
    }

    func prefetch(_ archive: LocalUpdateArchive) {
        guard automaticallyDownloads, pending != archive, cached?.archive != archive else { return }
        cancelDownload()
        pending = archive
        downloadProgress = 0
        download = Task { [weak self, client, generation] in
            do {
                try Task.checkCancellation()
                let data = try await client.fetch(archive) { [weak self] fraction in
                    Task { @MainActor in
                        guard let self, self.generation == generation, self.pending == archive else { return }
                        self.downloadProgress = max(self.downloadProgress ?? 0, min(fraction, 1))
                    }
                }
                try Task.checkCancellation()
                self?.cached = (archive, data)
            } catch {
                guard !Task.isCancelled else { return }
                Logger.app.warning("Local update prefetch failed")
            }
            self?.pending = nil
            self?.downloadProgress = nil
            self?.download = nil
        }
    }

    /// Seed the downloader's default URL cache only after confirmation. Eviction
    /// simply causes a fresh download from the same signed, versioned URL.
    func prepareDownload(_ request: NSMutableURLRequest, archive: LocalUpdateArchive) {
        defer { cancelDownload() }
        guard let cached, archive == cached.archive, request.url == archive.url,
              let response = HTTPURLResponse(url: archive.url, statusCode: 200, httpVersion: nil,
                  headerFields: ["Content-Type": "application/zip", "Content-Length": String(archive.size)])
        else { return }
        request.cachePolicy = .returnCacheDataElseLoad
        let value = CachedURLResponse(response: response, data: cached.data)
        activeRequest = request as URLRequest
        URLCache.shared.storeCachedResponse(value, for: request as URLRequest)
    }

    func finishDownload() {
        if let activeRequest { URLCache.shared.removeCachedResponse(for: activeRequest) }
        activeRequest = nil
    }
}

struct LocalUpdateDownload: Sendable, DependencyKey {
    var fetch: @Sendable (LocalUpdateArchive, @escaping @Sendable (Double) -> Void) async throws -> Data

    static let testValue = Self { _, _ in throw URLError(.notConnectedToInternet) }
    static let liveValue = Self { archive, progress in
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForResource = 600
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let delegate = ProgressDelegate(size: archive.size, progress: progress)
        let (file, response) = try await session.download(for: URLRequest(url: archive.url), delegate: delegate)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let key = Data(base64Encoded: LocalUpdatePolicy.publicKey) else { throw URLError(.badServerResponse) }
        try Task.checkCancellation()
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        guard archive.verifies(data, publicKey: key) else { throw URLError(.cannotDecodeContentData) }
        return data
    }

    private final class ProgressDelegate: NSObject, URLSessionDownloadDelegate {
        let size: UInt64
        let progress: @Sendable (Double) -> Void

        init(size: UInt64, progress: @escaping @Sendable (Double) -> Void) {
            self.size = size
            self.progress = progress
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            let allowed = ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"]
            guard let url = request.url, url.scheme == "https", let host = url.host, allowed.contains(host),
                  url.user == nil, url.password == nil, url.port == nil else { return completionHandler(nil) }
            completionHandler(request)
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didFinishDownloadingTo location: URL) {}

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
            guard totalBytesWritten <= size else { return downloadTask.cancel() }
            progress(Double(totalBytesWritten) / Double(size))
        }
    }
}

extension DependencyValues {
    var localUpdateDownload: LocalUpdateDownload {
        get { self[LocalUpdateDownload.self] }
        set { self[LocalUpdateDownload.self] = newValue }
    }
}
