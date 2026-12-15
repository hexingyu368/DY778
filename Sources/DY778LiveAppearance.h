// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
#import "DY778LiveAppearanceModel.h"

@class DY778LiveCapsule;
NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT DY778LiveAppearance DY778CurrentLiveAppearance(void);

FOUNDATION_EXPORT DY778LiveAppearanceLayout DY778MeasureLiveCapsules(
    DY778LiveAppearance appearance, DY778LiveCapsule * _Nullable viewers,
    DY778LiveCapsule * _Nullable duration, CGSize availableSize);
FOUNDATION_EXPORT void DY778ApplyLiveCapsuleLayout(
    DY778LiveAppearanceLayout layout, DY778LiveCapsule * _Nullable viewers, DY778LiveCapsule * _Nullable duration);

FOUNDATION_EXPORT UIViewController *DY778LiveAppearanceController(void);

FOUNDATION_EXPORT void DY778PresentLiveAppearanceEditor(UIViewController * _Nullable source);

NS_ASSUME_NONNULL_END
