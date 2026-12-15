// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveToolsPresets.h"

NSUInteger DY778LiveToolsNextIndex(DY778LiveSendMode mode, NSUInteger count, NSUInteger previous, NSUInteger draw) {
    if (!count || count>DY778_LIVE_TOOLS_MAX_PRESETS) return NSNotFound;
    if (count==1) return 0;
    if (mode==DY778LiveSendRandom) {
        if (previous>=count) return draw%count;
        NSUInteger index=draw%(count-1);
        return index>=previous ? index+1 : index;
    }
    if (previous>=count) return 0;
    return mode==DY778LiveSendOrdered ? (previous+1)%count : previous;
}

NSUInteger DY778LiveToolsTextLength(NSString *text) {
    NSUInteger offset = 0, count = 0;
    while (offset < text.length) {
        NSRange range = [text rangeOfComposedCharacterSequenceAtIndex:offset];
        offset = NSMaxRange(range);
        count++;
    }
    return count;
}

NSString *DY778LiveToolsLimitText(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return @"";
    NSUInteger offset = 0, count = 0;
    while (offset < text.length && count < DY778_LIVE_TOOLS_MAX_TEXT) {
        offset = NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex:offset]);
        count++;
    }
    return offset < text.length ? [text substringToIndex:offset] : text;
}

NSString *DY778LiveToolsNormalizeText(id value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    return DY778LiveToolsLimitText([value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
}

NSArray<NSString *> *DY778LiveToolsRestorePresets(id stored, id legacyText, BOOL migrated) {
    NSMutableArray<NSString *> *result = [NSMutableArray array];
    if ([stored isKindOfClass:NSArray.class]) {
        for (id value in stored) {
            NSString *text = DY778LiveToolsNormalizeText(value);
            if (text.length && ![result containsObject:text]) [result addObject:text];
            if (result.count == DY778_LIVE_TOOLS_MAX_PRESETS) break;
        }
    }

    NSString *legacy = migrated ? @"" : DY778LiveToolsNormalizeText(legacyText);
    if (legacy.length && result.count < DY778_LIVE_TOOLS_MAX_PRESETS && ![result containsObject:legacy]) [result addObject:legacy];
    return [NSArray arrayWithArray:result];
}
