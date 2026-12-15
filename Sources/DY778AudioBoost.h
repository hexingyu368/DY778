// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
#import "DY778AudioPCM.h"

FOUNDATION_EXPORT void DY778InstallAudioBoost(void);
FOUNDATION_EXPORT void DY778InstallAudioBoostEarlyHooks(void);
FOUNDATION_EXPORT void DY778InstallAudioBoostHooks(void);
FOUNDATION_EXPORT NSString *DY778AudioBoostStatus(void);

typedef struct DY778AudioBoostPlaybackContext DY778AudioBoostPlaybackContext;

FOUNDATION_EXPORT DY778AudioBoostPlaybackContext *DY778AudioBoostCreatePlaybackContext(void);

FOUNDATION_EXPORT BOOL DY778AudioBoostSetPlaybackActive(DY778AudioBoostPlaybackContext *context, BOOL consumerPlayback);
FOUNDATION_EXPORT void DY778AudioBoostDestroyPlaybackContext(DY778AudioBoostPlaybackContext *context);

FOUNDATION_EXPORT BOOL DY778AudioBoostProcessPlaybackPCM(DY778AudioBoostPlaybackContext *context,
    uint64_t format, DY778PCMBuffer *buffers, unsigned count, unsigned frames);
