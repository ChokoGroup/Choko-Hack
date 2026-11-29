#define _GNU_SOURCE
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <ctype.h>
#include <dlfcn.h>
__asm__(".symver dlsym,dlsym@GLIBC_2.4");
typedef bool(*Environment)(unsigned,void*);
typedef struct{const char *key,*value;}Variable;
static Environment native;
static void(*set_real)(Environment);
static struct{char key[192],value[256];}defaults[512];
static unsigned count;
static bool proxy(unsigned command,void *data) {
 if((command==9||command==31)&&data){const char *dir=getenv("CHA_SF3_STATE");if(dir&&*dir){*(const char**)data=dir;return true;}}
 if(command==16&&data) {
  count=0;const Variable *v=data;
  for(;v->key;v++) {
   if(strncmp(v->key,"fbalpha2012_cps3_",strlen("fbalpha2012_cps3_")) || !v->value || strlen(v->key)>=sizeof(defaults[0].key))continue;
   const char *begin=strchr(v->value,';');if(!begin)continue;begin++;while(isspace((unsigned char)*begin))begin++;
   const char *end=strchr(begin,'|');size_t n=end?(size_t)(end-begin):strlen(begin);
   if(!n||n>=sizeof(defaults[0].value)||count==512)continue;
   strcpy(defaults[count].key,v->key);memcpy(defaults[count].value,begin,n);defaults[count].value[n]=0;count++;
  }
  if(native)native(command,data);
  fprintf(stderr,"[CHA SF3] captured %u CPS3 default options\n",count);
  return true;
 }
 if(command==15&&data) {
  Variable *v=data;const char *profile=getenv("CHA_SF3_PROFILE");
  if(v->key && !strcmp(v->key,"fbalpha2012_cps3_samplerate")){const char *rate=getenv("CHA_SF3_RATE");v->value=rate&&!strcmp(rate,"32000")?"32000":"44100";return true;}
  if(v->key && !strcmp(v->key,"fbalpha2012_cps3_frameskip")){v->value=profile&&!strcmp(profile,"skip")?"1":"0";return true;}
  bool ok=native?native(command,data):false;if(ok&&v->value)return true;
  if(v->key)for(unsigned i=0;i<count;i++)if(!strcmp(v->key,defaults[i].key)){v->value=defaults[i].value;return true;}
  v->value=NULL;return false;
 }
 return native?native(command,data):false;
}
static void set_environment(Environment cb){native=cb;count=0;set_real(proxy);}
void *SDL_LoadFunction(void *h,const char *name){static void*(*next)(void*,const char*);if(!next)next=dlsym(RTLD_NEXT,"SDL_LoadFunction");if(!next)return NULL;void *p=next(h,name);if(p&&!strcmp(name,"retro_set_environment")){set_real=p;return set_environment;}return p;}

/* Only the optional dedicated audio-buffer trial changes the device buffer. */
typedef struct {int freq;unsigned short format;unsigned char channels,silence;unsigned short samples,padding;unsigned size;void (*callback)(void*,unsigned char*,int);void *userdata;} AudioSpec;
unsigned SDL_OpenAudioDevice(const char *name,int capture,const AudioSpec *want,AudioSpec *got,int changes) {
 static unsigned(*next)(const char*,int,const AudioSpec*,AudioSpec*,int);
 if(!next)next=dlsym(RTLD_NEXT,"SDL_OpenAudioDevice");
 if(!next)return 0;
 const char *setting=getenv("CHA_SF3_BUFFER"),*rate=getenv("CHA_SF3_RATE");AudioSpec local;
 if((setting||rate)&&!capture&&want&&want->samples==512&&want->channels==2&&!want->callback){
  local=*want;if(setting&&!strcmp(setting,"1024"))local.samples=1024;
  /* If ALSA needs a different hardware rate, let SDL convert rather than
   * silently treating the core's 32 kHz PCM as another frequency. */
  unsigned device=next(name,capture,&local,got,rate?changes&~1:changes);
  fprintf(stderr,"[CHA SF3 audio] trial: device=%u requested=%dHz/%u samples obtained=%dHz/%u samples\n",device,local.freq,local.samples,got?got->freq:0,got?got->samples:0);return device;
 }
 return next(name,capture,want,got,changes);
}
