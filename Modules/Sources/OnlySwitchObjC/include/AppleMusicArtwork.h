#pragma once
#import <Foundation/Foundation.h>

/// Returns a snapshot of Music artwork bytes, or nil if the track cannot supply them.
FOUNDATION_EXPORT NSData * _Nullable OnlySwitchAppleMusicArtworkData(id _Nullable track);
