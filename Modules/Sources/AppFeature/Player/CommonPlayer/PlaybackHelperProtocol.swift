import AudioVisualizer
import Foundation
import RadioBrowser

/// A bounded, newline-delimited protocol carried only over this app's child-process pipes.
struct PlaybackHelperCommand: Codable, Sendable, Equatable {
    enum Action: String, Codable, Sendable { case play, pause, stop, volume, visible, shutdown }
    var action: Action
    var url: String?
    var isNoise: Bool?
    var volume: Float?
    var usesWaveform: Bool?
    var isVisible: Bool?
    var playbackID: UUID?
}

struct RadioPlaybackTiming: Codable, Equatable, Sendable {
    var elapsed: Double?
    var duration: Double?
    var isPlaying: Bool
}

struct PlaybackHelperEvent: Codable, Sendable {
    static let currentProtocolVersion = 2
    enum Phase: String, Codable, Sendable { case connecting, buffering, playing, stalled, failed, ended }

    var programArtwork: Data?
    var artworkProgram: String?
    var timing: RadioPlaybackTiming?
    var audioInfo: RadioAudioInfo?
    var trackInfo: String?
    var spectra: [[Float]]?
    var isBuffering: Bool?
    var isReady: Bool?
    var hasFailed: Bool?
    var radioPhase: RadioPlaybackPhase?
    var radioEnded: Bool?
    var playbackID: UUID?
    var protocolVersion: Int?
    var phase: Phase?
    var spectrum: SpectrumFrame?
    var analysisAvailable: Bool?
    var failureReason: String?

    private enum CodingKeys: String, CodingKey {
        case programArtwork, artworkProgram, timing, audioInfo, trackInfo, spectra, isBuffering, isReady, hasFailed
        case radioPhase, radioEnded, playbackID, protocolVersion, phase, spectrum, analysisAvailable, failureReason
    }
}

extension PlaybackHelperEvent {
    /// Unknown future phases or incompatible spectrum frames must not suppress other fields.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        programArtwork = try container.decodeIfPresent(Data.self, forKey: .programArtwork)
        artworkProgram = try container.decodeIfPresent(String.self, forKey: .artworkProgram)
        timing = try container.decodeIfPresent(RadioPlaybackTiming.self, forKey: .timing)
        audioInfo = (try? container.decodeIfPresent(RadioAudioInfo.self, forKey: .audioInfo)) ?? nil
        trackInfo = try container.decodeIfPresent(String.self, forKey: .trackInfo)
        spectra = try container.decodeIfPresent([[Float]].self, forKey: .spectra)
        isBuffering = try container.decodeIfPresent(Bool.self, forKey: .isBuffering)
        isReady = try container.decodeIfPresent(Bool.self, forKey: .isReady)
        hasFailed = try container.decodeIfPresent(Bool.self, forKey: .hasFailed)
        radioPhase = (try? container.decodeIfPresent(RadioPlaybackPhase.self, forKey: .radioPhase)) ?? nil
        radioEnded = try container.decodeIfPresent(Bool.self, forKey: .radioEnded)
        playbackID = try container.decodeIfPresent(UUID.self, forKey: .playbackID)
        protocolVersion = try container.decodeIfPresent(Int.self, forKey: .protocolVersion)
        phase = (try? container.decodeIfPresent(Phase.self, forKey: .phase)) ?? nil
        spectrum = (try? container.decodeIfPresent(SpectrumFrame.self, forKey: .spectrum)) ?? nil
        analysisAvailable = try container.decodeIfPresent(Bool.self, forKey: .analysisAvailable)
        failureReason = try container.decodeIfPresent(String.self, forKey: .failureReason)
    }
}

enum PlaybackHelperJSON {
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return encoder
    }
}

struct PlaybackHelperLineFramer: Sendable {
    enum Failure: Error { case oversizedFrame }
    static let maximumFrameSize = 262_144
    private var buffer = Data()

    mutating func append(_ data: Data) throws -> [Data] {
        buffer.append(data)
        var frames: [Data] = []
        while let newline = buffer.firstIndex(of: 10) {
            guard buffer.distance(from: buffer.startIndex, to: newline) <= Self.maximumFrameSize else {
                throw Failure.oversizedFrame
            }
            frames.append(Data(buffer[..<newline]))
            buffer.removeSubrange(...newline)
        }
        guard buffer.count <= Self.maximumFrameSize else { throw Failure.oversizedFrame }
        return frames
    }
}

