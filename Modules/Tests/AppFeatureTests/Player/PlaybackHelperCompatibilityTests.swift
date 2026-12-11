import Foundation
import Testing
@testable import AppFeature

struct PlaybackHelperCompatibilityTests {
    @Test func metadataAndV2StatusSurviveRoundTrip() throws {
        let id = UUID()
        let source = PlaybackHelperEvent(
            programArtwork: Data([1, 2, 3]), artworkProgram: "Track",
            timing: RadioPlaybackTiming(elapsed: 12, duration: 30, isPlaying: true),
            trackInfo: "Track", isBuffering: false, playbackID: id,
            protocolVersion: 2, phase: .playing, analysisAvailable: true
        )
        let decoded = try JSONDecoder().decode(PlaybackHelperEvent.self, from: JSONEncoder().encode(source))
        #expect(decoded.programArtwork == source.programArtwork)
        #expect(decoded.artworkProgram == "Track")
        #expect(decoded.timing == source.timing)
        #expect(decoded.playbackID == id)
        #expect(decoded.phase == .playing)
        #expect(decoded.analysisAvailable == true)
    }

    @Test func unknownFuturePhaseDoesNotDiscardMetadata() throws {
        let json = Data(#"{"phase":"future","spectrum":{"invalid":true},"trackInfo":"Song","isBuffering":true}"#.utf8)
        let event = try JSONDecoder().decode(PlaybackHelperEvent.self, from: json)
        #expect(event.phase == nil)
        #expect(event.spectrum == nil)
        #expect(event.trackInfo == "Song")
        #expect(event.isBuffering == true)
    }

    @Test func waitingAfterPlayingIsReportedAsStalled() {
        var tracker = StreamStallTracker()
        #expect(tracker.waitingPhase == .buffering)
        tracker.didPlay()
        #expect(tracker.waitingPhase == .stalled)
        tracker = StreamStallTracker()
        #expect(tracker.waitingPhase == .buffering)
    }
}
