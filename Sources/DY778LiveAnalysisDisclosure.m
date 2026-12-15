// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisDisclosure.h"
@interface DY778LAPKDisclosure ()
@property(nonatomic,copy) NSString *scope;
@property(nonatomic,copy) NSSet<NSString *> *keys;
@property(nonatomic,strong) NSMutableSet<NSString *> *expanded;
@end
@implementation DY778LAPKDisclosure
- (instancetype)init { if ((self=[super init])) _expanded=[NSMutableSet new]; return self; }
- (void)updateScope:(NSString *)scope teams:(NSArray<NSDictionary *> *)teams {
    if (![scope isEqual:self.scope]) { [self.expanded removeAllObjects]; self.scope=scope.copy; }
    NSMutableSet *keys=[NSMutableSet new],*duplicates=[NSMutableSet new];
    for (NSDictionary *team in teams) {
        id key=team[@"id"]; if (![key isKindOfClass:NSString.class]) continue;
        if ([keys containsObject:key]) [duplicates addObject:key];
        [keys addObject:key];
    }
    [keys minusSet:duplicates]; self.keys=keys.copy; [self.expanded intersectSet:keys];
}
- (BOOL)isExpanded:(NSString *)key { return key && [self.keys containsObject:key] && [self.expanded containsObject:key]; }
- (BOOL)toggle:(NSString *)key {
    if (!key || ![self.keys containsObject:key]) return NO;
    if ([self.expanded containsObject:key]) [self.expanded removeObject:key]; else [self.expanded addObject:key];
    return YES;
}
- (NSUInteger)rowCount:(NSDictionary *)team {
    if (![self isExpanded:team[@"id"]]) return 0;
    id members=team[@"members"]; return MAX(1,[members isKindOfClass:NSArray.class] ? [members count] : 0);
}
@end
