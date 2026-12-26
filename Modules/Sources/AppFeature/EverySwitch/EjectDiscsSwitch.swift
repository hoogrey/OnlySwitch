//
//  EjectDiscsSwitch.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/11/24.
//

import Foundation
import Switches
import ComposableArchitecture
import Extensions

final class EjectDiscsSWitch: SwitchProvider, @unchecked Sendable {
    var type: SwitchType = .ejectDiscs
    
    var delegate: SwitchDelegate?

    @MainActor
    func currentStatus() async -> Bool {
        return true
    }

    @MainActor
    func currentInfo() async -> String {
        return ""
    }

    @MainActor
    func operateSwitch(isOn: Bool) async throws {
        if isOn {
            @Dependency(\.ejectDisk) var client
            let results = try await client.eject()
            guard !results.isEmpty else { throw EjectDisksError(message: "No eligible disks".localized()) }
            let failures = results.filter { $0.failure != nil }
            if !failures.isEmpty {
                throw EjectDisksError(message: failures.map {
                    "\($0.displayName): \(($0.failure ?? "").localized())"
                }.joined(separator: "\n"))
            }
        }
    }
    
    func isVisible() -> Bool {
        return true
    }
    
    
}

private struct EjectDisksError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
