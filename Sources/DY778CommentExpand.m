// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778CommentExpand.h"
#import "DY778CommentExpandPolicy.h"
#import "DY778Core.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

@interface DY778CommentExpansion : NSObject {
@public DY778CommentExpandState state;
}
@end
@implementation DY778CommentExpansion
@end

@interface DY778CommentExpansionSession : NSObject
@property(nonatomic, strong) NSMutableDictionary<NSString *, DY778CommentExpansion *> *records;
@property(nonatomic) NSUInteger dispatchDepth;
@property(nonatomic, weak) UIViewController *owner;
@property(nonatomic, weak) UICollectionView *list;
@property(nonatomic) BOOL busy, scanning, scanPending, suspended, closed;
@property(nonatomic) NSTimeInterval resumeAfter;
@end
@implementation DY778CommentExpansionSession
- (instancetype)init {
    if ((self = [super init])) _records = [NSMutableDictionary dictionary];
    return self;
}
@end

@interface DY778CommentExpansionBinding : NSObject
@property(nonatomic, copy) NSString *identity;
@property(nonatomic) uint64_t generation;
@property(nonatomic) uint64_t pendingTicket;
@property(nonatomic, weak) DY778CommentExpansionSession *session;
@property(nonatomic, weak) DY778CommentExpansion *record;
@property(nonatomic, weak) id model;
@property(nonatomic, weak) id section;
@end
@implementation DY778CommentExpansionBinding
@end

static void DY778CESchedule(DY778CommentExpansionSession *session);
static void DY778CEUserAction(UIControl *sender);

@interface DY778CommentExpansionTouch : NSObject
@property(nonatomic, weak) DY778CommentExpansionSession *session;
@property(nonatomic, weak) DY778CommentExpansion *record;
@property(nonatomic, weak) UIView *cell;
@property(nonatomic, weak) DY778CommentExpansionBinding *binding;
@property(nonatomic) uint64_t generation;
- (void)userAction:(UIControl *)sender;
@end
@implementation DY778CommentExpansionTouch
- (void)userAction:(UIControl *)sender { DY778CEUserAction(sender); }
@end

static char DY778CEBindingKey, DY778CESessionKey, DY778CEIdentityKey, DY778CETouchKey, DY778CEModelTokenKey;
static NSHashTable<UIView *> *DY778CECells;
static char DY778CEContentPreparedKey;
static NSUInteger DY778CEUserDispatchDepth;
static __weak DY778CommentExpansionBinding *DY778CERenderBinding;
static NSMutableSet<NSString *> *DY778CEHooks;
static void DY778CEInspect(UIView *cell);
static void DY778CERefreshBinding(UIView *cell);

static Class DY778CEClass(NSString *name) {
    NSString *module = @"AWECommentPanelListSwiftImpl";
    return NSClassFromString([module stringByAppendingFormat:@".%@", name]) ?:
        NSClassFromString([NSString stringWithFormat:@"_TtC%lu%@%lu%@", (unsigned long)module.length, module, (unsigned long)name.length, name]);
}
static id DY778CEObject(id object, NSString *key) {
    if (!object) return nil;
    SEL sel = NSSelectorFromString(key);
    Method method = class_getInstanceMethod(object_getClass(object), sel);
    char type[32] = {0};
    if (method && method_getNumberOfArguments(method) == 2) {
        method_getReturnType(method, type, sizeof(type));
        if (type[0] == '@') return ((id (*)(id, SEL))objc_msgSend)(object, sel);
    }
    for (NSString *name in @[key, [@"_" stringByAppendingString:key]]) {
        Ivar slot = class_getInstanceVariable(object_getClass(object), name.UTF8String);
        const char *encoding = slot ? ivar_getTypeEncoding(slot) : NULL;
        if (encoding && encoding[0] == '@') return object_getIvar(object, slot);
    }
    return nil;
}
static NSString *DY778CEModelIdentity(id model, NSUInteger depth) {
    if (!model || depth > 3) return nil;
    NSString *bound = objc_getAssociatedObject(model, &DY778CEIdentityKey);
    if (bound.length) return bound;
    Class commentClass = NSClassFromString(@"AWECommentModel");
    if (commentClass && [model isKindOfClass:commentClass]) {
        NSString *commentID = DY778Identifier(DY778CEObject(model, @"commentID"));
        NSString *awemeID = DY778Identifier(DY778CEObject(model, @"awemeID"));
        if (commentID.length && commentID.length <= 128 && awemeID.length <= 128)
            return [NSString stringWithFormat:@"%@/%@", awemeID ?: @"", commentID];
        return nil;
    }
    if ([model isKindOfClass:NSArray.class]) {
        if ([model count] > 32) return nil;
        NSString *unique = nil;
        for (id item in model) {
            NSString *identity = DY778CEModelIdentity(item, depth + 1);
            if (!identity) continue;
            if (unique && ![unique isEqualToString:identity]) return nil;
            unique = identity;
        }
        return unique;
    }
    for (NSString *key in @[@"commentModel", @"model", @"data", @"viewModel", @"viewmodel", @"modelsArray"]) {
        id child = DY778CEObject(model, key);
        NSString *identity = child != model ? DY778CEModelIdentity(child, depth + 1) : nil;
        if (identity.length) return identity;
    }
    return nil;
}
static NSString *DY778CEBindingIdentity(id model, id section) {
    if (!model) return nil;
    NSString *identity = DY778CEModelIdentity(model, 0);
    if (identity.length) return identity;
    id sectionModel = DY778CEObject(section, @"viewModel");
    id models = DY778CEObject(sectionModel, @"modelsArray");
    if ([models isKindOfClass:NSArray.class] && [models count] == 1 && [models firstObject] == model) {
        identity = DY778CEModelIdentity(sectionModel, 0);
        if (identity.length) {
            objc_setAssociatedObject(model, &DY778CEIdentityKey, identity, OBJC_ASSOCIATION_COPY_NONATOMIC);
            return identity;
        }
    }
    Class cls = NSClassFromString(@"AWECommentCellViewModel");
    if (!cls || ![model isKindOfClass:cls]) return nil;
    // Swift 字段不可读时，身份只跟随本次传入的评论模型，不使用 cell 或正文匹配。
    NSString *token = objc_getAssociatedObject(model, &DY778CEModelTokenKey);
    if (!token) {
        token = [@"model/" stringByAppendingString:NSUUID.UUID.UUIDString];
        objc_setAssociatedObject(model, &DY778CEModelTokenKey, token, OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
    return token;
}
static UIViewController *DY778CEOwner(UIView *view) {
    Class expected = DY778CEClass(@"CommentViewController");
    for (UIResponder *item = view; item; item = item.nextResponder) {
        if ([item isKindOfClass:UIViewController.class]) {
            UIViewController *controller = (UIViewController *)item;
            for (UIViewController *parent = controller; parent; parent = parent.parentViewController)
                if (expected && [parent isKindOfClass:expected]) return parent;
        }
    }
    return nil;
}
static BOOL DY778CEVisible(UIView *view, UIView *cell) {
    if (!view.window || !cell.window) return NO;
    for (UIView *v = view; v; v = v.superview) if (v.hidden || v.alpha < 0.01) return NO;
    if (view.window != cell.window) return NO;
    CGRect frame = CGRectIntersection([cell convertRect:cell.bounds toView:cell.window], cell.window.bounds);
    for (UIView *v = cell.superview; v && !CGRectIsEmpty(frame); v = v.superview)
        if (v.clipsToBounds) frame = CGRectIntersection(frame, [v convertRect:v.bounds toView:cell.window]);
    return !CGRectIsEmpty(frame) && !CGRectIsNull(frame);
}
static NSArray<UIView *> *DY778CENodes(UIView *root, NSUInteger limit) {
    if (!root) return @[];
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < queue.count && queue.count < limit; i++) {
        for (UIView *child in queue[i].subviews) {
            if (queue.count >= limit) break;
            [queue addObject:child];
        }
    }
    return queue;
}
static NSString *DY778CEButtonText(UIButton *button) {
    NSMutableArray<NSString *> *labels = [NSMutableArray array];
    if (button.currentTitle.length) [labels addObject:button.currentTitle];
    if (button.titleLabel.text.length) [labels addObject:button.titleLabel.text];
    for (UIView *child in DY778CENodes(button, 12))
        if ([child isKindOfClass:UILabel.class] && ((UILabel *)child).text.length) [labels addObject:((UILabel *)child).text];
    NSString *result = nil;
    for (NSString *label in labels) {
        NSString *text = [label stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (![@[@"展开", @"收起"] containsObject:text]) continue;
        if (result && ![result isEqualToString:text]) return nil;
        result = text;
    }
    return result;
}
static UIButton *DY778CEButton(UIView *cell, NSString **text) {
    Class labelClass = DY778CEClass(@"BaseCellCommentLabel");
    UIButton *match = nil;
    for (UIView *label in DY778CENodes(cell, 160)) {
        if (!labelClass || ![label isKindOfClass:labelClass] || ![label.accessibilityIdentifier isEqualToString:@"CommentNewCellContentView"]) continue;
        NSMutableOrderedSet<UIButton *> *controls = [NSMutableOrderedSet orderedSet];
        for (UIView *child in label.subviews) if ([child isKindOfClass:UIButton.class]) [controls addObject:(UIButton *)child];
        for (UIView *child in DY778CENodes(label, 64)) if ([child isKindOfClass:UIButton.class]) [controls addObject:(UIButton *)child];
        for (UIButton *button in controls) {
            if (!DY778CEVisible(button, cell)) continue;
            NSString *title = DY778CEButtonText(button);
            if (!title || !button.enabled) continue;
            BOOL nativeAction = NO;
            for (id target in button.allTargets) {
                if ([target isKindOfClass:DY778CommentExpansionTouch.class]) continue;
                if ([button actionsForTarget:target forControlEvent:UIControlEventTouchUpInside].count) nativeAction = YES;
            }
            if (!nativeAction) continue;
            if (match && match != button) return nil;
            match = button;
            if (text) *text = title;
        }
    }
    return match;
}
static void DY778CETrack(UIButton *button, UIView *cell, DY778CommentExpansionBinding *binding) {
    DY778CommentExpansionTouch *touch = objc_getAssociatedObject(button, &DY778CETouchKey);
    if (!touch) {
        touch = [DY778CommentExpansionTouch new];
        objc_setAssociatedObject(button, &DY778CETouchKey, touch, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [button addTarget:touch action:@selector(userAction:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchUpInside | UIControlEventPrimaryActionTriggered];
    }
    touch.record = binding.record;
    touch.session = binding.session;
    touch.cell = cell;
    touch.binding = binding;
    touch.generation = binding.generation;
}
static void DY778CEBind(UIView *cell, NSString *identity) {
    Class cls = DY778CEClass(@"CommentNewCell");
    if (!NSThread.isMainThread || !cls || ![cell isKindOfClass:cls]) return;
    DY778CommentExpansionBinding *binding = objc_getAssociatedObject(cell, &DY778CEBindingKey);
    if (!binding) {
        binding = [DY778CommentExpansionBinding new];
        objc_setAssociatedObject(cell, &DY778CEBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DY778CECells addObject:cell];
    }
    if (!identity || ![binding.identity isEqualToString:identity]) {
        DY778CommentExpansion *old = binding.record;
        if (old && DY778CommentExpandCurrent(&old->state, binding.pendingTicket)) DY778CommentExpandCancel(&old->state);
        binding.pendingTicket = 0;
        binding.generation++;
        binding.identity = identity;
        binding.record = nil;
        binding.session = nil;
    }
}
static void DY778CERefreshBinding(UIView *cell) {
    if (!cell || !NSThread.isMainThread) return;
    DY778CommentExpansionBinding *binding = objc_getAssociatedObject(cell, &DY778CEBindingKey);
    NSString *identity = DY778CEBindingIdentity(binding.model, binding.section) ?: DY778CEModelIdentity(cell, 0);
    if (!binding || identity.length) {
        DY778CommentExpansion *previous = binding.record;
        NSString *oldIdentity = binding.identity;
        if (previous && binding.model && [oldIdentity hasPrefix:@"model/"] && identity.length && ![identity hasPrefix:@"model/"]) {
            DY778CommentExpansionSession *session = binding.session;
            DY778CommentExpansion *known = [session.records objectForKey:identity];
            if (session && (!known || known == previous)) {
                [session.records removeObjectForKey:oldIdentity];
                [session.records setObject:previous forKey:identity];
                binding.identity = identity;
                return;
            }
        }
        DY778CEBind(cell, identity);
        if (previous && [oldIdentity hasPrefix:@"model/"] && identity && ![oldIdentity isEqualToString:identity]) {
            binding = objc_getAssociatedObject(cell, &DY778CEBindingKey);
            if (previous->state.userSelected || previous->state.resolved) {
                DY778CommentExpansionSession *session = objc_getAssociatedObject(DY778CEOwner(cell), &DY778CESessionKey);
                DY778CommentExpansion *record = [session.records objectForKey:identity];
                if (session && !record && session.records.count < 2048) {
                    record = [DY778CommentExpansion new];
                    [session.records setObject:record forKey:identity];
                }
                if (record) {
                    record->state.userSelected |= previous->state.userSelected;
                    record->state.resolved |= previous->state.resolved;
                    binding.record = record;
                    binding.session = session;
                }
            }
        }
    }
}
static void DY778CEBindSource(UIView *cell, id model, id section) {
    if (!NSThread.isMainThread) return;
    DY778CommentExpansionBinding *binding = objc_getAssociatedObject(cell, &DY778CEBindingKey);
    if (model && binding.model == model) {
        if (section) binding.section = section;
        DY778CERefreshBinding(cell);
        return;
    }
    DY778CommentExpansion *previous = binding.record;
    if (model && binding.model && binding.model != model && previous) {
        if (DY778CommentExpandCurrent(&previous->state, binding.pendingTicket)) DY778CommentExpandCancel(&previous->state);
        binding.pendingTicket = 0;
        binding.generation++;
        if (previous->state.resolved && !previous->state.userSelected) {
            previous->state.resolved = false;
            previous->state.attempts = 0;
        }
    }
    DY778CEBind(cell, DY778CEBindingIdentity(model, section));
    binding = objc_getAssociatedObject(cell, &DY778CEBindingKey);
    binding.model = model;
    binding.section = section;
}
static DY778CommentExpansionSession *DY778CESession(UIViewController *owner) {
    if (!owner) return nil;
    DY778CommentExpansionSession *session = objc_getAssociatedObject(owner, &DY778CESessionKey);
    if (!session) {
        session = [DY778CommentExpansionSession new];
        session.owner = owner;
        objc_setAssociatedObject(owner, &DY778CESessionKey, session, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return session;
}
static BOOL DY778CEReady(DY778CommentExpansionSession *session) {
    UIViewController *owner = session.owner;
    UICollectionView *list = session.list;
    return DY778Bool(@"comments.enabled") && !session.closed && !session.suspended && owner.isViewLoaded &&
        owner.view.window && !owner.isBeingDismissed && !owner.presentedViewController && list.window &&
        !list.tracking && !list.dragging && !list.decelerating && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}
static void DY778CEUserAction(UIControl *sender) {
    DY778CommentExpansionTouch *touch = objc_getAssociatedObject(sender, &DY778CETouchKey);
    DY778CommentExpansionSession *session = touch.session;
    DY778CommentExpansionBinding *binding = touch.binding;
    if (!session || session.dispatchDepth || !binding || binding.generation != touch.generation ||
        objc_getAssociatedObject(touch.cell, &DY778CEBindingKey) != binding) return;
    DY778CommentExpansion *record = touch.record;
    if (record) DY778CommentExpandUser(&record->state);
    DY778CERefreshBinding(touch.cell);
    record = binding.record;
    if (record) DY778CommentExpandUser(&record->state);
    session.resumeAfter = NSProcessInfo.processInfo.systemUptime + 0.45;
    DY778CESchedule(session);
}
static void DY778CEControlAction(UIControl *control, SEL action, id target, UIEvent *event, IMP original) {
    DY778CommentExpansionTouch *touch = objc_getAssociatedObject(control, &DY778CETouchKey);
    BOOL userAction = touch && !touch.session.dispatchDepth;
    if (touch) DY778CEUserAction(control);
    if (userAction) DY778CEUserDispatchDepth++;
    @try { ((void (*)(id, SEL, SEL, id, id))original)(control, @selector(sendAction:to:forEvent:), action, target, event); }
    @finally { if (userAction) DY778CEUserDispatchDepth--; }
}
static void DY778CERelease(DY778CommentExpansionSession *session) {
    session.busy = NO;
    session.resumeAfter = MAX(session.resumeAfter, NSProcessInfo.processInfo.systemUptime + 0.16);
    DY778CESchedule(session);
}
static void DY778CEConfirm(UIView *cell, DY778CommentExpansionBinding *binding, DY778CommentExpansionSession *session,
                          DY778CommentExpansion *record, uint64_t generation, uint64_t ticket, NSUInteger probe) {
    DY778CERefreshBinding(cell);
    if (!DY778CommentExpandCurrent(&record->state, ticket)) { DY778CERelease(session); return; }
    DY778CommentExpansionBinding *current = objc_getAssociatedObject(cell, &DY778CEBindingKey);
    if (!DY778Bool(@"comments.enabled") || session.closed || session.suspended || current != binding ||
        current.generation != generation || current.session != session || !DY778CEVisible(cell, cell)) {
        DY778CommentExpandCancel(&record->state); DY778CERelease(session); return;
    }
    NSString *title = nil;
    DY778CEButton(cell, &title);
    if ([title isEqualToString:@"收起"] || probe >= 5) {
        DY778CommentExpandFinish(&record->state, ticket, [title isEqualToString:@"收起"]);
        DY778CERelease(session);
        return;
    }
    __weak UIView *weakCell = cell;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DY778CEConfirm(weakCell, binding, session, record, generation, ticket, probe + 1);
    });
}
static void DY778CESchedule(DY778CommentExpansionSession *session) {
    if (!session || session.scanPending || session.closed || session.suspended || !DY778Bool(@"comments.enabled")) return;
    session.scanPending = YES;
    NSTimeInterval delay = MAX(0.06, session.resumeAfter - NSProcessInfo.processInfo.systemUptime);
    __weak DY778CommentExpansionSession *weakSession = session;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DY778CommentExpansionSession *current = weakSession;
        if (!current) return;
        current.scanPending = NO;
        if (!DY778CEReady(current) || current.busy) return;
        if (NSProcessInfo.processInfo.systemUptime < current.resumeAfter) { DY778CESchedule(current); return; }
        Class cellClass = DY778CEClass(@"CommentNewCell");
        NSArray<UICollectionViewCell *> *cells = [current.list.visibleCells sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
            if (CGRectGetMinY(a.frame) < CGRectGetMinY(b.frame)) return NSOrderedAscending;
            if (CGRectGetMinY(a.frame) > CGRectGetMinY(b.frame)) return NSOrderedDescending;
            return NSOrderedSame;
        }];
        current.scanning = YES;
        @try {
            for (UIView *cell in cells)
                if (cellClass && [cell isKindOfClass:cellClass] && DY778CEOwner(cell) == current.owner) DY778CEInspect(cell);
        } @finally { current.scanning = NO; }
    });
}
static void DY778CEInspect(UIView *cell) {
    if (!NSThread.isMainThread || !DY778Bool(@"comments.enabled")) return;
    DY778CERefreshBinding(cell);
    DY778CommentExpansionBinding *binding = objc_getAssociatedObject(cell, &DY778CEBindingKey);
    if (!binding.identity.length || !DY778CEVisible(cell, cell)) return;
    DY778CommentExpansionSession *session = DY778CESession(DY778CEOwner(cell));
    if (!session || session.closed) return;
    for (UIView *parent = cell.superview; parent; parent = parent.superview)
        if ([parent isKindOfClass:UICollectionView.class]) { session.list = (UICollectionView *)parent; break; }
    NSString *title = nil;
    UIButton *button = DY778CEButton(cell, &title);
    if (!button) return;
    DY778CommentExpansion *record = [session.records objectForKey:binding.identity];
    if (!record && session.records.count < 2048) {
        record = [DY778CommentExpansion new];
        [session.records setObject:record forKey:binding.identity];
    }
    if (!record) return;
    binding.session = session;
    binding.record = record;
    DY778CETrack(button, cell, binding);
    if ([title isEqualToString:@"收起"]) {
        if (!record->state.pending) record->state.resolved = true;
        return;
    }
    if (record->state.resolved && !record->state.userSelected && !record->state.pending) record->state.resolved = false;
    if (record->state.userSelected || record->state.attempts >= 3) return;
    if (!session.scanning) { DY778CESchedule(session); return; }
    if (session.busy || !DY778CEReady(session) || NSProcessInfo.processInfo.systemUptime < session.resumeAfter) return;
    uint64_t ticket = DY778CommentExpandBegin(&record->state, YES, YES);
    if (!ticket) return;
    session.busy = YES;
    binding.pendingTicket = ticket;
    uint64_t generation = binding.generation;
    __weak UIView *weakCell = cell;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *current = weakCell;
        DY778CERefreshBinding(current);
        DY778CommentExpansionBinding *bound = objc_getAssociatedObject(current, &DY778CEBindingKey);
        if (!DY778CommentExpandCurrent(&record->state, ticket)) { DY778CERelease(session); return; }
        if (!DY778CEReady(session) || bound != binding || bound.generation != generation || bound.session != session ||
            DY778CEOwner(current) != session.owner || !DY778CEVisible(current, current) ||
            NSProcessInfo.processInfo.systemUptime < session.resumeAfter) {
            DY778CommentExpandCancel(&record->state); DY778CERelease(session); return;
        }
        NSString *title = nil;
        UIButton *action = DY778CEButton(current, &title);
        if (!action || ![title isEqualToString:@"展开"]) {
            DY778CommentExpandFinish(&record->state, ticket, [title isEqualToString:@"收起"]);
            DY778CERelease(session); return;
        }
        DY778CETrack(action, current, bound);
        if (!DY778CommentExpandDispatch(&record->state, ticket)) { DY778CERelease(session); return; }
        session.dispatchDepth++;
        @try { [action sendActionsForControlEvents:UIControlEventTouchUpInside]; }
        @finally { session.dispatchDepth--; }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DY778CEConfirm(weakCell, binding, session, record, generation, ticket, 0);
        });
    });
}
static BOOL DY778CESignature(Method method, const char *types) {
    if (!method || method_getNumberOfArguments(method) != strlen(types) + 1) return NO;
    char buffer[128] = {0};
    method_getReturnType(method, buffer, sizeof(buffer));
    if (buffer[0] != types[0]) return NO;
    for (NSUInteger i = 1; types[i]; i++) {
        method_getArgumentType(method, (unsigned)i + 1, buffer, sizeof(buffer));
        if (types[i] == 'q' ? (buffer[0] != 'q' && buffer[0] != 'Q') :
            types[i] == 'B' ? (buffer[0] != 'B' && buffer[0] != 'c') : buffer[0] != types[i]) return NO;
    }
    return YES;
}
static void DY778CEPrimeContent(id content) {
    if (!content) return;
    @synchronized (content) {
        if (objc_getAssociatedObject(content, &DY778CEContentPreparedKey)) return;
        objc_setAssociatedObject(content, &DY778CEContentPreparedKey, @(YES), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!DY778Bool(@"comments.enabled")) return;
        if (NSThread.isMainThread) {
            DY778CommentExpansion *record = DY778CERenderBinding.record;
            if (DY778CEUserDispatchDepth || (record && record->state.userSelected)) return;
        }
        Method getter = class_getInstanceMethod(object_getClass(content), @selector(expanded));
        Method setter = class_getInstanceMethod(object_getClass(content), @selector(setExpanded:));
        if (!DY778CESignature(getter, "B") || !DY778CESignature(setter, "vB")) return;
        if (!((BOOL (*)(id, SEL))method_getImplementation(getter))(content, @selector(expanded)))
            ((void (*)(id, SEL, BOOL))method_getImplementation(setter))(content, @selector(setExpanded:), YES);
    }
}
static void DY778CEWithRenderBinding(UIView *cell, void (^render)(void)) {
    if (!NSThread.isMainThread) { render(); return; }
    DY778CommentExpansionBinding *previous = DY778CERenderBinding;
    DY778CERenderBinding = objc_getAssociatedObject(cell, &DY778CEBindingKey);
    @try { render(); } @finally { DY778CERenderBinding = previous; }
}
static void DY778CEHook(Class cls, NSString *selector, const char *signature, id (^make)(IMP)) {
    if (!cls) return;
    NSString *key = [NSString stringWithFormat:@"%@.%@", NSStringFromClass(cls), selector];
    if ([DY778CEHooks containsObject:key]) return;
    SEL sel = NSSelectorFromString(selector);
    Method method = class_getInstanceMethod(cls, sel);
    if (!DY778CESignature(method, signature)) return;
    IMP hook = imp_implementationWithBlock(make(method_getImplementation(method)));
    IMP installedOriginal = NULL;
    BOOL installed = DY778Hook(cls, sel, hook, &installedOriginal);
    DY778RecordHook([@"comment.expand." stringByAppendingString:key], installed);
    if (installed) {
        [DY778CEHooks addObject:key];
    } else imp_removeBlock(hook);
}
void DY778InstallCommentExpand(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DY778InstallCommentExpand(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DY778CECells = [NSHashTable weakObjectsHashTable];
        DY778CEHooks = [NSMutableSet set];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key = note.userInfo[@"key"];
            if (key.length && ![key isEqualToString:@"comments.enabled"]) return;
            for (UIView *cell in DY778CECells.allObjects) {
                DY778CommentExpansionBinding *binding = objc_getAssociatedObject(cell, &DY778CEBindingKey);
                DY778CommentExpansion *record = binding.record;
                if (record && record->state.pending) DY778CommentExpandCancel(&record->state);
                DY778CEInspect(cell);
            }
        }];
    });
    Class contentClass = DY778CEClass(@"CommentContentViewModel");
    DY778CEHook(contentClass, @"calculateHeight", "d", ^id(IMP original) {
        return ^double(id content) {
            DY778CEPrimeContent(content);
            return ((double (*)(id, SEL))original)(content, @selector(calculateHeight));
        };
    });
    DY778CEHook(contentClass, @"build", "@", ^id(IMP original) {
        return ^id(id content) {
            DY778CEPrimeContent(content);
            return ((id (*)(id, SEL))original)(content, @selector(build));
        };
    });
    DY778CEHook(contentClass, @"buildIfNeeded:", "@B", ^id(IMP original) {
        return ^id(id content, BOOL force) {
            DY778CEPrimeContent(content);
            return ((id (*)(id, SEL, BOOL))original)(content, @selector(buildIfNeeded:), force);
        };
    });
    DY778CEHook(UIControl.class, @"sendAction:to:forEvent:", "v:@@", ^id(IMP original) {
        return ^(UIControl *control, SEL action, id target, UIEvent *event) {
            DY778CEControlAction(control, action, target, event, original);
        };
    });
    Class controllerClass = DY778CEClass(@"CommentViewController");
    DY778CEHook(controllerClass, @"viewDidLayoutSubviews", "v", ^id(IMP original) {
        return ^(UIViewController *controller) {
            ((void (*)(id, SEL))original)(controller, @selector(viewDidLayoutSubviews));
            DY778CESchedule(objc_getAssociatedObject(controller, &DY778CESessionKey));
        };
    });
    DY778CEHook(controllerClass, @"viewDidAppear:", "vB", ^id(IMP original) {
        return ^(UIViewController *controller, BOOL animated) {
            ((void (*)(id, SEL, BOOL))original)(controller, @selector(viewDidAppear:), animated);
            DY778CommentExpansionSession *session = objc_getAssociatedObject(controller, &DY778CESessionKey);
            session.suspended = NO;
            for (UIView *cell in DY778CECells.allObjects) if (DY778CEOwner(cell) == controller) DY778CEInspect(cell);
            DY778CESchedule(session);
        };
    });
    DY778CEHook(controllerClass, @"viewWillDisappear:", "vB", ^id(IMP original) {
        return ^(UIViewController *controller, BOOL animated) {
            DY778CommentExpansionSession *session = objc_getAssociatedObject(controller, &DY778CESessionKey);
            session.suspended = YES;
            for (DY778CommentExpansion *record in session.records.allValues) DY778CommentExpandCancel(&record->state);
            ((void (*)(id, SEL, BOOL))original)(controller, @selector(viewWillDisappear:), animated);
        };
    });
    for (NSString *selector in @[@"scrollViewDidScroll:", @"scrollViewDidEndDecelerating:", @"scrollViewDidEndScrollingAnimation:",
                                 @"listDidPerformBatchUpdatesWithCollectionView:", @"listDidReloadDataWithCollectionView:"]) {
        DY778CEHook(controllerClass, selector, "v@", ^id(IMP original) {
            SEL sel = NSSelectorFromString(selector);
            return ^(UIViewController *controller, id list) {
                ((void (*)(id, SEL, id))original)(controller, sel, list);
                if (!DY778Bool(@"comments.enabled")) return;
                DY778CommentExpansionSession *session = DY778CESession(controller);
                if ([list isKindOfClass:UICollectionView.class] && DY778CEOwner(list) == controller) session.list = list;
                DY778CESchedule(session);
            };
        });
    }
    DY778CEHook(controllerClass, @"scrollViewDidEndDragging:willDecelerate:", "v@B", ^id(IMP original) {
        SEL sel = NSSelectorFromString(@"scrollViewDidEndDragging:willDecelerate:");
        return ^(UIViewController *controller, id list, BOOL decelerate) {
            ((void (*)(id, SEL, id, BOOL))original)(controller, sel, list, decelerate);
            DY778CESchedule(objc_getAssociatedObject(controller, &DY778CESessionKey));
        };
    });
    Class cellClass = DY778CEClass(@"CommentNewCell");
    for (NSString *selector in @[@"layoutSubviews", @"didMoveToWindow"]) {
        DY778CEHook(cellClass, selector, "v", ^id(IMP original) {
            SEL sel = NSSelectorFromString(selector);
            return ^(UIView *cell) {
                ((void (*)(id, SEL))original)(cell, sel);
                if (!objc_getAssociatedObject(cell, &DY778CEBindingKey)) DY778CEBind(cell, nil);
                DY778CEInspect(cell);
            };
        });
    }
    Class labelClass = DY778CEClass(@"BaseCellCommentLabel");
    for (NSString *selector in @[@"layoutSubviews", @"didMoveToWindow"]) {
        DY778CEHook(labelClass, selector, "v", ^id(IMP original) {
            SEL sel = NSSelectorFromString(selector);
            return ^(UIView *label) {
                ((void (*)(id, SEL))original)(label, sel);
                UIView *parent = label.superview;
                for (NSUInteger depth = 0; parent && depth < 12; depth++, parent = parent.superview) {
                    if (cellClass && [parent isKindOfClass:cellClass]) { DY778CEInspect(parent); break; }
                }
            };
        });
    }
    DY778CEHook(labelClass, @"didAddSubview:", "v@", ^id(IMP original) {
        return ^(UIView *label, UIView *child) {
            ((void (*)(id, SEL, id))original)(label, @selector(didAddSubview:), child);
            UIView *parent = label.superview;
            for (NSUInteger depth = 0; parent && depth < 12; depth++, parent = parent.superview)
                if (cellClass && [parent isKindOfClass:cellClass]) { DY778CEInspect(parent); break; }
        };
    });
    DY778CEHook(cellClass, @"prepareForReuse", "v", ^id(IMP original) {
        return ^(UIView *cell) {
            DY778CEBind(cell, nil);
            DY778CommentExpansionBinding *binding = objc_getAssociatedObject(cell, &DY778CEBindingKey);
            binding.model = nil;
            binding.section = nil;
            ((void (*)(id, SEL))original)(cell, @selector(prepareForReuse));
        };
    });
    Class section = DY778CEClass(@"CommentSectionController");
    for (NSString *selector in @[@"configCell:index:model:", @"sectionWillDisplayCell:index:model:"]) {
        DY778CEHook(section, selector, "v@q@", ^id(IMP original) {
            SEL sel = NSSelectorFromString(selector);
            return ^(id object, UIView *cell, long long index, id model) {
                DY778CEBindSource(cell, model, object);
                DY778CEWithRenderBinding(cell, ^{ ((void (*)(id, SEL, id, long long, id))original)(object, sel, cell, index, model); });
                if (DY778CEBindingIdentity(model, object)) DY778CEBindSource(cell, model, object);
                DY778CERefreshBinding(cell);
                DY778CEInspect(cell);
            };
        });
    }
    DY778CEHook(NSClassFromString(@"AWECommentCellViewModel"), @"renderOn:", "v@", ^id(IMP original) {
        return ^(id object, UIView *cell) {
            DY778CEBindSource(cell, object, nil);
            DY778CEWithRenderBinding(cell, ^{ ((void (*)(id, SEL, id))original)(object, NSSelectorFromString(@"renderOn:"), cell); });
            DY778CERefreshBinding(cell);
            DY778CEInspect(cell);
        };
    });
    DY778CEHook(DY778CEClass(@"CommentSectionViewModelService"), @"makeCommentSectionViewModelWithModel:context:", "@@@", ^id(IMP original) {
        SEL sel = NSSelectorFromString(@"makeCommentSectionViewModelWithModel:context:");
        return ^id(id object, id model, id context) {
            id result = ((id (*)(id, SEL, id, id))original)(object, sel, model, context);
            NSString *identity = DY778CEModelIdentity(model, 0);
            if (result) objc_setAssociatedObject(result, &DY778CEIdentityKey, identity, OBJC_ASSOCIATION_COPY_NONATOMIC);
            return result;
        };
    });
    DY778CEHook(controllerClass, @"viewDidDisappear:", "vB", ^id(IMP original) {
        return ^(UIViewController *controller, BOOL animated) {
            BOOL closing = controller.isBeingDismissed || controller.isMovingFromParentViewController || controller.navigationController.isBeingDismissed;
            ((void (*)(id, SEL, BOOL))original)(controller, @selector(viewDidDisappear:), animated);
            if (closing) {
                DY778CommentExpansionSession *session = objc_getAssociatedObject(controller, &DY778CESessionKey);
                session.closed = YES;
                for (DY778CommentExpansion *record in session.records.allValues) DY778CommentExpandCancel(&record->state);
                objc_setAssociatedObject(controller, &DY778CESessionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        };
    });
}
