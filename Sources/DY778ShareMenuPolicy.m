// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778ShareMenuPolicy.h"
static id DY778ShareMenuRead(id object,NSString *key) {
    @try { return [object isKindOfClass:NSDictionary.class] ? object[key] : [object valueForKey:key]; }
    @catch (__unused NSException *exception) { return nil; }
}
static NSString *DY778ShareMenuText(id value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    return [[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
}
static NSString *DY778ShareMenuLocalized(NSString *title) {
    id manager=DY778ShareMenuRead(NSClassFromString(@"ALPLocalizationsManager"),@"sharedInstance");
    SEL selector=NSSelectorFromString(@"translatedStringForString:");
    NSMethodSignature *signature=[manager methodSignatureForSelector:selector];
    if (!signature || signature.numberOfArguments!=3 || signature.methodReturnType[0]!='@' || [signature getArgumentTypeAtIndex:2][0]!='@') return title;
    @try {
        NSInvocation *call=[NSInvocation invocationWithMethodSignature:signature]; call.target=manager; call.selector=selector;
        id argument=title; [call setArgument:&argument atIndex:2]; [call invoke];
        __unsafe_unretained id result=nil; [call getReturnValue:&result];
        NSString *text=DY778ShareMenuText(result); return text.length ? text : title;
    } @catch (__unused NSException *exception) { return title; }
}
static NSArray *DY778ShareMenuNames(id model) {
    NSMutableArray *names=[NSMutableArray new]; id function=DY778ShareMenuRead(model,@"function");
    NSString *type=DY778ShareMenuText(DY778ShareMenuRead(function,@"shareType"));
    if (!type.length) type=DY778ShareMenuText(DY778ShareMenuRead(model,@"shareType"));
    Class duet=NSClassFromString(@"AWEDuetShareChannel"),report=NSClassFromString(@"AWEReportShareChannel");
    if ([type isEqual:@"duet"] || (duet && [function isKindOfClass:duet])) [names addObject:@"合拍"];
    if (report && [function isKindOfClass:report]) [names addObject:@"举报"];
    for (id value in @[DY778ShareMenuRead(model,@"title") ?: @"",DY778ShareMenuRead(function,@"title") ?: @"",DY778ShareMenuRead(function,@"shareTitle") ?: @""]) {
        NSString *raw=DY778ShareMenuText(value); if (!raw.length) continue;
        NSString *localized=DY778ShareMenuLocalized(raw);
        if (![names containsObject:raw]) [names addObject:raw];
        if (localized.length && ![names containsObject:localized]) [names addObject:localized];
    }
    return names;
}
static BOOL DY778ShareMenuHidden(id model,NSSet *hidden) {
    for (NSString *name in DY778ShareMenuNames(model)) for (NSString *rule in hidden)
        if ([name containsString:rule]) return YES;
    return NO;
}
static BOOL DY778ShareMenuBounded(NSArray *rows) {
    if (![rows isKindOfClass:NSArray.class] || rows.count>16) return NO;
    NSUInteger total=0;
    for (id row in rows) if ([row isKindOfClass:NSArray.class]) { total+=[row count]; if (total>512) return NO; }
    return YES;
}
NSArray *DY778ShareFilterMenuRows(NSArray *rows,NSArray<NSString *> *hiddenTitles,BOOL parserEnabled) {
    if (!DY778ShareMenuBounded(rows) || hiddenTitles.count>128) return rows;
    NSMutableSet *titles=[NSMutableSet new];
    for (id raw in hiddenTitles) { NSString *title=DY778ShareMenuText(raw); if (title.length) [titles addObject:title]; }
    NSMutableArray *filtered=[NSMutableArray new];
    for (id row in rows) {
        if (![row isKindOfClass:NSArray.class]) { [filtered addObject:row]; continue; }
        NSMutableArray *items=[NSMutableArray new];
        for (id item in row) if (!titles.count || !DY778ShareMenuHidden(item,titles)) [items addObject:item];
        if (items.count) [filtered addObject:[items copy]];
    }
    return parserEnabled && !filtered.count ? @[@[]] : [filtered copy];
}

static NSUInteger DY778ShareMenuRank(id model,NSArray *order,id parser) {
    if (model==parser) { NSUInteger rank=[order indexOfObject:@"解析作品"]; return rank; }
    NSArray *names=DY778ShareMenuNames(model);
    for (NSUInteger i=0;i<order.count;i++) {
        NSString *title=DY778ShareMenuText(order[i]);
        if (title.length) for (NSString *name in names) if ([name containsString:title]) return i;
    }
    return NSNotFound;
}
NSArray *DY778ShareArrangeMenuRows(NSArray *rows,NSArray<NSString *> *order,id parserItem) {
    if (!DY778ShareMenuBounded(rows) || order.count>128) return rows;
    NSMutableArray *items=[NSMutableArray new],*sizes=[NSMutableArray new];
    for (id row in rows) if ([row isKindOfClass:NSArray.class]) {
        NSMutableArray *clean=[NSMutableArray new];
        for (id item in row) if (item!=parserItem) [clean addObject:item];
        if (clean.count) { [items addObjectsFromArray:clean]; [sizes addObject:@(clean.count)]; }
    }
    if (parserItem) {
        [items addObject:parserItem];
        if (sizes.count) sizes[sizes.count-1]=@([sizes.lastObject unsignedIntegerValue]+1);
        else [sizes addObject:@1];
    }
    if (order.count) {

        NSMutableArray *ranked=[NSMutableArray new];
        for (NSUInteger i=0;i<items.count;i++) [ranked addObject:@{@"item":items[i],@"rank":@(DY778ShareMenuRank(items[i],order,parserItem)),@"position":@(i)}];
        [ranked sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
            NSComparisonResult rank=[a[@"rank"] compare:b[@"rank"]];
            return rank==NSOrderedSame ? [a[@"position"] compare:b[@"position"]] : rank;
        }];
        [items removeAllObjects]; for (NSDictionary *entry in ranked) [items addObject:entry[@"item"]];
    }
    NSMutableArray *result=[NSMutableArray new]; NSUInteger offset=0;
    for (NSNumber *size in sizes) { NSUInteger count=size.unsignedIntegerValue; [result addObject:[items subarrayWithRange:NSMakeRange(offset,count)]]; offset+=count; }
    return [result copy];
}

BOOL DY778ShareSameItems(NSArray *left,NSArray *right) {
    if (![left isKindOfClass:NSArray.class] || ![right isKindOfClass:NSArray.class] || left.count!=right.count) return NO;
    for (NSUInteger i=0;i<left.count;i++) if (left[i]!=right[i]) return NO;
    return YES;
}
BOOL DY778ShareSameRows(NSArray *left,NSArray *right) {
    if (![left isKindOfClass:NSArray.class] || ![right isKindOfClass:NSArray.class] || left.count!=right.count) return NO;
    for (NSUInteger i=0;i<left.count;i++) if (!DY778ShareSameItems(left[i],right[i])) return NO;
    return YES;
}
NSArray *DY778ShareBaseMenuRows(NSArray *incoming,NSArray *previous,NSArray *original,id parserItem) {
    NSArray *source=[incoming isKindOfClass:NSArray.class] ? incoming : @[];
    if ([original isKindOfClass:NSArray.class] && [previous isKindOfClass:NSArray.class] && DY778ShareSameRows(source,previous)) source=original;
    NSMutableArray *rows=[NSMutableArray new];
    for (id row in source) {
        if (![row isKindOfClass:NSArray.class]) continue;
        NSMutableArray *clean=[NSMutableArray new];
        for (id item in row) if (item!=parserItem) [clean addObject:item];
        [rows addObject:[clean copy]];
    }
    return [rows copy];
}
NSArray *DY778ShareLegacyMenuRows(NSArray *rows,NSArray<NSString *> *hidden,NSArray<NSString *> *order,id parserItem) {
    NSArray *first=rows.count && [rows[0] isKindOfClass:NSArray.class] ? rows[0] : @[];
    NSArray *second=rows.count>1 && [rows[1] isKindOfClass:NSArray.class] ? rows[1] : @[];

    NSUInteger parserRow=second.count || !first.count ? 1 : 0;
    NSMutableArray *result=[NSMutableArray new];
    for (NSUInteger i=0;i<2;i++) {
        NSArray *filtered=DY778ShareFilterMenuRows(@[i ? second : first],hidden,NO);
        NSArray *arranged=DY778ShareArrangeMenuRows(filtered,order,i==parserRow ? parserItem : nil);
        [result addObject:arranged.firstObject ?: @[]];
    }
    return result;
}
