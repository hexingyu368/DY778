// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansCheckinPolicy.h"
#include <math.h>
static NSString *FCText(id v) { return [v isKindOfClass:NSString.class] ? v : [v isKindOfClass:NSNumber.class] ? [v stringValue] : nil; }
static NSString *FCUID(id v) { NSString *s=FCText(v); return s.length && s.length<=20 && [s rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location==NSNotFound && [s longLongValue]>0 ? s : nil; }
static BOOL FCTrue(id v) { return [@[@1,@"1",@"true"] containsObject:v ?: NSNull.null]; }
static NSDateFormatter *FCFormatter(NSString *format) { NSDateFormatter *f=[NSDateFormatter new];f.locale=[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"]; f.calendar=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian]; f.timeZone=NSTimeZone.localTimeZone;f.dateFormat=format;return f; }
NSString *DY778FCDay(NSDate *date) { return [FCFormatter(@"yyyy-MM-dd") stringFromDate:date]; }
static NSURLComponents *FCURL(id value) {
 NSString *s=[value isKindOfClass:NSURL.class] ? [value absoluteString] : FCText(value); if (!s.length || s.length>16384) return nil;
 NSRange authority=[s rangeOfString:@"://"];if(authority.location==NSNotFound)return nil;
 NSRange start=[s rangeOfString:@"/" options:0 range:NSMakeRange(NSMaxRange(authority),s.length-NSMaxRange(authority))];
 NSString *literal=start.location==NSNotFound ? @"" : [s substringFromIndex:start.location];literal=[[literal componentsSeparatedByString:@"?"] firstObject];
 if([literal containsString:@"%"] || [literal containsString:@".."] || [literal containsString:@"//"])return nil;
 NSURLComponents *c=[NSURLComponents componentsWithString:s]; if (![c.scheme.lowercaseString isEqual:@"https"] || c.user.length || c.password.length || (c.port && c.port.integerValue!=443)) return nil;
 BOOL official=[c.host.lowercaseString isEqual:@"fandom.starplaylet.com"];for (NSString *host in @[@"douyin.com",@"amemv.com",@"snssdk.com"]) if ([c.host.lowercaseString isEqual:host] || [c.host.lowercaseString hasSuffix:[@"." stringByAppendingString:host]]) official=YES;
 if (!official || [c.path containsString:@".."] || [c.path containsString:@"//"] || [c.percentEncodedPath containsString:@"%"] || c.fragment.length) return nil;return c;
}
static BOOL FCContains(NSString *s,NSArray *words) { for(NSString *w in words) if([s containsString:w]) return YES;return NO; }
BOOL DY778FCObserveURL(id url) {
 NSURLComponents *c=FCURL(url);NSString *p=c.path.lowercaseString;if(!p.length) return NO;if(![p hasSuffix:@"/"])p=[p stringByAppendingString:@"/"];
 if([c.host.lowercaseString isEqual:@"fandom.starplaylet.com"])return [c.path hasPrefix:@"/ent/fandom/"] && !FCContains(p,@[@"/gift/",@"/pay/",@"/payment/",@"/wallet/",@"/charge/",@"light_up"]);
 if([c.host.lowercaseString isEqual:@"webcast.amemv.com"]&&[p isEqual:@"/webcast/fansclub/user_auto_light_up_list/"])return YES;
 if(FCContains(p,@[@"/gift/",@"light_up",@"/comment/",@"/room/chat",@"/room/text",@"/pay/",@"/wallet/info",@"/wallet/charge"])) return NO;
 return [p hasPrefix:@"/webcast/"] || FCContains(p,@[@"fansclub",@"fans_club",@"fans_circle",@"fanscircle",@"fans_group",@"check_in",@"check/in",@"checkin",@"sign_in"]);
}
BOOL DY778FCSubmission(id url,NSString *method) {
 NSURLComponents *c=FCURL(url);
 return c && [method.uppercaseString isEqual:@"POST"] && [c.host.lowercaseString isEqual:@"fandom.starplaylet.com"] && [c.path.stringByDeletingLastPathComponent isEqual:@"/ent/fandom"] && [c.path.lastPathComponent isEqual:@"join"] && [[[[url isKindOfClass:NSURL.class]?[url absoluteString]:FCText(url) componentsSeparatedByString:@"?"] firstObject] hasSuffix:@"/ent/fandom/join/"];
}
static NSDictionary *FCForm(NSString *s) {
 if(!s.length)return @{};if(s.length>256*1024)return nil;NSMutableDictionary *out=[NSMutableDictionary new];
 for(NSString *pair in [s componentsSeparatedByString:@"&"]) { NSArray *a=[pair componentsSeparatedByString:@"="];if(a.count!=2)return nil;
 NSString *k=[[a[0] stringByReplacingOccurrencesOfString:@"+" withString:@" "] stringByRemovingPercentEncoding],*v=[[a[1] stringByReplacingOccurrencesOfString:@"+" withString:@" "] stringByRemovingPercentEncoding];
 if(!k.length || !v || out[k])return nil;out[k]=v;if(out.count>160)return nil; }return out;
}
NSDictionary *DY778FCBody(id raw) {
 if([raw isKindOfClass:NSDictionary.class])return raw;
 if([raw isKindOfClass:NSArray.class]) { for(id item in raw) {NSDictionary *d=DY778FCBody(item);if(d.count)return d;}return @{}; }
 NSData *data=[raw isKindOfClass:NSData.class] ? raw : [raw isKindOfClass:NSString.class] ? [raw dataUsingEncoding:NSUTF8StringEncoding] : nil;
 if(!data.length || data.length>2*1024*1024)return @{};id d=[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];return [d isKindOfClass:NSDictionary.class] ? d : @{};
}
NSDictionary *DY778FCParameters(id url,id raw) {
 NSURLComponents *c=FCURL(url);if(!c)return @{};NSMutableDictionary *p=[FCForm(c.percentEncodedQuery) mutableCopy];if(!p)return @{};
 NSDictionary *body=[raw isKindOfClass:NSDictionary.class] ? raw : DY778FCBody(raw);
 if(!body.count) { NSString *s=[raw isKindOfClass:NSString.class] ? raw : [raw isKindOfClass:NSData.class] && [raw length]<=256*1024 ? [[NSString alloc] initWithData:raw encoding:NSUTF8StringEncoding] : nil;body=FCForm(s);if(!body || (raw && !s && ![raw isKindOfClass:NSDictionary.class]))return @{}; }
 for(id key in body) { if(![key isKindOfClass:NSString.class] || [key length]>80 || p.count>160) return @{};if(p[key] && ![FCText(p[key]) isEqual:FCText(body[key])]) return @{};p[key]=body[key]; }return p;
}

static NSArray *FCAnchorAvatarURLs(NSDictionary *anchor) {
    NSMutableOrderedSet *urls = [NSMutableOrderedSet orderedSet];
    for (NSString *key in @[@"avatar_thumb", @"avatarThumb", @"avatar_medium", @"avatarMedium", @"avatar_large", @"avatarLarge"]) {
        id value = anchor[key];
        if ([value isKindOfClass:NSDictionary.class]) value = value[@"url_list"] ?: value[@"URLListArray"];
        NSArray *list = [value isKindOfClass:NSArray.class] ? value : value ? @[value] : @[];
        for (NSUInteger i = 0; i < MIN(list.count, 8u); i++) {
            NSString *text = list[i];
            if (![text isKindOfClass:NSString.class] || !text.length || text.length > 2048) continue;
            NSURLComponents *parts = [NSURLComponents componentsWithString:text];
            if ([parts.scheme.lowercaseString isEqual:@"https"] && parts.host.length && !parts.user && !parts.password && parts.URL)
                [urls addObject:text];
            if (urls.count == 4) return urls.array;
        }
    }
    return urls.array;
}
static void FCRows(id obj,NSMutableDictionary *rows,BOOL membership,NSUInteger depth,NSUInteger *budget) {
 if(depth>12 || !*budget)return;(*budget)--;
 if([obj isKindOfClass:NSArray.class]) { for(id item in obj) {FCRows(item,rows,membership,depth+1,budget);if(!*budget)break;}return; }
 if(![obj isKindOfClass:NSDictionary.class])return;
 NSDictionary *d=obj;id anchor=d[@"anchor"] ?: d[@"anchor_info"] ?: d[@"anchorInfo"] ?: d[@"anchor_user"];if(![anchor isKindOfClass:NSDictionary.class])anchor=@{};
 NSString *uid=FCUID(d[@"anchor_id"] ?: d[@"anchorId"] ?: anchor[@"id_str"] ?: anchor[@"idStr"] ?: anchor[@"uid"] ?: anchor[@"id"]);
 NSDictionary *club=[d[@"userFansclubInfo"] isKindOfClass:NSDictionary.class] ? d[@"userFansclubInfo"] : [d[@"user_fansclub_info"] isKindOfClass:NSDictionary.class] ? d[@"user_fansclub_info"] : [d[@"fansclub_info"] isKindOfClass:NSDictionary.class] ? d[@"fansclub_info"] : [d[@"fans_club"] isKindOfClass:NSDictionary.class] ? d[@"fans_club"] : @{};

 NSDictionary *badge=[club[@"data"] isKindOfClass:NSDictionary.class]?club[@"data"]:club;
 NSString *badgeUID=FCUID(badge[@"anchor_id"] ?: badge[@"anchorId"]);
 if(badgeUID&&[FCText(badge[@"level"]) integerValue]>0&&(!uid||[uid isEqual:badgeUID]))uid=badgeUID;
 BOOL joined=membership || (badgeUID&&[uid isEqual:badgeUID]&&[FCText(badge[@"level"]) integerValue]>0) || FCTrue(d[@"is_joined"]) || FCTrue(d[@"has_medal"]) || [FCText(d[@"fansclub_level"] ?: d[@"medal_level"] ?: club[@"level"]) integerValue]>0;
 if(uid && joined && rows.count<1000) { NSString *name=FCText(d[@"anchor_name"] ?: anchor[@"nickname"] ?: d[@"nickname"]);if(name.length>120)name=[name substringToIndex:120];NSMutableDictionary *row=[@{@"uid":uid,@"name":name.length ? name : [@"主播 " stringByAppendingString:uid]} mutableCopy];
    NSString *anchorUID=FCUID(anchor[@"id_str"] ?: anchor[@"idStr"] ?: anchor[@"uid"] ?: anchor[@"id"]);
    NSString *profileUID=FCUID(d[@"id_str"] ?: d[@"uid"] ?: d[@"id"]);
    NSDictionary *owner=[uid isEqual:anchorUID] ? anchor : [uid isEqual:profileUID] ? d : nil;
    NSArray *urls=FCAnchorAvatarURLs(owner);
    if(urls.count)row[@"avatarURLs"]=urls;
    else if(rows[uid][@"avatarURLs"])row[@"avatarURLs"]=rows[uid][@"avatarURLs"];
    rows[uid]=row; }
 for(id k in d) { if(![k isKindOfClass:NSString.class] || [k isEqual:@"user_auto_light_up_list"] || [k isEqual:@"userAutoLightUpList"] || [k isEqual:@"userAutoLightUpListArray"])continue;
 BOOL members=[@[@"joined_fansclub_list",@"joined_fans_club_list",@"my_fansclub_list",@"my_fans_club_list",@"medal_list"] containsObject:k];
 FCRows(d[k],rows,membership||members,depth+1,budget);if(!*budget)break; }
}
NSArray *DY778FCRoster(id body) { NSMutableDictionary *rows=[NSMutableDictionary new];NSUInteger budget=4096;FCRows(DY778FCBusinessBody(body),rows,NO,0,&budget);for(NSDictionary *row in DY778FCManagementPage(body)[@"entries"])rows[row[@"uid"]]=row;return [[rows allValues] sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"uid"] compare:b[@"uid"]];}]; }

NSDictionary *DY778FCBusinessBody(id body) {
 NSDictionary *d=DY778FCBody(body);
 for(NSUInteger i=0;i<6;i++) {
  if(d[@"status_code"] || d[@"statusCode"])return d;
  NSDictionary *next=DY778FCBody(d[@"response"] ?: d[@"raw"] ?: d[@"data"]);
  if(!next.count)return d;d=next;
 }return @{};
}
static NSDictionary *FCData(id body) {NSDictionary *d=DY778FCBusinessBody(body);id data=d[@"data"] ?: d[@"data_p"];return [data isKindOfClass:NSDictionary.class]?data:d;}
static BOOL FCNumber(id v) {return [v isKindOfClass:NSNumber.class] && isfinite([v doubleValue]);}
static BOOL FCHasStatus(NSDictionary *d) {return d[@"status_code"] || d[@"statusCode"];}
static BOOL FCOk(NSDictionary *d) {
 return FCHasStatus(d) && (!d[@"status_code"] || [FCText(d[@"status_code"]) isEqual:@"0"]) &&
        (!d[@"statusCode"] || [FCText(d[@"statusCode"]) isEqual:@"0"]);
}
static double FCSeconds(id value) {
 double timestamp=[FCText(value) doubleValue];
 return timestamp>=1e12 ? timestamp/1000. : timestamp;
}
BOOL DY778FCSucceeded(id body) {
 NSDictionary *root=DY778FCBusinessBody(body),*data=FCData(root),*receipt=DY778FCBody(data[@"qiandao_text"] ?: data[@"qiandaoText"]);
 return FCOk(root) && (!FCHasStatus(data) || FCOk(data)) && FCNumber(receipt[@"timestamp"]) && [receipt[@"timestamp"] doubleValue]>0 && (!receipt[@"continues_sign_days"] || (FCNumber(receipt[@"continues_sign_days"]) && [receipt[@"continues_sign_days"] doubleValue]>=0));
}
static void FCStates(id obj,NSMutableArray *out,NSString *path,NSUInteger depth,NSUInteger *budget) {
 if(depth>10 || !*budget || out.count>=100)return;(*budget)--;
 if([obj isKindOfClass:NSArray.class]) {NSUInteger i=0;for(id v in obj){FCStates(v,out,[path stringByAppendingFormat:@"[%lu]",(unsigned long)i++],depth+1,budget);if(!*budget || out.count>=100)break;}return;}
 if(![obj isKindOfClass:NSDictionary.class])return;
 NSMutableDictionary *row=[NSMutableDictionary new];for(NSString *key in @[@"business_type",@"join_type",@"action",@"type",@"year",@"month",@"timestamp",@"continues_sign_days",@"query_end_date",@"current_streak",@"fansclub_status",@"fans_level",@"disable_send_gift",@"status_code",@"code",@"day",@"date",@"today",@"is_today",@"checked",@"is_checked",@"is_signed",@"is_checked_in",@"check_in_success",@"checkin_success",@"already_checked_in",@"today_checked",@"check_in_status",@"sign_status",@"has_checked_in",@"hasCheckedIn",@"check_in_mode",@"checkInMode"]) {
 id v=obj[key];NSString *s=FCText(v);if(s.length && s.length<=24 && [s rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789-/: truefals"] invertedSet]].location==NSNotFound) row[key]=s;
 }if(row.count){row[@"path"]=path;[out addObject:row];}
 for(id k in obj)if([k isKindOfClass:NSString.class] && [k length]<=64 && [k rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_"] invertedSet]].location==NSNotFound){FCStates(obj[k],out,[path stringByAppendingFormat:@".%@",k],depth+1,budget);if(!*budget || out.count>=100)break;}
}
NSDictionary *DY778FCState(id body) {NSMutableArray *rows=[NSMutableArray new];NSUInteger budget=4096;FCStates(DY778FCBody(body),rows,@"$",0,&budget);return @{@"calendar_states":rows,@"explicit_success":@(DY778FCSucceeded(body)),@"roster_count":@(DY778FCRoster(body).count)};}

NSDictionary *DY778FCOfficialProtocol(NSString *anchor) {
 if(!FCUID(anchor))return nil;
 return @{@"version":@2,@"anchor":anchor,@"url":@"https://fandom.starplaylet.com/ent/fandom/join/",@"method":@"POST",@"parameters":@{@"fandom_id":anchor,@"business_id":anchor,@"business_type":@4,@"join_type":@3,@"action":@1},@"dates":@{},@"source":@"official_lynx_ql"};
}
NSDictionary *DY778FCRequest(NSDictionary *protocol,NSString *anchor,NSDate *date) {
 NSDictionary *official=DY778FCOfficialProtocol(anchor);
 if(!official || ![protocol isKindOfClass:NSDictionary.class] || ![protocol[@"version"] isEqual:@2] || ![protocol[@"anchor"] isEqual:anchor] || ![protocol[@"url"] isEqual:official[@"url"]] || ![protocol[@"method"] isEqual:@"POST"] || ![protocol[@"parameters"] isEqual:official[@"parameters"]])return nil;
 return @{@"url":official[@"url"],@"method":@"POST",@"parameters":official[@"parameters"]};
}
NSDictionary *DY778FCCalendarRequest(NSString *anchor,NSDate *date) {
 if(!FCUID(anchor)||!date)return nil;
 return @{@"url":@"https://fandom.starplaylet.com/ent/fandom/user/calendar/",@"method":@"GET",@"parameters":@{@"business_id":anchor,@"business_type":@4}};
}
NSDictionary *DY778FCTemplate(id url,NSString *method,NSDictionary *parameters,id body,NSDate *date) {
 if(!DY778FCSubmission(url,method)||!DY778FCSucceeded(body))return nil;
 NSString *anchor=FCUID(parameters[@"business_id"]);NSDictionary *official=DY778FCOfficialProtocol(anchor);
 if(!official||parameters.count!=5)return nil;
 for(NSString *key in official[@"parameters"])if(![FCText(parameters[key]) isEqual:FCText(official[@"parameters"][key])])return nil;
 NSDictionary *data=FCData(body);if(data[@"businessId"]&&![FCUID(data[@"businessId"]) isEqual:anchor])return nil;
 if(data[@"business_id"]&&![FCUID(data[@"business_id"]) isEqual:anchor])return nil;
 NSDate *stamp=[NSDate dateWithTimeIntervalSince1970:FCSeconds(DY778FCBody(data[@"qiandao_text"] ?: data[@"qiandaoText"])[@"timestamp"])];
 if(![DY778FCDay(stamp) isEqual:DY778FCDay(date)])return nil;
 NSMutableDictionary *result=[official mutableCopy];result[@"verified_day"]=DY778FCDay(date);return result;
}
static BOOL FCReadMonthSignedDays(id value, NSUInteger *count) {
 if ([value isKindOfClass:[@YES class]]) return NO;
 NSString *text=FCText(value);
 NSInteger number=text.integerValue;
 if (!text.length || text.length>2 || number<0 || number>31 || ![text isEqual:@(number).stringValue]) return NO;
 *count=(NSUInteger)number;
 return YES;
}

NSDictionary *DY778FCCalendarState(id body,NSString *anchor,NSDate *date) {
 NSDictionary *root=DY778FCBusinessBody(body),*d=FCData(root);
 NSDictionary *unknown=@{@"state":@"unknown",@"reason":@"calendar_unverified"};
 if(!FCUID(anchor)||!date||!FCOk(root)|| (FCHasStatus(d)&&!FCOk(d)))return unknown;
 if((d[@"businessId"]&&![FCUID(d[@"businessId"]) isEqual:anchor]) || (d[@"businessType"]&&![FCText(d[@"businessType"]) isEqual:@"4"]))return unknown;
 if((d[@"business_id"]&&![FCUID(d[@"business_id"]) isEqual:anchor]) || (d[@"business_type"]&&![FCText(d[@"business_type"]) isEqual:@"4"]))return unknown;
 NSString *today=DY778FCDay(date);NSDictionary *extra=DY778FCBody(d[@"extra"]);
 if(extra[@"now"]){double now=FCSeconds(extra[@"now"]);if(now<=0||!isfinite(now)||![DY778FCDay([NSDate dateWithTimeIntervalSince1970:now]) isEqual:today])return unknown;}

 id endDate=d[@"query_end_date"] ?: d[@"queryEndDate"];
 if(endDate){double start=FCSeconds(endDate);if(start<=0||!isfinite(start)||[DY778FCDay([NSDate dateWithTimeIntervalSince1970:start]) compare:today]==NSOrderedDescending)return unknown;}
 NSArray *months=d[@"months"] ?: d[@"monthsArray"];if(![months isKindOfClass:NSArray.class])return unknown;if(!months||months.count>24)return unknown;
 NSDateComponents *parts=[NSCalendar.currentCalendar components:NSCalendarUnitYear|NSCalendarUnitMonth fromDate:date];
 NSDictionary *month=nil;for(id row in months){if(![row isKindOfClass:NSDictionary.class])return unknown;
 NSInteger year=[FCText(row[@"year"]) integerValue];if(!row[@"year"])year=endDate ? [[NSCalendar currentCalendar] component:NSCalendarUnitYear fromDate:[NSDate dateWithTimeIntervalSince1970:FCSeconds(endDate)]] : parts.year;
 if(year==parts.year&&[FCText(row[@"month"]) integerValue]==parts.month){if(month)return unknown;month=row;}}
 id total=month[@"month_signed_days"], detail=month[@"days"] ?: month[@"daysArray"];
 id modernTotal=month[@"monthSignedDays"];
 if (total && modernTotal && ![FCText(total) isEqual:FCText(modernTotal)]) return unknown;
 total=total ?: modernTotal;
 NSUInteger expected=0, signedCount=0;
 if (total && !FCReadMonthSignedDays(total,&expected)) return unknown;
 if ((!detail || detail==NSNull.null) && total && expected==0 &&
     [FCText(month[@"year"]) isEqual:@(parts.year).stringValue] &&
     [FCText(month[@"month"]) isEqual:@(parts.month).stringValue]) detail=@[];
 if (![detail isKindOfClass:NSArray.class] || [detail count]>31) return unknown;
 NSArray *days=detail;
 NSMutableSet *seen=[NSMutableSet new];BOOL signedToday=NO;
 for(id row in days){if(![row isKindOfClass:NSDictionary.class])return unknown;
 double stamp=FCSeconds(row[@"date"]);if(stamp<=0||!isfinite(stamp)||![@[@"0",@"1",@"2"] containsObject:FCText(row[@"type"])?:@""])return unknown;
 NSDate *day=[NSDate dateWithTimeIntervalSince1970:stamp];NSDateComponents *ym=[NSCalendar.currentCalendar components:NSCalendarUnitYear|NSCalendarUnitMonth fromDate:day];NSString *key=DY778FCDay(day);
 if(ym.year!=parts.year||ym.month!=parts.month||[seen containsObject:key])return unknown;[seen addObject:key];
 if([FCText(row[@"type"]) integerValue]>0){signedCount++;if([key isEqual:today])signedToday=YES;}
 }
 if(total && signedCount!=expected)return unknown;
 if(signedToday)return @{@"state":@"already",@"reason":@"calendar_today_signed"};
 id biz=d[@"biz_extra"] ?: d[@"bizExtra"];
 if([biz isKindOfClass:NSString.class]) {
  NSString *text=[biz stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  if(text.length>256*1024)return unknown;
  biz=text.length ? [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL] : @{};
  if(!biz)return unknown;
 }
 if(biz && ![biz isKindOfClass:NSDictionary.class])return unknown;
 if(!biz)biz=@{};

 for(NSDictionary *source in @[d,biz]) {
  NSDictionary *task=DY778FCBody(source[@"clubCheckInTask"] ?: source[@"club_check_in_task"]);
  NSDictionary *guide=DY778FCBody(task[@"guidance"]);
  NSDictionary *user=DY778FCBody(guide[@"userCheckInInfo"] ?: guide[@"user_check_in_info"]);
  for(NSDictionary *flags in @[source,task,guide,user]){
   if(FCTrue(flags[@"hasCheckedIn"]) || FCTrue(flags[@"has_checked_in"]))return @{@"state":@"already",@"reason":@"club_checked_in"};
  for(NSString *key in @[@"disable_today_sign",@"disableTodaySign",@"need_gift",@"needGift",@"require_gift",@"requireGift",@"requires_gift",@"requiresGift",@"onTodayGiftCheckIn",@"on_today_gift_check_in"])
   if(flags[key]&&![@[@0,@"0",@"false"] containsObject:flags[key]])return @{@"state":@"blocked",@"reason":@"calendar_requires_gift_or_disabled"};
  for(NSString *key in @[@"can_check_in",@"canCheckIn",@"can_sign_today",@"canSignToday"])
   if(flags[key]&&!FCTrue(flags[key]))return @{@"state":@"blocked",@"reason":@"calendar_sign_disabled"};
  }
 }
 return @{@"state":@"eligible",@"reason":@"official_today_unchecked"};
}
NSDictionary *DY778FCFreeContext(id schema) {
 NSString *s=[schema isKindOfClass:NSURL.class]?[schema absoluteString]:FCText(schema);if(!s.length||s.length>16384)return nil;
 NSURLComponents *c=[NSURLComponents componentsWithString:s];if(![c.scheme.lowercaseString isEqual:@"https"]||c.user.length||c.password.length||(c.port&&c.port.integerValue!=443)||c.fragment.length||[c.percentEncodedPath containsString:@"%"]||[c.path containsString:@".."])return nil;
 if(![c.host.lowercaseString isEqual:@"lf-webcast-gr-sourcecdn.bytegecko.com"]||![c.path isEqual:@"/obj/byte-gurd-source-gr/webcast/mono/lynx/starfans_lynx_douyin/pages/anchor_social_calendar/template.js"])return nil;
 NSMutableDictionary *q=[NSMutableDictionary new];for(NSURLQueryItem *item in c.queryItems){if(q[item.name])return nil;q[item.name]=item.value?:@"";}
 NSString *anchor=FCUID(q[@"anchor_id"]);if(!anchor)return nil;
 return @{@"anchor":anchor,@"free_today":@([q[@"disable_send_gift"] isEqual:@"1"]),@"source":@"official_calendar_page"};
}
NSArray *DY778FCDue(NSDictionary *plan,NSDate *date,BOOL active) {
 if(!active||![plan[@"enabled"] boolValue])return @[];NSInteger scheduled=[plan[@"minutes"] integerValue];if(scheduled<0||scheduled>=1440)return @[];
 NSDateComponents *now=[NSCalendar.currentCalendar components:NSCalendarUnitHour|NSCalendarUnitMinute fromDate:date];if(now.hour*60+now.minute<scheduled)return @[];
 NSMutableSet *members=[NSMutableSet new];for(id row in plan[@"entries"])if([row isKindOfClass:NSDictionary.class]&&FCUID(row[@"uid"]))[members addObject:row[@"uid"]];
 NSString *day=DY778FCDay(date);NSMutableArray *out=[NSMutableArray new];NSMutableSet *seen=[NSMutableSet new];
 for(id uid in plan[@"selected"]){if(!FCUID(uid)||![members containsObject:uid]||[seen containsObject:uid])continue;[seen addObject:uid];
 NSDictionary *result=[plan[@"results"][uid] isKindOfClass:NSDictionary.class]?plan[@"results"][uid]:@{};
 if([result[@"day"] isEqual:day]) {

  BOOL oldReadFailure=[result[@"state"] isEqual:@"skipped"] && [result[@"message"] isEqual:@"无法核验官方今日日历，今日未提交"];
  if(!oldReadFailure && [@[@"success",@"skipped",@"unconfirmed"] containsObject:result[@"state"]?:@""])continue;
  if([result[@"state"] isEqual:@"calendar_retry"] && [result[@"retry_after"] doubleValue]>date.timeIntervalSince1970)continue;
 }
 if([plan[@"attempts"][uid] isEqual:day])continue;
 [out addObject:uid];if(out.count>=1000)break;
 }return out;
}

NSDictionary *DY778FCManagementPage(id body) {
 NSDictionary *root=DY778FCBusinessBody(body),*data=FCData(root);id list=data[@"user_auto_light_up_list"] ?: data[@"userAutoLightUpList"] ?: data[@"userAutoLightUpListArray"],more=data[@"has_more"] ?: data[@"hasMore"];
 if(!FCOk(root)||(FCHasStatus(data)&&!FCOk(data))||![list isKindOfClass:NSArray.class]||[list count]>200||![@[@0,@1,@"0",@"1"] containsObject:more?:NSNull.null])return nil;
 NSMutableArray *entries=[NSMutableArray new],*revoked=[NSMutableArray new];BOOL membershipComplete=YES;
 for(id item in list){if(![item isKindOfClass:NSDictionary.class])return nil;
  NSDictionary *anchor=DY778FCBody(item[@"anchor_info"] ?: item[@"anchorInfo"]),*club=DY778FCBody(item[@"user_fansclub_info"] ?: item[@"userFansclubInfo"]);
  NSString *uid=FCUID(anchor[@"id_str"] ?: anchor[@"idStr"]),*levelText=FCText(club[@"level"]),*status=FCText(club[@"status"]);

  if(!uid || (anchor[@"idStr"]&&![FCUID(anchor[@"idStr"]) isEqual:uid]) || (club[@"anchorId"]&&![FCUID(club[@"anchorId"]) isEqual:uid]) || (club[@"anchor_id"]&&![FCUID(club[@"anchor_id"]) isEqual:uid]) || ![@[@"0",@"1",@"2",@"20"] containsObject:status?:@""]){membershipComplete=NO;continue;}
  if([@[@"0",@"20"] containsObject:status]){[revoked addObject:uid];continue;}
  if(!levelText.length || [levelText rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet].location!=NSNotFound){membershipComplete=NO;continue;}
  NSInteger level=levelText.integerValue;
  if(level<=0){[revoked addObject:uid];continue;}
  NSString *name=FCText(anchor[@"nickname"]);if(name.length>120)name=[name substringToIndex:120];
  NSMutableDictionary *row=[@{@"uid":uid,@"name":name.length?name:[@"主播 " stringByAppendingString:uid],@"level":@(level),@"lamp_status":status,@"source":@"official_management_list"} mutableCopy];
  NSArray *urls=FCAnchorAvatarURLs(anchor);
  if(urls.count)row[@"avatarURLs"]=urls;
  [entries addObject:row];
 }
 return @{@"entries":entries,@"revoked":revoked,@"membership_complete":@(membershipComplete),@"received_count":@([list count]),@"has_more":@(FCTrue(more))};
}
NSArray *DY778FCVisibleMembers(NSArray *entries,NSArray *selected,NSString *query) {
 NSSet *chosen=[NSSet setWithArray:selected ?: @[]];
 NSMutableArray *visible=[NSMutableArray new];
 for(NSDictionary *entry in entries){
  if(![entry isKindOfClass:NSDictionary.class] || !FCUID(entry[@"uid"]))continue;
  NSString *name=FCText(entry[@"name"]) ?: @"", *uid=FCText(entry[@"uid"]);
  if(!query.length || [name rangeOfString:query options:NSCaseInsensitiveSearch].location!=NSNotFound || [uid containsString:query])[visible addObject:entry];
 }
 return [visible sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){
  BOOL first=[chosen containsObject:a[@"uid"]], second=[chosen containsObject:b[@"uid"]];
  if(first!=second)return first ? NSOrderedAscending : NSOrderedDescending;
  NSInteger lhs=[a[@"level"] integerValue], rhs=[b[@"level"] integerValue];
  if(lhs!=rhs)return lhs>rhs ? NSOrderedAscending : NSOrderedDescending;
  return [a[@"uid"] compare:b[@"uid"]];
 }];
}
NSString *DY778FCMemberDisplayDetail(NSDictionary *entry) {
 if(![entry isKindOfClass:NSDictionary.class])return @"";
 NSMutableArray *parts=[NSMutableArray new];
 NSInteger level=[entry[@"level"] integerValue];if(level>0)[parts addObject:[NSString stringWithFormat:@"灯牌 Lv.%ld",(long)level]];
 NSString *status=FCText(entry[@"lamp_status"]);
 if([status isEqual:@"1"])[parts addObject:@"已点亮"];
 else if([status isEqual:@"2"])[parts addObject:@"已熄灭"];
 NSString *uid=FCUID(entry[@"uid"]);if(uid)[parts addObject:[NSString stringWithFormat:@"UID %@",uid]];
 return [parts componentsJoinedByString:@" · "];
}
BOOL DY778FCRosterURL(id url) {
 NSURLComponents *c=FCURL(url);if(![c.host.lowercaseString isEqual:@"webcast.amemv.com"])return NO;
 NSString *p=c.path;if(![p hasSuffix:@"/"])p=[p stringByAppendingString:@"/"];
 return [@[@"/webcast/user/profile/",@"/webcast/fansclub/user_auto_light_up_list/"] containsObject:p];
}
