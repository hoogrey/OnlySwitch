import CryptoKit
import Extensions
import Foundation
import Sparkle

/// The official app, personal builds and signed Local releases never share a feed.
enum LocalUpdatePolicy: Equatable {
    case official, manual, signed, invalid

    static let feed = "https://github.com/hoogrey/OnlySwitch/releases/latest/download/appcast.xml"
    static let publicKey = "vlMvboLb/Y/tk2A2sjDd2iHrJsbAqa8yJ3a2sGsgrLI="
    static let current = route(Bundle.main.infoDictionary ?? [:])

    static func route(_ info: [String: Any]) -> Self {
        let local = AppBuildConfiguration.from(infoDictionary: info).isLocal
        let localID = info["CFBundleIdentifier"] as? String == "local.OnlySwitch"
        guard local || localID else { return .official }
        guard local && localID else { return .invalid }
        if info["OnlySwitchLocalAdHoc"] as? Bool == true {
            return info.keys.contains(where: { $0.hasPrefix("SU") }) ? .invalid : .manual
        }
        guard info["SUFeedURL"] as? String == feed,
              info["SUPublicEDKey"] as? String == publicKey,
              info["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              info["SURequireSignedFeed"] as? Bool == true,
              info["SUSignedFeedFailureExpirationInterval"] as? Int == 0,
              info["SUEnableAutomaticChecks"] as? Bool == false,
              info["SUAllowsAutomaticUpdates"] as? Bool == false,
              info["SUAutomaticallyUpdate"] as? Bool == false else { return .invalid }
        return .signed
    }

    static func isUpgrade(_ build: String, from installed: String) -> Bool {
        guard let next = UInt64(build), let current = UInt64(installed),
              String(next) == build, String(current) == installed else { return false }
        return next > current
    }

    static func accepts(_ url: String, version: String) -> Bool {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ UInt64($0).map(String.init) == String($0) }) else { return false }
        return url == "https://github.com/hoogrey/OnlySwitch/releases/download/v\(version)/OnlySwitchLocal-\(version).zip"
    }
}

struct LocalUpdateArchive: Equatable, Sendable {
    let url: URL
    let size: UInt64
    let signature: Data

    func verifies(_ data: Data, publicKey: Data) -> Bool {
        guard data.count == size, let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
        else { return false }
        return key.isValidSignature(signature, for: data)
    }

    static func validated(_ item: SUAppcastItem, installed: String) -> Self? {
        guard item.signingValidationStatus == .succeeded, item.channel == nil,
              item.installationType == "application", !item.isDeltaUpdate,
              LocalUpdatePolicy.isUpgrade(item.versionString, from: installed),
              let url = item.fileURL, LocalUpdatePolicy.accepts(url.absoluteString, version: item.displayVersionString),
              item.contentLength > 0, item.contentLength <= 512 * 1024 * 1024,
              let enclosure = item.propertiesDictionary["enclosure"] as? [String: Any],
              let base64 = enclosure["sparkle:edSignature"] as? String,
              let signature = Data(base64Encoded: base64), signature.count == 64 else { return nil }
        return Self(url: url, size: item.contentLength, signature: signature)
    }
}
