import ComposableArchitecture
import Foundation
import RadioBrowser
import SwiftUI
import Testing
@testable import AppFeature

@MainActor
struct HostedRadioPlaybackTests {
    @Test func playbackDetailsDoNotInflateSettingsMinimumHeight() {
        let status = RadioPlaybackStatus(
            currentID: UUID(), isPlaying: true, title: "Test", phase: .playing, sessionID: UUID(),
            routeIndex: 1, bitrateKbps: 128, audioFormat: "AAC",
            routeHistory: [.init(routeIndex: 1, manual: true)]
        )
        let controller = NSHostingController(rootView: RadioPlaybackDetails(playback: status, send: { _ in }))
        #expect(controller.sizeThatFits(in: .zero).height < 240)
    }

    @Test func choosingRouteAfterFailureRetriesThatRouteAndPreservesHistory() throws {
        for phase: RadioPlaybackPhase in [.failed, .recoveryFailed] {
            var commands: [PlaybackHelperCommand] = []
            let host = HostedAudioPlayer(
                mediaSessionHooks: .init(isEnabled: { false }, configure: {}, clear: {}, pause: {}),
                playbackHooks: .init(startHelper: { true }, send: { commands.append($0) }, startMusicMonitor: { _ in })
            )
            let radio = RadioPlayerItemViewModel(isPlaying: true, title: "Test", streamUrl: "https://example.invalid/main", streamInfo: "", id: UUID())
            radio.model.backupURLs = ["https://example.invalid/backup"]
            host.play(stream: radio)
            let session = try #require(host.radioSession?.id)
            host.endRadioPlayback(at: phase)
            #expect(!radio.isPlaying)
            host.selectRadioRoute(stationID: radio.id, sessionID: session, index: 1)
            #expect(radio.isPlaying)
            #expect(commands.filter { $0.action == .play }.last?.url == radio.model.backupURLs[0])
            #expect(host.radioSession?.routeIndex == 1)
            #expect(host.radioSession?.routeHistory.last?.manual == true)
            #expect(host.radioSession?.routeHistory.last?.routeIndex == 1)
            host.endRadioPlayback(at: .failed)
            radio.model.isPlaying = true
            host.play(stream: radio)
            #expect(commands.filter { $0.action == .play }.last?.url == radio.streamUrl)
        }
    }

    @Test func routeHistoryRemainsBounded() {
        let host = HostedAudioPlayer()
        host.radioSession = .init(id: UUID(), stationID: UUID(), streamURL: "", phase: .paused)
        for index in 0..<35 { host.recordRadioRoute(index, manual: true) }
        #expect(host.radioSession?.routeHistory.count == 30)
        #expect(host.radioSession?.routeHistory.first?.routeIndex == 5)
    }

    @Test func manualSwitchKeepsSessionAndTimerAndRejectsStaleEvents() throws {
        var now = Date()
        var commands: [PlaybackHelperCommand] = []
        var musicStarts = 0
        let host = HostedAudioPlayer(
            mediaSessionHooks: .init(isEnabled: { false }, configure: {}, clear: {}, pause: {}),
            playbackHooks: .init(startHelper: { true }, send: { commands.append($0) },
                                 startMusicMonitor: { observe in musicStarts += 1; observe(.playing) })
        )
        host.radioTimer = RadioSleepTimer(now: { now })
        let radio = RadioPlayerItemViewModel(isPlaying: true, title: "Test", streamUrl: "https://example.invalid/main", streamInfo: "", id: UUID())
        radio.model.backupURLs = ["https://example.invalid/backup"]
        host.play(stream: radio)
        let session = try #require(host.radioSession?.id)
        let oldID = try #require(host.playbackID)
        host.setRadioTimer(.set(minutes: 1, sessionID: session)) {}
        let deadline = host.radioTimer.deadline
        host.selectRadioRoute(stationID: radio.id, sessionID: session, index: 1)
        #expect(host.radioSession?.id == session)
        #expect(host.radioSession?.routeIndex == 1)
        #expect(host.radioSession?.routeHistory.last?.manual == true)
        #expect(host.radioTimer.deadline == deadline)
        #expect(host.playbackID != oldID)
        #expect(commands.filter { $0.action == .play }.last?.url == radio.model.backupURLs[0])
        #expect(musicStarts == 1)
        host.receiveHelperEvent(.init(trackInfo: "stale", playbackID: oldID, phase: .playing))
        #expect(host.radioSession?.currentProgram == "")
        host.selectRadioRoute(stationID: radio.id, sessionID: UUID(), index: 0)
        host.selectRadioRoute(stationID: radio.id, sessionID: session, index: 2)
        #expect(host.radioSession?.routeIndex == 1)
        now.addTimeInterval(65)
        host.selectRadioRoute(stationID: radio.id, sessionID: session, index: 0)
        #expect(!radio.isPlaying)
        #expect(host.radioTimer.deadline == nil)
        #expect(commands.filter { $0.action == .play }.count == 2)
    }

    @Test func pausedRouteSelectionDoesNotPlayAndIsUsedOnResume() throws {
        var commands: [PlaybackHelperCommand] = []
        let host = HostedAudioPlayer(
            mediaSessionHooks: .init(isEnabled: { false }, configure: {}, clear: {}, pause: {}),
            playbackHooks: .init(startHelper: { true }, send: { commands.append($0) }, startMusicMonitor: { _ in })
        )
        let radio = RadioPlayerItemViewModel(isPlaying: true, title: "Test", streamUrl: "https://example.invalid/main", streamInfo: "", id: UUID())
        radio.model.backupURLs = ["https://example.invalid/backup"]
        host.play(stream: radio)
        radio.model.isPlaying = false
        host.pause()
        let session = try #require(host.radioSession?.id)
        host.selectRadioRoute(stationID: radio.id, sessionID: session, index: 1)
        #expect(commands.filter { $0.action == .play }.count == 1)
        #expect(!radio.isPlaying)
        radio.model.isPlaying = true
        host.play(stream: radio)
        #expect(commands.filter { $0.action == .play }.last?.url == radio.model.backupURLs[0])
        #expect(host.radioSession?.routeHistory.last?.manual == true)
    }

    @Test func failoverKeepsIdentityAndExpiryBeatsRetryAndWake() async throws {
        let clock = TestClock()
        var now = Date()
        var commands: [PlaybackHelperCommand] = []
        var musicStarts = 0
        let host = HostedAudioPlayer(
            mediaSessionHooks: .init(isEnabled: { false }, configure: {}, clear: {}, pause: {}),
            playbackHooks: .init(startHelper: { true }, send: { commands.append($0) },
                                 startMusicMonitor: { observe in musicStarts += 1; observe(.playing) })
        )
        host.radioReconnect = host.makeRadioReconnect(clock: clock)
        host.radioTimer = RadioSleepTimer(clock: clock, now: { now })
        let primary = "https://example.org/main"
        let backup = "https://example.org/backup"
        let radio = RadioPlayerItemViewModel(isPlaying: true, title: "Test", streamUrl: primary, streamInfo: "", id: UUID())
        radio.model.backupURLs = [backup]
        host.play(stream: radio)
        let session = try #require(host.radioSession?.id)
        host.setRadioTimer(.set(minutes: 1, sessionID: session)) {}
        let initial = RadioAudioInfo(bitrateKbps: 192, format: "MP3")
        host.receiveHelperEvent(.init(audioInfo: initial, trackInfo: "Current", playbackID: session))
        #expect(host.radioSession?.audioInfo == initial)
        for seconds in [1, 2, 4, 8, 16, 1] {
            let id = try #require(host.playbackID)
            host.receiveHelperEvent(.init(playbackID: id, phase: .failed))
            await Task.megaYield()
            await clock.advance(by: .seconds(seconds))
            #expect(host.playbackID != id)
        }
        let id = try #require(host.playbackID)
        let plays = commands.filter { $0.action == .play }
        #expect(plays.compactMap(\.url) == Array(repeating: primary, count: 6) + [backup])
        #expect(Set(plays.compactMap(\.playbackID)).count == 7)
        #expect(musicStarts == 1)
        #expect(host.radioSession?.id == session)
        #expect(host.radioSession?.routeIndex == 1)
        #expect(host.radioSession?.routeHistory.last?.routeIndex == 1)
        #expect(host.radioSession?.routeHistory.last?.manual == false)
        #expect(radio.streamUrl == primary)
        host.receiveHelperEvent(.init(audioInfo: initial, trackInfo: "Old", playbackID: session, phase: .playing))
        #expect(host.radioSession?.audioInfo == nil)
        #expect(host.radioSession?.currentProgram == "")
        #expect(radio.trackInfo == "Current")
        host.receiveHelperEvent(.init(radioPhase: .playing, playbackID: id, phase: .playing))
        #expect(host.radioSession?.phase == .recovered)
        host.receiveHelperEvent(.init(playbackID: id, phase: .stalled))
        // Simulate the system clock crossing the deadline before the retry task resumes.
        await Task.megaYield()
        now.addTimeInterval(65)
        await clock.advance(by: .seconds(2))
        host.radioDidWake()
        host.receiveHelperEvent(.init(trackInfo: "Late", playbackID: id, phase: .playing))
        await clock.advance(by: .seconds(120))
        #expect(!radio.isPlaying)
        #expect(radio.trackInfo.isEmpty)
        #expect(host.playbackID == nil)
        #expect(host.radioTimer.deadline == nil)
        #expect(commands.filter { $0.action == .play }.count == 7)
        #expect(commands.filter { $0.action == .stop }.count == 1)
    }
}
