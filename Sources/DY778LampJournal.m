// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LampJournal.h"
#import "DY778LampModel.h"

static NSInteger LJEditAtURL(NSURL *directory,NSString *account,NSString *anchor,NSString *day,NSInteger type,
                             NSString *token,BOOL undo) {
    if (![DY778LampInteger(account) longLongValue] || ![DY778LampInteger(anchor) longLongValue] || day.length!=10 || (type!=1 && type!=11)) return -1;
    if (!directory || !token.length) return -1;
    NSURL *file=[directory URLByAppendingPathComponent:@"lamp-attempts.json"];
    NSError *error=nil;
    if (![NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:&error]) return -1;
    BOOL exists=[NSFileManager.defaultManager fileExistsAtPath:file.path];
    NSDictionary *attributes=exists ? [NSFileManager.defaultManager attributesOfItemAtPath:file.path error:&error] : nil;
    if (exists && (!attributes || [attributes[NSFileSize] unsignedLongLongValue]>1024*1024)) return -1;
    NSData *data=exists ? [NSData dataWithContentsOfFile:file.path] : nil;
    id raw=data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:&error] : @[];
    if ((exists && !data) || ![raw isKindOfClass:NSArray.class] || [raw count]>4096) return -1;
    NSString *key=[NSString stringWithFormat:@"%@/%@/%@/%ld",account,anchor,day,(long)type];
    NSMutableArray *entries=[NSMutableArray new];
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    BOOL matched=NO;
    for (id item in raw) {
        if (![item isKindOfClass:NSDictionary.class] || ![item[@"key"] isKindOfClass:NSString.class] || ![item[@"day"] isKindOfClass:NSString.class] || ![item[@"at"] isKindOfClass:NSNumber.class]) return -1;
        if ([item[@"key"] isEqual:key]) {
            if (!undo || ![item[@"reservation"] isEqual:token]) return 0;
            matched=YES;
            continue;
        }

        if (undo || [item[@"day"] isEqual:day] || now-[item[@"at"] doubleValue]<8*86400) [entries addObject:item];
    }
    if (undo && !matched) return 0;
    if (!undo) {
        if (entries.count>=4096) return -1;
        [entries addObject:@{@"key":key,@"day":day,@"at":@(now),@"reservation":token}];
    }
    NSData *encoded=[NSJSONSerialization dataWithJSONObject:entries options:0 error:&error];
    return encoded && [encoded writeToURL:file options:NSDataWritingAtomic error:&error] ? 1 : -1;
}
void DY778LampReserve(NSString *account,NSString *anchor,NSString *day,NSInteger type,void (^reply)(NSInteger,dispatch_block_t)) {
    if (!reply) return;
    static dispatch_queue_t queue; static dispatch_once_t once;
    dispatch_once(&once,^{ queue=dispatch_queue_create("com.dy778.lamp.journal",DISPATCH_QUEUE_SERIAL); });
    void (^callback)(NSInteger,dispatch_block_t)=[reply copy];
    NSString *token=NSUUID.UUID.UUIDString;
    dispatch_async(queue,^{
        NSInteger result=-1;
        NSURL *directory=nil;
        @try {
            NSURL *base=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
            directory=[base URLByAppendingPathComponent:@"DY778" isDirectory:YES];
            result=LJEditAtURL(directory,account,anchor,day,type,token,NO);
        } @catch (__unused NSException *e) { }
        dispatch_block_t undo=nil;
        if (result==1) undo=^{
            dispatch_async(queue,^{ LJEditAtURL(directory,account,anchor,day,type,token,YES); });
        };
        dispatch_async(dispatch_get_main_queue(),^{ callback(result,undo); });
    });
}
