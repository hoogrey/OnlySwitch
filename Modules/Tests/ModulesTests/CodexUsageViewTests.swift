#if os(macOS)
import AppKit
import ComposableArchitecture
import SwiftUI
import Testing
@testable import OnlyAgent

@MainActor
struct CodexUsageViewTests {
    /// Exercise the actual page with synthetic data only, even if SwiftUI starts its refresh task.
    private func pageSize(_ snapshot: CodexUsageSnapshot, width: CGFloat, scheme: ColorScheme) -> CGSize {
        let store = Store(initialState: CodexUsageReducer.State(snapshot: snapshot)) {
            CodexUsageReducer()
        } withDependencies: {
            $0.codexUsageClient.fetch = { snapshot }
        }
        let page = CodexUsageView(store: store, managesScrolling: false)
            .frame(width: width)
            .environment(\.colorScheme, scheme)
        let host = NSHostingView(rootView: page)
        return host.fittingSize
    }

    @Test func proExtraCardsStackAtNarrowWidthsAndRemainVisibleAtZero() throws {
        let data = Data(#"{"plan_type":"prolite","credits":{"balance":"0"},"rate_limit":{"primary_window":{"used_percent":23,"limit_window_seconds":604800}}}"#.utf8)
        let snapshot = try CodexUsageService.decodeUsage(data, creditsData: Data(#"{"available":0}"#.utf8)).snapshot
        let cards = CodexUsagePresentation(snapshot)
        #expect(cards.primary == [.weekly(.init(remainingPercent: 77, resetAt: nil))])
        #expect(cards.extras == [.balance(.available(remaining: 0, limit: nil, unit: "credits")),
                                 .resets(.available(count: 0, expiresAt: nil))])
        let wide = pageSize(snapshot, width: 800, scheme: .dark)
        let narrow = pageSize(snapshot, width: 372, scheme: .dark)
        #expect(wide.width == 800)
        #expect(narrow.width == 372)
        #expect(narrow.height > wide.height)
        let onlyBalance = try CodexUsageService.decodeUsage(data).snapshot
        #expect(narrow.height > pageSize(onlyBalance, width: 372, scheme: .dark).height)
    }

    @Test func actualSecondLimitAddsAnotherRowButUnavailableExtrasDoNot() throws {
        let dual = Data(#"{"plan_type":"plus","rate_limit":{"primary_window":{"used_percent":15,"limit_window_seconds":18000},"secondary_window":{"used_percent":20,"limit_window_seconds":604800}}}"#.utf8)
        let single = Data(#"{"plan_type":"plus","rate_limit":{"primary_window":{"used_percent":15,"limit_window_seconds":18000}}}"#.utf8)
        let both = try CodexUsageService.decodeUsage(dual).snapshot
        let one = try CodexUsageService.decodeUsage(single).snapshot
        #expect(CodexUsagePresentation(both).extras.isEmpty)
        #expect(pageSize(both, width: 800, scheme: .light).height > pageSize(one, width: 800, scheme: .light).height)
    }
}
#endif
