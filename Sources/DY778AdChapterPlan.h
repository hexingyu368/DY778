// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

@interface DY778AdChapterRange : NSObject
@property(nonatomic) double start, end;
@property(nonatomic) NSUInteger chapterCount;
@end

FOUNDATION_EXPORT NSArray<DY778AdChapterRange *> *DY778AdChapterBuildRanges(NSArray *chapters, NSArray *adIndices, double duration);
FOUNDATION_EXPORT DY778AdChapterRange *DY778AdChapterRangeAtTime(NSArray<DY778AdChapterRange *> *ranges, double time);
