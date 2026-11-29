#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <dlfcn.h>
__asm__(".symver dlsym,dlsym@GLIBC_2.4");
static int enabled,random_start,mute_scroll,chosen;
__attribute__((constructor)) static void init(void){
 const char *flag=getenv("CHA_SYSTEM_CONTROLS");if(!flag||strcmp(flag,"1"))return;
 char path[512];ssize_t n=readlink("/proc/self/exe",path,sizeof(path)-1);if(n<1||n>=(ssize_t)sizeof(path)-1)return;path[n]=0;
 const char *base=strrchr(path,'/');if(strcmp(base?base+1:path,"capcom"))return;
 /* The launch helper verifies the full executable hash before enabling this. */
 if(*(volatile uint32_t*)0x50c00!=0xebff1a4f||*(volatile uint32_t*)0x45ca4!=0xe5900000)return;
 enabled=1;random_start=access("/.choko/random-start",F_OK)==0;mute_scroll=access("/.choko/mute-scroll",F_OK)==0;
 fprintf(stderr,"[CHA carousel] random start=%d scroll sound=%s\n",random_start,mute_scroll?"Off":"On");
}
unsigned SDL_GetTicks(void){
 static unsigned(*next)(void);if(!next)next=dlsym(RTLD_NEXT,"SDL_GetTicks");unsigned ticks=next?next():0;
 if(enabled&&random_start&&!chosen&&(uintptr_t)__builtin_return_address(0)==0x50c04){
  chosen=1;uintptr_t list=*(uintptr_t*)0x78e64;
  if(list){uintptr_t first=*(uintptr_t*)(list+20),last=*(uintptr_t*)(list+24),control=*(uintptr_t*)(list+64);
   if(first&&last>=first&&last-first<=4096&&(last-first)%4==0&&control){
    unsigned count=(last-first)/4,value;int fd=open("/dev/urandom",O_RDONLY|O_NONBLOCK);
    if(count&&fd>=0){ssize_t bytes=read(fd,&value,sizeof(value));close(fd);if(bytes==sizeof(value)){
     unsigned index=value%count;unsigned *state=(unsigned*)control;
     if(state[0]==0&&state[1]>=index){state[0]=index;fprintf(stderr,"[CHA carousel] initial selection=%u of %u; file order preserved\n",index,count);}
    }}else if(fd>=0)close(fd);
   }
  }
 }
 return ticks;
}
int Mix_PlayChannelTimed(int channel,void *chunk,int loops,int limit){
 static int(*next)(int,void*,int,int);if(!next)next=dlsym(RTLD_NEXT,"Mix_PlayChannelTimed");
 if(enabled&&mute_scroll&&(uintptr_t)__builtin_return_address(0)==0x51034)return channel;
 return next?next(channel,chunk,loops,limit):-1;
}
