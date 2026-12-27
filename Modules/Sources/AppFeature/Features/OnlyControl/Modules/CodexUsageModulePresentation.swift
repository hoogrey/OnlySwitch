import OnlyAgent

/// Adapts cached data for every Only Control size without initiating a refresh.
struct CodexUsageModulePresentation {
    let cards: [CodexUsagePresentation.Card]

    init(_ snapshot: CodexUsageSnapshot?) {
        cards = snapshot.map { CodexUsagePresentation($0).primary } ?? [.unavailable]
    }
}
