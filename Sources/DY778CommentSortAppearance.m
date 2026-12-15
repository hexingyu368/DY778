// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778CommentSortAppearance.h"
#import "DY778Core.h"
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>

static UIImage *DYCSCustomIcons[2];
static BOOL DYCSIconsLoaded[2];
static NSUInteger DYCSAppearanceRevision;
static char DYCSAppearanceKey;
void DY778CommentSortInvalidateAppearance(void) {
    for (NSUInteger i=0;i<2;i++) { DYCSIconsLoaded[i]=NO; DYCSCustomIcons[i]=nil; } DYCSAppearanceRevision++;
}
static UIImage *DYCSFallbackIcon(void) {
    static UIImage *image; static dispatch_once_t once;
    dispatch_once(&once,^{
        UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];
        format.opaque=NO;
        image=[[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(18,18) format:format] imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
            [UIColor.blackColor setStroke];
            UIBezierPath *path=[UIBezierPath bezierPath]; path.lineWidth=1.7; path.lineCapStyle=kCGLineCapRound;
            for (NSUInteger i=0;i<3;i++) {
                CGFloat inset=2+i*2.5, y=4+i*5;
                [path moveToPoint:CGPointMake(inset,y)]; [path addLineToPoint:CGPointMake(18-inset,y)];
            }
            [path stroke];
        }];
        image=[image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    });
    return image;
}
UIImage *DY778CommentSortSymbol(NSString *name) {

    return [UIImage systemImageNamed:name withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold]] ?: DYCSFallbackIcon();
}
static UIImage *DYCSDecodeImage(NSData *data,NSUInteger maxPixels) {
    if (![data isKindOfClass:NSData.class] || !data.length || data.length>12*1024*1024) return nil;
    CGImageSourceRef source=CGImageSourceCreateWithData((__bridge CFDataRef)data,
        (__bridge CFDictionaryRef)@{(__bridge NSString *)kCGImageSourceShouldCache:@NO});
    if (!source) return nil;
    NSDictionary *properties=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source,0,NULL));
    double width=[properties[(__bridge NSString *)kCGImagePropertyPixelWidth] doubleValue];
    double height=[properties[(__bridge NSString *)kCGImagePropertyPixelHeight] doubleValue];
    if (!isfinite(width) || !isfinite(height) || width<1 || height<1 || width>16384 || height>16384 || width*height>80000000) {
        CFRelease(source); return nil;
    }
    CGImageRef thumb=CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)@{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@(maxPixels),
        (__bridge NSString *)kCGImageSourceShouldCacheImmediately:@YES});
    CFRelease(source);
    if (!thumb) return nil;
    UIImage *image=[[UIImage imageWithCGImage:thumb] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    CGImageRelease(thumb); return image;
}
static NSUInteger DYCSStyleIndex(UIUserInterfaceStyle style) { return style==UIUserInterfaceStyleDark ? 1 : 0; }
static NSString *DYCSStyleKey(NSString *suffix,UIUserInterfaceStyle style) {
    return [NSString stringWithFormat:@"comments.sort%@.%@",suffix,style==UIUserInterfaceStyleDark?@"dark":@"light"];
}
static NSString *DYCSIconEncoding(UIUserInterfaceStyle style) {
    id saved=[DY778Preferences() objectForKey:DYCSStyleKey(@"IconPNG",style)];

    return [saved isKindOfClass:NSString.class] ? saved : DY778String(@"comments.sortIconPNG");
}
UIImage *DY778CommentSortDecodeCropSource(NSData *data) { return DYCSDecodeImage(data,2048); }
BOOL DY778CommentSortHasCustomIconForStyle(UIUserInterfaceStyle style) {
    (void)DY778CommentSortIconForStyle(style); return DYCSCustomIcons[DYCSStyleIndex(style)]!=nil;
}
UIImage *DY778CommentSortIconForStyle(UIUserInterfaceStyle style) {
    NSUInteger index=DYCSStyleIndex(style);
    if (!DYCSIconsLoaded[index]) {
        DYCSIconsLoaded[index]=YES;
        NSString *encoded=DYCSIconEncoding(style);
        if (encoded.length && encoded.length<=1024*1024)
            DYCSCustomIcons[index]=DYCSDecodeImage([[NSData alloc] initWithBase64EncodedString:encoded options:0],256);
    }
    return DYCSCustomIcons[index] ?: DY778CommentSortSymbol(@"line.3.horizontal.decrease");
}
UIImage *DY778CommentSortIcon(void) { return DY778CommentSortIconForStyle(DY778InterfaceStyle()); }
BOOL DY778CommentSortSaveIconDataForStyle(NSData *data,UIUserInterfaceStyle style,NSError **error) {
    NSCAssert(NSThread.isMainThread,@"Comment sort icon storage is main-thread only");
    UIImage *image=DYCSDecodeImage(data,256);
    NSData *png=image ? UIImagePNGRepresentation(image) : nil;
    if (!png.length || png.length>768*1024) {
        if (error) *error=[NSError errorWithDomain:@"DY778.CommentSortIcon" code:1 userInfo:@{
            NSLocalizedDescriptionKey:@"无法读取图片：请选择不超过12MB的有效图片（最长边不超过16384像素）"}];
        return NO;
    }
    DY778CommentSortInvalidateAppearance();
    DY778Set(DYCSStyleKey(@"IconPNG",style),[png base64EncodedStringWithOptions:0]); return YES;
}
BOOL DY778CommentSortSaveIconData(NSData *data,NSError **error) {
    return DY778CommentSortSaveIconDataForStyle(data,DY778InterfaceStyle(),error);
}
BOOL DY778CommentSortTransparentForStyle(UIUserInterfaceStyle style) {
    id value=[DY778Preferences() objectForKey:DYCSStyleKey(@"TransparentBackground",style)];
    return value ? [value boolValue] : DY778Bool(@"comments.sortTransparentBackground");
}
void DY778CommentSortSetTransparentForStyle(BOOL transparent,UIUserInterfaceStyle style) {
    DY778CommentSortInvalidateAppearance(); DY778Set(DYCSStyleKey(@"TransparentBackground",style),@(transparent));
}
void DY778CommentSortResetIcon(void) {
    DY778CommentSortInvalidateAppearance(); DY778Set(@"comments.sortIconPNG",nil);
    for (NSNumber *style in @[@(UIUserInterfaceStyleLight),@(UIUserInterfaceStyleDark)])
        DY778Set(DYCSStyleKey(@"IconPNG",style.integerValue),@"");
}
void DY778CommentSortResetAppearanceForStyle(UIUserInterfaceStyle style) {
    DY778CommentSortInvalidateAppearance(); DY778Set(DYCSStyleKey(@"IconPNG",style),@"");
    DY778CommentSortSetTransparentForStyle(NO,style);
}
void DY778CommentSortResetAllAppearance(void) {
    DY778CommentSortResetIcon(); DY778Set(@"comments.sortTransparentBackground",nil);
    DY778CommentSortResetAppearanceForStyle(UIUserInterfaceStyleLight);
    DY778CommentSortResetAppearanceForStyle(UIUserInterfaceStyleDark);
}
UIButton *DY778CreateCommentSortButton(void) {
    UIButton *button=[UIButton buttonWithType:UIButtonTypeCustom];
    button.accessibilityIdentifier=@"DY778CommentSortButton";
    button.accessibilityLabel=@"评论排序";
    button.opaque=NO;
    button.adjustsImageWhenHighlighted=NO; button.adjustsImageWhenDisabled=NO;
    button.imageView.contentMode=UIViewContentModeScaleAspectFit;
    button.showsMenuAsPrimaryAction=YES;
    return button;
}
void DY778ApplyCommentSortAppearance(UIButton *button,NSString *mode) {
    UIUserInterfaceStyle style=DY778InterfaceStyle();
    if (button.overrideUserInterfaceStyle!=style) button.overrideUserInterfaceStyle=style;
    UITraitCollection *traits=button.traitCollection;
    BOOL transparent=DY778CommentSortTransparentForStyle(style);
    UIColor *background=transparent ? UIColor.clearColor : [UIColor.secondarySystemBackgroundColor resolvedColorWithTraitCollection:traits];
    UIColor *tint=[[mode isEqual:@"default"] ? UIColor.labelColor : [UIColor colorWithRed:.91 green:.33 blue:.50 alpha:1] resolvedColorWithTraitCollection:traits];
    NSArray *key=@[@(DYCSAppearanceRevision),@(style),background,tint,@(CGRectGetWidth(button.bounds)),@(CGRectGetHeight(button.bounds))];
    if ([objc_getAssociatedObject(button,&DYCSAppearanceKey) isEqual:key]) return;
    UIImage *image=DY778CommentSortIconForStyle(style);
    BOOL custom=DY778CommentSortHasCustomIconForStyle(style);
    [UIView performWithoutAnimation:^{
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        button.backgroundColor=background; button.tintColor=tint;
        button.layer.cornerRadius=MIN(CGRectGetWidth(button.bounds),CGRectGetHeight(button.bounds))/2;
        button.contentEdgeInsets=UIEdgeInsetsZero;
        CGFloat edge=custom ? MIN(CGRectGetWidth(button.bounds),CGRectGetHeight(button.bounds)) : 16;
        CGFloat x=MAX(0,(CGRectGetWidth(button.bounds)-edge)/2), y=MAX(0,(CGRectGetHeight(button.bounds)-edge)/2);
        button.imageEdgeInsets=UIEdgeInsetsMake(y,x,y,x);
        [button setImage:image forState:UIControlStateNormal];
        [CATransaction commit];
    }];
    objc_setAssociatedObject(button,&DYCSAppearanceKey,key,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
