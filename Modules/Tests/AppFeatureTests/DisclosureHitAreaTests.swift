import AppKit
import ComposableArchitecture
import Extensions
import OnlyControl
import SwiftUI
import SystemMonitor
import Testing
@testable import AppFeature

@MainActor
struct DisclosureHitAreaTests {
    @Test
    func localWindowDispatchesRealButtonClick() throws {
        let state = HeaderState()
        let window = makeWindow(Button { state.count += 1 } label: {
            Text("Window event control").frame(width: 200, height: 24, alignment: .leading)
                .contentShape(Rectangle())
        }.buttonStyle(.plain))
        defer { window.close() }
        try click(window: window, hostPoint: NSPoint(x: 30, y: 12))
        #expect(state.count == 1, "The local window must deliver a real click to a working button")
    }

    @Test(arguments: [false, true])
    func batteryTitleTogglesInBothCards(compact: Bool) throws {
        let state = BatteryState()
        let window = makeWindow(BatteryFixture(state: state, compact: compact, hasCapacity: true))
        defer { window.close() }
        let row = try batteryRow(compact: compact, hasCapacity: true)
        let textWidth = batteryTitleWidth(compact: compact)
        let point = NSPoint(x: row.minX + 20 + textWidth / 2, y: row.minY + 8)
        try click(window: window, hostPoint: point)
        #expect(state.expanded == true, "Battery title at \(point), details frame \(row)")
        #expect(state.writes == [true], "One click must make one binding change")
        try click(window: window, hostPoint: point)
        #expect(state.expanded == false, "Second title click collapses")
        #expect(state.writes == [true, false])
    }

    @Test(arguments: [false, true])
    func batteryRowRegionsAndContent(compact: Bool) throws {
        let state = BatteryState()
        let window = makeWindow(BatteryFixture(state: state, compact: compact, hasCapacity: true))
        defer { window.close() }
        let row = try batteryRow(compact: compact, hasCapacity: true)
        let width = batteryTitleWidth(compact: compact)
        let points = [
            NSPoint(x: row.minX + 7, y: row.minY + 8), // arrow
            NSPoint(x: row.minX + 20 + width + 5, y: row.minY + 8), // gap
            NSPoint(x: row.maxX - 65, y: row.minY + 8), // trailing blank
            NSPoint(x: row.maxX - 15, y: row.minY + 8) // capacity
        ]
        for point in points {
            try click(window: window, hostPoint: point)
            #expect(state.expanded == true, "Row point \(point), details frame \(row)")
            try click(window: window, hostPoint: point)
            #expect(state.expanded == false, "Second click at \(point) collapses")
        }
        try click(window: window, hostPoint: points[0])
        #expect(state.expanded == true)
        try click(window: window, hostPoint: NSPoint(x: row.minX + 35, y: row.minY + 40))
        #expect(state.expanded == true, "Clicking expanded content does not toggle")
    }

    @Test(arguments: [false, true])
    func batteryWithoutCapacity(compact: Bool) throws {
        let state = BatteryState()
        let window = makeWindow(BatteryFixture(state: state, compact: compact, hasCapacity: false))
        defer { window.close() }
        let row = try batteryRow(compact: compact, hasCapacity: false)
        try click(window: window, hostPoint: NSPoint(x: row.minX + 20 + batteryTitleWidth(compact: compact) / 2,
                                                    y: row.minY + 8))
        #expect(state.expanded == true)
    }

    @Test(arguments: [true, false])
    func onlyControlHeaderRegions(showsDetails: Bool) throws {
        let state = HeaderState()
        let entry = OnlyControlCatalogEntry(kind: .brightness, title: "Fixture heading", symbolName: "sun.max",
                                            iconData: nil, legacyOrderKey: nil, defaultWeight: 0)
        let window = makeWindow(OnlyControlModuleHeader(entry: entry, showsDetails: showsDetails) {
            state.count += 1
        }.frame(width: 260))
        defer { window.close() }
        let titleWidth = ("Fixture heading" as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        ]).width
        let points = [NSPoint(x: 22 + titleWidth / 2, y: 8), NSPoint(x: 8, y: 8),
                      NSPoint(x: 190, y: 8), NSPoint(x: 253, y: 8)]
        for (index, point) in points.enumerated() {
            let before = state.count
            try click(window: window, hostPoint: point)
            #expect(state.count == before + (showsDetails ? 1 : 0), "Header region \(index) at \(point)")
        }
    }

    @Test
    func mixerHeaderAndControlsHaveSeparateHitAreas() throws {
        let state = MixerState()
        let row = SoundMixerVM.AppRow(id: "fixture", name: "Fixture app", icon: nil, control: .scriptable,
                                       volume: 50, isMuted: false, volumeBeforeMute: 50)
        let window = makeWindow(SoundMixerAppControls(row: row, isExpanded: false,
            onToggleExpanded: { state.toggles += 1 }, onToggleMute: { state.mutes += 1 },
            onChange: { state.changes.append($0) }, onCommit: { state.commits.append($0) })
            .frame(width: 260))
        defer { window.close() }

        for (index, point) in [NSPoint(x: 30, y: 10), NSPoint(x: 170, y: 10),
                               NSPoint(x: 250, y: 10)].enumerated() {
            try click(window: window, hostPoint: point)
            waitUntil { state.toggles >= index + 1 }
            #expect(state.toggles == index + 1, "Mixer header region \(index) at \(point)")
            #expect(state.mutes == 0 && state.changes.isEmpty && state.commits.isEmpty)
        }

        try click(window: window, hostPoint: NSPoint(x: 75, y: 32))
        waitUntil { !state.commits.isEmpty }
        #expect(state.changes.isEmpty == false, "Slider click must change volume")
        #expect(state.commits.isEmpty == false, "Slider click must commit volume")
        #expect(state.toggles == 3 && state.mutes == 0, "Slider must not toggle expansion or mute")

        let changes = state.changes.count
        let commits = state.commits.count
        try click(window: window, hostPoint: NSPoint(x: 250, y: 32))
        waitUntil { state.mutes == 1 }
        #expect(state.mutes == 1)
        #expect(state.toggles == 3 && state.changes.count == changes && state.commits.count == commits,
                "Mute must not toggle expansion or adjust volume")
    }

    @Test(arguments: [SystemMonitorMetric.cpu, .memory, .network])
    func panelTitleAndTrailingSpaceToggleWithoutAffectingContent(metric: SystemMonitorMetric) throws {
        let snapshot = SystemMonitorSnapshot(
            timestamp: .now, cpuUsage: .available(0.2),
            memory: .available(.init(totalBytes: 4096, usedBytes: 2250)),
            network: .available(.init(totalDownloadedBytes: 144000, totalUploadedBytes: 11000,
                                      downloadBytesPerSecond: 9200, uploadBytesPerSecond: 11000))
        )
        let store = Store(initialState: SystemMonitorReducer.State(
            snapshot: snapshot, history: .init(snapshots: [snapshot])
        )) { SystemMonitorReducer() }
        let panel = SystemMonitorPanelView(
            store: store, preferences: SystemMonitorPreferences(enabledPanelMetrics: [metric], isCompactMode: false)
        ).frame(width: 290).fixedSize(horizontal: false, vertical: true)
        let height = NSHostingView(rootView: panel).fittingSize.height
        #expect(height > 40)
        let window = makeWindow(panel)
        defer { window.close() }
        let y = height - 15 - SystemMonitorTileMetrics.padding - 11
        for x in [CGFloat(69), 248] {
            try click(window: window, hostPoint: NSPoint(x: x, y: y))
            #expect(store.expandedMetrics == [metric])
            if x == 69 {
                try click(window: window, hostPoint: NSPoint(x: 64, y: y + 29))
                #expect(store.expandedMetrics == [metric])
            }
            try click(window: window, hostPoint: NSPoint(x: x, y: y))
            #expect(store.expandedMetrics.isEmpty)
        }
        #expect(store.isSampling == false)
    }

    private func waitUntil(_ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(1)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    private final class BatteryState { var expanded = false; var writes: [Bool] = [] }
    private final class HeaderState { var count = 0 }
    private final class MixerState {
        var toggles = 0
        var mutes = 0
        var changes: [Double] = []
        var commits: [Double] = []
    }
    private struct BatteryFixture: View {
        let state: BatteryState
        let compact: Bool
        let hasCapacity: Bool
        @State private var expanded = false

        var body: some View {
            let health = SystemMonitorBatteryHealth(estimatedMaximumCapacity: hasCapacity ? 0.94 : nil, cycleCount: 102)
            let battery = SystemMonitorBattery(charge: 0.52, state: .charging, minutesRemaining: 68, health: health)
            let details = SystemMonitorBatteryHealthView(health: health, history: SystemMonitorHistory(),
                isExpanded: Binding(get: { expanded }, set: { expanded = $0; state.expanded = $0; state.writes.append($0) }))
            let snapshot = SystemMonitorSnapshot(timestamp: .now, battery: .available(battery))
            Group {
                if compact {
                    SystemMonitorCompactMetricView(metric: .battery, snapshot: snapshot, batteryDetails: details)
                } else {
                    details.systemMonitorTileSurface()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: 290)

        }
    }

    private func batteryRow(compact: Bool, hasCapacity: Bool) throws -> CGRect {
        // Measure the same collapsed production card at its actual window width.
        let renderer = ImageRenderer(content: BatteryFixture(state: BatteryState(), compact: compact,
                                                               hasCapacity: hasCapacity))
        renderer.proposedSize = ProposedViewSize(width: 290, height: nil)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let horizontal: CGFloat = compact ? 12 : SystemMonitorTileMetrics.padding
        let bottom: CGFloat = compact ? 9 : SystemMonitorTileMetrics.padding
        let height = CGFloat(image.height)
        #expect(height > bottom + 16, "The collapsed card must have a measurable height")
        return CGRect(x: horizontal, y: height - bottom - 16,
                      width: 290 - 2 * horizontal, height: 16)
    }

    private func batteryTitleWidth(compact: Bool) -> CGFloat {
        ("Battery Health".localized() as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: compact ? NSFont.smallSystemFontSize : NSFont.systemFontSize,
                                     weight: .medium)
        ]).width
    }

    private func makeWindow<Content: View>(_ content: Content) -> NSWindow {
        _ = NSApplication.shared
        let host = NSHostingView(rootView: content.frame(width: 290, height: 480, alignment: .topLeading))
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 290, height: 480),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = host
        window.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        return window
    }

    private func click(window: NSWindow, hostPoint: NSPoint) throws {
        let host = try #require(window.contentView)
        let point = host.convert(hostPoint, to: nil)
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
        }
        let down = try event(.leftMouseDown)
        let up = try event(.leftMouseUp)
        window.sendEvent(down)
        window.sendEvent(up)
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        host.layoutSubtreeIfNeeded()
    }
}
