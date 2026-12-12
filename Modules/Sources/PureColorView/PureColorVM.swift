//
//  PureColorVM.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/5/22.
//

import SwiftUI

@MainActor
class PureColorVM:ObservableObject {
    private let exitScreenTestModeAction: @MainActor () -> Void
    
    private var colorList:[Color] = [.black, .white, .red, .green, .blue]
    private var colorIndex:Int = 0
    @Published var currentColor: Color = .black
    @Published var tipAlpha = 1.0
    
    init(exitScreenTestMode: @escaping @MainActor () -> Void = {}) {
        self.exitScreenTestModeAction = exitScreenTestMode
    }
    
    enum HoverRegion: Hashable { case close, guide, keyboard }
    private var hovering: Set<HoverRegion> = []


    func setHover(_ region: HoverRegion, active: Bool) {
        if active { hovering.insert(region) } else { hovering.remove(region) }
        withAnimation { tipAlpha = hovering.isEmpty ? 0 : 1 }
    }

    func hideIfIdle() {
        guard hovering.isEmpty else { return }
        withAnimation { tipAlpha = 0 }
    }

    func pressLeftButton() {
        if colorIndex > 0 {
            colorIndex -= 1
        } else {
            colorIndex = colorList.count - 1
        }
        withAnimation{
            currentColor = colorList[colorIndex]
        }
    }
    
    func pressRightButton() {
        if colorIndex < colorList.count - 1 {
            colorIndex += 1
        } else {
            colorIndex = 0
        }
        withAnimation{
            currentColor = colorList[colorIndex]
        }
    }
    
    func exitScreenTestMode() {
        exitScreenTestModeAction()
    }
}
