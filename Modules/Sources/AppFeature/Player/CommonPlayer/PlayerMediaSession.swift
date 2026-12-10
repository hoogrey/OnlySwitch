import Foundation

/// A single process-wide command center belongs to at most one player source.
struct PlayerMediaSession {
    enum Source: Equatable { case radio, background }
    private(set) var current: Source?

    static func target(itemType: PlayerType?, backgroundEnabled: Bool, radioEnabled: Bool,
                       radioActive: Bool, radioControlsAllowed: Bool) -> Source? {
        if itemType == .BackNoises, backgroundEnabled { return .background }
        if itemType == .Radio, radioEnabled, radioActive, radioControlsAllowed { return .radio }
        return nil
    }

    mutating func transition(to next: Source?) -> (previous: Source?, current: Source?)? {
        guard next != current else { return nil }
        let previous = current
        current = next
        return (previous, next)
    }
}

/// Injected media-system boundary for exercising player lifecycle without
/// changing the system-wide command center from tests.
@MainActor
struct MediaSessionHooks {
    var isEnabled: () -> Bool
    var configure: () -> Void
    var clear: () -> Void
    var pause: () -> Void
    var isRadioEnabled: () -> Bool = { true }
}

/// Injects the helper and Music observations without touching system media in tests.
@MainActor
struct HostedPlaybackHooks {
    var startHelper: () -> Bool
    var send: (PlaybackHelperCommand) -> Void
    var startMusicMonitor: (@escaping (MusicPlaybackObservation) -> Void) -> Void
}
