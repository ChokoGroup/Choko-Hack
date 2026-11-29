#define _GNU_SOURCE
#undef _TIME_BITS
#define _TIME_BITS 32
#include "libretro.h"
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <dlfcn.h>
__asm__(".symver dlsym,dlsym@GLIBC_2.4");
__asm__(".symver clock_gettime,clock_gettime@GLIBC_2.17");
static volatile int active;
static uint64_t start_ns,last_end_ns,core_ns;
static unsigned runs,videos,fresh,changes,dupes,presents,audio_frames,packets,empty_samples,queue_clears,dropped_bytes,queue_errors,max_queue,device,bytes_per_frame=4;
static uint32_t previous_hash;static int have_hash;
static double expected_fps,expected_rate;
static char game_name[192];
static void (*real_run)(void),(*real_unload)(void),(*real_set_video)(retro_video_refresh_t);
static bool (*real_load)(const struct retro_game_info*);
static void (*real_av)(struct retro_system_av_info*);
static retro_video_refresh_t frontend_video;
static uint64_t now_ns(void){struct timespec t;if(clock_gettime(CLOCK_MONOTONIC,&t))return 0;return (uint64_t)t.tv_sec*1000000000u+t.tv_nsec;}
static unsigned get(unsigned *p){return __atomic_load_n(p,__ATOMIC_RELAXED);}
static void clear_interval(void){
 runs=videos=fresh=changes=dupes=audio_frames=packets=empty_samples=queue_clears=dropped_bytes=queue_errors=max_queue=0;
 __atomic_store_n(&presents,0,__ATOMIC_RELAXED);core_ns=0;start_ns=now_ns();
}
static void report(const char *reason){
 uint64_t end=now_ns();double elapsed=(end-start_ns)/1e9;if(elapsed<0.05)return;
 unsigned n=get(&runs),screen=get(&presents),callbacks=get(&videos),unique=get(&fresh);
 fprintf(stderr,"[CHA perf] %s game=%s seconds=%.3f emu_fps=%.2f expected_fps=%.3f video_callbacks_fps=%.2f non_null_video_fps=%.2f sampled_content_changes_fps=%.2f null_video=%u present_calls_fps=%.2f core_ms_avg=%.3f queued_audio_frames=%u queued_packets=%u empty_queue_observations=%u queue_clears=%u discarded_audio_frames=%u queue_errors=%u max_queue_bytes=%u\n",reason,game_name,elapsed,n/elapsed,expected_fps,callbacks/elapsed,unique/elapsed,get(&changes)/elapsed,get(&dupes),screen/elapsed,n?core_ns/1e6/n:0,get(&audio_frames),get(&packets),get(&empty_samples),get(&queue_clears),bytes_per_frame?get(&dropped_bytes)/bytes_per_frame:0,get(&queue_errors),get(&max_queue));
}
static void video(const void *data,unsigned w,unsigned h,size_t pitch){
 if(__atomic_load_n(&active,__ATOMIC_RELAXED)){__atomic_fetch_add(&videos,1,__ATOMIC_RELAXED);__atomic_fetch_add(data?&fresh:&dupes,1,__ATOMIC_RELAXED);}
 if(__atomic_load_n(&active,__ATOMIC_RELAXED)&&data&&(uintptr_t)data!=(uintptr_t)-1&&w&&h&&h<=4096&&pitch&&pitch<=65536){
  const unsigned char *bytes=data;size_t size=(size_t)h*pitch,stride=size/2048+1;uint32_t hash=2166136261u^w^(h<<16);
  for(size_t offset=0;offset<size;offset+=stride)hash=(hash^bytes[offset])*16777619u;
  if(!have_hash||hash!=previous_hash)__atomic_fetch_add(&changes,1,__ATOMIC_RELAXED);
  previous_hash=hash;have_hash=1;
 }
 if(frontend_video)frontend_video(data,w,h,pitch);
}
static void set_video(retro_video_refresh_t cb){frontend_video=cb;real_set_video(video);}
static bool load(const struct retro_game_info *game){
 __atomic_store_n(&active,0,__ATOMIC_RELEASE);expected_fps=expected_rate=0;device=0;last_end_ns=0;clear_interval();
 have_hash=0;
 const char *name=game&&game->path?strrchr(game->path,'/'):NULL;name=name?name+1:game&&game->path?game->path:"unknown";
 snprintf(game_name,sizeof(game_name),"%s",name);
 bool ok=real_load(game);__atomic_store_n(&active,ok,__ATOMIC_RELEASE);
 if(ok){clear_interval();fprintf(stderr,"[CHA perf] game loaded: %s; empty-queue counts are observations, not confirmed hardware underruns\n",game_name);}
 return ok;
}
static void av(struct retro_system_av_info *info){real_av(info);expected_fps=info->timing.fps;expected_rate=info->timing.sample_rate;fprintf(stderr,"[CHA perf] core timing: expected_fps=%.3f sample_rate=%.3f\n",expected_fps,expected_rate);}
static void run(void){
 uint64_t begin=now_ns();if(last_end_ns&&begin-last_end_ns>1000000000u){fprintf(stderr,"[CHA perf] long frame gap/pause %.1f ms; restarting measurement window\n",(begin-last_end_ns)/1e6);clear_interval();}
 real_run();uint64_t end=now_ns();last_end_ns=end;
 if(__atomic_load_n(&active,__ATOMIC_RELAXED)){
  core_ns+=end-begin;unsigned n=__atomic_add_fetch(&runs,1,__ATOMIC_RELAXED);
  if(n%30==0&&end-start_ns>=5000000000u){report("interval");clear_interval();}
 }
}
static void unload(void){if(__atomic_exchange_n(&active,0,__ATOMIC_ACQ_REL))report("unload");real_unload();}
void *SDL_LoadFunction(void *handle,const char *name){
 static void*(*next)(void*,const char*);if(!next)next=dlsym(RTLD_NEXT,"SDL_LoadFunction");if(!next)return NULL;void *p=next(handle,name);if(!p)return NULL;
 if(!strcmp(name,"retro_set_video_refresh")){real_set_video=p;return set_video;}
 if(!strcmp(name,"retro_load_game")){real_load=p;return load;}
 if(!strcmp(name,"retro_get_system_av_info")){real_av=p;return av;}
 if(!strcmp(name,"retro_run")){real_run=p;return run;}
 if(!strcmp(name,"retro_unload_game")){real_unload=p;return unload;}
 return p;
}
typedef struct {int freq;unsigned short format;unsigned char channels,silence;unsigned short samples,padding;unsigned size;void(*callback)(void*,unsigned char*,int);void*userdata;} AudioSpec;
unsigned SDL_OpenAudioDevice(const char *name,int capture,const AudioSpec *want,AudioSpec *got,int changes){
 static unsigned(*next)(const char*,int,const AudioSpec*,AudioSpec*,int);if(!next)next=dlsym(RTLD_NEXT,"SDL_OpenAudioDevice");if(!next)return 0;
 unsigned d=next(name,capture,want,got,changes);
 if(__atomic_load_n(&active,__ATOMIC_RELAXED)&&!capture&&want&&!want->callback){
  device=d;bytes_per_frame=got?((got->format&255)/8)*got->channels:4;
  const char*(*error)(void)=dlsym(RTLD_NEXT,"SDL_GetError");
  fprintf(stderr,"[CHA perf] audio opened: device=%u requested_rate=%d obtained_rate=%d obtained_samples=%u frame_bytes=%u error=%s\n",d,want->freq,got?got->freq:0,got?got->samples:0,bytes_per_frame,d?"none":error?error():"unknown");
 }
 return d;
}
unsigned SDL_GetQueuedAudioSize(unsigned id){
 static unsigned(*next)(unsigned);if(!next)next=dlsym(RTLD_NEXT,"SDL_GetQueuedAudioSize");unsigned n=next?next(id):0;
 if(id&&id==device&&__atomic_load_n(&active,__ATOMIC_RELAXED)){
  if(!n&&get(&packets)>2)__atomic_fetch_add(&empty_samples,1,__ATOMIC_RELAXED);
  unsigned old=get(&max_queue);while(n>old&&!__atomic_compare_exchange_n(&max_queue,&old,n,0,__ATOMIC_RELAXED,__ATOMIC_RELAXED)){}
 }
 return n;
}
int SDL_QueueAudio(unsigned id,const void *data,unsigned size){
 static int(*next)(unsigned,const void*,unsigned);if(!next)next=dlsym(RTLD_NEXT,"SDL_QueueAudio");int result=next?next(id,data,size):-1;
 if(id&&id==device&&__atomic_load_n(&active,__ATOMIC_RELAXED)){
  __atomic_fetch_add(&packets,1,__ATOMIC_RELAXED);
  if(result)__atomic_fetch_add(&queue_errors,1,__ATOMIC_RELAXED);
  else if(bytes_per_frame)__atomic_fetch_add(&audio_frames,size/bytes_per_frame,__ATOMIC_RELAXED);
 }
 return result;
}
void SDL_ClearQueuedAudio(unsigned id){
 static void(*next)(unsigned);static unsigned(*queued)(unsigned);if(!next)next=dlsym(RTLD_NEXT,"SDL_ClearQueuedAudio");if(!queued)queued=dlsym(RTLD_NEXT,"SDL_GetQueuedAudioSize");
 if(id&&id==device&&queued&&__atomic_load_n(&active,__ATOMIC_RELAXED)){__atomic_fetch_add(&queue_clears,1,__ATOMIC_RELAXED);__atomic_fetch_add(&dropped_bytes,queued(id),__ATOMIC_RELAXED);}
 if(next)next(id);
}
void SDL_RenderPresent(void *renderer){static void(*next)(void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_RenderPresent");if(next)next(renderer);if(__atomic_load_n(&active,__ATOMIC_RELAXED))__atomic_fetch_add(&presents,1,__ATOMIC_RELAXED);}
