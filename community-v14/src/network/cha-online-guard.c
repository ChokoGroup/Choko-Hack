#define _GNU_SOURCE
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dlfcn.h>
#include <pthread.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#ifdef __arm__
/* CHA firmware uses glibc 2.28; avoid the newer merged-libdl symbol version. */
__asm__(".symver dlsym,dlsym@GLIBC_2.4");
__asm__(".symver pthread_once,pthread_once@GLIBC_2.4");
#endif
enum { URL=10002, DATA=10001, WRITE=20011, EFFECTIVE_URL=0x100001,
       RESPONSE_CODE=0x200002, CONTENT_TYPE=0x100012 };
typedef size_t (*writer)(char *,size_t,size_t,void *);
typedef struct state { void *handle,*data; writer write; char *url;
    struct state *next; } state;
static state *states;
static pthread_mutex_t lock=PTHREAD_MUTEX_INITIALIZER;
static int (*setopt_real)(void *,int,...);
static int (*perform_real)(void *);
static int (*getinfo_real)(void *,int,...);
static void (*cleanup_real)(void *);
static pthread_once_t once=PTHREAD_ONCE_INIT;
static void init(void) {
    setopt_real=dlsym(RTLD_NEXT,"curl_easy_setopt");
    perform_real=dlsym(RTLD_NEXT,"curl_easy_perform");
    getinfo_real=dlsym(RTLD_NEXT,"curl_easy_getinfo");
    cleanup_real=dlsym(RTLD_NEXT,"curl_easy_cleanup");
}
static state *lookup(void *h) {
    state *s; for(s=states;s;s=s->next) if(s->handle==h) return s;
    s=calloc(1,sizeof(*s)); if(s) {s->handle=h;s->next=states;states=s;} return s;
}
int curl_easy_setopt(void *h,int opt,...) {
    pthread_once(&once,init); if(!setopt_real) return 2;
    va_list ap; va_start(ap,opt); int result;
    if(opt<10000) {long x=va_arg(ap,long);result=setopt_real(h,opt,x);}
    else if(opt>=30000 && opt<40000) {
        int64_t x=va_arg(ap,int64_t);result=setopt_real(h,opt,x);
    } else if(opt>=40000) {void *x=va_arg(ap,void *);result=setopt_real(h,opt,x);}
    else {
        void *x=va_arg(ap,void *); result=setopt_real(h,opt,x);
        if(result==0 && (opt==URL || opt==DATA || opt==WRITE)) {
            pthread_mutex_lock(&lock); state *s=lookup(h);
            if(s) {if(opt==URL) {free(s->url);s->url=x?strdup(x):NULL;}
                else if(opt==DATA) s->data=x; else s->write=(writer)x;}
            pthread_mutex_unlock(&lock);
        }
    }
    va_end(ap);return result;
}
typedef struct { char *p;size_t n; } buffer;
static size_t collect(char *p,size_t size,size_t nmemb,void *v) {
    buffer *b=v;
    if(size && nmemb>SIZE_MAX/size) return 0;
    size_t n=size*nmemb;
    if(n>1048576-b->n) return 0;
    char *newp=realloc(b->p,b->n+n+1); if(!newp) return 0;
    b->p=newp;memcpy(b->p+b->n,p,n);b->n+=n;b->p[b->n]=0;return n;
}
static int service_url(const char *u) {
    const char *host="cha.tbbrds.com";size_t len=strlen(host);
    if(!u) return 0;
    if(!strncmp(u,"https://",8)) u+=8;
    else if(!strncmp(u,"http://",7)) u+=7;else return 0;
    return !strncmp(u,host,len) && (!u[len] || u[len]=='/' || u[len]==':');
}
static int challenge_url(const char *u) {
    const char *p=strstr(u,"://"); if(!p) return 0;
    p=strchr(p+3,'/');if(!p) return 0;
    return !strncmp(p,"/challenge",10) && (!p[10] || p[10]=='?');
}
/* Only the native worker's bare connectivity probe, never online data paths. */
static int link_probe_url(const char *u) {
    return u && (!strcmp(u,"https://cha.tbbrds.com") ||
                 !strcmp(u,"https://cha.tbbrds.com/"));
}
static int wlan_connected(void) {
    struct ifaddrs *list=NULL;
    if(getifaddrs(&list)) return 0;
    int connected=0;
    for(struct ifaddrs *p=list;p;p=p->ifa_next) {
        if(p->ifa_name && !strcmp(p->ifa_name,"wlan0") && p->ifa_addr &&
           p->ifa_addr->sa_family==AF_INET &&
           (p->ifa_flags&(IFF_UP|IFF_RUNNING))==(IFF_UP|IFF_RUNNING)) {
            uint32_t addr=ntohl(((struct sockaddr_in *)p->ifa_addr)->sin_addr.s_addr);
            if(addr && (addr>>24)!=127 && (addr>>16)!=0xa9fe) connected=1;
        }
    }
    freeifaddrs(list);
    return connected;
}
static int safe_body(buffer *b,int challenge) {
    if(!b->n) return 1;
    if(memchr(b->p,0,b->n)) return 0;
    /* None of the native service's record formats are HTML/XML. */
    if(memchr(b->p,'<',b->n) || memchr(b->p,'>',b->n)) return 0;
    if(challenge) {
        const char *p=b->p,*end=b->p+b->n;
        while(p<end) {
            const char *line=p;unsigned commas=0;
            while(p<end && *p!='\n') {if(*p==',') commas++;p++;}
            size_t len=p-line;if(len && line[len-1]=='\r') len--;
            if(len && (len>16384 || commas<3)) return 0;
            if(p<end) p++;
        }
    }
    return 1;
}
int curl_easy_perform(void *h) {
    pthread_once(&once,init);
    if(!perform_real || !setopt_real || !getinfo_real) return 2;
    pthread_mutex_lock(&lock);
    state *s=lookup(h);writer cb=s?s->write:NULL;void *data=s?s->data:NULL;
    char *url=s&&s->url?strdup(s->url):NULL;
    pthread_mutex_unlock(&lock);
    if(!service_url(url)) {free(url);return perform_real(h);}
    /* Fail closed if capture cannot be configured: do not expose an unsafe body. */
    if(!cb) {free(url);return 8;}
    if(link_probe_url(url)) {
        free(url);
        if(!wlan_connected()) return 7;
        char body[]="connected\n";
        return cb(body,1,sizeof(body)-1,data)==sizeof(body)-1 ? 0 : 23;
    }
    buffer b={0};
    int r=setopt_real(h,WRITE,collect);
    if(!r) r=setopt_real(h,DATA,&b);
    if(!r) r=perform_real(h);
    int restore1=setopt_real(h,WRITE,cb),restore2=setopt_real(h,DATA,data);
    long code=0;char *type=NULL,*effective=NULL;
    getinfo_real(h,RESPONSE_CODE,&code);getinfo_real(h,CONTENT_TYPE,&type);
    getinfo_real(h,EFFECTIVE_URL,&effective);
    if(!r && (restore1 || restore2)) r=2;
    if(!r && (code<200 || code>=300 || (type && strcasestr(type,"text/html"))
            || !service_url(effective?effective:url)
            || !safe_body(&b,challenge_url(url)))) {
        fprintf(stderr,"[CHA online guard] Rejected invalid service response (HTTP %ld, %zu bytes)\n",code,b.n);
        r=8; /* CURLE_WEIRD_SERVER_REPLY: native frontend skips failed requests. */
    }
    if(!r && b.n && cb(b.p,1,b.n,data)!=b.n) r=23;
    free(b.p);free(url);return r;
}
void curl_easy_cleanup(void *h) {
    pthread_once(&once,init);
    if(cleanup_real) cleanup_real(h);
    pthread_mutex_lock(&lock);state **p=&states;
    while(*p) {if((*p)->handle==h) {state *s=*p;*p=s->next;free(s->url);free(s);break;}p=&(*p)->next;}
    pthread_mutex_unlock(&lock);
}
