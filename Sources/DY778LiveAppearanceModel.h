// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString *const DY778LiveAppearancePreferencesKey;
FOUNDATION_EXPORT NSString *const DY778LiveAppearanceAlignmentKey;
FOUNDATION_EXPORT NSString *const DY778LiveAppearanceOrderKey;
FOUNDATION_EXPORT NSString *const DY778LiveAppearanceScaleKey;
FOUNDATION_EXPORT const double DY778LiveAppearanceMinimumScale;
FOUNDATION_EXPORT const double DY778LiveAppearanceMaximumScale;

typedef NS_ENUM(NSInteger, DY778LiveAppearanceAlignment) {
    DY778LiveAppearanceAlignmentLeft,
    DY778LiveAppearanceAlignmentCenter,
    DY778LiveAppearanceAlignmentRight
};
typedef NS_ENUM(NSInteger, DY778LiveAppearanceOrder) {
    DY778LiveAppearanceViewersFirst,
    DY778LiveAppearanceDurationFirst
};
typedef struct {
    DY778LiveAppearanceAlignment alignment;
    DY778LiveAppearanceOrder order;
    double scale;
} DY778LiveAppearance;
typedef struct { double width, height; } DY778LiveAppearanceSize;
typedef struct { double x, y, width, height; } DY778LiveAppearanceRect;
typedef struct {
    BOOL fits, showsViewers, showsDuration;
    DY778LiveAppearanceSize size;
    DY778LiveAppearanceRect viewers, duration;
} DY778LiveAppearanceLayout;

FOUNDATION_EXPORT DY778LiveAppearance DY778LiveAppearanceDefault(void);
FOUNDATION_EXPORT double DY778LiveAppearanceClampScale(double scale);
FOUNDATION_EXPORT DY778LiveAppearance DY778LiveAppearanceNormalize(DY778LiveAppearance appearance);
FOUNDATION_EXPORT DY778LiveAppearance DY778LiveAppearanceFromStoredValue(id _Nullable value);
FOUNDATION_EXPORT NSDictionary<NSString *, id> *DY778LiveAppearanceStoredValue(DY778LiveAppearance appearance);
FOUNDATION_EXPORT DY778LiveAppearanceSize DY778LiveAppearanceCapsuleSize(double measuredTextWidth, double scale);

FOUNDATION_EXPORT DY778LiveAppearanceLayout DY778LiveAppearanceComputeLayout(
    DY778LiveAppearance appearance, DY778LiveAppearanceSize viewers, DY778LiveAppearanceSize duration,
    BOOL showsViewers, BOOL showsDuration, DY778LiveAppearanceSize available);

@interface DY778LiveAppearanceDraft : NSObject {
    DY778LiveAppearance _appearance;
    BOOL _finished;
}
@property(nonatomic) DY778LiveAppearance appearance;
@property(nonatomic, readonly, getter=isFinished) BOOL finished;
- (instancetype)initWithStoredValue:(id _Nullable)value;
- (nullable NSDictionary<NSString *, id> *)commit;
- (void)cancel;
@end

NS_ASSUME_NONNULL_END
