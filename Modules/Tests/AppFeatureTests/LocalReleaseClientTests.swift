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

    @Test(arguments: [(200, false, false, true), (403, false, false, false),
                      (429, false, false, false), (200, true, false, false), (200, false, true, false)])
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
}
