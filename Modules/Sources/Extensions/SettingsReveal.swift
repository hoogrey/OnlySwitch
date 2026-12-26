#if os(macOS)
import SwiftUI

/// A short-lived request shared by Settings pages. Only static localization keys cross the module boundary.
public struct SettingsReveal: Equatable, Sendable, Identifiable {
    public let id = UUID()
    public let key: String

    fileprivate let onFinish: @MainActor @Sendable (SettingsReveal) -> Void

    public init(key: String, onFinish: @escaping @MainActor @Sendable (SettingsReveal) -> Void = { _ in }) {
        self.key = key
        self.onFinish = onFinish
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

public extension EnvironmentValues {
    @Entry var settingsReveal: SettingsReveal?
}

public extension View {
    @ViewBuilder func settingsTarget(_ key: String, enabled: Bool = true) -> some View {
        if enabled { modifier(SettingsTarget(key: key)).id(key) } else { self }
    }

    /// Place outside the page's Form or ScrollView, so lazy rows can be brought into view before appearing.
    func settingsScrollContainer() -> some View {
        modifier(SettingsScrollContainer())
    }
}

private struct SettingsScrollContainer: ViewModifier {
    @Environment(\.settingsReveal) private var request
    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .environment(\.settingsScrollProxy, proxy)
                .task(id: request) {
                    guard let request else { return }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    proxy.scrollTo(request.key, anchor: .center)
                }
        }
    }
}

private extension EnvironmentValues {
    @Entry var settingsScrollProxy: ScrollViewProxy?
}

private struct SettingsTarget: ViewModifier {
    let key: String
    @Environment(\.settingsReveal) private var request
    @Environment(\.settingsScrollProxy) private var scroll
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var focused: Bool
    @State private var highlighted = false

    func body(content: Content) -> some View {
        content
            .accessibilityFocused($focused)
            .overlay {
                if highlighted {
                    RoundedRectangle(cornerRadius: 7)
                        .inset(by: -3)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .background(Color.accentColor.opacity(0.09), in: .rect(cornerRadius: 7))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .task(id: request) {
                highlighted = false
                guard let request, request.key == key else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                // Views such as the device list and permission cards may appear after a refresh.
                scroll?.scrollTo(key, anchor: .center)
                highlighted = true
                focused = true
                AccessibilityNotification.Announcement(key.localized()).post()
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { highlighted = false }
                request.onFinish(request)
            }
    }
}
#endif
