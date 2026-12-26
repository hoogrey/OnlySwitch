import Extensions
import Foundation

/// Every user-facing radio string key, so the localization test can check the catalog.
public enum RadioStrings {
    public static let keys = [
        "Radio Favorites", "Radio Browse", "Radio Search Favorites", "Radio Search Stations",
        "Radio Add Manually", "Radio Add Station", "Radio Edit Station", "Radio Station Name", "Radio Stream URL",
        "Radio Station Name Placeholder", "Radio Stream URL Placeholder", "Radio Stream URL Hint",
        "Radio Routes", "Radio Route Test Explanation", "Radio Route Current", "Radio Route Test Failed",
        "Radio Route Select", "Radio Route Test", "Radio Route Close", "Radio Route Select Current Only",
        "Radio Route History", "Radio Route Manual", "Radio Route Automatic",
        "Radio Backup URLs", "Radio Backup Routes", "Radio Primary", "Radio Backup %lld", "Radio Bitrate %@", "Radio Format %@",
        "Radio Sleep Timer", "Radio Cancel Timer", "Unavailable",
        "Radio Save", "Radio Cancel", "Radio Delete", "Radio Edit", "Radio Play", "Radio Stop", "Radio Copy URL",
        "Radio Delete Station Title %@", "Radio Delete Station Message",
        "Radio Import", "Radio Export", "Radio Import Export Help", "Radio More",
        "Radio Previous Station", "Radio Next Station",
        "Radio Waiting For Network", "Radio Playback Idle", "Radio Playback Connecting", "Radio Playback Buffering",
        "Radio Playback Playing", "Radio Playback Paused", "Radio Playback Interrupted",
        "Radio Playback Waiting To Retry %lld %lld", "Radio Playback Reconnecting %lld %lld",
        "Radio Playback Recovered", "Radio Playback Failed", "Radio Playback Recovery Failed",
        "Radio Now Playing", "Radio Previewing", "Radio Preview", "Radio Stop Preview",
        "Radio Add To Favorites", "Radio In Favorites",
        "Radio Popular", "Radio Top Voted", "Radio Country", "Radio Tag",
        "Radio Load More", "Radio Retry", "Radio Browse Unavailable", "Radio Browse Server Unavailable", "Radio No Results", "Radio No Results Message",
        "Radio No Favorites", "Radio No Favorites Message", "Radio Browse Stations",
        "Radio Powered By",
        "Radio Issue Empty Name", "Radio Issue Invalid URL", "Radio Issue Duplicate URL",
        "Radio Message Added %@", "Radio Message Already Added %@", "Radio Message Saved %@", "Radio Message Deleted %@",
        "Radio Message Imported %lld", "Radio Message Exported", "Radio Message At Least One"
    ]

    public static func text(_ key: String) -> String {
        key.localized()
    }

    public static func timerDuration(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(
            .units(allowed: [.minutes], width: .abbreviated).locale(Locale(identifier: Bundle.currentLanguage()))
        )
    }

    static func deleteTitle(_ name: String) -> String {
        "Radio Delete Station Title %@".localizeWithFormat(arguments: name)
    }
}

public extension RadioMessage {
    var text: String {
        switch self {
        case let .added(name): "Radio Message Added %@".localizeWithFormat(arguments: name)
        case let .alreadyInFavorites(name): "Radio Message Already Added %@".localizeWithFormat(arguments: name)
        case let .saved(name): "Radio Message Saved %@".localizeWithFormat(arguments: name)
        case let .deleted(name): "Radio Message Deleted %@".localizeWithFormat(arguments: name)
        case let .imported(count): "Radio Message Imported %lld".localizeWithFormat(arguments: count)
        case .exported: RadioStrings.text("Radio Message Exported")
        case .atLeastOneStation: RadioStrings.text("Radio Message At Least One")
        case let .failure(detail): detail
        }
    }
}

public extension RadioFavoriteDraft.Issue {
    var text: String {
        switch self {
        case .emptyName: RadioStrings.text("Radio Issue Empty Name")
        case .invalidURL: RadioStrings.text("Radio Issue Invalid URL")
        case .duplicateURL: RadioStrings.text("Radio Issue Duplicate URL")
        }
    }
}

public extension RadioPlaybackPhase {
    var text: String {
        switch self {
        case .idle: RadioStrings.text("Radio Playback Idle")
        case .connecting: RadioStrings.text("Radio Playback Connecting")
        case .buffering: RadioStrings.text("Radio Playback Buffering")
        case .playing: RadioStrings.text("Radio Playback Playing")
        case .paused: RadioStrings.text("Radio Playback Paused")
        case .interrupted: RadioStrings.text("Radio Playback Interrupted")
        case .waitingForNetwork: RadioStrings.text("Radio Waiting For Network")
        case let .waitingToRetry(attempt, total):
            "Radio Playback Waiting To Retry %lld %lld".localizeWithFormat(arguments: attempt, total)
        case let .reconnecting(attempt, total):
            "Radio Playback Reconnecting %lld %lld".localizeWithFormat(arguments: attempt, total)
        case .recovered: RadioStrings.text("Radio Playback Recovered")
        case .failed: RadioStrings.text("Radio Playback Failed")
        case .recoveryFailed: RadioStrings.text("Radio Playback Recovery Failed")
        }
    }
}

public extension RadioPlaybackStatus {
    var connectionText: String {
        guard sessionID != nil, phase != .idle else { return phase.text }
        let route = routeIndex == 0 ? RadioStrings.text("Radio Primary")
            : "Radio Backup %lld".localizeWithFormat(arguments: routeIndex)
        return [route, phase.text].joined(separator: " · ")
    }

    var audioDetails: String {
        let unavailable = RadioStrings.text("Unavailable")
        let bitrate = bitrateKbps.map { "\($0) kbps" } ?? unavailable
        return [
            "Radio Bitrate %@".localizeWithFormat(arguments: bitrate),
            "Radio Format %@".localizeWithFormat(arguments: audioFormat ?? unavailable)
        ].joined(separator: " · ")
    }
}
