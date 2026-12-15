// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778AudienceRankResponse.h"
#import <objc/runtime.h>

@protocol DY778RankPB <NSObject>
+ (id)parseFromData:(NSData *)data error:(NSError **)error;
- (id)ieslive_toJsonWithInt64ToString:(BOOL)convert;
@end

static id RParse(NSString *name,NSData *bytes) {
    if (![bytes isKindOfClass:NSData.class] || !bytes.length || bytes.length>524288) return nil;
    Class<DY778RankPB> cls=NSClassFromString(name);
    Method method=class_getClassMethod(cls,@selector(parseFromData:error:));
    if (!method || method_getNumberOfArguments(method)!=4) return nil;
    char type[32]; method_getReturnType(method,type,sizeof(type));
    if (type[0]!='@') return nil;
    method_getArgumentType(method,2,type,sizeof(type)); if (type[0]!='@') return nil;
    method_getArgumentType(method,3,type,sizeof(type)); if (strncmp(type,"^@",2)) return nil;
    NSError *error=nil;
    id result=[cls parseFromData:bytes error:&error];
    return !error && [result isKindOfClass:cls] ? result : nil;
}

NSDictionary *DY778DecodeAudienceRankResponse(NSData *bytes) {
    @try {
        id wrapper=RParse(@"HTSLivePBResponse",bytes);
        if (![[wrapper valueForKey:@"hasHeader"] boolValue]) return nil;
        id header=[wrapper valueForKey:@"header"];
        if (![header isKindOfClass:NSClassFromString(@"HTSLivePBResponse_Header")] || ![[header valueForKey:@"statusCode"] isEqual:@0]) return nil;
        id rank=RParse(@"RanklistRoomResponse",[wrapper valueForKey:@"body"]);
        if (![[rank valueForKey:@"hasData_p"] boolValue]) return nil;
        id payload=[rank valueForKey:@"data_p"];
        if (![payload isKindOfClass:NSClassFromString(@"RanklistRoomResponse_ResponseData")]) return nil;
        Method method=class_getInstanceMethod(object_getClass(payload),@selector(ieslive_toJsonWithInt64ToString:));
        if (!method || method_getNumberOfArguments(method)!=3) return nil;
        char type[32]; method_getReturnType(method,type,sizeof(type));
        if (type[0]!='@') return nil;
        method_getArgumentType(method,2,type,sizeof(type)); if (!strchr("BcC",type[0])) return nil;
        NSDictionary *data=[(id<DY778RankPB>)payload ieslive_toJsonWithInt64ToString:YES];
        if (![data isKindOfClass:NSDictionary.class]) return nil;
        if (!data[@"ranks"] && [[payload valueForKey:@"ranksArray_Count"] isEqual:@0]) {
            NSMutableDictionary *empty=[data mutableCopy]; empty[@"ranks"]=@[]; data=empty;
        }
        if (![data[@"ranks"] isKindOfClass:NSArray.class]) return nil;
        return @{@"status_code":@0,@"data":data,@"extra":@{@"now":[header valueForKey:@"now"] ?: @0}};
    } @catch (NSException *exception) { return nil; }
}
