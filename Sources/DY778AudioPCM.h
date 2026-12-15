// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778AudioPCM_h
#define DY778AudioPCM_h
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <math.h>

typedef enum { DY778PCMInvalid, DY778PCMFloat32, DY778PCMInt16, DY778PCMInt32 } DY778PCMKind;
typedef struct { void *data; uint32_t bytes,channels; } DY778PCMBuffer;
typedef struct { double gain,inputEnergy,outputEnergy; uint64_t format; unsigned limitedFrames; } DY778PCMState;
static inline uint64_t DY778PCMFormat(DY778PCMKind kind,unsigned channels,unsigned rate) {
    return kind && channels>0 && channels<=8 && rate>=8000 && rate<=192000 ?
        ((uint64_t)rate<<16)|((uint64_t)channels<<8)|kind : 0;
}
static inline void DY778PCMReset(DY778PCMState *s) { *s=(DY778PCMState){.gain=1}; }
static inline double DY778PCMRead(const unsigned char *p,DY778PCMKind kind) {
    if (kind==DY778PCMFloat32) { float v; memcpy(&v,p,4); return isfinite(v) ? v : 0; }
    if (kind==DY778PCMInt16) { int16_t v; memcpy(&v,p,2); return v/32768.0; }
    int32_t v; memcpy(&v,p,4); return v/2147483648.0;
}
static inline void DY778PCMWrite(unsigned char *p,DY778PCMKind kind,double v) {
    if (kind==DY778PCMFloat32) { float out=(float)v; memcpy(p,&out,4); }
    else if (kind==DY778PCMInt16) { int16_t out=(int16_t)lrint(v*32768.0); memcpy(p,&out,2); }
    else { int32_t out=(int32_t)llrint(v*2147483648.0); memcpy(p,&out,4); }
}
static inline bool DY778PCMProcess(DY778PCMState *state,uint64_t format,
    DY778PCMBuffer *buffers,unsigned count,unsigned frames,unsigned percent) {
    if (!state) return false;
    if (!percent) { DY778PCMReset(state); return false; }
    DY778PCMKind kind=(DY778PCMKind)(format&255); unsigned channels=(unsigned)((format>>8)&255),rate=(unsigned)(format>>16);
    if (percent<30 || percent>300 || !format || kind<DY778PCMFloat32 || kind>DY778PCMInt32 ||
        !channels || channels>8 || rate<8000 || rate>192000 || !buffers || !count || count>8 || !frames || frames>65536) return false;
    unsigned bytes=kind==DY778PCMInt16 ? 2 : 4,total=0;
    for (unsigned i=0;i<count;i++) {
        DY778PCMBuffer b=buffers[i];
        if (!b.data || !b.channels || b.channels>8 || b.bytes<(uint64_t)frames*b.channels*bytes) return false;
        total+=b.channels;
        uintptr_t start=(uintptr_t)b.data,end=start+(size_t)frames*b.channels*bytes;
        if (end<start) return false;
        for (unsigned j=0;j<i;j++) {
            uintptr_t other=(uintptr_t)buffers[j].data,otherEnd=other+(size_t)frames*buffers[j].channels*bytes;
            if (start<otherEnd && other<end) return false;
        }
    }
    if (total!=channels) return false;
    if (state->format!=format) { DY778PCMReset(state); state->format=format; }
    double target=1+percent/100.0,step=3.0/(.007*rate);
    state->inputEnergy=0; state->outputEnergy=0; state->limitedFrames=0;
    for (unsigned frame=0;frame<frames;frame++) {
        double difference=target-state->gain;
        state->gain+=fmax(-step,fmin(step,difference));
        double values[8],peak=0; unsigned index=0;
        for (unsigned i=0;i<count;i++) for (unsigned c=0;c<buffers[i].channels;c++) {
            const unsigned char *p=(const unsigned char *)buffers[i].data+((size_t)frame*buffers[i].channels+c)*bytes;
            double input=DY778PCMRead(p,kind); state->inputEnergy+=input*input;
            double v=input*state->gain; values[index++]=v; peak=fmax(peak,fabs(v));
        }

        double scale=1;
        if (peak>.8) {
            double excess=peak-.8;
            scale=(.8+.18*excess/(.18+excess))/peak;
            state->limitedFrames++;
        }
        index=0;
        for (unsigned i=0;i<count;i++) for (unsigned c=0;c<buffers[i].channels;c++) {
            unsigned char *p=(unsigned char *)buffers[i].data+((size_t)frame*buffers[i].channels+c)*bytes;
            double output=fmax(-.98,fmin(.98,values[index++]*scale));
            state->outputEnergy+=output*output; DY778PCMWrite(p,kind,output);
        }
    }
    return true;
}
#endif
