import AudioToolbox
import Foundation

/// Values reported by AVFoundation for the current audio, never inferred from the URL or network rate.
struct RadioAudioInfo: Codable, Equatable, Sendable {
    var bitrateKbps: Int?
    var format: String?

    static func bitrateKbps(averageAudioBitrate: Double?) -> Int? {
        guard let value = averageAudioBitrate, value.isFinite, value > 0,
              value / 1_000 < Double(Int.max) else { return nil }
        let rounded = (value / 1_000).rounded()
        guard rounded >= 1, rounded < Double(Int.max) else { return nil }
        return Int(rounded)
    }

    /// Unknown codecs remain unavailable rather than being inferred from a container or URL.
    static func formatName(for subtype: FourCharCode) -> String? {
        switch subtype {
        case kAudioFormatMPEG4AAC: "AAC"
        case kAudioFormatMPEG4AAC_HE: "HE-AAC"
        case kAudioFormatMPEG4AAC_HE_V2: "HE-AAC v2"
        case kAudioFormatMPEGLayer3: "MP3"
        case kAudioFormatAppleLossless: "ALAC"
        case kAudioFormatFLAC: "FLAC"
        case kAudioFormatLinearPCM: "PCM"
        default: nil
        }
    }
}
