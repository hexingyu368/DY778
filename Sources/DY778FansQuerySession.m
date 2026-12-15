// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansQuerySession.h"
#import "DY778FansService.h"
#import "DY778AccountScope.h"

NSNotificationName const DY778FansQuerySessionChanged=@"DY778FansQuerySessionChanged";
static NSMutableDictionary<NSString *,DY778FansQuerySession *> *DY778FansSessions;
static dispatch_queue_t DY778FansHistoryQueue;
NSString *DY778FansBeijingTime(NSDate *date) {
    if (!date) return @"尚未开始";
    NSDateFormatter *formatter=[NSDateFormatter new]; formatter.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:8*3600]; formatter.dateFormat=@"yyyy-MM-dd HH:mm:ss";
    return [[formatter stringFromDate:date] stringByAppendingString:@"（北京时间）"];
}
static NSString *DY778FansHistoryDirectory(NSString *account) {
    if (!DY778FansUID(account)) return nil;
    NSString *base=NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject;
    return [[base stringByAppendingPathComponent:@"DY778/FansQueries"] stringByAppendingPathComponent:account];
}
static BOOL DY778FansSessionMatches(NSDictionary *person,NSDictionary *anchor,NSDictionary *otherPerson,NSDictionary *otherAnchor) {

    return DY778FansSamePerson(person,otherPerson) && ((!anchor && !otherAnchor) || (anchor && otherAnchor && DY778FansSamePerson(anchor,otherAnchor)));
}
static NSArray *DY778FansResultKeys(void) {
    return @[@"person",@"anchor",@"level",@"minimum",@"maximum",@"clubs",@"date",@"notice",@"source",@"libraryRows",@"libraryTotal",@"libraryCompleted",@"libraryUnknown",@"libraryComplete"];
}
@interface DY778FansQuerySession ()
@property(nonatomic,strong) DY778FansService *service;
@property(nonatomic) NSUInteger generation,accountGeneration;
@property(nonatomic) BOOL resumeWhenActive;
@end
@implementation DY778FansQuerySession
+ (void)initialize {
    if (self!=DY778FansQuerySession.class) return;
    DY778FansSessions=[NSMutableDictionary new];
    DY778FansHistoryQueue=dispatch_queue_create("com.dy778.fans.history",DISPATCH_QUEUE_SERIAL);
}
- (instancetype)init {
    if (!(self=[super init])) return nil;
    self.service=[DY778FansService new]; self.status=@"等待查询";
    NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(scopeChanged) name:DY778AccountScopeChangedNotification object:nil];
    [center addObserver:self selector:@selector(scopeChanged) name:DY778PreferencesChangedNotification object:nil];
    [center addObserver:self selector:@selector(background) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(active) name:UIApplicationDidBecomeActiveNotification object:nil];
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; [self.service cancel]; }
+ (instancetype)newSessionForPerson:(NSDictionary *)person anchor:(NSDictionary *)anchor {
    NSString *account=DY778AccountScopeCurrentID();
    for (DY778FansQuerySession *running in DY778FansSessions.allValues)
        if (running.busy && [running.account isEqual:account] && DY778FansSessionMatches(person,anchor,running.person,running.anchor)) return running;
    DY778FansQuerySession *session=[self new]; session.identifier=NSUUID.UUID.UUIDString;
    session.account=DY778AccountScopeCurrentID(); session.person=person; session.anchor=anchor;
    session.accountGeneration=DY778AccountScopeGeneration();
    if (anchor) { NSMutableDictionary *entry=[anchor mutableCopy]; entry[@"enabled"]=@YES; session.entries=DY778FansLibraryNormalize(@[entry],nil) ?: @[]; }
    else session.entries=DY778FansLibraryEntries(session.account);
    DY778FansSessions[session.identifier]=session; return session;
}
+ (NSArray<NSDictionary *> *)historyForPerson:(NSDictionary *)person {
    NSString *account=DY778AccountScopeCurrentID(),*directory=DY778FansHistoryDirectory(account);
    if (!directory) return @[];

    dispatch_sync(DY778FansHistoryQueue,^{});
    NSMutableDictionary *records=[NSMutableDictionary new];
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:nil]) {
        if (![name.pathExtension isEqual:@"plist"]) continue;
        NSDictionary *record=[NSDictionary dictionaryWithContentsOfFile:[directory stringByAppendingPathComponent:name]];
        if ([record[@"account"] isEqual:account] && DY778FansSamePerson(person,record[@"person"]) && [record[@"id"] isKindOfClass:NSString.class] && [record[@"started"] isKindOfClass:NSDate.class]) records[record[@"id"]]=record;
    }
    for (DY778FansQuerySession *session in DY778FansSessions.allValues)
        if ([session.account isEqual:account] && session.startedAt && DY778FansSamePerson(person,session.person)) records[session.identifier]=session.record;
    return [records.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) { return [b[@"started"] compare:a[@"started"]]; }];
}
+ (instancetype)sessionWithRecord:(NSDictionary *)record {
    if (![record[@"account"] isEqual:DY778AccountScopeCurrentID()] || ![record[@"id"] isKindOfClass:NSString.class]) return nil;
    DY778FansQuerySession *session=DY778FansSessions[record[@"id"]]; if (session) return session;
    if (![record[@"person"] isKindOfClass:NSDictionary.class] || ![record[@"entries"] isKindOfClass:NSArray.class]) return nil;
    session=[self new]; session.identifier=record[@"id"]; session.account=record[@"account"]; session.person=record[@"person"];
    session.anchor=[record[@"anchor"] isKindOfClass:NSDictionary.class] ? record[@"anchor"] : nil;
    session.entries=DY778FansLibraryNormalize(record[@"entries"],nil); if (!session.entries) return nil;
    session.startedAt=record[@"started"]; session.updatedAt=record[@"updated"]; session.complete=[record[@"complete"] boolValue];
    session.status=session.complete ? @"已保存的查询结果" : @"查询已暂停，可继续上次进度";
    NSDictionary *result=record[@"result"];
    if ([result isKindOfClass:NSDictionary.class] && [result[@"person"] isKindOfClass:NSDictionary.class] && [result[@"libraryRows"] isKindOfClass:NSArray.class]) {
        session.result=[DY778FansResult new];
        for (NSString *key in DY778FansResultKeys()) if (result[key]) [session.result setValue:result[key] forKey:key];
    }
    session.accountGeneration=DY778AccountScopeGeneration(); DY778FansSessions[session.identifier]=session;
    return session;
}
+ (instancetype)sessionForPerson:(NSDictionary *)person anchor:(NSDictionary *)anchor {
    for (NSDictionary *record in [self historyForPerson:person])
        if (DY778FansSessionMatches(person,anchor,record[@"person"],record[@"anchor"])) {
            DY778FansQuerySession *session=[self sessionWithRecord:record]; if (session) return session;
        }
    return [self newSessionForPerson:person anchor:anchor];
}
- (NSDictionary *)record {
    NSMutableDictionary *record=[@{@"version":@1,@"id":self.identifier ?: @"",@"account":self.account ?: @"",@"person":self.person ?: @{},@"entries":self.entries ?: @[],@"complete":@(self.complete),@"status":self.status ?: @""} mutableCopy];
    if (self.anchor) record[@"anchor"]=self.anchor;
    if (self.startedAt) record[@"started"]=self.startedAt;
    if (self.updatedAt) record[@"updated"]=self.updatedAt;
    if (self.result) { NSMutableDictionary *result=[NSMutableDictionary new]; for (NSString *key in DY778FansResultKeys()) { id value=[self.result valueForKey:key]; if (value) result[key]=value; } record[@"result"]=result; }
    return [record copy];
}
- (void)publish:(BOOL)save {
    if (save && self.startedAt) {
        self.updatedAt=NSDate.date;
        NSDictionary *record=self.record; NSString *directory=DY778FansHistoryDirectory(self.account);
        NSString *filename=[self.identifier stringByAppendingPathExtension:@"plist"];
        if (directory && [filename.lastPathComponent isEqual:filename]) dispatch_async(DY778FansHistoryQueue,^{
            [NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
            NSData *data=[NSPropertyListSerialization dataWithPropertyList:record format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
            if (data) [data writeToFile:[directory stringByAppendingPathComponent:filename] options:NSDataWritingAtomic error:nil];
        });
    }
    [NSNotificationCenter.defaultCenter postNotificationName:DY778FansQuerySessionChanged object:self];
}
- (void)pause {
    if (!self.busy) return;
    self.resumeWhenActive=NO; self.generation++; [self.service cancel]; self.busy=NO;
    self.status=@"查询已暂停，点击继续从未完成的主播开始"; [self publish:YES];
}
- (void)scopeChanged {
    if (self.busy && (!DY778AccountScopeMatches(self.account,self.accountGeneration) || !DY778Bool(@"fans.enabled"))) {
        [self pause]; self.status=@"账号或设置已变化，进度已保存"; [self publish:YES];
    }
    if (!DY778Bool(@"fans.enabled") || ![self.account isEqual:DY778AccountScopeCurrentID()]) self.resumeWhenActive=NO;
}
- (void)background {
    BOOL resume=self.busy || self.resumeWhenActive; [self pause]; self.resumeWhenActive=resume;
}
- (void)active {
    if (!self.resumeWhenActive) return; self.resumeWhenActive=NO;
    if (DY778AccountScopeMatches(self.account,self.accountGeneration)) [self resume];
}
- (void)resume {
    if (self.busy || self.complete || !DY778Bool(@"fans.enabled") || ![self.account isEqual:DY778AccountScopeCurrentID()] || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
    self.accountGeneration=DY778AccountScopeGeneration(); NSUInteger token=++self.generation;
    self.busy=YES; self.status=self.startedAt ? @"正在继续上次查询…" : @"正在查询主播库…";
    if (!self.startedAt) self.startedAt=NSDate.date;
    __weak typeof(self) weakSelf=self;
    BOOL (^valid)(void)=^BOOL { return weakSelf && weakSelf.busy && weakSelf.generation==token && DY778AccountScopeMatches(weakSelf.account,weakSelf.accountGeneration); };
    self.service.progress=^(NSString *text) { if (!valid()) return; weakSelf.status=text; [weakSelf publish:NO]; };
    self.service.partialResult=^(DY778FansResult *result) { if (!valid()) return; weakSelf.result=result; [weakSelf publish:YES]; };
    [self publish:YES];
    [self.service resumeLibraryForTarget:self.person entries:self.entries result:self.result completion:^(DY778FansResult *result,NSError *error) {
        if (!valid()) return;
        DY778FansQuerySession *self=weakSelf; self.busy=NO;
        if (result) { self.result=result; self.person=result.person ?: self.person; }
        self.complete=result.libraryComplete;
        self.status=error.localizedDescription ?: (self.complete ? @"查询完成" : @"查询已暂停，可继续");
        if (!self.complete && UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) self.resumeWhenActive=YES;
        [self publish:YES];
    }];
}
@end
