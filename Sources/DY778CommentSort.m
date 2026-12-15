// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778CommentSort.h"
#import "DY778CommentSortPolicy.h"
#import "DY778CommentSortLayout.h"
#import "DY778Core.h"
#import <math.h>
#import <string.h>

static char DY778CommentSortSessionKey,DY778CommentSortPanelKey,DYCSTokenKey;
static NSHashTable *DY778CommentSortSessions;
static NSHashTable *DY778CommentSortPanels;
static NSMutableSet *DYCSHooks;
static Class DYCSClass(NSString *module,NSString *name) {
    return NSClassFromString([module stringByAppendingFormat:@".%@",name]) ?:
        NSClassFromString([NSString stringWithFormat:@"_TtC%lu%@%lu%@",(unsigned long)module.length,module,(unsigned long)name.length,name]);
}
static BOOL DYCSSignature(Class cls,SEL selector,NSString *returns,NSArray<NSString *> *arguments) {
    Method method=class_getInstanceMethod(cls,selector); if (!method) return NO;
    NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (sig.numberOfArguments!=arguments.count+2 || sig.methodReturnType[0]!=returns.UTF8String[0]) return NO;
    for (NSUInteger i=0;i<arguments.count;i++) {
        char type=[sig getArgumentTypeAtIndex:i+2][0],expected=[arguments[i] UTF8String][0];
        if (expected=='B' ? (type!='B' && type!='c' && type!='C') : type!=expected) return NO;
    }
    return YES;
}
static NSString *DYCSToken(id object) {
    NSString *token=objc_getAssociatedObject(object,&DYCSTokenKey);
    if (!token) { token=NSUUID.UUID.UUIDString; objc_setAssociatedObject(object,&DYCSTokenKey,token,OBJC_ASSOCIATION_COPY_NONATOMIC); }
    return token;
}
static id DYCSComment(id value,NSUInteger depth) {
    Class cls=NSClassFromString(@"AWECommentModel");
    if (!value || depth>3) return nil;
    if (cls && [value isKindOfClass:cls]) return value;
    for (NSString *field in @[@"commentModel",@"model",@"data"]) {
        id child=DY778Read(value,field);
        if (child && child!=value) { id result=DYCSComment(child,depth+1); if (result) return result; }
    }
    return nil;
}
static NSString *DYCSID(id value) {
    NSString *s=DY778Identifier(value);
    return s.length && s.length<=128 && ![@[@"0",@"-1"] containsObject:s] ? s : nil;
}
static NSString *DYCSParent(id model) {
    NSString *own=DYCSID(DY778Read(model,@"commentID"));
    for (NSString *key in @[@"parentCommentID",@"replyID"]) {
        NSString *parent=DYCSID(DY778Read(model,key));
        if (parent && ![parent isEqual:own]) return parent;
    }
    return nil;
}
static BOOL DYCSRoot(id model) { return ![DY778Read(model,@"isSubComment") boolValue] && !DYCSParent(model); }
static BOOL DYCSSpecial(id model) {
    return [DY778Read(model,@"isPin") boolValue] || [DY778Read(model,@"isAdComment") boolValue] || [DY778Read(model,@"isVideoTitle") boolValue];
}
static NSDictionary *DYCSDescriptor(id model,id value,NSString *fallback) {
    NSString *cid=DYCSID(DY778Read(model,@"commentID"));
    NSString *work=DYCSID(DY778Read(model,@"awemeID"));
    id images=DY778Read(model,@"imageList");
    BOOL media=([images isKindOfClass:NSArray.class] && [images count]>0) ||
        [DY778Read(model,@"isContainImage") boolValue] || [DY778Read(model,@"isContainLivePhoto") boolValue];
    return @{@"key":cid && work ? [NSString stringWithFormat:@"%@/%@",work,cid] : fallback,
        @"value":value,@"movable":@(model && cid && work && !DYCSSpecial(model)),
        @"likes":DY778Read(model,@"diggCount") ?: @(-1),@"time":DY778Read(model,@"createTime") ?: @(-1),
        @"replies":DY778Read(model,@"subCommentCount") ?: DY778Read(model,@"subReplyCommentCount") ?: @(-1),@"media":@(media)};
}
@interface DY778CommentSortSession : NSObject
@property(nonatomic,weak) id model;
@property(nonatomic,weak) UIViewController *controller;
@property(nonatomic,copy) NSString *work;
@property(nonatomic,strong) DY778CommentSortOrder *sections;
@property(nonatomic,strong) NSMapTable *rows;
@property(nonatomic) BOOL applying,pending,reset,active,busy,supported;
@property(nonatomic) NSUInteger eligible;
@end
@implementation DY778CommentSortSession
- (instancetype)init { if ((self=[super init])) { _sections=[DY778CommentSortOrder new]; _rows=[NSMapTable weakToStrongObjectsMapTable]; } return self; }
@end
static DY778CommentSortSession *DY778CommentSortSessionFor(id model) {
    if (!model) return nil;
    DY778CommentSortSession *state=objc_getAssociatedObject(model,&DY778CommentSortSessionKey);
    if (!state) { state=[DY778CommentSortSession new]; state.model=model; objc_setAssociatedObject(model,&DY778CommentSortSessionKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC); [DY778CommentSortSessions addObject:state]; }
    return state;
}
static NSString *DYCSMode(NSString *work) {
    if (!DY778Bool(@"comments.sortEnabled") || !work.length) return @"default";
    id choices=[DY778Preferences() objectForKey:@"comments.sortChoices"];
    id mode=[choices isKindOfClass:NSDictionary.class] ? choices[work] : nil;
    return DY778CommentSortModeValid(mode) ? mode : @"default";
}
static void DYCSSaveMode(NSString *work,NSString *mode) {
    if (!work.length || !DY778CommentSortModeValid(mode)) return;
    id raw=[DY778Preferences() objectForKey:@"comments.sortChoices"];
    NSMutableDictionary *choices=[raw isKindOfClass:NSDictionary.class] ? [raw mutableCopy] : [NSMutableDictionary new];
    if ([mode isEqual:@"default"]) [choices removeObjectForKey:work]; else choices[work]=mode;
    while (choices.count>200) { NSString *key=choices.allKeys.firstObject; if ([key isEqual:work]) key=choices.allKeys.lastObject; [choices removeObjectForKey:key]; }
    DY778Set(@"comments.sortChoices",choices);
}

static NSArray *DYCSArrangeRows(id section,NSArray *models,DY778CommentSortSession *state,NSString *mode,BOOL reset) {
    NSMutableArray *groups=[NSMutableArray new]; NSMutableDictionary *group=nil;
    NSString *rootID=nil;
    for (id value in models) {
        id model=DYCSComment(value,0); if (!model) return models;
        if (DYCSRoot(model)) {
            rootID=DYCSID(DY778Read(model,@"commentID")); if (!rootID) return models;
            group=[DYCSDescriptor(model,[NSMutableArray arrayWithObject:value],DYCSToken(value)) mutableCopy];
            [groups addObject:group];
        } else {
            if (!rootID || ![DYCSParent(model) isEqual:rootID]) return models;
            [group[@"value"] addObject:value];
        }
    }
    if (groups.count<2) return models;
    DY778CommentSortOrder *order=[state.rows objectForKey:section];
    if (!order) { order=[DY778CommentSortOrder new]; [state.rows setObject:order forKey:section]; }
    NSArray *sorted=[order arrange:groups mode:mode reset:reset];
    NSMutableArray *result=[NSMutableArray new];
    for (NSDictionary *entry in sorted) { [result addObjectsFromArray:entry[@"value"]]; if ([entry[@"movable"] boolValue]) state.eligible++; }
    return result;
}
static NSArray *DYCSArrange(NSArray *sections,DY778CommentSortSession *state,BOOL delivery) {
    if (!state || state.applying) return sections;
    state.supported=NO; state.eligible=0;
    if (![sections isKindOfClass:NSArray.class] || sections.count>2048) return sections;
    if (!DY778Bool(@"comments.sortEnabled") && !state.active) return sections;
    NSMutableArray *info=[NSMutableArray new]; NSString *work=nil; NSUInteger modelCount=0;
    for (id section in sections) {
        id rows=DY778Read(section,@"modelsArray");
        if (![rows isKindOfClass:NSArray.class]) rows=@[];
        modelCount+=[rows count]; if (modelCount>2048) return sections;
        id root=nil; NSUInteger roots=0; BOOL foreignReply=NO;
        for (id value in rows) {
            id model=DYCSComment(value,0); if (!model) continue;
            NSString *candidate=DYCSID(DY778Read(model,@"awemeID"));
            if (candidate) { if (work && ![candidate isEqual:work]) return sections; work=candidate; }
            if (DYCSRoot(model)) { roots++; root=model; }
        }
        if (roots==1) for (id value in rows) {
            id model=DYCSComment(value,0);
            if (model && model!=root && !DYCSRoot(model) && ![DYCSParent(model) isEqual:DYCSID(DY778Read(root,@"commentID"))]) foreignReply=YES;
        }
        [info addObject:@{@"section":section,@"rows":rows,@"root":root ?: NSNull.null,@"roots":@(roots),@"foreign":@(foreignReply)}];
    }
    if (!work.length) return sections;
    BOOL reset=(delivery && state.reset) || (state.work && ![state.work isEqual:work]);
    if (reset) { state.sections=[DY778CommentSortOrder new]; [state.rows removeAllObjects]; }
    state.work=work; if (delivery) state.reset=NO; state.supported=YES;
    NSString *mode=DYCSMode(work); BOOL wasActive=state.active; state.active=![mode isEqual:@"default"];
    BOOL baselineReset=reset || (!wasActive && !state.active);
    NSMutableArray *entries=[NSMutableArray new];
    state.applying=YES;
    @try {
        for (NSDictionary *item in info) {
            id section=item[@"section"],root=item[@"root"]==NSNull.null ? nil : item[@"root"];
            NSUInteger roots=[item[@"roots"] unsignedIntegerValue];
            if (roots==0 && [item[@"rows"] count]) {
                NSMutableDictionary *previous=entries.lastObject;
                NSString *parent=previous[@"rootID"]; BOOL allReplies=parent.length>0;
                for (id value in item[@"rows"]) {
                    id reply=DYCSComment(value,0);
                    if (!reply || ![DYCSParent(reply) isEqual:parent]) { allReplies=NO; break; }
                }
                if (allReplies) { [previous[@"value"] addObject:section]; continue; }

                previous[@"movable"]=@NO;
            }
            BOOL canMove=roots==1 && ![item[@"foreign"] boolValue];
            NSMutableDictionary *entry=[DYCSDescriptor(canMove ? root : nil,[NSMutableArray arrayWithObject:section],DYCSToken(section)) mutableCopy];
            if (canMove) entry[@"rootID"]=DYCSID(DY778Read(root,@"commentID")) ?: @"";
            [entries addObject:entry];
        }
        NSMutableArray *result=[NSMutableArray new];
        for (NSDictionary *entry in [state.sections arrange:entries mode:mode reset:baselineReset]) {
            [result addObjectsFromArray:entry[@"value"]];
            if ([entry[@"movable"] boolValue]) state.eligible++;
        }
        return result;
    } @finally { state.applying=NO; }
}
static void DYCSApply(DY778CommentSortSession *state) {
    if (!state || state.applying || state.busy || !NSThread.isMainThread) return;
    id model=state.model; NSArray *before=DY778Read(model,@"sectionViewModelsArray");
    SEL update=NSSelectorFromString(@"updateBySectionViewModels:animated:sync:");
    if (![before isKindOfClass:NSArray.class] || !DYCSSignature(object_getClass(model),update,@"v",@[@"@",@"B",@"B"])) return;
    NSArray *after=DYCSArrange(before,state,NO);
    if (!state.supported || !state.work.length) return;
    NSString *mode=DYCSMode(state.work);
    state.applying=YES;
    @try {
        [UIView performWithoutAnimation:^{
            for (id section in after) {
                NSArray *rows=DY778Read(section,@"modelsArray");
                SEL replace=NSSelectorFromString(@"replaceByModels:animated:sync:");
                if (![rows isKindOfClass:NSArray.class] || rows.count>2048 ||
                    !DYCSSignature(object_getClass(section),replace,@"v",@[@"@",@"B",@"B"])) continue;
                NSArray *arranged=DYCSArrangeRows(section,rows,state,mode,NO);
                if (![rows isEqualToArray:arranged])
                    ((void (*)(id,SEL,id,BOOL,BOOL))objc_msgSend)(section,replace,arranged,NO,YES);
            }
            if (![before isEqualToArray:after])
                ((void (*)(id,SEL,id,BOOL,BOOL))objc_msgSend)(model,update,after,NO,YES);
        }];
    } @finally { state.applying=NO; }
    if ([mode isEqual:@"default"]) [state.rows removeAllObjects];
}
static void DYCSSchedule(DY778CommentSortSession *state) {
    if (!state || state.pending || state.applying || (!DY778Bool(@"comments.sortEnabled") && !state.active)) return;
    state.pending=YES; __weak DY778CommentSortSession *weak=state;
    dispatch_async(dispatch_get_main_queue(),^{ DY778CommentSortSession *current=weak; current.pending=NO; if (!current.busy) DYCSApply(current); });
}
static NSArray<UIView *> *DYCSViews(UIView *root) {
    if (!root) return @[];
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithObject:root];
    for (NSUInteger i=0;i<queue.count && queue.count<240;i++) for (UIView *child in queue[i].subviews) { if (queue.count>=240) break; [queue addObject:child]; }
    return queue;
}
static UIViewController *DYCSListController(UIViewController *root) {
    Class cls=DYCSClass(@"AWECommentPanelListSwiftImpl",@"CommentViewController");
    NSMutableArray *queue=[NSMutableArray arrayWithObject:root];
    for (NSUInteger i=0;i<queue.count && queue.count<40;i++) {
        UIViewController *vc=queue[i]; if (cls && [vc isKindOfClass:cls]) return vc;
        for (UIViewController *child in vc.childViewControllers) { if (queue.count>=40) break; [queue addObject:child]; }
    }
    for (UIView *view in DYCSViews(root.viewIfLoaded)) for (UIResponder *next=view;next && next!=root;next=next.nextResponder)
        if (cls && [next isKindOfClass:cls]) return (UIViewController *)next;
    return nil;
}
#import "DY778CommentSortAppearance.h"
#import "DY778ButtonAsset.h"
#import "DY778CommentStyleEditor.h"

@interface DY778CommentSortPanel : NSObject
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,weak) UIView *anchor;
@property(nonatomic,weak) UIViewController *list;
@property(nonatomic,strong) UIButton *button;
@property(nonatomic,copy) NSString *menuKey,*displayedMode;
@property(nonatomic) BOOL scheduled,layingOut,offstage,holdingSlot,hadSlot;
@property(nonatomic) NSUInteger slotEpoch;
- (void)detach;
- (void)layoutAllowingHold:(BOOL)allowHold;
- (void)schedule;

- (void)layout;
@end
@implementation DY778CommentSortPanel
- (void)schedule {
    if (self.scheduled) return;
    self.scheduled=YES; __weak DY778CommentSortPanel *weak=self;
    dispatch_async(dispatch_get_main_queue(),^{ weak.scheduled=NO; [weak layout]; });
}

- (void)detach {
    self.slotEpoch++; self.holdingSlot=NO; self.hadSlot=NO;
    if (self.button.superview) [self.button removeFromSuperview];
    self.anchor=nil; self.list=nil; self.menuKey=nil; self.displayedMode=nil;
}
- (void)layout { [self layoutAllowingHold:YES]; }
- (void)layoutAllowingHold:(BOOL)allowHold {
    if (self.layingOut) return;
    self.layingOut=YES;
    @try { [self layoutNowAllowingHold:allowHold]; } @finally { self.layingOut=NO; }
}
- (void)layoutNowAllowingHold:(BOOL)allowHold {
    UIViewController *owner=self.owner;
    UIView *root=owner.viewIfLoaded;
    if (!DY778Bool(@"comments.sortEnabled") || !owner || owner.isBeingDismissed || owner.isMovingFromParentViewController ||
        owner.navigationController.isBeingDismissed) { [self detach]; return; }
    if (!self.button && root) self.button=DY778CreateCommentSortButton();
    if (self.offstage || !root.window || root.hidden || root.alpha<=.01 || owner.isBeingPresented || owner.presentedViewController) {
        self.slotEpoch++; self.holdingSlot=NO;
        DY778PrepareCommentSortForTransition(root,self.button);
        if (self.button.superview) {
            self.hadSlot=YES;
            DY778ApplyCommentSortAppearance(self.button,self.displayedMode ?: @"default");
            DY778ApplyButtonAsset(self.button,DY778SortButtonAssetKey(DY778InterfaceStyle()));
        }
        return;
    }
    NSString *reason=nil; BOOL held=NO;
    UIView *anchor=DY778LayoutCommentSortButton(owner.view,self.button,allowHold && self.hadSlot,&held,&reason);
    if (held) {

        if (!self.holdingSlot) {
            self.holdingSlot=YES; NSUInteger epoch=++self.slotEpoch;
            __weak DY778CommentSortPanel *weak=self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,160*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                DY778CommentSortPanel *panel=weak;
                if (!panel.holdingSlot || panel.slotEpoch!=epoch) return;
                panel.holdingSlot=NO;

                [panel layoutAllowingHold:DY778CommentSortTrackingHeader(panel.owner.viewIfLoaded,panel.button)];
            });
        }
        return;
    }
    if (self.holdingSlot) self.slotEpoch++;
    self.holdingSlot=NO; self.hadSlot=anchor!=nil; self.anchor=anchor;
    if (!anchor) {  return; }

    UIViewController *list=self.list;
    if (!list || !list.viewIfLoaded.window || ![list.view isDescendantOfView:owner.view]) self.list=list=DYCSListController(owner);
    DY778CommentSortSession *state=DY778CommentSortSessionFor(DY778Read(list,@"viewModel")); state.controller=list;
    if (!state.supported) DYCSArrange(DY778Read(state.model,@"sectionViewModelsArray"),state,NO);

    NSString *work=state.supported ? state.work : @"";

    NSString *mode=state.work.length ? DYCSMode(state.work) : (self.displayedMode ?: @"default");
    self.displayedMode=mode;
    NSString *key=[NSString stringWithFormat:@"%@/%@/%@",work,mode,state ? DYCSToken(state.model) : @""];
    DY778ApplyCommentSortAppearance(self.button,mode);
    DY778ApplyButtonAsset(self.button,DY778SortButtonAssetKey(DY778InterfaceStyle()));
    if (![key isEqual:self.menuKey]) {
        self.button.accessibilityValue=[@{@"default":@"默认",@"popular":@"点赞最多",@"newest":@"时间最近",@"replies":@"回复最多",@"media":@"图片实况"} objectForKey:mode];
        self.menuKey=key; NSMutableArray *actions=[NSMutableArray new];
        NSArray *options=@[@[@"popular",@"点赞最多",@"hand.thumbsup"],@[@"replies",@"回复最多",@"bubble.left.and.bubble.right"],@[@"newest",@"时间最近",@"clock"],@[@"media",@"图片实况",@"photo.on.rectangle"],@[@"default",@"恢复默认",@"arrow.uturn.backward"]];
        __weak DY778CommentSortPanel *weak=self; __weak DY778CommentSortSession *weakState=state;
        for (NSArray *option in options) {
            UIAction *action=[UIAction actionWithTitle:option[1] image:DY778CommentSortSymbol(option[2]) identifier:nil handler:^(__unused UIAction *a) {
                DY778CommentSortSession *current=weakState;
                if (!DY778Bool(@"comments.sortEnabled") || !weak.owner.viewIfLoaded.window || !work.length || !current.supported || ![current.work isEqual:work]) return;
                DYCSSaveMode(work,option[0]); DYCSApply(current); weak.menuKey=nil; [weak layout];
                if (!current.eligible) DY778Toast(@"当前列表暂无可排序的评论");
            }];
            action.state=[mode isEqual:option[0]] ? UIMenuElementStateOn : UIMenuElementStateOff;
            if (!work.length) action.attributes=UIMenuElementAttributesDisabled;
            [actions addObject:action];
        }
        [actions addObject:[UIAction actionWithTitle:@"排序按钮外观…" image:DY778CommentSortSymbol(@"paintbrush") identifier:nil handler:^(__unused UIAction *action) {
            UIViewController *owner=weak.owner;
            if (owner.viewIfLoaded.window) DY778PresentCommentSortAppearanceEditor(owner);
        }]];
        self.button.menu=[UIMenu menuWithTitle:@"已加载评论 · 图片与实况优先" children:actions];
    }
}
@end
static DY778CommentSortPanel *DYCSPanel(UIViewController *vc) {
    DY778CommentSortPanel *panel=objc_getAssociatedObject(vc,&DY778CommentSortPanelKey);
    if (!panel && DY778Bool(@"comments.sortEnabled")) {
        panel=[DY778CommentSortPanel new]; panel.owner=vc; objc_setAssociatedObject(vc,&DY778CommentSortPanelKey,panel,OBJC_ASSOCIATION_RETAIN_NONATOMIC); [DY778CommentSortPanels addObject:panel];
    }
    return panel;
}
static void DYCSLayout(UIViewController *vc) {
    [DYCSPanel(vc) layout];
}
static void DYCSNativeAnchorDidLayout(UIView *view) {
    if (!DY778Bool(@"comments.sortEnabled") || !view.superview ||
        ![@[@"CommentPanelMagnifyButton",@"CommentPanelShrinkButton",@"CommentPanelCloseButton"] containsObject:view.accessibilityIdentifier]) return;
    Class container=DYCSClass(@"AWECommentPanelContainerSwiftImpl",@"CommentContainerInnerViewController");
    UIResponder *next=view;
    for (NSUInteger depth=0;next && depth<40;depth++,next=next.nextResponder)
        if (container && [next isKindOfClass:container]) { DYCSLayout((UIViewController *)next); break; }
}
static void DYCSHookVoid(Class cls,NSString *name,void (^after)(id)) {
    SEL selector=NSSelectorFromString(name); NSString *key=[NSString stringWithFormat:@"%@/%@",NSStringFromClass(cls),name];
    if (!cls || [DYCSHooks containsObject:key] || !DYCSSignature(cls,selector,@"v",@[])) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(id object) { ((void (*)(id,SEL))original)(object,selector); if (NSThread.isMainThread) after(object); });
    if (DY778Hook(cls,selector,replacement,&original)) [DYCSHooks addObject:key]; else imp_removeBlock(replacement);
}
void DY778InstallCommentSort(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778InstallCommentSort(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DYCSHooks=[NSMutableSet new]; DY778CommentSortSessions=[NSHashTable weakObjectsHashTable]; DY778CommentSortPanels=[NSHashTable weakObjectsHashTable];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key=note.userInfo[@"key"];
            if (!key.length || [key hasPrefix:@"comments.sort"] || [key isEqual:@"appearance"]) {
                DY778CommentSortInvalidateAppearance();
                for (DY778CommentSortSession *state in DY778CommentSortSessions.allObjects) DYCSSchedule(state);
                for (DY778CommentSortPanel *panel in DY778CommentSortPanels.allObjects) { panel.menuKey=nil; [panel layout]; }
            }
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) if ([name containsString:@"CommentViewModel"] || [name containsString:@"CommentContainerInnerViewController"] || [name containsString:@"CommentInteractionBaseButton"]) {
                dispatch_async(dispatch_get_main_queue(),^{ DY778InstallCommentSort(); }); break;
            }
        }];
    });
    Class container=DYCSClass(@"AWECommentPanelContainerSwiftImpl",@"CommentContainerInnerViewController");
    DYCSHookVoid(container,@"viewDidLayoutSubviews",^(id object){ DYCSLayout(object); });

    Class anchorClass=DYCSClass(@"AWECommentSwiftBizUI",@"CommentInteractionBaseButton");
    for (NSString *name in @[@"didMoveToWindow",@"layoutSubviews"])
        DYCSHookVoid(anchorClass,name,^(id object){ DYCSNativeAnchorDidLayout(object); });
    for (NSString *name in @[@"viewWillDisappear:",@"viewDidDisappear:",@"viewWillAppear:",@"viewDidAppear:"]) {
        SEL selector=NSSelectorFromString(name); NSString *key=[@"panel/" stringByAppendingString:name];
        if (!container || [DYCSHooks containsObject:key] || !DYCSSignature(container,selector,@"v",@[@"B"])) continue;
        BOOL appeared=[name isEqual:@"viewDidAppear:"];
        BOOL willAppear=[name isEqual:@"viewWillAppear:"];
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(UIViewController *vc,BOOL animated) {
            DY778CommentSortPanel *panel=NSThread.isMainThread ? DYCSPanel(vc) : nil;
            if (panel && !appeared) {
                panel.offstage=YES;
                [panel layout];
            }
            ((void (*)(id,SEL,BOOL))original)(vc,selector,animated);
            if (!NSThread.isMainThread) return;
            if (appeared || willAppear) {
                panel.offstage=!appeared;
                [panel layout];
                if (appeared) [panel schedule];
            } else if (vc.isBeingDismissed || vc.isMovingFromParentViewController || vc.navigationController.isBeingDismissed) {
                [panel detach];
            }
        });
        if (DY778Hook(container,selector,replacement,&original)) [DYCSHooks addObject:key]; else imp_removeBlock(replacement);
    }
    Class model=DYCSClass(@"AWECommentPanelListSwiftImpl",@"CommentViewModel");

    for (NSString *name in @[@"replaceBySectionViewModels:",@"replaceBySectionViewModels:sync:",
        @"bdv_replaceBySectionViewModels:sync:",@"updateBySectionViewModels:",
        @"updateBySectionViewModels:animated:",@"updateBySectionViewModels:animated:sync:"]) {
        SEL selector=NSSelectorFromString(name);
        NSUInteger count=[[name componentsSeparatedByString:@":"] count]-1;
        NSArray *args=count==1 ? @[@"@"] : count==2 ? @[@"@",@"B"] : @[@"@",@"B",@"B"];
        if (!model || [DYCSHooks containsObject:name] || !DYCSSignature(model,selector,@"v",args)) continue;
        __block IMP original=NULL;
        id (^arrange)(id,id)=^id(id object,id incoming) {
            if (!NSThread.isMainThread) return incoming;
            @try { return DYCSArrange(incoming,DY778CommentSortSessionFor(object),YES); } @catch (__unused NSException *e) { return incoming; }
        };
        IMP replacement;
        if (count==1) replacement=imp_implementationWithBlock(^(id object,id incoming) {
            ((void (*)(id,SEL,id))original)(object,selector,arrange(object,incoming));
            if (NSThread.isMainThread) DYCSSchedule(DY778CommentSortSessionFor(object));
        });
        else if (count==2) replacement=imp_implementationWithBlock(^(id object,id incoming,BOOL flag) {
            ((void (*)(id,SEL,id,BOOL))original)(object,selector,arrange(object,incoming),flag);
            if (NSThread.isMainThread) DYCSSchedule(DY778CommentSortSessionFor(object));
        });
        else replacement=imp_implementationWithBlock(^(id object,id incoming,BOOL animated,BOOL sync) {
            ((void (*)(id,SEL,id,BOOL,BOOL))original)(object,selector,arrange(object,incoming),animated,sync);
            if (NSThread.isMainThread) DYCSSchedule(DY778CommentSortSessionFor(object));
        });
        if (DY778Hook(model,selector,replacement,&original)) [DYCSHooks addObject:name]; else imp_removeBlock(replacement);
    }
    SEL setter=NSSelectorFromString(@"setSectionViewModelsArray:");
    if (model && ![DYCSHooks containsObject:@"sections"] && DYCSSignature(model,setter,@"v",@[@"@"])) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id object,id incoming) {
            ((void (*)(id,SEL,id))original)(object,setter,incoming);
            if (NSThread.isMainThread) {
                DY778CommentSortSession *state=DY778CommentSortSessionFor(object);
                if (!state.applying && state.reset) @try { DYCSArrange(incoming,state,YES); } @catch (__unused NSException *e) {}
                DYCSSchedule(state);
            }
        });
        if (DY778Hook(model,setter,replacement,&original)) [DYCSHooks addObject:@"sections"]; else imp_removeBlock(replacement);
    }

    SEL fetch=NSSelectorFromString(@"fetchListData");
    if (model && ![DYCSHooks containsObject:@"fetch"] && DYCSSignature(model,fetch,@"v",@[])) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id object) { if (NSThread.isMainThread) DY778CommentSortSessionFor(object).reset=YES; ((void (*)(id,SEL))original)(object,fetch); });
        if (DY778Hook(model,fetch,replacement,&original)) [DYCSHooks addObject:@"fetch"]; else imp_removeBlock(replacement);
    }
    Class list=DYCSClass(@"AWECommentPanelListSwiftImpl",@"CommentViewController");
    for (NSString *name in @[@"listWillPerformBatchUpdatesWithCollectionView:",@"listWillReloadDataWithCollectionView:",@"listDidPerformBatchUpdatesWithCollectionView:",@"listDidReloadDataWithCollectionView:"]) {
        SEL selector=NSSelectorFromString(name); if (!list || [DYCSHooks containsObject:name] || !DYCSSignature(list,selector,@"v",@[@"@"])) continue;
        BOOL begin=[name hasPrefix:@"listWill"];
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id object,id view) {
            DY778CommentSortSession *state=NSThread.isMainThread ? DY778CommentSortSessionFor(DY778Read(object,@"viewModel")) : nil;
            if (begin) state.busy=YES;
            ((void (*)(id,SEL,id))original)(object,selector,view);
            if (!begin && NSThread.isMainThread) {
                state.busy=NO; DYCSSchedule(state);
                for (DY778CommentSortPanel *panel in DY778CommentSortPanels.allObjects)
                    if (!panel.list || panel.list==object) [panel schedule];
            }
        });
        if (DY778Hook(list,selector,replacement,&original)) [DYCSHooks addObject:name]; else imp_removeBlock(replacement);
    }

    DY778RecordHook(@"评论排序 / 列表",[DYCSHooks containsObject:@"sections"]);
    DY778RecordHook(@"评论排序 / 入口",container && [DYCSHooks containsObject:[NSString stringWithFormat:@"%@/viewDidLayoutSubviews",NSStringFromClass(container)]]);
}
