//
//  SettingsSearch.swift
//  OnlySwitch
//

import Foundation

struct SettingsSearchResult: Identifiable, Equatable, Sendable {
    let item: SettingsItem
    /// Keys from `searchKeywordKeys` that matched the query, without duplicate display texts.
    let matchedKeys: [String]

    var id: SettingsItem { item }
}

/// Filters the Settings sidebar. Pure logic, so localization is injected.
enum SettingsSearch {
    typealias Localize = (_ key: String) -> String

    /// Pages whose title matches come first, then pages matching only by a setting name.
    /// Every term of the query has to appear in the same text.
    static func results(
        items: [SettingsItem],
        query: String,
        locale: Locale,
        availability: SettingsSearchAvailability = .init(),
        localize: Localize,
        localizeEnglish: Localize
    ) -> [SettingsSearchResult] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else {
            return items.map { SettingsSearchResult(item: $0, matchedKeys: []) }
        }

        // English texts are compared with English casing rules, whatever the app language is.
        let englishLocale = Locale(identifier: "en")
        func matches(_ text: String, _ locale: Locale) -> Bool {
            terms.allSatisfy { text.containsSearchTerm($0, locale: locale) }
        }

        var titleMatches: [SettingsSearchResult] = []
        var keywordMatches: [SettingsSearchResult] = []
        for item in items {
            var seenTexts: Set<String> = []
            let matchedKeys = item.searchKeywordKeys.filter { key in
                guard availability.includes(key, on: item) else { return false }
                // A localized device label omits the product name (e.g. “Devices”).
                func matchesOption(_ text: String, _ locale: Locale) -> Bool {
                    if matches(text, locale) { return true }
                    guard item == .Tailscale, !matches("Tailscale", englishLocale) else { return false }
                    return matches("Tailscale" + text, locale)
                }
                return (matchesOption(localize(key), locale) || matchesOption(localizeEnglish(key), englishLocale))
                    && seenTexts.insert(displayText(for: key, localize: localize)).inserted
            }
            let titleKey = item.titleLocalizationKey
            let isTitleMatch = matches(localize(titleKey), locale)
                || [localizeEnglish(titleKey), titleKey, item.rawValue].contains { matches($0, englishLocale) }

            if isTitleMatch {
                titleMatches.append(SettingsSearchResult(item: item, matchedKeys: matchedKeys))
            } else if !matchedKeys.isEmpty {
                keywordMatches.append(SettingsSearchResult(item: item, matchedKeys: matchedKeys))
            }
        }
        return titleMatches + keywordMatches
    }

    /// A setting name as shown in a result row: form labels lose their trailing colon.
    static func displayText(for key: String, localize: Localize) -> String {
        var text = localize(key).trimmingCharacters(in: .whitespaces)
        while text.hasSuffix(":") || text.hasSuffix("：") {
            text = String(text.dropLast()).trimmingCharacters(in: .whitespaces)
        }
        return text
    }
}
