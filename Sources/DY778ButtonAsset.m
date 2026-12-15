// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778ButtonAsset.h"
#import "DY778Core.h"
#import "DY778LiveEntryAppearance.h"
#import "DY778LiveEntryAsset.h"

static char ImageKey,TokenKey;
NSString *DY778SortButtonAssetKey(UIUserInterfaceStyle style) {
    return style==UIUserInterfaceStyleDark ? @"comments.sortAsset.dark" : @"comments.sortAsset.light";
}
void DY778SetButtonAsset(NSString *key,NSString *token) {
    NSString *old=DY778String(key);
    DY778Set(key,token);
    if (![old isEqual:token]) DY778DiscardLiveEntryAsset(old);
}
void DY778ApplyButtonAsset(UIButton *button,NSString *key) {
    NSString *token=DY778String(key);
    NSString *previous=objc_getAssociatedObject(button,&TokenKey);
    DY778LiveEntryImageView *view=objc_getAssociatedObject(button,&ImageKey);
    if ([previous isEqual:token]) {
        [view refreshPlayback];
        return;
    }
    objc_setAssociatedObject(button,&TokenKey,token,OBJC_ASSOCIATION_COPY_NONATOMIC);
    view.image=nil;
    view.hidden=YES;
    button.imageView.hidden=NO;
    button.titleLabel.hidden=NO;
    if (!DY778IsLiveEntryAsset(token)) return;
    if (!view) {
        view=[[DY778LiveEntryImageView alloc] initWithFrame:button.bounds];
        view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        [button addSubview:view];
        objc_setAssociatedObject(button,&ImageKey,view,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    __weak UIButton *weakButton=button;
    DY778LoadLiveEntryAsset(token,^(UIImage *poster) {
        UIButton *current=weakButton;
        if (!current || !poster || ![objc_getAssociatedObject(current,&TokenKey) isEqual:token]) return;
        current.imageView.hidden=YES;
        current.titleLabel.hidden=YES;
        view.hidden=NO;
        view.image=poster;
    });
}
void DY778ChooseButtonAsset(UIViewController *source,NSString *key,BOOL fromFiles,dispatch_block_t changed) {
    __weak UIViewController *weak=source;
    NSString *before=DY778String(key);
    DY778PickLiveEntryIcon(source,fromFiles,^(NSString *token,NSString *message) {
        if (message.length) { DY778Toast(message); return; }
        if (!token) return;
        if (!weak.viewIfLoaded.window || ![(DY778String(key) ?: @"") isEqual:(before ?: @"")]) {
            DY778DiscardLiveEntryAsset(token); return;
        }
        DY778SetButtonAsset(key,token);
        if (changed) changed();
    });
}
