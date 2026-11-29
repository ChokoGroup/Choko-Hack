#define _GNU_SOURCE
#undef _TIME_BITS
#define _TIME_BITS 32
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <time.h>
#include <dlfcn.h>
#include <stdbool.h>
__asm__(".symver dlsym,dlsym@GLIBC_2.4");
__asm__(".symver clock_gettime,clock_gettime@GLIBC_2.17");
extern int old_sscanf(const char*,const char*,...);
__asm__(".symver old_sscanf,sscanf@GLIBC_2.4");
static int enabled,busy;static uint64_t last_check,last_reclaim;static unsigned reclaims;
struct Memory {unsigned long free,cached,shared,dirty,writeback,cma,available;};
static const char *path(const char *name,char *buffer,size_t size){
#ifdef MEMORY_GUARD_TEST
 const char *root=getenv("CHA_MEMORY_TEST_ROOT");if(!root)return NULL;
 if(snprintf(buffer,size,"%s%s",root,name)>=(int)size)return NULL;
 return buffer;
#else
 (void)buffer;(void)size;return name;
#endif
}
static int read_memory(struct Memory *m){
 char buffer[512],line[160],key[40];const char *name=path("/proc/meminfo",buffer,sizeof(buffer));if(!name)return 0;
 FILE *f=fopen(name,"r");if(!f)return 0;memset(m,0,sizeof(*m));unsigned long v;
 while(fgets(line,sizeof(line),f))if(old_sscanf(line,"%39s %lu",key,&v)==2){
  if(!strcmp(key,"MemFree:"))m->free=v;else if(!strcmp(key,"Cached:"))m->cached=v;
  else if(!strcmp(key,"Shmem:"))m->shared=v;else if(!strcmp(key,"Dirty:"))m->dirty=v;
  else if(!strcmp(key,"Writeback:"))m->writeback=v;else if(!strcmp(key,"CmaFree:"))m->cma=v;
  else if(!strcmp(key,"MemAvailable:"))m->available=v;
 }
 int ok=!ferror(f);fclose(f);return ok;
}
static int write_setting(const char *name,const char *value){char buffer[512];name=path(name,buffer,sizeof(buffer));if(!name)return 0;FILE*f=fopen(name,"w");if(!f)return 0;int ok=fputs(value,f)>=0;int closed=fclose(f);return ok&&!closed;}
static uint64_t now(void){struct timespec t;if(clock_gettime(CLOCK_MONOTONIC,&t))return 0;return (uint64_t)t.tv_sec*1000000000u+t.tv_nsec;}
static void reserve(int force){
 if(!enabled||__sync_lock_test_and_set(&busy,1))return;
 uint64_t tick=now();if(!force&&tick-last_check<200000000u){__sync_lock_release(&busy);return;}last_check=tick;
 struct Memory m;
 if(read_memory(&m)){
  unsigned long used=m.shared+m.dirty+m.writeback,clean=m.cached>used?m.cached-used:0;
  unsigned long threshold=force?65536:32768;
  if(m.free<threshold&&clean>=16384&&(force||tick-last_reclaim>=1000000000u)){
   if(write_setting("/proc/sys/vm/drop_caches","1\n")){
    struct Memory after={0};read_memory(&after);last_reclaim=tick;reclaims++;
    fprintf(stderr,"[CHA memory] clean-cache reclaim #%u: free=%lu -> %lu KiB; available=%lu -> %lu KiB; CMA free=%lu -> %lu KiB\n",reclaims,m.free,after.free,m.available,after.available,m.cma,after.cma);
   }else fprintf(stderr,"[CHA memory] clean-cache reclaim unavailable; free=%lu KiB\n",m.free);
  }
 }
 __sync_lock_release(&busy);
}
__attribute__((constructor)) static void start(void){
 const char *flag=getenv("CHA_MEMORY_GUARD");if(!flag||strcmp(flag,"1"))return;
#ifndef MEMORY_GUARD_TEST
 char exe[512];ssize_t n=readlink("/proc/self/exe",exe,sizeof(exe)-1);if(n<1||n>=(ssize_t)sizeof(exe)-1)return;exe[n]=0;const char*b=strrchr(exe,'/');if(strcmp(b?b+1:exe,"capcom"))return;
#endif
 enabled=1;
 int adjusted=write_setting("/proc/sys/vm/watermark_scale_factor","500\n");
 fprintf(stderr,"[CHA memory] mixed-core reserve test enabled; early background reclaim=%s; clean-cache fallback at 32 MiB / 64 MiB after game load; kernel default returns on reboot\n",adjusted?"500":"unavailable");
 reserve(1);
}
struct Game {const char *path;const void *data;size_t size;const char *meta;};
static bool(*real_load)(const struct Game*);
static bool load(const struct Game*g){reserve(1);bool ok=real_load(g);reserve(1);return ok;}
void *SDL_LoadFunction(void*h,const char*n){static void*(*next)(void*,const char*);if(!next)next=dlsym(RTLD_NEXT,"SDL_LoadFunction");void*p=next?next(h,n):NULL;if(p&&!strcmp(n,"retro_load_game")){real_load=p;return load;}return p;}
void *SDL_CreateTexture(void*r,unsigned f,int a,int w,int h){static void*(*next)(void*,unsigned,int,int,int);if(!next)next=dlsym(RTLD_NEXT,"SDL_CreateTexture");reserve(0);return next?next(r,f,a,w,h):NULL;}
void *SDL_CreateTextureFromSurface(void*r,void*s){static void*(*next)(void*,void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_CreateTextureFromSurface");reserve(0);return next?next(r,s):NULL;}
int SDL_RenderCopy(void*r,void*t,const void*s,const void*d){static int(*next)(void*,void*,const void*,const void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_RenderCopy");reserve(0);return next?next(r,t,s,d):-1;}
int SDL_RenderCopyEx(void*r,void*t,const void*s,const void*d,double a,const void*c,int f){static int(*next)(void*,void*,const void*,const void*,double,const void*,int);if(!next)next=dlsym(RTLD_NEXT,"SDL_RenderCopyEx");reserve(0);return next?next(r,t,s,d,a,c,f):-1;}
void SDL_RenderPresent(void*r){static void(*next)(void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_RenderPresent");reserve(0);if(next)next(r);}
#ifdef MEMORY_GUARD_TEST
unsigned cha_test_reclaims(void){return reclaims;}
void cha_test_force(void){reserve(1);}
#endif
