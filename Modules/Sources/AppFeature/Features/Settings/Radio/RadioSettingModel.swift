//
//  RadioSettingModel.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2022/6/8.
//

import Foundation

///for export/import
struct RadioItem:Codable {
    let name:String
    let url:String
    var backupURLs: [String] = []
    init(name: String, url: String, backupURLs: [String] = []) {
        self.name = name
        self.url = url
        self.backupURLs = backupURLs
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        url = try container.decode(String.self, forKey: .url)
        backupURLs = try container.decodeIfPresent([String].self, forKey: .backupURLs) ?? []
    }

    enum CodingKeys:String, CodingKey {
        case name
        case url
        case backupURLs
    }
}
