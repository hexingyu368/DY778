#import <Foundation/Foundation.h>

@interface DY778LAGiftLedger : NSObject
- (instancetype)initWithRoom:(NSString *)room;
@property(nonatomic,readonly,copy) NSArray<NSDictionary *> *rows;
@property(nonatomic,readonly,strong) NSDate *startedAt, *updated;
@property(nonatomic,readonly) BOOL incomplete;
- (BOOL)consumePayload:(NSData *)payload;
- (void)markGap;

- (NSArray<NSDictionary *> *)roomSenderRows;

- (NSArray<NSDictionary *> *)rowsForAnchor:(NSString *)anchor;

- (NSArray<NSDictionary *> *)giftsForUser:(NSDictionary *)user;
@end
