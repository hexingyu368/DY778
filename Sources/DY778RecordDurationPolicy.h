// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778_RECORD_DURATION_POLICY_H
#define DY778_RECORD_DURATION_POLICY_H
#include <stdbool.h>
#include <math.h>
#define DY778_RECORD_MAX_SECONDS 99999.0
static inline bool DY778RecordDurationEligible(bool enabled,bool knownVideo,bool photo,
    bool special,bool importedAsset,bool nativeFixed,double original) {
    return enabled && knownVideo && !photo && !special && !importedAsset && !nativeFixed &&
        isfinite(original) && original>0 && original<DY778_RECORD_MAX_SECONDS;
}
#endif
