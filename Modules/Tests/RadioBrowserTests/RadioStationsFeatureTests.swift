#if os(macOS)
import ComposableArchitecture
import Foundation
import Testing
@testable import RadioBrowser

@MainActor
struct RadioStationsFeatureTests {
    private func makeStore(_ library: FakeRadioLibrary, clock: TestClock<Duration> = TestClock(), state: RadioStationsFeature.State = .init()) -> TestStoreOf<RadioStationsFeature> {
        TestStore(initialState: state) { RadioStationsFeature() } withDependencies: {
            $0.radioLibraryClient = library.client
            $0.continuousClock = clock
        }
    }

    @Test(arguments: ["Radio Backup URLs", "Radio Route Test", "Radio Route Select", "Radio Route History"])
    func deepLinksUseTheSelectedStationWithoutStartingAnything(key: String) async {
        let preferred = RadioBrowserFixtures.favorite(2)
        let library = FakeRadioLibrary(favorites: [RadioBrowserFixtures.favorite(1), preferred])
        library.status = RadioPlaybackStatus(currentID: preferred.id)
        var state = RadioStationsFeature.State()
        state.tab = .browse
        let store = makeStore(library, state: state)
        store.exhaustivity = .off
        await store.send(.revealSetting(key))
        await store.receive(\.revealStation)
        if key == "Radio Backup URLs" {
            await store.receive(\.favorites.editTapped)
            #expect(store.state.favorites.editor?.editingID == preferred.id)
        } else {
            await store.receive(\.favorites.routesTapped)
            #expect(store.state.favorites.routes?.favorite.id == preferred.id)
            #expect(store.state.favorites.routes?.testing == false)
        }
        #expect(store.state.tab == .favorites)
        #expect(library.played.isEmpty && library.updated.isEmpty && library.copied.isEmpty)
    }

    @Test func leavingPreviewRestoresSelectionBeforeOpeningRoutes() async {
        let selected = RadioBrowserFixtures.favorite(2)
        let library = FakeRadioLibrary(favorites: [RadioBrowserFixtures.favorite(1), selected])
        library.status = RadioPlaybackStatus(currentID: UUID(), previewingStationID: "audition")
        var initial = RadioStationsFeature.State()
        initial.tab = .browse
        var client = library.client
        client.stopPreview = { library.status = .init(currentID: selected.id) }
        let store = TestStore(initialState: initial) { RadioStationsFeature() } withDependencies: {
            $0.radioLibraryClient = client
        }
        store.exhaustivity = .off
        await store.send(.revealSetting("Radio Route History"))
        await store.receive(\.favorites.routesTapped)
        #expect(store.state.favorites.routes?.favorite.id == selected.id)
        #expect(library.played.isEmpty)
    }

    @Test func playbackUpdatesReachOpenRoutes() async {
        let favorite = RadioBrowserFixtures.favorite(1)
        var state = RadioStationsFeature.State()
        state.favorites.favorites = [favorite]
        state.favorites.routes = .init(favorite: favorite, playback: .init())
        let store = makeStore(FakeRadioLibrary(favorites: [favorite]), state: state)
        store.exhaustivity = .off
        let updated = RadioPlaybackStatus(currentID: favorite.id, isPlaying: true, sessionID: UUID(), routeIndex: 1)
        await store.send(.playbackChanged(updated))
        await store.receive(\.favorites.routePlaybackChanged)
        await store.receive(\.favorites.routes.presented.playbackChanged)
        #expect(store.state.favorites.routes?.playback == updated)
    }

    @Test func addingABrowserStationKeepsItsArtworkAndMarksItSaved() async {
        let library = FakeRadioLibrary(favorites: [RadioBrowserFixtures.favorite(1)])
        let station = RadioBrowserFixtures.station("s9", name: "Lofi", favicon: "https://example.com/lofi.png")
        var state = RadioStationsFeature.State()
        state.favorites.favorites = library.favorites
        let store = makeStore(library, state: state)
        store.exhaustivity = .off
        await store.send(.browse(.delegate(.addFavorite(station)))) {
            $0.addingStationIDs = ["s9"]
        }
        await store.receive(\.favoriteAdded) {
            $0.addingStationIDs = []
            $0.message = .added("Lofi")
        }
        await store.receive(\.favorites.favoritesLoaded)
        await store.receive(\.browse.favoriteURLsChanged)
        #expect(library.added.first?.1?.absoluteString == "https://example.com/lofi.png")
        #expect(library.added.first?.2 == "s9")
        #expect(store.state.browse.isFavorite(station))
    }

    @Test func addingADuplicateExplainsInsteadOfSaving() async {
        let station = RadioBrowserFixtures.station("s9", name: "Lofi")
        let existing = RadioBrowserFixtures.favorite(1, url: station.streamURL.absoluteString)
        let library = FakeRadioLibrary(favorites: [existing])
        var state = RadioStationsFeature.State()
        state.favorites.favorites = [existing]
        let store = makeStore(library, state: state)
        store.exhaustivity = .off
        await store.send(.browse(.delegate(.addFavorite(station)))) {
            $0.message = .alreadyInFavorites("Lofi")
        }
        #expect(library.added.isEmpty)
    }

    @Test func playbackUpdatesReachBothLists() async {
        let library = FakeRadioLibrary(favorites: [RadioBrowserFixtures.favorite(1)])
        let store = makeStore(library)
        store.exhaustivity = .off
        let task = await store.send(.task)
        await store.receive(\.favorites.favoritesLoaded)
        let status = RadioPlaybackStatus(currentID: library.favorites[0].id, isPlaying: true, previewingStationID: "s1")
        var playing = status
        playing.phase = .recovered
        playing.sessionID = UUID()
        playing.title = "Example Radio"
        playing.streamInfo = "Track 1"
        library.updates.continuation.yield(playing)
        await store.receive(\.playbackChanged, playing)
        #expect(store.state.favorites.playback == playing)
        #expect(store.state.browse.previewingStationID == "s1")
        await task.cancel()
    }

    @Test func messagesDisappearOnTheirOwn() async {
        let clock = TestClock()
        let store = makeStore(FakeRadioLibrary(), clock: clock)
        await store.send(.favorites(.delegate(.notify(.exported)))) {
            $0.message = .exported
        }
        await clock.advance(by: RadioStationsFeature.messageDuration)
        await store.receive(\.messageExpired) { $0.message = nil }
    }

    @Test func emptyStateCanJumpToBrowse() async {
        let store = makeStore(FakeRadioLibrary())
        await store.send(.browseTapped) { $0.tab = .browse }
    }
}
#endif
