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

@MainActor
struct RadioSpectrumDemandTests {
    @Test(.timeLimit(.minutes(1)))
    func cancellingOneHostKeepsTheOtherActiveUntilTheLastCancellation() async {
        let (updates, sink) = AsyncStream<Bool>.makeStream()
        let hub = RadioSpectrumHub { sink.yield($0) }
        var iterator = updates.makeAsyncIterator()
        let first = hub.frames()
        let second = hub.frames()
        #expect(await iterator.next() == true)
        let firstReader = Task { for await _ in first {} }
        let secondReader = Task { for await _ in second {} }
        firstReader.cancel()
        await firstReader.value
        #expect(hub.hasDemand)
        secondReader.cancel()
        await secondReader.value
        #expect(await iterator.next() == false)
        #expect(!hub.hasDemand)
        sink.finish()
        #expect(await iterator.next() == nil)
    }
}
