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
}
