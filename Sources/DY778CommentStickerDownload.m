// 项目许可见 LICENSE，第三方声明见 NOTICE。
// 评论区表情/动图下载：长按评论里的表情、动图或图片，弹出下载按钮，
// 优先取 animateURL / originURLList 等原始（无水印）链接，下载原文件存入相册，保留 GIF 动画。
#import "DY778CommentStickerDownload.h"
#import "DY778Core.h"
#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>

static char DY778CSDAttachedKey;
static NSTimer *DY778CSDTimer;
static BOOL DY778CSDScanning;
static BOOL DY778CSDBusy;

static dispatch_queue_t DY778CSDQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.dy778.comment-sticker-download", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}
static void DY778CSDToast(NSString *message) {
    dispatch_async(dispatch_get_main_queue(), ^{ DY778Toast(message); });
}
static void DY778CSDSuccessToast(NSString *message) {
    dispatch_async(dispatch_get_main_queue(), ^{ DY778SuccessToast(message); });
}
static BOOL DY778CSDBeginWork(void) {
    @synchronized ([NSObject class]) {
        if (DY778CSDBusy) return NO;
        DY778CSDBusy = YES;
        return YES;
    }
}
static void DY778CSDEndWork(void) {
    @synchronized ([NSObject class]) { DY778CSDBusy = NO; }
}

static void DY778CSDLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void DY778CSDLog(NSString *format, ...) {
    va_list args; va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"[DY778][CommentSticker] %@", message);
}

// ---------- URL 候选评分：原始/动图优先，水印/预览/头像降权 ----------
static NSInteger DY778CSDURLScore(NSString *url, NSString *key) {
    if (!url.length) return NSIntegerMin;
    NSString *lower = url.lowercaseString;
    if (![lower hasPrefix:@"http://"] && ![lower hasPrefix:@"https://"]) return NSIntegerMin;
    NSString *k = key.lowercaseString ?: @"";
    NSInteger score = 0;
    // 键名权重：动图原图 > 原图列表 > 普通图 > 预览
    if ([k containsString:@"animate"]) score += 120;
    else if ([k containsString:@"origin"]) score += 110;
    else if ([k containsString:@"original"]) score += 105;
    else if ([k containsString:@"gif"] || [k containsString:@"giphy"]) score += 90;
    else if ([k containsString:@"sticker"] || [k containsString:@"emoji"]) score += 70;
    else if ([k containsString:@"urllist"] || [k containsString:@"url_list"]) score += 60;
    else if ([k containsString:@"image"] || [k containsString:@"photo"] || [k containsString:@"pic"]) score += 40;
    else if ([k isEqualToString:@"url"] || [k containsString:@"download"]) score += 30;
    if ([k containsString:@"preview"] || [k containsString:@"thumb"] || [k containsString:@"cover"] ||
        [k containsString:@"displayicon"] || [k containsString:@"avatar"] || [k containsString:@"icon"]) score -= 90;
    // 链接本身
    NSString *path = [[NSURL URLWithString:url] path].lowercaseString ?: lower;
    if ([path hasSuffix:@".gif"]) score += 80;
    else if ([path hasSuffix:@".webp"]) score += 45;
    else if ([path hasSuffix:@".png"]) score += 35;
    else if ([path hasSuffix:@".jpg"] || [path hasSuffix:@".jpeg"]) score += 25;
    else if ([path hasSuffix:@".mp4"] || [path hasSuffix:@".mov"]) score -= 60; // 表情的视频版不优先
    if ([lower containsString:@"sticker"] || [lower containsString:@"emoji"] || [lower containsString:@"giphy"]) score += 25;
    if ([lower containsString:@"watermark"] || [lower containsString:@"water_mark"] || [lower containsString:@"_wm"] ||
        [lower containsString:@"logo="] || [lower containsString:@"preview"] || [lower containsString:@"thumbnail"] ||
        [lower containsString:@"avatar"] || [lower containsString:@"crop"]) score -= 110;
    // 尺寸参数越大越接近原图
    for (NSString *marker in @[@"w=", @"width=", @"x-oss-process=image/resize,w_"]) {
        NSRange range = [lower rangeOfString:marker];
        if (range.location != NSNotFound) {
            NSInteger value = [[lower substringFromIndex:NSMaxRange(range)] integerValue];
            if (value >= 720) score += 20; else if (value > 0 && value <= 200) score -= 25;
        }
    }
    return score;
}

@interface DY778CSDCandidate : NSObject
@property(nonatomic, copy) NSString *url;
@property(nonatomic, copy) NSString *key;
@property(nonatomic) NSInteger score;
@end
@implementation DY778CSDCandidate
@end

// ---------- 从视图/模型图里深挖链接 ----------
static void DY778CSDCollect(id object, NSString *key, NSUInteger depth,
                            NSMutableSet *visited, NSMutableArray<DY778CSDCandidate *> *out, NSUInteger *budget) {
    if (!object || object == NSNull.null || depth > 5 || *budget == 0) return;
    (*budget)--;
    @try {
        if ([object isKindOfClass:NSString.class] || [object isKindOfClass:NSURL.class]) {
            NSString *url = [object isKindOfClass:NSURL.class] ? [(NSURL *)object absoluteString] : (NSString *)object;
            NSInteger score = DY778CSDURLScore(url, key);
            if (score > NSIntegerMin / 2) {
                for (DY778CSDCandidate *existing in out)
                    if ([existing.url isEqualToString:url]) { existing.score = MAX(existing.score, score); return; }
                DY778CSDCandidate *candidate = [DY778CSDCandidate new];
                candidate.url = url; candidate.key = key ?: @""; candidate.score = score;
                [out addObject:candidate];
            }
            return;
        }
        NSValue *identity = [NSValue valueWithNonretainedObject:object];
        if ([visited containsObject:identity]) return;
        [visited addObject:identity];
        if ([object isKindOfClass:NSDictionary.class]) {
            for (id dictKey in [(NSDictionary *)object allKeys]) {
                if (![dictKey isKindOfClass:NSString.class]) continue;
                DY778CSDCollect(((NSDictionary *)object)[dictKey], dictKey, depth + 1, visited, out, budget);
                if (*budget == 0) return;
            }
            return;
        }
        if ([object isKindOfClass:NSArray.class] || [object isKindOfClass:NSSet.class]) {
            NSUInteger count = 0;
            for (id item in (id<NSFastEnumeration>)object) {
                if (++count > 24) break;
                DY778CSDCollect(item, key, depth + 1, visited, out, budget);
                if (*budget == 0) return;
            }
            return;
        }
        if ([object isKindOfClass:NSData.class] || [object isKindOfClass:NSNumber.class] ||
            [object isKindOfClass:NSDate.class] || [object isKindOfClass:UIImage.class]) return;
        BOOL isView = [object isKindOfClass:UIView.class];
        // 已知字段优先（动图/原图在前）
        static NSArray<NSString *> *keys;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            keys = @[@"animateURL", @"animate_url", @"originURLList", @"origin_url_list", @"originalURL",
                     @"gifURL", @"giphyURL", @"giphy_url", @"stickerURL", @"emojiURL",
                     @"urlList", @"url_list", @"URLList", @"downloadURLList", @"imageURL", @"image_url",
                     @"url", @"URL", @"sticker", @"emoji", @"giphy", @"image", @"imageModel", @"photo",
                     @"model", @"viewModel", @"viewmodel", @"commentModel", @"data", @"content",
                     @"attachment", @"media", @"resource", @"displayIconURL", @"previewURL", @"coverURL"];
        });
        for (NSString *candidateKey in keys) {
            id value = DY778Read(object, candidateKey);
            if (value && value != object)
                DY778CSDCollect(value, candidateKey, depth + 1, visited, out, budget);
            if (*budget == 0) return;
        }
        if (isView) return; // 视图不挖 ivar，避免顺着视图树爆炸；模型对象才挖
        // 模型对象：挖对象型 ivar（只读 @ 编码，防标量野指针）
        for (Class cls = object_getClass(object); cls && cls != NSObject.class; cls = class_getSuperclass(cls)) {
            unsigned int count = 0;
            Ivar *ivars = class_copyIvarList(cls, &count);
            for (unsigned int i = 0; i < count; i++) {
                const char *encoding = ivar_getTypeEncoding(ivars[i]);
                if (!encoding || encoding[0] != '@') continue;
                NSString *name = [NSString stringWithUTF8String:ivar_getName(ivars[i]) ?: ""];
                NSString *lower = name.lowercaseString;
                if ([lower containsString:@"delegate"] || [lower containsString:@"controller"] ||
                    [lower containsString:@"window"] || [lower containsString:@"superview"] ||
                    [lower containsString:@"subview"] || [lower containsString:@"layer"] ||
                    [lower containsString:@"user"] || [lower containsString:@"author"] ||
                    [lower containsString:@"avatar"]) continue;
                id value = object_getIvar(object, ivars[i]);
                if (value && value != object)
                    DY778CSDCollect(value, name, depth + 1, visited, out, budget);
                if (*budget == 0) break;
            }
            free(ivars);
            if (*budget == 0) return;
            NSString *className = NSStringFromClass(cls);
            if ([className hasPrefix:@"NS"] || [className hasPrefix:@"UI"]) break;
        }
    } @catch (__unused NSException *exception) {
    }
}

static NSArray<DY778CSDCandidate *> *DY778CSDCandidatesForView(UIView *view) {
    NSMutableArray<DY778CSDCandidate *> *out = [NSMutableArray array];
    NSMutableSet *visited = [NSMutableSet set];
    NSUInteger budget = 900;
    @try {
        // 本体 + 子视图（图片视图常嵌在表情容器里）
        NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:view];
        for (NSUInteger i = 0; i < queue.count && i < 40; i++) {
            UIView *node = queue[i];
            DY778CSDCollect(node, @"view", 0, visited, out, &budget);
            for (UIView *child in node.subviews) if (queue.count < 40) [queue addObject:child];
        }
        // 祖先（cell / 组件）上的模型
        UIView *ancestor = view.superview;
        for (NSUInteger level = 0; ancestor && level < 9; level++, ancestor = ancestor.superview) {
            DY778CSDCollect(ancestor, @"ancestor", 0, visited, out, &budget);
            if (budget == 0) break;
        }
    } @catch (__unused NSException *exception) {
    }
    [out sortUsingComparator:^NSComparisonResult(DY778CSDCandidate *a, DY778CSDCandidate *b) {
        return a.score > b.score ? NSOrderedAscending : (a.score < b.score ? NSOrderedDescending : NSOrderedSame);
    }];
    return out;
}

// ---------- 保存 ----------
static NSString *DY778CSDExtensionForData(NSData *data, NSString *url) {
    const unsigned char *bytes = data.bytes;
    if (data.length >= 6 && memcmp(bytes, "GIF8", 4) == 0) return @"gif";
    if (data.length >= 8 && memcmp(bytes, "\x89PNG", 4) == 0) return @"png";
    if (data.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return @"jpg";
    if (data.length >= 12 && memcmp(bytes, "RIFF", 4) == 0 && memcmp(bytes + 8, "WEBP", 4) == 0) return @"webp";
    NSString *ext = [NSURL URLWithString:url].pathExtension.lowercaseString;
    return [@[@"gif", @"png", @"jpg", @"jpeg", @"webp"] containsObject:ext] ? ext : nil;
}

// 保存全程背景執行：授權回調、寫臨時檔、PHPhotoLibrary 都唔佔主線程；主線程只出 toast。
// 呼叫前必須已 DY778CSDBeginWork，呢度負責 EndWork。
static void DY778CSDSaveDataToPhotos(NSData *data, NSString *extension, NSString *label) {
    NSString *uti = [extension isEqualToString:@"gif"] ? @"com.compuserve.gif" :
                    [extension isEqualToString:@"png"] ? @"public.png" :
                    [extension isEqualToString:@"webp"] ? @"org.webmproject.webp" : @"public.jpeg";
    dispatch_async(DY778CSDQueue(), ^{
        __block BOOL finished = NO;
        // 看門狗：相簿保存 20 秒未回就提示，唔好令用戶以為卡死（保存本身仍可能完成）
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20 * NSEC_PER_SEC)), DY778CSDQueue(), ^{
            if (!finished) DY778CSDToast(@"保存較慢，請稍等，唔好重複點");
        });
        [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
            dispatch_async(DY778CSDQueue(), ^{
                if (status != PHAuthorizationStatusAuthorized && status != PHAuthorizationStatusLimited) {
                    finished = YES; DY778CSDEndWork();
                    DY778CSDToast(@"保存失败：请允许添加照片到相册");
                    DY778CSDLog(@"photo authorization denied status=%ld", (long)status);
                    return;
                }
                NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                    [NSString stringWithFormat:@"DY778-sticker-%@.%@", NSUUID.UUID.UUIDString, extension]];
                NSError *error = nil;
                if (![data writeToFile:path options:NSDataWritingAtomic error:&error]) {
                    finished = YES; DY778CSDEndWork();
                    DY778CSDToast(@"保存失败：寫入臨時文件出錯");
                    DY778CSDLog(@"temp write failed %@", error.localizedDescription);
                    return;
                }
                [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                    PHAssetCreationRequest *request = [PHAssetCreationRequest creationRequestForAsset];
                    PHAssetResourceCreationOptions *options = [PHAssetResourceCreationOptions new];
                    options.uniformTypeIdentifier = uti;
                    options.shouldMoveFile = YES;
                    [request addResourceWithType:PHAssetResourceTypePhoto
                                         fileURL:[NSURL fileURLWithPath:path] options:options];
                } completionHandler:^(BOOL success, NSError *saveError) {
                    dispatch_async(DY778CSDQueue(), ^{
                        finished = YES; DY778CSDEndWork();
                        if (success) {
                            DY778CSDSuccessToast([NSString stringWithFormat:@"%@已保存到相册", label]);
                            DY778CSDLog(@"saved %@ ext=%@ bytes=%lu", label, extension, (unsigned long)data.length);
                        } else {
                            DY778CSDToast([NSString stringWithFormat:@"保存失敗：%@", saveError.localizedDescription ?: @"相册拒绝"]);
                            DY778CSDLog(@"photo save failed %@", saveError.localizedDescription);
                        }
                        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
                    });
                }];
            });
        }];
    });
}

static void DY778CSDDownloadCandidate(DY778CSDCandidate *candidate) {
    NSURL *url = [NSURL URLWithString:candidate.url];
    if (!url) { DY778CSDToast(@"下载链接无效"); return; }
    if (!DY778CSDBeginWork()) { DY778CSDToast(@"正在下載/保存，請稍等"); return; }
    DY778CSDToast(@"正在下载原图…");
    DY778CSDLog(@"download key=%@ score=%ld host=%@ path=%@", candidate.key, (long)candidate.score,
                url.host ?: @"", url.path ?: @"");
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
        cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20];
    [request setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15"
   forHTTPHeaderField:@"User-Agent"];
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.timeoutIntervalForRequest = 20;
    config.timeoutIntervalForResource = 30;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config];
    [[session dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            // 處理同保存全部去背景隊列，唔好喺主線程驗格式/寫檔
            dispatch_async(DY778CSDQueue(), ^{
                NSInteger status = [(NSHTTPURLResponse *)response statusCode];
                if (data.length > 30 * 1024 * 1024) {
                    DY778CSDEndWork();
                    DY778CSDToast(@"下載失敗：文件太大");
                    DY778CSDLog(@"download too large bytes=%lu", (unsigned long)data.length);
                    return;
                }
                NSString *extension = data.length ? DY778CSDExtensionForData(data, candidate.url) : nil;
                if (error || status >= 400 || !extension) {
                    DY778CSDEndWork();
                    DY778CSDToast(error.code == NSURLErrorTimedOut ? @"下載超時，請再試" : @"下载失败，链接可能已过期");
                    DY778CSDLog(@"download failed status=%ld error=%@ bytes=%lu",
                                (long)status, error.localizedDescription, (unsigned long)data.length);
                    return;
                }
                BOOL animated = [extension isEqualToString:@"gif"] ||
                    ([extension isEqualToString:@"webp"] && data.length > 32 &&
                     [data rangeOfData:[@"ANIM" dataUsingEncoding:NSASCIIStringEncoding]
                               options:0 range:NSMakeRange(0, MIN(data.length, (NSUInteger)4096))].location != NSNotFound);
                DY778CSDSaveDataToPhotos(data, extension, animated ? @"动图" : @"表情/图片");
            });
            [session finishTasksAndInvalidate];
        }] resume];
}

// 当前显示图兜底：只可喺背景隊列叫（GIF 編碼/PNG 壓縮好食 CPU，喺主線程會卡死成個界面）
static NSData *DY778CSDDisplayedImageData(UIImage *image, NSString **extension) {
    if (!image) return nil;
    @try {
        if (image.images.count > 1) {
            // 幀數封頂：太多幀抽稀，防編碼食爆 CPU/記憶體
            NSUInteger totalFrames = image.images.count;
            NSUInteger stride = totalFrames > 180 ? (totalFrames + 179) / 180 : 1;
            NSUInteger frameCount = (totalFrames + stride - 1) / stride;
            NSMutableData *data = [NSMutableData data];
            CGImageDestinationRef destination = CGImageDestinationCreateWithData(
                (__bridge CFMutableDataRef)data, CFSTR("com.compuserve.gif"), frameCount, NULL);
            if (!destination) return nil;
            NSDictionary *gifProperties = @{(__bridge NSString *)kCGImagePropertyGIFDictionary:
                @{(__bridge NSString *)kCGImagePropertyGIFLoopCount: @0}};
            CGImageDestinationSetProperties(destination, (__bridge CFDictionaryRef)gifProperties);
            NSTimeInterval frameDuration = image.duration > 0 ? image.duration / frameCount : 0.1;
            NSDictionary *frameProperties = @{(__bridge NSString *)kCGImagePropertyGIFDictionary:
                @{(__bridge NSString *)kCGImagePropertyGIFDelayTime: @(MAX(frameDuration, 0.02))}};
            for (NSUInteger i = 0; i < totalFrames; i += stride) {
                UIImage *frame = image.images[i];
                if (frame.CGImage)
                    CGImageDestinationAddImage(destination, frame.CGImage, (__bridge CFDictionaryRef)frameProperties);
            }
            BOOL ok = CGImageDestinationFinalize(destination);
            CFRelease(destination);
            if (ok && data.length) { *extension = @"gif"; return data; }
            return nil;
        }
        NSData *png = UIImagePNGRepresentation(image);
        if (png.length) *extension = @"png";
        return png;
    } @catch (__unused NSException *exception) { return nil; }
}

static UIImage *DY778CSDFindDisplayedImage(UIView *view) {
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:view];
    for (NSUInteger i = 0; i < queue.count && i < 40; i++) {
        UIView *node = queue[i];
        if ([node isKindOfClass:UIImageView.class] && ((UIImageView *)node).image)
            return ((UIImageView *)node).image;
        for (UIView *child in node.subviews) if (queue.count < 40) [queue addObject:child];
    }
    return nil;
}

// ---------- 长按菜单 ----------
@interface DY778CSDTarget : NSObject <UIGestureRecognizerDelegate>
@end
@implementation DY778CSDTarget
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES; // 不挡原生评论长按菜单
}
- (void)longPressed:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    if (!DY778Bool(@"comments.stickerDownload")) return;
    UIView *view = gesture.view;
    if (!view.window) return;
    @try {
        NSArray<DY778CSDCandidate *> *candidates = DY778CSDCandidatesForView(view);
        DY778CSDCandidate *best = candidates.firstObject;
        UIImage *displayed = DY778CSDFindDisplayedImage(view);
        DY778CSDLog(@"long press view=%@ candidates=%lu bestKey=%@ bestScore=%ld displayed=%@",
                    NSStringFromClass(view.class), (unsigned long)candidates.count,
                    best.key ?: @"-", (long)(best ? best.score : 0), displayed ? @"yes" : @"no");
        if (!best && !displayed) { DY778Toast(@"未找到可下载的表情/动图"); return; }
        BOOL watermarkRisk = best && best.score < 0;
        NSString *title = best ? (watermarkRisk ? @"只找到预览图（可能带水印/低清）" : @"下载表情/动图（无水印原图）")
                               : @"下载当前显示图";
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title message:nil
            preferredStyle:UIAlertControllerStyleActionSheet];
        if (best) {
            [sheet addAction:[UIAlertAction actionWithTitle:@"⬇ 下载到相册" style:UIAlertActionStyleDefault
                handler:^(__unused UIAlertAction *action) {
                    [sheet dismissViewControllerAnimated:YES completion:nil];
                    // 唔靠 dismiss 回調（點 action 本身已在收起，回調未必嚟）：等選單收起先開始
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
                                   dispatch_get_main_queue(), ^{ DY778CSDDownloadCandidate(best); });
                }]];
            [sheet addAction:[UIAlertAction actionWithTitle:@"复制原图链接" style:UIAlertActionStyleDefault
                handler:^(__unused UIAlertAction *action) {
                    UIPasteboard.generalPasteboard.string = best.url;
                    DY778SuccessToast(@"原图链接已复制");
                }]];
        }
        if (displayed) {
            [sheet addAction:[UIAlertAction actionWithTitle:best ? @"保存当前显示图" : @"⬇ 保存到相册"
                style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
                    // 先收起選單，再喺背景編碼+保存；主線程唔做任何重活，唔會卡死
                    [sheet dismissViewControllerAnimated:YES completion:nil];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
                                   dispatch_get_main_queue(), ^{
                        if (!DY778CSDBeginWork()) { DY778CSDToast(@"正在下載/保存，請稍等"); return; }
                        DY778CSDToast(@"正在保存…");
                        dispatch_async(DY778CSDQueue(), ^{
                            NSString *extension = nil;
                            NSData *data = DY778CSDDisplayedImageData(displayed, &extension);
                            if (data.length && extension) DY778CSDSaveDataToPhotos(data, extension, @"表情/图片");
                            else { DY778CSDEndWork(); DY778CSDToast(@"当前显示图无法导出"); }
                        });
                    });
                }]];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        sheet.popoverPresentationController.sourceView = view;
        sheet.popoverPresentationController.sourceRect = view.bounds;
        UIViewController *top = DY778TopController();
        if (top && !top.presentedViewController) [top presentViewController:sheet animated:YES completion:nil];
        else DY778CSDLog(@"no presenter for download sheet");
    } @catch (NSException *exception) {
        DY778CSDLog(@"long press exception %@", exception.reason);
    }
}
@end

static DY778CSDTarget *DY778CSDSharedTarget(void) {
    static DY778CSDTarget *target;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ target = [DY778CSDTarget new]; });
    return target;
}

// ---------- 扫描评论区并挂长按 ----------
static BOOL DY778CSDClassContains(UIView *view, NSArray<NSString *> *words) {
    NSString *name = NSStringFromClass(view.class);
    for (NSString *word in words) if ([name containsString:word]) return YES;
    return NO;
}

static BOOL DY778CSDInCommentArea(UIView *view) {
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview) {
        NSString *name = NSStringFromClass(ancestor.class);
        if ([name containsString:@"Comment"] || [name containsString:@"comment"]) return YES;
    }
    return NO;
}

static BOOL DY778CSDIsCandidateView(UIView *view) {
    CGSize size = view.bounds.size;
    if (size.width < 44 || size.height < 44) return NO;          // 头像/小图标不挂
    if (size.width > 340 || size.height > 420) return NO;        // 整屏图不挂
    if (view.hidden || view.alpha < 0.05 || !view.window) return NO;
    NSString *label = view.accessibilityLabel ?: @"";
    if ([label containsString:@"头像"] || [label.lowercaseString containsString:@"avatar"]) return NO;
    if (DY778CSDClassContains(view, @[@"Avatar", @"avatar"])) return NO;
    BOOL stickerClass = DY778CSDClassContains(view, @[@"Sticker", @"sticker", @"Emoji", @"emoji", @"Giphy", @"giphy", @"Emoticon"]);
    BOOL imageView = [view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image != nil;
    if (!stickerClass && !imageView) return NO;
    if (!stickerClass && !DY778CSDInCommentArea(view)) return NO; // 普通图片只限评论区
    return YES;
}

static void DY778CSDScan(void) {
    if (DY778CSDScanning || !DY778Bool(@"comments.stickerDownload")) return;
    UIWindow *window = DY778ActiveWindow();
    if (!window || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    DY778CSDScanning = YES;
    @try {
        NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:window];
        NSUInteger attached = 0;
        for (NSUInteger i = 0; i < queue.count && i < 2600; i++) {
            UIView *node = queue[i];
            for (UIView *child in node.subviews) if (queue.count < 2600) [queue addObject:child];
            if (objc_getAssociatedObject(node, &DY778CSDAttachedKey)) continue;
            if (!DY778CSDIsCandidateView(node)) continue;
            UILongPressGestureRecognizer *gesture = [[UILongPressGestureRecognizer alloc]
                initWithTarget:DY778CSDSharedTarget() action:@selector(longPressed:)];
            gesture.minimumPressDuration = 0.45;
            gesture.cancelsTouchesInView = NO;
            gesture.delegate = DY778CSDSharedTarget();
            [node addGestureRecognizer:gesture];
            node.userInteractionEnabled = YES;
            objc_setAssociatedObject(node, &DY778CSDAttachedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            attached++;
        }
        if (attached) DY778CSDLog(@"attached long-press to %lu comment sticker/image views", (unsigned long)attached);
    } @catch (NSException *exception) {
        DY778CSDLog(@"scan exception %@", exception.reason);
    }
    DY778CSDScanning = NO;
}

void DY778InstallCommentStickerDownload(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            DY778CSDTimer = [NSTimer scheduledTimerWithTimeInterval:1.6 repeats:YES
                block:^(__unused NSTimer *timer) { DY778CSDScan(); }];
            DY778CSDLog(@"installed (long-press comment sticker/GIF to download, original/no-watermark first)");
        });
    });
}
