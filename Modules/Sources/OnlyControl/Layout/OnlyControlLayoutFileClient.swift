import ComposableArchitecture
import Foundation
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
#endif

public enum OnlyControlLayoutFileResult: Equatable, Sendable {
    case cancelled, imported(Data), exported, failed
}

public struct OnlyControlLayoutFileClient: Sendable {
    public var importFile: @MainActor @Sendable () async -> OnlyControlLayoutFileResult
    public var exportFile: @MainActor @Sendable (Data) async -> OnlyControlLayoutFileResult
    public init(
        importFile: @escaping @MainActor @Sendable () async -> OnlyControlLayoutFileResult = { .cancelled },
        exportFile: @escaping @MainActor @Sendable (Data) async -> OnlyControlLayoutFileResult = { _ in .cancelled }
    ) { self.importFile = importFile; self.exportFile = exportFile }
}

extension OnlyControlLayoutFileClient: DependencyKey {
    public static let testValue = Self()
    public static let liveValue: Self = {
        #if os(macOS)
        return Self(importFile: {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            guard panel.runModal() == .OK, let url = panel.url else { return .cancelled }
            do {
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard values.isRegularFile == true, let size = values.fileSize,
                      size <= OnlyControlLayouts.maximumImportBytes else { return .failed }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                let data = try handle.read(upToCount: OnlyControlLayouts.maximumImportBytes + 1) ?? Data()
                guard data.count <= OnlyControlLayouts.maximumImportBytes else { return .failed }
                return .imported(data)
            } catch { return .failed }
        }, exportFile: { data in
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "OnlyControlLayout.json"
            guard panel.runModal() == .OK, let url = panel.url else { return .cancelled }
            do { try data.write(to: url, options: .atomic); return .exported }
            catch { return .failed }
        })
        #else
        return Self()
        #endif
    }()
}

public extension DependencyValues {
    var onlyControlLayoutFile: OnlyControlLayoutFileClient {
        get { self[OnlyControlLayoutFileClient.self] }
        set { self[OnlyControlLayoutFileClient.self] = newValue }
    }
}
