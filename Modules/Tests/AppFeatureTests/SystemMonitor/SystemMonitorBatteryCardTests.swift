import AppKit
import SwiftUI
import SystemMonitor
import Testing
@testable import AppFeature

struct SystemMonitorBatteryCardTests {
    @MainActor
    @Test(arguments: [false, true])
    func detailsFitTheMenuPanelAndExpandInBothModes(compact: Bool) throws {
        let samples: [Double?] = [-9, -11, -8, nil, 0, 3, 8, 6, 7, 6.5]
        let history = SystemMonitorHistory(snapshots: samples.enumerated().map { index, watts in
            SystemMonitorSnapshot(
                timestamp: Date(timeIntervalSince1970: Double(index)),
                battery: .available(.init(charge: 0.52, state: .charging, minutesRemaining: 68,
                                          health: .init(estimatedMaximumCapacity: 0.94, cycleCount: 102,
                                                        netPowerWatts: watts, adapterPowerWatts: 67, temperatureCelsius: 29)))
            )
        })
        let snapshot = try #require(history.snapshots.last)
        let battery = try #require(snapshot.battery?.value)
        let width = 290
        var heights: [Int] = []
        for expanded in [false, true] {
            let details = SystemMonitorBatteryHealthView(
                health: battery.health, history: history, isExpanded: .constant(expanded)
            )
            let renderer = ImageRenderer(content: Group {
                if compact {
                    SystemMonitorCompactMetricView(metric: .battery, snapshot: snapshot, batteryDetails: details)
                } else {
                    SystemMonitorBatteryCard(battery: battery, batteryDetails: details)
                }
            }
            .environment(\.colorScheme, compact ? .dark : .light)
            .background(compact ? Color.black : Color.white))
            renderer.proposedSize = ProposedViewSize(width: CGFloat(width), height: nil)
            let image = try #require(renderer.cgImage)
            #expect(image.width <= width)
            heights.append(image.height)
            if expanded {
                let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                Attachment.record(png, named: compact ? "battery-compact.png" : "battery-card.png")
            }
        }
        #expect(heights[1] > heights[0])
    }

    @MainActor
    @Test(arguments: [false, true], [false, true])
    func sparseHistoryUsesLessHeightInNarrowPanels(compact: Bool, dark: Bool) throws {
        let battery = SystemMonitorBattery(charge: 0.52, state: .charging,
                                           health: .init(netPowerWatts: 6))
        func snapshot(_ second: Int) -> SystemMonitorSnapshot {
            SystemMonitorSnapshot(timestamp: Date(timeIntervalSince1970: Double(second)),
                                  battery: .available(battery))
        }
        let current = snapshot(2)
        let histories = [
            SystemMonitorHistory(),
            SystemMonitorHistory(snapshots: [snapshot(0)]),
            SystemMonitorHistory(snapshots: [snapshot(0), snapshot(1), snapshot(2)]),
            SystemMonitorHistory(snapshots: [0, 1, 2, 152, 153, 154].map(snapshot)),
            SystemMonitorHistory(snapshots: [0, 10, 20].map(snapshot)),
        ]
        var heights: [Int] = []
        for (index, history) in histories.enumerated() {
            let details = SystemMonitorBatteryHealthView(
                health: battery.health, history: history, isExpanded: .constant(true)
            )
            let renderer = ImageRenderer(content: Group {
                if compact {
                    SystemMonitorCompactMetricView(metric: .battery, snapshot: current, batteryDetails: details)
                } else {
                    SystemMonitorBatteryCard(battery: battery, batteryDetails: details)
                }
            }
            .environment(\.colorScheme, dark ? .dark : .light))
            renderer.proposedSize = ProposedViewSize(width: 290, height: nil)
            let image = try #require(renderer.cgImage)
            #expect(image.width <= 290)
            heights.append(image.height)
            if index == 3 {
                let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                Attachment.record(png, named: "battery-gap-\(compact ? "compact" : "regular")-\(dark ? "dark" : "light").png")
            }
        }
        #expect(heights[3] >= heights[2])
        #expect(heights[4] >= heights[2])
        #expect(heights[0] + 20 <= heights[2])
        #expect(heights[1] + 20 <= heights[2])
    }

}
