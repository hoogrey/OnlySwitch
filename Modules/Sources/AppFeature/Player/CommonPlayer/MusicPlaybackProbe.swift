import AppKit
import Carbon

/// Errors and denied Automation permission are distinct from confirmed stopped.
enum MusicPlaybackObservation: Equatable, Sendable {
    case stopped, playing, paused, unknown
}

struct MusicPlaybackProbeResult: Equatable, Sendable {
    var observation: MusicPlaybackObservation
    var errorCode: Int?
}

enum MusicPlaybackProbe {
    nonisolated static func read(processID: pid_t, allowPrompt: Bool) -> MusicPlaybackProbeResult {
        let target = NSAppleEventDescriptor(processIdentifier: processID)
        let permission = AEDeterminePermissionToAutomateTarget(
            target.aeDesc, AEEventClass(kAECoreSuite), AEEventID(kAEGetData), allowPrompt
        )
        guard permission == noErr else { return .init(observation: .unknown, errorCode: Int(permission)) }

        let object = NSAppleEventDescriptor.record()
        object.setDescriptor(NSAppleEventDescriptor(typeCode: typeProperty), forKeyword: UInt32(keyAEDesiredClass))
        object.setDescriptor(NSAppleEventDescriptor(enumCode: UInt32(formPropertyID)), forKeyword: UInt32(keyAEKeyForm))
        // Music's public scripting dictionary declares player state as 'pPlS'.
        object.setDescriptor(NSAppleEventDescriptor(typeCode: 0x70506c53), forKeyword: UInt32(keyAEKeyData))
        object.setDescriptor(NSAppleEventDescriptor.null(), forKeyword: UInt32(keyAEContainer))
        guard let specifier = object.coerce(toDescriptorType: typeObjectSpecifier) else {
            return .init(observation: .unknown, errorCode: nil)
        }
        let event = NSAppleEventDescriptor(
            eventClass: kAECoreSuite, eventID: kAEGetData, targetDescriptor: target,
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
        )
        event.setParam(specifier, forKeyword: keyDirectObject)
        do {
            let response = try event.sendEvent(options: .waitForReply, timeout: 1)
            let errorCode = Int(response.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value ?? 0)
            guard errorCode == 0 else { return .init(observation: .unknown, errorCode: errorCode) }
            guard let state = response.paramDescriptor(forKeyword: keyDirectObject)?.enumCodeValue else {
                return .init(observation: .unknown, errorCode: nil)
            }
            switch state {
            case 0x6b505353: return .init(observation: .stopped, errorCode: nil)
            case 0x6b505350, 0x6b505346, 0x6b505352: return .init(observation: .playing, errorCode: nil)
            case 0x6b505370: return .init(observation: .paused, errorCode: nil)
            default: return .init(observation: .unknown, errorCode: nil)
            }
        } catch {
            return .init(observation: .unknown, errorCode: (error as NSError).code)
        }
    }
}
