import CryptoKit
import Foundation
import Testing
@testable import AppFeature

struct LocalUpdatePolicyTests {
    private var info: [String: Any] {
        ["OnlySwitchLocalMode": true, "CFBundleIdentifier": "local.OnlySwitch",
         "SUFeedURL": "https://github.com/hoogrey/OnlySwitch/releases/latest/download/appcast.xml",
         "SUPublicEDKey": "vlMvboLb/Y/tk2A2sjDd2iHrJsbAqa8yJ3a2sGsgrLI=",
         "SURequireSignedFeed": true, "SUVerifyUpdateBeforeExtraction": true,
         "SUSignedFeedFailureExpirationInterval": 0, "SUEnableAutomaticChecks": false,
         "SUAllowsAutomaticUpdates": false, "SUAutomaticallyUpdate": false]
    }

    @Test func channelIsolation() {
        #expect(LocalUpdatePolicy.route(info) == .signed)
        #expect(LocalUpdatePolicy.route(["SUFeedURL": "upstream"]) == .official)
        for key in info.keys {
            var broken = info
            broken.removeValue(forKey: key)
            #expect(LocalUpdatePolicy.route(broken) == .invalid)
        }
        var mixed = info
        mixed["SUFeedURL"] = "https://jacklandrin.github.io/appcast.xml"
        #expect(LocalUpdatePolicy.route(mixed) == .invalid)
        mixed = info
        mixed["SUPublicEDKey"] = "hql7fAvuY+aT7OQzq73IMe0gK0QTwiTm2ftPlhq212s="
        #expect(LocalUpdatePolicy.route(mixed) == .invalid)
        mixed = info
        mixed["OnlySwitchLocalAdHoc"] = true
        #expect(LocalUpdatePolicy.route(mixed) == .invalid)
        #expect(LocalUpdatePolicy.route(mixed.filter { !$0.key.hasPrefix("SU") }) == .manual)
    }

    @Test(arguments: ["342", "341", "0343", "343.1", "-343", "343a", "9999999999999999999999999"])
    func rejectsInvalidOrOlderBuilds(_ build: String) {
        #expect(!LocalUpdatePolicy.isUpgrade(build, from: "342"))
        #expect(LocalUpdatePolicy.isUpgrade("1000", from: "999"))
    }

    @Test func stableAssetsOnly() {
        let asset = "https://github.com/hoogrey/OnlySwitch/releases/download/v3.11.0/OnlySwitchLocal-3.11.0.zip"
        #expect(LocalUpdatePolicy.accepts(asset, version: "3.11.0"))
        for url in [asset + "?redirect", asset + ".pkg", asset.replacingOccurrences(of: "hoogrey", with: "jacklandrin"),
                    asset.replacingOccurrences(of: "3.11.0", with: "3.11.0-beta"), asset.replacingOccurrences(of: "https", with: "http")] {
            #expect(!LocalUpdatePolicy.accepts(url, version: "3.11.0"))
        }
        #expect(!LocalUpdatePolicy.accepts(asset, version: "3.11.1"))
        #expect(!LocalUpdatePolicy.accepts(asset.replacingOccurrences(of: "3.11.0", with: "3.11.0-beta"), version: "3.11.0-beta"))
    }

    @Test func signatureAndLengthMustMatch() throws {
        let key = Curve25519.Signing.PrivateKey()
        let data = Data("fixture".utf8)
        let archive = LocalUpdateArchive(url: URL(string: "https://example.invalid/app.zip")!,
            size: UInt64(data.count), signature: try key.signature(for: data))
        let publicKey = key.publicKey.rawRepresentation
        #expect(archive.verifies(data, publicKey: publicKey))
        #expect(!archive.verifies(Data("Fixture".utf8), publicKey: publicKey))
        #expect(!archive.verifies(data.dropLast(), publicKey: publicKey))
        #expect(!archive.verifies(data, publicKey: Curve25519.Signing.PrivateKey().publicKey.rawRepresentation))
    }
}
