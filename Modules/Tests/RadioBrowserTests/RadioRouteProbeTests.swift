#if os(macOS)
import Foundation
import Testing
@testable import RadioBrowser

private final class StubRouteProtocol: URLProtocol, @unchecked Sendable {
    static let headers = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        if url.path == "/wait" { return }
        let code = url.path == "/failure" ? 503 : 200
        // With no declared type URLSession may hold very small chunks for MIME
        // detection. Exercise a single audio byte and a typeless streaming chunk.
        let headers = url.path == "/untyped" ? nil : ["Content-Type": "audio/mpeg"]
        let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if url.path == "/success" || url.path == "/live" { client?.urlProtocol(self, didLoad: Data([42])) }
        if url.path == "/live" { return }
        if url.path == "/untyped" {
            client?.urlProtocol(self, didLoad: Data(repeating: 42, count: 4096))
            return
        }
        if url.path == "/stalledBody" {
            Self.headers.continuation.yield()
            return
        }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private final class RedirectCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var allowed: Int { lock.lock(); defer { lock.unlock() }; return count }
    func record(_ allowed: Bool) { lock.lock(); defer { lock.unlock() }; if allowed { count += 1 } }
}

@Suite(.timeLimit(.minutes(1)))
struct RadioRouteProbeTests {
    private func probe() -> RadioRouteProbe {
        RadioRouteProbe.make {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [StubRouteProtocol.self]
            return config
        }
    }

    @Test func successFailureAndEmptyResponse() async throws {
        let probe = probe()
        let success = try await probe.measure(0, "https://example.invalid/success?token=secret")
        #expect(success.routeIndex == 0)
        #expect(success.milliseconds != nil && !success.failed)
        let failure = try await probe.measure(1, "https://example.invalid/failure?token=secret")
        let empty = try await probe.measure(2, "https://example.invalid/empty?token=secret")
        #expect(failure == .init(routeIndex: 1, milliseconds: nil, failed: true))
        #expect(empty == .init(routeIndex: 2, milliseconds: nil, failed: true))
        #expect(!String(describing: success).contains("secret"))
        #expect(!String(describing: failure).contains("example.invalid"))
    }

    @Test(arguments: ["live", "untyped"])
    func measuringALiveStreamDoesNotWaitForEOF(path: String) async throws {
        let measurement = try await probe().measure(2, "https://example.invalid/\(path)")
        #expect(measurement.milliseconds != nil && !measurement.failed)
    }

    @Test func probesDoNotSendEmbeddedCredentialsAndInvalidFavoritesHideURLs() async throws {
        let address = "https://account:private@example.invalid/success"
        let result = try await probe().measure(0, address)
        #expect(result.failed && result.milliseconds == nil)
        let favorite = RadioFavorite(id: UUID(), name: "X", streamURL: "bad path?token=private",
                                     favicon: nil, browserStationID: nil)
        #expect(favorite.host.isEmpty)
    }

    @Test func cancellationAfterHTTPHeadersStopsReadingABlockedBody() async throws {
        let client = probe()
        let task = Task { try await client.measure(0, "https://example.invalid/stalledBody") }
        for await _ in StubRouteProtocol.headers.stream { break }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func redirectsDoNotDowngradeOrForwardCredentials() throws {
        let secure = try #require(URL(string: "https://source.invalid/live"))
        var target = URLRequest(url: try #require(URL(string: "https://other.invalid/live")))
        target.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
        target.setValue("Basic secret", forHTTPHeaderField: "Proxy-Authorization")
        target.setValue("secret=cookie", forHTTPHeaderField: "Cookie")
        target.setValue("https://source.invalid/?token=private", forHTTPHeaderField: "Referer")
        let sanitized = try #require(RadioRouteRedirectDelegate.sanitizedRedirect(from: secure, request: target))
        #expect(sanitized.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(sanitized.value(forHTTPHeaderField: "Proxy-Authorization") == nil)
        #expect(sanitized.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(sanitized.value(forHTTPHeaderField: "Referer") == nil)
        #expect(!sanitized.httpShouldHandleCookies)
        target.url = URL(string: "http://other.invalid/live")
        #expect(RadioRouteRedirectDelegate.sanitizedRedirect(from: secure, request: target) == nil)
        target.url = URL(string: "https://user:secret@other.invalid/live")
        #expect(RadioRouteRedirectDelegate.sanitizedRedirect(from: secure, request: target) == nil)
        target.url = URL(string: "file:///tmp/live")
        #expect(RadioRouteRedirectDelegate.sanitizedRedirect(from: secure, request: target) == nil)
    }

    @Test func redirectsStopAfterFiveHops() throws {
        let delegate = RadioRouteRedirectDelegate()
        let url = try #require(URL(string: "https://example.invalid/live"))
        let response = try #require(HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: nil))
        let task = URLSession.shared.dataTask(with: url)
        let count = RedirectCounter()
        for _ in 0..<6 {
            delegate.urlSession(.shared, task: task, willPerformHTTPRedirection: response, newRequest: URLRequest(url: url)) {
                count.record($0 != nil)
            }
        }
        #expect(count.allowed == 5)
    }

    @Test func cancellationDoesNotBecomeFailure() async {
        let probe = probe()
        let task = Task { try await probe.measure(0, "https://example.invalid/wait") }
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("Cancelled probe returned a result")
        } catch is CancellationError {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
#endif
