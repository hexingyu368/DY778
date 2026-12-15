// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisBoard.h"
#import "DY778LiveAnalysisModel.h"

static BOOL LAPresent(id v) { return ([v isKindOfClass:NSArray.class] || [v isKindOfClass:NSDictionary.class]) ? [v count]>0 : DY778LAText(v).length>0; }
static void LAOverlayFields(NSMutableDictionary *dst, NSDictionary *src, NSArray *keys) {
    for (NSString *k in keys) if (LAPresent(src[k])) dst[k]=src[k];
}
static NSArray *LAProfileFields(void) { return @[@"uid",@"sec",@"name",@"handle",@"avatarURLs",@"club"]; }
static NSArray *LADetailFields(void) { return @[@"online",@"total",@"likes",@"live",@"checked",@"error",@"roomNeedsLogin",@"roomOwnerUID",@"roomOwnerSec",@"pkActive",@"pkChecked"]; }
static NSArray *LAClubFields(void) { return @[@"fanClubTotal",@"clubChecked",@"clubScope",@"fanClubError",@"fanClubLoading",@"fanClubGuest"]; }
static void LACopyClubFields(NSMutableDictionary *dst,NSDictionary *src) {
    for (NSString *key in LAClubFields()) if (src[key]) dst[key]=src[key];
}
static BOOL LASamePerson(NSDictionary *a, NSDictionary *b) {
    if (LAPresent(a[@"uid"]) && LAPresent(b[@"uid"])) return [a[@"uid"] isEqual:b[@"uid"]];
    return LAPresent(a[@"sec"]) && [a[@"sec"] isEqual:b[@"sec"]];
}
static NSString *LARoomQueueKey(NSDictionary *row) {
    NSString *sec=DY778LAText(row[@"sec"]);
    if (sec.length) return sec;
    NSString *room=DY778LAIdentifier(row[@"room"]);
    return room ? [@"room:" stringByAppendingString:room] : nil;
}
static BOOL LAQueueMatches(NSDictionary *row, NSString *key) {
    if ([key hasPrefix:@"room:"]) return [row[@"room"] isEqual:[key substringFromIndex:5]];
    return key.length && [row[@"sec"] isEqual:key];
}
static BOOL LALoginRequired(NSError *error) {
    return error.code==401 && [error.domain isEqual:@"DY778.LiveAnalysis"];
}
static BOOL LARefused(NSError *e) { return e && (e.code==401 || e.code==403 || e.code==409 || e.code==429); }

@interface DY778LABoard ()
@property(nonatomic,copy) NSString *room,*status,*loadingSec,*rankError;
@property(nonatomic) BOOL busy,rankLoading,awaitingIdentity,hotAccepted,hotPending;
@property(nonatomic) uint64_t hotTimestamp,displayHour,refreshHour;
@property(nonatomic,copy) NSDictionary *current;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *rankRows;
@property(nonatomic,strong) NSDate *rankTime;
@property(nonatomic,copy) DY778LABoardRead reader;
@property(nonatomic,copy) NSArray<NSString *> *queue;
@property(nonatomic,copy) NSString *joinedSec;
@property(nonatomic,copy) void (^joinedReply)(NSDictionary *row);
@property(nonatomic) NSUInteger generation,hotGeneration,index,failures,streak;
- (BOOL)applyHot:(NSDictionary *)value;
- (NSDictionary *)rowForSec:(NSString *)sec;
- (void)loadRooms:(NSUInteger)generation skip:(NSString *)skip;
@end

@implementation DY778LABoard
- (instancetype)initWithRoom:(NSString *)room seed:(NSDictionary *)seed {
    if ((self=[super init])) {
        _room=[room copy]; _current=@{@"room":room,@"key":room}; _rankRows=[NSMutableArray new]; _status=@"";
        [self updateSeed:seed];
    } return self;
}
- (NSArray *)rows { return self.rankRows; }
- (BOOL)hotLoading { return self.hotPending; }
- (void)publish:(BOOL)orderChanged { if (self.changed) self.changed(orderChanged); }
- (void)updateSeed:(NSDictionary *)seed {
    if (![self.room isEqual:seed[@"room"]]) return;
    NSMutableDictionary *v=[self.current mutableCopy];
    if (LAPresent(seed[@"uid"]) && LAPresent(v[@"uid"]) && ![seed[@"uid"] isEqual:v[@"uid"]]) [v removeObjectsForKeys:LAClubFields()];
    LAOverlayFields(v,seed,LAProfileFields());
    if (!v[@"checked"]) LAOverlayFields(v,seed,@[@"online",@"likes",@"total",@"newFollowers"]);
    v[@"key"]=LAPresent(v[@"uid"]) ? v[@"uid"] : self.room; self.current=v;
}
- (void)applyPK:(NSDictionary *)state room:(NSString *)room {
    if (!room.length) return;
    NSDictionary *(^merge)(NSDictionary *)=^NSDictionary *(NSDictionary *row) {
        if (![row[@"room"] isEqual:room] || [row[@"pkChecked"] doubleValue]>[state[@"pkChecked"] doubleValue]) return row;
        NSMutableDictionary *next=[row mutableCopy]; LAOverlayFields(next,state,@[@"pkActive",@"pkChecked"]); return next;
    };
    self.current=merge(self.current);
    for (NSUInteger i=0;i<self.rankRows.count;i++) self.rankRows[i]=merge(self.rankRows[i]);
    [self publish:NO];
}
- (void)applyClub:(NSDictionary *)state {
    NSString *room=DY778LAIdentifier(state[@"room"]), *uid=DY778LAIdentifier(state[@"uid"]);
    if (!room || !uid) return;
    NSDictionary *(^merge)(NSDictionary *)=^NSDictionary *(NSDictionary *row) {
        if (![row[@"room"] isEqual:room] || ![row[@"uid"] isEqual:uid]) return row;
        NSMutableDictionary *next=[row mutableCopy];
        for (NSString *key in LAClubFields())
            if (state[key]) next[key]=state[key];
        return [next isEqual:row] ? row : next.copy;
    };
    NSDictionary *before=self.current; self.current=merge(before); BOOL changed=before!=self.current;
    for (NSUInteger i=0;i<self.rankRows.count;i++) { NSDictionary *row=self.rankRows[i], *next=merge(row); changed|=row!=next; self.rankRows[i]=next; }
    if (changed) [self publish:NO];
}
- (void)finish:(NSString *)message {
    self.rankLoading=NO; self.loadingSec=nil; self.busy=NO; self.queue=nil; self.reader=nil; self.status=message;
    [self publish:NO];
    if (self.joinedReply) [self completeJoin:@{@"error":message}];
}
- (void)completeJoin:(NSDictionary *)row {
    void (^reply)(NSDictionary *)=self.joinedReply;
    self.joinedReply=nil; self.joinedSec=nil; if (reply) reply(row);
}
- (BOOL)joinRoom:(NSString *)sec reply:(void (^)(NSDictionary *row))reply {
    if (!self.busy || !sec.length || !reply) return NO;
    NSUInteger pos=self.queue ? [self.queue indexOfObject:sec] : NSNotFound;
    BOOL active=[sec isEqual:self.loadingSec] || (self.rankLoading && [sec isEqual:self.current[@"sec"]]);
    if (!active && (pos==NSNotFound || pos<self.index)) return NO;
    if (pos!=NSNotFound && pos>self.index+1) {
        NSMutableArray *q=[self.queue mutableCopy]; [q removeObjectAtIndex:pos]; [q insertObject:sec atIndex:self.index+1]; self.queue=q;
    }
    self.joinedSec=sec; self.joinedReply=reply; return YES;
}
- (void)cancel {
    [self cancelHot];
    ++self.generation; self.awaitingIdentity=NO;
    if (self.busy) [self finish:@"更新已暂停，已取得的数据仍保留"];
}
- (void)cancelHot {
    ++self.hotGeneration; if (!self.hotPending) return;
    self.hotPending=NO; [self publish:NO];
}
- (BOOL)accept:(NSUInteger)g { return self.busy && self.generation==g; }

- (void)applyRoom:(NSDictionary *)detail error:(NSError *)error sec:(NSString *)sec {

    NSDictionary *(^merge)(NSDictionary *,BOOL)=^NSDictionary *(NSDictionary *row,BOOL current) {
        NSMutableDictionary *v=[row mutableCopy];
        if (error) {
            v[@"error"]=error.localizedDescription;
            if (LALoginRequired(error)) v[@"roomNeedsLogin"]=@YES;
            return v;
        }
        if ((LAPresent(row[@"uid"]) && LAPresent(detail[@"uid"]) && !LASamePerson(row,detail)) ||
            (current && LAPresent(detail[@"room"]) && ![detail[@"room"] isEqual:self.room])) {
            v[@"error"]=@"主播或直播间已变化"; return v;
        }
        LAOverlayFields(v,detail,LAProfileFields());
        BOOL sameRoom=[row[@"room"] isEqual:detail[@"room"]];
        if (!sameRoom) [v removeObjectsForKeys:LAClubFields()];
        if (LAPresent(detail[@"newFollowers"])) v[@"newFollowers"]=detail[@"newFollowers"];
        else if (!sameRoom) [v removeObjectForKey:@"newFollowers"];
        for (NSString *k in LADetailFields()) {
            if ([k hasPrefix:@"pk"] && sameRoom && !detail[@"pkChecked"]) continue;
            if (LAPresent(detail[k])) v[k]=detail[k]; else [v removeObjectForKey:k];
        }
        v[@"room"]=current ? self.room : detail[@"room"] ?: @"";
        return v;
    };
    if (LAQueueMatches(self.current,sec)) self.current=merge(self.current,YES);
    for (NSUInteger i=0;i<self.rankRows.count;i++) if (LAQueueMatches(self.rankRows[i],sec)) self.rankRows[i]=merge(self.rankRows[i],NO);
    if ([self.joinedSec isEqual:sec]) [self completeJoin:error ? @{@"error":error.localizedDescription} : detail];
}
- (BOOL)applyRanks:(NSDictionary *)value {
    NSArray *incoming=DY778LARanks(value); NSMutableDictionary *old=[NSMutableDictionary new];
    for (NSDictionary *r in self.rankRows) old[r[@"key"]]=r;
    NSMutableArray *next=[NSMutableArray new]; NSMutableDictionary *cur=[self.current mutableCopy];
    [cur removeObjectsForKeys:@[@"rank",@"popularity",@"popularityReading",@"help",@"rankNeedsLogin"]];
    NSDictionary *data=DY778LAObject(value[@"data"]);
    NSDictionary *ownerRank=DY778LAObject(data[@"owner_rank"]);
    NSDictionary *anchor=DY778LAUser((ownerRank.count ? ownerRank : DY778LAObject(data[@"anchor_info"]))[@"user"]);
    BOOL ownerMatches=LASamePerson(cur,anchor) && (!LAPresent(anchor[@"room"]) || [anchor[@"room"] isEqual:self.room]);
    if (ownerMatches) LAOverlayFields(cur,anchor,LAProfileFields());
    for (NSDictionary *r in incoming) {
        NSDictionary *previous=old[r[@"key"]]; NSMutableDictionary *v=[r mutableCopy];
        BOOL roomChanged=LAPresent(r[@"room"]) && ![r[@"room"] isEqual:previous[@"room"]];
        if (previous && LASamePerson(r,previous)) {
            for (NSString *k in LAProfileFields()) if (!LAPresent(v[k]) && LAPresent(previous[k])) v[k]=previous[k];
            if (!roomChanged) {
                LAOverlayFields(v,previous,LADetailFields());
                if (!LAPresent(v[@"newFollowers"])) LAOverlayFields(v,previous,@[@"newFollowers"]);
                if (!LAPresent(v[@"room"]) && previous[@"checked"]) LAOverlayFields(v,previous,@[@"room"]);
                if ([v[@"room"] isEqual:previous[@"room"]]) { LACopyClubFields(v,previous); }
            }
        }
        if (LASamePerson(cur,v) && (!LAPresent(v[@"room"]) || [v[@"room"] isEqual:self.room])) {
            LAOverlayFields(cur,v,LAProfileFields()); LAOverlayFields(cur,v,@[@"rank",@"popularity",@"help"]); cur[@"popularityReading"]=v[@"popularityReading"];
            if (LAPresent(v[@"room"]) && [v[@"room"] isEqual:self.room] && !v[@"checked"]) LAOverlayFields(v,cur,LADetailFields());
            if ([v[@"room"] isEqual:self.room]) { LACopyClubFields(v,cur); }
        }
        [next addObject:v];
    }

    if (ownerRank.count && ownerMatches) {
        NSDictionary *ownerValue=@{@"data":@{@"ranks":@[ownerRank]},@"dy778_source":@"hour_detail",@"dy778_rank_type":@"3",
            @"dy778_authenticated":value[@"dy778_authenticated"] ?: @NO};
        NSDictionary *owner=DY778LARanks(ownerValue).firstObject;
        LAOverlayFields(cur,owner,@[@"rank",@"popularity",@"popularityReading",@"help"]);
        NSString *help=DY778LAText(DY778LAObject(data[@"owner_rank_extra"])[@"nickname_right_script"]);
        if (help.length) cur[@"help"]=help;
    }
    BOOL changed=![[next valueForKey:@"key"] isEqual:[self.rankRows valueForKey:@"key"]];
    self.current=cur; self.rankRows=next; self.rankTime=NSDate.date; self.displayHour=(uint64_t)NSDate.date.timeIntervalSince1970/3600; return changed;
}
- (void)expireHour {
    uint64_t hour=(uint64_t)NSDate.date.timeIntervalSince1970/3600;
    if (!self.displayHour || self.displayHour==hour) return;
    self.displayHour=hour; self.hotTimestamp=0; self.hotAccepted=NO; self.rankTime=nil;
    NSMutableDictionary *cur=[self.current mutableCopy];
    [cur removeObjectsForKeys:@[@"rank",@"popularity",@"popularityReading",@"help",@"updated_at",@"rankNeedsLogin",@"hotUnavailable"]];
    self.current=cur;
    for (NSUInteger i=0;i<self.rankRows.count;i++) {
        NSMutableDictionary *row=[self.rankRows[i] mutableCopy];
        [row removeObjectsForKeys:@[@"rank",@"popularity",@"popularityReading",@"help",@"updated_at",@"rankNeedsLogin",@"hotUnavailable"]]; self.rankRows[i]=row;
    }
    self.status=@"新一小时已开始，正在更新人气"; [self publish:NO];
}
- (BOOL)applyHot:(NSDictionary *)value {
    NSDictionary *data=DY778LAObject(value[@"data"]);
    if (![value[@"dy778_source"] isEqual:@"hot"] || ![data[@"ranks"] isKindOfClass:NSArray.class]) return NO;
    uint64_t timestamp=strtoull(DY778LAInteger(data[@"updated_at"]).UTF8String,NULL,10);
    uint64_t now=(uint64_t)NSDate.date.timeIntervalSince1970, hour=now/3600;
    if (!timestamp || timestamp/3600!=hour || timestamp>now+30 || timestamp<self.hotTimestamp) return NO;
    NSArray *incoming=DY778LARanks(value);
    NSMutableDictionary *old=[NSMutableDictionary new]; for (NSDictionary *r in self.rankRows) old[r[@"key"]]=r;
    NSMutableDictionary *cur=[self.current mutableCopy];
    BOOL retainFallback=self.displayHour==hour && [cur[@"hotUnavailable"] boolValue] && !LAPresent(cur[@"updated_at"]);
    NSDictionary *fallback=retainFallback ? [cur copy] : nil;
    [cur removeObjectsForKeys:@[@"rank",@"popularity",@"popularityReading",@"rankNeedsLogin",@"updated_at",@"hotUnavailable"]];
    NSMutableArray *next=[NSMutableArray new]; NSMutableSet *rooms=[NSMutableSet new];
    for (NSDictionary *rank in incoming) {
        NSString *rid=rank[@"room"]; if (![rid length] || [rooms containsObject:rid]) continue;
        [rooms addObject:rid]; NSMutableDictionary *v=[rank mutableCopy]; NSDictionary *previous=old[v[@"key"]];
        if (LASamePerson(v,previous) && [rid isEqual:previous[@"room"]]) {
            LACopyClubFields(v,previous);
            for (NSString *key in @[@"total",@"likes",@"newFollowers",@"checked",@"help",@"pkActive",@"pkChecked"]) if (!LAPresent(v[key]) && LAPresent(previous[key])) v[key]=previous[key];
            for (NSString *key in LAProfileFields()) if (!LAPresent(v[key]) && LAPresent(previous[key])) v[key]=previous[key];
            if ([previous[@"pkChecked"] doubleValue]>[v[@"pkChecked"] doubleValue]) LAOverlayFields(v,previous,@[@"pkActive",@"pkChecked"]);
        }

        if ([rid isEqual:self.room] && (!LAPresent(cur[@"uid"]) || LASamePerson(cur,v))) {
            LACopyClubFields(v,cur);
            LAOverlayFields(cur,v,LAProfileFields());
            LAOverlayFields(cur,v,@[@"online",@"total",@"likes",@"newFollowers",@"help",@"rank",@"popularity",@"popularityReading",@"roomOwnerUID",@"roomOwnerSec",@"live",@"updated_at",@"pkActive",@"pkChecked"]);
            cur[@"key"]=v[@"key"]; cur[@"room"]=self.room;
        }
        [next addObject:v];
    }
    if (fallback && !LAPresent(cur[@"updated_at"])) {
        LAOverlayFields(cur,fallback,@[@"rank",@"popularity",@"popularityReading",@"hotUnavailable"]);
    }
    BOOL changed=![[next valueForKey:@"key"] isEqual:[self.rankRows valueForKey:@"key"]];
    self.current=cur; self.rankRows=next; self.hotTimestamp=timestamp; self.displayHour=hour;
    self.rankTime=[NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)timestamp]; self.hotAccepted=YES;
    [self publish:changed]; return YES;
}
- (BOOL)applyRanksPreservingHot:(NSDictionary *)value {
    BOOL keep=self.hotTimestamp && self.displayHour==(uint64_t)NSDate.date.timeIntervalSince1970/3600;
    if (!keep) return [self applyRanks:value];
    NSArray *rows=[self.rankRows copy]; NSDate *time=self.rankTime; NSDictionary *current=self.current;
    [self applyRanks:value];
    NSMutableDictionary *byID=[NSMutableDictionary new]; for (NSDictionary *r in self.rankRows) byID[r[@"key"]]=r;
    self.rankRows=[rows mutableCopy]; self.rankTime=time;
    for (NSUInteger i=0;i<self.rankRows.count;i++) {
        NSMutableDictionary *r=[self.rankRows[i] mutableCopy]; NSDictionary *extra=byID[r[@"key"]];
        if (LASamePerson(r,extra) && (!LAPresent(extra[@"room"]) || [extra[@"room"] isEqual:r[@"room"]])) LAOverlayFields(r,extra,@[@"help"]);
        self.rankRows[i]=r;
    }
    NSMutableDictionary *cur=[self.current mutableCopy];
    if (LAPresent(current[@"updated_at"])) {
        LAOverlayFields(cur,current,@[@"rank",@"popularity",@"popularityReading",@"updated_at"]);
        [cur removeObjectForKey:@"hotUnavailable"];
    } else cur[@"hotUnavailable"]=@YES;
    self.current=cur; return NO;
}
- (void)finishHot:(NSUInteger)generation message:(NSString *)message {
    if (!self.hotPending || self.hotGeneration!=generation) return;
    self.hotPending=NO; if (!self.busy) self.status=message; [self publish:NO];
}
- (void)refreshHot:(DY778LABoardRead)read {
    [self expireHour]; if (self.hotPending || !read) return;
    self.hotPending=YES; NSUInteger generation=++self.hotGeneration;
    uint64_t hour=(uint64_t)NSDate.date.timeIntervalSince1970/3600;
    if (!self.busy) self.status=@"正在刷新精确人气…"; [self publish:NO]; __weak typeof(self) weak=self;
    read(@"hot",@{},^(NSDictionary *value,NSError *error) {
        DY778LABoard *b=weak; if (!b.hotPending || b.hotGeneration!=generation) return;
        if (hour!=(uint64_t)NSDate.date.timeIntervalSince1970/3600 || error.code==409) {
            [b finishHot:generation message:error.localizedDescription ?: @"新一小时已开始，等待本小时人气"]; return;
        }
        BOOL accepted=!error && [b applyHot:value];
        if ((accepted && LAPresent(b.current[@"updated_at"])) || (!accepted && b.hotTimestamp)) {
            [b finishHot:generation message:accepted ? @"精确人气已更新 · 每 10 秒刷新" : @"精确人气暂未更新，保留本小时快照"]; return;
        }

        if (b.busy || !LAPresent(b.current[@"uid"])) {
            [b finishHot:generation message:accepted ? @"已更新精确 TOP100，当前房间暂未上榜" : error.localizedDescription ?: @"精确人气暂未返回"]; return;
        }
        read(@"rank",@{@"room_id":b.room,@"anchor_id":b.current[@"uid"],@"sec_anchor_id":DY778LAText(b.current[@"sec"]),@"ranklist_type":@"3"},^(NSDictionary *fallback,NSError *rankError) {
            DY778LABoard *target=weak; if (!target.hotPending || target.hotGeneration!=generation) return;
            if (!rankError && hour==(uint64_t)NSDate.date.timeIntervalSince1970/3600) [target applyRanksPreservingHot:fallback];
            [target finishHot:generation message:rankError.localizedDescription ?: @"精确 TOP100 未覆盖当前房间，已读取房间人气"];
        });
    });
}
- (void)refresh:(DY778LABoardRead)read {
    [self expireHour]; if (self.busy || !read) return;
    self.busy=YES; self.reader=read; self.awaitingIdentity=NO; self.rankError=nil;
    self.hotAccepted=NO; self.refreshHour=(uint64_t)NSDate.date.timeIntervalSince1970/3600;
    self.failures=0; self.streak=0; self.index=0; NSUInteger g=++self.generation;
    self.rankLoading=YES; self.status=@"正在读取精确人气榜"; [self publish:NO]; __weak typeof(self) weak=self;
    read(@"hot",@{},^(NSDictionary *value,NSError *error) {
        DY778LABoard *b=weak; if (![b accept:g]) return;
        if (error.code==409) { [b finish:error.localizedDescription]; return; }
        if (!error) [b applyHot:value];
        if (b.hotTimestamp && b.displayHour==(uint64_t)NSDate.date.timeIntervalSince1970/3600) b.hotAccepted=YES;

        [b loadFallback:g];
    });
}
- (void)loadFallback:(NSUInteger)g {
    NSString *sec=self.current[@"sec"];
    if (LAPresent(self.current[@"uid"])) { [self loadRank:g skip:nil]; return; }
    if (!sec.length) {
        if (self.hotAccepted && self.rows.count) { self.rankLoading=NO; [self loadRooms:g skip:nil]; return; }
        self.awaitingIdentity=YES; [self finish:@"等待房间提供主播信息"]; return;
    }
    self.loadingSec=sec; self.status=@"正在读取当前主播"; [self publish:NO]; __weak typeof(self) weak=self;
    self.reader(@"room",@{@"sec_user_id":sec},^(NSDictionary *v,NSError *e){
        DY778LABoard *b=weak; if (![b accept:g]) return;
        [b applyRoom:e ? nil : DY778LARoom(v) error:e sec:sec]; b.loadingSec=nil;
        if (LAPresent(b.current[@"uid"])) [b loadRank:g skip:e ? nil : sec];
        else if (b.hotAccepted && b.rows.count) { b.rankLoading=NO; [b loadRooms:g skip:sec]; }
        else { b.awaitingIdentity=!e; [b finish:e.localizedDescription ?: @"未取得当前主播标识"]; }
    });
}
- (void)loadRank:(NSUInteger)g skip:(NSString *)skip {
    self.rankLoading=YES; self.status=@"正在更新人气榜"; [self publish:NO];
    __weak typeof(self) weak=self;
    self.reader(@"rank",@{@"room_id":self.room,@"anchor_id":self.current[@"uid"],@"sec_anchor_id":DY778LAText(self.current[@"sec"]),@"ranklist_type":@"3"},^(NSDictionary *v,NSError *e){
        DY778LABoard *b=weak; if (![b accept:g]) return; b.rankLoading=NO; b.rankError=LALoginRequired(e) ? nil : e.localizedDescription;
        if (b.refreshHour!=(uint64_t)NSDate.date.timeIntervalSince1970/3600) { [b finish:@"新一小时已开始，等待本小时人气"]; return; }
        if (LALoginRequired(e) && !b.hotAccepted) {
            NSMutableDictionary *current=[b.current mutableCopy]; current[@"rankNeedsLogin"]=@YES; b.current=current;
            for (NSUInteger i=0;i<b.rankRows.count;i++) {
                NSMutableDictionary *row=[b.rankRows[i] mutableCopy]; row[@"rankNeedsLogin"]=@YES; b.rankRows[i]=row;
            }

        } else if (LARefused(e) && (!b.hotAccepted || e.code==409)) { [b finish:e.localizedDescription]; return; }
        BOOL reordered=!e && [b applyRanksPreservingHot:v];
        [b publish:reordered]; [b loadRooms:g skip:skip];
    });
}
- (void)loadRooms:(NSUInteger)g skip:(NSString *)skip {
    NSMutableOrderedSet *keys=[NSMutableOrderedSet orderedSet];
    NSString *currentKey=LARoomQueueKey(self.current);
    if (currentKey) [keys addObject:currentKey];
    for (NSDictionary *r in self.rows) { NSString *key=LARoomQueueKey(r); if (key) [keys addObject:key]; }
    if (skip) [keys removeObject:skip]; self.queue=keys.array; [self next:g];
}
- (void)next:(NSUInteger)g {
    if (![self accept:g]) return;
    if (self.index==self.queue.count) {
        NSString *message=self.rankError ?: (self.failures ? [NSString stringWithFormat:@"%lu 位未更新，保留上次结果",(unsigned long)self.failures] :
            self.rows.count ? [NSString stringWithFormat:@"榜上 %lu 位 · 本轮更新完成",(unsigned long)self.rows.count] : @"本次未返回上榜主播");
        [self finish:message]; return;
    }
    NSString *sec=self.queue[self.index]; self.loadingSec=sec;
    self.status=[NSString stringWithFormat:@"更新房间数据  %lu / %lu",(unsigned long)(self.index+1),(unsigned long)self.queue.count];
    [self publish:NO]; __weak typeof(self) weak=self;
    NSDictionary *row=[self rowForSec:sec];
    if (!row) { self.index++; [self next:g]; return; }
    NSString *roomID=DY778LAIdentifier(row[@"room"]);
    NSString *route=roomID.length ? @"room-detail" : @"room";
    NSMutableDictionary *params=[NSMutableDictionary new];
    if (roomID.length) {
        params[@"room_id"]=roomID;
        params[@"web_rid"]=roomID;
        NSString *uid=DY778LAIdentifier(row[@"uid"]);
        if (uid.length) params[@"anchor_id"]=uid;
        if ([row[@"sec"] length]) params[@"sec_anchor_id"]=row[@"sec"];
    } else params[@"sec_user_id"]=sec;
    self.reader(route,params,^(NSDictionary *v,NSError *e){
        DY778LABoard *b=weak; if (![b accept:g]) return;
        [b applyRoom:e ? nil : DY778LARoom(v) error:e sec:sec]; b.index++;
        if (e) {
            b.failures++; b.streak++;
            if (LARefused(e) || b.streak>=3) {
                [b finish:[@"更新暂停 · " stringByAppendingString:e.localizedDescription ?: @"请求未完成"]];
                return;
            }
        } else b.streak=0;
        [b next:g];
    });
}
- (NSDictionary *)rowForSec:(NSString *)sec {
    if (LAQueueMatches(self.current,sec)) return self.current;
    for (NSDictionary *row in self.rankRows) if (LAQueueMatches(row,sec)) return row;
    return nil;
}
@end

NSString *DY778LAJumpIssue(NSDictionary *selected, NSDictionary *latest, NSDictionary *verified, NSString *hostRoom) {
    if (!latest || !LASamePerson(selected,latest)) return @"榜单已更新，请重新选择主播";
    if (latest[@"live"] && ![latest[@"live"] boolValue]) return @"这位主播已下播";
    if (verified[@"error"]) return verified[@"error"];
    if (![verified[@"live"] boolValue]) return @"主播当前未开播或房间未公开";
    NSDictionary *owner=@{@"uid":verified[@"roomOwnerUID"] ?: @"",@"sec":verified[@"roomOwnerSec"] ?: @""};
    if (!LASamePerson(selected,owner)) return @"房间归属尚未确认，请刷新榜单";
    NSString *room=DY778LAIdentifier(verified[@"room"]);
    if (!room) return @"未取得直播间标识";
    if ([hostRoom isEqual:room]) return @"你已在这个直播间";
    if ((LAPresent(selected[@"room"]) && ![room isEqual:selected[@"room"]]) || (LAPresent(latest[@"room"]) && ![room isEqual:latest[@"room"]]))
        return @"主播已更换直播间，请刷新后重新选择";
    return nil;
}
