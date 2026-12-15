// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778ToastQueue.h"
@implementation DY778ToastQueue
- (instancetype)init { if ((self=[super init])) _pending=[NSMutableArray new]; return self; }
- (NSDictionary *)current { return _current; }
- (BOOL)enqueue:(NSDictionary *)ticket {
    if (![ticket isKindOfClass:NSDictionary.class]) return NO;
    if (![[ticket objectForKey:@"key"] isKindOfClass:NSString.class] || ![[ticket objectForKey:@"key"] length]) return NO;
    if ([[_current objectForKey:@"key"] isEqual:[ticket objectForKey:@"key"]]) return NO;
    for (NSDictionary *old in _pending) if ([[old objectForKey:@"key"] isEqual:[ticket objectForKey:@"key"]]) return NO;
    if (_pending.count>=64) return NO;
    [_pending addObject:[ticket copy]]; return YES;
}
- (NSDictionary *)takeNext {
    if (_current || !_pending.count) return nil;
    _current=[[_pending objectAtIndex:0] copy]; [_pending removeObjectAtIndex:0]; return _current;
}
- (BOOL)finish:(NSDictionary *)ticket { if (!ticket || ticket!=_current) return NO; _current=nil; return YES; }
- (void)removeChannel:(NSString *)channel {
    for (NSInteger i=(NSInteger)_pending.count-1;i>=0;i--) if ([[[_pending objectAtIndex:(NSUInteger)i] objectForKey:@"channel"] isEqual:channel]) [_pending removeObjectAtIndex:(NSUInteger)i];
}
- (void)reset { [_pending removeAllObjects]; _current=nil; }
@end
