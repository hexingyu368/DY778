// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778ShareAvatarSource.h"
#import "DY778ShareParserModel.h"
#import "DY778Core.h"
#import "DY778AccountScope.h"
#include <string.h>

static NSMutableDictionary *ASJobs;
static NSCache *ASCache;
static BOOL ASCan(id object,SEL selector,const char *result,NSArray *args) {
    NSMethodSignature *sig=[object methodSignatureForSelector:selector];
    if (!sig || strcmp(sig.methodReturnType,result) || sig.numberOfArguments!=args.count+2) return NO;
    for (NSUInteger i=0;i<args.count;i++) if (strcmp([sig getArgumentTypeAtIndex:i+2],[args[i] UTF8String])) return NO;
    return YES;
}
static NSString *ASText(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
@interface DY778AvatarSourceJob : NSObject
@property(nonatomic,copy) NSString *key,*account;
@property(nonatomic,strong) NSDictionary *result;
@property(nonatomic,strong) NSMutableDictionary *listeners;
@property(nonatomic,strong) id task;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL done;
- (void)finish:(id)response;
@end
@implementation DY778AvatarSourceJob
- (void)finish:(id)response {
    if (self.done) return; self.done=YES;
    id task=self.task; self.task=nil;
    if (ASCan(task,@selector(cancel),"v",@[])) @try { ((void(*)(id,SEL))objc_msgSend)(task,@selector(cancel)); } @catch (__unused NSException *e) {}
    NSDictionary *verified=DY778AccountScopeMatches(self.account,self.generation) ? DY778ShareParserAvatarProfileResult(self.result,response) : nil;
    if (verified) [ASCache setObject:@{@"result":verified,@"until":@(NSDate.date.timeIntervalSince1970+300)} forKey:self.key];
    NSArray *listeners=self.listeners.allValues; [self.listeners removeAllObjects];
    if (ASJobs[self.key]==self) [ASJobs removeObjectForKey:self.key];
    for (void (^reply)(NSDictionary *) in listeners) reply(verified ?: self.result);
}
@end
dispatch_block_t DY778ShareAvatarResolve(NSDictionary *result,void (^reply)(NSDictionary *)) {
    NSCAssert(NSThread.isMainThread,@"Avatar profile lookup starts on main queue");
    static dispatch_once_t once; dispatch_once(&once,^{ ASJobs=[NSMutableDictionary new]; ASCache=[NSCache new]; ASCache.countLimit=32; });
    NSString *uid=ASText(result[@"authorUID"]),*sec=ASText(result[@"authorSecUID"]);
    BOOL uidValid=uid.length>0 && uid.length<=32 && ![uid isEqual:@"0"] && [uid rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location==NSNotFound;
    BOOL secValid=sec.length>0 && sec.length<=256 && [sec rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-"].invertedSet].location==NSNotFound;
    NSUInteger generation=0; NSString *account=DY778AccountScopeCaptureKnownID(&generation);
    Class cls=NSClassFromString(@"AWENetworkService"); SEL sel=NSSelectorFromString(@"getWithURLString:params:timeout:completion:");
    __block BOOL cancelled=NO;
    if ((!uidValid && !secValid) || !account.length || !ASCan(cls,sel,"@",@[@"@",@"@",@"d",@"@?"])) {
        dispatch_async(dispatch_get_main_queue(),^{ if (!cancelled) reply(result); }); return [^{cancelled=YES;} copy];
    }
    NSString *key=[NSString stringWithFormat:@"%@/%lu/%@/%@",account,(unsigned long)generation,uid,sec];
    NSDictionary *cached=[ASCache objectForKey:key];
    if ([cached[@"until"] doubleValue]>NSDate.date.timeIntervalSince1970) {

        NSMutableDictionary *updated=[result mutableCopy];
        for (NSString *field in @[@"avatar",@"avatarURLs",@"avatarOriginalURLs",@"avatarSource"]) updated[field]=cached[@"result"][field];
        dispatch_async(dispatch_get_main_queue(),^{ if (!cancelled) reply(updated); }); return [^{cancelled=YES;} copy];
    }
    DY778AvatarSourceJob *job=ASJobs[key]; BOOL fresh=!job;
    if (fresh && ASJobs.count>=8) { dispatch_async(dispatch_get_main_queue(),^{if(!cancelled)reply(result);});return [^{cancelled=YES;} copy]; }
    if (fresh) { job=[DY778AvatarSourceJob new]; job.key=key;job.account=account;job.generation=generation;job.result=result;job.listeners=[NSMutableDictionary new];ASJobs[key]=job; }
    NSString *listener=NSUUID.UUID.UUIDString; job.listeners[listener]=[reply copy];
    if (fresh) {
        NSMutableDictionary *params=[@{@"source":@"other_profile"} mutableCopy];
        if (uidValid) params[@"user_id"]=uid; if (secValid) params[@"sec_user_id"]=sec;
        __weak DY778AvatarSourceJob *weak=job;
        void (^callback)(id,id)=[^(id first,id second) {
            id response=[first isKindOfClass:NSDictionary.class] ? first : [second isKindOfClass:NSDictionary.class] ? second : nil;
            BOOL error=[first isKindOfClass:NSError.class] || [second isKindOfClass:NSError.class];
            dispatch_async(dispatch_get_main_queue(),^{[weak finish:error ? nil : response];});
        } copy];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,7*NSEC_PER_SEC),dispatch_get_main_queue(),^{[weak finish:nil];});
        @try { job.task=((id(*)(id,SEL,id,id,double,id))objc_msgSend)(cls,sel,@"https://aweme.snssdk.com/aweme/v1/user/profile/other/",params,6.0,callback); }
        @catch (__unused NSException *e) { dispatch_async(dispatch_get_main_queue(),^{[weak finish:nil];}); }
    }
    __weak DY778AvatarSourceJob *weak=job;
    return [^{ DY778AvatarSourceJob *current=weak;[current.listeners removeObjectForKey:listener];if(!current.listeners.count)[current finish:nil]; } copy];
}
