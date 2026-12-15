// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
#include <stdint.h>

FOUNDATION_EXPORT void DY778InstallAudioPlaybackScope(void);

FOUNDATION_EXPORT uint64_t DY778AudioPlaybackScopeToken(void);

FOUNDATION_EXPORT BOOL DY778AudioPlaybackAllowsRegistration(void);
FOUNDATION_EXPORT void DY778AudioPlaybackScopeInvalidate(void);
FOUNDATION_EXPORT NSString *DY778AudioPlaybackScopeStatus(void);

FOUNDATION_EXPORT id DY778AudioMixCandidate(void);
FOUNDATION_EXPORT void DY778ObserveMixPlayerExit(void (^handler)(id));
FOUNDATION_EXPORT void DY778InstallBackgroundMix(void);
