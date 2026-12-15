// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778AudioBoost.h"
#import "DY778AudioPlaybackScope.h"
#import "DY778Core.h"
#import "DY778SymbolRebind.h"
#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>
#import <dlfcn.h>
#import <pthread.h>
#import <stdatomic.h>
#import <stdlib.h>

struct DY778AudioBoostPlaybackContext {
    atomic_uint_fast64_t authorization;
    atomic_flag processing;
    atomic_bool resetRequested;
    uint64_t renderAuthorization;
    DY778PCMState pcm;
};

static atomic_uint DY778ABPercent;
static atomic_ulong DY778ABProcessed,DY778ABCallbacks,DY778ABStarts;
static atomic_uint_fast64_t DY778ABMeasurement;
static atomic_uint DY778ABRunningOutputs;
static atomic_bool DY778ABUntrackedOutput;
static BOOL DY778ABInstalled;

typedef struct DY778ABUnit DY778ABUnit;
typedef struct DY778ABContext {
    DY778ABUnit *unit;
    AURenderCallbackStruct producer;
    atomic_bool active;
    DY778AudioBoostPlaybackContext playback;
    struct DY778ABContext *next;
} DY778ABContext;
struct DY778ABUnit {
    AudioUnit handle;
    atomic_bool started, tainted;
    atomic_uint readers;
    atomic_uint_fast64_t revision, format;
    DY778ABContext *contexts;
    struct DY778ABUnit *next;
};
static DY778ABUnit *DY778ABUnits, *DY778ABRetired;
static pthread_mutex_t DY778ABLock=PTHREAD_MUTEX_INITIALIZER;
static OSStatus (*DY778ABOriginalSet)(AudioUnit,AudioUnitPropertyID,AudioUnitScope,AudioUnitElement,const void *,UInt32);
static OSStatus (*DY778ABOriginalStart)(AudioUnit);
static OSStatus (*DY778ABOriginalStop)(AudioUnit);
static OSStatus (*DY778ABOriginalDispose)(AudioComponentInstance);
static uint64_t DY778ABPCMFormat(AudioStreamBasicDescription f) {
    if (f.mFormatID!=kAudioFormatLinearPCM || !isfinite(f.mSampleRate) || f.mSampleRate<8000 || f.mSampleRate>192000 ||
        f.mFormatFlags&(kAudioFormatFlagIsBigEndian|kAudioFormatFlagIsAlignedHigh) || !(f.mFormatFlags&kAudioFormatFlagIsPacked)) return 0;
    DY778PCMKind kind=DY778PCMInvalid;
    if ((f.mFormatFlags&kAudioFormatFlagIsFloat) && f.mBitsPerChannel==32) kind=DY778PCMFloat32;
    else if (!(f.mFormatFlags&kAudioFormatFlagIsFloat) && (f.mFormatFlags&kAudioFormatFlagIsSignedInteger)) {
        if (f.mBitsPerChannel==16) kind=DY778PCMInt16;
        if (f.mBitsPerChannel==32) kind=DY778PCMInt32;
    }
    unsigned sampleBytes=f.mBitsPerChannel/8;
    if (!sampleBytes || (f.mBytesPerFrame!=sampleBytes && f.mBytesPerFrame!=sampleBytes*f.mChannelsPerFrame)) return 0;
    return DY778PCMFormat(kind,f.mChannelsPerFrame,(unsigned)f.mSampleRate);
}

static void DY778ABInitPlayback(DY778AudioBoostPlaybackContext *context) {
    atomic_init(&context->authorization,0);
    atomic_init(&context->resetRequested,true);
    atomic_flag_clear(&context->processing);
    DY778PCMReset(&context->pcm);
}
static void DY778ABRefresh(void) {
    double value=DY778Number(@"playback.audioBoost");
    unsigned percent=isfinite(value) && value>=30 && value<=300 && floor(value)==value ? (unsigned)value : 0;
    if (atomic_exchange_explicit(&DY778ABPercent,percent,memory_order_acq_rel)!=percent)
        atomic_store_explicit(&DY778ABMeasurement,0,memory_order_relaxed);
}
DY778AudioBoostPlaybackContext *DY778AudioBoostCreatePlaybackContext(void) {
    DY778InstallAudioBoostHooks();
    DY778AudioBoostPlaybackContext *context=calloc(1,sizeof(*context));
    if (context) DY778ABInitPlayback(context);
    return context;
}
BOOL DY778AudioBoostSetPlaybackActive(DY778AudioBoostPlaybackContext *context,BOOL consumerPlayback) {
    if (!context) return NO;
    atomic_store_explicit(&context->authorization,0,memory_order_release);
    atomic_store_explicit(&context->resetRequested,true,memory_order_release);
    uint64_t token=consumerPlayback && NSThread.isMainThread ? DY778AudioPlaybackScopeToken() : 0;
    atomic_store_explicit(&context->authorization,token,memory_order_release);
    return token!=0;
}
void DY778AudioBoostDestroyPlaybackContext(DY778AudioBoostPlaybackContext *context) {
    free(context);
}
BOOL DY778AudioBoostProcessPlaybackPCM(DY778AudioBoostPlaybackContext *context,uint64_t format,
    DY778PCMBuffer *buffers,unsigned count,unsigned frames) {
    if (!context || atomic_flag_test_and_set_explicit(&context->processing,memory_order_acquire)) return NO;
    uint64_t authorization=atomic_load_explicit(&context->authorization,memory_order_acquire);
    unsigned percent=atomic_load_explicit(&DY778ABPercent,memory_order_acquire);
    BOOL allowed=authorization && authorization==DY778AudioPlaybackScopeToken();
    BOOL reset=atomic_exchange_explicit(&context->resetRequested,false,memory_order_acq_rel);
    if (reset || !allowed || !percent || authorization!=context->renderAuthorization) DY778PCMReset(&context->pcm);
    context->renderAuthorization=allowed ? authorization : 0;
    BOOL processed=allowed && DY778PCMProcess(&context->pcm,format,buffers,count,frames,percent);
    if (processed) {
        atomic_fetch_add_explicit(&DY778ABProcessed,frames,memory_order_relaxed);
        if (context->pcm.inputEnergy>1e-12 && isfinite(context->pcm.inputEnergy) && isfinite(context->pcm.outputEnergy)) {
            uint64_t ratio=(uint64_t)llrint(fmin(16,sqrt(context->pcm.outputEnergy/context->pcm.inputEnergy))*1000);
            uint64_t compressed=(uint64_t)context->pcm.limitedFrames*1000/frames;
            atomic_store_explicit(&DY778ABMeasurement,ratio|(compressed<<16)|((uint64_t)percent<<32),memory_order_relaxed);
        }
    }
    atomic_flag_clear_explicit(&context->processing,memory_order_release);
    return processed;
}

static OSStatus DY778ABRender(void *ref,AudioUnitRenderActionFlags *flags,const AudioTimeStamp *time,
    UInt32 bus,UInt32 frames,AudioBufferList *data) {
    DY778ABContext *context=ref;
    DY778ABUnit *unit=context->unit;
    atomic_fetch_add_explicit(&unit->readers,1,memory_order_acq_rel);
    atomic_fetch_add_explicit(&DY778ABCallbacks,1,memory_order_relaxed);
    uint64_t token=DY778AudioPlaybackScopeToken();
    uint64_t revision=atomic_load_explicit(&unit->revision,memory_order_acquire);
    uint64_t format=atomic_load_explicit(&unit->format,memory_order_acquire);
    OSStatus status=context->producer.inputProc(context->producer.inputProcRefCon,flags,time,bus,frames,data);
    BOOL allowed=token && token==DY778AudioPlaybackScopeToken() &&
        revision==atomic_load_explicit(&unit->revision,memory_order_acquire) && format &&
        atomic_load_explicit(&unit->started,memory_order_acquire) &&
        !atomic_load_explicit(&unit->tainted,memory_order_acquire) &&
        atomic_load_explicit(&context->active,memory_order_acquire) &&
        atomic_load_explicit(&DY778ABRunningOutputs,memory_order_acquire)==1 &&
        !atomic_load_explicit(&DY778ABUntrackedOutput,memory_order_acquire);
    if (!atomic_load_explicit(&DY778ABPercent,memory_order_acquire) || status!=noErr || bus!=0 || !allowed || !data || data->mNumberBuffers<1 || data->mNumberBuffers>8 ||
        (flags && (*flags&kAudioUnitRenderAction_OutputIsSilence))) {
        atomic_store_explicit(&context->playback.resetRequested,true,memory_order_release);
        atomic_fetch_sub_explicit(&unit->readers,1,memory_order_release);
        return status;
    }
    DY778PCMBuffer buffers[8];
    for (UInt32 i=0;i<data->mNumberBuffers;i++)
        buffers[i]=(DY778PCMBuffer){data->mBuffers[i].mData,data->mBuffers[i].mDataByteSize,data->mBuffers[i].mNumberChannels};
    atomic_store_explicit(&context->playback.authorization,token,memory_order_release);
    DY778AudioBoostProcessPlaybackPCM(&context->playback,format,buffers,data->mNumberBuffers,frames);
    atomic_fetch_sub_explicit(&unit->readers,1,memory_order_release);
    return status;
}
static BOOL DY778ABDescription(AudioUnit unit,AudioComponentDescription *description) {
    AudioComponent component=AudioComponentInstanceGetComponent(unit);
    return component && AudioComponentGetDescription(component,description)==noErr && description->componentType==kAudioUnitType_Output;
}

static void DY778ABSweep(void) {
    DY778ABUnit **link=&DY778ABRetired;
    while (*link) {
        DY778ABUnit *unit=*link;
        if (atomic_load_explicit(&unit->readers,memory_order_acquire)) { link=&unit->next;continue; }
        *link=unit->next;
        while (unit->contexts) { DY778ABContext *c=unit->contexts;unit->contexts=c->next;free(c); }
        free(unit);
    }
}

static DY778ABUnit *DY778ABFind(AudioUnit handle,BOOL create) {
    DY778ABSweep();
    for (DY778ABUnit *unit=DY778ABUnits;unit;unit=unit->next) if (unit->handle==handle) return unit;
    AudioComponentDescription description={0};
    if (!create || !DY778ABDescription(handle,&description)) return NULL;
    DY778ABUnit *unit=calloc(1,sizeof(*unit));if (!unit) return NULL;
    unit->handle=handle;
    atomic_init(&unit->started,false);atomic_init(&unit->tainted,false);
    atomic_init(&unit->readers,0);atomic_init(&unit->revision,1);atomic_init(&unit->format,0);
    unit->next=DY778ABUnits;DY778ABUnits=unit;return unit;
}
static void DY778ABSuspend(DY778ABUnit *unit) {
    atomic_fetch_add_explicit(&unit->revision,1,memory_order_acq_rel);
    atomic_store_explicit(&unit->format,0,memory_order_release);
}
static uint64_t DY778ABReadFormat(DY778ABUnit *unit) {
    AudioComponentDescription description={0};
    if (atomic_load_explicit(&unit->tainted,memory_order_acquire) ||
        !DY778ABDescription(unit->handle,&description) || description.componentSubType!=kAudioUnitSubType_RemoteIO) return 0;
    UInt32 input=1,output=0,size=sizeof(UInt32);
    if (AudioUnitGetProperty(unit->handle,kAudioOutputUnitProperty_EnableIO,kAudioUnitScope_Input,1,&input,&size)!=noErr || size!=sizeof(input)) return 0;
    if (input) { atomic_store_explicit(&unit->tainted,true,memory_order_release);return 0; }
    size=sizeof(UInt32);
    if (AudioUnitGetProperty(unit->handle,kAudioOutputUnitProperty_EnableIO,kAudioUnitScope_Output,0,&output,&size)!=noErr || size!=sizeof(output) || !output) return 0;
    AudioStreamBasicDescription format={0};size=sizeof(format);
    if (AudioUnitGetProperty(unit->handle,kAudioUnitProperty_StreamFormat,kAudioUnitScope_Input,0,&format,&size)!=noErr || size!=sizeof(format)) return 0;
    return DY778ABPCMFormat(format);
}
static void DY778ABMarkStarted(DY778ABUnit *unit,BOOL started) {
    BOOL old=atomic_load_explicit(&unit->started,memory_order_acquire);
    if (started && !old) atomic_fetch_add_explicit(&DY778ABRunningOutputs,1,memory_order_acq_rel);
    atomic_store_explicit(&unit->started,started,memory_order_release);
    if (!started && old) atomic_fetch_sub_explicit(&DY778ABRunningOutputs,1,memory_order_acq_rel);
}
static OSStatus DY778ABSet(AudioUnit handle,AudioUnitPropertyID property,AudioUnitScope scope,
    AudioUnitElement element,const void *data,UInt32 size) {
    DY778ABRefresh();
    BOOL callback=property==kAudioUnitProperty_SetRenderCallback && element==0 &&
        (scope==kAudioUnitScope_Input || scope==kAudioUnitScope_Global) && data && size==sizeof(AURenderCallbackStruct);
    BOOL mayWrap=atomic_load_explicit(&DY778ABPercent,memory_order_acquire)>0 && DY778AudioPlaybackAllowsRegistration();
    BOOL config=property==kAudioUnitProperty_StreamFormat || property==kAudioOutputUnitProperty_EnableIO;
    UInt32 enableValue=0;
    if (property==kAudioOutputUnitProperty_EnableIO && data && size==sizeof(enableValue)) memcpy(&enableValue,data,sizeof(enableValue));
    if (!callback && !config) return DY778ABOriginalSet(handle,property,scope,element,data,size);
    pthread_mutex_lock(&DY778ABLock);
    BOOL inputEnabled=property==kAudioOutputUnitProperty_EnableIO && scope==kAudioUnitScope_Input && element==1 && enableValue;
    DY778ABUnit *unit=DY778ABFind(handle,mayWrap || inputEnabled);
    if (unit) DY778ABSuspend(unit);
    if (unit && inputEnabled) atomic_store_explicit(&unit->tainted,true,memory_order_release);
    uint64_t format=unit && callback && mayWrap ? DY778ABReadFormat(unit) : 0;
    AURenderCallbackStruct nativeCallback={0};
    if (callback && !mayWrap) {
        memcpy(&nativeCallback,data,sizeof(nativeCallback));

        if (nativeCallback.inputProc==DY778ABRender) {
            for (DY778ABUnit *owner=DY778ABUnits;owner && nativeCallback.inputProc==DY778ABRender;owner=owner->next) {
                for (DY778ABContext *old=owner->contexts;old;old=old->next) {
                    if (nativeCallback.inputProcRefCon!=old) continue;
                    nativeCallback=old->producer;
                    data=&nativeCallback;
                    break;
                }
            }
        }
    }
    pthread_mutex_unlock(&DY778ABLock);
    DY778ABContext *context=NULL;
    AURenderCallbackStruct wrapped={0};
    if (callback) {
        memcpy(&wrapped,data,sizeof(wrapped));
        if (wrapped.inputProc && wrapped.inputProc!=DY778ABRender && format && DY778AudioPlaybackAllowsRegistration()) {
            context=calloc(1,sizeof(*context));
            if (context) {
                context->unit=unit;context->producer=wrapped;
                atomic_init(&context->active,false);DY778ABInitPlayback(&context->playback);
                wrapped=(AURenderCallbackStruct){DY778ABRender,context};
            }
        }
    }
    OSStatus status=DY778ABOriginalSet(handle,property,scope,element,context ? &wrapped : data,size);
    pthread_mutex_lock(&DY778ABLock);
    if (unit) {
        if (status==noErr && callback) {
            for (DY778ABContext *c=unit->contexts;c;c=c->next) atomic_store_explicit(&c->active,false,memory_order_release);
            if (context) {
                context->next=unit->contexts;unit->contexts=context;
                atomic_store_explicit(&context->active,true,memory_order_release);
            } else if (wrapped.inputProc==DY778ABRender) {

                for (DY778ABContext *c=unit->contexts;c;c=c->next)
                    if (c==wrapped.inputProcRefCon) atomic_store_explicit(&c->active,true,memory_order_release);
            }
        }

        if (status==noErr && (mayWrap || (!callback && unit->contexts)))
            atomic_store_explicit(&unit->format,DY778ABReadFormat(unit),memory_order_release);
    }
    pthread_mutex_unlock(&DY778ABLock);
    if (status!=noErr) free(context);
    return status;
}
static OSStatus DY778ABStart(AudioUnit handle) {
    DY778ABRefresh();
    pthread_mutex_lock(&DY778ABLock);
    DY778ABUnit *unit=DY778ABFind(handle,YES);
    if (unit) DY778ABSuspend(unit);
    BOOL mayWrap=atomic_load_explicit(&DY778ABPercent,memory_order_acquire)>0 && DY778AudioPlaybackAllowsRegistration();
    uint64_t format=unit && mayWrap ? DY778ABReadFormat(unit) : 0;
    BOOL wasStarted=unit && atomic_load_explicit(&unit->started,memory_order_acquire);

    if (unit) DY778ABMarkStarted(unit,YES);
    else atomic_store_explicit(&DY778ABUntrackedOutput,true,memory_order_release);
    pthread_mutex_unlock(&DY778ABLock);
    if (format && atomic_load_explicit(&DY778ABPercent,memory_order_acquire)>0 && DY778AudioPlaybackAllowsRegistration()) {
        for (unsigned i=0;i<2;i++) {
            AudioUnitScope scope=i ? kAudioUnitScope_Global : kAudioUnitScope_Input;
            AURenderCallbackStruct callback={0};UInt32 size=sizeof(callback);
            if (AudioUnitGetProperty(handle,kAudioUnitProperty_SetRenderCallback,scope,0,&callback,&size)!=noErr ||
                size!=sizeof(callback) || !callback.inputProc) continue;
            if (callback.inputProc!=DY778ABRender) DY778ABSet(handle,kAudioUnitProperty_SetRenderCallback,scope,0,&callback,size);
            break;
        }
    }
    OSStatus status=DY778ABOriginalStart(handle);
    pthread_mutex_lock(&DY778ABLock);
    if (unit) {
        if (status==noErr) {
            atomic_fetch_add_explicit(&DY778ABStarts,1,memory_order_relaxed);
            // 转场期间重启已接入的输出也要更新格式，恢复前台后才能继续处理。
            atomic_store_explicit(&unit->format,unit->contexts ? DY778ABReadFormat(unit) : 0,memory_order_release);
        }
        else { DY778ABSuspend(unit);DY778ABMarkStarted(unit,wasStarted); }
    }
    pthread_mutex_unlock(&DY778ABLock);
    return status;
}
static OSStatus DY778ABStop(AudioUnit handle) {
    pthread_mutex_lock(&DY778ABLock);
    DY778ABUnit *unit=DY778ABFind(handle,NO);
    if (unit) DY778ABSuspend(unit);
    pthread_mutex_unlock(&DY778ABLock);
    OSStatus status=DY778ABOriginalStop(handle);
    pthread_mutex_lock(&DY778ABLock);
    if (unit && status==noErr) DY778ABMarkStarted(unit,NO);
    pthread_mutex_unlock(&DY778ABLock);
    return status;
}
static OSStatus DY778ABDispose(AudioComponentInstance handle) {
    pthread_mutex_lock(&DY778ABLock);
    DY778ABUnit *unit=DY778ABFind(handle,NO);
    if (unit) {
        DY778ABSuspend(unit);

        DY778ABUnit **link=&DY778ABUnits;
        while (*link && *link!=unit) link=&(*link)->next;
        if (*link) *link=unit->next;
    }
    pthread_mutex_unlock(&DY778ABLock);
    OSStatus status=DY778ABOriginalDispose(handle);
    if (!unit) return status;
    pthread_mutex_lock(&DY778ABLock);
    if (status!=noErr) {
        unit->next=DY778ABUnits;DY778ABUnits=unit;
    } else {
        DY778ABMarkStarted(unit,NO);
        unit->next=DY778ABRetired;DY778ABRetired=unit;
        DY778ABSweep();
    }
    pthread_mutex_unlock(&DY778ABLock);
    return status;
}
void DY778InstallAudioBoostEarlyHooks(void) {
    DY778ABRefresh();
    if (!atomic_load_explicit(&DY778ABPercent,memory_order_acquire)) return;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DY778ABOriginalSet=dlsym(RTLD_DEFAULT,"AudioUnitSetProperty");
        DY778ABOriginalStart=dlsym(RTLD_DEFAULT,"AudioOutputUnitStart");
        DY778ABOriginalStop=dlsym(RTLD_DEFAULT,"AudioOutputUnitStop");
        DY778ABOriginalDispose=dlsym(RTLD_DEFAULT,"AudioComponentInstanceDispose");
        if (!DY778ABOriginalSet || !DY778ABOriginalStart || !DY778ABOriginalStop || !DY778ABOriginalDispose) return;
        struct dy778_rebinding bindings[]={
            {"AudioUnitSetProperty",DY778ABSet,NULL},{"AudioOutputUnitStart",DY778ABStart,NULL},
            {"AudioOutputUnitStop",DY778ABStop,NULL},{"AudioComponentInstanceDispose",DY778ABDispose,NULL}};
        DY778ABInstalled=dy778_rebind_symbols(bindings,sizeof(bindings)/sizeof(*bindings))==0;
    });
}
void DY778InstallAudioBoostHooks(void) {
    DY778InstallAudioBoostEarlyHooks();
    if (!atomic_load_explicit(&DY778ABPercent,memory_order_acquire)) return;
    DY778InstallAudioPlaybackScope();
    static dispatch_once_t once;
    dispatch_once(&once,^{
        for (NSNotificationName name in @[AVAudioSessionMediaServicesWereLostNotification,AVAudioSessionMediaServicesWereResetNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(__unused NSNotification *note) {

                pthread_mutex_lock(&DY778ABLock);
                for (DY778ABUnit *unit=DY778ABUnits;unit;unit=unit->next) { DY778ABSuspend(unit);DY778ABMarkStarted(unit,NO); }
                pthread_mutex_unlock(&DY778ABLock);
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            NSString *key=note.userInfo[@"key"];
            if (!key.length || [key isEqual:@"playback.audioBoost"]) {
                DY778ABRefresh();
                if (atomic_load_explicit(&DY778ABPercent,memory_order_acquire)) {
                    DY778InstallAudioBoostEarlyHooks();
                    DY778InstallAudioPlaybackScope();
                }
            }
        }];
    });
    DY778ABRefresh();
}
void DY778InstallAudioBoost(void) { DY778InstallAudioBoostHooks(); }
NSString *DY778AudioBoostStatus(void) {
    unsigned percent=atomic_load_explicit(&DY778ABPercent,memory_order_relaxed);
    if (!percent) return @"声音增强已关闭；原生音频保持原样。";
    struct dy778_rebinding_status binding={0};
    dy778_rebinding_status_for_name("AudioOutputUnitStart",&binding);
    unsigned long frames=atomic_load_explicit(&DY778ABProcessed,memory_order_relaxed);
    uint64_t measurement=atomic_load_explicit(&DY778ABMeasurement,memory_order_relaxed);
    BOOL measured=(unsigned)(measurement>>32)==percent && (measurement&65535)>0;
    NSString *detail=measured ? [NSString stringWithFormat:@"最近片段：采样幅度约 %.2f 倍（%+.1f dB），压缩约 %.1f%% 的帧",
        (measurement&65535)/1000.0,20*log10((measurement&65535)/1000.0),((measurement>>16)&65535)/10.0] : @"等待支持的非静音播放 PCM";
    unsigned long callbacks=atomic_load_explicit(&DY778ABCallbacks,memory_order_relaxed);
    unsigned long starts=atomic_load_explicit(&DY778ABStarts,memory_order_relaxed);
    unsigned running=atomic_load_explicit(&DY778ABRunningOutputs,memory_order_relaxed);
    NSString *state=DY778ABInstalled && binding.successful_writes ? DY778AudioPlaybackScopeStatus() : @"尚未接入音频输出";
    if (!measured && !callbacks) detail=starts ? @"尚无播放回调，请切换视频后复查" : @"等待播放器启动，首次开启可重新打开抖音";
    else if (!measured && running>1) detail=@"多个输出同时活动，保留原声";
    return [NSString stringWithFormat:@"增强档位：+%u%%（目标 %.2f 倍）\n%@\n%@\n本次启动累计：%lu 帧\n输出启动：%lu 次，当前活动：%u\n音频回调：%lu 次，输出接入点：%lu\n\n自动连接前台视频和非互动直播的独占 RemoteIO 输出。草稿、录音、拍摄、编辑及语音通话保留原声。其他输出可能不支持。打开设置时播放可能暂停，请对照累计帧数和最近片段判断。",
        percent,1+percent/100.0,state,detail,frames,starts,running,callbacks,(unsigned long)binding.successful_writes];
}
