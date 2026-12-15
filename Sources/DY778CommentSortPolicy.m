// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778CommentSortPolicy.h"
#import <math.h>

BOOL DY778CommentSortModeValid(NSString *mode) {
    return [@[@"default",@"popular",@"newest",@"replies",@"media"] containsObject:mode ?: @""];
}
static double DYCSSCore(id value) {
    if (![value isKindOfClass:NSNumber.class]) return -1;
    double n=[value doubleValue]; return isfinite(n) && n>=0 ? n : -1;
}
@implementation DY778CommentSortOrder
- (NSArray<NSDictionary *> *)arrange:(NSArray<NSDictionary *> *)entries mode:(NSString *)mode reset:(BOOL)reset {
    if (![entries isKindOfClass:NSArray.class] || entries.count>2048 || !DY778CommentSortModeValid(mode)) return entries;
    NSMutableDictionary *byID=[NSMutableDictionary new]; NSMutableArray *input=[NSMutableArray new];
    for (NSDictionary *entry in entries) {
        if (![entry isKindOfClass:NSDictionary.class]) return entries;
        NSString *key=entry[@"key"];
        if (![key isKindOfClass:NSString.class] || !key.length || byID[key]) return entries;
        byID[key]=entry; [input addObject:key];
    }
    NSMutableArray *order=[NSMutableArray new];
    if (!reset) for (NSString *key in self.baseline) if (byID[key]) [order addObject:key];
    NSMutableSet *known=[NSMutableSet setWithArray:order];

    for (NSUInteger i=0;i<input.count;) {
        if ([known containsObject:input[i]]) { i++; continue; }
        NSMutableArray *run=[NSMutableArray new];
        while (i<input.count && ![known containsObject:input[i]]) [run addObject:input[i++]];
        NSUInteger position=i<input.count ? [order indexOfObject:input[i]] : order.count;
        if (position==NSNotFound) position=order.count;
        [order insertObjects:run atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(position,run.count)]];
        [known addObjectsFromArray:run];
    }
    self.baseline=[order copy];
    NSMutableArray *result=[NSMutableArray new]; NSMutableDictionary *rank=[NSMutableDictionary new];
    for (NSString *key in order) { rank[key]=@(result.count); [result addObject:byID[key]]; }
    if ([mode isEqual:@"default"]) return result;
    NSString *field=[@{@"popular":@"likes",@"newest":@"time",@"replies":@"replies",@"media":@"media"} objectForKey:mode];

    for (NSUInteger first=0;first<result.count;) {
        if (![result[first][@"movable"] boolValue]) { first++; continue; }
        NSUInteger end=first+1;
        while (end<result.count && [result[end][@"movable"] boolValue]) end++;
        NSRange run=NSMakeRange(first,end-first);
        NSArray *sorted=[[result subarrayWithRange:run] sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
            double x=DYCSSCore(a[field]),y=DYCSSCore(b[field]);
            if (x!=y) return x>y ? NSOrderedAscending : NSOrderedDescending;
            return [rank[a[@"key"]] compare:rank[b[@"key"]]];
        }];
        [result replaceObjectsInRange:run withObjectsFromArray:sorted]; first=end;
    }
    return result;
}
@end
