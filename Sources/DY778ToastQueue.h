// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

@interface DY778ToastQueue : NSObject {
    NSMutableArray *_pending;
    NSDictionary *_current;
}
@property(nonatomic,readonly) NSDictionary *current;
- (BOOL)enqueue:(NSDictionary *)ticket;
- (NSDictionary *)takeNext;
- (BOOL)finish:(NSDictionary *)ticket;
- (void)removeChannel:(NSString *)channel;
- (void)reset;
@end
