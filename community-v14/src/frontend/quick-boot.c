#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/mman.h>
#include <dlfcn.h>
#include <elf.h>
__asm__(".symver dlsym,dlsym@GLIBC_2.4");
extern int old_sscanf(const char*,const char*,...);
__asm__(".symver old_sscanf,sscanf@GLIBC_2.4");
static int enabled;
static void *koch_surface,*koch_texture;
struct Patch {uintptr_t addr;uint32_t before,after;};
static struct Patch patches[]={{0x3f084,0x828d3020,0xea0000e4},{0x184b0,0xe2807e7d,0xe1a07000},{0x185e4,0xe3590f7d,0xe3590000},{0x3eefc,0xe5945010,0xea000016}};
__attribute__((constructor)) static void start(void) {
 const char *flag=getenv("CHA_QUICK_BOOT");if(!flag||strcmp(flag,"1"))return;
 /* The launching script checks the complete executable SHA256 first. Check
  * executable mappings and every instruction again before changing memory. */
 FILE *f=fopen("/proc/self/exe","rb");Elf32_Ehdr eh;
 if(!f)return;
 int ok=fread(&eh,1,sizeof(eh),f)==sizeof(eh)&&!memcmp(eh.e_ident,ELFMAG,SELFMAG)&&eh.e_ident[EI_CLASS]==ELFCLASS32&&eh.e_type==ET_EXEC&&eh.e_machine==EM_ARM;
 fclose(f);
 if(!ok)return;
 for(unsigned i=0;i<4;i++){
  int found=0;f=fopen("/proc/self/maps","r");if(!f)return;char line[512],perms[8];unsigned long lo,hi;
  while(fgets(line,sizeof(line),f))if(old_sscanf(line,"%lx-%lx %7s",&lo,&hi,perms)==3&&lo<=patches[i].addr&&hi>=patches[i].addr+4&&perms[0]=='r'&&perms[2]=='x'){found=1;break;}
  fclose(f);if(!found||*(volatile uint32_t*)patches[i].addr!=patches[i].before){fprintf(stderr,"[CHA quick boot] unsupported executable; normal startup retained\n");return;}
 }
 long pagesize=sysconf(_SC_PAGESIZE);if(pagesize<=0)return;uintptr_t pages[4];unsigned opened=0;
 for(unsigned i=0;i<4;i++){
  pages[i]=patches[i].addr&~((uintptr_t)pagesize-1);
  if(mprotect((void*)pages[i],pagesize,PROT_READ|PROT_WRITE|PROT_EXEC)){
   for(unsigned j=0;j<opened;j++)mprotect((void*)pages[j],pagesize,PROT_READ|PROT_EXEC);
   fprintf(stderr,"[CHA quick boot] memory protection refused; normal startup retained\n");return;
  }opened++;
 }
 for(unsigned i=0;i<4;i++)*(volatile uint32_t*)patches[i].addr=patches[i].after;
 for(unsigned i=0;i<4;i++){__builtin___clear_cache((char*)patches[i].addr,(char*)patches[i].addr+4);mprotect((void*)pages[i],pagesize,PROT_READ|PROT_EXEC);}
 enabled=1;fprintf(stderr,"[CHA quick boot] branding player and branding-only waits bypassed\n");
}
void *IMG_Load(const char *path){static void*(*next)(const char*);if(!next)next=dlsym(RTLD_NEXT,"IMG_Load");if(!next)return NULL;if(enabled&&path&&strstr(path,"kochmedia.png"))path="assets/capcom-home-arcade-last.png";return next(path);}
void *SDL_CreateTextureFromSurface(void *r,void *s){static void*(*next)(void*,void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_CreateTextureFromSurface");if(!next)return NULL;void*t=next(r,s);if(enabled&&s&&s==koch_surface)koch_texture=t;return t;}
void SDL_FreeSurface(void *s){static void(*next)(void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_FreeSurface");if(s==koch_surface)koch_surface=NULL;if(next)next(s);}
void SDL_DestroyTexture(void *t){static void(*next)(void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_DestroyTexture");if(t==koch_texture)koch_texture=NULL;if(next)next(t);}
int SDL_RenderCopy(void*r,void*t,const void*s,const void*d){static int(*next)(void*,void*,const void*,const void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_RenderCopy");return next?next(r,t,s,d):-1;}
