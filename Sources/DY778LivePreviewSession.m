// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LivePreviewSession.h"
#include <math.h>

static double DY778PreviewVerificationCooldown;
static BOOL DY778PreviewVerificationValue(id value, NSUInteger depth) {
    if (!value || depth > 4) return NO;
    if ([value isKindOfClass:NSError.class]) {
        NSError *error=value;
        if (error.code==401 || error.code==403 || error.code==429) return YES;
        return DY778PreviewVerificationValue(error.localizedDescription,depth+1) ||
            DY778PreviewVerificationValue(error.userInfo,depth+1);
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        for (NSString *codeKey in @[@"status_code",@"code"]) {
            id code=[value objectForKey:codeKey];
            if (([code isKindOfClass:NSNumber.class] || [code isKindOfClass:NSString.class]) &&
                ([code integerValue]==401 || [code integerValue]==403 || [code integerValue]==429)) return YES;
        }
        for (NSString *key in @[@"status_msg",@"message",@"error",@"error_msg",@"prompt",@"description",
             NSLocalizedDescriptionKey,NSLocalizedFailureReasonErrorKey,NSUnderlyingErrorKey])
            if (DY778PreviewVerificationValue([value objectForKey:key],depth+1)) return YES;
    }
    if ([value isKindOfClass:NSString.class]) {
        NSString *text=[value lowercaseString];
        for (NSString *marker in @[@"登录验证",@"环境存在风险",@"安全验证",@"验证码",@"请登录",@"访问频繁",
            @"频繁请求",@"请求频繁",@"操作频繁",@"操作过于频繁",@"环境异常",@"环境风险",@"验证后",
            @"验证失败",@"登录后",@"too many requests",@"rate limit",@"risk",@"captcha",@"verify login",@"login required",@"unauthorized",@"forbidden"])
            if ([text rangeOfString:marker].location!=NSNotFound) return YES;
    }
    return NO;
}
BOOL DY778PreviewVerificationFailure(id value) { return DY778PreviewVerificationValue(value,0); }

id<DY778PreviewHostNode> DY778PreviewCanonicalHost(id<DY778PreviewHostNode> node) {
    id<DY778PreviewHostNode> host = node;

    for (id<DY778PreviewHostNode> current = node; current; current = [current dy778_previewParent]) {
        if ([current dy778_previewIsCell]) {
            if ([current dy778_previewIsCard]) host = [current dy778_previewContent];
            break;
        }
        if ([current dy778_previewIsCard]) host = current;
    }
    return host;
}

BOOL DY778PreviewNodeVisibleInHost(id<DY778PreviewHostNode> node, id<DY778PreviewHostNode> host) {
    if (!host) return NO;
    for (id<DY778PreviewHostNode> current = node; current; current = [current dy778_previewParent]) {
        if (![current dy778_previewIsVisible]) return NO;
        if (current == host) return YES;
    }
    return NO;
}

@implementation DY778PreviewMountRegistry
- (instancetype)init {
    if ((self = [super init])) _mounts = [NSHashTable weakObjectsHashTable];
    return self;
}
- (id<DY778PreviewMount>)mountForNode:(id<DY778PreviewHostNode>)node {
    id<DY778PreviewHostNode> host = DY778PreviewCanonicalHost(node);
    if (!host) return nil;

    for (id<DY778PreviewMount> previous in _mounts.allObjects) {
        id<DY778PreviewHostNode> previousHost = [previous previewHost];
        if (previousHost && previousHost != host && DY778PreviewCanonicalHost(previousHost) == host) {
            [previous retirePreviewMount];
            if ([previousHost dy778_previewMount] == previous) [previousHost dy778_setPreviewMount:nil];
            [_mounts removeObject:previous];
        }
    }
    return [host dy778_previewMount];
}
- (void)attachMount:(id<DY778PreviewMount>)mount {
    id<DY778PreviewHostNode> host = [mount previewHost];
    if (!host || DY778PreviewCanonicalHost(host) != host) { [mount retirePreviewMount]; return; }
    id<DY778PreviewMount> previous = [self mountForNode:host];
    if (previous && previous != mount) { [previous retirePreviewMount]; [_mounts removeObject:previous]; }

    [host dy778_setPreviewMount:mount];
    [_mounts addObject:mount];
}

- (NSArray *)allMounts { return _mounts.allObjects; }
- (BOOL)ownsMount:(id<DY778PreviewMount>)mount {
    id<DY778PreviewHostNode> host = [mount previewHost];
    return host && DY778PreviewCanonicalHost(host) == host && [host dy778_previewMount] == mount;
}
@end

@interface DY778PreviewRoomSession ()
@property(nonatomic, copy, readwrite) NSString *roomID;
@property(nonatomic, strong, readwrite) NSNumber *viewerCount;
@property(nonatomic, strong) NSNumber *lastModelCount;
@end
@implementation DY778PreviewRoomSession
@synthesize roomID = _roomID, viewerCount = _viewerCount, lastModelCount = _lastModelCount;
@synthesize roomStart = _roomStart, generation = _generation, requestInFlight = _requestInFlight, requestsSuspended = _requestsSuspended;
- (BOOL)bindRoomID:(NSString *)roomID {
    if ((_roomID == roomID) || [_roomID isEqualToString:roomID]) return NO;
    [self invalidateRequest];
    self.roomID = roomID;
    self.viewerCount = nil;
    self.lastModelCount = nil;
    _roomStart = 0;
    _failures = 0;
    _requestsSuspended = NO;
    _nextRequestAt = 0;
    return YES;
}
- (void)invalidateRequest {
    _generation++;
    _requestInFlight = NO;
}
- (void)observeModelCount:(NSNumber *)count start:(double)start {
    if (!_roomID.length) return;

    if (count && count.longLongValue >= 0 &&
        (!_viewerCount || ![_lastModelCount isEqualToNumber:count])) self.viewerCount = count;
    if (count) self.lastModelCount = count;
    if (!_roomStart && isfinite(start) && start > 0) _roomStart = start;
}
- (NSUInteger)beginRequestAt:(double)now interval:(double)interval {
    if (!_roomID.length || _requestInFlight || _requestsSuspended || !isfinite(now) || now < _nextRequestAt) return 0;
    @synchronized(DY778PreviewRoomSession.class) { if (now < DY778PreviewVerificationCooldown) return 0; }
    _requestInFlight = YES;
    _nextRequestAt = now + (isfinite(interval) ? fmax(2, fmin(10, interval)) : 3);
    return ++_generation;
}
- (void)suspendRequestsForVerificationAt:(double)now {
    _requestsSuspended = YES;
    [self invalidateRequest];
    if (isfinite(now)) @synchronized(DY778PreviewRoomSession.class) {
        DY778PreviewVerificationCooldown = fmax(DY778PreviewVerificationCooldown, now + 600);
    }
}
- (BOOL)finishRequest:(NSUInteger)generation roomID:(NSString *)roomID
               count:(NSNumber *)count start:(double)start at:(double)now {
    if (!_requestInFlight || generation != _generation || ![_roomID isEqualToString:roomID]) return NO;
    _requestInFlight = NO;

    _generation++;
    BOOL validCount = count && count.longLongValue >= 0;
    BOOL validStart = isfinite(start) && start > 0;
    if (validCount) self.viewerCount = count;
    if (validStart) _roomStart = start;
    if (validCount || validStart) _failures = 0;
    else {
        _failures = MIN(_failures + 1, 4u);
        _nextRequestAt = now + fmin(30, pow(2, (double)_failures));
        if (_failures >= 3) _requestsSuspended = YES;
    }
    return YES;
}
@end
