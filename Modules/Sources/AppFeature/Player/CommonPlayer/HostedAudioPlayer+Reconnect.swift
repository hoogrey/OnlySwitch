import Foundation
import RadioBrowser
import Switches

extension HostedAudioPlayer {
    func makeRadioReconnect(clock: any Clock<Duration> = ContinuousClock()) -> HostedRadioReconnect {
        HostedRadioReconnect(clock: clock, phaseChanged: { [weak self] phase in
            self?.radioSession?.phase = phase
            NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: nil)
        }, retry: { [weak self] id, routeIndex in
            guard let self, let radio = self.currentPlayerItem as? RadioPlayerItemViewModel,
                  radio.isPlaying, !self.expireRadioTimerIfNeeded() else { return }
            self.playbackID = id
            if self.radioSession?.routeIndex != routeIndex {
                self.recordRadioRoute(routeIndex, manual: false)
            }
            self.radioSession?.routeIndex = routeIndex
            self.radioSession?.audioInfo = nil
            // Leave the previous title on the item for notification deduplication only.
            self.radioSession?.currentProgram = ""
            let routes = [radio.streamUrl] + radio.model.backupURLs
            guard routes.indices.contains(routeIndex), routes[routeIndex].utf8.count <= 8_192,
                  let url = URL(string: routes[routeIndex]),
                  url.absoluteString.utf8.count <= 8_192,
                  ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
                self.radioReconnect.receive(.failed, id: id)
                return
            }
            guard self.ensurePlaybackHelper() else { self.radioReconnect.helperTerminated(id: id); return }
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

    func recordRadioRoute(_ index: Int, manual: Bool) {
        radioSession?.routeHistory.append(.init(routeIndex: index, manual: manual))
        if let count = radioSession?.routeHistory.count, count > 30 {
            radioSession?.routeHistory.removeFirst(count - 30)
        }
    }

    func selectRadioRoute(stationID: UUID, sessionID: UUID, index: Int) {
        guard let radio = currentPlayerItem as? RadioPlayerItemViewModel,
              let session = radioSession, session.id == sessionID, session.stationID == stationID,
              session.matches(radio.model), index >= 0, index <= radio.model.backupURLs.count,
              index != session.routeIndex, !expireRadioTimerIfNeeded() else { return }
        recordRadioRoute(index, manual: true)
        radioSession?.routeIndex = index
        if session.phase.canRetry {
            // A deliberate route choice after failure starts that route through the normal
            // user playback path. Mark the retained session resumable before rebuilding it.
            radioSession?.phase = .paused
            radio.model.isPlaying = true
            noteRadioUserIntent()
            play(stream: radio)
        } else if radio.isPlaying {
            playbackID = nil
            send(.init(action: .stop))
            radioReconnect.selectRoute(index)
        } else {
            NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: nil)
        }
    }

    /// The external session ID remains stable across helper attempts, while each helper attempt
    /// has a distinct playback ID for rejecting stale metadata, timing and artwork.
    func updateRadioSession(from event: PlaybackHelperEvent) -> Bool {
        guard currentPlayerItem?.type == .Radio else { return false }
        var changed = false
        if let program = event.trackInfo, radioSession?.currentProgram != program {
            radioSession?.currentProgram = program
            changed = true
        }
        if let info = event.audioInfo, radioSession?.audioInfo != info {
            radioSession?.audioInfo = info
            changed = true
        }
        guard let phase = event.radioPhase,
              (!radioReconnect.isRetryPending || event.phase == .playing),
              event.phase != .failed, event.phase != .ended, event.phase != .stalled else { return changed }
        if phase == .connecting || phase == .buffering {
            switch radioSession?.phase {
            case .reconnecting, .waitingToRetry: return changed
            default: break
            }
        }
        let newPhase: RadioPlaybackPhase = phase == .playing && radioReconnect.hasRetried ? .recovered : phase
        guard radioSession?.phase != newPhase else { return changed }
        radioSession?.phase = newPhase
        return true
    }
}
