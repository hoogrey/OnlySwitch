import AudioVisualizer
import Dependencies
import Extensions
import SwiftUI

/// Radio owns the display while playing. Visible hosts otherwise share the external music tap.
struct RadioVisualizerHost: View {
    let isHostVisible: Bool
    @ObservedObject private var item = RadioStationSwitch.shared.playerItem
    @Dependency(\.musicVisualizer) private var music
    @AppStorage(UserDefaults.Key.soundWaveEffectDisplay) private var enabled = true
    @State private var model = WaveformRenderModel()
    @State private var external: MusicVisualizerInput?

    private struct SubscriptionID: Equatable {
        var visible: Bool
        var stationID: UUID?
    }

    var body: some View {
        let station = item.isPlaying ? item.id : nil
        let visible = enabled && isHostVisible
        let active = VisualizerActivity.isActive(enabled: enabled, isPlaying: station != nil || external != nil,
                                                 isHostVisible: isHostVisible)
        AmbientGlowView(model: model, forceIdle: false, isAnimating: active)
            .opacity(active ? 1 : 0)
            .task(id: SubscriptionID(visible: visible, stationID: station)) {
                external = nil
                model.reset()
                guard visible else { return }
                if station != nil {
                    for await frame in RadioSpectrumHub.shared.frames() {
                        guard !Task.isCancelled else { break }
                        model.receive(frame)
                    }
                } else {
                    for await update in music.updates() {
                        guard !Task.isCancelled else { break }
                        if external != update.input {
                            model.reset()
                            external = update.input
                        }
                        if let frame = update.frame { model.receive(frame) }
                    }
                }
            }
    }
}
