// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778Storage.h"
#import <objc/runtime.h>
#import <string.h>

static id DY778StorageValue(id object, NSString *key) {
    @try { return [object valueForKey:key]; } @catch (__unused NSException *exception) { return nil; }
}
static BOOL DY778StorageContains(NSArray *sections, NSString *identifier) {
    for (id section in sections) {
        id items=DY778StorageValue(section,@"itemArray");
        if (![items isKindOfClass:NSArray.class]) continue;
        for (id item in items)
            if ([DY778StorageValue(item,@"identifier") isEqual:identifier]) return YES;
    }
    return NO;
}
static char DY778StorageType(const char *type) {
    while (type && *type && strchr("rnNoORV",*type)) type++;
    return type ? *type : 0;
}
static IMP DY778StorageMethod(Class cls, SEL selector, char result, const char *arguments) {
    Method method=class_getClassMethod(cls,selector);
    if (!method) return NULL;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    char actual=DY778StorageType(signature.methodReturnType);
    if (result=='B' ? (actual!='B' && actual!='c') : actual!=result) return NULL;
    if (signature.numberOfArguments!=strlen(arguments)+2) return NULL;
    for (NSUInteger i=0;arguments[i];i++) {
        actual=DY778StorageType([signature getArgumentTypeAtIndex:i+2]);
        if (arguments[i]=='B' ? (actual!='B' && actual!='c') : actual!=arguments[i]) return NULL;
    }
    return method_getImplementation(method);
}
NSArray *DY778StorageSections(id viewModel, NSArray *sections) {
    if (!NSThread.isMainThread || !viewModel || ![sections isKindOfClass:NSArray.class]) return sections;
    Class harvester=NSClassFromString(@"DPOHarvester");
    if (!harvester || !DY778StorageContains(sections,@"DY778.Settings")) return sections;
    SEL handle=NSSelectorFromString(@"handleMainViewModel:sections:");
    SEL collected=NSSelectorFromString(@"isCollectedIdentifier:");
    SEL force=NSSelectorFromString(@"setForceNextHarvest:");
    IMP process=DY778StorageMethod(harvester,handle,'@',"@@");
    IMP known=DY778StorageMethod(harvester,collected,'B',"@");
    IMP request=DY778StorageMethod(harvester,force,'v',"B");
    if (!process || !known || !request) return sections;
    static BOOL processing;
    if (processing) return sections;
    processing=YES;

    id ownSection=nil; NSArray *ownItems=nil;
    for (id section in sections) {
        if (DY778StorageContains(@[section],@"DY778.Settings")) {
            ownSection=section; ownItems=[DY778StorageValue(section,@"itemArray") copy]; break;
        }
    }
    BOOL forced=NO;
    @try {

        if (!((BOOL (*)(id,SEL,id))known)(harvester,collected,@"DY778.Settings")) {
            forced=YES;
            ((void (*)(id,SEL,BOOL))request)(harvester,force,YES);
        }
        id result=((id (*)(id,SEL,id,id))process)(harvester,handle,viewModel,sections);
        if ([result isKindOfClass:NSArray.class] &&
            DY778StorageContains(result,@"com.dpo.pluginnest.entry") &&
            !DY778StorageContains(result,@"DY778.Settings") &&
            ((BOOL (*)(id,SEL,id))known)(harvester,collected,@"DY778.Settings")) return result;
    } @catch (__unused NSException *exception) {

    } @finally {
        if (forced) { @try { ((void (*)(id,SEL,BOOL))request)(harvester,force,NO); } @catch (__unused NSException *exception) {} }
        processing=NO;
    }
    if (ownSection && ownItems) {
        @try { [ownSection setValue:ownItems forKey:@"itemArray"]; } @catch (__unused NSException *exception) {}
    }
    return sections;
}
