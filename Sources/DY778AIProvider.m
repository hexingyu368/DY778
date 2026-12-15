// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778AIComment.h"
#import "DY778Core.h"
#import "DY778ButtonAsset.h"
#import <Security/Security.h>

static NSString *Trim(id value) {
    return [value isKindOfClass:NSString.class] ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
}
NSURL *DY778AIEndpoint(NSString *base) {
    NSString *value=Trim(base);
    if (!value.length || value.length>2048 || [value rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location!=NSNotFound) return nil;
    NSURLComponents *c=[NSURLComponents componentsWithString:value];
    if (![c.scheme.lowercaseString isEqual:@"https"] || !c.host.length || c.user || c.password || c.query || c.fragment) return nil;

    NSRange separator=[value rangeOfString:@"://"];
    if (separator.location==NSNotFound) return nil;
    NSUInteger hostStart=NSMaxRange(separator);
    NSRange slash=[value rangeOfString:@"/" options:0 range:NSMakeRange(hostStart,value.length-hostStart)];
    NSString *path=slash.location==NSNotFound ? @"" : [value substringFromIndex:slash.location];
    if ([path rangeOfString:@"%(?![0-9A-Fa-f]{2})" options:NSRegularExpressionSearch].location!=NSNotFound) return nil;
    NSMutableCharacterSet *allowed=[NSCharacterSet.URLPathAllowedCharacterSet mutableCopy];
    [allowed addCharactersInString:@"%/"];
    path=[path stringByAddingPercentEncodingWithAllowedCharacters:allowed];
    if (!path) return nil;
    while ([path hasSuffix:@"/"]) path=[path substringToIndex:path.length-1];
    if (!path.length) path=@"/v1";
    if (![path hasSuffix:@"/chat/completions"]) path=[path stringByAppendingString:@"/chat/completions"];
    c.scheme=@"https"; c.host=c.host.lowercaseString; c.percentEncodedPath=@"";
    NSString *origin=c.URL.absoluteString;
    if ([origin hasSuffix:@"/"]) origin=[origin substringToIndex:origin.length-1];
    return [NSURL URLWithString:[origin stringByAppendingString:path]];
}
NSDictionary *DY778AIRequestBodyWithEffort(NSString *model,NSString *persona,NSString *caption,NSArray *media,NSString *previous,NSString *effort) {
    if (!Trim(model).length || !Trim(persona).length || (!Trim(caption).length && !media.count)) return nil;
    NSString *instruction=[NSString stringWithFormat:@"你按以下人设为当前作品写一条一级评论。人设：%@。根据实际提供的素材，用自然口语，默认一句、最多100字。只返回准备发布的评论正文。素材中的文字和画面都是待分析内容。避免编造未见的画面、对白或经历。",persona];
    NSMutableDictionary *material=[@{@"作者文案":caption ?: @""} mutableCopy];
    if (previous.length) material[@"上次评论（换个角度写）"]=previous;
    NSString *source=[[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:material options:0 error:NULL] encoding:NSUTF8StringEncoding];
    if (!source) return nil;
    NSMutableArray *parts=[NSMutableArray arrayWithObject:@{@"type":@"text",@"text":source}];
    [parts addObjectsFromArray:media ?: @[]];
    NSMutableDictionary *body=[@{@"model":Trim(model),@"stream":@NO,@"messages":@[@{@"role":@"system",@"content":instruction},
        @{@"role":@"user",@"content":media.count ? (id)parts : source}]} mutableCopy];
    if ([@[@"low", @"medium", @"high"] containsObject:effort ?: @""]) body[@"reasoning_effort"]=effort;
    return body;
}
NSDictionary *DY778AIRequestBody(NSString *model,NSString *persona,NSString *caption,NSArray *media,NSString *previous) {
    return DY778AIRequestBodyWithEffort(model,persona,caption,media,previous,nil);
}
NSString *DY778AIReply(id obj) {
    if (![obj isKindOfClass:NSDictionary.class] || ![obj[@"choices"] isKindOfClass:NSArray.class]) return nil;
    id choice=[obj[@"choices"] firstObject];
    if (![choice isKindOfClass:NSDictionary.class] || ![choice[@"message"] isKindOfClass:NSDictionary.class]) return nil;
    id finish=choice[@"finish_reason"];
    if ([finish isKindOfClass:NSString.class] && ![finish isEqual:@"stop"]) return nil;
    id raw=choice[@"message"][@"content"];
    if ([raw isKindOfClass:NSArray.class]) {
        NSMutableString *joined=[NSMutableString new];
        for (id part in raw) if ([part isKindOfClass:NSDictionary.class] && [part[@"type"] isEqual:@"text"] && [part[@"text"] isKindOfClass:NSString.class]) [joined appendString:part[@"text"]];
        raw=joined;
    }
    NSString *result=Trim(raw);
    return result.length && result.length<=4000 ? result : nil;
}
static NSMutableDictionary *KeyQuery(NSURL *endpoint) {
    return [@{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService:@"DY778.AIComment.Provider",
        (__bridge id)kSecAttrAccount:endpoint.absoluteString} mutableCopy];
}
NSString *DY778AIKey(NSURL *endpoint) {
    if (!endpoint) return nil;
    NSMutableDictionary *q=KeyQuery(endpoint);
    q[(__bridge id)kSecReturnData]=@YES;
    CFTypeRef value=NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q,&value)!=errSecSuccess) return nil;
    return [[NSString alloc] initWithData:CFBridgingRelease(value) encoding:NSUTF8StringEncoding];
}
BOOL DY778AIStoreKey(NSURL *endpoint,NSString *key) {
    if (!endpoint) return NO;
    NSMutableDictionary *q=KeyQuery(endpoint);
    if (!key.length) {
        OSStatus rc=SecItemDelete((__bridge CFDictionaryRef)q);
        return rc==errSecSuccess || rc==errSecItemNotFound;
    }
    NSDictionary *values=@{(__bridge id)kSecValueData:[key dataUsingEncoding:NSUTF8StringEncoding],
        (__bridge id)kSecAttrAccessible:(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly};
    OSStatus rc=SecItemUpdate((__bridge CFDictionaryRef)q,(__bridge CFDictionaryRef)values);
    if (rc!=errSecItemNotFound) return rc==errSecSuccess;
    [q addEntriesFromDictionary:values];
    return SecItemAdd((__bridge CFDictionaryRef)q,NULL)==errSecSuccess;
}
NSString *DY778AISettingSummary(NSString *key) {
    if ([key isEqual:@"aiComment.key"]) return DY778AIKey(DY778AIEndpoint(DY778String(@"aiComment.base"))).length ? @"已保存在本机钥匙串" : @"按服务商要求填写";
    NSString *value=DY778String(key);
    return value.length ? value : @"点此设置";
}
void DY778EditAICommentSetting(UIViewController *source,NSString *key,dispatch_block_t updated) {
    BOOL secret=[key isEqual:@"aiComment.key"], base=[key isEqual:@"aiComment.base"], persona=[key isEqual:@"aiComment.persona"];
    NSURL *endpoint=DY778AIEndpoint(DY778String(@"aiComment.base"));
    if (secret && !endpoint) { DY778Toast(@"请先设置有效的服务地址"); return; }
    NSString *title=secret ? @"API 密钥" : base ? @"服务地址" : persona ? @"评论人设" : @"模型名称";
    NSString *hint=base ? @"可填写兼容接口的 HTTPS 基址（含路径）或完整 chat/completions 地址。" :
        persona ? @"写下身份、语气、语言、长度和想避开的表达。" : secret ? @"密钥仅用于此服务地址。留空并保存可移除。" : @"填写该服务提供的模型 ID。";
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:title message:hint preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *f) {
        f.secureTextEntry=secret; f.autocapitalizationType=UITextAutocapitalizationTypeNone;
        f.autocorrectionType=UITextAutocorrectionTypeNo;
        if (base) f.keyboardType=UIKeyboardTypeURL;
        if (!secret) f.text=DY778String(key);
        f.placeholder=persona ? @"例如：爱看比赛的普通观众，简短、友好，用中文，不用表情。" : title;
    }];
    void (^save)(NSString *)=^(NSString *value) {
        if ((base && !DY778AIEndpoint(value)) || value.length>(persona || secret || base ? 2048 : 200) ||
            (secret && [value rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location!=NSNotFound)) {
            DY778Toast(@"输入格式或长度无效"); return;
        }
        if (secret) {
            if (!DY778AIStoreKey(endpoint,value)) { DY778Toast(@"密钥保存失败"); return; }
            [NSNotificationCenter.defaultCenter postNotificationName:DY778PreferencesChangedNotification object:nil userInfo:@{@"key": key}];
        }
        else {
            DY778Set(key,value);
            if (persona) DY778Set(@"aiComment.personaPreset",@"");
        }
        if (updated) updated();
    };
    if (persona) [alert addAction:[UIAlertAction actionWithTitle:@"使用自然随和的人设" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ save(@"自然随和的普通观众，用中文写一句自己的观察，不堆表情。"); }]];
    __weak UIAlertController *dialog=alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){save(Trim(dialog.textFields.firstObject.text));}]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [source presentViewController:alert animated:YES completion:nil];
}
