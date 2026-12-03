import Foundation
import Testing
@testable import AppFeature

struct LocalReleaseClientTests {
    @Test(arguments: [("v3.10", "3.9", true), ("3.9.0", "3.9", false), ("3.8", "3.9", false)])
    func comparesNumericVersions(latest: String, current: String, newer: Bool) throws {
        #expect((try #require(LocalReleaseClient.Version(latest)) > #require(LocalReleaseClient.Version(current))) == newer)
    }

    @Test(arguments: ["", "v", "3..1", "3.1-beta", "-1", "3. 1", "V3.1", "999999999999999999999999"])
    func rejectsInvalidVersions(value: String) {
        #expect(LocalReleaseClient.Version(value) == nil)
    }

    @Test(arguments: [(200, false, false, true), (404, false, false, false),
                      (200, true, false, false), (200, false, true, false)])
    func checksResponse(status: Int, draft: Bool, prerelease: Bool, available: Bool) async {
        let client = LocalReleaseClient(fetch: { request in
            #expect(request.url == LocalReleaseClient.endpoint)
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            let json = """
            {"tag_name":"v3.10.0","draft":\(draft),"prerelease":\(prerelease),"html_url":"https://evil.example/"}
            """
            return (Data(json.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }, currentVersion: "3.9")
        let result = await client.check()
        if available {
            #expect(result == .available(AvailableUpdate(build: "3.10", displayVersion: "3.10.0")))
        } else {
            #expect(result == .failed)
        }
        #expect(LocalReleaseClient.releasePage.host == "github.com")
    }

    @Test func rejectsMalformedPayloadAndNetworkErrors() async {
        let malformed = LocalReleaseClient(fetch: { request in
            (Data("{}".utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }, currentVersion: "3.9")
        #expect(await malformed.check() == .failed)
        let offline = LocalReleaseClient(fetch: { _ in throw URLError(.timedOut) }, currentVersion: "3.9")
        #expect(await offline.check() == .failed)
    }
    @Test(arguments: [403, 429, 500, 503])
    func fallsBackOnEligibleHTTPStatus(status: Int) async {
        let client = LocalReleaseClient(fetch: { request in
            if request.url == LocalReleaseClient.endpoint {
                return (Data(), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            #expect(request.url == LocalReleaseClient.releasePage)
            #expect(request.httpMethod == "HEAD")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            let final = URL(string: "https://github.com/hoogrey/OnlySwitch/releases/tag/v3.10.0")!
            return (Data(), HTTPURLResponse(url: final, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }, currentVersion: "3.9")
        #expect(await client.check() == .available(AvailableUpdate(build: "3.10", displayVersion: "3.10.0")))
    }

    @Test(arguments: [("3.10.0", "3.10", false), ("v3.8", "3.9", false), ("3.11", "3.9", true)])
    func fallbackComparesVersions(tag: String, current: String, available: Bool) async {
        let client = LocalReleaseClient(fetch: { request in
            let final = request.url == LocalReleaseClient.endpoint ? request.url! : URL(string: "https://github.com/hoogrey/OnlySwitch/releases/tag/\(tag)")!
            let status = request.url == LocalReleaseClient.endpoint ? 403 : 200
            return (Data(), HTTPURLResponse(url: final, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }, currentVersion: current)
        let result = await client.check()
        if available { #expect(result == .available(AvailableUpdate(build: "3.11", displayVersion: "3.11"))) }
        else { #expect(result == .upToDate) }
    }

    @Test(arguments: [
        "http://github.com/hoogrey/OnlySwitch/releases/tag/v3.9",
        "https://evil.example/hoogrey/OnlySwitch/releases/tag/v3.9",
        "https://user@github.com/hoogrey/OnlySwitch/releases/tag/v3.9",
        "https://github.com:443/hoogrey/OnlySwitch/releases/tag/v3.9",
        "https://github.com/hoogrey/OnlySwitch/releases/tag/v3.9?x=1",
        "https://github.com/hoogrey/OnlySwitch/releases/tag/v3.9#x",
        "https://github.com/hoogrey/OnlySwitch/releases/tag/v3.9/",
        "https://github.com/hoogrey/OnlySwitch/releases/tag/%76%33.9",
        "https://github.com/other/OnlySwitch/releases/tag/v3.9",
        "https://github.com/hoogrey/OnlySwitch/releases/latest",
        "https://github.com/login",
        "https://github.com/hoogrey/OnlySwitch/releases/tag/v3.9-rc1"
    ])
    func rejectsUntrustedFallbackRedirect(address: String) async {
        let client = LocalReleaseClient(fetch: { request in
            let url = request.url == LocalReleaseClient.endpoint ? request.url! : URL(string: address)!
            let status = request.url == LocalReleaseClient.endpoint ? 403 : 200
            return (Data(), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }, currentVersion: "3.8")
        #expect(await client.check() == .failed)
    }

    @Test func timeoutFallsBackButCancellationAndTLSFailuresDoNot() async {
        for code in [URLError.timedOut, .cancelled, .serverCertificateUntrusted] {
            let client = LocalReleaseClient(fetch: { request in
                if request.url == LocalReleaseClient.endpoint { throw URLError(code) }
                #expect(code == .timedOut)
                let url = URL(string: "https://github.com/hoogrey/OnlySwitch/releases/tag/v3.10")!
                return (Data(), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }, currentVersion: "3.9")
            let result = await client.check()
            #expect(result == (code == .timedOut ? .available(AvailableUpdate(build: "3.10", displayVersion: "3.10")) : .failed))
        }
    }

    @Test func fallbackHTTPFailureAndInvalidInstalledVersionFail() async {
        let client = LocalReleaseClient(fetch: { request in
            let status = request.url == LocalReleaseClient.endpoint ? 403 : 503
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }, currentVersion: "3.9")
        #expect(await client.check() == .failed)
        let invalid = LocalReleaseClient(fetch: { _ in
            Issue.record("Should not request with an invalid installed version")
            throw URLError(.cancelled)
        }, currentVersion: "invalid")
        #expect(await invalid.check() == .failed)
    }

    @Test func cancelledTaskDoesNotStartFallback() async {
        let client = LocalReleaseClient(fetch: { request in
            guard request.url == LocalReleaseClient.endpoint else {
                Issue.record("Cancelled check must not start fallback")
                throw URLError(.cancelled)
            }
            try await Task.sleep(for: .seconds(10))
            throw URLError(.timedOut)
        }, currentVersion: "3.9")
        let task = Task { await client.check() }
        await Task.yield()
        task.cancel()
        #expect(await task.value == .failed)
    }

}
