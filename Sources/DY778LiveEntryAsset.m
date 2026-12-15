// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveEntryAsset.h"
#import "DY778Core.h"
#import "DY778LiveEntryAppearance.h"
#import "DY778LiveEntries.h"
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <math.h>
#import <zlib.h>

static const NSUInteger MaxBytes=15*1024*1024;
static char EntryTimelineKey;
static NSURL *AssetURL(NSString *token) {
    if (!DY778IsLiveEntryAsset(token)) return nil;
    NSURL *base=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [[base URLByAppendingPathComponent:@"DY778/LiveEntryIcons" isDirectory:YES]
        URLByAppendingPathComponent:[token substringFromIndex:6] isDirectory:NO];
}
BOOL DY778IsLiveEntryAsset(NSString *token) {
    return token.length==42 && [token hasPrefix:@"asset:"] && [[NSUUID alloc] initWithUUIDString:[token substringFromIndex:6]]!=nil;
}
static NSData *BoundedFile(NSURL *url) {
    NSNumber *size=nil, *regular=nil;
    if (!url.isFileURL || ![url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:NULL] || !regular.boolValue ||
        ![url getResourceValue:&size forKey:NSURLFileSizeKey error:NULL] || !size.unsignedLongLongValue || size.unsignedLongLongValue>MaxBytes) return nil;
    NSData *data=[NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:NULL];
    return data.length<=MaxBytes ? data : nil;
}
static uint32_t Big32(const uint8_t *p) {
    return ((uint32_t)p[0]<<24) | ((uint32_t)p[1]<<16) | ((uint32_t)p[2]<<8) | p[3];
}

static BOOL PNGAnimationInfo(NSData *data, NSUInteger *frames, NSUInteger *plays, BOOL *posterOnly, NSMutableArray *delays) {
    if (data.length<33 || memcmp(data.bytes,"\x89PNG\r\n\x1a\n",8)!=0) return NO;
    const uint8_t *bytes=data.bytes;
    NSUInteger controls=0; uint32_t sequence=0, width=0, height=0;
    BOOL hasPixels=NO;
    for (NSUInteger i=8;data.length-i>=12;) {
        uint32_t size=Big32(bytes+i);
        if (size>data.length-i-12) return NO;
        const uint8_t *type=bytes+i+4, *chunk=type+4;
        if (crc32(0,type,size+4)!=Big32(chunk+size)) return NO;
        if (i==8) {
            if (memcmp(type,"IHDR",4) || size!=13) return NO;
            width=Big32(chunk); height=Big32(chunk+4);
            if (!width || !height || width>2048 || height>2048) return NO;
        } else if (!memcmp(type,"acTL",4)) {
            if (*frames || hasPixels || size!=8) return NO;
            *frames=Big32(chunk); *plays=Big32(chunk+4);
            if (!*frames || *frames>120) return NO;
        } else if (!memcmp(type,"fcTL",4)) {
            if (size!=26 || !*frames || ++controls>*frames || Big32(chunk)!=sequence++) return NO;
            uint32_t w=Big32(chunk+4), h=Big32(chunk+8);
            if (!w || !h || w>width || h>height || Big32(chunk+12)>width-w || Big32(chunk+16)>height-h ||
                chunk[24]>2 || chunk[25]>1) return NO;
            unsigned numerator=(chunk[20]<<8)|chunk[21], denominator=(chunk[22]<<8)|chunk[23];
            [delays addObject:@((double)numerator/(denominator ?: 100))];
        } else if (!memcmp(type,"IDAT",4)) {
            if (!hasPixels) *posterOnly=(*frames && !controls);
            hasPixels=YES;
        } else if (!memcmp(type,"fdAT",4)) {
            if (!hasPixels || !controls || size<4 || Big32(chunk)!=sequence++) return NO;
        } else if (!memcmp(type,"IEND",4)) {
            return hasPixels && !size && controls==*frames;
        }
        i+=size+12;
    }
    return NO;
}
static double EntryFrameDelay(double seconds) {
    return isfinite(seconds) && seconds>0 ? MAX(1.0/30,seconds) : .1;
}
static UIImage *EntryPoster(NSData *data) {
    if (!data.length || data.length>MaxBytes) return nil;
    id source=CFBridgingRelease(CGImageSourceCreateWithData((__bridge CFDataRef)data,
        (__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache:@NO}));
    if (!source) return nil;
    CGImageSourceRef src=(__bridge CGImageSourceRef)source;
    if (CGImageSourceGetStatus(src)!=kCGImageStatusComplete) return nil;
    NSString *type=(__bridge NSString *)CGImageSourceGetType(src);
    BOOL png=data.length>=8 && memcmp(data.bytes,"\x89PNG\r\n\x1a\n",8)==0, gif=[type isEqual:@"com.compuserve.gif"];
    if (!png && !gif && ![@[@"public.jpeg",@"public.heic",@"public.heif"] containsObject:type ?: @""]) return nil;
    NSUInteger count=CGImageSourceGetCount(src), declared=0, plays=1, first=0;
    BOOL separatePoster=NO;
    NSMutableArray *pngDelays=[NSMutableArray new];
    if (!count || count>121) return nil;
    if (png) {
        if (!PNGAnimationInfo(data,&declared,&plays,&separatePoster,pngDelays)) return nil;
        if (declared && separatePoster && count==declared+1) first=1;
        if (declared && count-first!=declared) return nil;
    }
    NSUInteger length=count-first;
    if (length>120 || (length>1 && !gif && !declared) || (length==1 && data.length>5*1024*1024)) return nil;
    NSDictionary *properties=CFBridgingRelease(CGImageSourceCopyProperties(src,NULL));
    if (gif) {
        NSNumber *loop=properties[(id)kCGImagePropertyGIFDictionary][(id)kCGImagePropertyGIFLoopCount];
        plays=loop ? (loop.unsignedIntegerValue ? loop.unsignedIntegerValue+1 : 0) : 1;
    }
    NSMutableArray *images=[NSMutableArray new], *times=[NSMutableArray new];
    NSTimeInterval duration=0;
    NSUInteger pixels=0;
    NSUInteger edge=length==1 ? 256 : MIN((NSUInteger)160,(NSUInteger)sqrt(1048576.0/length));
    NSDictionary *options=@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(id)kCGImageSourceCreateThumbnailWithTransform:@YES,
        (id)kCGImageSourceThumbnailMaxPixelSize:@(edge),(id)kCGImageSourceShouldCacheImmediately:@YES};
    for (NSUInteger i=first;i<count;i++) @autoreleasepool {
        NSDictionary *frame=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src,i,NULL));
        NSUInteger w=[frame[(id)kCGImagePropertyPixelWidth] unsignedIntegerValue], h=[frame[(id)kCGImagePropertyPixelHeight] unsignedIntegerValue];
        if (!w || !h || w>2048 || h>2048 || (pixels+=w*h)>64*1024*1024) return nil;
        id image=CFBridgingRelease(CGImageSourceCreateThumbnailAtIndex(src,i,(__bridge CFDictionaryRef)options));
        if (!image || CGImageSourceGetStatusAtIndex(src,i)!=kCGImageStatusComplete) return nil;
        [images addObject:image]; [times addObject:@(duration)];
        NSDictionary *timing=frame[gif ? (id)kCGImagePropertyGIFDictionary : (id)kCGImagePropertyPNGDictionary];
        NSNumber *delay=timing[gif ? (id)kCGImagePropertyGIFUnclampedDelayTime : (id)kCGImagePropertyAPNGUnclampedDelayTime] ?:
            timing[gif ? (id)kCGImagePropertyGIFDelayTime : (id)kCGImagePropertyAPNGDelayTime];
        duration+=EntryFrameDelay(declared ? [pngDelays[i-first] doubleValue] : delay.doubleValue);
        if (duration>300) return nil;
    }
    UIImage *poster=[[UIImage imageWithCGImage:(__bridge CGImageRef)images.firstObject] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    if (length>1) {
        for (NSUInteger i=0;i<times.count;i++) times[i]=@([times[i] doubleValue]/duration);
        [times addObject:@1]; [images addObject:images.lastObject];
        CAKeyframeAnimation *animation=[CAKeyframeAnimation animationWithKeyPath:@"contents"];
        animation.calculationMode=kCAAnimationDiscrete;
        animation.values=images; animation.keyTimes=times; animation.duration=duration;
        animation.repeatCount=plays ? (float)plays : HUGE_VALF;
        animation.fillMode=kCAFillModeForwards; animation.removedOnCompletion=NO;
        objc_setAssociatedObject(poster,&EntryTimelineKey,animation,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return poster;
}
static dispatch_queue_t AssetQueue(void) {
    static dispatch_once_t once; static dispatch_queue_t queue;
    dispatch_once(&once,^{queue=dispatch_queue_create("DY778.entry.icons",DISPATCH_QUEUE_SERIAL);}); return queue;
}
NSString *DY778ImportLiveEntryAsset(NSURL *source,NSString **errorMessage) {
    NSData *data=BoundedFile(source);
    if (!EntryPoster(data)) {
        if (errorMessage) *errorMessage=@"图片损坏、格式不支持或超限。图片最长边 2048 像素，动图最多 120 帧。";
        return nil;
    }
    NSString *token=[@"asset:" stringByAppendingString:NSUUID.UUID.UUIDString];
    NSURL *dest=AssetURL(token);
    if (!dest || ![NSFileManager.defaultManager createDirectoryAtURL:dest.URLByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:NULL] || ![data writeToURL:dest options:NSDataWritingAtomic error:NULL]) {
        if (errorMessage) *errorMessage=@"无法将图标保存到本地。";
        return nil;
    }
    return token;
}
void DY778LoadLiveEntryAsset(NSString *token,void (^completion)(UIImage *)) {
    dispatch_async(AssetQueue(),^{
        UIImage *poster=EntryPoster(BoundedFile(AssetURL(token)));
        dispatch_async(dispatch_get_main_queue(),^{ completion(poster); });
    });
}
void DY778DiscardLiveEntryAsset(NSString *token) {
    NSURL *url=AssetURL(token);
    if (!url) return;
    for (NSDictionary *entry in DY778LiveEntryAppearanceItems())
        if ([DY778String(DY778LiveEntryIconKey(entry[@"key"])) isEqual:token]) return;
    for (NSString *key in @[@"comments.sortAsset.light",@"comments.sortAsset.dark",@"aiComment.icon"])
        if ([DY778String(key) isEqual:token]) return;
    [NSFileManager.defaultManager removeItemAtURL:url error:NULL];
}

@implementation DY778LiveEntryImageView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.opaque=NO; self.backgroundColor=UIColor.clearColor; self.contentMode=UIViewContentModeScaleAspectFit;
        self.isAccessibilityElement=NO; self.userInteractionEnabled=NO;
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(pauseAnimation:) name:UIApplicationWillResignActiveNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resumeAnimation:) name:UIApplicationDidBecomeActiveNotification object:nil];
    }
    return self;
}
- (void)pauseAnimation:(NSNotification *)note { [self.layer removeAnimationForKey:@"entryFrames"]; }
- (void)resumeAnimation:(NSNotification *)note { [self refreshPlayback]; }
- (void)didMoveToWindow { [super didMoveToWindow]; [self refreshPlayback]; }
- (void)setHidden:(BOOL)hidden { [super setHidden:hidden]; [self refreshPlayback]; }
- (void)setImage:(UIImage *)image {
    if (self.image==image) return;
    [self.layer removeAnimationForKey:@"entryFrames"]; [super setImage:image]; [self refreshPlayback];
}
- (void)refreshPlayback {
    CAAnimation *animation=objc_getAssociatedObject(self.image,&EntryTimelineKey);
    BOOL visible=animation && self.window && UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
    for (UIView *v=self;visible && v;v=v.superview) visible=!v.hidden && v.alpha>.01;
    if (!visible) { [self.layer removeAnimationForKey:@"entryFrames"]; return; }
    if (![self.layer animationForKey:@"entryFrames"]) [self.layer addAnimation:animation forKey:@"entryFrames"];
}
@end
