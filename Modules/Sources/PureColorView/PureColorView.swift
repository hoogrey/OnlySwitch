//
//  PureColorView.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/5/21.
//

import SwiftUI

public struct PureColorView: View {
    @StateObject private var vm: PureColorVM
    private let onDismiss: @MainActor () -> Void

    public init(onDismiss: @escaping @MainActor () -> Void = {}, exitScreenTestMode: @escaping @MainActor () -> Void = {}) {
        self.onDismiss = onDismiss
        _vm = StateObject(wrappedValue: PureColorVM(exitScreenTestMode: exitScreenTestMode))
    }

    public var body: some View {
        ZStack {
            PureColorGuideLayer(vm: vm)
            PureColorOverlay(vm: vm)
        }
            .background(vm.currentColor)
            .task {
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
                vm.hideIfIdle()
            }
            .onDisappear(perform: onDismiss)
            .ignoresSafeArea()
    }
}

#Preview {
    PureColorView()
}
