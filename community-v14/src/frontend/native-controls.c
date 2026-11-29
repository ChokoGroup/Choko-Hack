#define _GNU_SOURCE
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/mman.h>
extern int old_sscanf(const char*,const char*,...);
__asm__(".symver old_sscanf,sscanf@GLIBC_2.4");
__attribute__((constructor)) static void start(void){
 const char *flag=getenv("CHA_SYSTEM_CONTROLS");if(!flag||strcmp(flag,"1"))return;
 char path[512];ssize_t n=readlink("/proc/self/exe",path,sizeof(path)-1);if(n<=0||n>=(ssize_t)sizeof(path)-1)return;path[n]=0;const char *base=strrchr(path,'/');if(strcmp(base?base+1:path,"capcom"))return;
 /* Native 1.71: both Start and both Coin paths converge on this call to
  * write controller.txt and reboot. Leave the explicit startup action intact. */
 uintptr_t address=0x18794;FILE *f=fopen("/proc/self/maps","r");if(!f)return;
 char line[512],perms[8];unsigned long lo,hi;int mapped=0;
 while(fgets(line,sizeof(line),f))if(old_sscanf(line,"%lx-%lx %7s",&lo,&hi,perms)==3&&lo<=address&&hi>=address+4&&perms[0]=='r'&&perms[2]=='x'){mapped=1;break;}
 fclose(f);if(!mapped||*(volatile uint32_t*)address!=0xeb008dfe){fprintf(stderr,"[CHA controls] unsupported native hotkey code; retaining original mapping\n");return;}
 long ps=sysconf(_SC_PAGESIZE);if(ps<=0)return;uintptr_t page=address&~((uintptr_t)ps-1);
 if(mprotect((void*)page,ps,PROT_READ|PROT_WRITE|PROT_EXEC))return;
 *(volatile uint32_t*)address=0xe1a00000;__builtin___clear_cache((char*)address,(char*)address+4);
 mprotect((void*)page,ps,PROT_READ|PROT_EXEC);
 fprintf(stderr,"[CHA controls] native two-player Start/Coin joystick-mode shortcuts disabled\n");
}
