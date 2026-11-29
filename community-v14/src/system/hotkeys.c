#define _GNU_SOURCE
#undef _TIME_BITS
#define _TIME_BITS 32
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <time.h>
#include <fcntl.h>
#include <sys/ioctl.h>
#include <linux/input.h>
#include <errno.h>
#ifndef HOTKEY_SELF_TEST
#include "fel-shortcut.h"
#endif
#ifdef HOTKEY_SELF_TEST
#include <assert.h>
#endif
__asm__(".symver clock_gettime,clock_gettime@GLIBC_2.17");
extern int old_ioctl(int,unsigned long,...);
__asm__(".symver old_ioctl,ioctl@GLIBC_2.4");
enum Action {NONE,RESTART,SHUTDOWN,FEL_DIALOG,SAFE_RESTART};
struct State {int armed,neutral,holding;enum Action candidate;uint64_t neutral_since,held_since;};
static enum Action update(struct State *s,unsigned buttons,uint64_t now){
 if(!s->armed){
  if(!buttons){if(!s->neutral){s->neutral=1;s->neutral_since=now;}if(now-s->neutral_since>=300)s->armed=1;}
  else s->neutral=0;
  return NONE;
 }
 enum Action a=NONE;
 /* Each player's byte is BTN_JOYSTICK..+7. Start/Coin are bits 6/7.
  * The original Choko D+Coin shutdown pattern is bits 0/7 per player. */
 if((buttons&0xc1c1)==0xc1c1)a=FEL_DIALOG;
 else if((buttons&0xc0c0)==0xc0c0)a=RESTART;
 else if(buttons==0x4141)a=SAFE_RESTART;
 else if(buttons==0x8181)a=SHUTDOWN;
 if(a==NONE){s->holding=0;s->candidate=NONE;return NONE;}
 if(!s->holding||s->candidate!=a){s->holding=1;s->candidate=a;s->held_since=now;return NONE;}
 if(now-s->held_since<(2000u))return NONE;
 s->armed=0;s->neutral=0;s->holding=0;return a;
}
#ifndef HOTKEY_SELF_TEST
static uint64_t millis(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return (uint64_t)t.tv_sec*1000+t.tv_nsec/1000000;}
static void show_fel_prompt(void)
{
 struct sockaddr_un address;
 socklen_t length=fel_socket_address(&address);
 uint32_t requested=fel_monotonic_ms();
 int fd=socket(AF_UNIX,SOCK_DGRAM|SOCK_NONBLOCK|SOCK_CLOEXEC,0);
 if(fd<0)return;
 if(sendto(fd,&requested,sizeof(requested),0,(struct sockaddr *)&address,length)<0)
  puts("[CHA hotkeys] no FEL confirmation screen is available");
 close(fd);
}

static int read_state(int fd,unsigned *buttons){
 unsigned char keys[(KEY_MAX+8)/8];memset(keys,0,sizeof(keys));
 if(old_ioctl(fd,EVIOCGKEY(sizeof(keys)),keys)<0)return 0;
 *buttons=0;for(unsigned i=0;i<8;i++){unsigned key=BTN_JOYSTICK+i;if(keys[key/8]&(1u<<(key%8)))*buttons|=1u<<i;}
 return 1;
}
int main(void){
 setvbuf(stdout,NULL,_IOLBF,0);struct State state={0};int fd[2]={-1,-1};struct timespec delay={0,50000000};
 puts("[CHA hotkeys] both players Start+Coin 2s: restart; both players Start+D 2s: safe restart; both players D+Coin 2s: safe shutdown; both players Start+Coin+D 2s: FEL confirmation; release buttons to arm");
 for(;;){
  if(fd[0]<0||fd[1]<0){
   for(unsigned i=0;i<2;i++){if(fd[i]>=0)close(fd[i]);fd[i]=open(i?"/dev/input/event3":"/dev/input/event2",O_RDONLY|O_NONBLOCK);if(fd[i]>=0){char name[160]={0};old_ioctl(fd[i],EVIOCGNAME(sizeof(name)),name);printf("[CHA hotkeys] P%u device event%u: %s\n",i+1,i+2,name);}}
   memset(&state,0,sizeof(state));
   if(fd[0]<0||fd[1]<0){struct timespec retry={0,500000000};nanosleep(&retry,NULL);continue;}
  }
  unsigned first,second;
  if(!read_state(fd[0],&first)||!read_state(fd[1],&second)){close(fd[0]);close(fd[1]);fd[0]=fd[1]=-1;memset(&state,0,sizeof(state));struct timespec retry={0,500000000};nanosleep(&retry,NULL);continue;}
  enum Action action=update(&state,first|(second<<8),millis());
  if(action==FEL_DIALOG){show_fel_prompt();}
  else if(action!=NONE){
   printf("[CHA hotkeys] %s requested after %u-second hold\n",action==SHUTDOWN?"shutdown":"restart",2u);fflush(stdout);close(fd[0]);close(fd[1]);fd[0]=fd[1]=-1;
   pid_t child=fork();if(child<0){perror("[CHA hotkeys] fork");continue;}
   if(child==0){execl("/etc/init.d/S11chokopoweroff","S11chokopoweroff",action==SHUTDOWN?"poweroffnow":"rebootnow",(char*)NULL);perror("[CHA hotkeys] handler");_exit(1);}return 0;
  }
  nanosleep(&delay,NULL);
 }
}
#else
static enum Action feed(struct State*s,unsigned b,uint64_t t){return update(s,b,t);}
static void arm(struct State*s){assert(feed(s,0,0)==NONE);assert(feed(s,0,300)==NONE);assert(s->armed);}
int main(void){
 struct State s={0};
 assert(feed(&s,0xc0c0,0)==NONE);assert(feed(&s,0xc0c0,5000)==NONE);assert(!s.armed);
 memset(&s,0,sizeof(s));arm(&s);assert(feed(&s,0xc0c0,500)==NONE);assert(feed(&s,0xc0c0,2499)==NONE);assert(feed(&s,0xc0c0,2500)==RESTART);assert(feed(&s,0xc0c0,9000)==NONE);
 memset(&s,0,sizeof(s));arm(&s);assert(feed(&s,0x8181,500)==NONE);assert(feed(&s,0x8181,2500)==SHUTDOWN);
 memset(&s,0,sizeof(s));arm(&s);feed(&s,0xc0c0,500);feed(&s,0,2000);assert(feed(&s,0xc0c0,3500)==NONE);assert(feed(&s,0xc0c0,5499)==NONE);assert(feed(&s,0xc0c0,5500)==RESTART);
 memset(&s,0,sizeof(s));arm(&s);feed(&s,0xc0c0,500);assert(feed(&s,0x8181,2000)==NONE);assert(feed(&s,0x8181,3999)==NONE);assert(feed(&s,0x8181,4000)==SHUTDOWN);
 for(unsigned buttons=0;buttons<65536;buttons++){memset(&s,0,sizeof(s));arm(&s);assert(feed(&s,buttons,500)==NONE);enum Action want=(buttons&0xc1c1)==0xc1c1?FEL_DIALOG:(buttons&0xc0c0)==0xc0c0?RESTART:buttons==0x8181?SHUTDOWN:buttons==0x4141?SAFE_RESTART:NONE;assert(feed(&s,buttons,2499)==NONE);assert(feed(&s,buttons,2500)==want);}
 memset(&s,0,sizeof(s));arm(&s);
 assert(feed(&s,0xc0c0,500)==NONE);
 assert(feed(&s,0xc1c1,1000)==NONE);
 assert(feed(&s,0xc1c1,2999)==NONE);
 assert(feed(&s,0xc1c1,3000)==FEL_DIALOG);
 assert(feed(&s,0xc0c0,9500)==NONE);
 puts("PASS 2-second FEL, 2-second restart, 2-second safe restart and shutdown, boot release-to-arm, interrupted holds, action changes and all 65536 button masks");return 0;
}
#endif
