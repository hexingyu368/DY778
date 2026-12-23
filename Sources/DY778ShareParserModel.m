// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778ShareParserModel.h"
#import "DY778ShareCityCodes.h"
#import <math.h>

static NSDictionary *DY778ShareModelUnwrap(id json) {
    id current=json;
    for (NSUInteger depth=0;depth<6;depth++) {
        if ([current isKindOfClass:NSArray.class]) current=[current firstObject];
        if (![current isKindOfClass:NSDictionary.class]) return nil;
        id nested=nil;
        for (NSString *key in @[@"data",@"result",@"aweme_detail",@"video_info",@"item"]) {
            id candidate=[(NSDictionary *)current objectForKey:key];
            if ([candidate isKindOfClass:NSDictionary.class] || [candidate isKindOfClass:NSArray.class]) { nested=candidate; break; }
        }
        if (!nested) return current;
        current=nested;
    }
    return [current isKindOfClass:NSDictionary.class] ? current : nil;
}

static id DY778ShareModelValue(id object, NSString *path) {
    if (!object || ![path isKindOfClass:NSString.class]) return nil;
    @try {
        id value=object;
        for (NSString *component in [path componentsSeparatedByString:@"."]) {
            if ([value isKindOfClass:NSDictionary.class]) value=[(NSDictionary *)value objectForKey:component];
            else if ([value isKindOfClass:NSArray.class]) {
                NSUInteger index=component.integerValue;
                if (!component.length || index >= [(NSArray *)value count]) return nil;
                value=[(NSArray *)value objectAtIndex:index];
            } else if ([value respondsToSelector:@selector(valueForKey:)]) value=[value valueForKey:component];
            else return nil;
            if (!value || value==NSNull.null) return nil;
        }
        return value;
    } @catch (NSException *exception) { (void)exception; return nil; }
}

static id DY778ShareModelPick(id object, NSArray<NSString *> *paths) {
    for (NSString *path in paths) {
        id value=DY778ShareModelValue(object,path);
        if (!value || value==NSNull.null) continue;
        if ([value isKindOfClass:NSString.class] && ![value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) continue;
        if (([value isKindOfClass:NSDictionary.class] || [value isKindOfClass:NSArray.class]) && ![value count]) continue;
        return value;
    }
    return nil;
}

static NSString *DY778ShareModelText(id value) {
    if ([value isKindOfClass:NSString.class]) return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return @"";
}

static NSString *DY778ShareModelURL(id value) {
    if ([value isKindOfClass:NSString.class]) {
        NSString *text=DY778ShareModelText(value); NSURL *url=[NSURL URLWithString:text];
        return [@[@"http",@"https"] containsObject:url.scheme.lowercaseString] && url.host.length ? text : @"";
    }
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) { NSString *url=DY778ShareModelURL(item); if (url.length) return url; }
        return @"";
    }
    if ([value isKindOfClass:NSDictionary.class])
        return DY778ShareModelURL(DY778ShareModelPick(value,@[@"url_list.0",@"url_list",@"urlList.0",@"urlList",@"url",@"uri"]));
    return @"";
}

static NSString *DY778ShareModelFirstURL(id object, NSArray<NSString *> *paths) {
    for (NSString *path in paths) {
        NSString *url=DY778ShareModelURL(DY778ShareModelValue(object,path));
        if (url.length) return url;
    }
    return @"";
}

BOOL DY778ShareParserIsDailyWork(id aweme) {
    for (NSString *key in @[@"isStory",@"is25Story",@"isStoryAlbum",@"isStoryImageOriginText",
                            @"isStoryLivePhotoVideo",@"isStoryRichAweme",@"isStorySimpleImage"]) {
        id value=DY778ShareModelValue(aweme,key);
        if ([value respondsToSelector:@selector(boolValue)] && [value boolValue]) return YES;
    }
    return NO;
}
static NSString *DY778ShareModelLiveURL(id object) {
    return DY778ShareModelFirstURL(object,@[@"live_videourl",@"videoURL",@"live_url",@"livePhotoUrl",@"live_photo_url",
        @"clipVideo.playURL.originURLList",@"clipVideo.playURL.urlList",@"clipVideo.playURL.origin_url_list",@"clipVideo.playURL.url_list",@"clipVideo.playURL.url",
        @"clipVideo.h264URL.originURLList",@"clipVideo.h264URL.urlList",
        @"clip_video.play_addr.url_list",@"clip_video.play_url.url_list",@"clip_video.play_url"]);
}

static void DY778ShareModelCollectURLs(id value, NSMutableArray<NSString *> *urls, NSUInteger depth) {
    if (!value || value==NSNull.null || depth>10 || urls.count>=100) return;
    if ([value isKindOfClass:NSString.class]) {
        NSString *text=DY778ShareModelText(value);
        NSArray *lines=[text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
        if (lines.count>1) {
            for (NSString *line in lines) DY778ShareModelCollectURLs(line,urls,depth+1);
            return;
        }
        NSArray *pipeParts=[text componentsSeparatedByString:@"|"];
        if (pipeParts.count>1) {
            for (NSString *part in pipeParts) DY778ShareModelCollectURLs(part,urls,depth+1);
            return;
        }
        NSString *url=DY778ShareModelURL(text);
        if (url.length && ![urls containsObject:url]) [urls addObject:url];
        return;
    }
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)value) {
            DY778ShareModelCollectURLs(item,urls,depth+1);
            if (urls.count>=100) break;
        }
        return;
    }
    if (![value isKindOfClass:NSDictionary.class]) return;
    NSDictionary *dictionary=value;
    for (NSString *key in @[@"originURLList",@"origin_url_list",@"URLList",@"url_list",@"urlList",@"url",@"uri",@"src",@"origin_url",@"originUrl",
                            @"image_url",@"imageUrl",@"display_image",@"origin_image",@"image"]) {
        id candidate=dictionary[key];
        if (candidate) DY778ShareModelCollectURLs(candidate,urls,depth+1);
        if (urls.count>=100) break;
    }
}

static NSArray<NSString *> *DY778ShareModelURLs(id value) {
    NSMutableArray<NSString *> *urls=[NSMutableArray new];
    DY778ShareModelCollectURLs(value,urls,0);
    return [urls copy];
}

static BOOL DY778ShareModelVideoURL(NSString *value) {
    NSURLComponents *parts=[NSURLComponents componentsWithString:value];
    if ([@[@"mp4",@"mov",@"m4v"] containsObject:parts.URL.pathExtension.lowercaseString]) return YES;
    for (NSURLQueryItem *item in parts.queryItems)
        if ([item.name.lowercaseString isEqual:@"mime_type"] && [item.value.lowercaseString containsString:@"video"]) return YES;
    return [parts.path.lowercaseString containsString:@"/video/"];
}

static NSDictionary *DY778ShareModelMediaEntry(id entry, NSUInteger index, NSString *forcedLive) {
    NSString *url=DY778ShareModelURL(entry);
    NSString *label=DY778ShareModelText(DY778ShareModelPick(entry,@[@"level",@"label",@"title",@"type"]));
    NSString *kind=DY778ShareModelText(DY778ShareModelValue(entry,@"kind")).lowercaseString;
    NSString *live=forcedLive.length ? forcedLive : DY778ShareModelLiveURL(entry);
    NSString *image=DY778ShareModelURL(DY778ShareModelPick(entry,@[@"imageURL",@"image_url",@"cover",@"cover_url",@"origin_image"]));
    BOOL isLive=live.length || [kind isEqual:@"live"] || [label containsString:@"实况"] || [label containsString:@"动图"] || [label.lowercaseString containsString:@"live"];
    BOOL isVideo=[kind isEqual:@"video"] || DY778ShareModelVideoURL(url);
    if (isLive) {
        if (!live.length && isVideo) live=url;
        if (!image.length && !isVideo && ![url isEqual:live]) image=url;
        kind=@"live";
    } else if (isVideo) { live=url; kind=@"video"; }
    else { if (!image.length) image=url; kind=@"image"; }
    if (!image.length && !live.length) return nil;
    NSString *noun=[kind isEqual:@"live"] ? @"实况" : ([kind isEqual:@"video"] ? @"视频" : @"图片");
    return @{@"kind":kind,@"imageURL":image ?: @"",@"videoURL":live ?: @"",@"index":@(index),
        @"label":[NSString stringWithFormat:@"第 %lu 张%@",(unsigned long)index+1,noun],
        @"size":DY778ShareModelText(DY778ShareModelValue(entry,@"size"))};
}

NSArray<NSDictionary *> *DY778ShareParserMediaItems(NSDictionary *result) {
    NSArray *ready=[result[@"mediaItems"] isKindOfClass:NSArray.class] ? result[@"mediaItems"] : nil;
    if (ready) return ready;
    NSMutableArray *items=[NSMutableArray new];
    NSArray *images=[result[@"images"] isKindOfClass:NSArray.class] ? result[@"images"] : @[];
    NSArray *lives=[result[@"imageLiveVideos"] isKindOfClass:NSArray.class] ? result[@"imageLiveVideos"] : @[];
    for (NSUInteger i=0;i<images.count;i++) {
        NSString *live=i<lives.count ? DY778ShareModelURL(lives[i]) : @"";
        NSDictionary *item=DY778ShareModelMediaEntry(images[i],i,live);
        if (item) [items addObject:item];
    }
    if (!items.count) {
        NSString *video=DY778ShareModelURL(result[@"video"]);
        if (video.length) [items addObject:@{@"kind":@"video",@"imageURL":@"",@"videoURL":video,@"index":@0,@"label":@"视频作品",@"size":@""}];
    }
    return [items copy];
}

NSString *DY778ShareParserAlbumDescription(NSDictionary *result) {
    NSMutableArray *fields=[NSMutableArray new];
    for (NSArray *pair in @[@[@"author",@"抖音作者"],@[@"authorDisplayID",@"抖音号"],@[@"authorUID",@"作者 UID"],@[@"authorID",@"平台作者 ID"],
        @[@"authorProfile",@"作者主页"],@[@"caption",@"作品文案"],@[@"workID",@"作品 ID"],@[@"date",@"发布时间"],@[@"ip",@"发布属地"]]) {
        NSString *text=DY778ShareModelText(result[pair[0]]);
        if (text.length) [fields addObject:[NSString stringWithFormat:@"%@：%@",pair[1],text]];
    }
    NSURLComponents *source=[NSURLComponents componentsWithString:DY778ShareModelURL(result[@"source"])];
    if (source.host.length) { source.query=nil; source.fragment=nil; [fields addObject:[@"作品链接：" stringByAppendingString:source.string]]; }
    return [fields componentsJoinedByString:@"\n"];
}

static NSString *DY778ShareModelLevel(id value) {
    if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class]) return DY778ShareModelText(value);
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *parts=[NSMutableArray new];
        for (id item in value) { NSString *part=DY778ShareModelLevel(item); if (part.length) [parts addObject:part]; }
        return [parts componentsJoinedByString:@" · "];
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableArray *parts=[NSMutableArray new];
        for (NSString *key in @[@"resolution",@"width",@"height",@"fps",@"frame_rate",@"frameRate",@"size",@"name",@"level"]) {
            NSString *part=DY778ShareModelText([value objectForKey:key]);
            if (part.length) [parts addObject:[NSString stringWithFormat:@"%@ %@",key,part]];
        }
        return [parts componentsJoinedByString:@" · "];
    }
    return @"";
}

static void DY778ShareMergeStatistics(NSMutableDictionary *mapped, id post) {
    NSDictionary *aliases=@{
        @"likes":@[@"diggCount",@"digg_count",@"like_count",@"likeCount"],
        @"comments":@[@"commentCount",@"comment_count"],
        @"favorites":@[@"favoriteCount",@"collectCount",@"collect_count",@"favorite_count"],
        @"shares":@[@"shareCount",@"share_count"],
        @"downloads":@[@"downLoadCount",@"downloadCount",@"download_count",@"down_load_count"],
        @"recommendations":@[@"recommendCount",@"recommend_count"],
        @"viewsExact":@[@"playCount",@"play_count"]
    };
    NSString *pattern=@"^(?:[0-9]{1,20}|[0-9]{1,3}(?:,[0-9]{3}){1,6}|[0-9]{1,12}(?:[.][0-9]{1,3})?[万亿])[+]?$";
    id statistics=DY778ShareModelPick(post,@[@"statistics",@"stats"]);
    for (NSString *key in aliases) {
        if ([key isEqual:@"viewsExact"] && DY778ShareModelText(mapped[key]).length) continue;
        for (NSString *name in aliases[key]) {
            id raw=DY778ShareModelValue(statistics,name) ?: DY778ShareModelValue(post,name);
            if ([raw isKindOfClass:[@YES class]]) continue;
            NSString *value=DY778ShareModelText(raw);
            if (!value.length || value.length>28 || [value rangeOfString:pattern options:NSRegularExpressionSearch].location==NSNotFound) continue;
            mapped[key]=value;
            break;
        }
    }
}

static NSString *DY778ShareModelDate(id value) {
    NSString *raw=DY778ShareModelText(value);
    if (!raw.length || [raw rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location!=NSNotFound) return raw;
    double epoch=raw.doubleValue;
    if (epoch>100000000000.0) epoch/=1000.0;
    if (epoch<=0 || epoch>=32503680000.0 || !isfinite(epoch)) return @"";
    NSDateFormatter *formatter=[NSDateFormatter new]; formatter.locale=[NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    formatter.timeZone=[NSTimeZone localTimeZone];
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    NSString *dateFormat=@"yyyy-MM-dd HH:mm:ss";
    if ([defaults boolForKey:@"DYYYDateTimeFormat_YMDHM"]) dateFormat=@"yyyy-MM-dd HH:mm";
    else if ([defaults boolForKey:@"DYYYDateTimeFormat_MDHM"]) dateFormat=@"MM-dd HH:mm";
    else if ([defaults boolForKey:@"DYYYDateTimeFormat_HMS"]) dateFormat=@"HH:mm:ss";
    else if ([defaults boolForKey:@"DYYYDateTimeFormat_HM"]) dateFormat=@"HH:mm";
    else if ([defaults boolForKey:@"DYYYDateTimeFormat_YMD"]) dateFormat=@"yyyy-MM-dd";
    else {
        NSString *custom=[defaults stringForKey:@"DYYYDateTimeFormat"];
        if (custom.length) dateFormat=custom;
    }
    formatter.dateFormat=dateFormat;
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:epoch]] ?: raw;
}

static NSArray *DY778ShareAvatarCandidates(id data,NSArray *paths) {
    NSMutableArray *urls=[NSMutableArray new];
    for (NSString *path in paths) {
        id raw=DY778ShareModelValue(data,path);
        if (raw && ![raw isKindOfClass:NSString.class] && ![raw isKindOfClass:NSArray.class] && ![raw isKindOfClass:NSDictionary.class])
            {
            NSMutableArray *native=[NSMutableArray new];
            for (NSString *key in @[@"originURLList",@"URLList",@"urlList"])
                [native addObjectsFromArray:DY778ShareModelURLs(DY778ShareModelValue(raw,key))];
            raw=native;
        }
        for (NSString *url in DY778ShareModelURLs(raw)) {
        if (![urls containsObject:url]) [urls addObject:url];
        if (urls.count>=6) return urls;
        }
    }
    return urls;
}
NSArray<NSString *> *DY778ShareParserAvatarURLs(NSDictionary *result,BOOL original) {
    (void)original;
    return DY778ShareAvatarCandidates(result,@[@"avatarOriginalURLs",@"avatarURLs",@"avatar"]);
}
NSDictionary *DY778ShareParserAvatarProfileResult(NSDictionary *result,id response) {
    if (![response isKindOfClass:NSDictionary.class]) return nil;
    id code=response[@"status_code"];
    if (code && ![DY778ShareModelText(code) isEqual:@"0"]) return nil;
    id body=[response[@"data"] isKindOfClass:NSDictionary.class] ? response[@"data"] : response;
    code=body[@"status_code"]; if (code && ![DY778ShareModelText(code) isEqual:@"0"]) return nil;
    id user=body[@"user"] ?: body[@"user_info"];
    if (![user isKindOfClass:NSDictionary.class]) return nil;
    NSString *uid=DY778ShareModelText(result[@"authorUID"]),*sec=DY778ShareModelText(result[@"authorSecUID"]);
    NSString *gotUID=DY778ShareModelText(user[@"uid"]),*gotSec=DY778ShareModelText(user[@"sec_uid"]);
    if ((!uid.length && !sec.length) || (uid.length && ![uid isEqual:gotUID]) || (sec.length && ![sec isEqual:gotSec])) return nil;
    NSArray *urls=DY778ShareAvatarCandidates(user,@[@"avatar_larger",@"avatar_medium",@"avatar_300x300",@"avatar_168x168",@"avatar_thumb"]);
    if (!urls.count) return nil;
    NSMutableDictionary *updated=[result mutableCopy];
    updated[@"avatarOriginalURLs"]=urls; updated[@"avatarURLs"]=urls; updated[@"avatar"]=urls.firstObject;
    updated[@"avatarSource"]=@"verified_profile";
    return updated;
}
NSDictionary *DY778ShareParserMappedResult(id json, NSString *sourceURL) {
    if ([json isKindOfClass:NSDictionary.class] && [json[@"__dy778_share_parser_v2"] boolValue] && [json[@"source"] isEqual:sourceURL]) {
        NSMutableDictionary *cached=[json mutableCopy];
        cached[@"mediaItems"]=DY778ShareParserMediaItems(json);
        return [cached copy];
    }
    if ([json isKindOfClass:NSDictionary.class]) {
        id code=json[@"code"];
        if (code && code!=NSNull.null) {
            NSString *value=DY778ShareModelText(code);
            if (![value isEqual:@"200"] && [value caseInsensitiveCompare:@"success"]!=NSOrderedSame) return nil;
        }
    }
    NSDictionary *data=DY778ShareModelUnwrap(json);
    if (!data || !sourceURL.length) return nil;
    NSString *name=DY778ShareModelText(DY778ShareModelPick(data,@[@"author.nickname",@"author_name",@"authorname",@"nickname",@"author"]));
    NSArray *avatarURLs=DY778ShareAvatarCandidates(data,@[@"author.avatar_larger",@"author.avatar300",@"author.avatar_medium",@"author.avatar_thumb",@"author.avatar",@"avatar",@"avatar_url",@"author_avatar_url"]);
    NSArray *originalAvatars=DY778ShareAvatarCandidates(data,@[@"author.avatar_larger",@"author.avatar_medium",@"author.avatar_thumb",@"author.avatar",@"avatar",@"avatar_url",@"author_avatar_url"]);
    NSString *avatar=avatarURLs.firstObject ?: @"";
    NSString *bio=DY778ShareModelText(DY778ShareModelPick(data,@[@"author.signature",@"author.bio",@"author_desc",@"signature"]));
    NSMutableArray<NSString *> *images=[NSMutableArray new];
    for (NSString *path in @[@"images",@"image_list",@"imageList",@"image_urls",@"imageUrls",@"photo_urls",@"photoUrls",@"photos",@"album_images",@"albumImages",@"image"]) {
        DY778ShareModelCollectURLs(DY778ShareModelValue(data,path),images,0);
        if (images.count>=100) break;
    }
    id rawURL=DY778ShareModelPick(data,@[@"url"]);
    NSString *mediaType=DY778ShareModelText(DY778ShareModelPick(data,@[@"media_type",@"mediaType",@"type",@"aweme_type"])).lowercaseString;
    BOOL imageType=[mediaType containsString:@"image"] || [mediaType containsString:@"photo"] ||
        [mediaType containsString:@"album"] || [mediaType containsString:@"图"] || [mediaType isEqual:@"68"];
    if (!images.count && ([rawURL isKindOfClass:NSArray.class] || [rawURL isKindOfClass:NSDictionary.class])) {
        NSArray *candidates=DY778ShareModelURLs(rawURL);
        if (imageType || candidates.count>1 || [[NSURL URLWithString:candidates.firstObject].pathExtension.lowercaseString isEqual:@"jpg"] ||
            [[NSURL URLWithString:candidates.firstObject].pathExtension.lowercaseString isEqual:@"jpeg"] ||
            [[NSURL URLWithString:candidates.firstObject].pathExtension.lowercaseString isEqual:@"png"] ||
            [[NSURL URLWithString:candidates.firstObject].pathExtension.lowercaseString isEqual:@"webp"] ||
            [[NSURL URLWithString:candidates.firstObject].pathExtension.lowercaseString isEqual:@"heic"])
            [images addObjectsFromArray:candidates];
    }
    if (!images.count && [rawURL isKindOfClass:NSString.class]) {
        NSString *extension=[NSURL URLWithString:DY778ShareModelURL(rawURL)].pathExtension.lowercaseString;
        if (imageType || [@[@"jpg",@"jpeg",@"png",@"webp",@"heic"] containsObject:extension])
            [images addObjectsFromArray:DY778ShareModelURLs(rawURL)];
    }
    NSString *video=DY778ShareModelURL(DY778ShareModelPick(data,@[@"video.play_addr",@"video.download_addr",@"video.playAddr",@"video_url",@"videoUrl",@"play_url",@"playUrl"]));
    if (!video.length && !images.count) video=DY778ShareModelURL(rawURL);
    NSString *music=DY778ShareModelURL(DY778ShareModelPick(data,@[@"music.play_url",@"music.playUrl",@"music_url",@"music.url"]));
    NSString *fuzzy=DY778ShareModelText(DY778ShareModelPick(data,@[@"play_count_fuzzy",@"statistics.play_count_fuzzy",@"statistics.play_count",@"play_count",@"view_count",@"views"]));
    NSString *exact=DY778ShareModelText(DY778ShareModelPick(data,@[@"play_count_exact",@"statistics.play_count_exact",@"play_count",@"view_count",@"views"]));
    NSMutableArray *levelParts=[NSMutableArray new];
    NSString *size=DY778ShareModelText(DY778ShareModelPick(data,@[@"size",@"video.size",@"file_size_text",@"LEVEL.size"]));
    NSString *fps=DY778ShareModelText(DY778ShareModelPick(data,@[@"fps",@"frame_rate",@"frameRate",@"video.fps",@"video.frame_rate",@"LEVEL.fps"]));
    if (size.length) [levelParts addObject:[NSString stringWithFormat:@"文件大小 %@",size]];
    if (fps.length) [levelParts addObject:[fps.lowercaseString containsString:@"fps"] ? fps : [NSString stringWithFormat:@"%@ fps",fps]];
    NSString *level=DY778ShareModelLevel(DY778ShareModelPick(data,@[@"LEVEL",@"level",@"video.level"]));
    if (!level.length) level=[levelParts componentsJoinedByString:@" · "];
    NSMutableArray *mediaItems=[NSMutableArray new];
    NSArray *serviceItems=[data[@"images"] isKindOfClass:NSArray.class] ? data[@"images"] : nil;
    if (serviceItems) for (id raw in serviceItems) {
        if (mediaItems.count>=100) break;
        NSDictionary *entry=DY778ShareModelMediaEntry(raw,mediaItems.count,@"");
        if (entry) [mediaItems addObject:entry];
    }
    if (!mediaItems.count) for (NSUInteger i=0;i<images.count;i++) {
        NSString *image=images[i];
        NSDictionary *entry=DY778ShareModelMediaEntry(image,i,@"");
        if (entry) [mediaItems addObject:entry];
    }
    if (mediaItems.count) {
        [images removeAllObjects];
        for (NSDictionary *entry in mediaItems) if ([entry[@"imageURL"] length]) [images addObject:entry[@"imageURL"]];
    }
    if (!mediaItems.count && video.length) [mediaItems addObject:@{@"kind":@"video",@"imageURL":@"",@"videoURL":video,@"index":@0,@"label":@"视频作品",@"size":size}];
    NSDictionary *result=@{
        @"__dy778_share_parser_v2":@YES,@"source":sourceURL,@"author":name,@"avatar":avatar,@"avatarURLs":avatarURLs,@"avatarOriginalURLs":originalAvatars,@"bio":bio,
        @"video":video,@"images":[images copy],@"music":music,@"mediaItems":[mediaItems copy],
        @"authorDisplayID":DY778ShareModelText(DY778ShareModelPick(data,@[@"author.unique_id",@"author.uniqueID",@"author.short_id",@"unique_id"])),
        @"authorUID":DY778ShareModelText(DY778ShareModelPick(data,@[@"author.uid",@"author.userID",@"author_uid"])),
        @"authorSecUID":DY778ShareModelText(DY778ShareModelPick(data,@[@"author.sec_uid",@"author.secUserID",@"sec_uid"])),
        @"authorID":DY778ShareModelText(DY778ShareModelPick(data,@[@"author_id",@"aweme_author_id"])),
        @"workID":DY778ShareModelText(DY778ShareModelPick(data,@[@"aweme_id",@"itemID",@"id"])),
        @"musicName":DY778ShareModelText(DY778ShareModelPick(data,@[@"music.title",@"music_name",@"music"])),
        @"caption":DY778ShareModelText(DY778ShareModelPick(data,@[@"desc",@"caption",@"aweme_desc",@"title"])),
        @"views":fuzzy,@"viewsExact":exact,
        @"date":DY778ShareModelDate(DY778ShareModelPick(data,@[@"create_time",@"createTime",@"publish_time",@"publishTime",@"publish_time_text"])),
        @"ip":DY778ShareModelText(DY778ShareModelPick(data,@[@"ip_location",@"ipAttribution",@"ip_attribution",@"ipLocation",@"publish_ip",@"ip"])),
        @"level":level,@"size":size,@"fps":fps,
        @"cityCode":DY778ShareModelText(DY778ShareModelPick(data,@[@"city_code",@"cityCode"]))
    };
    NSMutableDictionary *withMetadata=[result mutableCopy];
    DY778ShareMergeStatistics(withMetadata,data);
    NSString *city=DY778ShareCityName(result[@"cityCode"]);
    if (city.length) withMetadata[@"ip"]=city;
    return [withMetadata copy];
}

NSDictionary *DY778ShareParserApplyingPostMetadata(NSDictionary *result, id aweme) {
    if (![result isKindOfClass:NSDictionary.class] || ![result[@"__dy778_share_parser_v2"] boolValue] || !aweme) return result;
    NSString *nativeWork=DY778ShareModelText(DY778ShareModelPick(aweme,@[@"itemID",@"awemeId",@"aweme_id"]));
    NSString *resultWork=DY778ShareModelText(result[@"workID"]);
    NSString *nativeUID=DY778ShareModelText(DY778ShareModelPick(aweme,@[@"author.userID",@"author.uid"]));
    NSString *resultUID=DY778ShareModelText(result[@"authorUID"]);
    if ((nativeWork.length && resultWork.length && ![nativeWork isEqual:resultWork]) ||
        (nativeUID.length && resultUID.length && ![nativeUID isEqual:resultUID])) return result;
    NSMutableDictionary *mapped=[result mutableCopy];
    DY778ShareMergeStatistics(mapped,aweme);
    NSArray *nativeLarge=DY778ShareAvatarCandidates(aweme,@[@"author.avatarLarger",@"author.avatar_larger",
        @"author.avatar300",@"author.avatar300X300",@"author.avatar300x300",@"author.avatar168",
        @"author.avatar168X168",@"author.avatar168x168",@"author.avatarMedium",@"author.avatarThumb"]);
    if (nativeLarge.count) {
        mapped[@"avatarURLs"]=nativeLarge; mapped[@"avatarOriginalURLs"]=nativeLarge;
        mapped[@"avatar"]=nativeLarge.firstObject; mapped[@"avatarSource"]=@"native";
    }
    NSArray *existing=DY778ShareParserMediaItems(result);
    id album=DY778ShareModelValue(aweme,@"albumImages");
    if ([album isKindOfClass:NSArray.class] && [album count]) {
        NSMutableArray<NSDictionary *> *nativeItems=[NSMutableArray new];
        NSUInteger index=0;
        for (id raw in (NSArray *)album) {
            if (index>=100) break;
            NSString *image=DY778ShareModelURL(DY778ShareModelPick(raw,@[@"urlList.0",@"url_list.0",@"display_image.url_list.0",@"origin_url_list.0",@"originURLList.0",@"url"]));
            NSString *live=DY778ShareModelLiveURL(raw);
            BOOL liveMarked=live.length || DY778ShareModelValue(raw,@"clipVideo") || DY778ShareModelValue(raw,@"clip_video");
            NSDictionary *entry=DY778ShareModelMediaEntry(@{@"imageURL":image ?: @"",@"videoURL":live ?: @"",
                @"kind":liveMarked ? @"live" : @"image"},index,live);
            if (entry) [nativeItems addObject:entry];
            index++;
        }
        if (nativeItems.count && (!existing.count || nativeItems.count==existing.count)) {
            NSMutableArray *merged=[NSMutableArray new];
            for (NSUInteger i=0;i<nativeItems.count;i++) {
                NSMutableDictionary *entry=[(i<existing.count ? existing[i] : nativeItems[i]) mutableCopy];
                NSDictionary *native=nativeItems[i];
                if (![entry[@"imageURL"] length] && [native[@"imageURL"] length]) entry[@"imageURL"]=native[@"imageURL"];
                if (![entry[@"videoURL"] length] && [native[@"videoURL"] length]) entry[@"videoURL"]=native[@"videoURL"];
                if ([native[@"kind"] isEqual:@"live"] || ([entry[@"imageURL"] length] && [entry[@"videoURL"] length])) entry[@"kind"]=@"live";
                entry[@"index"]=@(i);
                NSString *noun=[entry[@"kind"] isEqual:@"live"] ? @"实况" : ([entry[@"kind"] isEqual:@"video"] ? @"视频" : @"图片");
                entry[@"label"]=[NSString stringWithFormat:@"第 %lu 张%@",(unsigned long)i+1,noun];
                [merged addObject:entry];
            }
            mapped[@"mediaItems"]=[merged copy];
        }
    }
    BOOL animated=DY778ShareModelValue(aweme,@"animatedImageVideoInfo")!=nil ||
        DY778ShareModelValue(aweme,@"animated_image_video_info")!=nil ||
        [DY778ShareModelValue(aweme,@"isLivePhoto") boolValue];
    if ((!([album isKindOfClass:NSArray.class]) || ![album count]) && animated && existing.count<=1) {
        NSString *video=DY778ShareModelFirstURL(aweme,@[@"video.playURL.originURLList",@"video.playURL.urlList",
            @"video.h264URL.originURLList",@"video.h264URL.urlList",@"video.play_addr.url_list"]);
        NSString *photo=DY778ShareModelFirstURL(aweme,@[@"video.coverURL.originURLList",@"video.coverURL.urlList",
            @"video.originCover.originURLList",@"video.cover.url_list",@"video.origin_cover.url_list"]);
        NSMutableDictionary *entry=existing.count ? [existing[0] mutableCopy] : [NSMutableDictionary new];
        if (video.length && ![entry[@"videoURL"] length]) entry[@"videoURL"]=video;
        if (![entry[@"imageURL"] length] && photo.length) entry[@"imageURL"]=photo;
        if ([entry[@"videoURL"] length] || [entry[@"imageURL"] length]) {
            entry[@"kind"]=@"live"; entry[@"index"]=@0; entry[@"label"]=@"第 1 张实况";
            mapped[@"mediaItems"]=@[entry];
        }
    }
    NSArray *items=DY778ShareParserMediaItems(mapped);
    NSMutableArray *images=[NSMutableArray new], *liveURLs=[NSMutableArray new];
    for (NSDictionary *entry in items) if ([entry[@"imageURL"] length]) {
        [images addObject:entry[@"imageURL"]];
        [liveURLs addObject:[entry[@"kind"] isEqual:@"live"] ? entry[@"videoURL"] : @""];
    }
    mapped[@"images"]=[images copy];
    mapped[@"imageLiveVideos"]=[liveURLs copy];
    for (NSArray *field in @[
        @[@"author",@[@"author.nickname"]],
        @[@"bio",@[@"author.signature",@"author.bio"]],
        @[@"authorDisplayID",@[@"author.uniqueIDForShow",@"author.tiktokDisplayID",@"author.uniqueID",@"author.uniqueId",@"author.unique_id",@"author.shortID",@"author.short_id"]],
        @[@"authorUID",@[@"author.userID",@"author.uid",@"author.author_id"]],
        @[@"workID",@[@"itemID",@"awemeId",@"aweme_id"]],
        @[@"caption",@[@"caption",@"descriptionString",@"descriptionSimpleString",@"desc",@"itemTitle"]]]) {
        if (!DY778ShareModelText(mapped[field[0]]).length) {
            NSString *text=DY778ShareModelText(DY778ShareModelPick(aweme,field[1]));
            if (text.length) mapped[field[0]]=text;
        }
    }
    if (!DY778ShareModelText(mapped[@"musicName"]).length) mapped[@"musicName"]=DY778ShareModelText(DY778ShareModelPick(aweme,@[@"music.musicName",@"music.title",@"music.music_name"]));
    if (!DY778ShareModelText(mapped[@"music"]).length) mapped[@"music"]=DY778ShareModelURL(DY778ShareModelPick(aweme,@[@"music.playURL.originURLList.0",@"music.playURL.urlList.0",@"music.play_url.url_list.0",@"music.playUrl"]));
    NSString *secUID=DY778ShareModelText(DY778ShareModelPick(aweme,@[@"author.secUserID",@"author.secUid",@"author.sec_uid"]));
    if (secUID.length) mapped[@"authorSecUID"]=secUID;
    if (secUID.length && [secUID rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-"] invertedSet]].location==NSNotFound)
        mapped[@"authorProfile"]=[@"https://www.douyin.com/user/" stringByAppendingString:secUID];
    id created=DY778ShareModelPick(aweme,@[@"createTime",@"create_time",@"publishTime",@"publish_time"]);
    double epoch=[DY778ShareModelText(created) doubleValue];
    if (epoch>100000000000.0) epoch/=1000.0;
    if (epoch>0 && epoch<32503680000.0) mapped[@"createEpoch"]=@(epoch);
    if (!DY778ShareModelText(mapped[@"date"]).length) {
        NSString *date=DY778ShareModelDate(created);
        if (date.length) mapped[@"date"]=date;
    }
    NSString *cityCode=DY778ShareModelText(DY778ShareModelPick(aweme,@[@"cityCode",@"city_code"]));
    if (!cityCode.length) cityCode=DY778ShareModelText(mapped[@"cityCode"]);
    if (cityCode.length) mapped[@"cityCode"]=cityCode;
    NSString *city=DY778ShareCityName(cityCode);
    if (city.length) mapped[@"ip"]=city;
    for (NSArray *field in @[@[@"fps",@[@"video.fps",@"video.frameRate",@"video.frame_rate"]],
                              @[@"size",@[@"video.fileSizeText",@"video.sizeText"]]]) {
        if (!DY778ShareModelText(mapped[field[0]]).length) {
            NSString *value=DY778ShareModelText(DY778ShareModelPick(aweme,field[1]));
            if (value.length) mapped[field[0]]=value;
        }
    }
    if (!DY778ShareModelText(mapped[@"ip"]).length) {
        NSString *ip=DY778ShareModelText(DY778ShareModelPick(aweme,@[@"ipAttribution",@"ip_attribution",@"ipLocation",@"ip_location"]));
        if (ip.length) mapped[@"ip"]=ip;
    }
    return [mapped copy];
}
NSString *DY778ShareParserDisplayCount(NSString *value, BOOL exact) {
    NSString *text=DY778ShareModelText(value);
    if (exact || !text.length || [text rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location!=NSNotFound) return text;
    double count=text.doubleValue;
    if (count>=100000000.0) return [NSString stringWithFormat:@"%.1f亿",count/100000000.0];
    if (count>=10000.0) return [NSString stringWithFormat:@"%.1f万",count/10000.0];
    return text;
}

NSString *DY778ShareParserMusicFilename(NSDictionary *result) {
    NSString *identifier=DY778ShareModelText(result[@"workID"]);
    if (!identifier.length) identifier=[NSURL URLWithString:DY778ShareModelText(result[@"music"])].lastPathComponent.stringByDeletingPathExtension;
    NSString *name=DY778ShareModelText(result[@"musicName"]);
    if (!name.length || [name hasPrefix:@"http"]) name=@"背景音乐";
    NSString *base=identifier.length ? [NSString stringWithFormat:@"%@_%@",identifier,name] : name;
    NSMutableCharacterSet *invalid=[NSMutableCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>|\n\r\t"];
    [invalid formUnionWithCharacterSet:NSCharacterSet.controlCharacterSet];
    base=[[base componentsSeparatedByCharactersInSet:invalid] componentsJoinedByString:@"_"];
    base=[base stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" ._"]];
    while ([base lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>180 && base.length) {
        NSRange tail=[base rangeOfComposedCharacterSequenceAtIndex:base.length-1]; base=[base substringToIndex:tail.location];
    }
    if (!base.length) base=@"背景音乐";
    if ([base.pathExtension.lowercaseString isEqual:@"mp3"]) base=base.stringByDeletingPathExtension;
    return [base stringByAppendingPathExtension:@"mp3"];
}

#pragma mark - External parser visibility gate

static NSNumber *DY778ShareVisibilityNumber(id value) {
    if ([value isKindOfClass:NSNumber.class]) {
        double number=[value doubleValue];
        return isfinite(number) && fabs(number)<9e15 && trunc(number)==number ? value : nil;
    }
    if ([value isKindOfClass:NSString.class] && [value length] && [value length]<24) {
        NSScanner *scanner=[NSScanner scannerWithString:value]; long long number=0;
        if ([scanner scanLongLong:&number] && scanner.isAtEnd) return @(number);
    }
    return nil;
}
BOOL DY778ShareParserAllowsExternalParsing(id aweme) {
    if (!aweme) return NO;
    for (NSString *key in @[@"status.isPrivate",@"status.isNotPublic",@"status.isFriendVisible",@"status.isCloseFriends",
        @"status.isPartOfVisible",@"status.isSelfSeeing",@"status.isPublishExclusion",
        @"status.deleted",@"status.isProhibited",@"closeFriendVisibleMoment",
        @"status.is_private",@"status.is_not_public",@"status.is_friend_visible",@"status.is_close_friends",
        @"status.is_part_of_visible",@"status.is_self_seeing"]) {
        id value=DY778ShareModelValue(aweme,key);
        if (value && (!DY778ShareVisibilityNumber(value) || [value longLongValue]!=0)) return NO;
    }
    for (NSString *key in @[@"status.privateUserStatus",@"status.private_user_status"]) {
        NSNumber *value=DY778ShareVisibilityNumber(DY778ShareModelValue(aweme,key));
        long long status=value.longLongValue;
        if (value && (status==146 || (status>=161 && status<=164))) return NO;
    }
    id rawPrivacy=DY778ShareModelValue(aweme,@"status.privacyType");
    id rawAlias=DY778ShareModelValue(aweme,@"status.privacy_type");
    NSNumber *privacy=DY778ShareVisibilityNumber(rawPrivacy);
    NSNumber *alias=DY778ShareVisibilityNumber(rawAlias);
    if ((rawPrivacy && !privacy) || (rawAlias && !alias)) return NO;
    if ((privacy && privacy.longLongValue!=0) || (alias && alias.longLongValue!=0)) return NO;
    if (privacy && alias && ![privacy isEqual:alias]) return NO;
    id shared=DY778ShareModelPick(aweme,@[@"status.allowShare",@"status.allow_share"]);
    if (shared && (!DY778ShareVisibilityNumber(shared) || ![shared boolValue])) return NO;
    return YES;
}

NSDictionary *DY778ShareParserDailyMedia(id aweme) {
    if (!DY778ShareParserIsDailyWork(aweme)) return nil;
    NSString *source=DY778ShareModelText(DY778ShareModelPick(aweme,@[@"awemeID",@"awemeId",@"itemID"]));
    NSMutableDictionary *result=[@{@"__dy778_share_parser_v2":@YES,@"source":[@"daily:" stringByAppendingString:source],
        @"title":DY778ShareModelText(DY778ShareModelValue(aweme,@"descriptionString"))} mutableCopy];
    result=[DY778ShareParserApplyingPostMetadata(result,aweme) mutableCopy];
    NSArray *items=DY778ShareParserMediaItems(result);
    if (items.count) {
        if (!source.length) result[@"source"]=[@"daily:" stringByAppendingString:DY778ShareModelText(items.firstObject[@"imageURL"])];
        return result;
    }
    id video=DY778ShareModelValue(aweme,@"video");
    NSString *url=DY778ShareModelFirstURL(video,@[@"playURL.originURLList",@"playURL.urlList",@"playURL.URLList",
        @"h264URL.originURLList",@"h264URL.urlList",@"playAddr.urlList",@"play_addr.url_list",
        @"getHighestQualityURL.originURLList",@"getHighestQualityURL.urlList",@"getHighestQualityURL"]);
    NSString *audio=DY778ShareModelFirstURL(video,@[@"preloadedAudioBSModel.urlList",@"preloadedAudioBSModel.playAddr.originURLList",
        @"preloadedAudioBSModel.playAddr.urlList",@"preloadedAudioBSModel.playURLList"]);
    if (!url.length || !audio.length) {
        id dash=DY778ShareModelPick(video,@[@"dashDicVideoModel",@"dashJsonVideoModel",@"dashVideoModel"]);
        if ([dash isKindOfClass:NSString.class] && [dash length]<=2*1024*1024)
            dash=[NSJSONSerialization JSONObjectWithData:[dash dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
        if ([dash isKindOfClass:NSDictionary.class]) {
            NSArray *streams=DY778ShareModelValue(dash,@"dynamic_video_list");
            double best=-1;
            BOOL selectVideo=!url.length;
            if (selectVideo && [streams isKindOfClass:NSArray.class]) for (id stream in streams) {
                NSString *candidate=DY778ShareModelFirstURL(stream,@[@"main_url",@"backup_url_1",@"backup_url",@"url"]);
                double bitrate=[DY778ShareModelValue(stream,@"bitrate") doubleValue];
                if (candidate.length && bitrate>best) { best=bitrate; url=candidate; }
            }
            if (!audio.length) audio=DY778ShareModelFirstURL(dash,@[@"dynamic_audio_list.0.main_url",@"dynamic_audio_list.0.backup_url_1"]);
        }
        if (!url.length) url=DY778ShareModelFirstURL(video,@[@"preloadedBSModel.playAddr.originURLList",
            @"preloadedBSModel.playAddr.urlList",@"preloadedBSModel.playURLList",@"preloadedBSModel.preloadedUrl",
            @"playBSModel.playAddr.urlList",@"playBSModel.playURLList"]);
    }
    if (!url.length) return [result copy];
    if (!source.length) result[@"source"]=[@"daily:" stringByAppendingString:url];
    result[@"mediaItems"]=@[@{@"kind":@"video",@"imageURL":@"",@"videoURL":url,@"audioURL":audio ?: @"",
        @"index":@0,@"label":@"日常作品",@"size":@""}];
    return result;
}
NSDictionary *DY778ShareParserLocalMedia(id aweme, NSString *sourceURL) {
    if (!aweme) return nil;
    NSMutableDictionary *seed=[@{@"__dy778_share_parser_v2":@YES,@"source":sourceURL ?: @""} mutableCopy];
    NSMutableDictionary *result=[DY778ShareParserApplyingPostMetadata(seed,aweme) mutableCopy];
    if (!result) result=seed;
    if (DY778ShareParserMediaItems(result).count) return [result copy];
    id video=DY778ShareModelValue(aweme,@"video");
    NSString *url=DY778ShareModelFirstURL(video,@[@"playURL.originURLList",@"playURL.urlList",@"playURL.URLList",
        @"h264URL.originURLList",@"h264URL.urlList",@"playAddr.urlList",@"play_addr.url_list",
        @"getHighestQualityURL.originURLList",@"getHighestQualityURL.urlList",@"getHighestQualityURL"]);
    NSString *cover=DY778ShareModelFirstURL(video,@[@"coverURL.originURLList",@"coverURL.urlList",
        @"originCover.originURLList",@"cover.url_list",@"origin_cover.url_list"]);
    if (url.length) {
        result[@"video"]=url;
        result[@"mediaItems"]=@[@{@"kind":@"video",@"imageURL":cover ?: @"",@"videoURL":url,
            @"index":@0,@"label":@"视频作品",@"size":@""}];
    } else if (cover.length) {
        result[@"mediaItems"]=@[@{@"kind":@"image",@"imageURL":cover,@"videoURL":@"",
            @"index":@0,@"label":@"作品封面",@"size":@""}];
    }
    return [result copy];
}
