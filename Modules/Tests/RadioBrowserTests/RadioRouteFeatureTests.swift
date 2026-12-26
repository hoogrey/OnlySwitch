#if os(macOS)
import ComposableArchitecture
import Foundation
import Testing
@testable import RadioBrowser

@MainActor
struct RadioRouteFeatureTests {
    @Test func routeSelectionRequiresTheDisplayedCurrentSession() async {
        let favorite = RadioFavorite(id: UUID(), name: "Test", streamURL: "https://one.invalid/main", favicon: nil,
                                     browserStationID: nil, backupURLs: ["https://two.invalid/backup"])
        let session = UUID()
        let library = FakeRadioLibrary(favorites: [favorite])
        let recorder = RouteSelectionRecorder()
        var client = library.client
        client.selectRoute = { recorder.values.append(($0, $1, $2)) }
        let playback = RadioPlaybackStatus(currentID: favorite.id, isPlaying: false, phase: .paused, sessionID: session)
        let store = TestStore(initialState: RadioRouteFeature.State(favorite: favorite, playback: playback)) {
            RadioRouteFeature()
        } withDependencies: { $0.radioLibraryClient = client }
        store.exhaustivity = .off
        await store.send(.selectTapped(1))
        await store.finish()
        #expect(recorder.values.count == 1)
        #expect(recorder.values.first?.0 == favorite.id)
        #expect(recorder.values.first?.1 == session)
        #expect(recorder.values.first?.2 == 1)
        await store.send(.selectTapped(2))
        await store.send(.playbackChanged(.init()))
        await store.send(.selectTapped(0))
        await store.finish()
        #expect(recorder.values.count == 1)
    }

    @Test func measuresSuccessAndFailureWithoutExposingAddresses() async {
        let favorite = RadioFavorite(id: UUID(), name: "Test", streamURL: "https://one.invalid/token", favicon: nil,
                                     browserStationID: nil, backupURLs: ["https://two.invalid/secret"])
        let store = TestStore(initialState: RadioRouteFeature.State(favorite: favorite, playback: .init())) {
            RadioRouteFeature()
        } withDependencies: {
            $0.radioRouteProbe.measure = { index, _ in
                if index == 1 { throw URLError(.timedOut) }
                return .init(routeIndex: index, milliseconds: 25, failed: false)
            }
        }
        store.exhaustivity = .off
        await store.send(.testTapped)
        await store.receive(\.measured)
        await store.receive(\.measured)
        await store.receive(\.finished)
        #expect(store.state.measurements == [.init(routeIndex: 0, milliseconds: 25, failed: false),
                                             .init(routeIndex: 1, milliseconds: nil, failed: true)])
        #expect(!store.state.testing)
    }

    @Test func cancellationAndStaleResultsAreIgnored() async {
        let clock = TestClock()
        let favorite = RadioBrowserFixtures.favorite(1)
        let store = TestStore(initialState: RadioRouteFeature.State(favorite: favorite, playback: .init())) {
            RadioRouteFeature()
        } withDependencies: {
            $0.radioRouteProbe.measure = { index, _ in
                try await clock.sleep(for: .seconds(10))
                return .init(routeIndex: index, milliseconds: 10, failed: false)
            }
        }
        store.exhaustivity = .off
        await store.send(.testTapped)
        let old = store.state.generation
        await store.send(.cancelTapped)
        await store.send(.measured(old, .init(routeIndex: 0, milliseconds: 10, failed: false)))
        await clock.advance(by: .seconds(20))
        #expect(store.state.measurements.isEmpty)
        #expect(!store.state.testing)
    }
}
@MainActor
private final class RouteSelectionRecorder {
    var values: [(UUID, UUID, Int)] = []
}
#endif
