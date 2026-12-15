// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778ShareAvatar.h"
#import "DY778ShareParserModel.h"
#import "DY778ShareAvatarSource.h"
#import "DY778ShareMediaRequest.h"
#import "DY778Core.h"
#import <ImageIO/ImageIO.h>
#import <Photos/Photos.h>

static NSCache *SACache(void) {
    static NSCache *cache; static dispatch_once_t once;
    dispatch_once(&once,^{ cache=[NSCache new]; cache.countLimit=32; cache.totalCostLimit=12*1024*1024; });
    return cache;
}
static NSDictionary *SADecode(NSData *data) {
    if (!data.length || data.length>8*1024*1024) return nil;
    CGImageSourceRef source=CGImageSourceCreateWithData((__bridge CFDataRef)data,(__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache:@NO});
    if (!source) return nil;
    NSDictionary *properties=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source,0,NULL));
    double width=[properties[(id)kCGImagePropertyPixelWidth] doubleValue],height=[properties[(id)kCGImagePropertyPixelHeight] doubleValue];
    UIImage *image=nil;
    if (width>0 && height>0 && width<=8192 && height<=8192 && width*height<=16*1024*1024) {
        CGImageRef thumb=CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)@{
            (id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(id)kCGImageSourceCreateThumbnailWithTransform:@YES,
            (id)kCGImageSourceThumbnailMaxPixelSize:@192,(id)kCGImageSourceShouldCacheImmediately:@YES});
        if (thumb) { image=[UIImage imageWithCGImage:thumb]; CGImageRelease(thumb); }
    }
    NSString *type=(__bridge NSString *)CGImageSourceGetType(source);
    NSDictionary *entry=image && type ? @{@"image":image,@"bytes":data,@"type":[type copy],@"width":@(width),@"height":@(height)} : nil;
    CFRelease(source); return entry;
}
static NSData *SAAlbumBytes(NSDictionary *entry) {
    NSData *data=entry[@"bytes"]; NSString *type=entry[@"type"];
    if ([@[@"public.jpeg",@"public.png",@"public.heic",@"public.heif",@"com.compuserve.gif",@"public.tiff"] containsObject:type]) return data;
    CGImageSourceRef source=CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL);
    if (!source) return nil;

    CGImageRef decoded=CGImageSourceCreateImageAtIndex(source,0,NULL);
    NSMutableData *jpeg=[NSMutableData new];
    CGImageDestinationRef writer=decoded ? CGImageDestinationCreateWithData((__bridge CFMutableDataRef)jpeg,CFSTR("public.jpeg"),1,NULL) : NULL;
    BOOL ok=NO;
    if (writer) {
        NSDictionary *properties=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source,0,NULL));
        NSMutableDictionary *options=[@{(id)kCGImageDestinationLossyCompressionQuality:@1} mutableCopy];
        if (properties[(id)kCGImagePropertyOrientation]) options[(id)kCGImagePropertyOrientation]=properties[(id)kCGImagePropertyOrientation];
        CGImageDestinationAddImage(writer,decoded,(__bridge CFDictionaryRef)options); ok=CGImageDestinationFinalize(writer); CFRelease(writer);
    }
    if (decoded) CGImageRelease(decoded); CFRelease(source); return ok ? jpeg : nil;
}
static NSMutableDictionary *SASaves;
@interface DY778ShareAvatarLoad () <NSURLSessionDownloadDelegate>
@property(nonatomic,copy) NSArray<NSString *> *urls;
@property(nonatomic,copy) NSString *key,*token;
@property(nonatomic,weak) UIImageView *imageView;
@property(nonatomic,strong) NSURLSession *session;
@property(nonatomic,strong) NSURLSessionDownloadTask *download;
@property(nonatomic) NSUInteger index,serial;
@property(nonatomic) BOOL saving,finished,committing,profilePending,decoding;
@property(nonatomic,strong) NSDictionary *best;
@property(nonatomic,copy) dispatch_block_t sourceCancel;
- (void)startResult:(NSDictionary *)result;
- (void)useBest;
- (void)next;
- (void)finish:(NSString *)message success:(BOOL)success;
- (void)consume:(NSDictionary *)entry;
@end
@implementation DY778ShareAvatarLoad
+ (instancetype)preview:(NSDictionary *)result imageView:(UIImageView *)imageView {
    DY778ShareAvatarLoad *load=[self new]; load.urls=DY778ShareParserAvatarURLs(result,NO); load.imageView=imageView;
    [load startResult:result]; return load;
}
- (void)startResult:(NSDictionary *)result {
    self.profilePending=YES;
    __weak typeof(self) weak=self;
    self.sourceCancel=DY778ShareAvatarResolve(result,^(NSDictionary *resolved) {
        DY778ShareAvatarLoad *load=weak; if (!load || load.finished) return;
        load.profilePending=NO; load.sourceCancel=nil;
        NSArray *urls=DY778ShareParserAvatarURLs(resolved,YES);
        if ([urls isEqual:load.urls]) {
            if (load.best) [load consume:load.best]; else if (!load.download && !load.decoding) [load next];
        } else {
            [load closeSession]; load.serial++; load.urls=urls; load.index=0; [load next];
        }
    });

    if (!self.saving) [self next];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,18*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        DY778ShareAvatarLoad *load=weak;if(!load || load.finished || load.committing)return;
        load.profilePending=NO; if(load.sourceCancel)load.sourceCancel();load.sourceCancel=nil;
        [load closeSession];load.serial++;[load useBest];
    });
}
- (void)closeSession {
    [self.download cancel]; self.download=nil; self.decoding=NO; [self.session invalidateAndCancel]; self.session=nil;
}
- (void)cancel {
    if (self.finished || self.committing) return;
    [self finish:self.saving ? @"头像保存已停止" : nil success:NO];
}
- (void)finish:(NSString *)message success:(BOOL)success {
    if (self.finished) return;
    self.finished=YES; self.serial++; [self closeSession];
    if(self.sourceCancel)self.sourceCancel();self.sourceCancel=nil;self.best=nil;
    if (self.saving) {
        DY778FinishProgressToast(@"share.avatar",self.token,message ?: @"头像保存失败",success);
        if (SASaves[self.key]==self) [SASaves removeObjectForKey:self.key];
    }
}
- (void)next {
    if (self.finished || self.download || self.decoding) return;
    if (self.index>=MIN((NSUInteger)6,self.urls.count)) { if (!self.profilePending) [self useBest]; return; }
    NSString *url=self.urls[self.index++]; NSDictionary *cached=[SACache() objectForKey:url];
    if (cached) { [self consume:cached]; return; }
    if (!self.session) {
        NSURLSessionConfiguration *config=NSURLSessionConfiguration.ephemeralSessionConfiguration;
        config.timeoutIntervalForRequest=5; config.timeoutIntervalForResource=8;
        config.HTTPShouldSetCookies=NO; config.HTTPCookieStorage=nil; config.URLCredentialStorage=nil;
        config.URLCache=nil; config.HTTPMaximumConnectionsPerHost=1;
        self.session=[NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    }
    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:url] cachePolicy:NSURLRequestUseProtocolCachePolicy timeoutInterval:5];
    DY778ShareApplyMediaHeaders(request);
    self.download=[self.session downloadTaskWithRequest:request]; self.download.priority=NSURLSessionTaskPriorityHigh;
    [self.download resume];
}
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didWriteData:(int64_t)written totalBytesWritten:(int64_t)total totalBytesExpectedToWrite:(int64_t)expected {
    if (task!=self.download || self.finished) return;
    if (total>8*1024*1024 || expected>8*1024*1024) [task cancel];
}
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didFinishDownloadingToURL:(NSURL *)location {
    if (task!=self.download || self.finished) return;
    NSHTTPURLResponse *response=[task.response isKindOfClass:NSHTTPURLResponse.class] ? (id)task.response : nil;
    NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:location.path error:nil];
    if (response.statusCode<200 || response.statusCode>=300 || !attrs || [attrs[NSFileSize] unsignedLongLongValue]>8*1024*1024) return;

    NSData *bytes=[NSData dataWithContentsOfURL:location options:NSDataReadingMappedIfSafe error:nil];
    if (!bytes.length) return;
    NSString *url=self.urls[self.index-1]; NSUInteger ticket=++self.serial;
    self.download=nil;self.decoding=YES;
    __weak typeof(self) weak=self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSDictionary *entry=SADecode(bytes);
        dispatch_async(dispatch_get_main_queue(),^{
            DY778ShareAvatarLoad *load=weak; if (!load || load.finished || load.serial!=ticket) return;
            load.decoding=NO;
            if (entry) { [SACache() setObject:entry forKey:url cost:bytes.length+192*192*4]; [load consume:entry]; }
            else [load next];
        });
    });
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (task!=self.download || self.finished) return;
    self.download=nil; [self next];
}
- (void)consume:(NSDictionary *)entry {
    if (self.finished) return;
    double area=[entry[@"width"] doubleValue]*[entry[@"height"] doubleValue];
    double bestArea=[self.best[@"width"] doubleValue]*[self.best[@"height"] doubleValue];
    if (!self.best || area>bestArea) self.best=entry;
    if (!self.saving) self.imageView.image=self.best[@"image"];
    if (self.profilePending) return;
    if (MIN([self.best[@"width"] doubleValue],[self.best[@"height"] doubleValue])>=1080) [self useBest];
    else [self next];
}
- (void)useBest {
    if (self.finished) return;
    NSDictionary *entry=self.best;
    if (!self.saving) { [self finish:nil success:entry!=nil];return; }

    if (!entry || MIN([entry[@"width"] doubleValue],[entry[@"height"] doubleValue])<512) {
        [self finish:@"暂未取得清晰头像，请稍后重新解析再保存" success:NO];return;
    }
    self.committing=YES; [self closeSession];
    DY778ShowProgressToast(@"share.avatar",self.token,@"正在保存头像到相册…",nil);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSData *bytes=SAAlbumBytes(entry);
        if (!bytes) { dispatch_async(dispatch_get_main_queue(),^{ [self finish:@"头像格式无法保存，请重新解析后重试" success:NO]; }); return; }
        [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{
            PHAssetCreationRequest *request=[PHAssetCreationRequest creationRequestForAsset];
            [request addResourceWithType:PHAssetResourceTypePhoto data:bytes options:nil];
        } completionHandler:^(BOOL success,NSError *error) {
            dispatch_async(dispatch_get_main_queue(),^{ [self finish:success ? [NSString stringWithFormat:@"头像已保存 · %@×%@",entry[@"width"],entry[@"height"]] : (error.localizedDescription ?: @"头像保存失败，请检查相册权限") success:success]; });
        }];
    });
}
@end
void DY778ShareAvatarSave(NSDictionary *result) {
    NSCAssert(NSThread.isMainThread,@"Avatar save starts on main queue");
    NSArray *urls=DY778ShareParserAvatarURLs(result,YES);
    if (!urls.count) { DY778ShowToast(@"share.avatar",@"未取得有效的作者头像",NO,NO); return; }
    if (SASaves.count) { DY778ShowToast(@"share.avatar.busy",@"头像正在保存，请稍候",NO,NO); return; }
    if (!SASaves) SASaves=[NSMutableDictionary new];
    DY778ShareAvatarLoad *load=[DY778ShareAvatarLoad new]; load.saving=YES; load.urls=urls;
    load.key=urls.firstObject; load.token=NSUUID.UUID.UUIDString; SASaves[load.key]=load;
    __weak DY778ShareAvatarLoad *weak=load;
    DY778BeginProgressToast(@"share.avatar",load.token,@"正在准备保存作者头像…",^{ [weak cancel]; });
    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
        dispatch_async(dispatch_get_main_queue(),^{
            DY778ShareAvatarLoad *current=weak; if (!current || current.finished) return;
            if (status==PHAuthorizationStatusAuthorized || status==PHAuthorizationStatusLimited) [current startResult:result];
            else [current finish:@"请允许添加照片后，再点按头像保存" success:NO];
        });
    }];
}
