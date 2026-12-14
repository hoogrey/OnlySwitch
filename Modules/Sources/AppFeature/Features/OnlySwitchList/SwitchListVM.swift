//
//  SwitchVM.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2021/11/29.
//

import Combine
import SwiftUI
import Switches
import OSLog
import Extensions

@MainActor
class SwitchListVM: ObservableObject, CurrentScreen {

    @Published private var model = SwitchListModel()

    @Published private(set) var isPopoverVisible = false {
        didSet {
            if !isPopoverVisible { cancelListRefreshes() }
        }
    }

    private func cancelListRefreshes() {
        for option in switchList { option.cancelListRefresh() }
    }

    // The app-wide showPopover notification also fires for the separate Only Control window.
    static func visibility(of popover: NSPopover, center: NotificationCenter = .default) -> some Publisher<Bool, Never> {
        center.publisher(for: NSPopover.willShowNotification, object: popover)
            .map { _ in true }
            .merge(with: center.publisher(for: NSPopover.didCloseNotification, object: popover).map { _ in false })
            .removeDuplicates()
    }

    func observeVisibility(of popover: NSPopover) {
        Self.visibility(of: popover).assign(to: &$isPopoverVisible)
    }

    var switchList: [SwitchBarVM] {
        return model.switchList
    }

    var shortcutsList: [ShortcutsBarVM] {
        return model.shortcutsList
    }

    var evolutionList: [EvolutionBarVM] {
        return model.evolutionItemList
    }

    var maxHeight: CGFloat {
        return model.maxHeight
    }

    var allItemList: [BarProvider] {
        return model.allItemList
    }

    var uncategoryItemList: [SwitchBarVM] {
        return model.uncategoryItemList
    }

    var audioItemList: [SwitchBarVM] {
        return model.audioItemList
    }

    var cleanupItemList: [SwitchBarVM] {
        return model.cleanupItemList
    }

    var toolItemList: [SwitchBarVM] {
        return model.toolItemList
    }

    var sortMode: Bool {
        return model.sortMode
    }

    var soundWaveEffectDisplay: Bool {
        return Preferences.shared.soundWaveEffectDisplay
    }

    var currentAppearance: String {
        return Preferences.shared.currentAppearance
    }

    var showAds: Bool {
        return Preferences.shared.showAds
    }

    var isFocusable: Bool {
        get {
            model.isFocusable
        }
        set {
            model.isFocusable = newValue
        }
    }

    init() {
        refreshMaxHeight()
        SettingsWindow.shared.receiveSettingWindowOperation()
    }

    deinit{
        Logger.ui.debug("switch list vm deinit")
    }

    private func refreshList() {
        cancelListRefreshes()
        self.refreshMaxHeight()
        var next = model
        next.sortMode = false
        next.switchList = SwitchManager.shared.barVMList
        next.shortcutsList = SwitchManager.shared.shortcutsBarVMList()
        next.evolutionItemList = SwitchManager.shared.activeEvolutionList()
        model = next
    }

    @MainActor
    private func refreshSwitchStatus() async {
        for option in switchList {
            option.refreshStatus()
        }
        
        for option in evolutionList {
            guard !Task.isCancelled else { return }
            await option.refresh()
        }
    }

    func toggleSortMode() {
        self.model.sortMode.toggle()
    }

    func moveItem(from source: IndexSet, to destination: Int) {
        self.model.allItemList.move(fromOffsets: source, toOffset: destination)
    }

    @MainActor
    func refreshData() async {
        guard isPopoverVisible, !Task.isCancelled else { return }
        refreshList()
        await refreshSwitchStatus()
        guard !Task.isCancelled else { return }
        let visibleSwitches = switchList.filter { !$0.isHidden }
        var next = model
        next.allItemList = visibleSwitches + shortcutsList + evolutionList
        //for sorting
        let orderDic = UserDefaults.standard.dictionary(forKey: UserDefaults.Key.orderWeight) as? [String:Int] ?? [String:Int]()
        for item in next.allItemList {
            let type:String
            if item is SwitchBarVM {
                type = "switch-"
            } else if item is ShortcutsBarVM {
                type = "shortcuts-"
            } else {
                type = "evolution-"
            }
            let key = type + item.barName
            let weight = orderDic[key] ?? 10000
            item.weight = weight
        }
        //for two columns
        next.allItemList.sort { $0.weight < $1.weight }
        next.uncategoryItemList = visibleSwitches.filter { $0.category == .none }
        next.audioItemList = visibleSwitches.filter { $0.category == .audio }
        next.cleanupItemList = visibleSwitches.filter { $0.category == .cleanup }
        next.toolItemList = visibleSwitches.filter { $0.category == .tool }
        model = next
    }

    func refreshSingleSwitchStatus(type: SwitchType) {
        if let aSwitch = switchList.first(where: {$0.switchType == type}) {
            aSwitch.refreshStatus()
        }
    }

    /// calculate list max height
    func refreshMaxHeight() {
        guard let screen = getScreenWithMouse() else {return}
        let menuBarHeight = NSApplication.shared.mainMenu?.menuBarHeight ?? 0
        let height = screen.frame.height - menuBarHeight - 20
        guard model.maxHeight != height else { return }
        model.maxHeight = height
        Logger.ui.debug("max height: \(self.model.maxHeight)")
    }


    /// save the result of sorting
    func saveOrder() {
        var orderDic = [String: Int]()
        for (index, item) in allItemList.enumerated() {
            item.weight = index
            let type: String
            if item is SwitchBarVM {
                type = "switch-"
            } else if item is ShortcutsBarVM {
                type = "shortcuts-"
            } else {
                type = "evolution-"
            }
            let key = type + item.barName
            orderDic[key] = index
        }
        UserDefaults.standard.set(orderDic, forKey: UserDefaults.Key.orderWeight)
        UserDefaults.standard.synchronize()
    }

    func showSettingsWindow() {
        SettingsWindow.shared.show()
    }
}

