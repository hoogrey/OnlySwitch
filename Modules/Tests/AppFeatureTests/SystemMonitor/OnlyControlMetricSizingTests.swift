import AppKit
import SwiftUI
import SystemMonitor
import Testing
import ComposableArchitecture
@testable import OnlyControl
@testable import AppFeature

struct OnlyControlMetricSizingTests {
    @Test(arguments: [SystemMonitorMetric.cpu, .gpu, .memory, .disk, .network])
    @MainActor
    func compactMetricFitsWideControlTile(metric: SystemMonitorMetric) throws {
        let snapshots = [
            SystemMonitorSnapshot(timestamp: .now),
            SystemMonitorSnapshot(timestamp: .now, cpuUsage: .available(0.75), gpuUsage: .available(0.5),
                network: .available(.init(totalDownloadedBytes: 0, totalUploadedBytes: 0,
                                          downloadBytesPerSecond: 1_000_000_000, uploadBytesPerSecond: 1_000_000_000)))
        ]
        for snapshot in snapshots {
            let renderer = ImageRenderer(content: SystemMonitorCompactMetricView(
                metric: metric, snapshot: snapshot, fitsControlTile: true
            ))
            // A 179-point wide tile has 20 points of surface padding.
            renderer.proposedSize = ProposedViewSize(width: 159, height: nil)
            let image = try #require(renderer.cgImage)
            #expect(image.width <= 159)
        }
    }

    @Test(arguments: [false, true])
    @MainActor
    func mixedGridKeepsRenderedModulesInsideTheirCells(hasValues: Bool) throws {
        let kinds: [OnlyControlModuleKind] = [
            .systemStatus(.cpu), .control(.init(unit: .builtIn, id: "2")),
            .control(.init(unit: .builtIn, id: "8")), .systemStatus(.gpu),
            .control(.init(unit: .builtIn, id: "9")), .control(.init(unit: .builtIn, id: "10")),
            .systemStatus(.disk), .control(.init(unit: .builtIn, id: "11")),
            .control(.init(unit: .builtIn, id: "12")),
            .systemStatus(.network), .control(.init(unit: .builtIn, id: "13")),
            .control(.init(unit: .builtIn, id: "14")), .systemStatus(.memory), .brightness
        ]
        let sizes: [OnlyControlModuleSize] = [.wide, .small, .small, .wide, .small, .small,
                                               .wide, .small, .small, .wide, .small, .small, .large, .banner]
        let catalog = kinds.map { kind in
            OnlyControlCatalogEntry(kind: kind, title: kind.persistentID, symbolName: nil, iconData: nil,
                                    legacyOrderKey: nil, defaultWeight: 0)
        }
        let layout = OnlyControlLayout(entries: zip(kinds, sizes).map { .init(id: $0.persistentID, size: $1) })
        let store = Store(initialState: OnlyControlLayoutFeature.State(layout: layout, storage: .loaded, catalog: catalog)) {
            OnlyControlLayoutFeature()
        }
        let snapshot = SystemMonitorSnapshot(timestamp: .now,
            cpuUsage: hasValues ? .available(0.75) : .unavailable,
            gpuUsage: hasValues ? .available(0.5) : .unavailable,
            disks: hasValues ? (0..<4).map { .init(id: "\($0)", name: "A very long disk name \($0)", totalBytes: 100, usedBytes: 50) } : [],
            network: hasValues ? .available(.init(totalDownloadedBytes: 0, totalUploadedBytes: 0,
                downloadBytesPerSecond: 1_000_000_000, uploadBytesPerSecond: 1_000_000_000)) : .unavailable)
        let renderer = ImageRenderer(content: OnlyControlGridLayout(columns: 4) {
            ForEach(store.modules) { module in
                OnlyControlModuleCell(store: store, module: module) { module in
                    Group {
                        if case let .systemStatus(metric) = module.kind {
                            SystemStatusModuleView(metric: metric, size: module.size, entry: module.entry,
                                                   snapshot: snapshot, onShowDetails: {})
                        } else {
                            Color.clear
                        }
                    }
                    .overlay(Rectangle().strokeBorder(Color(red: 1, green: 0, blue: 1), lineWidth: 2))
                }
            }
        }.frame(width: 368))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        Attachment.record(png, named: "mixed-grid-\(hasValues ? "values" : "unavailable").png")
        try #require(image.width == 368)
        try #require(image.height == 653)
        // Each row has 83-point columns, 12-point gutters, and 178-point wide tiles.
        // Gutter pixels detect actual drawing overflow, including the real metric subview.
        let bytesPerRow = image.width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * image.height)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(data: buffer.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        func isContentPixel(x: Int, y: Int) -> Bool {
            let offset = y * bytesPerRow + x * 4
            let alpha = pixels[offset + 3]
            // Measured glass shadows are pure black with alpha at most 16; allow a small margin.
            let isGlassShadow = pixels[offset] == 0 && pixels[offset + 1] == 0 && pixels[offset + 2] == 0 && alpha <= 32
            return alpha != 0 && !isGlassShadow
        }
        var overflow: CGPoint?
        for y in 0..<image.height {
            // The first four rows have four columns. Check the center of each gutter,
            // allowing the subtle shadows at card edges without allowing overlap.
            let fromTop = y
            guard fromTop < 368 else { continue }
            for x in [184, 279] {
                if isContentPixel(x: x, y: y) {
                    overflow = CGPoint(x: x, y: fromTop)
                    break
                }
            }
            if overflow != nil { break }
        }
        #expect(overflow == nil, "Drawing entered gutter at \(String(describing: overflow))")
        #expect(pixels[40 * bytesPerRow + 1 * 4 + 3] > 0, "The first tile must actually render")
        for y in [89, 184, 279, 374, 564] {
            let hasDrawing = (0..<image.width).contains { isContentPixel(x: $0, y: y) }
            #expect(!hasDrawing, "Drawing entered horizontal gutter at y=\(y)")
        }
    }
}
