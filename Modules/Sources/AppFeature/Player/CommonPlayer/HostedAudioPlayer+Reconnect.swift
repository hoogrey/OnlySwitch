import Foundation
import RadioBrowser
import Switches

extension HostedAudioPlayer {
    func makeRadioReconnect() -> HostedRadioReconnect {
        HostedRadioReconnect(phaseChanged: { [weak self] phase in
            self?.radioSession?.phase = phase
            NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: nil)
        }, retry: { [weak self] id in
            guard let self, let radio = self.currentPlayerItem as? RadioPlayerItemViewModel,
                  radio.isPlaying, let url = radio.url else { return }
            self.playbackID = id
            guard self.startHelper() else { self.radioReconnect.helperTerminated(id: id); return }
            self.radioPresentation.start(id: id, station: radio.title, icon: radio.model.artworkURL,
                                         publishing: false, playing: true)
            // Keep the existing arbitration decision and publish after resetting the playback ID.
            self.synchronizeRadioPresentation()
            self.send(.init(action: .play, url: url.absoluteString, isNoise: false,
                            volume: Preferences.shared.volume, playbackID: id))
            self.send(.init(action: .visible, isVisible: RadioSpectrumHub.shared.hasDemand))
        }, exhausted: { [weak self] in
            self?.endRadioPlayback(at: .recoveryFailed)
        })
    }

    /// The external session ID remains stable across helper attempts, while each helper attempt
    /// has a distinct playback ID for rejecting stale metadata, timing and artwork.
    func updateRadioSession(from event: PlaybackHelperEvent) -> Bool {
        guard currentPlayerItem?.type == .Radio, let phase = event.radioPhase,
              (!radioReconnect.isRetryPending || event.phase == .playing),
              event.phase != .failed, event.phase != .ended, event.phase != .stalled,
              radioSession?.phase != phase else { return false }
        radioSession?.phase = phase == .playing && radioReconnect.hasRetried ? .recovered : phase
        return true
    }
}
