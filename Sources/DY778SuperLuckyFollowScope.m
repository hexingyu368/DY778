// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778SuperLuckyFollowScope.h"
#include <ctype.h>
#include <math.h>
static NSString *const DY778SLTaskContextKey=@"DY778.superLucky.taskContext";
NSDictionary *DY778SLTaskContext(void) {
    return [NSThread.currentThread.threadDictionary objectForKey:DY778SLTaskContextKey];
}
id DY778SLPushTaskContext(NSDictionary *context) {
    id previous=DY778SLTaskContext();
#if !__has_feature(objc_arc)
    previous=[[previous retain] autorelease];
#endif
    NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
    if (context) [thread setObject:context forKey:DY778SLTaskContextKey];
    else [thread removeObjectForKey:DY778SLTaskContextKey];
    return previous;
}
void DY778SLRestoreTaskContext(id previous) { DY778SLPushTaskContext(previous); }
