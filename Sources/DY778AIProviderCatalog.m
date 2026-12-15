// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778AIComment.h"
#import <math.h>

typedef void (^DY778AIBalanceReply)(NSString *balance, NSString *error);

static NSURL *ServiceURL(NSURL *endpoint, NSString *route, BOOL serviceRoot) {
    NSString *absolute=endpoint.absoluteString;
    NSString *suffix=@"/chat/completions";
    if (![absolute hasSuffix:suffix]) return nil;
    NSString *base=[absolute substringToIndex:absolute.length-suffix.length];
    if (serviceRoot && [endpoint.path hasSuffix:@"/v1/chat/completions"] && [base hasSuffix:@"/v1"])
        base=[base substringToIndex:base.length-3];
    return [NSURL URLWithString:[base stringByAppendingFormat:@"/%@",route]];
}

static NSString *HTTPFailure(NSInteger status, NSError *error) {
    if (error) return @"连接服务失败，请检查网络和服务地址";
    if (status==401 || status==403) return [NSString stringWithFormat:@"服务返回 HTTP %ld，请检查 API 密钥及其读取权限",(long)status];
    if (status==429) return @"服务请求过于频繁，请稍后重试";
    return [NSString stringWithFormat:@"服务返回 HTTP %ld",(long)status];
}

static BOOL ValidResponse(id json) {
    if (![json isKindOfClass:NSDictionary.class]) return NO;
    return (!json[@"error"] || [json[@"error"] isEqual:NSNull.null]) && ![json[@"success"] isEqual:@NO];
}

static NSArray<NSString *> *ModelIDs(id json) {
    id rows=json;
    if (ValidResponse(json)) rows=json[@"data"] ?: json[@"models"];
    if (![rows isKindOfClass:NSArray.class]) return nil;
    NSMutableSet *ids=[NSMutableSet new];
    for (id row in rows) {
        id name=[row isKindOfClass:NSDictionary.class] ? row[@"id"] : row;
        if (![name isKindOfClass:NSString.class]) continue;
        name=[name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if ([name length] && [name length]<=200 && [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location==NSNotFound)
            [ids addObject:name];
    }
    return [ids.allObjects sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

void DY778AIFetchModels(NSURL *endpoint, NSString *key, void (^completion)(NSArray<NSString *> *,NSString *)) {
    if (!completion) return;
    endpoint=DY778AIEndpoint(endpoint.absoluteString);
    if (!endpoint) {
        dispatch_async(dispatch_get_main_queue(),^{completion(nil,@"请先填写有效的服务地址");});
        return;
    }
    DY778AIReadService(ServiceURL(endpoint,@"models",NO),key,8*1024*1024,^(id json,NSInteger status,NSError *error) {
        NSArray *models=nil;
        NSString *message=nil;
        if (error || status<200 || status>=300) {
            if (!error && (status==404 || status==405 || status==501)) message=@"此服务未开放模型列表，可手动填写模型 ID";
            else message=HTTPFailure(status,error);
        } else {
            models=ModelIDs(json);
            if (!models.count) message=models ? @"此密钥的模型列表为空，可手动填写模型 ID" : @"服务未返回可识别的模型列表，可手动填写模型 ID";
        }
        dispatch_async(dispatch_get_main_queue(),^{completion(models,message);});
    });
}

static NSDecimalNumber *Amount(id value) {
    if ([value isKindOfClass:[@YES class]]) return nil;
    NSString *text=[value isKindOfClass:NSNumber.class] ? [value stringValue] : value;
    if (![text isKindOfClass:NSString.class] || !text.length || text.length>60) return nil;

    NSScanner *scanner=[NSScanner scannerWithString:text];
    scanner.charactersToBeSkipped=nil;
    double number=0;
    if (![scanner scanDouble:&number] || !scanner.isAtEnd || !isfinite(number) || fabs(number)>1e24 ||
        (number!=0 && fabs(number)<1e-24)) return nil;
    if ([text rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"-+0123456789.eE"] invertedSet]].location!=NSNotFound) return nil;
    NSRange exponent=[text rangeOfString:@"e" options:NSCaseInsensitiveSearch];
    if (exponent.location!=NSNotFound) {
        NSInteger power=[[text substringFromIndex:NSMaxRange(exponent)] integerValue];
        if (power>48 || power< -48) return nil;
    }
    NSDecimalNumber *decimal=[NSDecimalNumber decimalNumberWithString:text locale:@{NSLocaleDecimalSeparator:@"."}];
    return [decimal isEqual:NSDecimalNumber.notANumber] ? nil : decimal;
}

static NSString *Currency(id value) {
    if (![value isKindOfClass:NSString.class] || [value length]!=3) return nil;
    NSString *upper=[value uppercaseString];
    NSCharacterSet *letters=[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZ"];
    return [upper rangeOfCharacterFromSet:letters.invertedSet].location==NSNotFound ? upper : nil;
}

static NSString *QuotaText(NSDecimalNumber *points, NSDictionary *site) {
    if ([site[@"quota_display_type"] isEqual:@"TOKENS"])
        return [NSString stringWithFormat:@"%@ Tokens",points.stringValue];
    NSDecimalNumber *unit=Amount(site[@"quota_per_unit"]);
    NSString *currency=Currency(site[@"quota_display_type"]);
    NSDecimalNumber *rate=[currency isEqual:@"USD"] ? NSDecimalNumber.one : [currency isEqual:@"CNY"] ? Amount(site[@"usd_exchange_rate"]) : nil;
    if ([site[@"quota_display_type"] isEqual:@"CUSTOM"]) {
        id symbol=site[@"custom_currency_symbol"];
        if ([symbol isKindOfClass:NSString.class] && [symbol length] && [symbol length]<=8 &&
            [symbol rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location==NSNotFound) {
            currency=symbol;
            rate=Amount(site[@"custom_currency_exchange_rate"]);
        }
    }
    if (unit && rate && unit.doubleValue>0 && rate.doubleValue>0) {
        NSDecimalNumberHandler *round=[NSDecimalNumberHandler decimalNumberHandlerWithRoundingMode:NSRoundPlain scale:8
            raiseOnExactness:NO raiseOnOverflow:NO raiseOnUnderflow:NO raiseOnDivideByZero:NO];
        NSDecimalNumber *money=[[points decimalNumberByMultiplyingBy:rate] decimalNumberByDividingBy:unit withBehavior:round];
        if (![money isEqual:NSDecimalNumber.notANumber] && (money.doubleValue!=0 || points.doubleValue==0))
            return [NSString stringWithFormat:@"%@ %@",money.stringValue,currency];
    }
    return [NSString stringWithFormat:@"%@ 额度点",points.stringValue];
}

static NSDecimalNumber *AccountQuota(NSDictionary *data) {
    id quota=data[@"user_quota"];
    return Amount([quota isKindOfClass:NSDictionary.class] ? quota[@"total_available"] : quota);
}

static NSString *TokenBalance(NSDictionary *data, NSDictionary *site) {
    if (![data isKindOfClass:NSDictionary.class]) return nil;
    NSMutableArray *labels=[NSMutableArray new];
    NSDecimalNumber *account=AccountQuota(data),*remaining=Amount(data[@"total_available"]);
    if (account) [labels addObject:[@"账户余额 " stringByAppendingString:QuotaText(account,site)]];
    if ([data[@"unlimited_quota"] isEqual:@YES]) [labels addObject:@"令牌额度不限"];
    else if (remaining) [labels addObject:[@"令牌剩余 " stringByAppendingString:QuotaText(remaining,site)]];
    return labels.count ? [labels componentsJoinedByString:@" · "] : nil;
}

static NSString *ReportedBalance(NSString *route, NSDictionary *json) {
    if (!ValidResponse(json)) return nil;
    NSDictionary *data=[json[@"data"] isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
    NSDecimalNumber *amount=nil;
    NSString *unit=nil;
    if ([route isEqual:@"usage"]) {
        NSDictionary *usage=data ?: json;
        if (!ValidResponse(usage) || [usage[@"isValid"] isEqual:@NO] || [json[@"isValid"] isEqual:@NO]) return nil;
        NSDictionary *quota=[usage[@"quota"] isKindOfClass:NSDictionary.class] ? usage[@"quota"] : nil;
        amount=Amount(usage[@"remaining"]);
        NSDecimalNumber *limit=Amount(quota[@"limit"]), *used=Amount(quota[@"used"]);
        if ([amount isEqual:@(-1)]) {
            if (limit.doubleValue<=0) return @"套餐额度不限";
            amount=nil;
        }
        if (!amount && limit.doubleValue>0 && used && used.doubleValue>=0) {
            amount=[limit decimalNumberBySubtracting:used];
            if (amount.doubleValue<0) amount=NSDecimalNumber.zero;
        }
        if (amount.doubleValue<0) return nil;
        id label=usage[@"unit"] ?: quota[@"unit"];
        unit=Currency(label) ?: (label ? @"（站点单位）" : @"USD");
        return amount ? [NSString stringWithFormat:@"套餐剩余 %@ %@",amount.stringValue,unit] : nil;
    } else if ([route isEqual:@"user/balance"] && (json[@"balance"] || data[@"balance"])) {
        NSDictionary *account=json[@"balance"] ? json : data;
        if ([account[@"is_active"] isEqual:@NO] || [json[@"is_active"] isEqual:@NO]) return nil;
        amount=Amount(account[@"balance"]);
        unit=Currency(account[@"currency"]) ?: Currency(account[@"unit"]) ?: @"（站点单位）";
    } else if ([route isEqual:@"dashboard/billing/credit_grants"]) {
        amount=Amount(json[@"total_available"]);
        unit=Currency(json[@"currency"]) ?: @"（站点单位）";
    } else if ([route isEqual:@"credits"]) {
        NSDecimalNumber *credits=Amount(data[@"total_credits"]),*usage=Amount(data[@"total_usage"]);
        if (credits && usage) amount=[credits decimalNumberBySubtracting:usage];
        unit=@"积分";
    } else if ([route isEqual:@"key"]) {
        amount=Amount(data[@"limit_remaining"]);
        if (!amount && [data[@"limit"] isEqual:NSNull.null] && [data[@"limit_remaining"] isEqual:NSNull.null])
            return @"密钥额度不限，账户余额未公开";
        return amount ? [NSString stringWithFormat:@"密钥剩余 %@ 积分",amount.stringValue] : nil;
    } else if ([route isEqual:@"user/balance"] && [json[@"balance_infos"] isKindOfClass:NSArray.class]) {
        NSMutableArray *balances=[NSMutableArray new];
        for (id row in json[@"balance_infos"]) {
            if (![row isKindOfClass:NSDictionary.class]) continue;
            NSString *currency=Currency(row[@"currency"]);
            NSDecimalNumber *balance=Amount(row[@"total_balance"]);
            if (currency && balance) [balances addObject:[NSString stringWithFormat:@"%@ %@",balance.stringValue,currency]];
        }
        return balances.count ? [@"账户余额 " stringByAppendingString:[balances componentsJoinedByString:@" / "]] : nil;
    } else if ([route isEqual:@"user/info"]) {
        amount=Amount(data[@"totalBalance"]);
        unit=Currency(data[@"currency"]) ?: @"（站点单位）";
    }
    return amount ? [NSString stringWithFormat:@"剩余 %@ %@",amount.stringValue,unit] : nil;
}

static NSArray<NSString *> *BalanceRoutes(NSURL *endpoint) {
    NSString *host=endpoint.host.lowercaseString;
    if ([host isEqual:@"api.deepseek.com"]) return @[@"user/balance"];
    if ([host isEqual:@"openrouter.ai"]) return @[@"credits",@"key"];
    if ([host isEqual:@"api.siliconflow.cn"] || [host isEqual:@"api.siliconflow.com"]) return @[@"user/info"];
    if ([endpoint.path hasSuffix:@"/v1/chat/completions"])
        return @[@"api/usage/token/",@"v1/usage",@"dashboard/billing/credit_grants",@"v1/dashboard/billing/credit_grants",
                 @"user/balance",@"v1/user/balance",@"credits",@"dashboard/billing/subscription",@"v1/dashboard/billing/subscription"];
    return @[@"api/usage/token/",@"v1/usage",@"dashboard/billing/credit_grants",@"user/balance",@"credits",@"dashboard/billing/subscription"];
}

static void ReadTokenBalance(NSURL *endpoint, NSDictionary *data, DY778AIBalanceReply reply) {
    NSString *raw=TokenBalance(data,nil);
    DY778AIReadService(ServiceURL(endpoint,@"api/status",YES),nil,128*1024,^(id json,NSInteger status,NSError *error) {
        NSDictionary *site=!error && status==200 && ValidResponse(json) && [json[@"data"] isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
        reply(TokenBalance(data,site) ?: raw,nil);
    });
}

static void ReadBilledUsage(NSURL *usage, NSString *key, NSDecimalNumber *limit, DY778AIBalanceReply reply) {
    DY778AIReadService(usage,key,128*1024,^(id json,NSInteger status,NSError *error) {
        if (error || status<200 || status>=300) { reply(nil,HTTPFailure(status,error)); return; }
        NSDecimalNumber *used=ValidResponse(json) ? Amount(json[@"total_usage"]) : nil;
        if (!used || used.doubleValue<0) { reply(nil,@"站点返回了账单上限，但未提供累计用量"); return; }
        NSDecimalNumber *hundred=[NSDecimalNumber decimalNumberWithMantissa:100 exponent:0 isNegative:NO];
        NSDecimalNumber *remaining=[limit decimalNumberBySubtracting:[used decimalNumberByDividingBy:hundred]];
        reply([NSString stringWithFormat:@"账单估算剩余 %@（站点单位）",remaining.stringValue],nil);
    });
}

static void TryBalance(NSURL *endpoint, NSString *key, NSArray<NSString *> *routes, NSUInteger index,
                       NSInteger denied, DY778AIBalanceReply reply) {
    if (index==routes.count) {
        if (denied==403) reply(nil,@"余额查询被拒绝（HTTP 403），请核对站点的余额接口和密钥查询权限");
        else reply(nil,denied ? HTTPFailure(denied,nil) : @"此服务未提供可识别的余额接口，可到中转站账户页查看");
        return;
    }
    NSString *path=routes[index];
    BOOL serviceRoot=![@[@"credits",@"key",@"user/info"] containsObject:path];
    NSURL *url=ServiceURL(endpoint,path,serviceRoot);
    NSString *route=[path hasPrefix:@"v1/"] ? [path substringFromIndex:3] : path;
    DY778AIReadService(url,key,128*1024,^(id json, NSInteger status, NSError *error) {
        if (error || status==429 || (status>=500 && status!=501)) {
            reply(nil,HTTPFailure(status,error));
            return;
        }
        if (status>=200 && status<300 && ValidResponse(json)) {
            NSDictionary *data=[json[@"data"] isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
            if ([route isEqual:@"api/usage/token/"] && TokenBalance(data,nil)) {
                if (!AccountQuota(data) && [data[@"unlimited_quota"] isEqual:@YES]) reply(@"令牌额度不限，账户余额未公开",nil);
                else ReadTokenBalance(endpoint,data,reply);
                return;
            } else if ([route isEqual:@"dashboard/billing/subscription"] && [json[@"object"] isEqual:@"billing_subscription"]) {
                NSDecimalNumber *limit=Amount(json[@"hard_limit_usd"]);

                if ([limit isEqual:@100000000] && [Amount(json[@"system_hard_limit_usd"]) isEqual:limit]) {
                    reply(@"令牌额度不限，账户余额未公开",nil); return;
                }
                if (limit) {
                    NSString *usage=[path.stringByDeletingLastPathComponent stringByAppendingString:@"/usage"];
                    ReadBilledUsage(ServiceURL(endpoint,usage,YES),key,limit,reply); return;
                }
            } else {
                NSString *balance=ReportedBalance(route,json);
                if (balance) { reply(balance,nil); return; }
            }
        }
        NSInteger auth=denied ?: ((status==401 || status==403) ? status : 0);
        TryBalance(endpoint,key,routes,index+1,auth,reply);
    });
}

void DY778AIFetchBalance(NSURL *endpoint, NSString *key, DY778AIBalanceReply completion) {
    if (!completion) return;
    DY778AIBalanceReply finish=^(NSString *balance,NSString *error) {
        dispatch_async(dispatch_get_main_queue(),^{completion(balance,error);});
    };
    endpoint=DY778AIEndpoint(endpoint.absoluteString);
    if (!endpoint) { finish(nil,@"请先填写有效的服务地址"); return; }
    TryBalance(endpoint,key,BalanceRoutes(endpoint),0,0,finish);
}
