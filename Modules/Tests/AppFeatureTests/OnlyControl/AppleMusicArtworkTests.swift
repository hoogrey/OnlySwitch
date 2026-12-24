import Foundation
import OnlySwitchObjC
import Testing

struct AppleMusicArtworkTests {
    private final class Track: NSObject {
        @objc let artworks: Any?
        init(_ artworks: Any?) { self.artworks = artworks }
    }

    private final class Artworks: NSObject {
        @objc let firstObject: Any?
        init(_ firstObject: Any?) { self.firstObject = firstObject }
    }

    private final class Artwork: NSObject {
        @objc let rawData: Any?
        init(_ rawData: Any?) { self.rawData = rawData }
    }

    private func track(data: Any?) -> Track {
        Track(Artworks(Artwork(data)))
    }

    @Test func missingTrackOrEmptyValuesHaveNoArtwork() {
        #expect(OnlySwitchAppleMusicArtworkData(nil) == nil)
        #expect(OnlySwitchAppleMusicArtworkData(Track(nil)) == nil)
        #expect(OnlySwitchAppleMusicArtworkData(Track(Artworks(nil))) == nil)
        #expect(OnlySwitchAppleMusicArtworkData(track(data: nil)) == nil)
        #expect(OnlySwitchAppleMusicArtworkData(track(data: NSData())) == nil)
    }

    @Test func missingSelectorsAtEachStepHaveNoArtwork() {
        #expect(OnlySwitchAppleMusicArtworkData(NSObject()) == nil)
        #expect(OnlySwitchAppleMusicArtworkData(Track(NSObject())) == nil)
        #expect(OnlySwitchAppleMusicArtworkData(Track(Artworks(NSObject()))) == nil)
    }

    @Test func unexpectedObjectsHaveNoArtwork() {
        let unexpected: [NSObject] = [NSNull(), NSAppleEventDescriptor.null(), NSString(string: "invalid")]
        for value in unexpected {
            #expect(OnlySwitchAppleMusicArtworkData(value) == nil)
            #expect(OnlySwitchAppleMusicArtworkData(Track(value)) == nil)
            #expect(OnlySwitchAppleMusicArtworkData(Track(Artworks(value))) == nil)
            #expect(OnlySwitchAppleMusicArtworkData(track(data: value)) == nil)
        }
    }

    @Test func returnsArtworkData() {
        let expected = Data([0xff, 0xd8, 0x42, 0xff, 0xd9])
        #expect(OnlySwitchAppleMusicArtworkData(track(data: expected as NSData)) == expected)
    }

    @Test func mutableArtworkDataIsCopied() throws {
        let expected = Data([0x01, 0x02, 0x03])
        let source = NSMutableData(data: expected)
        let result = try #require(OnlySwitchAppleMusicArtworkData(track(data: source)))
        source.mutableBytes.storeBytes(of: UInt8(0xff), as: UInt8.self)
        #expect(result == expected)
        #expect(result != source as Data)
    }
}
