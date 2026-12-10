import Foundation

/// A Music playback observation revokes permission to reclaim a paused Music
/// session until the user explicitly starts Radio again or Music stops.
struct RadioMusicControlPolicy {
    private var generation = UUID()
    private var awaitingExplicitStart = false
    private var mayClaimPaused = false
    private(set) var allowsRadioControls = false

    mutating func startRadio(explicit: Bool) -> UUID {
        generation = UUID()
        awaitingExplicitStart = explicit
        allowsRadioControls = false
        return generation
    }

    mutating func stopRadio() {
        generation = UUID()
        awaitingExplicitStart = false
        mayClaimPaused = false
        allowsRadioControls = false
    }

    mutating func observe(_ state: MusicPlaybackObservation, generation: UUID) {
        guard generation == self.generation else { return }
        switch state {
        case .playing, .unknown:
            mayClaimPaused = false
            allowsRadioControls = false
        case .paused:
            if awaitingExplicitStart { mayClaimPaused = true }
            allowsRadioControls = mayClaimPaused
        case .stopped:
            mayClaimPaused = true
            allowsRadioControls = true
        }
        awaitingExplicitStart = false
    }
}
