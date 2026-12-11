import AudioVisualizer
import Extensions
import SwiftUI

/// Decorative spectrum glow, subscribed only while this host is visible and radio is playing.
struct RadioVisualizerHost: View {
    let isHostVisible: Bool
    @ObservedObject private var item = RadioStationSwitch.shared.playerItem
    @AppStorage(UserDefaults.Key.soundWaveEffectDisplay) private var enabledData = Data()
    @State private var model = WaveformRenderModel()

    private struct SubscriptionID: Equatable {
        let active: Bool
        let stationID: UUID
    }

    private var active: Bool {
        VisualizerActivity.isActive(enabled: RadioVisualizerPreference.isEnabled(enabledData),
                                    isPlaying: item.isPlaying, isHostVisible: isHostVisible)
    }

    var body: some View {
        AmbientGlowView(model: model, forceIdle: !item.isPlaying, isAnimating: active)
            .task(id: SubscriptionID(active: active, stationID: item.id)) {
                model.reset()
                guard active else { return }
                for await frame in RadioSpectrumHub.shared.frames() {
                    guard !Task.isCancelled else { break }
                    model.receive(frame)
                }
            }
            .isHidden(!active, remove: true)
    }
}
