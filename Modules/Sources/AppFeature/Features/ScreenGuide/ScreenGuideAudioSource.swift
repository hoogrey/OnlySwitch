/// A local recording source, ended only after its last buffer is delivered.
protocol ScreenGuideAudioSource: Sendable {
    func start()
    func stop() async
    func discard() async
}

extension ScreenGuideAudioSource {
    func discard() async { await stop() }
}

extension ScreenGuideMicrophone: ScreenGuideAudioSource {}
