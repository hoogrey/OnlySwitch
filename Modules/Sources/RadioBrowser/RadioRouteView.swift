import ComposableArchitecture
import Extensions
import SwiftUI

struct RadioRouteView: View {
    @Bindable var store: StoreOf<RadioRouteFeature>
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(RadioStrings.text("Radio Routes"), systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.headline).settingsTarget("Radio Routes")
                Spacer()
                Text(store.favorite.name).font(.subheadline).privacySensitive().lineLimit(2)
            }
            Text(RadioStrings.text("Radio Route Test Explanation"))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            GroupBox {
                ViewThatFits(in: .vertical) {
                    routeRows.fixedSize(horizontal: false, vertical: true)
                    ScrollView { routeRows }
                }
                .frame(maxHeight: 210)
                .padding(6)
            }
            .settingsTarget("Radio Route Select")
            if !store.isCurrent {
                Text(RadioStrings.text("Radio Route Select Current Only")).font(.caption).foregroundStyle(.secondary)
            }
            Label(RadioStrings.text("Radio Route History"), systemImage: "clock.arrow.circlepath")
                .font(.subheadline.weight(.semibold)).settingsTarget("Radio Route History")
            if store.isCurrent && !store.playback.routeHistory.isEmpty {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(store.playback.routeHistory.reversed()) { entry in
                            HStack {
                                Text(entry.date, style: .time).monospacedDigit().foregroundStyle(.secondary)
                                Text(routeName(entry.routeIndex))
                                Spacer()
                                Text(RadioStrings.text(entry.manual ? "Radio Route Manual" : "Radio Route Automatic"))
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }.font(.callout)
                }
                .frame(height: min(110, CGFloat(store.playback.routeHistory.count) * 24))
            } else {
                Text("No history available".localized()).font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button(RadioStrings.text(store.testing ? "Radio Cancel" : "Radio Route Test")) {
                    store.send(store.testing ? .cancelTapped : .testTapped)
                }.settingsTarget("Radio Route Test")
                if store.testing { ProgressView().controlSize(.small) }
                Spacer()
                Button(RadioStrings.text("Radio Route Close")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(minWidth: 360, idealWidth: 470, maxWidth: 540)
        .onDisappear { store.send(.disappeared) }
    }

    private var routeRows: some View {
        VStack(spacing: 9) {
            ForEach(store.addresses.indices, id: \.self) { index in
                if index != 0 { Divider() }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        routeTitle(index)
                        Spacer(minLength: 6)
                        measurement(index)
                        selection(index)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        routeTitle(index)
                        HStack { measurement(index); Spacer(); selection(index) }
                    }
                }
                .frame(minHeight: 24)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func routeTitle(_ index: Int) -> some View {
        Text(routeName(index)).fontWeight(.medium)
    }

    @ViewBuilder private func selection(_ index: Int) -> some View {
        if store.isCurrent && store.playback.routeIndex == index {
            Label(RadioStrings.text("Radio Route Current"), systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.accentColor)
                .accessibilityLabel("\(routeName(index)) · \(RadioStrings.text("Radio Route Current"))")
        } else {
            Button(RadioStrings.text("Radio Route Select")) { store.send(.selectTapped(index)) }
                .accessibilityLabel("\(RadioStrings.text("Radio Route Select")) · \(routeName(index))")
                .disabled(!store.isCurrent)
        }
    }

    @ViewBuilder private func measurement(_ index: Int) -> some View {
        if let result = store.measurements.first(where: { $0.routeIndex == index }) {
            if let ms = result.milliseconds, !result.failed {
                Text(ms.formatted(.number.precision(.fractionLength(0))) + " ms")
                    .monospacedDigit().foregroundStyle(.secondary)
            } else {
                Label(RadioStrings.text("Radio Route Test Failed"), systemImage: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func routeName(_ index: Int) -> String {
        if index == 0 { return RadioStrings.text("Radio Primary") }
        return String(format: RadioStrings.text("Radio Backup %lld"), Int64(index))
    }
}
