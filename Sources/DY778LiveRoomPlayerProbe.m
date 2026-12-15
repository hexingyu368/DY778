// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveRoomPlayerProbe.h"
#import "DY778LiveRoomContext.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>

static BOOL DY778RoomPlayerProbeType(const char *type,char expected) {
    if (!type) return NO;
    while (*type && strchr("rnNoORV",*type)) type++;
    if (expected=='B') return !strcmp(type,"B") || !strcmp(type,"c") || !strcmp(type,"C");
    if (expected=='Q') return !strcmp(type,"Q") || !strcmp(type,"q");
    return expected=='@' ? type[0]=='@' && type[1]!='?' : type[0]==expected && !type[1];
}
static BOOL DY778RoomPlayerProbeCan(id object,NSString *name,char result,const char *arguments) {
    if (!object) return NO;
    @try {
        SEL selector=NSSelectorFromString(name);
        Method method=class_getInstanceMethod(object_getClass(object),selector);
        if (!method) {
            if (![object respondsToSelector:selector]) return NO;
            method=class_getInstanceMethod(object_getClass(object),selector);
        }

        if (method) {
            if (method_getNumberOfArguments(method)!=strlen(arguments)+2) return NO;
            char type[128]={0}; method_getReturnType(method,type,sizeof(type));
            if (!DY778RoomPlayerProbeType(type,result)) return NO;
            for (NSUInteger i=0;i<strlen(arguments);i++) {
                method_getArgumentType(method,(unsigned)i+2,type,sizeof(type));
                if (!DY778RoomPlayerProbeType(type,arguments[i])) return NO;
            }
            return YES;
        }

        NSMethodSignature *signature=[object methodSignatureForSelector:selector];
        if (!signature || signature.numberOfArguments!=strlen(arguments)+2 ||
            !DY778RoomPlayerProbeType(signature.methodReturnType,result)) return NO;
        for (NSUInteger i=0;i<strlen(arguments);i++)
            if (!DY778RoomPlayerProbeType([signature getArgumentTypeAtIndex:i+2],arguments[i])) return NO;
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}
static id DY778RoomPlayerProbeObject(id object,NSString *key) {
    if (!DY778RoomPlayerProbeCan(object,key,'@',"")) return nil;
    @try { return ((id (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(key)); }
    @catch (__unused NSException *e) { return nil; }
}
static BOOL DY778RoomPlayerProbeReadObject(id object,NSString *key,id *value) {
    if (!DY778RoomPlayerProbeCan(object,key,'@',"")) return NO;
    @try { if (value) *value=((id (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(key)); return YES; }
    @catch (__unused NSException *e) { return NO; }
}
static BOOL DY778RoomPlayerProbeReadFlag(id object,NSString *key,BOOL *value) {
    if (!DY778RoomPlayerProbeCan(object,key,'B',"")) return NO;
    @try { if (value) *value=((BOOL (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(key)); return YES; }
    @catch (__unused NSException *e) { return NO; }
}
static BOOL DY778RoomPlayerProbeReadState(id player,unsigned long long *state) {
    if (!DY778RoomPlayerProbeCan(player,@"playbackState",'Q',"")) return NO;
    @try { if (state) *state=((unsigned long long (*)(id,SEL))objc_msgSend)(player,NSSelectorFromString(@"playbackState")); return YES; }
    @catch (__unused NSException *e) { return NO; }
}
static id DY778RoomPlayerProbeGuard(id owner) {
    id guarder=DY778RoomPlayerProbeObject(owner,@"streamGuarder");
    if (!guarder) {
        id context=DY778RoomPlayerProbeObject(owner,@"containerContext") ?:
            DY778RoomPlayerProbeObject(DY778RoomPlayerProbeObject(owner,@"exitProcess"),@"containerContext");
        id container=DY778RoomPlayerProbeObject(context,@"containerVC");
        if (container && container!=owner) return nil;
        guarder=DY778RoomPlayerProbeObject(context,@"streamGuarder");
    }
    return guarder;
}
static id DY778RoomPlayerProbeStream(id owner) {
    return DY778RoomPlayerProbeObject(DY778RoomPlayerProbeGuard(owner),@"streamPlayer");
}
static NSString *DY778RoomPlayerProbeData(id stream) {
    id data=DY778RoomPlayerProbeObject(stream,@"streamData");
    return [data isKindOfClass:NSString.class] && [data length]>0 && [data length]<=4*1024*1024 ? data : nil;
}
static NSString *DY778RoomPlayerProbePlayerRoom(id player) {
    return DY778LiveContextRoomID(DY778RoomPlayerProbeObject(DY778RoomPlayerProbeObject(player,@"config"),@"roomID"));
}
@interface DY778LiveRoomPlayerProbe ()
@property(nonatomic,weak) id guard,stream,player;
@property(nonatomic,copy) NSString *roomID,*streamData;
@property(nonatomic) BOOL emptyPreload;
- (BOOL)emptyPreloadStillStopped;
@end
@implementation DY778LiveRoomPlayerProbe
+ (instancetype)captureFromOwner:(id)owner room:(NSString *)room {
    if (!NSThread.isMainThread || !room.length || ![room isEqual:DY778LiveContextRoomID(owner)]) return nil;
    id stream=DY778RoomPlayerProbeStream(owner);
    id model=DY778RoomPlayerProbeObject(stream,@"roomModel"),player=DY778RoomPlayerProbeObject(stream,@"player");
    unsigned long long state=0;
    if (!stream || !player || ![room isEqual:DY778LiveContextRoomID(model)] || !DY778RoomPlayerProbeReadState(player,&state)) return nil;
    NSString *playerRoom=DY778RoomPlayerProbePlayerRoom(player);
    if (playerRoom.length && ![room isEqual:playerRoom]) return nil;
    DY778LiveRoomPlayerProbe *probe=[self new]; probe.guard=DY778RoomPlayerProbeGuard(owner); probe.stream=stream; probe.player=player;
    probe.roomID=room; probe.streamData=DY778RoomPlayerProbeData(stream);
    return probe;
}
+ (instancetype)captureForRetirementFromOwner:(id)owner room:(NSString *)room {
    DY778LiveRoomPlayerProbe *probe=[self captureFromOwner:owner room:room]; if (probe) return probe;
    if (!NSThread.isMainThread || !room.length || ![room isEqual:DY778LiveContextRoomID(owner)]) return nil;
    id guard=DY778RoomPlayerProbeGuard(owner),stream=nil,player=nil,model=nil;

    if (!DY778RoomPlayerProbeReadObject(guard,@"streamPlayer",&stream)) return nil;
    if (stream && (!DY778RoomPlayerProbeReadObject(stream,@"player",&player) || player ||
        !DY778RoomPlayerProbeReadObject(stream,@"roomModel",&model))) return nil;
    NSString *streamRoom=DY778LiveContextRoomID(model);
    if (streamRoom.length && ![room isEqual:streamRoom]) return nil;
    probe=[self new]; probe.guard=guard; probe.stream=stream; probe.roomID=room; probe.emptyPreload=YES;
    return probe;
}
- (BOOL)matchesOwner:(id)owner room:(NSString *)room {
    if (!NSThread.isMainThread || ![room isEqual:self.roomID] || ![room isEqual:DY778LiveContextRoomID(owner)]) return NO;
    if (DY778RoomPlayerProbeGuard(owner)!=self.guard) return NO;
    if (self.emptyPreload) return [self emptyPreloadStillStopped];
    id stream=DY778RoomPlayerProbeStream(owner),player=DY778RoomPlayerProbeObject(stream,@"player");
    NSString *playerRoom=DY778RoomPlayerProbePlayerRoom(player);
    unsigned long long state=0;
    return stream && stream==self.stream && player && player==self.player &&
        [room isEqual:DY778LiveContextRoomID(DY778RoomPlayerProbeObject(stream,@"roomModel"))] &&
        (!playerRoom.length || [room isEqual:playerRoom]) && DY778RoomPlayerProbeReadState(player,&state) &&
        (!self.streamData.length || [self.streamData isEqual:DY778RoomPlayerProbeData(stream)]);
}
- (BOOL)emptyPreloadStillStopped {
    id guard=self.guard,stream=nil,player=nil,model=nil;
    if (!guard) return YES;
    if (!DY778RoomPlayerProbeReadObject(guard,@"streamPlayer",&stream) || stream!=self.stream) return NO;
    if (!stream) return YES;
    if (!DY778RoomPlayerProbeReadObject(stream,@"player",&player) || player || !DY778RoomPlayerProbeReadObject(stream,@"roomModel",&model)) return NO;
    NSString *room=DY778LiveContextRoomID(model);
    return !room.length || [room isEqual:self.roomID];
}
- (BOOL)stopped {
    if (!NSThread.isMainThread) return NO;
    if (self.emptyPreload) return [self emptyPreloadStillStopped];
    id stream=self.stream,player=self.player,guard=self.guard,current=nil;
    if (guard && !DY778RoomPlayerProbeReadObject(guard,@"streamPlayer",&current)) return NO;
    if (current && current!=stream) return NO;
    id replacement=DY778RoomPlayerProbeObject(stream,@"player");
    NSString *streamRoom=DY778LiveContextRoomID(DY778RoomPlayerProbeObject(stream,@"roomModel"));
    if ((replacement && replacement!=player) || (streamRoom.length && ![self.roomID isEqual:streamRoom])) return NO;
    if (!player) return YES;
    NSString *playerRoom=DY778RoomPlayerProbePlayerRoom(player);
    if (playerRoom.length && ![self.roomID isEqual:playerRoom]) return NO;
    unsigned long long state=0;

    return DY778RoomPlayerProbeReadState(player,&state) && state!=2;
}
- (NSNumber *)rendered {
    if (!NSThread.isMainThread) return nil;
    BOOL rendered=NO;
    return DY778RoomPlayerProbeReadFlag(self.player,@"queryPlayerVideoFrameDidRender",&rendered) ? @(rendered) : nil;
}
@end
