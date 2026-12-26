//
//  CustomizeView.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2021/12/16.
//

import SwiftUI
import Extensions
import AlertToast
import KeyboardShortcuts
import Switches
import Utilities

struct CustomizeView: View {
    @ObservedObject var customizeVM = CustomizeVM.shared
    @ObservedObject var langManager = LanguageManager.sharedManager
    @State private var searchText = ""
    @Environment(\.settingsReveal) private var reveal

    var body: some View {
        let currentLanguage = langManager.currentLang
        let sections = customizeVM.sections(
            matching: searchText,
            currentLanguage: currentLanguage
        )

        VStack(alignment: .leading) {
            Text("To add or remove any switches on list".localized())
                .padding(10)
            SettingsSearchField(prompt: "Search Built-In Switches".localized(), text: $searchText)
                .padding(.horizontal)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if sections.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.title2)
                                .accessibilityHidden(true)
                            Text("No Built-In Switches Found".localized())
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("No Built-In Switches Found".localized()))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                    } else {
                        ForEach(sections, id: \.section.id) { section in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(section.section.titleKey.localized())
                                    .font(.headline)
                                    .foregroundStyle(.secondary)
                                    .accessibilityAddTraits(.isHeader)
                                    .padding(.horizontal)

                                ForEach(section.items, id: \.type) { item in
                                    CustomizeRowView(
                                        item: item,
                                        currentLang: currentLanguage
                                    )
                                }
                            }
                            .accessibilityElement(children: .contain)
                        }
                    }
                    if searchText.isEmpty {
                        EjectDiskSettingsView()
                            .settingsTarget("Eject Disk Settings")
                            .padding(.horizontal)
                    }
                }
                .padding(.vertical, 8)
            }
            .settingsScrollContainer()
            .onChange(of: reveal, initial: true) { _, request in
                if request?.key == "Eject Disk Settings" { searchText = "" }
            }
            Divider()
                .padding(.bottom, 10)
        }
        .environment(\.locale, Locale(identifier: currentLanguage))
        .toast(isPresenting: $customizeVM.showErrorToast) {
            AlertToast(displayMode: .alert,
                       type: .error(.red),
                       title: customizeVM.errorInfo.localized())
        }
    }
}

private struct CustomizeRowView: View {
    @ObservedObject var item: CustomizeItem
    @ObservedObject private var preferencesvm = PreferencesObserver.shared
    let currentLang: String

    var body: some View {
        let localizedTitle = item.barInfo.title.localized()

        HStack {
            Toggle(localizedTitle, isOn: $item.toggle)
                .labelsHidden()
                .accessibilityLabel(Text(localizedTitle))
            if let iconImage = item.iconImage {
                Image(nsImage: iconImage)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 25, height: 25)
                    .accessibilityHidden(true)
            }
            Text(localizedTitle)
                .frame(width: 170, alignment: .leading)
                .padding(.trailing, 10)
                .accessibilityHidden(true)
            KeyboardShortcuts.Recorder(for: item.keyboardShortcutName)
                .environment(\.locale, Locale(identifier: currentLang))
                .accessibilityLabel(Text("\(localizedTitle), \("Shortcuts".localized())"))
            extraSettingsButton
                .padding(.leading, 10)

            Spacer()
        }
        .padding(.leading)
    }

    @ViewBuilder
    private var extraSettingsButton: some View {
        if item.type == .hideMenubarIcons {
            Button {
                // Preferences is a class, so changing its property doesn't fire @Published.
                preferencesvm.objectWillChange.send()
                preferencesvm.preferences.menubarCollaspable.toggle()
            } label: {
                Text(extraSettingsActionTitle)
            }
            .accessibilityLabel(Text(extraSettingsAccessibilityLabel))
        } else if let playerType {
            Button {
                preferencesvm.objectWillChange.send()
                preferencesvm.togglePlayerAvailability(playerType)
            } label: {
                Text(extraSettingsActionTitle)
            }
            .accessibilityLabel(Text(extraSettingsAccessibilityLabel))
        }
    }

    private var playerType: PlayerType? {
        switch item.type {
        case .radioStation: .Radio
        case .backNoises: .BackNoises
        default: nil
        }
    }

    private var extraSettingsActionTitle: String {
        let isEnabled = playerType.map(preferencesvm.isPlayerEnabled)
            ?? preferencesvm.preferences.menubarCollaspable
        return (isEnabled ? "Disable" : "Enable").localized()
    }

    private var extraSettingsAccessibilityLabel: String {
        "\(extraSettingsActionTitle) \(item.barInfo.title.localized())"
    }
}

#if DEBUG
struct CustomizeView_Previews: PreviewProvider {
    static var previews: some View {
        CustomizeView()
    }
}
#endif
