import AudioVisualizer
import Foundation
import Testing
@testable import AppFeature

struct RadioVisualizerPreferenceTests {
    @Test(arguments: [true, false])
    func migratedToggleControlsAnalysisDemand(enabled: Bool) throws {
        let suite = "RadioVisualizerPreferenceTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = "soundWaveEffectDisplayKey"
        defaults.set(try JSONEncoder().encode(enabled), forKey: key)
        let migrated = SoundWavePreference.read(in: defaults)
        #expect(migrated == enabled)
        #expect(defaults.object(forKey: key) as? Bool == enabled)
        #expect(VisualizerActivity.isActive(
            enabled: migrated, isPlaying: true, isHostVisible: true
        ) == enabled)
        #expect(VisualizerActivity.isActive(
            enabled: migrated, isPlaying: true, isHostVisible: false
        ) == false)
        #expect(VisualizerActivity.isActive(
            enabled: migrated, isPlaying: false, isHostVisible: true
        ) == false)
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
