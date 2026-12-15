// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansCheckin.h"
#import "DY778FansCheckinPolicy.h"
#import "DY778AccountScope.h"
#import "DY778Core.h"
#import <objc/runtime.h>
#include <string.h>

static NSMutableSet *FCRInstalled;
typedef struct {void *isa;int flags,reserved;void *invoke,*descriptor;} FCRBlock;
static BOOL FCRBlockABI(id block,NSUInteger count){
    if(!block||![block isKindOfClass:NSClassFromString(@"NSBlock")])return NO;
    const FCRBlock *b=(__bridge const void *)block;if(!(b->flags&(1<<30))||!b->descriptor)return NO;
    const uint8_t *d=b->descriptor;d+=2*sizeof(unsigned long);if(b->flags&(1<<25))d+=2*sizeof(void *);
    const char *encoding=*(const char *const *)d;if(!encoding)return NO;
    @try{NSMethodSignature *s=[NSMethodSignature signatureWithObjCTypes:encoding];if(s.numberOfArguments!=count+1||strcmp(s.methodReturnType,"v"))return NO;for(NSUInteger i=1;i<=count;i++)if([s getArgumentTypeAtIndex:i][0]!='@')return NO;return YES;}@catch(__unused NSException *e){return NO;}
}
static BOOL FCRURL(id raw){return DY778FCRosterURL(raw);
}
static void FCRReceived(NSString *account,NSUInteger generation,id url,NSArray *objects){
    for(id value in objects)if([value isKindOfClass:NSError.class])return;
    for(id value in objects)if([value isKindOfClass:NSHTTPURLResponse.class]&&([value statusCode]<200||[value statusCode]>=300))return;
    for(id value in objects)if([value isKindOfClass:NSDictionary.class]||[value isKindOfClass:NSData.class])DY778FansCheckinLearnRoster(account,generation,url,value);
}
static id FCRWrap(id callback,id url){
    if(!callback||!FCRURL(url))return callback;
    NSUInteger generation=0;NSString *account=DY778AccountScopeCaptureKnownID(&generation);if(!account.length)return callback;
    if(FCRBlockABI(callback,2)){void(^original)(id,id)=[callback copy];return [^(id a,id b){@try{FCRReceived(account,generation,url,@[a?:NSNull.null,b?:NSNull.null]);}@catch(__unused NSException *e){}original(a,b);} copy];}
    if(FCRBlockABI(callback,3)){void(^original)(id,id,id)=[callback copy];return [^(id a,id b,id c){@try{FCRReceived(account,generation,url,@[a?:NSNull.null,b?:NSNull.null,c?:NSNull.null]);}@catch(__unused NSException *e){}original(a,b,c);} copy];}
    return callback;
}
static BOOL FCRInstall(Class cls,NSString *name,const char *args,id block,IMP *old){
    if([FCRInstalled containsObject:name])return YES;SEL sel=NSSelectorFromString(name);Method m=class_getInstanceMethod(cls,sel);if(!m)return NO;
    NSMethodSignature *s=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)];if(s.methodReturnType[0]!='@'||s.numberOfArguments!=strlen(args)+2)return NO;
    for(NSUInteger i=0;args[i];i++)if([s getArgumentTypeAtIndex:i+2][0]!=args[i])return NO;
    IMP replacement=imp_implementationWithBlock(block);BOOL ok=DY778Hook(cls,sel,replacement,old);
    if(ok){[FCRInstalled addObject:name];}else imp_removeBlock(replacement);return ok;
}
void DY778FansRosterInstall(void){
    if(!NSThread.isMainThread)return;if(!FCRInstalled)FCRInstalled=[NSMutableSet new];Class cls=NSClassFromString(@"TTNetworkManagerChromium");
    NSString *name=@"buildJSONHttpTask:params:method:needCommonParams:headerField:requestSerializer:responseSerializer:autoResume:verifyRequest:isCustomizedCookie:callback:callbackWithResponse:dispatch_queue:entrySelector:";
    SEL sel=NSSelectorFromString(name);__block IMP old=NULL;
    FCRInstall(cls,name,"@@@B@##BBB@@@:",^id(id o,id url,id params,id method,BOOL common,id headers,Class ser,Class resp,BOOL resume,BOOL verify,BOOL cookie,id cb,id cbResp,id queue,SEL entry){
        return ((id(*)(id,SEL,id,id,id,BOOL,id,Class,Class,BOOL,BOOL,BOOL,id,id,id,SEL))old)(o,sel,url,params,method,common,headers,ser,resp,resume,verify,cookie,[method isEqual:@"GET"]?FCRWrap(cb,url):cb,[method isEqual:@"GET"]?FCRWrap(cbResp,url):cbResp,queue,entry);
    },&old);
    name=@"buildJSONHttpTask:params:method:needCommonParams:commonParamLevel:headerField:requestSerializer:responseSerializer:autoResume:verifyRequest:isCustomizedCookie:callback:callbackWithResponse:dispatch_queue:entrySelector:";
    SEL levelSel=NSSelectorFromString(name);__block IMP levelOld=NULL;
    FCRInstall(cls,name,"@@@Bi@##BBB@@@:",^id(id o,id url,id params,id method,BOOL common,int level,id headers,Class ser,Class resp,BOOL resume,BOOL verify,BOOL cookie,id cb,id cbResp,id queue,SEL entry){
        return ((id(*)(id,SEL,id,id,id,BOOL,int,id,Class,Class,BOOL,BOOL,BOOL,id,id,id,SEL))levelOld)(o,levelSel,url,params,method,common,level,headers,ser,resp,resume,verify,cookie,[method isEqual:@"GET"]?FCRWrap(cb,url):cb,[method isEqual:@"GET"]?FCRWrap(cbResp,url):cbResp,queue,entry);
    },&levelOld);
}
