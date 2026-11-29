#define _GNU_SOURCE
#include "libretro.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <dlfcn.h>
__asm__(".symver dlsym,dlsym@GLIBC_2.4");
/* A standard libretro core: the native frontend sees stable entry points even
 * when a different backend is opened. Only one backend is resident at a time. */
#define MAX_CORES 16
#define MAX_ROUTES 256
#define MAX_OPTIONS 512
struct Named {char name[160],value[768];};
struct Option {char rom[160],key[192],value[256];};
static struct Named cores[MAX_CORES],routes[MAX_ROUTES],roms[MAX_ROUTES],dirs[MAX_CORES];
static struct Option options[MAX_OPTIONS];
static unsigned nc,nr,nrom,nd,no;static int parsed,valid;
static char rom_name[160],current_alias[160];
static struct {char key[192],value[256];} defaults[MAX_OPTIONS];static unsigned ndefaults;
#define FUNCTIONS(X) \
 X(retro_init) X(retro_deinit) X(retro_api_version) X(retro_get_system_info) X(retro_get_system_av_info) \
 X(retro_set_environment) X(retro_set_video_refresh) X(retro_set_audio_sample) X(retro_set_audio_sample_batch) \
 X(retro_set_input_poll) X(retro_set_input_state) X(retro_set_controller_port_device) \
 X(retro_reset) X(retro_run) X(retro_load_game) X(retro_unload_game) \
 X(retro_serialize_size) X(retro_serialize) X(retro_unserialize) \
 X(retro_cheat_reset) X(retro_cheat_set) X(retro_get_region) X(retro_get_memory_data) X(retro_get_memory_size)
struct Backend {void *handle;
#define FIELD(f) __typeof__(f) *f;
 FUNCTIONS(FIELD)
#undef FIELD
};
static struct Backend backend;static int initialized,loaded;
static unsigned frames;
static retro_environment_t environment;
static retro_video_refresh_t video;
static retro_audio_sample_t sample;
static retro_audio_sample_batch_t batch;
static retro_input_poll_t poll;
static retro_input_state_t input;
static unsigned ports[16];static unsigned char port_set[16];
static char *trim(char *s){while(isspace((unsigned char)*s))s++;char *e=s+strlen(s);while(e>s&&isspace((unsigned char)e[-1]))*--e=0;return s;}
static int copy(char *dst,size_t n,const char *src){if(!src||strlen(src)>=n)return 0;strcpy(dst,src);return 1;}
static int insert(struct Named *a,unsigned *n,unsigned max,const char *key,const char *value){
 if(*n==max||!key[0]||!value[0])return 0;
 for(unsigned i=0;i<*n;i++)if(!strcmp(a[i].name,key))return 0;
 if(!copy(a[*n].name,sizeof(a[*n].name),key)||!copy(a[*n].value,sizeof(a[*n].value),value))return 0;
 (*n)++;return 1;
}
static const char *lookup(const struct Named *a,unsigned n,const char *key){for(unsigned i=0;i<n;i++)if(!strcmp(a[i].name,key))return a[i].value;return NULL;}
static void parse(void){
 if(parsed)return;
 parsed=1;valid=0;
 const char *path=getenv("CHA_ROUTER_CONFIG");if(!path)path="/opt/capcom/core-router/routes.conf";
 FILE *f=fopen(path,"r");if(!f){fprintf(stderr,"[CHA router] cannot read %s\n",path);return;}
 char line[1280],section[192]="";unsigned lineno=0;int ok=1;
 while(fgets(line,sizeof(line),f)){
  lineno++;if(!strchr(line,'\n')&&!feof(f)){ok=0;break;}
  char *s=trim(line);if(!*s||*s=='#'||*s==';')continue;
  if(*s=='['){char *end=strchr(s,']');if(!end||end[1]){ok=0;break;}*end=0;if(!copy(section,sizeof(section),s+1)){ok=0;break;}continue;}
  char *eq=strchr(s,'=');if(!eq){ok=0;break;}*eq=0;char *key=trim(s),*value=trim(eq+1);
  if(!strcmp(section,"cores")){ok=value[0]=='/'&&insert(cores,&nc,MAX_CORES,key,value);}
  else if(!strcmp(section,"routes")){ok=!strchr(key,'/')&&insert(routes,&nr,MAX_ROUTES,key,value);}
  else if(!strcmp(section,"roms")){ok=value[0]=='/'&&insert(roms,&nrom,MAX_ROUTES,key,value);}
  else if(!strcmp(section,"save_dirs")){ok=value[0]=='/'&&insert(dirs,&nd,MAX_CORES,key,value);}
  else if(!strncmp(section,"options:",8)){
   ok=no<MAX_OPTIONS&&copy(options[no].rom,sizeof(options[no].rom),section+8)&&copy(options[no].key,sizeof(options[no].key),key)&&copy(options[no].value,sizeof(options[no].value),value);
   if(ok){for(unsigned i=0;i<no;i++)if(!strcmp(options[i].rom,options[no].rom)&&!strcmp(options[i].key,key))ok=0;no++;}
  }else ok=0;
  if(!ok)break;
 }
 if(ferror(f))ok=0;
 fclose(f);
 const char *def=lookup(routes,nr,"default");if(!def||!lookup(cores,nc,def))ok=0;
 for(unsigned i=0;i<nr;i++)if(!lookup(cores,nc,routes[i].value))ok=0;
 for(unsigned i=0;i<nd;i++)if(!lookup(cores,nc,dirs[i].name))ok=0;
 if(!ok){fprintf(stderr,"[CHA router] invalid config near line %u; refusing launch\n",lineno);return;}
 valid=1;fprintf(stderr,"[CHA router] %u cores, %u routes loaded\n",nc,nr);
}
static bool env(unsigned command,void *data){
 const char *native_default=lookup(routes,nr,"default");
 int passthrough=native_default&&!strcmp(current_alias,native_default);
 if((command==RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY||command==RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY)&&data){
  const char *dir=lookup(dirs,nd,current_alias);if(dir){*(const char**)data=dir;return true;}
 }
 if(command==RETRO_ENVIRONMENT_SET_VARIABLES&&data){
  if(passthrough){ndefaults=0;return environment?environment(command,data):false;}
  ndefaults=0;const struct retro_variable *v=data;
  for(;v->key;v++){
   if(!v->value||ndefaults==MAX_OPTIONS)continue;
   const char *start=strchr(v->value,';');if(!start)continue;start++;while(isspace((unsigned char)*start))start++;
   const char *end=strchr(start,'|');size_t n=end?(size_t)(end-start):strlen(start);
   if(!n||n>=sizeof(defaults[0].value)||!copy(defaults[ndefaults].key,sizeof(defaults[0].key),v->key))continue;
   memcpy(defaults[ndefaults].value,start,n);defaults[ndefaults].value[n]=0;ndefaults++;
  }
  if(environment)environment(command,data);
  return true;
 }
 if(command==RETRO_ENVIRONMENT_GET_VARIABLE&&data){
  struct retro_variable *v=data;if(!v->key)return false;
  /* The Capcom frontend copies frames into an RGB565 streaming texture. */
  if(!strcmp(v->key,"fbneo-allow-depth-32")){v->value="disabled";return true;}
  for(unsigned i=0;i<no;i++)if(!strcmp(options[i].rom,rom_name)&&!strcmp(options[i].key,v->key)){v->value=options[i].value;return true;}
  if(passthrough)return environment?environment(command,data):false;
  if(environment&&environment(command,data)&&v->value)return true;
  for(unsigned i=0;i<ndefaults;i++)if(!strcmp(defaults[i].key,v->key)){v->value=defaults[i].value;return true;}
  v->value=NULL;return false;
 }
 return environment?environment(command,data):false;
}
static void drop(void){
 if(!backend.handle)return;
 if(loaded){backend.retro_unload_game();loaded=0;}
 if(initialized){backend.retro_deinit();initialized=0;}
 dlclose(backend.handle);memset(&backend,0,sizeof(backend));current_alias[0]=0;ndefaults=0;
}
static int activate(const char *alias){
 if(!alias)return 0;
 if(backend.handle&&!strcmp(current_alias,alias))return 1;
 drop();const char *path=lookup(cores,nc,alias);if(!path)return 0;
 struct Backend candidate={0};candidate.handle=dlopen(path,RTLD_NOW|RTLD_LOCAL);
 if(!candidate.handle){fprintf(stderr,"[CHA router] cannot open %s: %s\n",alias,dlerror());return 0;}
#define RESOLVE(f) candidate.f=dlsym(candidate.handle,#f);if(!candidate.f){fprintf(stderr,"[CHA router] %s missing %s\n",alias,#f);dlclose(candidate.handle);return 0;}
 FUNCTIONS(RESOLVE)
#undef RESOLVE
 if(candidate.retro_api_version()!=RETRO_API_VERSION){dlclose(candidate.handle);return 0;}
 backend=candidate;copy(current_alias,sizeof(current_alias),alias);
 backend.retro_set_environment(env);
 backend.retro_set_video_refresh(video);backend.retro_set_audio_sample(sample);backend.retro_set_audio_sample_batch(batch);
 backend.retro_set_input_poll(poll);backend.retro_set_input_state(input);
 backend.retro_init();initialized=1;
 for(unsigned i=0;i<16;i++)if(port_set[i])backend.retro_set_controller_port_device(i,ports[i]);
 fprintf(stderr,"[CHA router] activated %s\n",alias);return 1;
}
void retro_set_environment(retro_environment_t cb){environment=cb;}
void retro_set_video_refresh(retro_video_refresh_t cb){video=cb;if(backend.handle)backend.retro_set_video_refresh(cb);}
void retro_set_audio_sample(retro_audio_sample_t cb){sample=cb;if(backend.handle)backend.retro_set_audio_sample(cb);}
void retro_set_audio_sample_batch(retro_audio_sample_batch_t cb){batch=cb;if(backend.handle)backend.retro_set_audio_sample_batch(cb);}
void retro_set_input_poll(retro_input_poll_t cb){poll=cb;if(backend.handle)backend.retro_set_input_poll(cb);}
void retro_set_input_state(retro_input_state_t cb){input=cb;if(backend.handle)backend.retro_set_input_state(cb);}
void retro_init(void){parse();}
void retro_deinit(void){drop();parsed=valid=0;nc=nr=nrom=nd=no=0;rom_name[0]=0;}
unsigned retro_api_version(void){return RETRO_API_VERSION;}
void retro_get_system_info(struct retro_system_info *info){memset(info,0,sizeof(*info));info->library_name="CHA arcade router";info->library_version="0.1-test";info->valid_extensions="zip";info->need_fullpath=true;info->block_extract=true;}
void retro_get_system_av_info(struct retro_system_av_info *info){
 memset(info,0,sizeof(*info));if(loaded)backend.retro_get_system_av_info(info);
 else {info->geometry.base_width=384;info->geometry.base_height=224;info->geometry.max_width=512;info->geometry.max_height=512;info->geometry.aspect_ratio=4.0f/3.0f;info->timing.fps=60;info->timing.sample_rate=44100;}
}
bool retro_load_game(const struct retro_game_info *game){
 parse();if(!valid||!game||!game->path)return false;
 if(loaded){backend.retro_unload_game();loaded=0;}
 const char *base=strrchr(game->path,'/');base=base?base+1:game->path;
 if(!copy(rom_name,sizeof(rom_name),base))return false;
 const char *alias=lookup(routes,nr,rom_name);if(!alias)alias=lookup(routes,nr,"default");
 if(!activate(alias))return false;
 struct retro_game_info routed=*game;const char *override=lookup(roms,nrom,rom_name);
 if(override){routed.path=override;routed.data=NULL;routed.size=0;}
 loaded=backend.retro_load_game(&routed);
 frames=0;
 fprintf(stderr,"[CHA router] %s -> %s: %s\n",rom_name,alias,loaded?"loaded":"load failed");
 if(!loaded)drop();
 return loaded;
}
void retro_unload_game(void){if(loaded){backend.retro_unload_game();loaded=0;}/* Native frontend can query metadata before another game. Keep core until switch. */}
void retro_set_controller_port_device(unsigned p,unsigned d){if(p<16){ports[p]=d;port_set[p]=1;}if(initialized)backend.retro_set_controller_port_device(p,d);}
void retro_reset(void){if(loaded)backend.retro_reset();}
void retro_run(void){if(loaded){backend.retro_run();if(frames++==0)fprintf(stderr,"[CHA router] first frame completed: %s (%s)\n",rom_name,current_alias);}}
size_t retro_serialize_size(void){return loaded?backend.retro_serialize_size():0;}
bool retro_serialize(void *data,size_t size){return loaded&&backend.retro_serialize(data,size);}
bool retro_unserialize(const void *data,size_t size){return loaded&&backend.retro_unserialize(data,size);}
void retro_cheat_reset(void){if(loaded)backend.retro_cheat_reset();}
void retro_cheat_set(unsigned i,bool e,const char *c){if(loaded)backend.retro_cheat_set(i,e,c);}
unsigned retro_get_region(void){return loaded?backend.retro_get_region():RETRO_REGION_NTSC;}
void *retro_get_memory_data(unsigned id){return loaded?backend.retro_get_memory_data(id):NULL;}
size_t retro_get_memory_size(unsigned id){return loaded?backend.retro_get_memory_size(id):0;}
bool retro_load_game_special(unsigned type,const struct retro_game_info *games,size_t count){(void)type;(void)games;(void)count;return false;}
