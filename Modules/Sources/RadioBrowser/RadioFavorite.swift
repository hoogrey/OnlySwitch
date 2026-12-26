import Foundation
import Extensions

/// A station in the user's radio list (persisted by the app as `RadioStations`).
public struct RadioFavorite: Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var streamURL: String
    public var backupURLs: [String]
    public var favicon: URL?
    /// The radio-browser `stationuuid` when the station was added from the browser.
    public var browserStationID: String?

    public init(id: UUID, name: String, streamURL: String, favicon: URL?, browserStationID: String?, backupURLs: [String] = []) {
        self.id = id; self.name = name; self.streamURL = streamURL; self.backupURLs = backupURLs; self.favicon = favicon; self.browserStationID = browserStationID
    }

    public var host: String {
        URL(string: streamURL)?.host() ?? ""
    }
}

/// User input for adding or editing a station by hand.
public struct RadioFavoriteDraft: Equatable, Sendable {
    public enum Issue: Error, Equatable, Sendable {
        case emptyName
        case invalidURL
        case duplicateURL
    }

    /// A draft that passed validation; its values are trimmed.
    public struct Valid: Equatable, Sendable {
        public var name: String
        public var streamURL: String
        public var backupURLs: [String]
        public init(name: String, streamURL: String, backupURLs: [String] = []) {
            self.name = name; self.streamURL = streamURL; self.backupURLs = backupURLs
        }
    }

    public var name: String
    public var streamURL: String
    public var backupURLs: [String]

    public init(name: String, streamURL: String, backupURLs: [String] = []) {
        self.name = name; self.streamURL = streamURL; self.backupURLs = backupURLs
    }

    public func validate(existing: [RadioFavorite], editingID: UUID?) -> Result<Valid, Issue> {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = streamURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .failure(.emptyName) }
        guard RadioStreamURL.isValid(url) else { return .failure(.invalidURL) }
        let backups = backupURLs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard backups.count <= RadioBackupURLs.maximumCount, backups.allSatisfy(RadioStreamURL.isValid) else { return .failure(.invalidURL) }
        guard RadioBackupURLs.cleaned(backups, primary: url).count == backups.count else { return .failure(.duplicateURL) }
        let normalized = RadioStreamURL.normalized(url)
        if existing.contains(where: { $0.id != editingID && RadioStreamURL.normalized($0.streamURL) == normalized }) {
            return .failure(.duplicateURL)
        }
        return .success(Valid(name: name, streamURL: url, backupURLs: backups))
    }
}

public enum RadioStreamURL {
    /// Only http(s) URLs with a host can be streamed.
    public static func isValid(_ string: String) -> Bool {
        RadioBackupURLs.isValid(string.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// A comparison key: scheme and host are case-insensitive and a trailing slash is ignored.
    public static func normalized(_ string: String) -> String {
        RadioBackupURLs.normalized(string.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// A snapshot of the shared radio player.
public struct RadioPlaybackStatus: Equatable, Sendable {
    public var currentID: UUID?
    public var isPlaying: Bool
    /// Set while a browser station is being auditioned instead of a favorite.
    public var previewingStationID: String?

    public var title: String
    public var streamInfo: String
    public var phase: RadioPlaybackPhase
    public var sessionID: UUID?
    public var routeIndex: Int
    public var bitrateKbps: Int?
    public var audioFormat: String?
    public var stopDeadline: Date?
    public var routeHistory: [RadioRouteChange]

    public init(
        currentID: UUID? = nil,
        isPlaying: Bool = false,
        previewingStationID: String? = nil,
        title: String = "",
        streamInfo: String = "",
        phase: RadioPlaybackPhase = .idle,
        sessionID: UUID? = nil,
        routeIndex: Int = 0,
        bitrateKbps: Int? = nil,
        audioFormat: String? = nil,
        stopDeadline: Date? = nil,
        routeHistory: [RadioRouteChange] = []
    ) {
        self.currentID = currentID
        self.isPlaying = isPlaying
        self.previewingStationID = previewingStationID
        self.title = title
        self.streamInfo = streamInfo
        self.phase = phase
        self.sessionID = sessionID
        self.routeIndex = routeIndex
        self.bitrateKbps = bitrateKbps
        self.audioFormat = audioFormat
        self.stopDeadline = stopDeadline
        self.routeHistory = routeHistory
    }
}

public enum RadioLibraryError: Error, Equatable, Sendable {
    case atLeastOneStation
    case storeUnavailable(String)
    case importFailed(String)
    case exportFailed(String)
}
