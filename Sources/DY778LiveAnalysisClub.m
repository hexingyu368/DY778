// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisClub.h"
#import "DY778LiveAnalysisModel.h"
#import "DY778LiveAnalysisTransport.h"
#import "DY778LiveAnalysisSession.h"
#import "DY778LiveIdentity.h"
#import "DY778Core.h"

@interface DY778LAClubSession ()
@property(nonatomic,copy) NSString *room,*account;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSDictionary *> *targets,*cache;
@property(nonatomic,strong) NSMutableDictionary<NSString *,DY778LAClient *> *active;
@property(nonatomic,strong) NSMutableArray<NSString *> *queue;
@property(nonatomic) NSUInteger revision,generation,failures;
@property(nonatomic) BOOL stopped,pumping,guest;
@property(nonatomic) NSTimeInterval retryAfter;
@end

@implementation DY778LAClubSession
- (instancetype)initWithRoom:(NSString *)room {
    if ((self=[super init])) {
        _room=DY778LAIdentifier(room); _account=DY778CurrentAccountID() ?: @"";
        _revision=DY778LACredentialRevision(); _targets=[NSMutableDictionary new]; _cache=[NSMutableDictionary new];
        _active=[NSMutableDictionary new]; _queue=[NSMutableArray new];
    } return self;
}
- (BOOL)current {
    return !self.stopped && self.room.length && [self.account isEqual:DY778CurrentAccountID() ?: @""] &&
        self.revision==DY778LACredentialRevision() && DY778Bool(@"liveAnalysis.enabled");
}
- (NSString *)scope:(NSString *)key { return [NSString stringWithFormat:@"%@:%lu:%@:%@",self.account,(unsigned long)self.revision,self.room,key]; }
- (BOOL)fresh:(NSDictionary *)state key:(NSString *)key {
    NSTimeInterval age=NSDate.date.timeIntervalSince1970-[DY778LAText(state[@"clubChecked"]) doubleValue];
    return [state[@"clubScope"] isEqual:[self scope:key]] && ![state[@"fanClubGuest"] boolValue] &&
        ![state[@"fanClubLoading"] boolValue] && age>=0 && age<60;
}
- (NSMutableDictionary *)state:(NSString *)key loading:(BOOL)loading error:(NSString *)error {
    NSDictionary *row=self.targets[key];
    return [@{@"room":row[@"room"],@"uid":row[@"uid"],@"fanClubTotal":@"",@"clubChecked":@0,@"clubScope":[self scope:key],
        @"fanClubLoading":@(loading),@"fanClubGuest":@(self.guest),@"fanClubError":error ?: @""} mutableCopy];
}
- (void)publish:(NSDictionary *)state key:(NSString *)key {
    NSDictionary *row=self.targets[key]; if (!row || ![self current]) return;
    BOOL changed=NO; for (NSString *field in state) if (![state[field] isEqual:row[field]]) { changed=YES; break; }
    if (!changed) return;
    NSMutableDictionary *next=[row mutableCopy]; [next addEntriesFromDictionary:state]; self.targets[key]=next;
    if (self.changed) self.changed(state);
}
- (void)cancelRequests {
    NSArray *clients=self.active.allValues; [self.active removeAllObjects]; [self.queue removeAllObjects];
    for (DY778LAClient *client in clients) [client cancel];
}
- (void)pauseRequests {
    NSMutableArray *pending=[self.queue mutableCopy]; [pending addObjectsFromArray:self.active.allKeys];
    self.retryAfter=NSProcessInfo.processInfo.systemUptime+60; [self cancelRequests];
    for (NSString *key in pending) if (self.targets[key]) [self publish:[self state:key loading:NO error:@"粉丝团人数读取暂缓，稍后重试"] key:key];
}
- (void)pump {
    if (self.pumping || self.guest || ![self current] || DY778LiveIdentityGuestForRoom(self.room)) return;
    self.pumping=YES;
    while (self.active.count<2 && self.queue.count && [self current] && !self.guest && !DY778LiveIdentityGuestForRoom(self.room) && NSProcessInfo.processInfo.systemUptime>=self.retryAfter) {
        NSString *key=self.queue.firstObject; [self.queue removeObjectAtIndex:0];
        NSDictionary *row=self.targets[key]; if (!row || self.active[key]) continue;
        NSString *room=row[@"room"], *uid=row[@"uid"];
        DY778LAClient *client=[DY778LAClient new]; self.active[key]=client;
        NSUInteger generation=self.generation; __weak typeof(self) weak=self; __weak DY778LAClient *weakClient=client;
        [client get:@"club" params:@{@"room_id":room,@"anchor_id":uid,@"sec_anchor_id":DY778LAText(row[@"sec"]),@"open":@1,@"source":@1} completion:^(NSDictionary *value,NSError *error) {
            DY778LAClubSession *s=weak;
            if (!s || generation!=s.generation || !weakClient || s.active[key]!=weakClient) return;
            if (![s current]) { [s stop]; return; }
            if (DY778LiveIdentityGuestForRoom(s.room)) { [s cancelRequests]; return; }
            [s.active removeObjectForKey:key]; if (!s.targets[key]) return;
            NSDictionary *info=!error ? DY778LAClubInfo(value,room,uid) : nil;
            NSMutableDictionary *state=[s state:key loading:NO error:info ? @"" : (error.localizedDescription ?: @"暂未取得粉丝团人数")];
            if (info) [state addEntriesFromDictionary:info];
            state[@"clubChecked"]=@(NSDate.date.timeIntervalSince1970); s.cache[key]=state.copy;
            s.failures=info ? 0 : s.failures+1; [s publish:state key:key];
            if (!info && (s.failures>=3 || error.code==401 || error.code==403 || error.code==429 || [DY778LAInteger(value[@"status_code"]) isEqual:@"20003"])) [s pauseRequests];
            [s pump];
        }];
    }
    self.pumping=NO;
}
- (void)updateAnchors:(NSArray<NSDictionary *> *)anchors force:(BOOL)force {
    if (![self current]) { [self stop]; return; }
    NSMutableDictionary *targets=[NSMutableDictionary new]; NSMutableArray *order=[NSMutableArray new];
    for (id value in anchors) {
        NSDictionary *row=DY778LAObject(value); NSString *room=DY778LAIdentifier(row[@"room"]), *uid=DY778LAIdentifier(row[@"uid"]);
        if (!room || !uid) continue;
        NSString *key=[room stringByAppendingFormat:@":%@",uid]; if (targets[key]) continue;
        targets[key]=row; [order addObject:key]; if (order.count==101) break;
    }
    self.targets=targets;
    BOOL guest=!self.account.length || DY778LiveIdentityGuestForRoom(self.room);
    if (force || guest!=self.guest) {
        self.generation++; [self cancelRequests]; [self.cache removeAllObjects]; self.retryAfter=0; self.failures=0;
    }
    self.guest=guest;
    for (NSString *key in self.active.allKeys) if (!targets[key]) { DY778LAClient *client=self.active[key]; [self.active removeObjectForKey:key]; [client cancel]; }
    for (NSString *key in self.cache.allKeys) if (!targets[key]) [self.cache removeObjectForKey:key];
    [self.queue removeAllObjects];
    for (NSString *key in order) {
        if (![self current]) { [self stop]; return; }
        if (guest) { [self publish:[self state:key loading:NO error:@"游客身份暂未读取粉丝团人数"] key:key]; continue; }
        if (self.active[key]) continue;
        NSDictionary *cached=self.cache[key], *row=targets[key];
        if (!force && !cached && [self fresh:row key:key]) {
            NSMutableDictionary *restored=[self state:key loading:NO error:DY778LAText(row[@"fanClubError"])];
            restored[@"fanClubTotal"]=DY778LAInteger(row[@"fanClubTotal"]); restored[@"clubChecked"]=row[@"clubChecked"];
            self.cache[key]=cached=restored.copy;
        }
        if (!force && [self fresh:cached key:key]) { [self publish:cached key:key]; continue; }
        BOOL paused=NSProcessInfo.processInfo.systemUptime<self.retryAfter;
        [self publish:[self state:key loading:!paused error:paused ? @"粉丝团人数读取暂缓，稍后重试" : @""] key:key];
        if (!paused) [self.queue addObject:key];
    }
    [self pump];
}
- (void)stop { self.stopped=YES; self.generation++; [self cancelRequests]; [self.targets removeAllObjects]; [self.cache removeAllObjects]; }
- (void)dealloc { for (DY778LAClient *client in _active.allValues) [client cancel]; }
@end
