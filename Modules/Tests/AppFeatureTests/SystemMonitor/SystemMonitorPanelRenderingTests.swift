import AppKit
import ComposableArchitecture
import SwiftUI
import SystemMonitor
import Testing
@testable import AppFeature

/// Render the production panel with synthetic samples. No live hardware or network information is captured.
@MainActor
struct SystemMonitorPanelRenderingTests {
    @Test(arguments: [false, true])
    func allTilesAndBatteryHistoryFitTheNarrowPanel(dark: Bool) throws {
        let samples = (0..<24).map(sample)
        let store = Store(initialState: SystemMonitorReducer.State(
            expandedMetrics: [.battery], snapshot: samples.last, history: .init(snapshots: samples)
        )) { SystemMonitorReducer() }
        let content = SystemMonitorPanelView(store: store, preferences: .init())
            .environment(\.colorScheme, dark ? .dark : .light)
            .background(dark ? Color(white: 0.11) : Color.white)
        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = ProposedViewSize(width: 290, height: nil)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        #expect(image.width <= 580)
        #expect(image.height > image.width)
        #expect(store.isSampling == false)
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        Attachment.record(data, named: dark ? "monitor-dark.png" : "monitor-light.png")
    }

    private func sample(_ index: Int) -> SystemMonitorSnapshot {
        let cpu = [0.11, 0.26, 0.18, 0.37, 0.21, 0.32, 0.42, 0.23][index % 8]
        let gpu = [0.22, 0.17, 0.14, 0.31, 0.12][index % 5]
        let gib: UInt64 = 1 << 30
        return SystemMonitorSnapshot(
            timestamp: Date(timeIntervalSince1970: Double(index)),
            cpuUsage: .available(cpu), cpuTemperatureCelsius: .available(52),
            cpuCoreGroups: [.init(kind: .performance, usages: [0.31, 0.21, 0.53, 0.15]),
                            .init(kind: .efficiency, usages: [0.18, 0.12, 0.21, 0.13])],
            gpuUsage: .available(gpu), gpuTemperatureCelsius: .available(47),
            gpuStatistics: .init(rendererUsage: 0.24, tilerUsage: 0.11, memoryInUseBytes: 2 * gib),
            memory: .available(.init(totalBytes: 16 * gib, usedBytes: 9 * gib + UInt64(index) * gib / 24,
                                     pressure: .available(.normal))),
            disks: [.init(id: "main", name: "Macintosh HD", totalBytes: 512 * gib, usedBytes: 270 * gib)],
            network: .available(.init(totalDownloadedBytes: 50 * gib, totalUploadedBytes: 3 * gib,
                                      downloadBytesPerSecond: 4_000_000 * cpu, uploadBytesPerSecond: 250_000 * gpu)),
            battery: .available(.init(charge: 0.72, state: .discharging,
                                      health: .init(estimatedMaximumCapacity: 0.96, cycleCount: 112,
                                                    netPowerWatts: -6 - 10 * cpu, temperatureCelsius: 30)))
        )
    }
}
