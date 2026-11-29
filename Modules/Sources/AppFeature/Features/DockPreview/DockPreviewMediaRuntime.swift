import AppKit
import Foundation

@MainActor
enum DockPreviewMediaRuntime {
    /// Hovering must never launch a player or ask for Automation permission;
    /// without permission, the switches' cached notification state is used.
    static func isPlaying(_ player: DockPreviewMediaPlayer) -> Bool {
        guard let application = runningApplication(player) else { return false }
        let target = NSAppleEventDescriptor(processIdentifier: application.processIdentifier)
        let canAutomate = AEDeterminePermissionToAutomateTarget(
            target.aeDesc, typeWildCard, typeWildCard, false
        ) == noErr
        switch player {
        case .appleMusic:
            guard let musicPlayer = AppleMusicSwitch.shared.player else { return false }
            return (canAutomate ? musicPlayer.playbackState : AppleMusicSwitch.shared.state).isActiveState
        case .spotify:
            guard let spotifyPlayer = SpotifySwitch.shared.player else { return false }
            return (canAutomate ? spotifyPlayer.playbackState : SpotifySwitch.shared.state).isActiveState
        }
    }

    /// Commands must never launch a player that quit while the preview was open.
    static func send(_ command: DockPreviewMediaCommand, to player: DockPreviewMediaPlayer) {
        guard runningApplication(player) != nil else { return }
        switch player {
        case .appleMusic:
            guard let music = AppleMusicSwitch.shared.player?.applemusicApp else { return }
            switch command {
            case .previousTrack: music.previousTrack?()
            case .playPause: music.playpause?()
            case .nextTrack: music.nextTrack?()
            }
        case .spotify:
            guard let spotify = SpotifySwitch.shared.player?.spotifyApp else { return }
            switch command {
            case .previousTrack: spotify.previousTrack?()
            case .playPause: spotify.playpause?()
            case .nextTrack: spotify.nextTrack?()
            }
        }
    }

    private static func runningApplication(_ player: DockPreviewMediaPlayer) -> NSRunningApplication? {
        let bundleIdentifier = switch player {
        case .appleMusic: "com.apple.Music"
        case .spotify: "com.spotify.client"
        }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first
    }
}
