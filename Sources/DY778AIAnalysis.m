// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778AIComment.h"
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>

typedef void (^AITransferReply)(NSData *,NSInteger,NSError *);

static NSURLRequest *AICanonicalRedirect(NSURLRequest *original, NSURLRequest *next) {
    if (![original.HTTPMethod isEqual:@"GET"]) return nil;
    NSURLComponents *old=[NSURLComponents componentsWithURL:original.URL resolvingAgainstBaseURL:NO];
    NSURLComponents *new=[NSURLComponents componentsWithURL:next.URL resolvingAgainstBaseURL:NO];
    if (![old.scheme.lowercaseString isEqual:@"https"] || ![new.scheme.lowercaseString isEqual:@"https"] ||
        ![old.host.lowercaseString isEqual:new.host.lowercaseString] || ![(old.port ?: @443) isEqual:(new.port ?: @443)] ||
        new.user || new.password || new.fragment || (old.percentEncodedQuery || new.percentEncodedQuery)) return nil;

    NSString *source=original.URL.absoluteString,*destination=next.URL.absoluteString;
    if (![[source stringByAppendingString:@"/"] isEqual:destination] && ![[destination stringByAppendingString:@"/"] isEqual:source]) return nil;
    NSMutableURLRequest *follow=[original mutableCopy];
    follow.URL=next.URL;
    return follow;
}
@interface DY778AITransfer : NSObject <NSURLSessionDataDelegate>
@property(nonatomic,strong) NSMutableData *bytes;
@property(nonatomic) NSUInteger limit;
@property(atomic,strong) NSURLSession *session;
@property(nonatomic,copy) AITransferReply reply;
@property(nonatomic) BOOL allowMediaRedirect;
- (void)start:(NSURLRequest *)request limit:(NSUInteger)limit media:(BOOL)media completion:(AITransferReply)reply;
@end
@implementation DY778AITransfer
- (void)start:(NSURLRequest *)request limit:(NSUInteger)limit media:(BOOL)media completion:(AITransferReply)reply {
    self.bytes=[NSMutableData new]; self.limit=limit; self.reply=reply; self.allowMediaRedirect=media;
    NSURLSessionConfiguration *config=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.HTTPCookieStorage=nil; config.HTTPShouldSetCookies=NO; config.URLCredentialStorage=nil; config.URLCache=nil;
    config.timeoutIntervalForResource=media ? 18 : [request.HTTPMethod isEqual:@"GET"] ? 12 : 145;
    self.session=[NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:nil];
    [[self.session dataTaskWithRequest:request] resume];
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)r completionHandler:(void (^)(NSURLRequest *))reply {
    if (self.allowMediaRedirect) reply([r.URL.scheme.lowercaseString isEqual:@"https"] ? r : nil);
    else reply(AICanonicalRedirect(task.originalRequest,r));
}
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)r completionHandler:(void (^)(NSURLSessionResponseDisposition))reply {
    reply(r.expectedContentLength>(int64_t)self.limit ? NSURLSessionResponseCancel : NSURLSessionResponseAllow);
}
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (data.length>self.limit-self.bytes.length) { [task cancel]; return; }
    [self.bytes appendData:data];
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)err {
    NSInteger status=[task.response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)task.response statusCode] : 0;
    AITransferReply reply=self.reply; self.reply=nil;
    if (reply) reply(err ? nil : self.bytes,status,err);
    [s finishTasksAndInvalidate]; self.session=nil;
}
@end

void DY778AIReadService(NSURL *url, NSString *key, NSUInteger limit, void (^completion)(id, NSInteger, NSError *)) {
    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
    request.HTTPMethod=@"GET";
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    if (key.length) [request setValue:[@"Bearer " stringByAppendingString:key] forHTTPHeaderField:@"Authorization"];
    DY778AITransfer *transfer=[DY778AITransfer new];
    [transfer start:request limit:limit media:NO completion:^(NSData *data,NSInteger status,NSError *error) {
        id json=data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        completion(json,status,error);
    }];
}

static NSData *AIJPEG(CGImageRef image) {
    if (!image) return nil;
    return UIImageJPEGRepresentation([UIImage imageWithCGImage:image],.65);
}
static NSData *AIPhoto(NSData *data) {
    if (!data.length) return nil;
    CGImageSourceRef source=CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL);
    if (!source) return nil;
    NSDictionary *opts=@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(id)kCGImageSourceCreateThumbnailWithTransform:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@640};
    CGImageRef thumb=CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)opts);
    NSData *encoded=AIJPEG(thumb);
    if (thumb) CGImageRelease(thumb);
    CFRelease(source);
    return encoded;
}
static void AIAddVisual(NSMutableArray *parts,NSString *label,NSData *data,BOOL video) {
    if (!data.length) return;
    NSString *type=video ? @"video_url" : @"image_url";
    NSString *prefix=video ? @"data:video/mp4;base64," : @"data:image/jpeg;base64,";
    [parts addObject:@{@"type":@"text",@"text":label}];
    [parts addObject:@{@"type":type,type:@{@"url":[prefix stringByAppendingString:[data base64EncodedStringWithOptions:0]]}}];
}
@interface DY778AIAnalysis ()
@property(atomic) BOOL cancelled;
@property(atomic,strong) DY778AITransfer *transfer;
@property(atomic,strong) AVURLAsset *asset;
@property(atomic,strong) AVAssetImageGenerator *generator;
@end
@implementation DY778AIAnalysis
- (void)cancel {
    self.cancelled=YES;
    [self.transfer.session invalidateAndCancel];
    [self.asset cancelLoading];
    [self.generator cancelAllCGImageGeneration];
}
- (NSData *)media:(NSURL *)url limit:(NSUInteger)limit {
    if (!url || self.cancelled) return nil;
    if (url.isFileURL) {
        NSNumber *size=nil,*regular=nil;
        if (![url getResourceValue:&size forKey:NSURLFileSizeKey error:NULL] || ![url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:NULL] ||
            !regular.boolValue || !size.unsignedLongLongValue || size.unsignedLongLongValue>limit) return nil;
        NSData *data=[NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:NULL];
        return data.length<=limit ? data : nil;
    }
    if (![url.scheme.lowercaseString isEqual:@"https"]) return nil;
    dispatch_semaphore_t ready=dispatch_semaphore_create(0);
    __block NSData *result=nil;
    DY778AITransfer *x=[DY778AITransfer new]; self.transfer=x;
    [x start:[NSURLRequest requestWithURL:url] limit:limit media:YES completion:^(NSData *data,NSInteger status,NSError *err){
        if (!err && status>=200 && status<300) result=data;
        dispatch_semaphore_signal(ready);
    }];
    if (self.cancelled || dispatch_semaphore_wait(ready,dispatch_time(DISPATCH_TIME_NOW,18*NSEC_PER_SEC))) {
        [x.session invalidateAndCancel]; return nil;
    }
    return result;
}
- (void)frames:(NSURL *)url into:(NSMutableArray *)parts {
    if (!url || self.cancelled) return;
    AVURLAsset *asset=[AVURLAsset URLAssetWithURL:url options:nil]; self.asset=asset;
    dispatch_semaphore_t loaded=dispatch_semaphore_create(0);
    [asset loadValuesAsynchronouslyForKeys:@[@"duration",@"tracks"] completionHandler:^{dispatch_semaphore_signal(loaded);}];
    if (dispatch_semaphore_wait(loaded,dispatch_time(DISPATCH_TIME_NOW,10*NSEC_PER_SEC)) || self.cancelled) { [asset cancelLoading]; return; }
    if ([asset statusOfValueForKey:@"duration" error:NULL]!=AVKeyValueStatusLoaded || [asset statusOfValueForKey:@"tracks" error:NULL]!=AVKeyValueStatusLoaded ||
        ![asset tracksWithMediaType:AVMediaTypeVideo].count) return;
    double length=CMTimeGetSeconds(asset.duration);
    if (!isfinite(length) || length<=0) return;
    AVAssetImageGenerator *gen=[[AVAssetImageGenerator alloc] initWithAsset:asset]; self.generator=gen;
    gen.appliesPreferredTrackTransform=YES; gen.maximumSize=CGSizeMake(640,640);
    gen.requestedTimeToleranceBefore=CMTimeMakeWithSeconds(MIN(.25,length*.03),600);
    gen.requestedTimeToleranceAfter=gen.requestedTimeToleranceBefore;
    NSMutableArray<NSValue *> *times=[NSMutableArray new];
    for (NSNumber *percent in @[@.04,@.28,@.52,@.76,@.96]) {
        NSValue *value=[NSValue valueWithCMTime:CMTimeMakeWithSeconds(length*percent.doubleValue,600)];
        if (![times containsObject:value]) [times addObject:value];
    }
    NSMutableDictionary *frames=[NSMutableDictionary new];
    dispatch_group_t all=dispatch_group_create();
    for (NSUInteger i=0;i<times.count;i++) dispatch_group_enter(all);
    [gen generateCGImagesAsynchronouslyForTimes:times completionHandler:^(CMTime requested,CGImageRef frame,CMTime actual,AVAssetImageGeneratorResult status,NSError *err) {
        @autoreleasepool {
            double timestamp=CMTimeGetSeconds(actual);
            if (status==AVAssetImageGeneratorSucceeded && frame && isfinite(timestamp) && !self.cancelled) {
                NSData *jpeg=AIJPEG(frame);
                if (jpeg) @synchronized(frames) { frames[[NSValue valueWithCMTime:requested]]=@[@(timestamp),jpeg]; }
            }
        }
        dispatch_group_leave(all);
    }];
    if (dispatch_group_wait(all,dispatch_time(DISPATCH_TIME_NOW,14*NSEC_PER_SEC))) [gen cancelAllCGImageGeneration];
    double last=-1;
    @synchronized(frames) {
        for (NSValue *requested in times) {
            NSArray *frame=frames[requested];
            double timestamp=[frame.firstObject doubleValue];
            if (!frame || timestamp<=last) continue;
            AIAddVisual(parts,[NSString stringWithFormat:@"视频 %.2f 秒 / 共 %.2f 秒",timestamp,length],frame.lastObject,NO);
            last=timestamp;
        }
    }
    self.generator=nil; self.asset=nil;
}
- (void)prepareVideo:(NSURL *)video remote:(NSURL *)remote photos:(NSArray<NSURL *> *)photos mode:(NSString *)mode completion:(void (^)(NSArray *))completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSMutableArray *parts=[NSMutableArray new];
        if (![mode isEqual:@"text"]) {
            if (photos.count) {
                NSUInteger count=MIN(photos.count,5);
                for (NSUInteger n=0;n<count && !self.cancelled;n++) @autoreleasepool {
                    NSUInteger index=count==1 ? 0 : n*(photos.count-1)/(count-1);
                    AIAddVisual(parts,[NSString stringWithFormat:@"图集第 %lu 张，共 %lu 张",(unsigned long)index+1,(unsigned long)photos.count],AIPhoto([self media:photos[index] limit:6*1024*1024]),NO);
                }
            } else {
                if ([mode isEqual:@"video"]) {
                    NSData *data=[self media:video ?: remote limit:8*1024*1024];
                    if (data.length>=12 && !memcmp((const uint8_t *)data.bytes+4,"ftyp",4))
                        AIAddVisual(parts,@"当前作品完整视频",data,YES);
                }
                if (!parts.count) [self frames:video ?: remote into:parts];
                if (!parts.count && video && remote && ![remote isEqual:video]) [self frames:remote into:parts];
            }
        }
        dispatch_async(dispatch_get_main_queue(),^{ if (!self.cancelled) completion([parts copy]); });
    });
}
- (void)request:(NSURL *)endpoint key:(NSString *)key body:(NSDictionary *)body completion:(void (^)(NSString *,NSString *))completion {
    if (!endpoint || !body || self.cancelled) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        if (self.cancelled) return;
        NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:endpoint];
        request.HTTPMethod=@"POST"; request.timeoutInterval=120;
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        if (key.length) [request setValue:[@"Bearer " stringByAppendingString:key] forHTTPHeaderField:@"Authorization"];
        request.HTTPBody=[NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
        DY778AITransfer *x=[DY778AITransfer new]; self.transfer=x;
        [x start:request limit:512*1024 media:NO completion:^(NSData *data,NSInteger status,NSError *err){
            NSString *message=nil,*reply=nil;
            if (err) message=@"模型连接失败或超时，请检查地址和网络";
            else if ((status==400 || status==422) && body[@"reasoning_effort"])
                message=[NSString stringWithFormat:@"模型服务返回 HTTP %ld，请检查模型名、输入类型，或将思考等级恢复为默认后重试",(long)status];
            else if (status<200 || status>=300) message=[NSString stringWithFormat:@"模型服务返回 HTTP %ld，请检查密钥、模型名和输入类型",(long)status];
            else {
                reply=DY778AIReply(data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil);
                if (!reply) message=@"模型没有返回完整评论，可重新生成";
            }
            dispatch_async(dispatch_get_main_queue(),^{if (!self.cancelled) completion(reply,message);});
        }];
        if (self.cancelled) [x.session invalidateAndCancel];
    });
}
@end
