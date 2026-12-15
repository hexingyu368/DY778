// 项目许可见 LICENSE，第三方声明见 NOTICE。
#pragma once
#import <Foundation/Foundation.h>

static inline uint32_t DY778CommentScalar(NSString *text,NSUInteger at,NSUInteger *units) {
    if (at>=text.length) { *units=0;return 0; }
    unichar first=[text characterAtIndex:at];*units=1;
    if (first>=0xD800 && first<=0xDBFF && at+1<text.length) {
        unichar second=[text characterAtIndex:at+1];
        if (second>=0xDC00 && second<=0xDFFF) { *units=2;return 0x10000+((first-0xD800)<<10)+(second-0xDC00); }
    }
    return first;
}
static inline NSRange DY778CommentCharacterRange(NSString *text,NSUInteger at) {
    NSRange range=[text rangeOfComposedCharacterSequenceAtIndex:at];

    NSUInteger units=0;uint32_t first=DY778CommentScalar(text,at,&units);
    NSUInteger end=NSMaxRange(range);
    if (first>=0x1F1E6 && first<=0x1F1FF && range.length==units && end<text.length) {
        uint32_t next=DY778CommentScalar(text,end,&units);
        if (next>=0x1F1E6 && next<=0x1F1FF) end+=units;
    }
    while (end<text.length) {
        uint32_t next=DY778CommentScalar(text,end,&units);
        BOOL extension=(next>=0x1F3FB && next<=0x1F3FF) || next==0xFE0E || next==0xFE0F ||
            (next>=0xE0020 && next<=0xE007F);
        if (next==0x200D && end+units<text.length) {
            end=NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex:end+units]);continue;
        }
        if (extension || (end>at && [text characterAtIndex:end-1]==0x200D)) {
            NSRange joined=[text rangeOfComposedCharacterSequenceAtIndex:end];
            if (NSMaxRange(joined)<=end) break;
            end=NSMaxRange(joined);continue;
        }
        break;
    }
    return NSMakeRange(at,end-at);
}
