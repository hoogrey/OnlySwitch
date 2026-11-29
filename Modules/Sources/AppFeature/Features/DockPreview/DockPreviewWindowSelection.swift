import CoreGraphics
import Foundation

struct DockPreviewWindowCandidate {
    let frame: CGRect
    let title: String
    let isWindowServerOpaque: Bool
    var isOnScreen: Bool = true
}

struct DockPreviewWindowMatch: Equatable {
    let source: Int
    let accessibility: Int?
    let title: String
}

enum DockPreviewWindowSelection {
    static func select(
        sources: [DockPreviewWindowCandidate], accessibility: [DockPreviewWindowCandidate]?,
        fallbackTitle: String, limit: Int = 12
    ) -> [DockPreviewWindowMatch] {
        guard let accessibility, !accessibility.isEmpty else {
            return Array(sources.enumerated().compactMap { index, source in
                let title = clean(source.title)
                guard source.isOnScreen, source.isWindowServerOpaque, !title.isEmpty else { return nil }
                return DockPreviewWindowMatch(source: index, accessibility: nil, title: title)
            }.prefix(limit))
        }
        let geometry = sources.map { source in accessibility.map { framesMatch(source, $0) } }
        let scores = sources.map { source in accessibility.map { score(source, $0) } }
        let matches: [DockPreviewWindowMatch] = sources.indices.compactMap { index in
            let row = scores[index]
            guard let best = row.max() else { return nil }
            if best == 0 {
                guard !geometry[index].contains(true) else { return nil }
                let title = clean(sources[index].title)
                guard sources[index].isOnScreen, sources[index].isWindowServerOpaque, !title.isEmpty else { return nil }
                return .init(source: index, accessibility: nil, title: title)
            }
            let targets = row.indices.filter { row[$0] == best }
            guard targets.count == 1, let target = targets.first else { return nil }
            let column = scores.map { $0[target] }
            guard column.max() == best, column.filter({ $0 == best }).count == 1 else { return nil }
            let sourceTitle = clean(sources[index].title)
            let axTitle = clean(accessibility[target].title)
            let title = !sourceTitle.isEmpty ? sourceTitle : (!axTitle.isEmpty ? axTitle : fallbackTitle)
            return .init(source: index, accessibility: target, title: title)
        }
        return Array(matches.prefix(limit))
    }

    private static func clean(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func score(_ source: DockPreviewWindowCandidate, _ ax: DockPreviewWindowCandidate) -> Int {
        guard framesMatch(source, ax) else { return 0 }
        let first = clean(source.title), second = clean(ax.title)
        if !first.isEmpty && first == second { return 2 }
        return 1
    }

    private static func framesMatch(_ source: DockPreviewWindowCandidate, _ ax: DockPreviewWindowCandidate) -> Bool {
        abs(source.frame.minX - ax.frame.minX) <= 4 &&
            abs(source.frame.minY - ax.frame.minY) <= 4 &&
            abs(source.frame.width - ax.frame.width) <= 4 &&
            abs(source.frame.height - ax.frame.height) <= 4
    }

    static func summary(sources: [DockPreviewWindowCandidate], accessibility: [DockPreviewWindowCandidate], selected: Int) -> String {
        var equal = 0, conflict = 0, empty = 0, ambiguous = 0, pairs = 0
        let matrix = sources.map { source in accessibility.map { framesMatch(source, $0) } }
        var nearest: (delta: CGFloat, width: CGFloat, height: CGFloat)?
        for source in sources {
            for target in accessibility {
                let width = abs(source.frame.width - target.frame.width)
                let height = abs(source.frame.height - target.frame.height)
                let delta = max(abs(source.frame.minX - target.frame.minX),
                                abs(source.frame.minY - target.frame.minY), width, height)
                if nearest == nil || delta < nearest!.delta {
                    nearest = (delta, width, height)
                }
            }
        }
        for source in sources.indices {
            for target in accessibility.indices where matrix[source][target] {
                pairs += 1
                let a = clean(sources[source].title), b = clean(accessibility[target].title)
                if a.isEmpty || b.isEmpty { empty += 1 }
                else if a == b { equal += 1 } else { conflict += 1 }
                if matrix[source].filter({ $0 }).count > 1 || matrix.filter({ $0[target] }).count > 1 { ambiguous += 1 }
            }
        }
        let delta = nearest.map { String(format: "%.1f", Double($0.delta)) } ?? "none"
        let width = nearest.map { String(format: "%.1f", Double($0.width)) } ?? "none"
        let height = nearest.map { String(format: "%.1f", Double($0.height)) } ?? "none"
        return "sc=\(sources.count) ax=\(accessibility.count) pairs=\(pairs) equal=\(equal) conflict=\(conflict) empty=\(empty) ambiguous=\(ambiguous) selected=\(selected) minDelta=\(delta) widthDelta=\(width) heightDelta=\(height)"
    }

}
