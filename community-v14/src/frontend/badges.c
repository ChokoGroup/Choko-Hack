#define _GNU_SOURCE
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <unistd.h>
#include <sys/mman.h>
#include <dlfcn.h>
#include <elf.h>
#include "game-options.h"
__asm__(".symver dlsym,dlsym@GLIBC_2.4");
extern int old_sscanf(const char*,const char*,...);
__asm__(".symver old_sscanf,sscanf@GLIBC_2.4");
typedef struct {char rom[160],system[24],genre[64],year[8];} Metadata;
typedef struct {char *data;unsigned length;char storage[16];} NativeString;
static Metadata entries[256],*current;
static unsigned count;static int enabled;
static void *surfaces[2],*native_textures[2],*native_owners[2];
static struct {void *renderer,*texture;char system[24];} textures[16];
static int valid_system(const char *s){if(!s||!*s)return 0;for(;*s;s++)if(!(*s>='a'&&*s<='z')&&!isdigit((unsigned char)*s)&&*s!='_'&&*s!='-')return 0;return 1;}
static int load_metadata(void){
 const char *path=getenv("CHA_METADATA_FILE");if(!path)path="/opt/capcom/cha-metadata/metadata.tsv";
 FILE *f=fopen(path,"r");if(!f)return 0;char line[384];int ok=1;
 while(fgets(line,sizeof(line),f)){
  if(line[0]=='#'||line[0]=='\n')continue;
  char *nl=strchr(line,'\n');if(nl)*nl=0;else if(!feof(f)){ok=0;break;}
  char *p=line,*fields[4];for(int i=0;i<4;i++)fields[i]=strsep(&p,"\t");
  if(count==256||p||!fields[3]||!fields[0][0]||strlen(fields[0])>=160||strlen(fields[1])>=24||strlen(fields[2])>=64||strlen(fields[3])!=4||!valid_system(fields[1])){ok=0;break;}
  for(unsigned i=0;i<4;i++)if(!isdigit((unsigned char)fields[3][i]))ok=0;
  for(unsigned i=0;i<count;i++)if(!strcmp(entries[i].rom,fields[0]))ok=0;
  if(!ok)break;
  Metadata *e=&entries[count++];strcpy(e->rom,fields[0]);strcpy(e->system,fields[1]);strcpy(e->genre,fields[2]);strcpy(e->year,fields[3]);
 }
 if(ferror(f))ok=0;
 fclose(f);return ok&&count;
}
static Metadata *lookup(void *game){
 if(!game)return NULL;
 NativeString *s=(NativeString*)((char*)game+24);
 if(!s->data||s->length==0||s->length>=160)return NULL;
 for(unsigned i=0;i<count;i++)if(strlen(entries[i].rom)==s->length&&!memcmp(entries[i].rom,s->data,s->length))return &entries[i];
 return NULL;
}
static void *make_string(void *out,const char *value){void *(*ctor)(void*,const char*)=(void*)0x46364;return ctor(out,value);}
static int system_name(void *game){
 current=lookup(game);
 if(current)return !strcmp(current->system,"cps1")?1:2;
 const NativeString *s=(const NativeString*)((char*)game+144);return s->data&&s->length==1&&s->data[0]=='1'?1:2;
}
static void *genre_name(void *out,void *game){
 Metadata *m=lookup(game);if(m)return make_string(out,m->genre);
 NativeString *s=(NativeString*)((char*)game+168);const char *g="";
 if(s->data&&s->length==1)switch(s->data[0]){case 'S':g="Shoot 'em up";break;case 'B':g="Beat 'em up";break;case 'Z':g="Puzzle";break;case 'F':g="Fighter";break;case 'P':g="Platformer";break;case 'R':g="Sports";break;}
 return make_string(out,g);
}
static void *year_name(void *out,void *game){Metadata *m=lookup(game);NativeString *s=(NativeString*)((char*)game+120);return make_string(out,m?m->year:s->data);}
int SDL_RenderCopy(void *,void *,const void *,const void *);
#include "genre-order.c"
__attribute__((constructor)) static void start(void){
 const char *flag=getenv("CHA_BADGES");if(!flag||strcmp(flag,"1"))return;
 char executable[512];ssize_t length=readlink("/proc/self/exe",executable,sizeof(executable)-1);if(length<=0||length>=(ssize_t)sizeof(executable)-1)return;executable[length]=0;
 const char *base=strrchr(executable,'/');if(strcmp(base?base+1:executable,"capcom"))return;
 FILE *f=fopen("/proc/self/exe","rb");Elf32_Ehdr eh;if(!f)return;
 int ok=fread(&eh,1,sizeof(eh),f)==sizeof(eh)&&!memcmp(eh.e_ident,ELFMAG,SELFMAG)&&eh.e_ident[EI_CLASS]==ELFCLASS32&&eh.e_type==ET_EXEC&&eh.e_machine==EM_ARM;fclose(f);if(!ok)return;
 struct {uintptr_t address;uint32_t words[3];void *fn;} hooks[]={
  {0x4652c,{0xe92d4070,0xe24dd008,0xe5905090},system_name},
  {0x465d8,{0xe92d4070,0xe28150a8,0xe3001174},genre_name},
  {0x465ac,{0xe2803008,0xe92d4010,0xe1a04000},year_name}};
 for(unsigned i=0;i<3;i++){
  int mapped=0;f=fopen("/proc/self/maps","r");if(!f)return;char line[512],perms[8];unsigned long lo,hi;
  while(fgets(line,sizeof(line),f))if(old_sscanf(line,"%lx-%lx %7s",&lo,&hi,perms)==3&&lo<=hooks[i].address&&hi>=hooks[i].address+12&&perms[0]=='r'&&perms[2]=='x'){mapped=1;break;}
  fclose(f);if(!mapped||memcmp((void*)hooks[i].address,hooks[i].words,12)){fprintf(stderr,"[CHA badges] unsupported native executable; retaining original labels\n");return;}
 }
 install_genre_order();
 if(!load_metadata()){fprintf(stderr,"[CHA badges] missing or invalid metadata; retaining original labels\n");return;}
 long ps=sysconf(_SC_PAGESIZE);if(ps<=0)return;uintptr_t page=hooks[0].address&~((uintptr_t)ps-1);
 for(unsigned i=0;i<3;i++)if((hooks[i].address&~((uintptr_t)ps-1))!=page)return;
 if(mprotect((void*)page,ps,PROT_READ|PROT_WRITE|PROT_EXEC))return;
 for(unsigned i=0;i<3;i++){uint32_t *p=(void*)hooks[i].address;p[0]=0xe59fc000;p[1]=0xe12fff1c;p[2]=(uintptr_t)hooks[i].fn;__builtin___clear_cache((char*)p,(char*)p+12);}
 mprotect((void*)page,ps,PROT_READ|PROT_EXEC);enabled=1;fprintf(stderr,"[CHA badges] native display hooks enabled for %u catalogue entries\n",count);
}
void *IMG_Load(const char *path){
 static void*(*next)(const char*);if(!next)next=dlsym(RTLD_NEXT,"IMG_Load");if(!next)return NULL;void *s=next(path);
 if(enabled&&s&&path){if(!strcmp(path,"assets/CP1.png")||strstr(path,"/assets/CP1.png"))surfaces[0]=s;if(!strcmp(path,"assets/CP2.png")||strstr(path,"/assets/CP2.png"))surfaces[1]=s;}
 return s;
}
void *SDL_CreateTextureFromSurface(void *r,void *s){
 static void*(*next)(void*,void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_CreateTextureFromSurface");if(!next)return NULL;void *t=next(r,s);
 for(unsigned i=0;i<2;i++)if(s&&s==surfaces[i]){native_textures[i]=t;native_owners[i]=r;surfaces[i]=NULL;}
 return t;
}
void SDL_FreeSurface(void *s){static void(*next)(void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_FreeSurface");for(unsigned i=0;i<2;i++)if(s==surfaces[i])surfaces[i]=NULL;if(next)next(s);}
void SDL_DestroyTexture(void *t){
 static void(*next)(void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_DestroyTexture");
 for(unsigned i=0;i<2;i++)if(t==native_textures[i])native_textures[i]=native_owners[i]=NULL;
 for(unsigned i=0;i<16;i++)if(t==textures[i].texture)memset(&textures[i],0,sizeof(textures[i]));
 if(next)next(t);
}
void SDL_DestroyRenderer(void *r){
 static void(*next)(void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_DestroyRenderer");
 cha_list_renderer_destroyed(r);
 for(unsigned i=0;i<2;i++)if(r==native_owners[i])native_textures[i]=native_owners[i]=NULL;
 for(unsigned i=0;i<16;i++)if(r==textures[i].renderer)memset(&textures[i],0,sizeof(textures[i]));
 if(next)next(r);
}
static void *badge(void *renderer,const char *system){
 unsigned slot=16;
 for(unsigned i=0;i<16;i++){if(textures[i].texture&&textures[i].renderer==renderer&&!strcmp(textures[i].system,system))return textures[i].texture;if(!textures[i].texture)slot=i;}
 if(slot==16)return NULL;
 void*(*load)(const char*)=dlsym(RTLD_NEXT,"IMG_Load");void*(*create)(void*,void*)=dlsym(RTLD_NEXT,"SDL_CreateTextureFromSurface");void(*free_surface)(void*)=dlsym(RTLD_NEXT,"SDL_FreeSurface");if(!load||!create||!free_surface)return NULL;
 char path[256];const char *root=getenv("CHA_BADGE_DIR");if(!root)root="/opt/capcom/cha-metadata/systems";if(snprintf(path,sizeof(path),"%s/%s.png",root,system)>=(int)sizeof(path))return NULL;
 void *surface=load(path);if(!surface)return NULL;void *texture=create(renderer,surface);free_surface(surface);if(!texture)return NULL;
 textures[slot].renderer=renderer;textures[slot].texture=texture;strcpy(textures[slot].system,system);return texture;
}
int SDL_RenderCopy(void *r,void *t,const void *src,const void *dest){
 static int(*next)(void*,void*,const void*,const void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_RenderCopy");if(!next)return -1;
 /* Only the selected-game platform label; option-screen images stay native. */
 uintptr_t caller=(uintptr_t)__builtin_return_address(0);
 if(enabled&&current&&t&&t==native_textures[1]&&caller==0x510f8&&strcmp(current->system,"cps2")){
  void *replacement=badge(r,current->system);if(replacement)t=replacement;
 }
 return next(r,t,src,dest);
}
