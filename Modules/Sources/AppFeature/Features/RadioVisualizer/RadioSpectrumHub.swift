import AudioVisualizer
import Foundation

/// Fan out only the newest helper frame to visible visualizers; analysis runs while any
/// host has a subscriber and stops as soon as the final host closes or hides the effect.
@MainActor
final class RadioSpectrumHub {
    static let shared = RadioSpectrumHub { value in
        (PlayerManager.shared.player as? HostedAudioPlayer)?.setSpectrumDemand(value)
    }
    private let setDemand: @MainActor (Bool) -> Void

    init(setDemand: @escaping @MainActor (Bool) -> Void) {
        self.setDemand = setDemand
    }

    private var subscriptions: [UUID: AsyncStream<SpectrumFrame>.Continuation] = [:]

    var hasDemand: Bool { !subscriptions.isEmpty }

    func frames() -> AsyncStream<SpectrumFrame> {
        let (stream, continuation) = AsyncStream.makeStream(of: SpectrumFrame.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        subscriptions[id] = continuation
        if subscriptions.count == 1 { setDemand(true) }
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.subscriptions.removeValue(forKey: id) != nil else { return }
                if self.subscriptions.isEmpty { self.setDemand(false) }
            }
        }
        return stream
    }

    func publish(_ frame: SpectrumFrame) {
        guard frame.isValid else { return }
        for continuation in subscriptions.values { continuation.yield(frame) }
    }
}
