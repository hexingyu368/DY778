// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveEntryAppearance.h"
#import "DY778Core.h"
#import "DY778LiveEntryAsset.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <PhotosUI/PhotosUI.h>
#import <dlfcn.h>
#import <objc/runtime.h>

NSString *DY778LiveEntryScaleKey(NSString *identifier) {
    return [@"liveEntries.iconScale." stringByAppendingString:identifier];
}
NSArray<NSDictionary *> *DY778LiveEntryAppearanceItems(void) {
    static NSArray *items;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        items=@[
            @{@"key":@"liveTools.identityPosition",@"name":@"直播身份",@"icon":@"eye.slash"},
            @{@"key":@"liveAnalysis.entryPosition",@"name":@"直播数据",@"icon":@"chart.bar"},
            @{@"key":@"redEnvelope.entryPosition",@"name":@"红包助手",@"icon":@"envelope"},
            @{@"key":@"lucky.entry",@"name":@"福袋助手",@"icon":@"bag"},
            @{@"key":@"superLucky.entryPosition",@"name":@"超级福袋",@"icon":@"gift.fill"},
            @{@"key":@"liveTools.schedulerPosition",@"name":@"定时弹幕",@"icon":@"text.bubble"},
            @{@"key":@"liveEntries.collectionPosition",@"name":@"合并入口",@"icon":@"square.grid.2x2.fill"},
            @{@"key":@"liveInfo.duration",@"name":@"收纳菜单 · 开播时长",@"icon":@"clock.fill"},
            @{@"key":@"liveTools.cardIdentity",@"name":@"收纳菜单 · 卡片身份",@"icon":@"person.crop.circle.badge.checkmark"}
        ];
    });
    return items;
}

typedef void (^DY778EntryIconReply)(NSString *, NSString *);

@interface DY778EntryIconPicker : NSObject <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
@property(nonatomic,copy) DY778EntryIconReply completion;
@end

@implementation DY778EntryIconPicker
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    DY778EntryIconReply completion=self.completion;
    self.completion=nil;
    if (!completion) return;
    NSItemProvider *provider=results.firstObject.itemProvider;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!provider) { completion(nil,nil); return; }
        NSString *type=@"public.image";
        for (NSString *candidate in provider.registeredTypeIdentifiers) {
            UTType *format=[UTType typeWithIdentifier:candidate];
            if ([format conformsToType:UTTypeGIF] || [format conformsToType:UTTypePNG]) { type=candidate; break; }
            if ([type isEqual:@"public.image"] && [format conformsToType:UTTypeImage]) type=candidate;
        }
        if (![provider hasItemConformingToTypeIdentifier:type]) {
            completion(nil,@"请选择可读取的图片");
            return;
        }
        [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url,NSError *error) {
            NSString *message=error.localizedDescription;
            NSString *token=error ? nil : DY778ImportLiveEntryAsset(url,&message);
            dispatch_async(dispatch_get_main_queue(), ^{ completion(token,message); });
        }];
    }];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    DY778EntryIconReply reply=self.completion; self.completion=nil; if (reply) reply(nil,nil);
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    DY778EntryIconReply reply=self.completion; self.completion=nil; if (!reply) return;
    NSURL *url=urls.firstObject;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        BOOL scoped=[url startAccessingSecurityScopedResource];
        NSString *reason=nil, *token=DY778ImportLiveEntryAsset(url,&reason);
        if (scoped) [url stopAccessingSecurityScopedResource];
        dispatch_async(dispatch_get_main_queue(),^{reply(token,reason);});
    });
}
@end

BOOL DY778PickLiveEntryIcon(UIViewController *source, BOOL fromFiles, DY778EntryIconReply completion) {
    if (!source.viewIfLoaded.window || source.presentedViewController || !completion) return NO;
    DY778EntryIconPicker *delegate=[DY778EntryIconPicker new];
    delegate.completion=completion;
    static char delegateKey;
    if (fromFiles) {
        UIDocumentPickerViewController *files=[[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeImage,UTTypeData] asCopy:YES];
        files.delegate=delegate; files.allowsMultipleSelection=NO;
        objc_setAssociatedObject(files,&delegateKey,delegate,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [source presentViewController:files animated:YES completion:nil]; return YES;
    }
    static void *photosUI;
    if (!photosUI) photosUI=dlopen("/System/Library/Frameworks/PhotosUI.framework/PhotosUI",RTLD_LAZY|RTLD_LOCAL);
    Class configurationClass=NSClassFromString(@"PHPickerConfiguration");
    Class filterClass=NSClassFromString(@"PHPickerFilter");
    Class pickerClass=NSClassFromString(@"PHPickerViewController");
    if (!photosUI || !configurationClass || !filterClass || !pickerClass) {
        DY778Toast(@"系统照片选择器暂不可用");
        return NO;
    }
    PHPickerConfiguration *configuration=[[configurationClass alloc] init];
    configuration.selectionLimit=1;
    configuration.filter=[filterClass imagesFilter];
    configuration.preferredAssetRepresentationMode=PHPickerConfigurationAssetRepresentationModeCurrent;
    PHPickerViewController *picker=[[pickerClass alloc] initWithConfiguration:configuration];
    if (!picker) return NO;
    objc_setAssociatedObject(picker,&delegateKey,delegate,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    picker.delegate=delegate;
    picker.modalPresentationStyle=UIModalPresentationFullScreen;
    [source presentViewController:picker animated:YES completion:nil];
    return YES;
}
