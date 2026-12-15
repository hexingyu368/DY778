// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansCheckin.h"
#import "DY778FansCheckinPolicy.h"
#import "DY778Core.h"
#import "DY778AccountScope.h"
#import "DY778RadarNetwork.h"
#import "DY778LiveRequest.h"
NSNotificationName const DY778FansCheckinChanged=@"DY778FansCheckinChanged";
static NSString *const FCStore=@"fansCheckin.accounts";

static NSDictionary *FCDict(id v) {return [v isKindOfClass:NSDictionary.class] ? v : @{};}
static NSMutableDictionary *FCPlan(NSString *account) {
 NSMutableDictionary *plan=[FCDict(FCDict([DY778Preferences() objectForKey:FCStore])[account ?: @""]) mutableCopy];
 for(NSString *k in @[@"templates",@"results",@"attempts",@"contexts"])plan[k]=FCDict(plan[k]);
 for(NSString *k in @[@"entries",@"selected",@"hiddenMembers"])if(![plan[k] isKindOfClass:NSArray.class])plan[k]=@[];
 NSMutableArray *entries=[NSMutableArray new];for(id row in plan[@"entries"])if([row isKindOfClass:NSDictionary.class] && [row[@"uid"] isKindOfClass:NSString.class] && [row[@"name"] isKindOfClass:NSString.class] && [row[@"uid"] length] && [row[@"name"] length]<=120 && entries.count<1000)[entries addObject:row];plan[@"entries"]=entries;
 NSMutableDictionary *results=[NSMutableDictionary new];for(id uid in plan[@"results"])if([uid isKindOfClass:NSString.class] && [plan[@"results"][uid] isKindOfClass:NSDictionary.class])results[uid]=plan[@"results"][uid];plan[@"results"]=results;
 if(![plan[@"minutes"] isKindOfClass:NSNumber.class] || [plan[@"minutes"] integerValue]<0 || [plan[@"minutes"] integerValue]>=1440)plan[@"minutes"]=@540;
 if(![plan[@"enabled"] isKindOfClass:NSNumber.class])plan[@"enabled"]=@NO;
 return plan;
}
static void FCWrite(NSString *account,NSDictionary *plan) {
 if(!account.length)return;NSMutableDictionary *all=[FCDict([DY778Preferences() objectForKey:FCStore]) mutableCopy];all[account]=plan;DY778Set(FCStore,all);
 [NSNotificationCenter.defaultCenter postNotificationName:DY778FansCheckinChanged object:nil];
}
static BOOL FCSelectedMember(NSDictionary *plan, NSString *uid) {
 return uid.length && [plan[@"selected"] containsObject:uid] && [[plan[@"entries"] valueForKey:@"uid"] containsObject:uid];
}

NSString *DY778FansCheckinGuide(void) {
 return @"每日到点读取已选主播的今日日历，只给确认未签到的主播执行免费签到。日历暂不可读时，5 分钟后在前台重新检查。官方禁用或要求送礼时跳过。\n\n「一键补签」立即刷新已选主播的成员资格和今日状态，执行后汇总结果。已提交但回执不明确时，当天跳过重复提交。\n\n请在抖音前台执行。";
}
NSArray *DY778FansCheckinStages(void) {return @[@[@"标记：已进入我的钱包",@"wallet_open"],@[@"标记：已有灯牌主播列表",@"fans_page_open"],@[@"标记：签到前日历",@"calendar_before"],@[@"标记：签到结果已显示",@"checkin_result"],@[@"标记：返回后今天已打钩",@"calendar_after"]];}
@interface DY778FansCheckinBatch : NSObject
@property(nonatomic,copy) NSString *account,*day;
@property(nonatomic) NSUInteger generation;
@property(nonatomic,strong) NSMutableArray<NSString *> *remaining;
@property(nonatomic) BOOL loadingRoster,rosterReady;
@property(nonatomic) NSUInteger signedCount,alreadyCount,skippedCount,unconfirmedCount;
- (BOOL)current;
@end
@implementation DY778FansCheckinBatch
- (BOOL)current {
 return DY778AccountScopeMatches(self.account,self.generation) && [self.day isEqual:DY778FCDay(NSDate.date)] &&
     UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
}
@end
@interface DY778FansCheckinRunner:NSObject
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,copy) NSString *owner;
@property(nonatomic) NSUInteger epoch;
@property(nonatomic,copy) NSString *jobAccount,*jobAnchor,*jobDay,*phase;
@property(nonatomic) NSUInteger jobGeneration;
@property(nonatomic,strong) DY778FansCheckinBatch *batch,*jobBatch;
@property(nonatomic,copy) NSArray *configuration;
- (void)refresh;
- (void)tick;
- (void)scheduleTimer;
@end
@implementation DY778FansCheckinRunner
- (NSArray *)currentConfiguration {NSString *account=DY778AccountScopeCurrentID();NSDictionary *plan=FCPlan(account);return @[account ?: @"",@(DY778AccountScopeGeneration()),plan[@"enabled"],plan[@"minutes"],plan[@"selected"]];}
- (void)preferencesChanged {if(![self.configuration isEqual:[self currentConfiguration]])[self refresh];}
- (void)cancel {
 self.epoch++;NSString *owner=self.owner;self.owner=nil;
 if(owner){[[DY778RadarNetwork shared] cancelOwner:owner];NSMutableDictionary *plan=FCPlan(self.jobAccount),*results=[plan[@"results"] mutableCopy];
  if([results[self.jobAnchor][@"day"] isEqual:self.jobDay] && [results[self.jobAnchor][@"state"] isEqual:@"pending"]){if([plan[@"attempts"][self.jobAnchor] isEqual:self.jobDay])results[self.jobAnchor]=@{@"day":self.jobDay,@"state":@"unconfirmed",@"message":@"任务已暂停；请核对官方结果，今日不重复提交"};else [results removeObjectForKey:self.jobAnchor];plan[@"results"]=results;FCWrite(self.jobAccount,plan);}}
 self.jobAccount=nil;self.jobAnchor=nil;self.jobDay=nil;self.phase=nil;self.jobBatch=nil;
}
- (void)finishBatch:(NSString *)message {
 DY778FansCheckinBatch *batch=self.batch;
 if(!batch)return;
 self.batch=nil;
 BOOL sameAccount=DY778AccountScopeMatches(batch.account,batch.generation);
 [NSNotificationCenter.defaultCenter postNotificationName:DY778FansCheckinChanged object:nil];
 if (sameAccount && UIApplication.sharedApplication.applicationState==UIApplicationStateActive) {
  DY778ShowToast(@"fansCheckin",message,NO,batch.signedCount>0);
 }
 if (![FCPlan(DY778AccountScopeCurrentID())[@"enabled"] boolValue]) {
  [self.timer invalidate];self.timer=nil;
 }
}
- (void)inactive {
 [self.timer invalidate];self.timer=nil;[self cancel];
 [self finishBatch:@"补签已暂停，请回到前台后重试"];
}
- (void)scheduleTimer {
 if(self.timer)return;
 __weak typeof(self) weakSelf=self;
 self.timer=[NSTimer timerWithTimeInterval:30 repeats:YES block:^(__unused NSTimer *timer){[weakSelf tick];}];
 self.timer.tolerance=1;
 [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
}
- (void)refresh {
 self.configuration=[self currentConfiguration];
 if(self.batch){[self tick];return;}
 [self cancel];[self.timer invalidate];self.timer=nil;
 if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
 NSDictionary *plan=FCPlan(DY778AccountScopeCurrentID());if(![plan[@"enabled"] boolValue])return;
 [self scheduleTimer];[self tick];
}
- (void)loadBatchRoster:(DY778FansCheckinBatch *)batch {
 if (batch.loadingRoster) return;
 batch.loadingRoster=YES;
 __weak typeof(self) weakSelf=self;
 DY778FansCheckinRefreshRoster(batch.account,batch.generation,^(BOOL complete, NSString *message) {
  DY778FansCheckinRunner *runner=weakSelf;
  if(runner.batch!=batch)return;
  if(!complete || ![batch current]){
   [runner finishBatch:complete ? @"账号或日期已变化，请重新补签" :
       [@"补签暂停 · " stringByAppendingString:message ?: @"名单读取未完成"]];
   return;
  }
  batch.rosterReady=YES;
  [runner tick];
 });
}
- (void)tick {

 if(self.owner){NSDictionary *latest=FCPlan(self.jobAccount);
  if(!DY778AccountScopeMatches(self.jobAccount,self.jobGeneration) || ![self.jobDay isEqual:DY778FCDay(NSDate.date)] ||
     (self.jobBatch ? ![self.jobBatch current] : ![latest[@"enabled"] boolValue]) || !FCSelectedMember(latest,self.jobAnchor)){
   self.jobBatch.skippedCount++;
   [self cancel];
  }
 }
 if(self.batch && ![self.batch current]) [self finishBatch:@"补签已停止，请在当前账号和日期重新执行"];
 if(self.owner || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
 DY778FansCheckinBatch *batch=self.batch;
 if(batch && !batch.rosterReady){[self loadBatchRoster:batch];return;}
 NSString *account=DY778AccountScopeCurrentID();NSUInteger generation=DY778AccountScopeGeneration();if(!account.length)return;
 NSDate *now=NSDate.date;NSMutableDictionary *plan=FCPlan(account);
 NSString *uid=nil;
 if(batch){
  while(batch.remaining.count && !uid){
   NSString *candidate=batch.remaining.firstObject;
   [batch.remaining removeObjectAtIndex:0];
   if(FCSelectedMember(plan,candidate) && DY778FCOfficialProtocol(candidate))uid=candidate;
   else batch.skippedCount++;
  }
  if(!uid){
   [self finishBatch:[NSString stringWithFormat:@"补签完成 · 已补 %lu · 已签到 %lu · 跳过 %lu · 待核对 %lu",
       (unsigned long)batch.signedCount,(unsigned long)batch.alreadyCount,
       (unsigned long)batch.skippedCount,(unsigned long)batch.unconfirmedCount]];
   return;
  }
 }else uid=DY778FCDue(plan,now,YES).firstObject;
 if(!uid)return;
 [self checkAnchor:uid account:account generation:generation date:now batch:batch];
}
- (void)checkAnchor:(NSString *)uid account:(NSString *)account generation:(NSUInteger)generation
              date:(NSDate *)now batch:(DY778FansCheckinBatch *)batch {
 NSDictionary *request=DY778FCRequest(DY778FCOfficialProtocol(uid),uid,now),*calendar=DY778FCCalendarRequest(uid,now);if(!request||!calendar)return;
 NSString *day=DY778FCDay(now),*owner=[@"fans-checkin." stringByAppendingString:NSUUID.UUID.UUIDString];self.owner=owner;self.jobAccount=account;self.jobAnchor=uid;self.jobDay=day;self.phase=@"calendar";NSUInteger epoch=self.epoch;
 self.jobGeneration=generation;self.jobBatch=batch;
 NSMutableDictionary *plan=FCPlan(account);
 NSMutableDictionary *results=[plan[@"results"] mutableCopy];results[uid]=@{@"day":day,@"state":@"pending",@"message":@"正在读取官方今日签到日历"};plan[@"results"]=results;FCWrite(account,plan);
 __weak typeof(self) weakSelf=self;
 BOOL (^guard)(void)=^BOOL{
  DY778FansCheckinRunner *runner=weakSelf;
  NSDictionary *latest=FCPlan(account);
  return (batch ? runner.batch==batch && [batch current] : [latest[@"enabled"] boolValue]) &&
      FCSelectedMember(latest,uid) && runner && runner.epoch==epoch && [runner.owner isEqual:owner] &&
      DY778AccountScopeMatches(account,generation) && [DY778FCDay(NSDate.date) isEqual:day] &&
      UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
 };
 void (^finish)(NSString *,NSString *)=^(NSString *state,NSString *message){
  if(!guard())return;DY778FansCheckinRunner *runner=weakSelf;BOOL newReceipt=[state isEqual:@"success"] && [runner.phase isEqual:@"finished"];runner.owner=nil;runner.phase=nil;runner.jobBatch=nil;
  NSMutableDictionary *current=FCPlan(account),*r=[current[@"results"] mutableCopy];NSMutableDictionary *result=[@{@"day":day,@"state":state,@"message":message} mutableCopy];
  if([state isEqual:@"calendar_retry"])result[@"retry_after"]=@([NSDate.date timeIntervalSince1970]+300);
  r[uid]=result;current[@"results"]=r;FCWrite(account,current);
  if(batch){
   if(newReceipt)batch.signedCount++;
   else if([state isEqual:@"success"])batch.alreadyCount++;
   else if([state isEqual:@"skipped"])batch.skippedCount++;
   else batch.unconfirmedCount++;
  }else{
   NSString *name=@"所选主播";for(NSDictionary *entry in current[@"entries"])if([entry[@"uid"] isEqual:uid]){name=entry[@"name"];break;}
   DY778ShowToast(@"fansCheckin",[state isEqual:@"success"] ? [name stringByAppendingString:@"粉丝团已签到"] : [NSString stringWithFormat:@"%@：%@",name,message],NO,newReceipt);
  }
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(runner.epoch==epoch)[runner tick];});
 };
 DY778LiveRequestChecked(calendar[@"url"],@"GET",calendar[@"parameters"],owner,guard,^(id body,NSError *error){
  if(!guard()||![weakSelf.phase isEqual:@"calendar"])return;
  weakSelf.phase=@"verified";
  NSDictionary *verdict=error?@{}:DY778FCCalendarState(body,uid,now);NSString *state=verdict[@"state"];
  if([state isEqual:@"already"]){finish(@"success",@"粉丝团已签到");return;}
  if([state isEqual:@"blocked"]){finish(@"skipped",@"官方日历禁用签到或要求送礼，已跳过");return;}
  if(![state isEqual:@"eligible"]){
   NSString *message=error ? @"日历请求失败" : @"日历未返回可核验的当日状态";
   finish(@"calendar_retry",batch ? message : [message stringByAppendingString:@"，5 分钟后在前台重试"]);
   return;
  }
  if([FCPlan(account)[@"attempts"][uid] isEqual:day]){finish(@"unconfirmed",@"今天已有提交记录，请核对官方结果");return;}
  weakSelf.phase=@"queued";

  BOOL (^beginSubmission)(void)=^BOOL{
   DY778FansCheckinRunner *runner=weakSelf;
   if(!guard() || ![runner.phase isEqual:@"queued"])return NO;
   NSMutableDictionary *current=FCPlan(account),*attempts=[current[@"attempts"] mutableCopy];
   if([attempts[uid] isEqual:day])return NO;
   runner.phase=@"submit";
   attempts[uid]=day;current[@"attempts"]=attempts;FCWrite(account,current);
   return YES;
  };
  DY778LiveRequestWithSubmission(request[@"url"],@"POST",request[@"parameters"],owner,guard,beginSubmission,^(id receipt,NSError *submitError){
   if(!guard())return;
   if([weakSelf.phase isEqual:@"queued"]){
    finish(@"calendar_retry", @"免费签到请求暂未提交，请稍后重试");
    return;
   }
   if(![weakSelf.phase isEqual:@"submit"])return;
   weakSelf.phase=@"finished";
   BOOL success=!submitError&&DY778FCTemplate(request[@"url"],@"POST",request[@"parameters"],receipt,now)!=nil;
   if(success){finish(@"success",@"粉丝团已签到");return;}
   NSDictionary *returned=DY778FCBusinessBody(receipt);id code=returned[@"status_code"] ?: returned[@"statusCode"];BOOL rejected=!submitError&&code&&![[code description] isEqual:@"0"];
   finish(rejected?@"skipped":@"unconfirmed",rejected?@"官方未接受免费签到，已跳过":@"未取得今日成功回执，请核对官方结果；今日不重复提交");
  });
 });
}

@end
static DY778FansCheckinRunner *FCRunner;
void DY778StartFansCheckin(void) {
 if(!NSThread.isMainThread){dispatch_async(dispatch_get_main_queue(),^{DY778StartFansCheckin();});return;}
 DY778FansRosterInstall();
 if(!FCRunner){FCRunner=[DY778FansCheckinRunner new];NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
 [nc addObserver:FCRunner selector:@selector(refresh) name:UIApplicationDidBecomeActiveNotification object:nil];
 [nc addObserver:FCRunner selector:@selector(inactive) name:UIApplicationWillResignActiveNotification object:nil];
 [nc addObserver:FCRunner selector:@selector(refresh) name:DY778AccountScopeChangedNotification object:nil];
 [nc addObserver:FCRunner selector:@selector(refresh) name:UIApplicationSignificantTimeChangeNotification object:nil];
 [nc addObserver:FCRunner selector:@selector(preferencesChanged) name:DY778PreferencesChangedNotification object:nil];}
 [FCRunner refresh];
}
NSDictionary *DY778FansCheckinSnapshot(void) {
 NSString *account=DY778AccountScopeCurrentID();
 NSMutableDictionary *plan=FCPlan(account);plan[@"account"]=account ?: @"";plan[@"generation"]=@(DY778AccountScopeGeneration());
 plan[@"catching_up"]=@(FCRunner.batch!=nil && DY778AccountScopeMatches(FCRunner.batch.account,FCRunner.batch.generation));
 return plan;
}
void DY778FansCheckinCatchUp(NSString *account, NSUInteger generation) {
 if(!NSThread.isMainThread){dispatch_async(dispatch_get_main_queue(),^{ DY778FansCheckinCatchUp(account,generation); });return;}
 if(!DY778AccountScopeMatches(account,generation) || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
 if(FCRunner.batch)return;
 NSArray *selected=FCPlan(account)[@"selected"];
 if(!selected.count){DY778ShowToast(@"fansCheckin",@"请先勾选需要补签的主播",NO,NO);return;}
 if(!FCRunner)DY778StartFansCheckin();
 DY778FansCheckinBatch *batch=[DY778FansCheckinBatch new];
 batch.account=account;batch.generation=generation;batch.day=DY778FCDay(NSDate.date);
 batch.remaining=[[[NSOrderedSet alloc] initWithArray:selected].array mutableCopy];
 FCRunner.batch=batch;
 [FCRunner scheduleTimer];
 [NSNotificationCenter.defaultCenter postNotificationName:DY778FansCheckinChanged object:nil];
 [FCRunner tick];
}
BOOL DY778FansCheckinSave(NSString *account,NSUInteger generation,NSArray *selected,NSInteger minutes,BOOL enabled) {
 if(!NSThread.isMainThread || !account.length || !DY778AccountScopeMatches(account,generation) || minutes<0 || minutes>=1440)return NO;
 NSMutableDictionary *plan=FCPlan(account);NSMutableSet *allowed=[NSMutableSet new];for(NSDictionary *row in plan[@"entries"])if([row isKindOfClass:NSDictionary.class] && [row[@"uid"] isKindOfClass:NSString.class])[allowed addObject:row[@"uid"]];
 NSMutableOrderedSet *clean=[NSMutableOrderedSet new];for(id uid in selected)if([allowed containsObject:uid])[clean addObject:uid];plan[@"selected"]=clean.array;plan[@"minutes"]=@(minutes);plan[@"enabled"]=@(enabled);FCWrite(account,plan);DY778StartFansCheckin();return YES;
}

static BOOL FCFallbackMemberName(NSString *name,NSString *uid){return !name.length||[name isEqual:uid]||[name isEqual:[@"主播 " stringByAppendingString:uid]];}
static NSDictionary *FCMergedMember(NSDictionary *row, NSDictionary *old) {
    if (!old) return row;
    NSMutableDictionary *merged = [row mutableCopy];
    NSString *uid = row[@"uid"];
    if (FCFallbackMemberName(row[@"name"],uid) && !FCFallbackMemberName(old[@"name"],uid)) merged[@"name"] = old[@"name"];
    for (NSString *key in @[@"level", @"lamp_status", @"avatarURLs"])
        if (!merged[key] && old[key]) merged[key] = old[key];
    return [merged copy];
}

void DY778FansCheckinObserveContext(id schema) {
 NSDictionary *context=DY778FCFreeContext(schema);if(!context)return;
 NSUInteger generation=0;NSString *account=DY778AccountScopeCaptureKnownID(&generation);if(!account.length)return;
 dispatch_async(dispatch_get_main_queue(),^{
  if(!DY778AccountScopeMatches(account,generation))return;
  NSMutableDictionary *plan=FCPlan(account),*contexts=[plan[@"contexts"] mutableCopy];
  if(contexts.count>=1000&&!contexts[context[@"anchor"]])return;
  if([contexts[context[@"anchor"]] isEqual:context])return;
  contexts[context[@"anchor"]]=context;plan[@"contexts"]=contexts;FCWrite(account,plan);
 });
}

static void FCReconcileRoster(NSString *account,NSArray *confirmed,NSArray *revoked,BOOL replace) {
 NSMutableDictionary *plan=FCPlan(account),*entries=[NSMutableDictionary new],*previous=[NSMutableDictionary new];
 for(NSDictionary *row in plan[@"entries"])if([row isKindOfClass:NSDictionary.class]&&row[@"uid"])previous[row[@"uid"]]=row;
 if(!replace)for(NSDictionary *row in previous.allValues)entries[row[@"uid"]]=row;
 for(NSString *uid in revoked)[entries removeObjectForKey:uid];
 for(NSDictionary *row in confirmed){NSString *uid=row[@"uid"];if([plan[@"hiddenMembers"] containsObject:uid]||[revoked containsObject:uid]||(!entries[uid]&&entries.count>=1000))continue;
  entries[uid]=FCMergedMember(row,previous[uid]);
 }
 NSMutableArray *selected=[NSMutableArray new];for(NSString *uid in plan[@"selected"])if(entries[uid])[selected addObject:uid];
 NSMutableDictionary *templates=[NSMutableDictionary new];for(NSString *uid in entries){NSDictionary *fixed=DY778FCOfficialProtocol(uid);if(fixed)templates[uid]=fixed;}
 NSArray *sorted=[[entries allValues] sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"name"] compare:b[@"name"]];}];
 if([sorted isEqual:plan[@"entries"]]&&[selected isEqual:plan[@"selected"]])return;
 plan[@"entries"]=sorted;plan[@"selected"]=selected;plan[@"templates"]=templates;FCWrite(account,plan);
}
BOOL DY778FansCheckinRemoveMember(NSString *account, NSUInteger generation, NSString *uid) {
    if (!NSThread.isMainThread || !DY778AccountScopeMatches(account,generation) || !uid.length) return NO;
    NSMutableDictionary *plan=FCPlan(account);
    NSMutableArray *entries=[plan[@"entries"] mutableCopy];
    NSUInteger index=[[entries valueForKey:@"uid"] indexOfObject:uid];
    if (index==NSNotFound) return NO;
    [entries removeObjectAtIndex:index];
    NSMutableOrderedSet *hidden=[NSMutableOrderedSet orderedSetWithArray:plan[@"hiddenMembers"]];
    [hidden addObject:uid]; plan[@"hiddenMembers"]=hidden.array; plan[@"entries"]=entries;
    NSMutableArray *selected=[plan[@"selected"] mutableCopy]; [selected removeObject:uid]; plan[@"selected"]=selected;
    NSMutableDictionary *templates=[plan[@"templates"] mutableCopy]; [templates removeObjectForKey:uid]; plan[@"templates"]=templates;
    FCWrite(account,plan);
    return YES;
}
void DY778FansCheckinLearnRoster(NSString *account,NSUInteger generation,id url,id body) {
 if(!account.length||!DY778FCRosterURL(url))return;
 NSDictionary *root=DY778FCBusinessBody(body);if(![[root[@"status_code"] description] isEqual:@"0"])return;
 NSDictionary *data=FCDict(root[@"data"]);NSArray *rows,*revoked=@[];
 if([[NSURLComponents componentsWithString:[url description]].path containsString:@"user_auto_light_up_list"]){
  NSDictionary *page=DY778FCManagementPage(root);rows=page[@"entries"];revoked=page[@"revoked"]?:@[];
 }
 else rows=DY778FCRoster(data[@"user_profile"]);
 if(!rows.count&&!revoked.count)return;
 dispatch_async(dispatch_get_main_queue(),^{if(DY778AccountScopeMatches(account,generation)){FCReconcileRoster(account,rows,revoked,NO);}});
}

@interface DY778FansCheckinRosterRefresh:NSObject
@property(nonatomic,copy) NSString *account,*owner;
@property(nonatomic) NSUInteger generation,offset,pages;
@property(nonatomic,strong) NSMutableSet *seenMembers,*seenPages,*revoked;
@property(nonatomic,strong) NSMutableDictionary *confirmed;
@property(nonatomic) BOOL unresolved;
@property(nonatomic,strong) NSMutableArray *completions;
@property(nonatomic) BOOL stopped;
- (void)next;
- (void)cancel;
- (void)finish:(BOOL)complete message:(NSString *)message;
@end
static DY778FansCheckinRosterRefresh *FCListRefresh;
@implementation DY778FansCheckinRosterRefresh
- (BOOL)current {return !self.stopped&&FCListRefresh==self&&DY778AccountScopeMatches(self.account,self.generation)&&UIApplication.sharedApplication.applicationState==UIApplicationStateActive;}
- (void)finish:(BOOL)complete message:(NSString *)message {
 if(self.stopped)return;self.stopped=YES;
 [NSNotificationCenter.defaultCenter removeObserver:self];[[DY778RadarNetwork shared] cancelOwner:self.owner];
 if(FCListRefresh==self) FCListRefresh=nil;
 NSArray *replies=[self.completions copy];self.completions=nil;
 if(DY778AccountScopeMatches(self.account,self.generation)){
  NSMutableDictionary *plan=FCPlan(self.account);plan[@"roster_refresh"]=@{@"state":complete?@"complete":@"partial",@"message":message,@"pages":@(self.pages),@"read_count":@(self.seenMembers.count),@"count":@([plan[@"entries"] count])};FCWrite(self.account,plan);
 }
 for(void (^reply)(BOOL,NSString *) in replies) reply(complete,message);
}
- (void)cancel {[self finish:NO message:@"名单刷新已取消，保留已知成员；明确退出项已移除"] ;}
- (void)next {
 if(![self current]){[self cancel];return;}
 if(self.pages>=20){[self finish:NO message:@"已达到本轮1000条读取上限，已有名单保留；未声明读取完整"];return;}
 NSUInteger offset=self.offset;
 __weak typeof(self) weakSelf=self;
 DY778LiveRequestChecked(@"https://webcast.amemv.com/webcast/fansclub/user_auto_light_up_list/",@"GET",@{@"offset":@(offset),@"count":@50,@"tab_type":@"all"},self.owner,^BOOL{return [weakSelf current];},^(id body,NSError *error){
  DY778FansCheckinRosterRefresh *refresh=weakSelf;if(!refresh||![refresh current]||refresh.offset!=offset)return;
  NSDictionary *page=error?nil:DY778FCManagementPage(body);
  if(!page){[refresh finish:NO message:@"官方名单读取失败或格式未知，已有名单保留"];return;}
  NSArray *rows=page[@"entries"];BOOL more=[page[@"has_more"] boolValue];NSUInteger count=[page[@"received_count"] unsignedIntegerValue];
  if(count>50){[refresh finish:NO message:@"官方分页数量超出请求范围，已有名单保留"];return;}

  if(![page[@"membership_complete"] boolValue])refresh.unresolved=YES;
  for(NSDictionary *row in rows){NSString *uid=row[@"uid"];[refresh.seenMembers addObject:uid];refresh.confirmed[uid]=row;if([refresh.revoked containsObject:uid])refresh.unresolved=YES;}
  for(NSString *uid in page[@"revoked"]){[refresh.revoked addObject:uid];if(refresh.confirmed[uid])refresh.unresolved=YES;}
  NSMutableSet *merged=[NSMutableSet setWithArray:[FCPlan(refresh.account)[@"entries"] valueForKey:@"uid"]];[merged addObjectsFromArray:[rows valueForKey:@"uid"]];[merged minusSet:refresh.revoked];
  FCReconcileRoster(refresh.account,rows,refresh.revoked.allObjects,NO);refresh.pages++;refresh.offset+=50;
  if(merged.count>1000){[refresh finish:NO message:@"名单达到1000位保存上限，未声明全部导入"];return;}

  NSArray *ids=[[rows valueForKey:@"uid"] sortedArrayUsingSelector:@selector(compare:)];
  NSArray *negative=[page[@"revoked"] sortedArrayUsingSelector:@selector(compare:)];
  NSString *fingerprint=[NSString stringWithFormat:@"%@|%@",[ids componentsJoinedByString:@","],[negative componentsJoinedByString:@","]];
  if((more&&!count)||((ids.count||negative.count)&&[refresh.seenPages containsObject:fingerprint])){[refresh finish:NO message:@"官方名单分页未前进，已停止并保留已读取主播；明确退出项已移除"];return;}
  if(ids.count||negative.count)[refresh.seenPages addObject:fingerprint];
  if(!more){
   if(refresh.unresolved){[refresh finish:NO message:@"分页已结束，但部分会员结构未知；保留旧名单并撤销明确退出项"];return;}
   FCReconcileRoster(refresh.account,refresh.confirmed.allValues,refresh.revoked.allObjects,YES);
   [refresh finish:YES message:[NSString stringWithFormat:@"已读完官方名单，当前%lu位已有灯牌主播；已移除失效选择",(unsigned long)refresh.confirmed.count]];return;
  }

  dispatch_async(dispatch_get_main_queue(),^{[refresh next];});
 });
}
@end
void DY778FansCheckinRefreshRoster(NSString *account,NSUInteger generation,void (^completion)(BOOL,NSString *)) {
 if(!NSThread.isMainThread){dispatch_async(dispatch_get_main_queue(),^{DY778FansCheckinRefreshRoster(account,generation,completion);});return;}
 if(!DY778AccountScopeMatches(account,generation)||UIApplication.sharedApplication.applicationState!=UIApplicationStateActive){if(completion)completion(NO,@"账号已改变或应用不在前台，请重新刷新");return;}

 if([FCListRefresh current] && [FCListRefresh.account isEqual:account] && FCListRefresh.generation==generation){
  if(completion)[FCListRefresh.completions addObject:[completion copy]];
  return;
 }
 [FCListRefresh cancel];DY778FansCheckinRosterRefresh *refresh=[DY778FansCheckinRosterRefresh new];refresh.account=account;refresh.generation=generation;refresh.owner=[@"fans-roster." stringByAppendingString:NSUUID.UUID.UUIDString];refresh.completions=[NSMutableArray new];refresh.seenMembers=[NSMutableSet new];refresh.seenPages=[NSMutableSet new];refresh.revoked=[NSMutableSet new];refresh.confirmed=[NSMutableDictionary new];FCListRefresh=refresh;
 if(completion)[refresh.completions addObject:[completion copy]];
 NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;[nc addObserver:refresh selector:@selector(cancel) name:DY778AccountScopeChangedNotification object:nil];[nc addObserver:refresh selector:@selector(cancel) name:UIApplicationWillResignActiveNotification object:nil];
 NSMutableDictionary *plan=FCPlan(account);plan[@"roster_refresh"]=@{@"state":@"loading",@"message":@"正在分页读取官方已有粉丝团名单"};FCWrite(account,plan);[refresh next];
}
