import Dependencies
import Foundation

public struct RadioRouteMeasurement: Equatable, Sendable {
    public let routeIndex: Int
    public let milliseconds: Double?
    public let failed: Bool
    public init(routeIndex: Int, milliseconds: Double?, failed: Bool) {
        self.routeIndex = routeIndex; self.milliseconds = milliseconds; self.failed = failed
    }
}

/// Measures request-to-first-byte time, not bandwidth or playback quality.
public struct RadioRouteProbe: Sendable {
    public var measure: @Sendable (Int, String) async throws -> RadioRouteMeasurement
}

extension RadioRouteProbe: DependencyKey {
    public static let liveValue = make(configuration: { .ephemeral })

    static func make(configuration: @escaping @Sendable () -> URLSessionConfiguration) -> Self {
        Self { index, address in
            try Task.checkCancellation()
            guard RadioStreamURL.isValid(address), let url = URL(string: address),
                  url.user == nil, url.password == nil else {
                return .init(routeIndex: index, milliseconds: nil, failed: true)
            }
            let config = configuration()
            config.timeoutIntervalForRequest = 10
            config.timeoutIntervalForResource = 15
            config.urlCache = nil
            config.httpCookieStorage = nil
            config.urlCredentialStorage = nil
            let delegate = RadioRouteRedirectDelegate()
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
            defer { session.invalidateAndCancel() }
            var request = URLRequest(url: url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let task = session.dataTask(with: request)
            let start = ContinuousClock.now
            task.resume()
            var iterator = delegate.firstByte.stream.makeAsyncIterator()
            let received = await iterator.next()
            try Task.checkCancellation()
            guard let received else {
                return .init(routeIndex: index, milliseconds: nil, failed: true)
            }
            let duration = start.duration(to: received).components
            let ms = Double(duration.seconds) * 1_000 + Double(duration.attoseconds) / 1e15
            return .init(routeIndex: index, milliseconds: ms, failed: false)
        }
    }

    public static let testValue = Self { index, _ in .init(routeIndex: index, milliseconds: nil, failed: true) }
}

/// A redirect never forwards credentials and cannot downgrade a secure connection.
final class RadioRouteRedirectDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var redirectCount = 0
    private static let maximumRedirects = 5

    // Time the first nonempty body callback even if the server never closes
    // the stream. The URL loading system can buffer data for MIME detection.
    let firstByte = AsyncStream<ContinuousClock.Instant>.makeStream(bufferingPolicy: .bufferingOldest(1))

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            firstByte.continuation.finish()
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !data.isEmpty else { return }
        firstByte.continuation.yield(.now)
        firstByte.continuation.finish()
        dataTask.cancel()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        firstByte.continuation.finish()
    }

    static func sanitizedRedirect(from source: URL, request: URLRequest) -> URLRequest? {
        guard let target = request.url, let scheme = target.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let host = target.host, !host.isEmpty,
              target.user == nil, target.password == nil,
              !(source.scheme?.lowercased() == "https" && scheme != "https") else { return nil }
        var result = request
        for header in ["Authorization", "Proxy-Authorization", "Cookie", "Referer"] {
            result.setValue(nil, forHTTPHeaderField: header)
        }
        result.httpShouldHandleCookies = false
        return result
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        lock.lock()
        redirectCount += 1
        let allowed = redirectCount <= Self.maximumRedirects
        lock.unlock()
        guard allowed, let source = response.url else { completionHandler(nil); return }
        completionHandler(Self.sanitizedRedirect(from: source, request: request))
    }
}

public extension DependencyValues {
    var radioRouteProbe: RadioRouteProbe {
        get { self[RadioRouteProbe.self] }
        set { self[RadioRouteProbe.self] = newValue }
    }
}
