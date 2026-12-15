// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAudienceProfile.h"
#import "DY778LiveAnalysisModel.h"
#import "DY778Core.h"

static BOOL LAAudienceSecUID(NSString *value) {
    if (!value.length) return YES;
    if (value.length<16 || value.length>256 || ![value.lowercaseString hasPrefix:@"ms4w"]) return NO;
    return [value rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-"] invertedSet]].location==NSNotFound;
}
NSDictionary *DY778LAAudienceProfileFields(NSDictionary *rank,NSDictionary *user) {
    BOOL hidden=NO,invalid=NO; NSMutableSet *uids=[NSMutableSet new],*secs=[NSMutableSet new];
    for (NSDictionary *object in @[DY778LAObject(rank),DY778LAObject(user)]) {
        for (NSString *key in @[@"is_hidden",@"isHidden",@"profile_hidden",@"profileHidden",@"is_anonymous"])
            hidden |= [DY778LAText(object[key]) boolValue];
        NSArray *keys=object==user ? @[@"id_str",@"id",@"uid"] : @[@"user_id_str",@"user_id",@"userId",@"userID",@"uid"];
        for (NSString *key in keys) {
            id value=object[key]; if (!value || value==NSNull.null) continue;
            if (![value isKindOfClass:NSString.class] && ![value isKindOfClass:NSNumber.class]) { invalid=YES; continue; }
            if (!DY778LAText(value).length) continue;
            NSString *uid=DY778LAIdentifier(value); if (uid) [uids addObject:uid]; else invalid=YES;
            if ([DY778LAText(value) isEqual:@"111111"]) hidden=YES;
        }
        for (NSString *key in @[@"sec_uid",@"sec_user_id"]) {
            id raw=object[key]; if (!raw || raw==NSNull.null) continue;
            if (![raw isKindOfClass:NSString.class]) { invalid=YES; continue; }
            NSString *value=raw; if (!value.length) continue;
            if ([value isEqual:@"111111"]) hidden=YES;
            if (LAAudienceSecUID(value)) [secs addObject:value]; else invalid=YES;
        }
    }

    return @{@"profileHidden":@(hidden),@"profileUnavailable":@(invalid || uids.count!=1 || secs.count>1)};
}
NSString *DY778LAAudienceProfileRoute(NSDictionary *row) {
    if ([row[@"hidden"] boolValue] || [row[@"profileHidden"] boolValue] || [row[@"profileUnavailable"] boolValue]) return nil;
    NSString *uid=DY778LAIdentifier(row[@"uid"]),*sec=DY778LAText(row[@"sec"]);
    if (!uid || [uid isEqual:@"111111"] || !LAAudienceSecUID(sec)) return nil;
    NSURLComponents *url=[NSURLComponents componentsWithString:[@"aweme://user/profile/" stringByAppendingString:uid]];
    NSMutableArray *items=[NSMutableArray arrayWithObjects:[NSURLQueryItem queryItemWithName:@"enter_from" value:@"live"],
        [NSURLQueryItem queryItemWithName:@"pre_page_type" value:@"16"],nil];
    if (sec.length) [items addObject:[NSURLQueryItem queryItemWithName:@"sec_uid" value:sec]];
    url.queryItems=items; return url.string;
}

static BOOL LAAudienceProfileMethod(id target,SEL selector,const char *result,NSArray<NSString *> *arguments) {
    if (!target || ![target respondsToSelector:selector]) return NO;
    Method method=class_getInstanceMethod(object_getClass(target),selector);
    if (!method || method_getNumberOfArguments(method)!=arguments.count+2) return NO;
    char encoding[128]={0}; method_getReturnType(method,encoding,sizeof(encoding));
    if (strcmp(encoding,result)!=0) return NO;
    for (NSUInteger i=0;i<arguments.count;i++) {
        method_getArgumentType(method,(unsigned)i+2,encoding,sizeof(encoding));
        if (![arguments[i] isEqualToString:[NSString stringWithUTF8String:encoding]]) return NO;
    }
    return YES;
}
static UIViewController *LAAudienceProfilePopup(UIView *sheet) {
    Class popup=NSClassFromString(@"BDXPopupViewController");
    UIResponder *responder=sheet;
    for (NSUInteger depth=0;responder && depth<96;depth++,responder=responder.nextResponder) {
        if ([responder isKindOfClass:popup]) {
            UIViewController *controller=(id)responder;
            if (controller.viewIfLoaded && [sheet isDescendantOfView:controller.viewIfLoaded]) return controller;
        }
    }
    return nil;
}
static BOOL LAAudienceProfilePushRoute(Class router,NSString *route) {

    SEL create=NSSelectorFromString(@"viewControllerForURLString:");
    if (!LAAudienceProfileMethod(router,create,"@",@[@"@"])) return NO;
    UIViewController *source=DY778TopController(); UINavigationController *navigation=source.navigationController;
    if (!source.viewIfLoaded.window || !navigation || navigation.transitionCoordinator || navigation.presentedViewController) return NO;
    id destination=((id (*)(id,SEL,id))objc_msgSend)(router,create,route);
    if (![destination isKindOfClass:UIViewController.class] || [destination isKindOfClass:UINavigationController.class] ||
        destination==source || [destination parentViewController] || [destination presentingViewController]) return NO;
    [navigation pushViewController:destination animated:YES]; return navigation.topViewController==destination;
}
void DY778LAAudienceOpenProfile(NSDictionary *row,UIView *sheet,BOOL (^isCurrent)(void),void (^completed)(BOOL)) {
    if (!NSThread.isMainThread) {
        __weak UIView *weakSheet=sheet;
        dispatch_async(dispatch_get_main_queue(),^{ DY778LAAudienceOpenProfile(row,weakSheet,isCurrent,completed); }); return;
    }
    void (^finish)(BOOL)=^(BOOL opened){ if (completed) completed(opened); };
    if (!sheet.window) {

        DY778Toast(@"观众榜已关闭，请重新打开后点按用户"); finish(NO); return;
    }
    if (!isCurrent || !isCurrent()) {

        DY778Toast(@"当前直播间或账号状态已变化，请重新打开观众榜"); finish(NO); return;
    }
    NSString *route=DY778LAAudienceProfileRoute(row);
    if (!route.length) {
        BOOL hidden=[row[@"hidden"] boolValue] || [row[@"profileHidden"] boolValue] || [DY778LAText(row[@"uid"]) isEqual:@"111111"];
        DY778Toast(hidden ? @"该用户未公开主页，暂时无法跳转" : @"暂时无法打开该用户主页，请稍后重试"); finish(NO); return;
    }
    Class router=NSClassFromString(@"AWERouter"); SEL transfer=NSSelectorFromString(@"transferToURLString:");
    if (!LAAudienceProfileMethod(router,transfer,@encode(BOOL),@[@"@"])) {
        DY778Toast(@"暂时无法打开该用户主页，请稍后重试"); finish(NO); return;
    }
    __block BOOL handled=NO;
    dispatch_block_t open=^{
        if (handled) return; handled=YES;
        if (!isCurrent()) { DY778Toast(@"直播间或账号已变化，已取消打开主页"); finish(NO); return; }
        BOOL opened=NO;
        @try {
            opened=((BOOL (*)(id,SEL,id))objc_msgSend)(router,transfer,route);
            if (!opened && isCurrent()) opened=LAAudienceProfilePushRoute(router,route);
        }
        @catch (__unused NSException *exception) {}
        if (!opened && isCurrent()) DY778Toast(@"暂时无法打开该用户主页，请稍后重试");
        finish(opened);
    };
    UIViewController *popup=LAAudienceProfilePopup(sheet);
    if (!popup) { open(); return; }
    SEL close=NSSelectorFromString(@"bdx_closeWithAnimated:completion:");
    if (popup.isBeingDismissed || popup.isBeingPresented || !LAAudienceProfileMethod(popup,close,"v",@[@(@encode(BOOL)),@"@?"])) {
        DY778Toast(@"观众榜正在切换，稍候点按用户重试"); finish(NO); return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3LL*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if (handled) return; handled=YES;
        DY778Toast(isCurrent() ? @"观众榜未能关闭，请关闭后重新打开榜单再试" : @"直播间或账号已变化，已取消打开主页"); finish(NO);
    });
    @try { ((void (*)(id,SEL,BOOL,id))objc_msgSend)(popup,close,YES,^{
        if (NSThread.isMainThread) open(); else dispatch_async(dispatch_get_main_queue(),open);
    }); }
    @catch (__unused NSException *exception) { if (!handled) { handled=YES; if (isCurrent()) DY778Toast(@"暂时无法打开该用户主页，请稍后重试"); finish(NO); } }
}
