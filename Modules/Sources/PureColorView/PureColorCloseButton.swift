//
//  PureColorCloseButton.swift
//  OnlySwitch
//
//  Created by OpenAI on 2026/7/5.
//

import SwiftUI
import Extensions

struct PureColorCloseButton: View {
    @ObservedObject var vm: PureColorVM

    var body: some View {
        Button(action: vm.exitScreenTestMode) {
            Image(systemName: "xmark.circle")
                .font(.largeTitle)
                .foregroundColor(vm.currentColor == .white ? .black : .white)
                .opacity(vm.tipAlpha)
                .padding(20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .accessibilityLabel("Cancel".localized())
        .shadow(radius: 3)
        .onHover(perform: updateHover)
    }

    private func updateHover(_ hover: Bool) {
        vm.setHover(.close, active: hover)
    }
}
