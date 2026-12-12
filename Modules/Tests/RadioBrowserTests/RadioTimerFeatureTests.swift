import ComposableArchitecture
import Foundation
import Testing
@testable import RadioBrowser

@MainActor
struct RadioTimerFeatureTests {
    @Test func acceptsOnlyCurrentSessionAndDeadline() async {
        let session = UUID()
        let deadline = Date().addingTimeInterval(300)
        var state = RadioFavoritesFeature.State()
        state.playback = .init(isPlaying: true, sessionID: session, stopDeadline: deadline)
        var requests: [RadioTimerRequest] = []
        let store = TestStore(initialState: state) { RadioFavoritesFeature() } withDependencies: {
            $0.radioLibraryClient.setTimer = { requests.append($0) }
        }
        await store.send(.timer(.set(minutes: 1, sessionID: UUID())))
        await store.send(.timer(.set(minutes: -1, sessionID: session)))
        await store.send(.timer(.cancel(deadline: deadline.addingTimeInterval(10))))
        #expect(requests.isEmpty)
        await store.send(.timer(.set(minutes: 15, sessionID: session))).finish()
        await store.send(.timer(.cancel(deadline: deadline))).finish()
        #expect(requests == [.set(minutes: 15, sessionID: session), .cancel(deadline: deadline)])
    }
}
