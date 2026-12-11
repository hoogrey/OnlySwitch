//
//  File.swift
//  SpringRadio
//
//  Created by jack on 2020/4/19.
//  Copyright © 2020 jack. All rights reserved.
//

import Foundation

final class PlayerManager: @unchecked Sendable {
    static let shared = PlayerManager()
    var player:AudioPlayer!
    
    var soundWaveEffectDisplay:Bool{
        Preferences.shared.soundWaveEffectDisplay
    }
    
    init() {
        
        self.player = MainActor.assumeIsolated { HostedAudioPlayer() }
        

    }

    @MainActor
    func applyAvailabilityChange(for type: PlayerType, enabled: Bool) {
        if !enabled {
            let item: CommonPlayerItem
            switch type {
            case .Radio:
                item = RadioStationSwitch.shared.playerItem
            case .BackNoises:
                item = BackNoisesTrackManager.shared.currentBackNoisesItem
            }
            // A noise download can have playback intent before it becomes the current item.
            if item.isPlaying || player.currentPlayerItem === item { item.isPlaying = false }
        }
        (player as? HostedAudioPlayer)?.synchronizeMediaSession()
    }
}
