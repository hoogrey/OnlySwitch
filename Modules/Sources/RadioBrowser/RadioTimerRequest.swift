import Foundation

public enum RadioTimerRequest: Equatable, Sendable {
    public static let presets = [1, 5, 15, 30, 45, 60, 90]
    case set(minutes: Int, sessionID: UUID)
    case cancel(deadline: Date)

    func applies(to playback: RadioPlaybackStatus) -> Bool {
        switch self {
        case let .set(minutes, sessionID):
            playback.isPlaying && playback.sessionID == sessionID && Self.presets.contains(minutes)
        case let .cancel(deadline):
            deadline == playback.stopDeadline
        }
    }
}
