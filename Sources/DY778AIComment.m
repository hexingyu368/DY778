// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778AIComment.h"
#import "DY778Core.h"
#import "DY778ButtonAsset.h"
#import "DY778AccountScope.h"
#import "DY778AICommentToolbar.h"

static char ButtonKey;
static NSHashTable<UIView *> *Middles;
static NSString *const MiddleName=@"AWECommentInputViewSwiftImpl.CommentInputViewMiddleContainer";
static NSString *const InputName=@"AWECommentInputViewSwiftImpl.CommentInputContainerView";

static NSString *Text(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static NSString *Work(id model) {
    for (NSString *key in @[@"itemID", @"awemeID"]) {
        NSString *value=DY778Identifier(DY778Read(model,key));
        if (value.length && ![value isEqualToString:@"0"]) return value;
    }
    return nil;
}
static NSString *AuthorCaption(id model) {
    for (NSString *key in @[@"descriptionString", @"originTextDesc", @"itemTitle", @"title", @"caption"]) {
        NSString *value=[Text(DY778Read(model,key)) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!value.length) continue;
        if (value.length<=6000) return value;
        NSRange range=[value rangeOfComposedCharacterSequenceAtIndex:6000];
        return [value substringToIndex:range.location];
    }
    return nil;
}
static BOOL Visible(UIView *v) {
    if (!v.window || !CGRectIntersectsRect([v convertRect:v.bounds toView:v.window],v.window.bounds)) return NO;
    for (;v;v=v.superview) if (v.hidden || v.alpha<.01) return NO;
    return YES;
}
static UIControl *FindControl(UIView *root,NSString *identifier) {
    if (!root) return nil;
    NSMutableArray *todo=[NSMutableArray arrayWithObject:root];
    for (NSUInteger n=0;todo.count && n<350;n++) {
        UIView *v=todo.lastObject; [todo removeLastObject];
        if ([v isKindOfClass:UIControl.class] && [v.accessibilityIdentifier isEqual:identifier]) return (id)v;
        [todo addObjectsFromArray:v.subviews];
    }
    return nil;
}
static id Ancestor(UIResponder *node,Class cls) {
    for (NSUInteger i=0;node && i<96;i++,node=node.nextResponder) if ([node isKindOfClass:cls]) return node;
    return nil;
}
static NSURL *MediaURL(id object,unsigned depth) {
    if (!object || depth>4) return nil;
    if ([object isKindOfClass:NSString.class]) object=[NSURL URLWithString:object];
    if ([object isKindOfClass:NSURL.class])
        return [[object scheme].lowercaseString isEqual:@"https"] ? object : nil;
    if ([object isKindOfClass:NSArray.class]) {
        for (id item in object) { NSURL *u=MediaURL(item,depth+1); if (u) return u; }
    } else for (NSString *key in @[@"originURLList",@"URLList",@"urlList",@"originURL",@"url"]) {
        NSURL *u=MediaURL(DY778Read(object,key),depth+1); if (u) return u;
    }
    return nil;
}
static NSArray *Photos(id model) {
    NSArray *rows=DY778Read(model,@"images");
    if (![rows isKindOfClass:NSArray.class] || !rows.count) rows=DY778Read(model,@"albumImages");
    if (![rows isKindOfClass:NSArray.class]) return @[];
    NSMutableArray *urls=[NSMutableArray new];
    for (id row in rows) {
        NSURL *u=MediaURL(row,0);
        if (!u) for (NSString *k in @[@"urlModel",@"displayImage",@"originImage"]) { u=MediaURL(DY778Read(row,k),0); if (u) break; }
        if (u) [urls addObject:u];
    }
    return urls;
}
static BOOL TopLevel(id input) {
    return [input respondsToSelector:NSSelectorFromString(@"commentModel")] && [input respondsToSelector:NSSelectorFromString(@"generalCommentModel")] &&
        !DY778Read(input,@"commentModel") && !DY778Read(input,@"generalCommentModel") && !Text(DY778Read(input,@"inputPrefixText")).length;
}
static BOOL HasMedia(id input) {
    return [DY778Read(input,@"hasVisualAttachment") boolValue] || [DY778Read(input,@"selectedImageModels") count] ||
        DY778Read(input,@"selectedSticker") || DY778Read(input,@"selectedAudioModel") || [DY778Read(input,@"isPublishingMediaAlbumVideo") boolValue];
}

static UIViewController *PanelFor(UIView *view) { return Ancestor(view,NSClassFromString(@"AWECommentContainerViewController")); }
static NSString *PlayingWork(id owner) {
    NSString *work=Work(DY778Read(owner,@"currentAweme"));
    if (work.length) return work;
    id current=DY778Read(owner,@"currentVideoController");
    return Work(DY778Read(current,@"model") ?: DY778Read(current,@"awemeModel"));
}
static id FeedOwner(UIViewController *panel) {
    if (!panel) return nil;
    id context=DY778Read(panel,@"feedPageContext");
    if (PlayingWork(context).length) return context;
    id interaction=DY778Read(panel,@"interactionViewController");
    for (UIViewController *start in @[panel,interaction ?: NSNull.null]) {
        if (![start isKindOfClass:UIViewController.class]) continue;
        UIViewController *p=start;
        for (NSUInteger i=0;p && i<32;i++,p=p.parentViewController ?: p.presentingViewController) {
            if (PlayingWork(p).length) return p;
        }
    }
    return nil;
}
static BOOL MatchesWork(UIViewController *panel,UIView *input,NSString *work) {
    return work.length && [work isEqual:Work(DY778Read(panel,@"model"))] && [work isEqual:Work(DY778Read(input,@"model"))];
}
static BOOL UsableWindow(UIWindow *window) {
    return window && !window.hidden && window.alpha>=.01 && window.rootViewController && window.windowLevel==UIWindowLevelNormal;
}

@interface DY778AICommentTask : NSObject
@property(nonatomic,weak) UIView *middle,*input;
@property(nonatomic,weak) UIViewController *panel;
@property(nonatomic,weak) id feed;
@property(nonatomic,strong) UIWindowScene *scene;
@property(nonatomic,weak) UIWindow *originWindow,*progressWindow;
@property(nonatomic,strong) DY778AIAnalysis *job;
@property(nonatomic,copy) NSString *work,*account,*token,*caption,*persona,*modelName,*key,*mode,*effort;
@property(nonatomic,copy) NSString *result,*staged,*issue,*progressMessage,*pendingNotice;
@property(nonatomic,strong) NSURL *endpoint,*video,*remote;
@property(nonatomic,copy) NSArray *photos,*parts;
@property(nonatomic,weak) UIAlertController *alert;
@property(nonatomic) BOOL submitted,submitting,busy,preparing,awaitingText;
@property(nonatomic) NSUInteger revision,binding,accountGeneration;
- (void)openInMiddle:(UIView *)middle;
- (void)pressed:(UIButton *)button;
- (void)cancel;
@end
static DY778AICommentTask *CommentTask;

@implementation DY778AICommentTask
- (BOOL)live:(NSUInteger)rev {
    if (self.revision!=rev || !self.work.length || !DY778Bool(@"aiComment.enabled") ||
        UIApplication.sharedApplication.applicationState==UIApplicationStateBackground) return NO;
    NSString *account=DY778CurrentAccountID() ?: @"";
    NSUInteger generation;
    NSString *observed=DY778AccountScopeCaptureKnownID(&generation);
    if (generation!=self.accountGeneration || ![self.account isEqual:account] || ![account isEqual:observed]) return NO;
    NSString *playing=PlayingWork(self.feed);
    return !playing.length || [playing isEqual:self.work];
}
- (BOOL)matchesFeedAtPanel {
    NSString *playing=PlayingWork(FeedOwner(self.panel));
    return !playing.length || [playing isEqual:self.work];
}
- (BOOL)hasCurrentSurface {
    return UIApplication.sharedApplication.applicationState==UIApplicationStateActive &&
        Visible(self.middle) && self.panel.viewIfLoaded.window==self.middle.window &&
        !self.panel.isBeingDismissed && self.panel==PanelFor(self.middle) &&
        self.input==Ancestor(self.middle,NSClassFromString(InputName)) &&
        MatchesWork(self.panel,self.input,self.work) && TopLevel(self.input) && [self matchesFeedAtPanel];
}
- (BOOL)current:(NSUInteger)rev { return [self live:rev] && [self hasCurrentSurface]; }
- (void)detach {
    self.binding++;
    self.submitting=NO; self.staged=nil;
    self.middle=nil; self.input=nil; self.panel=nil;
    UIAlertController *alert=self.alert; self.alert=nil;
    if (alert.presentingViewController) [alert dismissViewControllerAnimated:NO completion:nil];
}
- (void)finishProgress {
    if (self.token) DY778DismissProgressToast(@"aiComment",self.token);
    self.token=nil; self.progressMessage=nil; self.progressWindow=nil; self.busy=NO;
}
- (void)cancel {
    self.revision++;
    [self.job cancel]; self.job=nil;
    [self detach]; [self finishProgress];
    self.work=nil; self.account=nil; self.feed=nil; self.scene=nil; self.originWindow=nil;
    self.parts=nil; self.photos=nil; self.video=nil; self.remote=nil; self.result=nil; self.issue=nil;
    self.key=nil; self.caption=nil; self.persona=nil; self.pendingNotice=nil; self.awaitingText=NO; self.submitted=NO;
}
- (UIWindow *)toastWindow {
    NSArray<UIWindow *> *windows=self.scene ? self.scene.windows : UIApplication.sharedApplication.windows;
    UIWindow *candidate=nil;
    for (UIWindow *window in windows) {
        if (window.windowScene!=self.scene || !UsableWindow(window)) continue;
        if (window.isKeyWindow) return window;
        if (window==self.originWindow || !candidate) candidate=window;
    }
    return candidate ?: (!self.scene && !self.originWindow.windowScene && UsableWindow(self.originWindow) ? self.originWindow : nil);
}
- (void)showProgress {
    UIWindow *window=[self toastWindow];
    if (!self.busy || !self.progressMessage.length || !window) return;
    self.progressWindow=window;
    if (!self.token) self.token=NSUUID.UUID.UUIDString;
    NSString *token=self.token;
    NSUInteger rev=self.revision;
    __weak typeof(self) weak=self;
    DY778BeginProgressToastInWindow(@"aiComment",token,self.progressMessage,^{
        if ([weak live:rev] && [weak.token isEqual:token]) [weak cancel];
    },window,^BOOL { return [weak live:rev] && [weak.token isEqual:token] && [weak toastWindow]==window; });
}
- (void)progress:(NSString *)message {
    self.pendingNotice=nil; self.progressMessage=message;
    [self showProgress];
}
- (void)deliverNotice {
    NSString *message=self.pendingNotice;
    if (!message.length || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
    UIWindow *window=[self toastWindow]; if (!window) return;
    NSUInteger rev=self.revision;
    __weak typeof(self) weak=self;
    DY778ShowToastInWindow(@"aiComment",message,window,^BOOL {
        return [weak live:rev] && weak.pendingNotice==message && [weak toastWindow]==window;
    },^{ if (weak.pendingNotice==message) weak.pendingNotice=nil; });
}
- (void)notice:(NSString *)message {
    self.pendingNotice=message; [self deliverNotice];
}
- (void)watch:(NSUInteger)rev {
    __weak typeof(self) weak=self;
    NSTimeInterval delay=self.busy ? .4 : 2;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        typeof(self) self=weak;
        if (!self || rev!=self.revision || !self.work) return;
        if (![self live:rev]) { [self cancel]; return; }
        if (self.middle && UIApplication.sharedApplication.applicationState==UIApplicationStateActive && ![self hasCurrentSurface]) [self detach];
        if (self.busy && self.progressWindow!=[self toastWindow]) [self showProgress];
        if (self.pendingNotice) [self deliverNotice];
        [self watch:rev];
    });
}
- (BOOL)canPresent {
    return [self current:self.revision] && !self.panel.presentedViewController && !self.alert.presentingViewController;
}
- (void)preview:(NSString *)issue {
    if (![self canPresent]) {
        NSString *message=issue.length ? [NSString stringWithFormat:@"AI 评论：%@。回到本作品点 AI 查看",issue] : @"AI 评论已生成，回到本作品的评论区点 AI 查看";
        [self notice:message]; return;
    }
    self.pendingNotice=nil;
    NSUInteger rev=self.revision,binding=self.binding;
    NSString *shown=self.result;
    NSString *message=issue.length && shown.length ? [NSString stringWithFormat:@"%@\n\n%@",issue,shown] : (issue ?: shown);
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"AI 评论" message:message preferredStyle:UIAlertControllerStyleAlert];
    self.alert=alert;
    __weak typeof(self) weak=self;
    __weak UIAlertController *dialog=alert;
    void (^action)(NSString *,dispatch_block_t)=^(NSString *name,dispatch_block_t run) {
        [dialog addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
            DY778AfterAlertDismissal(dialog,^{ if (weak.binding==binding && [weak current:rev]) run(); });
        }]];
    };
    if (!self.submitted) action(@"重新生成",^{ [weak generate]; });
    if (shown.length) {
        action(@"复制",^{ UIPasteboard.generalPasteboard.string=shown; DY778Toast(@"已复制"); });
        if (!self.submitted) action(@"一键发布",^{ if ([weak.result isEqual:shown]) [weak publish:shown]; });
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
    [self.panel presentViewController:alert animated:YES completion:nil];
}
- (void)complete:(NSString *)reply issue:(NSString *)issue {
    [self finishProgress];
    if (reply.length) self.result=reply;
    self.issue=issue;
    [self preview:issue];
}
- (void)timeoutPreparing:(BOOL)preparing {
    NSUInteger rev=self.revision;
    __weak typeof(self) weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(preparing ? 75 : 150)*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if (![weak live:rev] || !weak.busy || weak.preparing!=preparing) return;
        [weak.job cancel]; [weak complete:nil issue:preparing ? @"读取画面超时，可重新生成" : @"模型回复超时，可重新生成"];
    });
}
- (void)request {
    NSUInteger rev=self.revision;
    if (![self live:rev]) return;
    self.busy=YES; self.preparing=NO;
    [self timeoutPreparing:NO]; [self progress:@"正在生成评论…"];
    NSDictionary *body=DY778AIRequestBodyWithEffort(self.modelName,self.persona,self.caption,self.parts,self.result,self.effort);
    if (!body) { [self complete:nil issue:@"当前作品没有可用的文案或画面"]; return; }
    __weak typeof(self) weak=self;
    [self.job request:self.endpoint key:self.key body:body completion:^(NSString *reply,NSString *err) {
        if (![weak live:rev] || !weak.busy || weak.preparing) return;
        [weak complete:reply issue:err];
    }];
}
- (void)confirmText:(NSUInteger)rev binding:(NSUInteger)binding {
    if (self.binding!=binding || !self.awaitingText || ![self current:rev]) return;
    self.awaitingText=NO; self.parts=@[]; [self request];
}
- (void)askText {
    [self finishProgress];
    if (!self.caption.length) { [self complete:nil issue:@"没有读到本条作品的画面和文案，请重试"]; return; }
    self.awaitingText=YES;
    if (![self canPresent]) { [self notice:@"未发送文案。回到本作品的评论区点 AI，可确认仅用文案生成"]; return; }
    self.pendingNotice=nil;
    NSString *message=[self.mode isEqual:@"text"] ? @"继续后，模型只会收到作者文案和人设。" : @"这次没有读到画面。继续后，模型只会收到作者文案和人设。";
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"仅根据文案生成？" message:message preferredStyle:UIAlertControllerStyleAlert];
    self.alert=alert;
    NSUInteger rev=self.revision,binding=self.binding;
    __weak typeof(self) weak=self;
    __weak UIAlertController *dialog=alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"继续" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
        DY778AfterAlertDismissal(dialog,^{ [weak confirmText:rev binding:binding]; });
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a){
        if (weak.revision==rev && weak.binding==binding) [weak cancel];
    }]];
    [self.panel presentViewController:alert animated:YES completion:nil];
}
- (BOOL)loadSettings {
    NSURL *endpoint=DY778AIEndpoint(DY778String(@"aiComment.base"));
    NSString *model=DY778String(@"aiComment.model");
    if (!endpoint || !model.length) { DY778Toast(@"请先在「评论设置 → AI 评论」设置服务地址并选择模型"); return NO; }
    NSString *persona=DY778String(@"aiComment.personaPreset");
    if (!persona.length) persona=DY778String(@"aiComment.persona");
    if (!persona.length) {
        DY778EditAICommentSetting(self.panel,@"aiComment.persona",^{ DY778Toast(@"人设已保存，点 AI 开始生成"); });
        return NO;
    }
    NSString *mode=DY778String(@"aiComment.mode");
    if (![mode isEqual:self.mode]) self.parts=nil;
    self.endpoint=endpoint; self.modelName=model; self.persona=persona; self.mode=mode;
    self.effort=DY778String(@"aiComment.reasoningEffort"); self.key=DY778AIKey(endpoint);
    return YES;
}
- (void)generate {
    if (self.submitting || self.submitted || self.busy || ![self current:self.revision]) return;
    if (![self loadSettings]) return;
    [self.job cancel]; self.job=[DY778AIAnalysis new];
    self.issue=nil; self.awaitingText=NO; self.busy=YES;
    NSUInteger rev=++self.revision; [self watch:rev];
    if (self.parts) { [self request]; return; }
    if ([self.mode isEqual:@"text"]) { [self askText]; return; }
    self.preparing=YES;
    [self timeoutPreparing:YES]; [self progress:@"正在分析作品画面…"];
    __weak typeof(self) weak=self;
    [self.job prepareVideo:self.video remote:self.remote photos:self.photos mode:self.mode completion:^(NSArray *parts){
        if (![weak live:rev] || !weak.busy || !weak.preparing) return;
        if (!parts.count) { [weak askText]; return; }
        weak.parts=parts; [weak request];
    }];
}
- (void)openInMiddle:(UIView *)middle {
    if (!Visible(middle) || !DY778Bool(@"aiComment.enabled")) return;
    UIViewController *panel=PanelFor(middle); UIView *input=Ancestor(middle,NSClassFromString(InputName));
    if (!panel || panel.isBeingDismissed || panel.viewIfLoaded.window!=middle.window) return;
    if (!TopLevel(input)) { DY778Toast(@"请先返回一级评论输入框"); return; }
    id model=DY778Read(panel,@"model");
    NSString *work=Work(model);
    id feed=FeedOwner(panel);
    NSString *playing=PlayingWork(feed);
    if (!MatchesWork(panel,input,work) || (playing.length && ![playing isEqual:work])) {
        DY778Toast(@"当前作品与评论区尚未对上，请重新打开评论区"); return;
    }
    if (self.work && (![self.work isEqual:work] || ![self live:self.revision] || self.scene!=middle.window.windowScene)) [self cancel];
    if (self.middle!=middle || self.input!=input || self.panel!=panel) {
        [self detach]; self.middle=middle; self.input=input; self.panel=panel;
    }
    self.originWindow=middle.window; self.scene=middle.window.windowScene;
    if (feed) self.feed=feed;
    if (self.submitting) return;
    if (self.busy) { [self showProgress]; return; }
    if (self.awaitingText) { [self askText]; return; }
    if (self.result.length || self.issue.length) { [self preview:self.submitted ? @"已交给抖音发送" : self.issue]; return; }
    (void)DY778CurrentAccountID();
    NSUInteger generation;
    self.account=DY778AccountScopeCaptureKnownID(&generation); self.accountGeneration=generation;
    self.work=work; self.caption=AuthorCaption(model);
    id video=DY778Read(model,@"video"),cache=DY778Read(video,@"localVideoCacheURL");
    self.video=[cache isKindOfClass:NSURL.class] && [cache isFileURL] && [NSFileManager.defaultManager isReadableFileAtPath:[cache path]] ? cache : nil;
    self.remote=MediaURL(DY778Read(video,@"playURL"),0); self.photos=Photos(model);
    [self generate];
}
- (void)pressed:(UIButton *)button { [self openInMiddle:Ancestor(button,NSClassFromString(MiddleName))]; }
- (void)sendWhenReady:(NSString *)text revision:(NSUInteger)rev attempts:(NSUInteger)left {
    if (self.revision!=rev || !self.submitting || self.submitted) return;
    if (![self current:rev]) { self.submitting=NO; return; }
    UIView *input=self.input;
    UIControl *send=FindControl(input,@"CommentInputViewSendButton");
    BOOL correct=[Text(DY778Read(input,@"plainText")) isEqual:text] && !HasMedia(input);
    BOOL onScreen=send && CGRectIntersectsRect([send convertRect:send.bounds toView:input.window],input.window.bounds);
    BOOL available=(Visible(send) && onScreen) || DY778CommentToolbarHidesAvailableSend(send);
    if (correct && send.enabled && available && [DY778Read(input,@"hasContentToSend") boolValue]) {
        for (id target in send.allTargets) {
            if (![[send actionsForTarget:target forControlEvent:UIControlEventTouchUpInside] containsObject:@"handleSendButton"]) continue;
            self.submitted=YES; self.submitting=NO;
            [send sendActionsForControlEvents:UIControlEventTouchUpInside];
            if (self.submitted) DY778Toast(@"已交给抖音发送");
            return;
        }
    }
    if (correct && left) {
        __weak typeof(self) weak=self;
        NSUInteger binding=self.binding;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/15),dispatch_get_main_queue(),^{
            if (weak.binding==binding) [weak sendWhenReady:text revision:rev attempts:left-1];
        }); return;
    }
    self.submitting=NO;
    [self preview:@"原生发送尚未就绪。可检查输入框后手动发送，或复制评论。"];
}
- (void)publish:(NSString *)text {
    if (![self current:self.revision] || self.submitting || self.submitted || ![text isEqual:self.result]) return;
    UIView *input=self.input;
    UITextView *editor=DY778Read(DY778Read(input,@"textView"),@"internalTextView");
    NSString *draft=DY778Read(input,@"plainText");
    if (![editor isKindOfClass:UITextView.class] || !editor.editable || ![draft isKindOfClass:NSString.class] || HasMedia(input) ||
        ((draft.length || editor.text.length || [DY778Read(input,@"hasContentToSend") boolValue]) &&
        !([self.staged isEqual:text] && [draft isEqual:text] && [editor.text isEqual:text]))) {
        [self preview:@"请先处理已有草稿、附件或不可编辑的输入框。评论仍可复制。"]; return;
    }
    self.submitting=YES;
    if (!draft.length) {
        if (![editor becomeFirstResponder] || ![self current:self.revision] || editor.text.length || HasMedia(input)) {
            self.submitting=NO; [self preview:@"输入框状态已变，请检查后重试"]; return;
        }
        [editor insertText:text];
        self.staged=text;
    }
    [self sendWhenReady:text revision:self.revision attempts:10];
}
@end

static void Layout(UIView *middle) {
    if (middle.window) [Middles addObject:middle];
    UIViewController *panel=middle.window ? PanelFor(middle) : nil;
    UIView *input=panel ? Ancestor(middle,NSClassFromString(InputName)) : nil;
    if (CommentTask.middle==middle && (CommentTask.input!=input || CommentTask.panel!=panel || !Visible(middle))) [CommentTask detach];
    if (!input || !panel) { DY778RestoreAICommentToolbar(middle); return; }
    if (CommentTask.work && middle.window.windowScene==CommentTask.scene && !panel.isBeingDismissed && panel.viewIfLoaded.window==middle.window) {
        NSString *work=Work(DY778Read(panel,@"model"));
        if (work.length && ![work isEqual:CommentTask.work] && MatchesWork(panel,input,work) && Visible(middle)) {

            CGRect bounds=middle.bounds;
            CGPoint point=[middle convertPoint:CGPointMake(CGRectGetMidX(bounds),CGRectGetMidY(bounds)) toView:middle.window];
            UIView *front=[middle.window hitTest:point withEvent:nil];
            if (front && [front isDescendantOfView:middle] && [CommentTask toastWindow]==middle.window) [CommentTask cancel];
        }
    }
    BOOL enabled=DY778Bool(@"aiComment.enabled");
    UIButton *button=nil;
    if (enabled && TopLevel(input)) {
        button=objc_getAssociatedObject(middle,&ButtonKey);
        if (!button) {
            button=[UIButton buttonWithType:UIButtonTypeSystem];
            button.accessibilityIdentifier=@"DY778AICommentButton"; button.accessibilityLabel=@"AI 评论";
            [button setTitle:@"AI" forState:UIControlStateNormal];
            button.titleLabel.font=[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
            [button addTarget:CommentTask action:@selector(pressed:) forControlEvents:UIControlEventTouchUpInside];
            objc_setAssociatedObject(middle,&ButtonKey,button,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        DY778ApplyButtonAsset(button,@"aiComment.icon");
    }
    DY778LayoutAICommentToolbar(middle,button);
}
static void InvalidateContext(id owner,id replacement,BOOL changingWork) {
    if (!NSThread.isMainThread || !CommentTask.work || (CommentTask.input!=owner && CommentTask.panel!=owner)) return;

    if (!replacement) { [CommentTask detach]; return; }
    NSString *next=changingWork ? Work(replacement) : nil;
    if (changingWork && [CommentTask.work isEqual:next]) return;
    if (Visible(CommentTask.middle) && !CommentTask.panel.isBeingDismissed && (!changingWork || next.length)) [CommentTask cancel];
    else [CommentTask detach];
}
static void InstallContextHooks(NSMutableSet *installed) {
    for (NSString *type in @[InputName,@"AWECommentContainerViewController"]) {
        Class cls=NSClassFromString(type);
        for (NSString *name in @[@"setModel:",@"setCommentModel:",@"setGeneralCommentModel:",@"commentPanelDidDismiss"]) {
            SEL sel=NSSelectorFromString(name);
            NSString *key=[type stringByAppendingString:name];
            Method m=cls ? class_getInstanceMethod(cls,sel) : NULL;
            if (!m || [installed containsObject:key]) continue;
            NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)];
            BOOL argument=[name hasSuffix:@":"];
            if (strcmp(sig.methodReturnType,"v") || sig.numberOfArguments!=(argument?3u:2u) ||
                (argument && [sig getArgumentTypeAtIndex:2][0]!='@')) continue;
            __block IMP old=NULL;
            BOOL work=[name isEqual:@"setModel:"];
            IMP hook=argument ? imp_implementationWithBlock(^(id owner,id value) {
                if (value || work) InvalidateContext(owner,value,work);
                ((void(*)(id,SEL,id))old)(owner,sel,value);
            }) : imp_implementationWithBlock(^(id owner) {
                InvalidateContext(owner,nil,NO);
                ((void(*)(id,SEL))old)(owner,sel);
            });
            if (DY778Hook(cls,sel,hook,&old)) [installed addObject:key]; else imp_removeBlock(hook);
        }
    }
}
static void InstallAIHooks(void) {
    static NSMutableSet *installed;
    if (!installed) installed=[NSMutableSet new];
    InstallContextHooks(installed);
    Class cls=NSClassFromString(MiddleName);
    if (!cls) return;
    for (NSString *name in @[@"layoutSubviews",@"didMoveToWindow"]) {
        if ([installed containsObject:name]) continue;
        SEL sel=NSSelectorFromString(name);
        Method method=class_getInstanceMethod(cls,sel);
        if (!method) continue;
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        if (sig.numberOfArguments!=2 || strcmp(sig.methodReturnType,"v")) continue;
        __block IMP old=NULL;
        IMP hook=imp_implementationWithBlock(^(UIView *v) {
            ((void(*)(id,SEL))old)(v,sel);
            if (NSThread.isMainThread) Layout(v);
        });
        if (DY778Hook(cls,sel,hook,&old)) [installed addObject:name]; else imp_removeBlock(hook);
    }
}
static void Published(NSNotification *note) {
    if (!CommentTask.submitted || ![CommentTask live:CommentTask.revision]) return;
    id comment=note.userInfo[@"responseCommentModel"],request=note.userInfo[@"sendCommentRequestModel"];
    NSString *work=DY778Identifier(DY778Read(comment,@"awemeID"));
    NSString *cid=DY778Identifier(DY778Read(comment,@"commentID"));
    if (!cid.length || [cid isEqual:@"0"] || ![CommentTask.work isEqual:work] ||
        ![work isEqual:DY778Identifier(DY778Read(request,@"awemeID"))] || ![CommentTask.result isEqual:Text(DY778Read(comment,@"content"))]) return;
    [CommentTask cancel]; DY778SuccessToast(@"评论已发布");
}
void DY778InstallAIComment(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{DY778InstallAIComment();}); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        CommentTask=[DY778AICommentTask new];
        Middles=[NSHashTable weakObjectsHashTable];
        NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
        [center addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *n){
            if ([n.userInfo[NSLoadedClasses] containsObject:MiddleName] || [n.userInfo[NSLoadedClasses] containsObject:InputName] || [n.userInfo[NSLoadedClasses] containsObject:@"AWECommentContainerViewController"]) dispatch_async(dispatch_get_main_queue(),^{InstallAIHooks();});
        }];
        [center addObserverForName:DY778PreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
            NSString *key=n.userInfo[@"key"];
            if (key.length && ![key hasPrefix:@"aiComment."]) return;
            if (!DY778Bool(@"aiComment.enabled") && CommentTask.work) [CommentTask cancel];
            for (UIView *v in Middles.allObjects) [v setNeedsLayout];
        }];
        [center addObserverForName:DY778AccountScopeChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
            if (CommentTask.work && ![CommentTask live:CommentTask.revision]) [CommentTask cancel];
        }];
        [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){ [CommentTask cancel]; }];
        [center addObserverForName:UISceneDidDisconnectNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
            if (n.object==CommentTask.scene) [CommentTask cancel];
        }];
        [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
            if ([CommentTask live:CommentTask.revision]) { [CommentTask showProgress]; [CommentTask deliverNotice]; }
        }];
        [center addObserverForName:UIWindowDidBecomeKeyNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
            if ((CommentTask.busy || CommentTask.pendingNotice) && n.object==[CommentTask toastWindow] && [CommentTask live:CommentTask.revision]) {
                [CommentTask showProgress]; [CommentTask deliverNotice];
            }
        }];
        [center addObserverForName:@"AWECommentDidPublishSuccessNotification" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){ Published(n); }];
    });
    InstallAIHooks();
}
