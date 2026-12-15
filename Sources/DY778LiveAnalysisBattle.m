// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisBattle.h"
#import "DY778LiveAnalysisModel.h"

@protocol DY778LAFieldNames <NSObject>
+ (id)descriptor;
- (id)fieldWithName:(NSString *)name;
- (unsigned int)number;
@end
static NSUInteger LAField(NSString *type, NSString *name) {
    static NSMutableDictionary *numbers; if (!numbers) numbers=[NSMutableDictionary new];
    NSString *key=[NSString stringWithFormat:@"%@.%@",type,name]; NSNumber *cached=numbers[key];
    if (cached) return cached.unsignedIntegerValue;
    Class<DY778LAFieldNames> cls=(id)NSClassFromString(type);
    id<DY778LAFieldNames> desc=[cls respondsToSelector:@selector(descriptor)] ? [cls descriptor] : nil;
    id<DY778LAFieldNames> field=[desc respondsToSelector:@selector(fieldWithName:)] ? [desc fieldWithName:name] : nil;
    NSUInteger n=[field respondsToSelector:@selector(number)] ? field.number : 0;
    if (cls) numbers[key]=@(n);
    return n;
}

static uint64_t LABattleClock(NSString *clock) {
    uint64_t value=strtoull(clock.UTF8String,NULL,10);
    return value && value<100000000000ULL ? value*1000 : value;
}
static uint64_t LABattleStart(NSString *milliseconds, uint64_t messageClock) {
    uint64_t value=strtoull(milliseconds.UTF8String,NULL,10);
    return value && value<=messageClock ? value : 0;
}
static NSString *LARawID(NSDictionary *fields,NSString *type,NSString *field) {
    return DY778LAIdentifier(DY778LAProtoInteger(fields,LAField(type,field)));
}
static NSDictionary *LAHostProfiles(NSDictionary *fields,NSString **battleID) {
    NSString *type=@"HTSLiveLinkMicBattle";
    NSDictionary *settings=DY778LAProto(DY778LAProtoBytes(fields,LAField(type,@"battleSettings")));
    *battleID=LARawID(settings,@"HTSLiveBattleSettings",@"battleId");
    if (!*battleID) return nil;
    NSMutableDictionary *profiles=[NSMutableDictionary new];
    for (NSData *pair in DY778LAArray(fields[@(LAField(type,@"userInfos"))])) {
        NSDictionary *map=DY778LAProto(pair), *info=DY778LAProto(DY778LAProtoBytes(map,2));
        NSDictionary *user=DY778LAProto(DY778LAProtoBytes(info,LAField(@"BattleUserInfo",@"user")));
        NSString *userType=@"BattleUserInfo_BaseUserInfo", *key=DY778LAIdentifier(DY778LAProtoInteger(map,1));
        NSString *uid=LARawID(user,userType,@"userIdStr") ?: LARawID(user,userType,@"userId");
        if (!key || ![uid isEqual:key]) continue;
        NSString *name=DY778LAProtoText(user,LAField(userType,@"nickName"));
        NSArray *urls=DY778LAImageURLs(DY778LAProtoBytes(user,LAField(userType,@"avatarThumb")));
        if (name.length || urls.count) profiles[key]=@{@"uid":key,@"name":name,@"avatarURLs":urls};
        if (profiles.count>=8) break;
    }
    return profiles;
}
static NSArray *LAV2Teams(NSDictionary *v2) {
    if (!v2.count) return nil;
    NSString *type=@"BattleContributorsRankListV2", *army=@"BattleAnchorContributors", *rank=@"BattleRankUser", *userType=@"HTSLiveUser";
    NSMutableArray *teams=[NSMutableArray new]; NSMutableSet *owners=[NSMutableSet new];
    for (NSData *bytes in DY778LAArray(v2[@(LAField(type,@"anchorContributors"))])) {
        NSDictionary *pair=DY778LAProto(bytes), *team=DY778LAProto(DY778LAProtoBytes(pair,2));
        NSString *uid=DY778LAIdentifier(DY778LAProtoInteger(pair,1));
        if (!uid || [owners containsObject:uid]) continue;
        NSMutableArray *rows=[NSMutableArray new], *scores=[NSMutableArray new]; NSMutableSet *seen=[NSMutableSet new];

        for (NSData *item in DY778LAArray(team[@(LAField(army,@"ranksArray"))])) {
            NSDictionary *row=DY778LAProto(item), *user=DY778LAProto(DY778LAProtoBytes(row,LAField(rank,@"user")));
            NSString *numeric=LARawID(user,userType,@"id_p"), *text=LARawID(user,userType,@"idStr");
            if (numeric && text && ![numeric isEqual:text]) continue;
            NSString *person=text ?: numeric;
            if (!person || [seen containsObject:person]) continue;
            [seen addObject:person]; NSString *score=DY778LAProtoSignedInteger(row,LAField(rank,@"score"));
            if (score.length) [scores addObject:score];
            [rows addObject:@{@"uid":person,@"name":DY778LAProtoText(user,LAField(userType,@"nickname")),@"contribution":score,
                @"rank":DY778LAProtoInteger(row,LAField(rank,@"rank")),@"source":@"pk_contribution",
                @"avatarURLs":DY778LAImageURLs(DY778LAProtoBytes(user,LAField(userType,@"avatarThumb")))}];
            if (rows.count==200) break;
        }
        if (rows.count) { [owners addObject:uid]; [teams addObject:@{@"id":uid,@"members":rows,@"visibleSum":scores.count ? DY778LADecimalSum(scores) : @""}]; }
        if (teams.count==8) break;
    }
    return teams;
}
NSArray *DY778LAPKSections(NSArray *teams, NSDictionary *anchor, NSDictionary *profiles) {
    NSString *own=DY778LAIdentifier(anchor[@"uid"]);
    NSMutableDictionary *home=[@{@"id":own ?: @"",@"home":@YES,@"members":@[],@"name":DY778LAText(anchor[@"name"]),@"avatarURLs":DY778LAArray(anchor[@"avatarURLs"])} mutableCopy];
    NSMutableArray *ordered=[NSMutableArray arrayWithObject:home];
    for (NSDictionary *team in teams) {
        NSString *uid=DY778LAIdentifier(team[@"id"]);
        if (own && [uid isEqual:own]) { [home addEntriesFromDictionary:team]; continue; }
        NSDictionary *profile=uid ? profiles[uid] : nil;
        NSMutableDictionary *away=[team mutableCopy]; away[@"name"]=DY778LAText(profile[@"name"]); away[@"avatarURLs"]=DY778LAArray(profile[@"avatarURLs"]);
        [ordered addObject:away];
    }
    return ordered;
}

static NSDictionary *LAEnrichTeam(NSDictionary *primary, NSDictionary *legacy) {
    NSMutableDictionary *byUID=[NSMutableDictionary new];
    for (NSDictionary *member in legacy[@"members"]) byUID[member[@"uid"]]=member;
    NSMutableArray *rows=[NSMutableArray new], *scores=[NSMutableArray new];
    for (NSDictionary *member in primary[@"members"]) {
        NSDictionary *extra=byUID[member[@"uid"]]; NSMutableDictionary *row=[member mutableCopy];
        if (![row[@"name"] length] && [extra[@"name"] length]) row[@"name"]=extra[@"name"];
        if (![row[@"avatarURLs"] count] && [extra[@"avatarURLs"] count]) row[@"avatarURLs"]=extra[@"avatarURLs"];
        NSString *score=DY778LASignedInteger(row[@"contribution"]);
        if (!score.length) score=DY778LASignedInteger(extra[@"contribution"]);
        if (score.length) { row[@"contribution"]=score; [scores addObject:score]; }
        [rows addObject:row];
    }
    NSMutableDictionary *result=[primary mutableCopy]; result[@"members"]=rows; result[@"visibleSum"]=scores.count ? DY778LADecimalSum(scores) : @""; return result;
}

static NSDictionary *LACombinedArmy(NSDictionary *primary, NSDictionary *legacy) {
    NSMutableDictionary *result=[LAEnrichTeam(primary,legacy) mutableCopy];
    NSMutableArray *rows=[result[@"members"] mutableCopy];
    NSMutableSet *seen=[NSMutableSet setWithArray:[rows valueForKey:@"uid"]];
    for (NSDictionary *row in legacy[@"members"]) {
        if ([seen containsObject:row[@"uid"]]) continue;
        if (rows.count>=200) break;
        [seen addObject:row[@"uid"]]; [rows addObject:row];
    }
    NSMutableArray *scores=[NSMutableArray new];
    for (NSDictionary *row in rows) if (DY778LASignedInteger(row[@"contribution"]).length) [scores addObject:row[@"contribution"]];
    result[@"members"]=rows; result[@"visibleSum"]=scores.count ? DY778LADecimalSum(scores) : @"";
    return result;
}
static NSArray *LARosterOnly(NSArray *teams) {
    NSMutableArray *sections=[NSMutableArray new];
    for (NSDictionary *team in teams) {
        NSMutableArray *rows=[NSMutableArray new];
        for (NSDictionary *row in team[@"members"]) {
            NSMutableDictionary *person=[row mutableCopy]; [person removeObjectForKey:@"contribution"]; [rows addObject:person];
        }
        [sections addObject:@{@"id":team[@"id"],@"members":rows}];
    }
    return sections;
}
BOOL DY778LAPKContributionPending(id score, BOOL receiving, NSTimeInterval deadline, NSTimeInterval now) {
    return receiving && !DY778LAInteger(score).length && !DY778LASignedInteger(score).length && now<deadline;
}

static NSDictionary *LAJSONArmy(NSString *owner, NSArray *rows) {
    NSMutableArray *scores=[NSMutableArray new]; for (NSDictionary *row in rows) if (DY778LASignedInteger(row[@"contribution"]).length) [scores addObject:row[@"contribution"]];
    return @{@"id":owner,@"members":rows,@"visibleSum":scores.count ? DY778LADecimalSum(scores) : @""};
}

static NSString *LATeamfightID(NSDictionary *fields,NSString *type,NSString *textField,NSString *numberField) {
    NSString *text=DY778LAIdentifier(DY778LAProtoText(fields,LAField(type,textField)));
    NSString *number=LARawID(fields,type,numberField);
    return text && number && ![text isEqual:number] ? nil : text ?: number;
}
static NSArray *LATeamfightSides(NSDictionary *info) {
    NSArray *entries=DY778LAArray(info[@(LAField(@"HTSLiveLinkmicTeamfightInfo",@"teamInfosArray"))]);
    if (entries.count!=2) return nil;
    NSString *type=@"HTSLiveLinkmicTeamfightTeamInfo", *playerType=@"HTSLiveLinkmicTeamfightPlayer";
    NSMutableArray<NSDictionary *> *out=[NSMutableArray new]; NSMutableSet *owners=[NSMutableSet new], *allUsers=[NSMutableSet new];
    NSMutableDictionary<NSString *,NSString *> *userSides=[NSMutableDictionary new];
    for (NSData *bytes in entries) {
        NSDictionary *team=DY778LAProto(bytes);
        NSString *uid=LARawID(team,type,@"ownerId");
        NSString *side=LATeamfightID(team,type,@"teamIdStr",@"teamId");
        NSUInteger fuzzy=LAField(type,@"isScoreFuzzy"), number=LAField(type,@"score"), text=LAField(type,@"scoreStr");
        if (!uid || !side || [owners containsObject:uid] || [userSides[uid] isEqual:side] || !fuzzy || !number || !text ||
            (team[@(fuzzy)] && ![DY778LAProtoInteger(team,fuzzy) isEqual:@"0"])) return nil;
        if (userSides[uid] && ![userSides[uid] isEqual:side]) return nil;
        if (!userSides[uid] && allUsers.count>=16) return nil;
        [owners addObject:uid];
        NSString *digits=DY778LASignedInteger(DY778LAProtoText(team,text));
        NSString *value=DY778LAProtoSignedInteger(team,number);
        if ((team[@(text)] && !digits.length) || (team[@(number)] && !value.length) ||
            (digits.length && value.length && ![digits isEqual:value])) return nil;
        NSString *total=digits.length ? digits : value;
        if (!total.length || [side isEqual:out.firstObject[@"side"]]) return nil;
        NSMutableArray *members=[NSMutableArray new];
        [members addObject:@{@"uid":uid,@"side":side,@"teamScore":total,@"score":@"",@"source":@"teamfight_owner",@"final":@(NO)}];
        [allUsers addObject:uid]; userSides[uid]=side;
        NSUInteger playerField=LAField(type,@"playersArray");
        for (NSData *playerBytes in DY778LAArray(team[@(playerField)])) {
            NSDictionary *player=DY778LAProto(playerBytes);
            NSString *user=LATeamfightID(player,playerType,@"userIdStr",@"userId");
            if (!user) {

                NSString *textID=DY778LAIdentifier(DY778LAProtoText(player,LAField(playerType,@"userIdStr")));
                NSString *numberID=LARawID(player,playerType,@"userId");
                if (textID && numberID && ![textID isEqual:numberID]) return nil;
                continue;
            }
            NSString *previousSide=userSides[user];
            if (previousSide) { if (![previousSide isEqual:side]) return nil; continue; }
            if (allUsers.count>=16) return nil;
            [allUsers addObject:user]; userSides[user]=side;
            [members addObject:@{@"uid":user,@"side":side,@"score":@"",@"source":@"teamfight_player",@"final":@(NO)}];
        }
        [out addObjectsFromArray:members];
    }
    return out;
}
static NSArray *LATeamfightRoster(NSDictionary *info) {
    NSString *infoType=@"HTSLiveLinkmicTeamfightInfo", *type=@"HTSLiveLinkmicTeamfightTeamInfo";
    NSMutableArray *teams=[NSMutableArray new]; NSMutableSet *owners=[NSMutableSet new];
    for (NSData *bytes in DY778LAArray(info[@(LAField(infoType,@"teamInfosArray"))])) {
        NSDictionary *team=DY778LAProto(bytes); NSString *owner=LARawID(team,type,@"ownerId");
        if (!owner || [owners containsObject:owner]) continue; [owners addObject:owner];
        NSMutableArray *rows=[NSMutableArray new]; NSMutableSet *uids=[NSMutableSet new];
        NSDictionary *top=DY778LAProto(DY778LAProtoBytes(team,LAField(type,@"teamContributorTopList")));
        for (NSData *raw in DY778LAArray(top[@(LAField(@"HTSLiveTeamContributorTopList",@"userListArray"))])) {
            NSDictionary *u=DY778LAProto(raw); NSString *uid=LARawID(u,@"HTSLiveUser",@"idStr") ?: LARawID(u,@"HTSLiveUser",@"id_p");
            if (!uid || [uids containsObject:uid]) continue; [uids addObject:uid];
            [rows addObject:@{@"uid":uid,@"name":DY778LAProtoText(u,LAField(@"HTSLiveUser",@"nickname")),
                @"avatarURLs":DY778LAImageURLs(DY778LAProtoBytes(u,LAField(@"HTSLiveUser",@"avatarThumb")))}];
            if (rows.count>=200) break;
        }
        NSDictionary *contributors=DY778LAProto(DY778LAProtoBytes(team,LAField(type,@"contributors")));
        for (NSData *bytes in DY778LAArray(contributors[@(LAField(@"HTSLiveLinkmicTeamfightContributors",@"userIdsStrArray"))])) {
            NSString *uid=[bytes isKindOfClass:NSData.class] ? DY778LAIdentifier([[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding]) : nil;
            if (!uid || [uids containsObject:uid]) continue; [uids addObject:uid];
            [rows addObject:@{@"uid":uid,@"name":@"",@"avatarURLs":@[]}]; if (rows.count>=200) break;
        }
        [teams addObject:LAJSONArmy(owner,rows)]; if (teams.count>=8) break;
    } return teams;
}

static NSString *LAWebUID(NSDictionary *fields,NSUInteger numeric,NSUInteger text) {
    NSString *a=DY778LAIdentifier(DY778LAProtoInteger(fields,numeric)),*b=DY778LAIdentifier(DY778LAProtoInteger(fields,text));
    return a && b && ![a isEqual:b] ? nil : b ?: a;
}
static NSArray *LAWebSeats(NSDictionary *fields,BOOL final,NSArray *previous) {
    NSMutableDictionary *byID=[NSMutableDictionary new]; for (NSDictionary *seat in previous) byID[seat[@"uid"]]=seat;
    NSMutableArray *seats=[NSMutableArray new]; NSMutableSet *seen=[NSMutableSet new];
    for (id raw in DY778LAArray(fields[final ? @4 : @17])) {
        NSDictionary *entry=DY778LAProto(raw); NSString *uid=LAWebUID(entry,2,final ? 8 : 21);
        if (!uid) continue; if ([seen containsObject:uid]) return @[]; [seen addObject:uid];
        NSString *score=entry[@1] ? DY778LAProtoSignedInteger(entry,1) : @"0";
        if (!final && entry[@5] && ![DY778LAProtoInteger(entry,5) isEqual:@"1"]) score=@"";
        NSString *side=final ? DY778LAText(byID[uid][@"side"]) : DY778LAIdentifier(DY778LAProtoInteger(entry,12));

        NSString *difference=final ? @"" : DY778LAProtoText(entry,10), *differenceValue=@"", *direction=@"";
        if (!final) for (id item in DY778LAArray(entry[@20])) {
            NSDictionary *part=DY778LAProto(item); NSString *kind=DY778LAProtoInteger(part,1),*text=DY778LAProtoText(part,2);
            if ([kind isEqual:@"3"] && DY778LAInteger(text).length) differenceValue=text;
            if ([kind isEqual:@"1"]) direction=text;
        }
        if (!difference.length && differenceValue.length) difference=[direction stringByAppendingString:differenceValue];
        [seats addObject:@{@"uid":uid,@"score":score ?: @"",@"teamScore":DY778LAProtoSignedInteger(entry,final ? 19 : 11),
            @"side":side ?: @"",@"difference":difference,@"differenceValue":differenceValue,
            @"supporters":DY778LAProtoInteger(entry,final ? 24 : 17),@"rank":final ? DY778LAProtoInteger(entry,16) : @"",
            @"result":final ? DY778LAProtoInteger(entry,20) : @"",@"source":@"pk_score",@"final":@(final)}];
        if (seats.count>=16) break;
    } return seats;
}
static NSArray *LAWebTeamScores(NSArray *seats) {
    NSMutableDictionary *scores=[NSMutableDictionary new]; NSMutableSet *conflicts=[NSMutableSet new];
    for (NSDictionary *seat in seats) {
        NSString *side=DY778LAIdentifier(seat[@"side"]), *score=DY778LASignedInteger(seat[@"teamScore"]);
        if (!side || !score.length) continue;
        if (scores[side] && ![scores[side] isEqual:score]) [conflicts addObject:side]; else scores[side]=score;
    }
    NSMutableArray *out=[NSMutableArray new];
    for (NSString *side in [scores.allKeys sortedArrayUsingSelector:@selector(compare:)]) if (![conflicts containsObject:side])
        [out addObject:@{@"side":side,@"score":scores[side],@"source":@"pk_team_score"}];
    return out;
}
static NSArray *LASectionsWithSeats(NSArray *teams,NSArray *seats) {
    NSMutableArray *out=[teams mutableCopy] ?: [NSMutableArray new]; NSMutableDictionary *indices=[NSMutableDictionary new];
    for (NSUInteger i=0;i<out.count;i++) if ([out[i][@"id"] length]) indices[out[i][@"id"]]=@(i);
    for (NSDictionary *seat in seats) {
        NSString *uid=seat[@"uid"]; NSNumber *index=indices[uid];
        NSMutableDictionary *team=index ? [out[index.unsignedIntegerValue] mutableCopy] : [@{@"id":uid,@"members":@[]} mutableCopy];
        for (NSString *key in @[@"score",@"teamScore",@"side",@"difference",@"differenceValue",@"supporters",@"rank",@"result",@"final"]) team[key]=seat[key];
        if (index) out[index.unsignedIntegerValue]=team; else { indices[uid]=@(out.count); [out addObject:team]; }
    } return out;
}
static NSArray *LAClearSeatValues(NSArray *teams) {
    NSMutableArray *out=[NSMutableArray new];
    for (NSDictionary *team in teams) {
        NSMutableDictionary *copy=[team mutableCopy];
        for (NSString *key in @[@"score",@"teamScore",@"side",@"difference",@"differenceValue",@"supporters",@"rank",@"result",@"final"]) [copy removeObjectForKey:key];
        [out addObject:copy];
    }
    return out;
}
static NSArray *LAWebFinalContributions(NSDictionary *fields,NSArray *previous) {
    NSMutableDictionary *byOwner=[NSMutableDictionary new]; for (NSDictionary *team in previous) if ([team[@"id"] length]) byOwner[team[@"id"]]=team;
    NSMutableArray *out=[NSMutableArray new]; NSMutableSet *owners=[NSMutableSet new];
    for (id raw in DY778LAArray(fields[@3])) {
        NSDictionary *team=DY778LAProto(raw); NSString *owner=DY778LAIdentifier(DY778LAProtoInteger(team,1));
        if (!owner || [owners containsObject:owner]) continue; [owners addObject:owner];
        NSMutableArray *rows=[NSMutableArray new]; NSMutableSet *seen=[NSMutableSet new];
        for (id bytes in DY778LAArray(team[@2])) {
            NSDictionary *entry=DY778LAProto(bytes); NSString *uid=LAWebUID(entry,1,5),*score=entry[@4] ? DY778LAProtoSignedInteger(entry,4) : @"0";
            if (!uid || !score.length || [seen containsObject:uid]) continue; [seen addObject:uid];
            [rows addObject:@{@"uid":uid,@"name":@"",@"contribution":score,@"rank":DY778LAProtoInteger(entry,2),
                @"avatarURLs":DY778LAImageURLs(DY778LAProtoBytes(entry,3)),@"source":@"pk_contribution",@"final":@YES}];
            if (rows.count>=200) break;
        }
        if (rows.count) [out addObject:LAEnrichTeam(LAJSONArmy(owner,rows),byOwner[owner])];
        if (out.count>=16) break;
    } return out;
}
static NSArray *LAWebReferences(NSDictionary *fields,NSArray *numbers) {
    NSMutableOrderedSet *refs=[NSMutableOrderedSet new]; for (NSNumber *number in numbers) {
        NSString *ref=DY778LAIdentifier(DY778LAProtoInteger(fields,number.unsignedIntegerValue)); if (ref) [refs addObject:ref];
    } return refs.array;
}

@interface DY778LABattle ()
@property(nonatomic,copy) NSString *battle,*status,*boundBattle;
@property(nonatomic) uint64_t battleStartTime;
@property(nonatomic,copy) NSArray *teams, *seats, *teamScores, *pendingFinalTeams, *pendingFinalSeats;
@property(nonatomic,copy) NSDictionary *pendingFinalProfiles;
@property(nonatomic) BOOL settled;
@property(nonatomic,strong) NSMutableSet *battleRooms;
@property(nonatomic) uint64_t seatTime;
@property(nonatomic,copy) NSDictionary *profiles, *nextProfiles;
@property(nonatomic,copy) NSString *nextBattle;
@property(nonatomic,strong) NSDate *updated;
@property(nonatomic) uint64_t stateTime,armyTime,openedTime;
@property(nonatomic) BOOL active,strictBoundary,provisional;
@property(nonatomic,copy) NSArray *unboundTeams;
@property(nonatomic) uint64_t unboundTime;
@property(nonatomic,strong) NSMutableOrderedSet *retired;
@end
@implementation DY778LABattle
- (BOOL)finished { return self.battle.length && !self.active; }
- (void)retireBattle:(NSString *)battle {
    if (!battle.length) return;
    if (!self.retired) self.retired=[NSMutableOrderedSet new];
    [self.retired addObject:battle];
    if ([self hasBattleReference:battle]) {
        [self.retired addObject:self.battle];
        if (self.boundBattle) [self.retired addObject:self.boundBattle];
        for (NSString *ref in self.battleRooms) [self.retired addObject:ref];
    }
    while (self.retired.count>32) [self.retired removeObjectAtIndex:0];
}
- (void)cacheFinalSnapshot {
    self.pendingFinalTeams=self.teams; self.pendingFinalSeats=self.seats; self.pendingFinalProfiles=self.profiles;
}
- (void)clearFinalSnapshot {
    self.pendingFinalTeams=nil; self.pendingFinalSeats=nil; self.pendingFinalProfiles=nil;
}
- (BOOL)endBattle:(NSString *)battle clock:(uint64_t)time {
    if (!battle.length || [self.retired containsObject:battle] || time<self.stateTime || time<self.armyTime || time<self.seatTime) return NO;
    if ([self hasBattleReference:battle]) [self cacheFinalSnapshot]; else [self clearFinalSnapshot];
    if (self.battle.length && ![self hasBattleReference:battle]) [self retireBattle:self.battle];
    [self retireBattle:battle]; self.battle=battle; self.active=NO; self.provisional=NO;
    self.teams=nil; self.seats=nil; self.teamScores=nil; self.settled=NO; self.profiles=nil; self.updated=nil; self.unboundTeams=nil; self.unboundTime=0;
    self.stateTime=time; self.armyTime=0; self.openedTime=time; self.nextBattle=nil; self.nextProfiles=nil;
    self.status=@"当前没有可确认的进行中 PK"; return YES;
}

- (NSDictionary *)contributionIndexForAnchor:(NSString *)anchor {
    if (!DY778LAIdentifier(anchor) || !self.battle.length || (!self.active && !self.settled)) return @{};
    NSMutableDictionary *index=[NSMutableDictionary new];
    for (NSDictionary *team in self.teams) {
        if (![team[@"id"] isEqual:anchor]) continue;
        for (NSDictionary *member in team[@"members"]) {
        NSString *uid=DY778LAIdentifier(member[@"uid"]), *score=DY778LASignedInteger(member[@"contribution"]);
        if (!uid || !score.length) continue;
        NSMutableDictionary *row=[member mutableCopy]; row[@"uid"]=uid; row[@"score"]=score;
        row[@"source"]=@"pk_contribution"; row[@"sourceLabel"]=self.settled ? @"PK结算" : @"本场PK";
        row[@"battle"]=self.battle; row[@"anchor"]=anchor; row[@"finished"]=@(self.finished); index[uid]=row;
        }
    } return index;
}
- (BOOL)hasBattleReference:(NSString *)identifier {
    return identifier.length && ([identifier isEqual:self.battle] || [self.battleRooms containsObject:identifier]);
}
- (void)recordBattleReferences:(NSArray *)references {
    if (!self.battleRooms) self.battleRooms=[NSMutableSet new];
    for (NSString *ref in references) if (ref.length) [self.battleRooms addObject:ref];
}

- (BOOL)canAssociateBattle:(NSString *)battle channel:(NSString *)channel start:(uint64_t)start owners:(NSArray *)owners {
    if (!battle.length || [self.retired containsObject:battle]) return NO;
    if (!self.battle.length) return YES;
    if ([self hasBattleReference:battle]) return YES;
    if (self.boundBattle.length || !self.active) return NO;
    if (start && self.battleStartTime && start!=self.battleStartTime) return NO;
    if (channel.length && [self hasBattleReference:channel]) return YES;
    if (!start || !self.battleStartTime || start!=self.battleStartTime) return NO;
    NSMutableSet *known=[NSMutableSet new];
    for (NSDictionary *seat in self.seats) if ([seat[@"uid"] length]) [known addObject:seat[@"uid"]];
    for (NSString *uid in self.profiles) [known addObject:uid];
    if (known.count) {
        if (!owners.count) return NO;
        for (NSString *uid in owners) if (![known containsObject:uid]) return NO;
    }
    return YES;
}
- (void)recordBoundBattle:(NSString *)battle channel:(NSString *)channel start:(uint64_t)start {
    self.boundBattle=battle;
    [self recordBattleReferences:channel.length ? @[battle,channel] : @[battle]];
    if (start && !self.battleStartTime) {
        self.battleStartTime=start;
        self.openedTime=self.openedTime ? MIN(self.openedTime,start) : start;
    }
}
- (BOOL)consumeWebSeats:(NSDictionary *)fields clock:(uint64_t)time {
    NSArray *seats=LAWebSeats(fields,NO,self.seats), *refs=LAWebReferences(fields,@[@8,@104,@114]);
    if (!seats.count || !refs.count || time<self.stateTime || time<self.armyTime || time<self.seatTime) return NO;
    BOOL matches=NO; for (NSString *ref in refs) { if ([self.retired containsObject:ref]) return NO; if ([self hasBattleReference:ref]) matches=YES; }
    if (self.battle.length && !matches && self.battleRooms.count) return NO;
    if (self.finished) return NO;
    if (!self.battle.length) {
        self.battle=refs.firstObject; self.active=YES; self.provisional=NO; self.openedTime=time;
        if (self.unboundTeams.count && self.unboundTime>=time) {
            self.teams=self.unboundTeams; self.armyTime=self.unboundTime;
            self.unboundTeams=nil; self.unboundTime=0;
        }

    }

    if (seats.count==1 && self.seats.count) {
        NSMutableArray *merged=[seats mutableCopy]; NSString *updated=seats.firstObject[@"uid"];
        for (NSDictionary *previous in self.seats) {
            if (![previous[@"uid"] isEqual:updated]) [merged addObject:previous];
            if (merged.count==16) break;
        }
        seats=merged;
    }
    [self recordBattleReferences:refs]; self.seats=seats; self.teamScores=LAWebTeamScores(seats); self.seatTime=time;
    self.teams=LASectionsWithSeats(self.teams,seats); self.updated=NSDate.date; self.status=@"正在接收本场 PK 精确分值与贡献";
    return YES;
}
- (BOOL)consumeWebFinish:(NSDictionary *)fields clock:(uint64_t)time {
    NSDictionary *settings=DY778LAProto(DY778LAProtoBytes(fields,2));
    NSString *battle=DY778LAIdentifier(DY778LAProtoInteger(settings,2));
    NSArray *refs=LAWebReferences(settings,@[@6,@42,@43]);
    BOOL matches=[self hasBattleReference:battle]; for (NSString *ref in refs) if ([self hasBattleReference:ref]) matches=YES;
    if (!battle || (self.battle.length && !matches) || time<self.stateTime || time<self.armyTime || time<self.seatTime) return NO;
    if (!self.battle.length && [self.retired containsObject:battle]) return NO;
    BOOL wasSettled=self.settled; NSArray *oldTeams=self.teams,*oldSeats=self.seats;
    NSArray *previousTeams=self.teams ?: self.pendingFinalTeams, *previousSeats=self.seats ?: self.pendingFinalSeats;
    NSArray *seats=LAWebSeats(fields,YES,previousSeats),*contributions=LAWebFinalContributions(fields,previousTeams);
    if (!seats.count && !contributions.count) return NO;
    if (!self.battle.length) self.battle=battle;
    [self recordBattleReferences:[refs arrayByAddingObject:battle]];
    if (seats.count) { self.seats=seats; self.teamScores=LAWebTeamScores(seats); }
    if (contributions.count) {
        if (wasSettled) {
            NSMutableArray *combined=[self.teams mutableCopy] ?: [NSMutableArray new];
            for (NSDictionary *team in contributions) {
                NSUInteger index=NSNotFound;
                for (NSUInteger i=0;i<combined.count;i++) if ([combined[i][@"id"] isEqual:team[@"id"]]) { index=i; break; }
                if (index==NSNotFound) [combined addObject:team]; else combined[index]=team;
            } self.teams=combined;
        } else self.teams=contributions;
    } else if (!self.teams.count) self.teams=previousTeams;
    if (!self.profiles.count) self.profiles=self.pendingFinalProfiles;
    [self clearFinalSnapshot];
    self.teams=LASectionsWithSeats(self.teams,self.seats);
    self.active=NO; self.settled=YES; self.provisional=NO; self.stateTime=time; self.seatTime=time;
    self.unboundTeams=nil; self.unboundTime=0; [self retireBattle:self.battle];
    BOOL changed=!wasSettled || ![oldTeams isEqual:self.teams] || ![oldSeats isEqual:self.seats];
    if (changed) self.updated=NSDate.date;
    self.status=@"PK 已结束 · 已定格最终结算"; return changed;
}

- (BOOL)consumeTeamfight:(NSString *)method fields:(NSDictionary *)fields clock:(uint64_t)time {
    NSString *type=[method containsString:@"Score"] ? @"HTSLiveLinkmicTeamfightScoreMessage" : @"HTSLiveLinkmicTeamfightMessage";
    NSDictionary *info=DY778LAProto(DY778LAProtoBytes(fields,LAField(type,@"teamfightInfo")));
    NSString *kind=@"HTSLiveLinkmicTeamfightInfo";
    NSString *battle=LARawID(info,kind,@"teamfightIdStr") ?: LARawID(info,kind,@"teamfightId");
    NSString *state=DY778LAProtoInteger(info,LAField(kind,@"status"));
    if (!battle || !state.length || [self.retired containsObject:battle] || time<self.stateTime || time<self.armyTime || time<self.seatTime) return NO;
    BOOL active=[@[@"1",@"2",@"3"] containsObject:state];
    if (!active && ![@[@"4",@"5"] containsObject:state]) return NO;
    BOOL changed=![self hasBattleReference:battle];
    if (changed && self.battle) { [self retireBattle:self.battle]; self.strictBoundary=YES; }
    if (!changed && !active) [self cacheFinalSnapshot];
    if (changed) { [self clearFinalSnapshot]; self.seats=nil; self.teamScores=nil; self.seatTime=0; self.settled=NO; self.battleRooms=nil; self.boundBattle=nil; self.battleStartTime=0; }
    if (changed || !active) { self.teams=nil; self.profiles=nil; self.updated=nil; self.armyTime=0; self.openedTime=time; }
    if (changed || !self.battle) self.battle=battle;
    self.boundBattle=battle; self.active=active; self.stateTime=time; self.provisional=NO; self.unboundTeams=nil; self.unboundTime=0;
    if (!active) { self.seats=nil; self.teamScores=nil; [self retireBattle:battle]; self.status=@"当前没有可确认的进行中 PK"; return YES; }
    NSArray *roster=LATeamfightRoster(info);
    if (roster.count) {
        NSMutableDictionary *previous=[NSMutableDictionary new]; for (NSDictionary *team in self.teams) previous[team[@"id"]]=team;
        NSMutableArray *merged=[NSMutableArray new];
        for (NSDictionary *team in roster) [merged addObject:LAEnrichTeam(team,previous[team[@"id"]])]; self.teams=merged;
    }
    BOOL hadTeamfightSeats=NO;
    for (NSDictionary *seat in self.seats) if ([seat[@"source"] hasPrefix:@"teamfight_"]) { hadTeamfightSeats=YES; break; }
    NSArray *sides=LATeamfightSides(info);
    if (sides.count || hadTeamfightSeats) {
        self.seats=sides; self.teamScores=LAWebTeamScores(sides); self.seatTime=time;

        NSArray *base=self.teams.count ? self.teams : roster;
        if (!sides.count) base=LAClearSeatValues(base);
        self.teams=LASectionsWithSeats(base,sides);
        self.updated=sides.count ? NSDate.date : nil;
    }
    self.status=sides.count ? @"正在接收本场 PK 精确队分" : @"正在接收本场 PK 贡献与成员名单"; return YES;
}
- (BOOL)consume:(NSString *)method payload:(NSData *)payload room:(NSString *)room {
    BOOL webSeats=[method isEqual:@"LinkMicMethod"] || [method isEqual:@"WebcastLinkMicMethod"], webFinish=[method isEqual:@"WebcastLinkMicBattleFinishMethod"] || [method isEqual:@"WebcastLinkMicBattleFinish"];
    BOOL teamfight=[method isEqual:@"WebcastLinkmicTeamfightMessage"] || [method isEqual:@"WebcastLinkmicTeamfightScoreMessage"];
    BOOL status=[method isEqual:@"WebcastBattleStatusMessage"];
    BOOL hosts=[method isEqual:@"WebcastLinkMicBattleMethod"] || [method isEqual:@"WebcastLinkmicBattleMessage"];
    if (!webSeats && !webFinish && !teamfight && !status && !hosts && ![method isEqual:@"WebcastLinkMicArmiesMethod"] && ![method isEqual:@"WebcastLinkMicArmiesMessage"]) return NO;
    NSDictionary *fields=DY778LAProto(payload), *common=DY778LAProto(DY778LAProtoBytes(fields,1));
    if (!room.length || ![DY778LAProtoInteger(common,3) isEqual:room]) return NO;
    NSString *clock=DY778LAProtoInteger(common,4); if (!clock.length) return NO;
    uint64_t time=LABattleClock(clock); if (!time) return NO;
    if (webSeats) return [self consumeWebSeats:fields clock:time];
    if (webFinish) return [self consumeWebFinish:fields clock:time];
    if (teamfight) return [self consumeTeamfight:method fields:fields clock:time];
    if (hosts) {
        NSString *battle=nil; NSDictionary *profiles=LAHostProfiles(fields,&battle);
        if (!battle || [self.retired containsObject:battle]) return NO;
        NSDictionary *settings=DY778LAProto(DY778LAProtoBytes(fields,LAField(@"HTSLiveLinkMicBattle",@"battleSettings")));
        NSString *state=DY778LAProtoInteger(settings,LAField(@"HTSLiveBattleSettings",@"battleStatus"));
        NSString *channel=LARawID(settings,@"HTSLiveBattleSettings",@"channelId");
        uint64_t began=LABattleStart(DY778LAProtoInteger(settings,LAField(@"HTSLiveBattleSettings",@"startTimeMs")),time);
        BOOL associated=[self canAssociateBattle:battle channel:channel start:began owners:profiles.allKeys];
        BOOL explicitlyActive=[state isEqual:@"1"] || [state isEqual:@"3"];
        BOOL finished=[DY778LAProtoInteger(settings,LAField(@"HTSLiveBattleSettings",@"finished")) isEqual:@"1"] || [@[@"2",@"4",@"5"] containsObject:state];
        if (finished) {
            if (self.battle.length && !associated) return NO;
            if (time<self.stateTime || time<self.armyTime || time<self.seatTime) return NO;
            if (associated && self.battle.length) [self recordBoundBattle:battle channel:channel start:began];
            return [self endBattle:battle clock:time];
        }
        if (time<self.stateTime || time<self.armyTime) return NO;
        if (!self.battle.length || !associated) {
            if (!explicitlyActive) { self.nextBattle=battle; self.nextProfiles=profiles; return NO; }
            BOOL hadBattle=self.battle.length>0;
            if (hadBattle) { [self retireBattle:self.battle]; self.strictBoundary=YES; }
            [self clearFinalSnapshot]; self.seats=nil; self.teamScores=nil; self.seatTime=0; self.settled=NO; self.battleRooms=nil;
            self.battle=battle; self.boundBattle=nil; self.battleStartTime=0; self.active=YES; self.provisional=NO; self.stateTime=time;
            self.openedTime=began ?: time;
            [self recordBoundBattle:battle channel:channel start:began];
            self.teams=(!hadBattle && self.unboundTime>=self.openedTime) ? self.unboundTeams : nil;
            self.armyTime=self.teams.count ? self.unboundTime : 0; self.updated=self.teams.count ? NSDate.date : nil;
            self.unboundTeams=nil; self.unboundTime=0; self.profiles=profiles;
            self.status=@"正在接收本场 PK 贡献与成员名单"; return YES;
        }
        if (!self.active || (state.length && !explicitlyActive)) return NO;
        uint64_t opened=(!self.battleStartTime && began) ? MIN(self.openedTime,began) : self.openedTime;
        if (time<opened) return NO;
        BOOL confirmed=(self.provisional || !self.boundBattle.length) && explicitlyActive;
        [self recordBoundBattle:battle channel:channel start:began];
        if (confirmed) {
            self.provisional=NO;
            self.stateTime=MAX(self.stateTime,time);
        }
        if (explicitlyActive && self.unboundTeams.count && self.unboundTime>=self.openedTime && self.unboundTime>=self.armyTime && !self.strictBoundary) {
            self.teams=LASectionsWithSeats(self.unboundTeams,self.seats); self.armyTime=self.unboundTime; self.updated=NSDate.date; confirmed=YES;
        }
        self.unboundTeams=nil; self.unboundTime=0;
        if (!profiles.count || [profiles isEqual:self.profiles]) return confirmed;
        self.profiles=profiles; return YES;
    }
    if (status) {
        NSString *battle=DY778LAIdentifier(DY778LAProtoInteger(fields,2)), *state=DY778LAProtoInteger(fields,4);
        NSArray *refs=LAWebReferences(fields,@[@2,@3]);
        uint64_t began=LABattleStart(DY778LAProtoInteger(fields,8),time);
        if (!battle || !state.length) return NO;
        BOOL active=[state isEqual:@"1"];
        BOOL newRound=active && began && began>self.stateTime && self.battle.length && [self hasBattleReference:battle] &&
            (!self.active || (self.battleStartTime && began>self.battleStartTime));
        if ([self.retired containsObject:battle] && !newRound) return NO;
        if (!active && ![@[@"2",@"3",@"4",@"5"] containsObject:state]) return NO;
        BOOL changed=YES; for (NSString *ref in refs) if (!newRound && [self hasBattleReference:ref]) changed=NO;
        if (!changed && began && self.battleStartTime && began!=self.battleStartTime) return NO;
        BOOL confirms=active && !changed && self.active && (self.provisional || (began && (!self.battleStartTime || began==self.battleStartTime)));
        if (time<self.stateTime && !confirms) return NO;
        if (!changed && !active && (time<self.armyTime || time<self.seatTime)) return NO;
        if (changed && self.battle && (time==self.stateTime || time<self.armyTime || time<self.seatTime)) return NO;
        if (changed && self.battle) { [self retireBattle:self.battle]; self.strictBoundary=YES; }
        if (newRound) for (NSString *ref in refs) [self.retired removeObject:ref];
        if (!changed && !active) [self cacheFinalSnapshot];
        if (changed) {
            [self clearFinalSnapshot]; self.seats=nil; self.teamScores=nil; self.seatTime=0; self.settled=NO; self.battleRooms=nil;
            self.boundBattle=nil; self.battleStartTime=0;
        }
        if (changed || !active || !self.active) { self.teams=nil; self.updated=nil; self.openedTime=began ?: time; self.armyTime=0; }
        if (began) { self.battleStartTime=began; self.openedTime=MIN(self.openedTime,began); }
        if (changed || !active) self.profiles=(active && [battle isEqual:self.nextBattle]) ? self.nextProfiles : nil;
        if ([battle isEqual:self.nextBattle]) { self.nextBattle=nil; self.nextProfiles=nil; }
        if (active && self.provisional && !changed) self.openedTime=MIN(self.openedTime,time);
        if (active && self.unboundTeams.count && self.unboundTime>=self.openedTime && !self.strictBoundary) {
            self.teams=self.unboundTeams; self.armyTime=self.unboundTime; self.updated=NSDate.date;
        }
        self.unboundTeams=nil; self.unboundTime=0; self.provisional=NO;
        if (changed || !self.battle) self.battle=battle;
        self.active=active; self.stateTime=MAX(self.stateTime,time);
        [self recordBattleReferences:refs];
        if (!active) { self.seats=nil; self.teamScores=nil; [self retireBattle:battle]; }
        else self.teams=LASectionsWithSeats(self.teams,self.seats);
        self.status=active ? @"正在接收本场 PK 贡献" : @"当前没有可确认的进行中 PK";
        return YES;
    }
    NSDictionary *v2=DY778LAProto(DY778LAProtoBytes(fields,LAField(@"HTSLiveLinkMicArmies",@"rankListV2")));
    NSDictionary *settings=DY778LAProto(DY778LAProtoBytes(v2,LAField(@"BattleContributorsRankListV2",@"battleSettings")));
    NSString *bound=LARawID(settings,@"BattleSettings",@"battleId");
    NSString *state=DY778LAProtoInteger(settings,LAField(@"BattleSettings",@"battleStatus"));
    NSString *channel=LARawID(settings,@"BattleSettings",@"channelId");
    uint64_t began=LABattleStart(DY778LAProtoInteger(settings,LAField(@"BattleSettings",@"startTimeMs")),time);
    NSArray *identified=LAV2Teams(v2), *teams=DY778LATeams(payload);
    NSMutableArray *owners=[NSMutableArray new];
    for (NSDictionary *team in identified.count ? identified : teams) if ([team[@"id"] length]) [owners addObject:team[@"id"]];
    if ([self.retired containsObject:bound]) return NO;
    BOOL associated=bound && [self canAssociateBattle:bound channel:channel start:began owners:owners];
    if (bound && self.battle && !associated) return NO;
    BOOL finished=[DY778LAProtoInteger(settings,LAField(@"BattleSettings",@"finished")) isEqual:@"1"] || [@[@"2",@"4",@"5"] containsObject:state];
    if (finished) {
        if (time<self.stateTime || time<self.armyTime || time<self.seatTime) return NO;
        if (associated && self.battle.length) [self recordBoundBattle:bound channel:channel start:began];
        return [self endBattle:bound clock:time];
    }
    if (state.length && !([state isEqual:@"1"] || [state isEqual:@"3"])) return NO;
    uint64_t opened=(associated && began && !self.battleStartTime) ? MIN(self.openedTime ?: began,began) : self.openedTime;
    if (self.battle && (!self.active || time<opened || (self.strictBoundary && time==opened) || time<self.armyTime)) return NO;
    if (identified.count) {
        NSMutableDictionary *legacyByID=[NSMutableDictionary new];
        for (NSDictionary *team in teams) if ([team[@"id"] length]) legacyByID[team[@"id"]]=team;
        NSMutableArray *combined=[NSMutableArray new];
        for (NSDictionary *team in identified) [combined addObject:LACombinedArmy(team,legacyByID[team[@"id"]])];
        NSSet *ids=[NSSet setWithArray:[identified valueForKey:@"id"]];
        for (NSDictionary *legacy in teams) {
            if ([ids containsObject:legacy[@"id"]]) continue;
            NSSet *members=[NSSet setWithArray:[legacy[@"members"] valueForKey:@"uid"]];
            BOOL duplicate=NO; if (![legacy[@"id"] length]) for (NSDictionary *team in identified)
                if ([members isEqual:[NSSet setWithArray:[team[@"members"] valueForKey:@"uid"]]]) { duplicate=YES; break; }
            if (!duplicate && combined.count<8) [combined addObject:legacy];
        }
        teams=combined;
    }
    if (!teams.count) return NO;
    if (!self.battle && !bound) {
        if (time<self.unboundTime) return NO;

        self.unboundTeams=teams; self.unboundTime=time; self.teams=LARosterOnly(teams);
        self.status=@"已收到成员名单，正在确认场次"; return YES;
    }
    if (!self.battle) {
        self.battle=bound; self.provisional=YES; self.active=YES;
        self.stateTime=time; self.openedTime=began ?: time; self.unboundTime=0; self.unboundTeams=nil;
        if ([bound isEqual:self.nextBattle]) { self.profiles=self.nextProfiles; self.nextBattle=nil; self.nextProfiles=nil; }
    }
    if (self.provisional && !bound) return NO;
    if (bound) [self recordBoundBattle:bound channel:channel start:began];
    self.status=@"正在接收本场 PK 贡献";
    self.armyTime=time; self.teams=LASectionsWithSeats(teams,self.seats); self.updated=NSDate.date;
    return YES;
}
@end
