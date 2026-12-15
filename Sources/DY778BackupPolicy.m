// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778BackupPolicy.h"
#import "DY778BackupZip.h"
#import <sqlite3.h>
#import <math.h>
static BOOL BError(NSError **e,NSString *s){if(e)*e=[NSError errorWithDomain:@"DY778.Backup.Policy" code:1 userInfo:@{NSLocalizedDescriptionKey:s}];return NO;}
BOOL DY778BackupAccountID(id v){if(![v isKindOfClass:NSString.class]||![v length]||[v length]>40)return NO;for(NSUInteger i=0;i<[v length];i++)if([v characterAtIndex:i]<'0'||[v characterAtIndex:i]>'9')return NO;return ![v isEqual:@"0"];}
BOOL DY778BackupPreferenceAllowed(NSString *key){if(![key isKindOfClass:NSString.class]||!key.length||key.length>250)return NO;

    for (NSString *part in [key componentsSeparatedByString:@"."])
        if ([@[@"diagnostics",@"startupTrace"] containsObject:part]) return NO;
    if ([key isEqual:@"aiComment.key"] || [key isEqual:@"livePoints.completedDay"] || [key isEqual:@"redEnvelope.oneDiamondReservations.v1"]) return NO;
    NSString *s=key.lowercaseString;for(NSString *v in @[@"cookie",@"ttwid",@"token",@"credential",@"quota",@"permit",@"pendingoperation",@"authorization"] )if([s containsString:v])return NO;return ![s hasPrefix:@"ns"] && ![s hasPrefix:@"j."];}
static BOOL BValue(id v,NSUInteger depth,NSUInteger *nodes){if(depth>20||++*nodes>200000)return NO;if([v isKindOfClass:NSString.class])return [v length]<=2*1024*1024;if([v isKindOfClass:NSNumber.class])return isfinite([v doubleValue]);if([v isKindOfClass:NSData.class])return [v length]<=8*1024*1024;if([v isKindOfClass:NSDate.class])return YES;
    if([v isKindOfClass:NSArray.class]){if([v count]>50000)return NO;for(id x in v)if(!BValue(x,depth+1,nodes))return NO;return YES;}
    if([v isKindOfClass:NSDictionary.class]){if([v count]>50000)return NO;for(id k in v)if(![k isKindOfClass:NSString.class]||[k length]>512||!BValue(v[k],depth+1,nodes))return NO;return YES;}return NO;
}
NSDictionary *DY778BackupFilteredPreferences(NSDictionary *values){NSMutableDictionary *out=[NSMutableDictionary new];for(NSString *key in values)if(DY778BackupPreferenceAllowed(key))out[key]=values[key];return out;}
BOOL DY778BackupValidatePreferences(id values,NSError **error){NSUInteger nodes=0;if(![values isKindOfClass:NSDictionary.class]||[values count]>5000||!BValue(values,0,&nodes))return BError(error,@"备份配置格式或内容大小无效");for(NSString *key in values){if(!(DY778BackupPreferenceAllowed(key)))return BError(error,@"备份包含不允许导入的凭据、授权或次数状态，已拒绝还原");}return YES;}
BOOL DY778BackupEntryAllowed(NSString *name){if(!DY778BackupRelativePath(name))return NO;if([@[@"manifest.json",@"preferences.plist",@"stores/DY778/Recall/messages.sqlite",@"stores/DY778/EditHistory/history.sqlite"] containsObject:name])return YES;
    if([name hasPrefix:@"stores/DY778/LiveEntryIcons/"]) {
        NSString *leaf=name.lastPathComponent;
        return [name componentsSeparatedByString:@"/"].count==4 && leaf.length==36 && [[NSUUID alloc] initWithUUIDString:leaf]!=nil;
    }
    if([name hasPrefix:@"stores/DY778Radar/account-"] && [name hasSuffix:@".json"]){NSString *leaf=name.lastPathComponent;if([name componentsSeparatedByString:@"/"].count!=3 || leaf.length<=13 || ![leaf hasPrefix:@"account-"])return NO;NSString *uid=[leaf substringWithRange:NSMakeRange(8,leaf.length-13)];return DY778BackupAccountID(uid);}
    if([name hasPrefix:@"stores/DY778/Recall/Media/"]){NSArray *p=[name componentsSeparatedByString:@"/"];return p.count==6 && [p[4] length]==64 && [p[4] rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"] invertedSet]].location==NSNotFound;}return NO;
}
NSDictionary *DY778BackupMergePreferences(NSDictionary *current,NSDictionary *incoming){
    incoming=DY778BackupFilteredPreferences(incoming);
    NSMutableDictionary *out=[current mutableCopy]?:[NSMutableDictionary new];for(NSString *key in [out.allKeys copy])if(DY778BackupPreferenceAllowed(key))[out removeObjectForKey:key];
    for(NSString *key in current)if(([key hasPrefix:@"listClear.followExcluded."]||[key hasPrefix:@"listClear.followUncertain."])&&!incoming[key])out[key]=current[key];
    [out addEntriesFromDictionary:incoming];

    for(NSString *key in @[@"spark.settings",@"displayStats.accounts"]){if([incoming[key] isKindOfClass:NSDictionary.class]){NSMutableDictionary *m=[current[key] isKindOfClass:NSDictionary.class]?[current[key] mutableCopy]:[NSMutableDictionary new];[m addEntriesFromDictionary:incoming[key]];out[key]=m;}}
    return out;
}
static BOOL BOpen(NSURL *url,sqlite3 **db,BOOL write){if(!url)return NO;int rc=sqlite3_open_v2(url.path.UTF8String,db,write?(SQLITE_OPEN_READWRITE|SQLITE_OPEN_CREATE):SQLITE_OPEN_READONLY,NULL);if(rc!=SQLITE_OK){if(*db)sqlite3_close(*db);*db=NULL;return NO;}sqlite3_busy_timeout(*db,1000);sqlite3_exec(*db,"PRAGMA trusted_schema=OFF",NULL,NULL,NULL);return YES;}
BOOL DY778BackupDatabaseSnapshot(NSURL *source,NSURL *destination,NSError **error){sqlite3 *in=NULL,*out=NULL;if(!BOpen(source,&in,NO)||!BOpen(destination,&out,YES)){if(in)sqlite3_close(in);if(out)sqlite3_close(out);return BError(error,@"无法打开记录数据库进行一致性备份");}sqlite3_backup *b=sqlite3_backup_init(out,"main",in,"main");int rc=SQLITE_ERROR;if(b){unsigned waits=0;do{rc=sqlite3_backup_step(b,256);if(rc==SQLITE_BUSY||rc==SQLITE_LOCKED){sqlite3_sleep(25);waits++;}}while((rc==SQLITE_OK||rc==SQLITE_BUSY||rc==SQLITE_LOCKED)&&waits<80);int finish=sqlite3_backup_finish(b);if(finish!=SQLITE_OK)rc=finish;}sqlite3_close(out);sqlite3_close(in);return rc==SQLITE_DONE?YES:BError(error,@"记录数据库正忙，未生成不完整备份，请稍后重试");}
static NSDictionary *BTables(BOOL recall){return recall?@{
    @"messages":@"key TEXT PRIMARY KEY,account TEXT NOT NULL,conversation TEXT NOT NULL,message TEXT NOT NULL,created REAL NOT NULL,seen REAL NOT NULL,recalled INTEGER NOT NULL DEFAULT 0,recalled_at REAL NOT NULL DEFAULT 0,available INTEGER NOT NULL DEFAULT 0,payload BLOB NOT NULL,server_id TEXT NOT NULL DEFAULT '',hidden_notice INTEGER NOT NULL DEFAULT 0,has_media INTEGER NOT NULL DEFAULT 0",
    @"forgotten":@"key TEXT PRIMARY KEY,account TEXT NOT NULL,deleted REAL NOT NULL",@"recall_targets":@"account TEXT NOT NULL,conversation TEXT NOT NULL,message TEXT NOT NULL,recalled_at REAL NOT NULL,PRIMARY KEY(account,conversation,message)",@"profiles":@"key TEXT PRIMARY KEY,account TEXT NOT NULL,conversation TEXT NOT NULL,payload BLOB NOT NULL"}:@{
    @"edits":@"key TEXT PRIMARY KEY,account TEXT NOT NULL,conversation TEXT NOT NULL,server_id TEXT NOT NULL,created REAL NOT NULL,seen REAL NOT NULL,edited_at REAL NOT NULL,changes INTEGER NOT NULL,payload BLOB NOT NULL",@"forgotten":@"key TEXT PRIMARY KEY,account TEXT NOT NULL"};}
static NSArray *BColumns(NSString *table,BOOL recall){if([table isEqual:@"messages"])return @[@"key",@"account",@"conversation",@"message",@"created",@"seen",@"recalled",@"recalled_at",@"available",@"payload",@"server_id",@"hidden_notice",@"has_media"];if([table isEqual:@"edits"])return @[@"key",@"account",@"conversation",@"server_id",@"created",@"seen",@"edited_at",@"changes",@"payload"];if([table isEqual:@"profiles"])return @[@"key",@"account",@"conversation",@"payload"];if([table isEqual:@"recall_targets"])return @[@"account",@"conversation",@"message",@"recalled_at"];return recall?@[@"key",@"account",@"deleted"]:@[@"key",@"account"];}
static BOOL BCheckDB(sqlite3 *db,BOOL recall){
    sqlite3_stmt *s=NULL;BOOL ok=sqlite3_prepare_v2(db,"PRAGMA quick_check(1)",-1,&s,NULL)==SQLITE_OK && sqlite3_step(s)==SQLITE_ROW && !strcmp((const char *)sqlite3_column_text(s,0),"ok");sqlite3_finalize(s);if(!ok)return NO;
    s=NULL;if(sqlite3_prepare_v2(db,"SELECT name,type FROM sqlite_master WHERE type IN ('table','view')",-1,&s,NULL)!=SQLITE_OK)return NO;NSMutableSet *found=[NSMutableSet new];int rc;while((rc=sqlite3_step(s))==SQLITE_ROW){NSString *name=[NSString stringWithUTF8String:(const char *)sqlite3_column_text(s,0)],*type=[NSString stringWithUTF8String:(const char *)sqlite3_column_text(s,1)];if(![type isEqual:@"table"] || !BTables(recall)[name]){ok=NO;break;}[found addObject:name];}sqlite3_finalize(s);return ok && rc==SQLITE_DONE && found.count==BTables(recall).count;
}
NSArray *DY778BackupDatabaseAccounts(NSURL *source,BOOL recall,NSError **error){sqlite3 *db=NULL;if(!BOpen(source,&db,NO)||!BCheckDB(db,recall)){if(db)sqlite3_close(db);BError(error,@"记录数据库格式或完整性校验失败");return nil;}NSMutableSet *ids=[NSMutableSet new];BOOL ok=YES;
    for(NSString *table in BTables(recall)){sqlite3_stmt *s=NULL;NSString *q=[NSString stringWithFormat:@"SELECT DISTINCT account FROM %@",table];if(sqlite3_prepare_v2(db,q.UTF8String,-1,&s,NULL)!=SQLITE_OK){ok=NO;break;}int rc;while((rc=sqlite3_step(s))==SQLITE_ROW){const char *text=(const char *)sqlite3_column_text(s,0);NSString *uid=text?[NSString stringWithUTF8String:text]:nil;if(!DY778BackupAccountID(uid)){ok=NO;break;}[ids addObject:uid];}sqlite3_finalize(s);if(rc!=SQLITE_DONE)ok=NO;if(!ok)break;}
    sqlite3_close(db);if(!ok){BError(error,@"记录中的账号归属无效");return nil;}return ids.allObjects;
}
static BOOL BCopyRows(sqlite3 *in,sqlite3 *out,BOOL recall,NSSet *skip){
    if(!BCheckDB(in,recall))return NO;
    for(NSString *table in BTables(recall)){
        NSArray *columns=BColumns(table,recall);NSString *names=[columns componentsJoinedByString:@","];NSMutableArray *marks=[NSMutableArray new];for(__unused id c in columns)[marks addObject:@"?"];
        NSString *select=[NSString stringWithFormat:@"SELECT %@ FROM %@",names,table],*insert=[NSString stringWithFormat:@"INSERT INTO %@ (%@) VALUES(%@)",table,names,[marks componentsJoinedByString:@","]];sqlite3_stmt *r=NULL,*w=NULL;BOOL ok=sqlite3_prepare_v2(in,select.UTF8String,-1,&r,NULL)==SQLITE_OK && sqlite3_prepare_v2(out,insert.UTF8String,-1,&w,NULL)==SQLITE_OK;int rc=SQLITE_DONE;
        while(ok && (rc=sqlite3_step(r))==SQLITE_ROW){int a=(int)[columns indexOfObject:@"account"];const char *owner=(const char *)sqlite3_column_text(r,a);NSString *uid=owner?[NSString stringWithUTF8String:owner]:nil;if(!DY778BackupAccountID(uid)){ok=NO;break;}if([skip containsObject:uid])continue;
            for(NSUInteger i=0;i<columns.count;i++){if(sqlite3_column_bytes(r,(int)i)>16*1024*1024){ok=NO;break;}sqlite3_bind_value(w,(int)i+1,sqlite3_column_value(r,(int)i));}if(ok)ok=sqlite3_step(w)==SQLITE_DONE;sqlite3_reset(w);sqlite3_clear_bindings(w);
        }sqlite3_finalize(r);sqlite3_finalize(w);if(!ok||rc!=SQLITE_DONE)return NO;
    }return YES;
}
BOOL DY778BackupDatabaseMerge(NSURL *current,NSURL *incoming,NSURL *destination,BOOL recall,NSSet *replaceAccounts,NSError **error){
    sqlite3 *out=NULL,*in=NULL,*old=NULL;BOOL ok=BOpen(destination,&out,YES);if(ok)ok=sqlite3_exec(out,"BEGIN IMMEDIATE",NULL,NULL,NULL)==SQLITE_OK;
    if(ok)for(NSString *table in BTables(recall)){NSString *q=[NSString stringWithFormat:@"CREATE TABLE %@ (%@)",table,BTables(recall)[table]];if(sqlite3_exec(out,q.UTF8String,NULL,NULL,NULL)!=SQLITE_OK){ok=NO;break;}}
    if(ok && current && [NSFileManager.defaultManager fileExistsAtPath:current.path]){ok=BOpen(current,&old,NO) && BCopyRows(old,out,recall,replaceAccounts);}
    if(ok && incoming)ok=BOpen(incoming,&in,NO) && BCopyRows(in,out,recall,nil);
    if(out){if(sqlite3_exec(out,ok?"COMMIT":"ROLLBACK",NULL,NULL,NULL)!=SQLITE_OK)ok=NO;sqlite3_close(out);}if(in)sqlite3_close(in);if(old)sqlite3_close(old);return ok?YES:BError(error,@"记录校验或账号合并失败，原有数据未更改");
}

BOOL DY778BackupValidateIconFiles(NSDictionary *preferences,NSDictionary *files,NSError **error) {
    for (NSString *key in preferences) {
        if (![key hasPrefix:@"liveEntries.icon."] && ![@[@"comments.sortAsset.light",@"comments.sortAsset.dark",@"aiComment.icon"] containsObject:key]) continue;
        id value=preferences[key];
        if (![value isKindOfClass:NSString.class]) return BError(error,@"按钮图标配置无效");
        if (![value hasPrefix:@"asset:"]) continue;
        NSString *path=[@"stores/DY778/LiveEntryIcons/" stringByAppendingString:[value substringFromIndex:6]];
        if (!DY778BackupEntryAllowed(path) || ![files[path][@"size"] unsignedLongLongValue])
            return BError(error,@"备份缺少所选按钮的图标文件，请重新选择该图标后备份");
    }
    return YES;
}

NSDictionary *DY778BackupValidateManifest(NSDictionary *items,NSDictionary *defaults,NSError **error){
    NSData *raw=items[@"manifest.json"];if(raw.length>2*1024*1024){BError(error,@"备份清单过大");return nil;}id m=raw?[NSJSONSerialization JSONObjectWithData:raw options:0 error:nil]:nil;
    if(![m isKindOfClass:NSDictionary.class]||![m[@"format"] isEqual:@"com.dy778.backup"]||![m[@"schema"] isEqual:@1]||![m[@"version"] isKindOfClass:NSString.class]||[m[@"version"] length]>32||![m[@"files"] isKindOfClass:NSDictionary.class]||![m[@"accounts"] isKindOfClass:NSArray.class]||[m[@"accounts"] count]>1000){BError(error,@"此 ZIP 不是当前插件支持的备份，请选择 DY778_backup_时间戳.zip");return nil;}
    if(!items[@"preferences.plist"]||[m[@"files"] count]+1!=items.count){BError(error,@"备份缺少配置或清单与内容不符");return nil;}
    for(id uid in m[@"accounts"])if(!DY778BackupAccountID(uid)){BError(error,@"备份账号信息无效");return nil;}
    for(NSString *name in items){if(!DY778BackupEntryAllowed(name)){BError(error,@"备份含有不支持的文件，已拒绝还原");return nil;}if([name isEqual:@"manifest.json"])continue;NSDictionary *expected=m[@"files"][name];NSData *data=items[name];if(![expected isKindOfClass:NSDictionary.class]||![expected[@"size"] isKindOfClass:NSNumber.class]||[expected[@"size"] unsignedLongLongValue]!=data.length||![DY778BackupDigest(data) isEqual:expected[@"sha256"]]){BError(error,@"备份内容校验失败，文件可能已损坏或被修改");return nil;}
    }
    for(NSString *name in @[@"preferences.plist"]){id v=[NSPropertyListSerialization propertyListWithData:items[name] options:NSPropertyListImmutable format:NULL error:nil];if(!DY778BackupValidatePreferences(v,error))return nil;
        if([name isEqual:@"preferences.plist"] && !DY778BackupValidateIconFiles(v,m[@"files"],error))return nil;
        if([name isEqual:@"preferences.plist"])for(NSString *key in defaults){id expected=defaults[key],actual=v[key];if(actual && !([expected isKindOfClass:NSNumber.class]?[actual isKindOfClass:NSNumber.class]:[expected isKindOfClass:NSString.class]?[actual isKindOfClass:NSString.class]:[expected isKindOfClass:NSArray.class]?[actual isKindOfClass:NSArray.class]:[actual isKindOfClass:NSDictionary.class])){BError(error,@"配置项类型不匹配，已停止还原");return nil;}}}
    return m;
}
