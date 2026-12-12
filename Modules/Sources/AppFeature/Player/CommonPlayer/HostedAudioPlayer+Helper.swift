import Darwin
import Foundation

extension HostedAudioPlayer {
    func receiveHelperEvent(_ event: PlaybackHelperEvent) {
        guard let eventID = event.playbackID else {
            if event.isReady == true {
                NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: nil)
            }
            return
        }
        guard eventID == playbackID, !expireRadioTimerIfNeeded() else { return }
        radioPresentation.receive(event)
        if let phase = event.phase, currentPlayerItem?.type == .Radio {
            radioReconnect.receive(phase, id: eventID)
            guard eventID == playbackID else { return }
        }
        let phaseChanged = updateRadioSession(from: event)
        if let info = event.trackInfo {
            currentPlayerItem?.trackInfo = info
        }
        if let spectrum = event.spectrum { RadioSpectrumHub.shared.publish(spectrum) }
        let bufferingChanged = event.isBuffering.map { $0 != bufferring } ?? false
        if let buffering = event.isBuffering { bufferring = buffering }
        if event.hasFailed == true, currentPlayerItem?.type != .Radio {
            currentPlayerItem?.isPlaying = false
        } else if phaseChanged || bufferingChanged || event.isReady == true {
            NotificationCenter.default.post(name: .ownPlaybackStateChanged, object: nil)
        }
    }

    /// Must run before SwiftUI/AppDelegate initialization in the helper process.
    static func runHelper() -> Never {
        let protocolFD = dup(STDOUT_FILENO)
        guard protocolFD >= 0, dup2(STDERR_FILENO, STDOUT_FILENO) >= 0 else { exit(EXIT_FAILURE) }
        let helper = PlaybackHelperEngine(output: FileHandle(fileDescriptor: protocolFD, closeOnDealloc: true))
        helper.announceReady()
        readLines(FileHandle.standardInput, onLine: { data in
            guard let command = try? JSONDecoder().decode(PlaybackHelperCommand.self, from: data) else { return }
            DispatchQueue.main.async { helper.perform(command) }
        }, onEnd: {
            DispatchQueue.main.async { helper.shutdown() }
        })
        RunLoop.main.run()
        exit(EXIT_SUCCESS)
    }

    nonisolated static func readLines(_ handle: FileHandle,
                                              onLine: @escaping @Sendable (Data) -> Void,
                                              onEnd: @escaping @Sendable () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var framer = PlaybackHelperLineFramer()
            var storage = [UInt8](repeating: 0, count: 16_384)
            defer { try? handle.close(); onEnd() }
            do {
                while true {
                    let count = Darwin.read(handle.fileDescriptor, &storage, storage.count)
                    if count < 0, errno == EINTR { continue }
                    guard count > 0 else { return }
                    let bytes = Data(storage.prefix(count))
                    for line in try framer.append(bytes) { onLine(line) }
                }
            } catch { return }
        }
    }
}
