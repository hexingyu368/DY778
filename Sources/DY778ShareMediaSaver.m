// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778ShareMediaSaver.h"
#import "DY778ShareParserModel.h"
#import "DY778ShareMediaRequest.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CMMetadata.h>
#import <ImageIO/ImageIO.h>
#import <Photos/Photos.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <math.h>

static NSString *const DY778LiveIdentifierKey = @"com.apple.quicktime.content.identifier";
static NSString *const DY778StillTimeKey = @"com.apple.quicktime.still-image-time";
static NSError *DY778MediaError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"com.dy778.share-media" code:code userInfo:@{NSLocalizedDescriptionKey:message ?: @"保存失败"}];
}
static NSString *DY778MediaString(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static BOOL DY778MediaURLValid(NSString *value) {
    NSURL *url=[NSURL URLWithString:value];
    return url.host.length && [@[@"http",@"https"] containsObject:url.scheme.lowercaseString];
}

@interface DY778ShareMediaSaver ()
    @property(nonatomic) dispatch_queue_t queue;
@property(nonatomic) dispatch_queue_t downloadQueue;
@property(nonatomic,strong) NSURLSession *session;
@property(nonatomic,strong) NSURL *directory;
@property(nonatomic,strong) NSArray<NSDictionary *> *allItems;
@property(nonatomic,strong) NSArray<NSDictionary *> *items;
@property(nonatomic,copy) NSString *albumDescription;
@property(nonatomic,strong) NSDate *creationDate;
@property(nonatomic,copy) DY778ShareMediaProgress progress;
@property(nonatomic,copy) DY778ShareMediaCompletion completion;
@property(nonatomic) NSUInteger position;
@property(nonatomic) NSUInteger saved;
@property(nonatomic) NSUInteger failed;
@property(nonatomic) NSUInteger degraded;
@property(nonatomic) NSUInteger descriptionWritten;
@property(nonatomic) NSUInteger descriptionMissed;
@property(nonatomic) NSUInteger liveSaved;
@property(nonatomic) NSUInteger liveFallbacks;
@property(nonatomic) double activeFraction;
@property(nonatomic,strong) NSMutableArray<NSString *> *errors;
@property(atomic) BOOL cancelled;
@property(nonatomic) BOOL finished;
@end

@implementation DY778ShareMediaSaver

+ (instancetype)saveResult:(NSDictionary *)result indexes:(NSIndexSet *)indexes progress:(DY778ShareMediaProgress)progress completion:(DY778ShareMediaCompletion)completion {
    DY778ShareMediaSaver *task=[self new];
    task.queue=dispatch_queue_create("com.dy778.share-media.save",DISPATCH_QUEUE_SERIAL);
    task.downloadQueue=dispatch_queue_create("com.dy778.share-media.download",DISPATCH_QUEUE_SERIAL);
    task.progress=[progress copy]; task.completion=[completion copy]; task.errors=[NSMutableArray new];
    task.allItems=DY778ShareParserMediaItems(result);
    NSMutableArray *selected=[NSMutableArray new];
    if (indexes) [indexes enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
        (void)stop; if (index<task.allItems.count) [selected addObject:task.allItems[index]];
    }]; else [selected addObjectsFromArray:task.allItems];
    task.items=[selected copy];
    task.albumDescription=DY778ShareParserAlbumDescription(result);
    double epoch=[result[@"createEpoch"] respondsToSelector:@selector(doubleValue)] ? [result[@"createEpoch"] doubleValue] : 0;
    if (epoch>0 && epoch<32503680000.0) task.creationDate=[NSDate dateWithTimeIntervalSince1970:epoch];
    task.directory=[[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES] URLByAppendingPathComponent:[@"DY778-share-" stringByAppendingString:NSUUID.UUID.UUIDString] isDirectory:YES];
    NSError *error=nil;
    [[NSFileManager defaultManager] createDirectoryAtURL:task.directory withIntermediateDirectories:YES attributes:nil error:&error];
    if (error || !task.items.count) {
        dispatch_async(dispatch_get_main_queue(),^{ if (task.completion) task.completion(@{@"saved":@0,@"failed":@(task.items.count?task.items.count:1),@"degraded":@0,@"descriptionWritten":@0,@"descriptionMissed":@0,@"liveSaved":@0,@"liveFallbacks":@0,@"errors":@[error.localizedDescription ?: (task.items.count ? @"无法创建临时目录" : @"没有可保存的媒体") ]}); });
        task.finished=YES; return task;
    }
    NSURLSessionConfiguration *configuration=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.timeoutIntervalForRequest=35; configuration.timeoutIntervalForResource=600;
    configuration.HTTPMaximumConnectionsPerHost=4; configuration.HTTPShouldSetCookies=NO;
    configuration.allowsConstrainedNetworkAccess=YES; configuration.allowsExpensiveNetworkAccess=YES;
    configuration.requestCachePolicy=NSURLRequestReloadIgnoringLocalCacheData;
    task.session=[NSURLSession sessionWithConfiguration:configuration];
    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
        dispatch_async(task.queue,^{
            if (task.cancelled) { [task finish]; return; }
            if (status!=PHAuthorizationStatusAuthorized && status!=PHAuthorizationStatusLimited) {
                task.failed=task.items.count; [task.errors addObject:@"请允许 DY778 添加照片到相册后重试"]; [task finish]; return;
            }
            [task next];
        });
    }];
    return task;
}

- (void)cancel {
    self.cancelled=YES;
    [self.session invalidateAndCancel];
    dispatch_async(self.queue,^{ if (!self.finished && !self.position) [self finish]; });
}

- (void)emitPhase:(NSString *)phase {
    [self emitPhase:phase fraction:self.activeFraction];
}

- (void)emitPhase:(NSString *)phase fraction:(double)fraction {
    DY778ShareMediaProgress callback=self.progress; NSUInteger complete=self.position,total=self.items.count;
    dispatch_async(dispatch_get_main_queue(),^{ if (callback) callback(complete,total,phase,fraction); });
}

- (void)finish {
    if (self.finished) return; self.finished=YES;
    [self.session invalidateAndCancel]; self.session=nil;
    [[NSFileManager defaultManager] removeItemAtURL:self.directory error:nil];
    NSDictionary *summary=@{@"total":@(self.items.count),@"completed":@(self.position),@"saved":@(self.saved),@"failed":@(self.failed),@"degraded":@(self.degraded),
        @"descriptionWritten":@(self.descriptionWritten),@"descriptionMissed":@(self.descriptionMissed),
        @"liveSaved":@(self.liveSaved),@"liveFallbacks":@(self.liveFallbacks),@"cancelled":@(self.cancelled),@"errors":[self.errors copy]};
    DY778ShareMediaCompletion callback=self.completion;
    dispatch_async(dispatch_get_main_queue(),^{ if (callback) callback(summary); });
}

- (NSURL *)download:(NSString *)url label:(NSString *)label error:(NSError **)error {
    if (!DY778MediaURLValid(url)) { if(error)*error=DY778MediaError(1,[NSString stringWithFormat:@"%@链接无效",label]); return nil; }
    dispatch_semaphore_t semaphore=dispatch_semaphore_create(0); __block NSURL *destination=nil; __block NSError *failure=nil;
    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:url] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:35];
    DY778ShareApplyMediaHeaders(request);
    NSURLSessionDownloadTask *download=[self.session downloadTaskWithRequest:request completionHandler:^(NSURL *location,NSURLResponse *response,NSError *networkError) {
        NSHTTPURLResponse *http=[response isKindOfClass:NSHTTPURLResponse.class]?(id)response:nil;
        if(self.cancelled) failure=[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil];
        else if(networkError) failure=networkError;
        else if(!http || http.statusCode<200 || http.statusCode>=300) failure=DY778MediaError(2,[NSString stringWithFormat:@"%@下载失败（HTTP %ld）",label,(long)http.statusCode]);
        else if(!location) failure=DY778MediaError(3,@"下载未生成文件");
        else {
            NSString *extension=[NSURL URLWithString:url].pathExtension;
            if(!extension.length) extension=[label containsString:@"视频"]?@"mp4":@"jpg";
            destination=[self.directory URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:extension]];
            NSError *moveError=nil; if(![[NSFileManager defaultManager] moveItemAtURL:location toURL:destination error:&moveError]) { destination=nil; failure=moveError; }
            else if(![[[NSFileManager defaultManager] attributesOfItemAtPath:destination.path error:nil][NSFileSize] unsignedLongLongValue]) { [[NSFileManager defaultManager] removeItemAtURL:destination error:nil]; destination=nil; failure=DY778MediaError(4,@"下载文件为空"); }
        }
        dispatch_semaphore_signal(semaphore);
    }];
    download.priority=NSURLSessionTaskPriorityHigh; [download resume];
    BOOL signaled=NO;
    double previous=-1; NSTimeInterval sampleTime=NSDate.date.timeIntervalSince1970; int64_t sampleBytes=0;
    for(NSUInteger tick=0;tick<3025 && !self.cancelled;tick++) {
        if(dispatch_semaphore_wait(semaphore,dispatch_time(DISPATCH_TIME_NOW,200*NSEC_PER_MSEC))==0) { signaled=YES; break; }
        double fraction=download.progress.fractionCompleted;
        NSTimeInterval now=NSDate.date.timeIntervalSince1970;
        if (now-sampleTime>=.8 || (isfinite(fraction) && fraction-previous>=.02)) {
            double speed=MAX(0,download.countOfBytesReceived-sampleBytes)/MAX(.01,now-sampleTime);
            sampleTime=now; sampleBytes=download.countOfBytesReceived;
            previous=fraction; self.activeFraction=isfinite(fraction) ? MAX(0,MIN(1,fraction)) : 0;
            NSString *rate=speed>=1048576 ? [NSString stringWithFormat:@"%.1f MB/s",speed/1048576] : [NSString stringWithFormat:@"%.0f KB/s",speed/1024];
            NSString *percent=download.countOfBytesExpectedToReceive>0 ? [NSString stringWithFormat:@"%d%% · ",(int)floor(self.activeFraction*100)] : @"";
            [self emitPhase:[NSString stringWithFormat:@"下载 %lu/%lu · %@%@",(unsigned long)(self.position+1),(unsigned long)self.items.count,percent,rate] fraction:self.activeFraction];
        }
    }
    if(!signaled) { [download cancel]; failure=self.cancelled ? [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil] : DY778MediaError(5,@"媒体下载超时"); }
    if (destination) {
        self.activeFraction=1;
        [self emitPhase:[NSString stringWithFormat:@"下载 %lu/%lu · 100%%",(unsigned long)(self.position+1),(unsigned long)self.items.count] fraction:1];
    }
    if(error)*error=failure; return destination;
}

- (NSURL *)livePhotoImage:(NSURL *)source identifier:(NSString *)identifier error:(NSError **)error {
    CGImageSourceRef reader=CGImageSourceCreateWithURL((__bridge CFURLRef)source,NULL);
    if (!reader || !CGImageSourceGetCount(reader)) {
        if (reader) CFRelease(reader); if (error) *error=DY778MediaError(6,@"实况封面无法读取，请重新解析后重试"); return nil;
    }
    NSDictionary *original=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(reader,0,NULL));
    NSMutableDictionary *properties=[NSMutableDictionary new];
    for (NSString *key in @[(id)kCGImagePropertyTIFFDictionary,(id)kCGImagePropertyExifDictionary,(id)kCGImagePropertyIPTCDictionary])
        if ([original[key] isKindOfClass:NSDictionary.class]) properties[key]=[original[key] mutableCopy];
    if (original[(id)kCGImagePropertyOrientation]) properties[(id)kCGImagePropertyOrientation]=original[(id)kCGImagePropertyOrientation];
    properties[(id)kCGImagePropertyMakerAppleDictionary]=@{@"17":identifier};
    properties[(id)kCGImageDestinationLossyCompressionQuality]=@1.0;
    if (self.albumDescription.length) for (NSArray *pair in @[
        @[(id)kCGImagePropertyTIFFDictionary,(id)kCGImagePropertyTIFFImageDescription],
        @[(id)kCGImagePropertyIPTCDictionary,(id)kCGImagePropertyIPTCCaptionAbstract],
        @[(id)kCGImagePropertyExifDictionary,(id)kCGImagePropertyExifUserComment]]) {
        NSMutableDictionary *values=properties[pair[0]] ?: [NSMutableDictionary new];
        values[pair[1]]=self.albumDescription; properties[pair[0]]=values;
    }
    if (self.creationDate) {
        NSDateFormatter *formatter=[NSDateFormatter new]; formatter.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:0]; formatter.dateFormat=@"yyyy:MM:dd HH:mm:ss";
        NSMutableDictionary *exif=properties[(id)kCGImagePropertyExifDictionary] ?: [NSMutableDictionary new];
        exif[(id)kCGImagePropertyExifDateTimeOriginal]=[formatter stringFromDate:self.creationDate];
        exif[(id)kCGImagePropertyExifDateTimeDigitized]=exif[(id)kCGImagePropertyExifDateTimeOriginal];
        properties[(id)kCGImagePropertyExifDictionary]=exif;
    }
    NSURL *output=[self.directory URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"jpg"]];
    CGImageDestinationRef writer=CGImageDestinationCreateWithURL((__bridge CFURLRef)output,CFSTR("public.jpeg"),1,NULL);
    BOOL written=NO;
    if (writer) {
        CGImageDestinationAddImageFromSource(writer,reader,0,(__bridge CFDictionaryRef)properties);
        written=CGImageDestinationFinalize(writer); CFRelease(writer);
    }
    if (!written) {
        CGImageRef decoded=CGImageSourceCreateImageAtIndex(reader,0,NULL);
        if (decoded) {
            CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            CGContextRef context=space ? CGBitmapContextCreate(NULL,CGImageGetWidth(decoded),CGImageGetHeight(decoded),8,0,space,kCGImageAlphaNoneSkipLast) : NULL;
            if (context) {
                CGContextDrawImage(context,CGRectMake(0,0,CGImageGetWidth(decoded),CGImageGetHeight(decoded)),decoded);
                CGImageRef rgb=CGBitmapContextCreateImage(context);
                writer=CGImageDestinationCreateWithURL((__bridge CFURLRef)output,CFSTR("public.jpeg"),1,NULL);
                if (writer && rgb) { CGImageDestinationAddImage(writer,rgb,(__bridge CFDictionaryRef)properties); written=CGImageDestinationFinalize(writer); }
                if (writer) CFRelease(writer); if (rgb) CGImageRelease(rgb); CGContextRelease(context);
            }
            if (space) CGColorSpaceRelease(space); CGImageRelease(decoded);
        }
    }
    CFRelease(reader);
    CGImageSourceRef check=written ? CGImageSourceCreateWithURL((__bridge CFURLRef)output,NULL) : NULL;
    NSDictionary *stored=check ? CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(check,0,NULL)) : nil;
    BOOL valid=check && CGImageSourceGetType(check) && CFEqual(CGImageSourceGetType(check),CFSTR("public.jpeg")) &&
        [stored[(id)kCGImagePropertyMakerAppleDictionary][@"17"] isEqual:identifier];
    if (self.albumDescription.length) valid=valid &&
        ([stored[(id)kCGImagePropertyTIFFDictionary][(id)kCGImagePropertyTIFFImageDescription] isEqual:self.albumDescription] ||
         [stored[(id)kCGImagePropertyIPTCDictionary][(id)kCGImagePropertyIPTCCaptionAbstract] isEqual:self.albumDescription]);
    for (NSString *dimension in @[(id)kCGImagePropertyPixelWidth,(id)kCGImagePropertyPixelHeight])
        if ([original[dimension] integerValue]>0) valid=valid && [stored[dimension] isEqual:original[dimension]];
    if (check) CFRelease(check);
    if (!valid) {
        [[NSFileManager defaultManager] removeItemAtURL:output error:nil];
        if (error) *error=DY778MediaError(7,@"实况照片配对标记写入失败，请重试"); return nil;
    }
    return output;
}

- (NSURL *)imageWithDescription:(NSURL *)source identifier:(NSString *)identifier error:(NSError **)error {
    if (identifier.length) return [self livePhotoImage:source identifier:identifier error:error];
    CGImageSourceRef reader=CGImageSourceCreateWithURL((__bridge CFURLRef)source,NULL);
    if(!reader || !CGImageSourceGetCount(reader)) {
        if(reader)CFRelease(reader); if(error)*error=DY778MediaError(6,@"图片无法读取"); return nil;
    }
    CFStringRef sourceType=CGImageSourceGetType(reader);
    if(!sourceType) { CFRelease(reader); if(error)*error=DY778MediaError(7,@"无法识别原画格式"); return nil; }
    CGMutableImageMetadataRef metadata=NULL;
    CGImageMetadataRef originalMetadata=CGImageSourceCopyMetadataAtIndex(reader,0,NULL);
    if(originalMetadata) { metadata=CGImageMetadataCreateMutableCopy(originalMetadata); CFRelease(originalMetadata); }
    else metadata=CGImageMetadataCreateMutable();
    BOOL metadataOK=metadata!=NULL;
    if(self.albumDescription.length && metadataOK) {
        BOOL written=NO;
        for(NSArray *pair in @[
            @[(id)kCGImagePropertyTIFFDictionary,(id)kCGImagePropertyTIFFImageDescription],
            @[(id)kCGImagePropertyIPTCDictionary,(id)kCGImagePropertyIPTCCaptionAbstract],
            @[(id)kCGImagePropertyExifDictionary,(id)kCGImagePropertyExifUserComment]])
            written=CGImageMetadataSetValueMatchingImageProperty(metadata,(__bridge CFStringRef)pair[0],(__bridge CFStringRef)pair[1],(__bridge CFStringRef)self.albumDescription) || written;
        metadataOK=metadataOK && written;
    }
    if(self.creationDate && metadataOK) {
        NSDateFormatter *formatter=[NSDateFormatter new]; formatter.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:0]; formatter.dateFormat=@"yyyy:MM:dd HH:mm:ss";
        (void)CGImageMetadataSetValueMatchingImageProperty(metadata,kCGImagePropertyExifDictionary,kCGImagePropertyExifDateTimeOriginal,(__bridge CFStringRef)[formatter stringFromDate:self.creationDate]);
    }
    UTType *type=[UTType typeWithIdentifier:(__bridge NSString *)sourceType];
    NSString *extension=type.preferredFilenameExtension ?: source.pathExtension.lowercaseString;
    NSURL *output=nil; BOOL copied=NO;
    if(metadataOK && extension.length) {
        output=[self.directory URLByAppendingPathComponent:[[NSUUID.UUID.UUIDString stringByAppendingString:@"."] stringByAppendingString:extension]];
        CGImageDestinationRef writer=CGImageDestinationCreateWithURL((__bridge CFURLRef)output,sourceType,CGImageSourceGetCount(reader),NULL);
        if(writer) {
            NSDictionary *options=@{(__bridge NSString *)kCGImageDestinationMetadata:(__bridge id)metadata,
                (__bridge NSString *)kCGImageDestinationMergeMetadata:@YES};
            CFErrorRef failure=NULL;
            copied=CGImageDestinationCopyImageSource(writer,reader,(__bridge CFDictionaryRef)options,&failure);
            if(failure)CFRelease(failure); CFRelease(writer);
        }
    }
    if(metadata)CFRelease(metadata); CFRelease(reader);
    NSDictionary *stored=nil;
    if(copied) {
        CGImageSourceRef check=CGImageSourceCreateWithURL((__bridge CFURLRef)output,NULL);
        if(check) { stored=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(check,0,NULL)); CFRelease(check); }
    }
    BOOL valid=copied;
    if(identifier.length) valid=valid && [stored[(id)kCGImagePropertyMakerAppleDictionary][@"17"] isEqual:identifier];
    if(self.albumDescription.length) valid=valid &&
        ([stored[(id)kCGImagePropertyIPTCDictionary][(id)kCGImagePropertyIPTCCaptionAbstract] isEqual:self.albumDescription] ||
         [stored[(id)kCGImagePropertyTIFFDictionary][(id)kCGImagePropertyTIFFImageDescription] isEqual:self.albumDescription]);
    if(self.creationDate) valid=valid && [stored[(id)kCGImagePropertyExifDictionary][(id)kCGImagePropertyExifDateTimeOriginal] isKindOfClass:NSString.class];
    if(!valid) {
        if(output) [[NSFileManager defaultManager] removeItemAtURL:output error:nil];
        if(error)*error=DY778MediaError(7,@"无法以原画格式写入或校验作品说明"); return nil;
    }
    return output;
}

- (NSURL *)frameFromVideo:(NSURL *)video error:(NSError **)error {
    AVAsset *asset=[AVURLAsset URLAssetWithURL:video options:nil]; AVAssetImageGenerator *generator=[AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
    generator.appliesPreferredTrackTransform=YES; generator.maximumSize=CGSizeMake(2048,2048); NSError *frameError=nil;
    CGImageRef frame=[generator copyCGImageAtTime:kCMTimeZero actualTime:NULL error:&frameError];
    if(!frame) { if(error)*error=frameError?:DY778MediaError(8,@"无法从实况生成封面"); return nil; }
    NSURL *output=[self.directory URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"jpg"]];
    CGImageDestinationRef destination=CGImageDestinationCreateWithURL((__bridge CFURLRef)output,CFSTR("public.jpeg"),1,NULL);
    if(destination) { CGImageDestinationAddImage(destination,frame,NULL); BOOL ok=CGImageDestinationFinalize(destination); CFRelease(destination); CGImageRelease(frame); if(ok)return output; }
    else CGImageRelease(frame);
    if(error)*error=DY778MediaError(9,@"无法生成实况封面"); return nil;
}

- (NSArray *)descriptionMetadata:(NSArray *)items {
    NSMutableArray *result=[NSMutableArray new]; for(AVMetadataItem *item in items) {
        BOOL old=[item.keySpace isEqual:AVMetadataKeySpaceQuickTimeMetadata] && [item.key isEqual:AVMetadataQuickTimeMetadataKeyDescription];
        if(!old)[result addObject:item];
    }
    if(self.albumDescription.length) { AVMutableMetadataItem *description=[AVMutableMetadataItem metadataItem]; description.keySpace=AVMetadataKeySpaceQuickTimeMetadata; description.key=AVMetadataQuickTimeMetadataKeyDescription; description.value=self.albumDescription; description.dataType=(__bridge NSString *)kCMMetadataBaseDataType_UTF8; [result addObject:description]; }
    if(self.creationDate) { AVMutableMetadataItem *date=[AVMutableMetadataItem metadataItem]; date.keySpace=AVMetadataKeySpaceQuickTimeMetadata; date.key=@"com.apple.quicktime.creationdate"; NSISO8601DateFormatter *formatter=[NSISO8601DateFormatter new]; date.value=[formatter stringFromDate:self.creationDate]; date.dataType=(__bridge NSString *)kCMMetadataBaseDataType_UTF8; [result addObject:date]; }
    return result;
}

- (NSURL *)videoWithDescription:(NSURL *)source error:(NSError **)error {
    if (!self.albumDescription.length && !self.creationDate) return source;
    AVURLAsset *asset=[AVURLAsset URLAssetWithURL:source options:nil];
    AVAssetExportSession *exporter=[AVAssetExportSession exportSessionWithAsset:asset presetName:AVAssetExportPresetPassthrough];
    if(!exporter) { if(error)*error=DY778MediaError(10,@"无法封装视频说明"); return nil; }
    NSURL *output=[self.directory URLByAppendingPathComponent:[[NSUUID.UUID.UUIDString stringByAppendingString:@"."] stringByAppendingString:@"mov"]];
    exporter.outputURL=output; exporter.outputFileType=AVFileTypeQuickTimeMovie; exporter.metadata=[self descriptionMetadata:asset.metadata];
    dispatch_semaphore_t sem=dispatch_semaphore_create(0); [exporter exportAsynchronouslyWithCompletionHandler:^{dispatch_semaphore_signal(sem);}];
    if(dispatch_semaphore_wait(sem,dispatch_time(DISPATCH_TIME_NOW,90*NSEC_PER_SEC)) || exporter.status!=AVAssetExportSessionStatusCompleted) {
        [exporter cancelExport]; [[NSFileManager defaultManager] removeItemAtURL:output error:nil];
        if(error)*error=exporter.error?:DY778MediaError(11,@"视频元数据写入失败"); return nil;
    }
    AVAsset *stored=[AVURLAsset URLAssetWithURL:output options:nil]; BOOL found=!self.albumDescription.length;
    for(AVMetadataItem *item in [stored metadataForFormat:AVMetadataFormatQuickTimeMetadata])
        if([item.key isEqual:AVMetadataQuickTimeMetadataKeyDescription] && [item.stringValue isEqual:self.albumDescription])found=YES;
    if(!found) { if(error)*error=DY778MediaError(11,@"视频说明未通过写入校验"); return nil; }
    return output;
}

- (BOOL)videoHasAudio:(NSURL *)source {
    return [[AVURLAsset URLAssetWithURL:source options:nil] tracksWithMediaType:AVMediaTypeAudio].count>0;
}

- (NSURL *)video:(NSURL *)source withAudio:(NSURL *)audio error:(NSError **)error {
    AVAsset *videoAsset=[AVURLAsset URLAssetWithURL:source options:nil];
    if ([videoAsset tracksWithMediaType:AVMediaTypeAudio].count) return source;
    AVAsset *audioAsset=[AVURLAsset URLAssetWithURL:audio options:nil];
    AVAssetTrack *videoTrack=[videoAsset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    AVAssetTrack *audioTrack=[audioAsset tracksWithMediaType:AVMediaTypeAudio].firstObject;
    if (!videoTrack || !audioTrack) { if (error) *error=DY778MediaError(30,@"日常作品音视频轨道无法读取"); return nil; }
    AVMutableComposition *composition=[AVMutableComposition composition];
    AVMutableCompositionTrack *picture=[composition addMutableTrackWithMediaType:AVMediaTypeVideo preferredTrackID:kCMPersistentTrackID_Invalid];
    AVMutableCompositionTrack *sound=[composition addMutableTrackWithMediaType:AVMediaTypeAudio preferredTrackID:kCMPersistentTrackID_Invalid];
    CMTime videoDuration=videoAsset.duration;
    CMTime audioDuration=CMTimeMinimum(videoDuration,audioAsset.duration);
    if (![picture insertTimeRange:CMTimeRangeMake(kCMTimeZero,videoDuration) ofTrack:videoTrack atTime:kCMTimeZero error:error] ||
        ![sound insertTimeRange:CMTimeRangeMake(kCMTimeZero,audioDuration) ofTrack:audioTrack atTime:kCMTimeZero error:error]) return nil;
    picture.preferredTransform=videoTrack.preferredTransform;
    AVAssetExportSession *exporter=[AVAssetExportSession exportSessionWithAsset:composition presetName:AVAssetExportPresetPassthrough];
    if (!exporter) { if (error) *error=DY778MediaError(31,@"日常作品音视频无法合并"); return nil; }
    NSURL *output=[self.directory URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"mov"]];
    exporter.outputURL=output; exporter.outputFileType=AVFileTypeQuickTimeMovie;
    dispatch_semaphore_t done=dispatch_semaphore_create(0);
    [exporter exportAsynchronouslyWithCompletionHandler:^{dispatch_semaphore_signal(done);}];
    BOOL finished=NO;
    for (NSUInteger tick=0;tick<900 && !self.cancelled;tick++)
        if (!dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/10))) { finished=YES; break; }
    if (!finished || exporter.status!=AVAssetExportSessionStatusCompleted) {
        [exporter cancelExport];
        if (error) *error=exporter.error ?: DY778MediaError(32,self.cancelled ? @"保存已停止" : @"日常作品音视频合并失败");
        return nil;
    }
    AVAsset *check=[AVURLAsset URLAssetWithURL:output options:nil];
    if (![check tracksWithMediaType:AVMediaTypeVideo].count || ![check tracksWithMediaType:AVMediaTypeAudio].count) {
        if (error) *error=DY778MediaError(33,@"合并文件缺少音视频轨道"); return nil;
    }
    return output;
}

- (NSURL *)pairedLiveVideo:(NSURL *)source identifier:(NSString *)identifier error:(NSError **)error {
    AVURLAsset *asset=[AVURLAsset URLAssetWithURL:source options:nil]; NSError *failure=nil;
    AVAssetReader *reader=[AVAssetReader assetReaderWithAsset:asset error:&failure];
    NSURL *output=[self.directory URLByAppendingPathComponent:[[NSUUID.UUID.UUIDString stringByAppendingString:@"."] stringByAppendingString:@"mov"]];
    AVAssetWriter *writer=reader?[AVAssetWriter assetWriterWithURL:output fileType:AVFileTypeQuickTimeMovie error:&failure]:nil;
    AVAssetTrack *picture=[asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    if(!reader || !writer || !picture || !CMTIME_IS_NUMERIC(picture.timeRange.duration) || CMTimeCompare(picture.timeRange.duration,kCMTimeZero)<=0) { if(error)*error=failure?:DY778MediaError(12,@"实况视频轨道无效"); return nil; }
    AVMutableMetadataItem *pair=[AVMutableMetadataItem metadataItem]; pair.keySpace=AVMetadataKeySpaceQuickTimeMetadata; pair.key=DY778LiveIdentifierKey; pair.value=identifier; pair.dataType=(__bridge NSString *)kCMMetadataBaseDataType_UTF8;
    writer.metadata=[self descriptionMetadata:@[pair]];
    NSMutableArray *pairs=[NSMutableArray new];
    for(AVAssetTrack *track in asset.tracks) if([track.mediaType isEqual:AVMediaTypeVideo] || [track.mediaType isEqual:AVMediaTypeAudio]) {
        AVAssetReaderTrackOutput *out=[AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:nil];
        CMFormatDescriptionRef hint=CFBridgingRetain(track.formatDescriptions.firstObject);
        AVAssetWriterInput *input=[[AVAssetWriterInput alloc] initWithMediaType:track.mediaType outputSettings:nil sourceFormatHint:hint];
        if(hint) CFRelease(hint); input.expectsMediaDataInRealTime=NO; if([track.mediaType isEqual:AVMediaTypeVideo])input.transform=track.preferredTransform;
        if (![reader canAddOutput:out] || ![writer canAddInput:input]) {
            if (error) *error=DY778MediaError(12,@"实况媒体轨道不受支持，请重新解析后重试"); return nil;
        }
        [reader addOutput:out]; [writer addInput:input]; [pairs addObject:@[out,input]];
    }
    NSArray *spec=@[@{(__bridge NSString *)kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier:[@"mdta/" stringByAppendingString:DY778StillTimeKey],(__bridge NSString *)kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType:(__bridge NSString *)kCMMetadataBaseDataType_SInt8}];
    CMFormatDescriptionRef format=NULL; OSStatus status=CMMetadataFormatDescriptionCreateWithMetadataSpecifications(kCFAllocatorDefault,kCMMetadataFormatType_Boxed,(__bridge CFArrayRef)spec,&format);
    AVAssetWriterInput *metadata=nil; AVAssetWriterInputMetadataAdaptor *adaptor=nil;
    if(status==noErr && format) { metadata=[[AVAssetWriterInput alloc]initWithMediaType:AVMediaTypeMetadata outputSettings:nil sourceFormatHint:format]; if([writer canAddInput:metadata]) { [writer addInput:metadata]; adaptor=[AVAssetWriterInputMetadataAdaptor assetWriterInputMetadataAdaptorWithAssetWriterInput:metadata]; } CFRelease(format); }
    if(!adaptor || !pairs.count || ![writer startWriting] || ![reader startReading]) { [writer cancelWriting]; if(error)*error=failure?:writer.error?:DY778MediaError(13,@"系统无法制作实况配对文件"); return nil; }
    CMTime start=CMTIME_IS_NUMERIC(picture.timeRange.start) ? picture.timeRange.start : kCMTimeZero;
    [writer startSessionAtSourceTime:start];
    AVMutableMetadataItem *still=[AVMutableMetadataItem metadataItem]; still.keySpace=AVMetadataKeySpaceQuickTimeMetadata; still.key=DY778StillTimeKey; still.value=@0; still.dataType=(__bridge NSString *)kCMMetadataBaseDataType_SInt8;
    CMTime duration=picture.minFrameDuration; if(!CMTIME_IS_NUMERIC(duration) || CMTimeCompare(duration,kCMTimeZero)<=0) duration=CMTimeMake(1,30);
    duration=CMTimeMinimum(duration,picture.timeRange.duration);
    dispatch_group_t group=dispatch_group_create(); __block NSError *appendError=nil;
    dispatch_group_enter(group); __block BOOL timeEnded=NO;
    [metadata requestMediaDataWhenReadyOnQueue:self.downloadQueue usingBlock:^{
        if(timeEnded || !metadata.readyForMoreMediaData)return;
        if(![adaptor appendTimedMetadataGroup:[[AVTimedMetadataGroup alloc]initWithItems:@[still] timeRange:CMTimeRangeMake(start,duration)]])
            appendError=writer.error?:DY778MediaError(14,@"实况关键帧标记写入失败");
        timeEnded=YES; [metadata markAsFinished]; dispatch_group_leave(group);
    }];
    for(NSArray *pairValue in pairs) {
        AVAssetReaderTrackOutput *out=pairValue[0]; AVAssetWriterInput *input=pairValue[1]; dispatch_group_enter(group); dispatch_queue_t q=self.downloadQueue;
        __block BOOL ended=NO;
        [input requestMediaDataWhenReadyOnQueue:q usingBlock:^{
            if(ended)return;
            while(input.readyForMoreMediaData && !self.cancelled) { CMSampleBufferRef buffer=[out copyNextSampleBuffer]; if(!buffer) { ended=YES; [input markAsFinished]; dispatch_group_leave(group); break; } BOOL ok=[input appendSampleBuffer:buffer]; CFRelease(buffer); if(!ok) { ended=YES; appendError=writer.error?:DY778MediaError(15,@"实况视频写入失败"); [reader cancelReading]; [writer cancelWriting]; [input markAsFinished]; dispatch_group_leave(group); break; } }
        }];
    }
    BOOL drained=NO;
    for (NSUInteger tick=0;tick<550 && !self.cancelled;tick++) {
        if (!dispatch_group_wait(group,dispatch_time(DISPATCH_TIME_NOW,200*NSEC_PER_MSEC))) { drained=YES; break; }
        if (reader.status==AVAssetReaderStatusFailed || reader.status==AVAssetReaderStatusCancelled || writer.status==AVAssetWriterStatusFailed) break;
    }
    if (!drained) {
        [reader cancelReading]; [writer cancelWriting];
        dispatch_sync(self.downloadQueue,^{});
        if (error) *error=appendError ?: reader.error ?: writer.error ?: DY778MediaError(16,self.cancelled ? @"实况保存已停止" : @"实况配对处理超时，请重试"); return nil;
    }
    if(appendError || reader.status==AVAssetReaderStatusFailed) { [reader cancelReading]; [writer cancelWriting]; if(error)*error=appendError?:reader.error; return nil; }
    dispatch_semaphore_t sem=dispatch_semaphore_create(0); [writer finishWritingWithCompletionHandler:^{dispatch_semaphore_signal(sem);}];
    if(dispatch_semaphore_wait(sem,dispatch_time(DISPATCH_TIME_NOW,25*NSEC_PER_SEC)) || writer.status!=AVAssetWriterStatusCompleted) { [writer cancelWriting]; if(error)*error=writer.error?:DY778MediaError(17,@"实况文件完成失败"); return nil; }
    AVAsset *stored=[AVURLAsset URLAssetWithURL:output options:nil]; BOOL paired=NO,described=!self.albumDescription.length;
    for(AVMetadataItem *item in [stored metadataForFormat:AVMetadataFormatQuickTimeMetadata]) {
        if([item.key isEqual:DY778LiveIdentifierKey] && [item.stringValue isEqual:identifier])paired=YES;
        if([item.key isEqual:AVMetadataQuickTimeMetadataKeyDescription] && [item.stringValue isEqual:self.albumDescription])described=YES;
    }
    if(!paired || !described || ![stored tracksWithMediaType:AVMediaTypeVideo].count || ![stored tracksWithMediaType:AVMediaTypeMetadata].count) {
        if(error)*error=DY778MediaError(17,@"实况配对或说明未通过写入校验"); return nil;
    }
    return output;
}

- (BOOL)validateLivePhoto:(NSURL *)photo video:(NSURL *)video error:(NSError **)error {
    dispatch_semaphore_t semaphore=dispatch_semaphore_create(0);
    NSObject *lock=[NSObject new]; __block BOOL valid=NO,finished=NO; __block NSError *failure=nil;
    PHLivePhotoRequestID request=[PHLivePhoto requestLivePhotoWithResourceFileURLs:@[photo,video] placeholderImage:nil targetSize:CGSizeMake(32,32)
        contentMode:PHImageContentModeAspectFit resultHandler:^(PHLivePhoto *livePhoto,NSDictionary *info) {
        @synchronized (lock) {
            if (finished || [info[PHLivePhotoInfoIsDegradedKey] boolValue]) return;
            valid=livePhoto!=nil && !info[PHLivePhotoInfoErrorKey] && ![info[PHLivePhotoInfoCancelledKey] boolValue];
            failure=info[PHLivePhotoInfoErrorKey]; finished=YES;
        }
        dispatch_semaphore_signal(semaphore);
    }];
    BOOL signaled=NO;
    for (NSUInteger tick=0;tick<150 && !self.cancelled;tick++)
        if (!dispatch_semaphore_wait(semaphore,dispatch_time(DISPATCH_TIME_NOW,200*NSEC_PER_MSEC))) { signaled=YES; break; }
    if (!signaled) { @synchronized (lock) { finished=YES; valid=NO; } [PHLivePhoto cancelLivePhotoRequestWithRequestID:request]; }
    @synchronized (lock) {
        if (!valid && error) *error=DY778MediaError(19,self.cancelled ? @"实况保存已停止" :
            (failure ? [NSString stringWithFormat:@"实况配对校验失败（%ld），未保存静态封面，请重新解析后重试",(long)failure.code] : @"实况配对校验失败，未保存静态封面，请重新解析后重试"));
        return valid;
    }
}

- (BOOL)writePhoto:(NSURL *)photo live:(BOOL)live video:(NSURL *)video error:(NSError **)error {
    if(self.cancelled) { if(error)*error=[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]; return NO; }
    if(live && ![PHAssetCreationRequest supportsAssetResourceTypes:@[@(PHAssetResourceTypePhoto),@(PHAssetResourceTypePairedVideo)]]) {
        if(error)*error=DY778MediaError(18,@"当前系统不支持实况照片"); return NO;
    }
    if (live && ![self validateLivePhoto:photo video:video error:error]) return NO;
    if (self.cancelled) { if (error) *error=DY778MediaError(20,@"保存已停止"); return NO; }
    __block NSError *failure=nil; __block BOOL success=NO;
    BOOL committed=[[PHPhotoLibrary sharedPhotoLibrary] performChangesAndWait:^{
        PHAssetCreationRequest *request=[PHAssetCreationRequest creationRequestForAsset];
        if(self.creationDate) request.creationDate=self.creationDate;
        if(live) {
            PHAssetResourceCreationOptions *photoOptions=[PHAssetResourceCreationOptions new];
            photoOptions.uniformTypeIdentifier=@"public.jpeg";
            PHAssetResourceCreationOptions *videoOptions=[PHAssetResourceCreationOptions new];
            videoOptions.uniformTypeIdentifier=@"com.apple.quicktime-movie";
            [request addResourceWithType:PHAssetResourceTypePhoto fileURL:photo options:photoOptions];
            [request addResourceWithType:PHAssetResourceTypePairedVideo fileURL:video options:videoOptions];
        } else {
            NSString *ext=photo.pathExtension.lowercaseString; PHAssetResourceType type=[@[@"mp4",@"mov",@"m4v"] containsObject:ext]?PHAssetResourceTypeVideo:PHAssetResourceTypePhoto;
            PHAssetResourceCreationOptions *options=[PHAssetResourceCreationOptions new]; options.shouldMoveFile=YES;
            [request addResourceWithType:type fileURL:photo options:options];
        }
        success=YES;
    } error:&failure];
    if(error)*error=failure; return committed && success && !failure;
}

- (void)next {
    if(self.cancelled || self.position>=self.items.count) { [self finish]; return; }
    NSDictionary *item=self.items[self.position]; NSString *kind=DY778MediaString(item[@"kind"]);
    NSUInteger shown=self.position+1,total=self.items.count;
    self.activeFraction=0;
    [self emitPhase:[NSString stringWithFormat:@"下载 %lu/%lu · 0%%",(unsigned long)shown,(unsigned long)total] fraction:0];
    NSError *error=nil; BOOL saved=NO,description=NO; NSString *imageURL=DY778MediaString(item[@"imageURL"]),*videoURL=DY778MediaString(item[@"videoURL"]);
    if([kind isEqual:@"image"]) {
        NSURL *source=[self download:imageURL label:@"图片" error:&error]; NSURL *prepared=source? [self imageWithDescription:source identifier:nil error:&error]:nil;
        description=prepared!=nil; if(!prepared) prepared=source;
        saved=prepared && !self.cancelled && [self writePhoto:prepared live:NO video:nil error:&error];
    } else if([kind isEqual:@"live"]) {
        NSURL *video=videoURL.length?[self download:videoURL label:@"实况视频" error:&error]:nil;
        NSError *photoError=nil; NSURL *photo=imageURL.length?[self download:imageURL label:@"实况封面" error:&photoError]:nil;
        if(!photo && photoError) error=photoError;
        if(!photo && video) { photo=[self frameFromVideo:video error:&error]; if(photo)error=nil; }
        NSString *identifier=NSUUID.UUID.UUIDString;
        NSURL *pairedPhoto=photo?[self imageWithDescription:photo identifier:identifier error:&error]:nil;
        NSURL *pairedVideo=pairedPhoto && video?[self pairedLiveVideo:video identifier:identifier error:&error]:nil;
        if(pairedPhoto && pairedVideo) { description=YES; saved=[self writePhoto:pairedPhoto live:YES video:pairedVideo error:&error]; }
        if (!saved && !error) error=DY778MediaError(19,@"缺少实况视频资源，未保存静态封面，请重新解析后重试");
    } else {
        NSURL *source=[self download:videoURL label:@"视频" error:&error];
        NSString *audioURL=DY778MediaString(item[@"audioURL"]);
        if (source && audioURL.length && !self.cancelled && ![self videoHasAudio:source]) {
            NSURL *audio=[self download:audioURL label:@"日常音轨" error:&error];
            source=audio && !self.cancelled ? [self video:source withAudio:audio error:&error] : nil;
        }
        NSURL *prepared=source && !self.cancelled ? [self videoWithDescription:source error:&error] : nil;
        description=prepared!=nil; if(!prepared) prepared=source;
        saved=prepared && !self.cancelled && [self writePhoto:prepared live:NO video:nil error:&error];
    }
    if(saved) { self.saved++; if(description && self.albumDescription.length)self.descriptionWritten++; else if(self.albumDescription.length)self.descriptionMissed++; if([kind isEqual:@"live"])self.liveSaved++; }
    else { self.failed++; if(self.errors.count<8) [self.errors addObject:[NSString stringWithFormat:@"%@：%@",item[@"label"]?:@"媒体",error.localizedDescription?:@"保存失败"]]; }
    if(error && saved && self.errors.count<8) [self.errors addObject:[NSString stringWithFormat:@"%@：%@",item[@"label"]?:@"媒体",error.localizedDescription]];
    for(NSURL *file in [[NSFileManager defaultManager] contentsOfDirectoryAtURL:self.directory includingPropertiesForKeys:nil options:0 error:nil])
        [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
    self.position++; dispatch_async(self.queue,^{[self next];});
}
@end
