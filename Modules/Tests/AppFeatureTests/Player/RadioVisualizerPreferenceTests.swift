import AudioVisualizer
import Foundation
import Testing
@testable import AppFeature

struct RadioVisualizerPreferenceTests {
    @Test func persistedJSONToggleControlsAnalysisDemand() throws {
        let suite = "RadioVisualizerPreferenceTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = "soundWaveEffectDisplayKey"
        for enabled in [true, false, true] {
            defaults.set(try JSONEncoder().encode(enabled), forKey: key)
            let stored = try #require(defaults.data(forKey: key))
            let isActive = VisualizerActivity.isActive(
                enabled: RadioVisualizerPreference.isEnabled(stored), isPlaying: true, isHostVisible: true
            )
            #expect(isActive == enabled)
        }
        #expect(RadioVisualizerPreference.isEnabled(Data()))
    }
}
