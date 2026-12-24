#import "AppleMusicArtwork.h"

// Music declares raw data as "any". Keep the entire scripting lookup in Objective-C
// so a malformed reply cannot reach Swift's unconditional NSData bridge.
@protocol OnlySwitchArtworkTrack <NSObject>
- (id)artworks;
@end

@protocol OnlySwitchArtworkCollection <NSObject>
- (id)firstObject;
@end

@protocol OnlySwitchArtwork <NSObject>
- (id)rawData;
@end

NSData * _Nullable OnlySwitchAppleMusicArtworkData(id _Nullable track) {
    @try {
        if (![track respondsToSelector:@selector(artworks)]) return nil;
        id collection = [(id<OnlySwitchArtworkTrack>)track artworks];
        if (![collection respondsToSelector:@selector(firstObject)]) return nil;
        id artwork = [(id<OnlySwitchArtworkCollection>)collection firstObject];
        if (![artwork respondsToSelector:@selector(rawData)]) return nil;
        id data = [(id<OnlySwitchArtwork>)artwork rawData];
        if (![data isKindOfClass:[NSData class]] || [(NSData *)data length] == 0) return nil;
        return [[NSData alloc] initWithData:(NSData *)data];
    } @catch (__unused NSException *exception) {
        return nil;
    }
}
