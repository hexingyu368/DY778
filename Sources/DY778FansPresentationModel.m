// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansPresentationModel.h"
#include <math.h>
#include <string.h>
static NSString *FText(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static NSInteger FLevel(id value) {
    if (![value isKindOfClass:NSNumber.class]) return -1;
    const char *type=[value objCType];
    if (!type || !strcmp(type,"c") || !strcmp(type,"C") || !strcmp(type,"B")) return -1;
    double number=[value doubleValue];
    return isfinite(number) && number>=0 && number<=10000 && trunc(number)==number ? (NSInteger)number : -1;
}
NSString *DY778FansRelationIdentity(NSDictionary *row) {
    NSString *identity=FText(row[@"id"]); if (identity.length) return identity;
    NSDictionary *entry=[row[@"entry"] isKindOfClass:NSDictionary.class] ? row[@"entry"] : @{};
    return FText(entry[@"id"]);
}
NSArray<NSDictionary *> *DY778FansVisibleRelations(NSArray *rows) {
    NSMutableArray *visible=[NSMutableArray new]; NSMutableSet *seen=[NSMutableSet new];
    for (id value in rows) {
        if (![value isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *row=value;
        if (![row[@"clubState"] isEqual:@"joined"] && ![row[@"memberState"] isEqual:@"member"]) continue;
        NSString *identity=DY778FansRelationIdentity(row);
        if (!identity.length || [seen containsObject:identity]) continue;
        [seen addObject:identity]; [visible addObject:row];
    }
    [visible sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSInteger left=[a[@"clubState"] isEqual:@"joined"] ? FLevel(a[@"clubLevel"]) : -2;
        NSInteger right=[b[@"clubState"] isEqual:@"joined"] ? FLevel(b[@"clubLevel"]) : -2;
        if (left!=right) return left>right ? NSOrderedAscending : NSOrderedDescending;
        return [DY778FansRelationIdentity(a) compare:DY778FansRelationIdentity(b) options:NSLiteralSearch];
    }];
    return [visible copy];
}
NSArray<NSDictionary *> *DY778FansFilterLibrary(NSArray *entries, NSString *query) {
    NSString *term=[FText(query) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray *result=[NSMutableArray new];
    for (id value in entries) {
        if (![value isKindOfClass:NSDictionary.class]) continue;
        if (!term.length) { [result addObject:value]; continue; }
        for (NSString *key in @[@"name",@"handle",@"uid",@"secUID"]) {
            if ([FText(value[key]) rangeOfString:term options:NSCaseInsensitiveSearch|NSDiacriticInsensitiveSearch].location!=NSNotFound) {
                [result addObject:value]; break;
            }
        }
    }
    return [result copy];
}
NSString *DY778FansRelationBadgeText(NSDictionary *row) {
    if ([row[@"clubState"] isEqual:@"not_joined"]) return @"未加入粉丝团";
    if (![row[@"clubState"] isEqual:@"joined"]) return @"灯牌状态待确认";
    NSInteger level=FLevel(row[@"clubLevel"]);
    NSString *badge=[FText(row[@"clubName"]) length] ? row[@"clubName"] : @"粉丝灯牌";
    NSString *light=[row[@"light"] isEqual:@"lit"] ? @"已点亮" : [row[@"light"] isEqual:@"unlit"] ? @"已熄灭" : @"亮灭待确认";
    return level>=0 ? [NSString stringWithFormat:@"%@ Lv.%ld · %@",badge,(long)level,light] : [NSString stringWithFormat:@"%@ · 已加入 · %@",badge,light];
}
NSString *DY778FansRelationMemberText(NSDictionary *row) {
    if ([row[@"memberState"] isEqual:@"not_member"]) return @"未加入专属会员";
    if (![row[@"memberState"] isEqual:@"member"]) return @"会员状态待确认";
    NSInteger level=FLevel(row[@"memberLevel"]);
    return level>=0 ? [NSString stringWithFormat:@"专属会员 Lv.%ld",(long)level] : @"已加入专属会员 · 等级待确认";
}

NSArray<NSDictionary *> *DY778FansBatchInputsWithMode(NSString *text, NSInteger mode, NSError **error) {
    NSMutableArray *items=[NSMutableArray new];
    if (![text isKindOfClass:NSString.class] || text.length>262144) {
        if (error) *error=[NSError errorWithDomain:@"DY778FansBatch" code:400 userInfo:@{NSLocalizedDescriptionKey:@"粘贴内容过长，请分批添加。"}]; return nil;
    }
    for (NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *input=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!input.length) continue;
        BOOL link=[input rangeOfString:@"https://" options:NSCaseInsensitiveSearch].location!=NSNotFound || [input rangeOfString:@"http://" options:NSCaseInsensitiveSearch].location!=NSNotFound;
        NSInteger resolvedMode=link ? 2 : mode==1 ? 1 : 0;
        if (!link) {
            NSRange prefix=[input rangeOfString:@"(?i)^(?:uid|udid)[:：]\\s*" options:NSRegularExpressionSearch];
            if (prefix.location==0 && prefix.length) { resolvedMode=1; input=[input substringFromIndex:prefix.length]; }
        }
        NSString *keyInput=resolvedMode==0 ? input.lowercaseString : input;
        if (resolvedMode==0 && [keyInput hasPrefix:@"@"]) keyInput=[keyInput substringFromIndex:1];
        [items addObject:@{@"input":input,@"mode":@(resolvedMode),@"key":[NSString stringWithFormat:@"%ld:%@",(long)resolvedMode,keyInput]}];
        if (items.count>300) break;
    }
    if (!items.count || items.count>300) {
        if (error) *error=[NSError errorWithDomain:@"DY778FansBatch" code:400 userInfo:@{NSLocalizedDescriptionKey:items.count ? @"每批最多添加 300 行，请分批粘贴。" : @"请输入抖音号或主页链接，一行一个。"}];
        return nil;
    }
    return [items copy];
}
BOOL DY778FansEntryDuplicate(NSArray *entries, NSDictionary *candidate) {
    for (id item in entries) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        for (NSString *key in @[@"id",@"uid",@"secUID",@"handle"]) {
            NSString *left=FText(item[key]), *right=FText(candidate[key]);
            if (!left.length || !right.length) continue;
            if ([key isEqual:@"handle"]) { if ([left caseInsensitiveCompare:right]==NSOrderedSame) return YES; }
            else if ([left isEqual:right]) return YES;
        }
    }
    return NO;
}

NSArray<NSDictionary *> *DY778FansLibrarySelection(NSArray *entries) {
    NSMutableArray *result=[NSMutableArray new];
    for (id entry in entries) if ([entry isKindOfClass:NSDictionary.class] && FText(entry[@"id"]).length)
        [result addObject:@{@"id":entry[@"id"],@"enabled":@([entry[@"enabled"] boolValue])}];
    return [result copy];
}

NSArray<NSDictionary *> *DY778FansBatchInputs(NSString *text, NSError **error) {
    return DY778FansBatchInputsWithMode(text,0,error);
}
