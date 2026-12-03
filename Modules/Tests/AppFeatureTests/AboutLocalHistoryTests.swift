import Dependencies
import Foundation
import Testing
@testable import AppFeature

@MainActor
struct AboutLocalHistoryTests {
    @Test func loadsStableForkHistoryAndPreservesText() async throws {
        let client = LocalReleaseClient(fetch: { request in
            #expect(request.url == LocalReleaseClient.historyEndpoint)
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            let json = """
            [
              {"tag_name":"v3.8.9","name":null,"body":"Fix %@ and **notes**","draft":false,"prerelease":false},
              {"tag_name":"v3.8.8","name":"Release 3.8.8","body":null,"draft":false,"prerelease":false},
              {"tag_name":"v4","name":"Draft","body":"","draft":true,"prerelease":false},
              {"tag_name":"v5","name":"Preview","body":"","draft":false,"prerelease":true}
            ]
            """
            return (Data(json.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }, currentVersion: "3.8.9")
        let vm = withDependencies { $0.localReleaseClient = client } operation: { AboutVM(isLocal: true) }
        await vm.loadLocalHistory()
        #expect(vm.localHistoryLoaded)
        #expect(!vm.isLocalHistoryLoading)
        #expect(vm.updateHistoryList == ["v3.8.9\n\nFix %@ and **notes**", "Release 3.8.8"])
        #expect(vm.downloadCount == 0)
    }

    @Test(arguments: [200, 403])
    func emptyAndFailedHistoryFinishLoading(status: Int) async {
        let client = LocalReleaseClient(fetch: { request in
            (Data("[]".utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }, currentVersion: "3.8.9")
        let vm = withDependencies { $0.localReleaseClient = client } operation: { AboutVM(isLocal: true) }
        await vm.loadLocalHistory()
        #expect(vm.localHistoryLoaded)
        #expect(!vm.isLocalHistoryLoading)
        #expect(vm.updateHistoryList.isEmpty)
    }
    @Test func cancelledHistoryCanBeLoadedAgain() async {
        let client = LocalReleaseClient(fetch: { request in
            try await Task.sleep(for: .milliseconds(50))
            let json = """
            [{"tag_name":"v3.8.9","name":null,"body":null,"draft":false,"prerelease":false}]
            """
            return (Data(json.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }, currentVersion: "3.8.9")
        let vm = withDependencies { $0.localReleaseClient = client } operation: { AboutVM(isLocal: true) }
        let task = Task { await vm.loadLocalHistory() }
        while !vm.isLocalHistoryLoading { await Task.yield() }
        task.cancel()
        await task.value
        #expect(!vm.isLocalHistoryLoading)
        #expect(!vm.localHistoryLoaded)
        await vm.loadLocalHistory()
        #expect(vm.localHistoryLoaded)
        #expect(vm.updateHistoryList == ["v3.8.9"])
    }

}
