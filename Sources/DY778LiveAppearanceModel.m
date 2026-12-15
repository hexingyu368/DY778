// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAppearanceModel.h"
#import <math.h>

NSString *const DY778LiveAppearancePreferencesKey = @"liveInfo.cardAppearance";
NSString *const DY778LiveAppearanceAlignmentKey = @"alignment";
NSString *const DY778LiveAppearanceOrderKey = @"order";
NSString *const DY778LiveAppearanceScaleKey = @"scale";
const double DY778LiveAppearanceMinimumScale = .75;
const double DY778LiveAppearanceMaximumScale = 1.5;

DY778LiveAppearance DY778LiveAppearanceDefault(void) {
    return (DY778LiveAppearance){DY778LiveAppearanceAlignmentCenter, DY778LiveAppearanceViewersFirst, 1};
}
double DY778LiveAppearanceClampScale(double scale) {
    return isfinite(scale) ? fmin(DY778LiveAppearanceMaximumScale, fmax(DY778LiveAppearanceMinimumScale, scale)) : 1;
}
DY778LiveAppearance DY778LiveAppearanceNormalize(DY778LiveAppearance appearance) {
    if (appearance.alignment < DY778LiveAppearanceAlignmentLeft || appearance.alignment > DY778LiveAppearanceAlignmentRight)
        appearance.alignment = DY778LiveAppearanceAlignmentCenter;
    if (appearance.order != DY778LiveAppearanceViewersFirst && appearance.order != DY778LiveAppearanceDurationFirst)
        appearance.order = DY778LiveAppearanceViewersFirst;
    appearance.scale = DY778LiveAppearanceClampScale(appearance.scale);
    return appearance;
}
DY778LiveAppearance DY778LiveAppearanceFromStoredValue(id value) {
    DY778LiveAppearance appearance = DY778LiveAppearanceDefault();
    if (![value isKindOfClass:NSDictionary.class]) return appearance;
    id alignment = [value objectForKey:DY778LiveAppearanceAlignmentKey];
    if ([alignment isKindOfClass:NSString.class]) {
        if ([alignment isEqualToString:@"left"]) appearance.alignment = DY778LiveAppearanceAlignmentLeft;
        else if ([alignment isEqualToString:@"right"]) appearance.alignment = DY778LiveAppearanceAlignmentRight;
    }
    id order = [value objectForKey:DY778LiveAppearanceOrderKey];
    if ([order isKindOfClass:NSString.class] && [order isEqualToString:@"durationFirst"])
        appearance.order = DY778LiveAppearanceDurationFirst;
    id scale = [value objectForKey:DY778LiveAppearanceScaleKey];
    if ([scale isKindOfClass:NSNumber.class]) appearance.scale = [scale doubleValue];
    return DY778LiveAppearanceNormalize(appearance);
}
NSDictionary<NSString *, id> *DY778LiveAppearanceStoredValue(DY778LiveAppearance appearance) {
    appearance = DY778LiveAppearanceNormalize(appearance);
    NSString *alignment = appearance.alignment == DY778LiveAppearanceAlignmentLeft ? @"left" :
        appearance.alignment == DY778LiveAppearanceAlignmentRight ? @"right" : @"center";
    return @{DY778LiveAppearanceAlignmentKey: alignment,
             DY778LiveAppearanceOrderKey: appearance.order == DY778LiveAppearanceDurationFirst ? @"durationFirst" : @"viewersFirst",
             DY778LiveAppearanceScaleKey: @(appearance.scale)};
}
DY778LiveAppearanceSize DY778LiveAppearanceCapsuleSize(double measuredTextWidth, double scale) {
    scale = DY778LiveAppearanceClampScale(scale);
    if (!isfinite(measuredTextWidth) || measuredTextWidth < 0) measuredTextWidth = 0;
    return (DY778LiveAppearanceSize){fmin(294 * scale, fmax(18 * scale, ceil(measuredTextWidth)) + 34 * scale), 28 * scale};
}
static BOOL DY778LiveAppearanceValidSize(DY778LiveAppearanceSize size) {
    return isfinite(size.width) && isfinite(size.height) && size.width > 0 && size.height > 0;
}
DY778LiveAppearanceLayout DY778LiveAppearanceComputeLayout(
    DY778LiveAppearance appearance, DY778LiveAppearanceSize viewers, DY778LiveAppearanceSize duration,
    BOOL showsViewers, BOOL showsDuration, DY778LiveAppearanceSize available) {
    DY778LiveAppearanceLayout empty = {0};
    if ((!showsViewers && !showsDuration) || !DY778LiveAppearanceValidSize(available) ||
        (showsViewers && !DY778LiveAppearanceValidSize(viewers)) ||
        (showsDuration && !DY778LiveAppearanceValidSize(duration))) return empty;
    appearance = DY778LiveAppearanceNormalize(appearance);

    if (available.width < 52 * appearance.scale) return empty;
    if (!showsViewers) viewers = (DY778LiveAppearanceSize){0, 0};
    if (!showsDuration) duration = (DY778LiveAppearanceSize){0, 0};
    double gap = showsViewers && showsDuration ? 6 * appearance.scale : 0;
    double height = viewers.height + duration.height + gap;
    if (!isfinite(height) || height > available.height) return empty;
    double width = fmin(available.width, fmax(viewers.width, duration.width));
    viewers.width = fmin(viewers.width, width);
    duration.width = fmin(duration.width, width);
    double alignment = appearance.alignment == DY778LiveAppearanceAlignmentLeft ? 0 :
        appearance.alignment == DY778LiveAppearanceAlignmentRight ? 1 : .5;
    DY778LiveAppearanceLayout layout = {0};
    layout.fits = YES;
    layout.showsViewers = showsViewers;
    layout.showsDuration = showsDuration;
    layout.size = (DY778LiveAppearanceSize){width, height};
    if (showsViewers) layout.viewers = (DY778LiveAppearanceRect){
        (width - viewers.width) * alignment,
        appearance.order == DY778LiveAppearanceDurationFirst && showsDuration ? duration.height + gap : 0,
        viewers.width, viewers.height};
    if (showsDuration) layout.duration = (DY778LiveAppearanceRect){
        (width - duration.width) * alignment,
        appearance.order == DY778LiveAppearanceViewersFirst && showsViewers ? viewers.height + gap : 0,
        duration.width, duration.height};
    return layout;
}

@implementation DY778LiveAppearanceDraft
- (instancetype)init { return [self initWithStoredValue:nil]; }
- (instancetype)initWithStoredValue:(id)value {
    if ((self = [super init])) _appearance = DY778LiveAppearanceFromStoredValue(value);
    return self;
}
- (DY778LiveAppearance)appearance { return _appearance; }
- (void)setAppearance:(DY778LiveAppearance)appearance {
    if (!_finished) _appearance = DY778LiveAppearanceNormalize(appearance);
}
- (BOOL)isFinished { return _finished; }
- (NSDictionary<NSString *, id> *)commit {
    if (_finished) return nil;
    _finished = YES;
    return DY778LiveAppearanceStoredValue(_appearance);
}
- (void)cancel { _finished = YES; }
@end
