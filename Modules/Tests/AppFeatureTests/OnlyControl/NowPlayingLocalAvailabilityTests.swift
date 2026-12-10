import OnlyControl
import Testing
@testable import AppFeature

@Suite struct NowPlayingLocalAvailabilityTests {
    @Test(arguments: [false, true], [false, true])
    @MainActor
    func sourcesUseIndependentPreferences(radio: Bool, noise: Bool) {
        #expect(NowPlayingLocalLive.isEnabled(.radio, radio: radio, noise: noise) == radio)
        #expect(NowPlayingLocalLive.isEnabled(.backgroundNoise, radio: radio, noise: noise) == noise)
        #expect(!NowPlayingLocalLive.isEnabled(.appleMusic, radio: radio, noise: noise))
        #expect(!NowPlayingLocalLive.isEnabled(.spotify, radio: radio, noise: noise))
    }
}
