// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778BackupZip.h"
#import <CommonCrypto/CommonDigest.h>
#import <zlib.h>
static const NSUInteger BMaxBytes=128*1024*1024,BMaxFiles=10000;
static BOOL BFail(NSError **e,NSString *s){if(e)*e=[NSError errorWithDomain:@"DY778.Backup" code:1 userInfo:@{NSLocalizedDescriptionKey:s}];return NO;}
NSString *DY778BackupDigest(NSData *d){unsigned char out[CC_SHA256_DIGEST_LENGTH];CC_SHA256(d.bytes,(CC_LONG)d.length,out);NSMutableString *s=[NSMutableString new];for(unsigned i=0;i<sizeof(out);i++)[s appendFormat:@"%02x",out[i]];return s;}
BOOL DY778BackupRelativePath(NSString *p){
    if(![p isKindOfClass:NSString.class]||!p.length||p.length>500||[p hasPrefix:@"/"]||[p hasSuffix:@"/"]||[p containsString:@"\\"]||[p containsString:@":"]||[p rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound)return NO;
    for(NSString *v in [p componentsSeparatedByString:@"/"])if(!v.length||[v isEqual:@".."]||[v isEqual:@"."])return NO;return YES;
}
static uint16_t BR16(const uint8_t *p){return (uint16_t)(p[0]|p[1]<<8);}
static uint32_t BR32(const uint8_t *p){return (uint32_t)p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
static void BW16(NSMutableData *d,uint16_t x){uint8_t p[2]={(uint8_t)x,(uint8_t)(x>>8)};[d appendBytes:p length:2];}
static void BW32(NSMutableData *d,uint32_t x){uint8_t p[4]={(uint8_t)x,(uint8_t)(x>>8),(uint8_t)(x>>16),(uint8_t)(x>>24)};[d appendBytes:p length:4];}
BOOL DY778BackupZipWrite(NSDictionary *files,NSURL *output,NSError **error){
    if(!files.count||files.count>BMaxFiles)return BFail(error,@"备份文件数量超出限制，未导出任何内容");
    NSMutableData *zip=[NSMutableData new],*central=[NSMutableData new];NSMutableSet *seen=[NSMutableSet new];
    for(NSString *name in [files.allKeys sortedArrayUsingSelector:@selector(compare:)]){
        if(!DY778BackupRelativePath(name)||[seen containsObject:name.precomposedStringWithCanonicalMapping.lowercaseString])return BFail(error,@"备份中存在无效路径");[seen addObject:name.precomposedStringWithCanonicalMapping.lowercaseString];
        NSURL *url=files[name];NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:url.path error:error];if(![attrs[NSFileType] isEqual:NSFileTypeRegular]||[attrs[NSFileSize] unsignedLongLongValue]>BMaxBytes)return BFail(error,@"文件类型或大小不支持备份");
        NSData *data=[NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:error],*n=[name dataUsingEncoding:NSUTF8StringEncoding];if(!data)return NO;
        if(zip.length+data.length+central.length+n.length*2+100>BMaxBytes)return BFail(error,@"完整备份超过 128 MB，未生成不完整备份。请先整理插件内不需要的历史记录");
        uint32_t crc=(uint32_t)crc32(0,data.bytes,(uInt)data.length),offset=(uint32_t)zip.length,size=(uint32_t)data.length;
        BW32(zip,0x04034b50);BW16(zip,20);BW16(zip,0x800);BW16(zip,0);BW16(zip,0);BW16(zip,0x5021);BW32(zip,crc);BW32(zip,size);BW32(zip,size);BW16(zip,n.length);BW16(zip,0);[zip appendData:n];[zip appendData:data];
        BW32(central,0x02014b50);BW16(central,20);BW16(central,20);BW16(central,0x800);BW16(central,0);BW16(central,0);BW16(central,0x5021);BW32(central,crc);BW32(central,size);BW32(central,size);BW16(central,n.length);BW16(central,0);BW16(central,0);BW16(central,0);BW16(central,0);BW32(central,0);BW32(central,offset);[central appendData:n];
    }
    uint32_t offset=(uint32_t)zip.length;[zip appendData:central];BW32(zip,0x06054b50);BW16(zip,0);BW16(zip,0);BW16(zip,files.count);BW16(zip,files.count);BW32(zip,(uint32_t)central.length);BW32(zip,offset);BW16(zip,0);
    return [zip writeToURL:output options:NSDataWritingAtomic error:error];
}
NSDictionary *DY778BackupZipRead(NSURL *file,NSError **error){
    NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:file.path error:error];uint64_t length=[attrs[NSFileSize] unsignedLongLongValue];
    if(![attrs[NSFileType] isEqual:NSFileTypeRegular]||length<22||length>BMaxBytes){BFail(error,@"请选择 DY778 导出的备份 ZIP（上限 128 MB）");return nil;}
    NSData *data=[NSData dataWithContentsOfURL:file options:NSDataReadingMappedIfSafe error:error];if(!data)return nil;const uint8_t *p=data.bytes;NSUInteger n=data.length,eocd=NSNotFound;
    for(NSUInteger back=22;back<=MIN(n,65557);back++){NSUInteger i=n-back;if(BR32(p+i)==0x06054b50 && i+22+BR16(p+i+20)==n){eocd=i;break;}}
    if(eocd==NSNotFound){BFail(error,@"ZIP 目录不完整或已损坏，请重新选择本插件的备份");return nil;}
    const uint8_t *end=p+eocd;uint32_t off=BR32(end+16),csize=BR32(end+12);uint16_t count=BR16(end+10);
    if(BR16(end+4)||BR16(end+6)||BR16(end+8)!=count||!count||count>BMaxFiles||(uint64_t)off+csize!=eocd){BFail(error,@"不支持分卷、ZIP64 或无效的备份目录");return nil;}
    NSMutableDictionary *out=[NSMutableDictionary new];NSMutableSet *seen=[NSMutableSet new];NSUInteger at=off,total=0,expectedLocal=0;
#define B_BAD() do { BFail(error,@"ZIP 校验失败：文件损坏、路径不安全或格式不受支持。请选择 DY778 的原始备份 ZIP"); return nil; } while(0)
    for(NSUInteger index=0;index<count;index++){
        if(at>eocd||eocd-at<46||BR32(p+at)!=0x02014b50)B_BAD();
        const uint8_t *c=p+at;uint16_t flags=BR16(c+8),method=BR16(c+10),nameLen=BR16(c+28),extra=BR16(c+30),comment=BR16(c+32);uint32_t packed=BR32(c+20),size=BR32(c+24),local=BR32(c+42),crc=BR32(c+16),mode=BR32(c+38)>>16;
        if((flags&~0x800)||!(method==0||method==8)||BR16(c+34)||((mode&0170000)!=0 && (mode&0170000)!=0100000)||size>BMaxBytes-total||packed>BMaxBytes||46ULL+nameLen+extra+comment>eocd-at)B_BAD();
        NSString *name=[[NSString alloc]initWithBytes:c+46 length:nameLen encoding:NSUTF8StringEncoding];
        if(!DY778BackupRelativePath(name)||[seen containsObject:name.precomposedStringWithCanonicalMapping.lowercaseString]||local!=expectedLocal||local>off||off-local<30)B_BAD();[seen addObject:name.precomposedStringWithCanonicalMapping.lowercaseString];
        const uint8_t *l=p+local;uint16_t ln=BR16(l+26),le=BR16(l+28);uint64_t start=(uint64_t)local+30+ln+le;
        if(BR32(l)!=0x04034b50||BR16(l+6)!=flags||BR16(l+8)!=method||BR32(l+14)!=crc||BR32(l+18)!=packed||BR32(l+22)!=size||ln!=nameLen||start+packed>off||memcmp(l+30,c+46,nameLen))B_BAD();
        NSData *value;
        if(method==0){if(packed!=size)B_BAD();value=[data subdataWithRange:NSMakeRange((NSUInteger)start,size)];}
        else{NSMutableData *decoded=[NSMutableData dataWithLength:MAX((NSUInteger)size,1)];z_stream z={0};z.next_in=(Bytef *)(p+start);z.avail_in=packed;z.next_out=decoded.mutableBytes;z.avail_out=(uInt)decoded.length;if(inflateInit2(&z,-15)!=Z_OK)B_BAD();int rc=inflate(&z,Z_FINISH);BOOL valid=rc==Z_STREAM_END && z.total_out==size && z.total_in==packed;inflateEnd(&z);if(!valid)B_BAD();decoded.length=size;value=decoded;}
        if(crc32(0,value.bytes,(uInt)value.length)!=crc)B_BAD();out[name]=value;total+=size;expectedLocal=(NSUInteger)start+packed;at+=46+nameLen+extra+comment;continue;

    }
    if(at!=eocd||expectedLocal!=off){BFail(error,@"ZIP 目录与内容不匹配");return nil;}return out;
}
