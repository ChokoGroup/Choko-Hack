#define _GNU_SOURCE
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dlfcn.h>
#ifdef __arm__
__asm__(".symver dlsym,dlsym@GLIBC_2.4");
#endif
typedef struct {int x,y,w,h;} Rect;
typedef struct {const char *path;const void *data;size_t size;const char *meta;} Game;
typedef struct {unsigned w,h,maxw,maxh;float aspect;} Geometry;
typedef struct {Geometry geometry;double fps,rate;} AV;
typedef struct {const char *key,*value;} Variable;
typedef bool (*Environment)(unsigned,void *);
static Environment native_env;
static void (*real_set_env)(Environment),(*real_unload)(void),(*real_av)(AV*);
static bool (*real_load)(const Game*);
static int active;
static int rotation_failed;
static unsigned rotation;
static void *game_texture;
static float aspect=0.75f;
static const char *const stock_bezel_files[]={
 "bezel1l.png","bezel1r.png","bezel2l.png","bezel2r.png","bezel2t.png","bezel2b.png"
};
#define STOCK_BEZEL_COUNT (sizeof(stock_bezel_files)/sizeof(stock_bezel_files[0]))
static void *bezel_surfaces[STOCK_BEZEL_COUNT],*bezel_textures[STOCK_BEZEL_COUNT];
static void *bezel_renderers[STOCK_BEZEL_COUNT];
static int bezel_seen;
static bool force_portrait_bezel;
static struct {
 void *renderer, *texture;
 bool attempted;
} portrait_panel;
void *IMG_Load(const char *path) {
 static void *(*next)(const char*);if(!next)next=dlsym(RTLD_NEXT,"IMG_Load");if(!next)return NULL;
 void *surface=next(path);
 if(surface&&path) {
  const char *stock_path=strstr(path,"assets/retro/");
  if(stock_path)for(unsigned i=0;i<STOCK_BEZEL_COUNT;i++) {
   if(!strcmp(stock_path+sizeof("assets/retro/")-1,stock_bezel_files[i])) {
    __atomic_store_n(&bezel_surfaces[i],surface,__ATOMIC_RELEASE);
    break;
   }
  }
 }
 return surface;
}
void *SDL_CreateTextureFromSurface(void *renderer,void *surface) {
 static void *(*next)(void*,void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_CreateTextureFromSurface");if(!next)return NULL;
 void *texture=next(renderer,surface);
 for(unsigned i=0;i<STOCK_BEZEL_COUNT;i++)if(surface&&surface==__atomic_load_n(&bezel_surfaces[i],__ATOMIC_ACQUIRE)){
  bezel_renderers[i]=renderer;
  __atomic_store_n(&bezel_textures[i],texture,__ATOMIC_RELEASE);__atomic_store_n(&bezel_surfaces[i],NULL,__ATOMIC_RELEASE);
 }
 return texture;
}
void SDL_FreeSurface(void *surface) {
 static void (*next)(void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_FreeSurface");
 for(unsigned i=0;i<STOCK_BEZEL_COUNT;i++)if(surface&&surface==__atomic_load_n(&bezel_surfaces[i],__ATOMIC_ACQUIRE))__atomic_store_n(&bezel_surfaces[i],NULL,__ATOMIC_RELEASE);
 if(next)next(surface);
}
void SDL_DestroyTexture(void *texture) {
 static void (*next)(void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_DestroyTexture");
 for(unsigned i=0;i<STOCK_BEZEL_COUNT;i++)if(texture&&texture==__atomic_load_n(&bezel_textures[i],__ATOMIC_ACQUIRE)){
  bezel_renderers[i]=NULL;
  __atomic_store_n(&bezel_textures[i],NULL,__ATOMIC_RELEASE);
 }
 if(next)next(texture);
}
void SDL_DestroyRenderer(void *renderer) {
 static void (*next)(void*);
 if(!next)next=dlsym(RTLD_NEXT,"SDL_DestroyRenderer");
 if(renderer==portrait_panel.renderer) {
  /* SDL owns the remaining textures and destroys them with the renderer. */
  portrait_panel.renderer=portrait_panel.texture=NULL;
  portrait_panel.attempted=false;
 }
 for(unsigned i=0;i<STOCK_BEZEL_COUNT;i++)if(renderer==bezel_renderers[i]){
  bezel_renderers[i]=NULL;
  __atomic_store_n(&bezel_textures[i],NULL,__ATOMIC_RELEASE);
 }
 if(next)next(renderer);
}
static int is_active(void){return __atomic_load_n(&active,__ATOMIC_ACQUIRE);}
int SDL_RenderClear(void *renderer) {
 static int (*next)(void*);if(!next)next=dlsym(RTLD_NEXT,"SDL_RenderClear");
 if(!is_active() && portrait_panel.renderer==renderer) {
  if(portrait_panel.texture)SDL_DestroyTexture(portrait_panel.texture);
  portrait_panel.renderer=portrait_panel.texture=NULL;
  portrait_panel.attempted=false;
 }
 __atomic_store_n(&bezel_seen,0,__ATOMIC_RELEASE);return next?next(renderer):-1;
}
static bool portrait_name(const char *path) {
 if(!path)return false;
 const char *base=strrchr(path,'/');base=base?base+1:path;
 const char *names[]={"19xx.zip","ddonpach.zip","esprade.zip","dfeveron.zip","dimahoo.zip"};
 for(unsigned i=0;i<sizeof(names)/sizeof(names[0]);i++)if(!strcmp(base,names[i]))return true;
 return false;
}
static void capture_geometry(const Geometry *g) {
 if(g && g->aspect>0.1f && g->aspect<1.0f)__atomic_store(&aspect,&g->aspect,__ATOMIC_RELEASE);
}
static bool environment(unsigned command,void *data) {
 if(is_active()) {
  if(command==1 && data) {
   unsigned value=*(unsigned*)data;
   if(value<=3){__atomic_store_n(&rotation,value,__ATOMIC_RELEASE);return true;}
  }
  /* Tate mode expects a physically rotated monitor. Keep the core in its
   * ordinary mode and honour its frontend rotation request instead. */
  if(command==15 && data) {
   Variable *v=data;if(v->key && !strcmp(v->key,"fbneo-vertical-mode")){v->value="disabled";return true;}
  }
  if(command==37 && data)capture_geometry(data);
  if(command==32 && data)capture_geometry(&((AV*)data)->geometry);
 }
 return native_env?native_env(command,data):false;
}
static void set_environment(Environment cb){native_env=cb;real_set_env(environment);}
static bool load_game(const Game *game) {
 __atomic_store_n(&active,0,__ATOMIC_RELEASE);
 __atomic_store_n(&game_texture,NULL,__ATOMIC_RELEASE);
 __atomic_store_n(&rotation,0,__ATOMIC_RELEASE);
 __atomic_store_n(&rotation_failed,0,__ATOMIC_RELEASE);
 const char *force=getenv("CHA_FORCE_PORTRAIT_BEZEL");
 __atomic_store_n(&force_portrait_bezel,force && !strcmp(force,"On"),__ATOMIC_RELEASE);
 float initial=0.75f;__atomic_store(&aspect,&initial,__ATOMIC_RELEASE);
 __atomic_store_n(&active,game && portrait_name(game->path),__ATOMIC_RELEASE);
 bool ok=real_load(game);
 if(!ok)__atomic_store_n(&active,0,__ATOMIC_RELEASE);
 if(is_active())fprintf(stderr,"[CHA portrait] loaded %s; core rotation=%u quarter-turns CCW\n",game->path,__atomic_load_n(&rotation,__ATOMIC_ACQUIRE));
 return ok;
}
static void unload_game(void) {
 __atomic_store_n(&active,0,__ATOMIC_RELEASE);__atomic_store_n(&game_texture,NULL,__ATOMIC_RELEASE);real_unload();
}
static void get_av(AV *info){real_av(info);if(is_active())capture_geometry(&info->geometry);}
void *SDL_LoadFunction(void *handle,const char *name) {
 static void *(*next)(void*,const char*);
 if(!next)next=dlsym(RTLD_NEXT,"SDL_LoadFunction");
 if(!next)return NULL;
 void *p=next(handle,name);if(!p)return NULL;
 if(!strcmp(name,"retro_set_environment")){real_set_env=p;return set_environment;}
 if(!strcmp(name,"retro_load_game")){real_load=p;return load_game;}
 if(!strcmp(name,"retro_unload_game")){real_unload=p;return unload_game;}
 if(!strcmp(name,"retro_get_system_av_info")){real_av=p;return get_av;}
 return p;
}
int SDL_LockTexture(void *texture,const Rect *rect,void **pixels,int *pitch) {
 static int (*next)(void*,const Rect*,void**,int*);
 if(!next)next=dlsym(RTLD_NEXT,"SDL_LockTexture");
 if(!next)return -1;
 int result=next(texture,rect,pixels,pitch);
 /* Native disassembly has exactly one LockTexture call, for the streaming
  * emulator image. Other UI/artwork textures must never be rotated. */
 if(result==0 && is_active())__atomic_store_n(&game_texture,texture,__ATOMIC_RELEASE);
 return result;
}
static bool fit_portrait(const Rect *area,float ratio,unsigned turns,Rect *before) {
 if(!area || !before || area->w<=0 || area->h<=0 || area->w>16384 || area->h>16384 || !(ratio>0.1f && ratio<1.0f))return false;
 int w=area->w,h=(int)(w/ratio+0.5f);
 if(h>area->h){h=area->h;w=(int)(h*ratio+0.5f);}
 if(w<1 || h<1)return false;
 int bw=(turns&1)?h:w,bh=(turns&1)?w:h;
 before->x=area->x+(area->w-bw)/2;before->y=area->y+(area->h-bh)/2;before->w=bw;before->h=bh;return true;
}
static void *load_portrait_panel(void *renderer) {
 const char *style=getenv("CHA_PORTRAIT_BEZEL");
 const char *filename="ribbed.png";
 if(style && !strcmp(style,"classic"))filename="classic.png";
 if(style && !strcmp(style,"modern"))filename="modern.png";
 char path[128];
 snprintf(path,sizeof(path),"/opt/capcom/cha-portrait/%s",filename);
 void *surface=IMG_Load(path);
 if(!surface)return NULL;
 void *texture=SDL_CreateTextureFromSurface(renderer,surface);
 SDL_FreeSurface(surface);
 return texture;
}
static bool draw_portrait_bezel(void *renderer,const Rect *canvas,const Rect *before,unsigned turns,
                               int(*copy)(void*,void*,const Rect*,const Rect*),
                               int(*rotate)(void*,void*,const Rect*,const Rect*,double,const void*,int)) {
 if(!__atomic_load_n(&force_portrait_bezel,__ATOMIC_ACQUIRE) &&
    !__atomic_load_n(&bezel_seen,__ATOMIC_ACQUIRE))return false;
 int portrait_w=(turns&1)?before->h:before->w;
 int gx=before->x+(before->w-portrait_w)/2;
 Rect bars[2]={{0,0,gx,canvas->h},{gx+portrait_w,0,canvas->w-gx-portrait_w,canvas->h}};
 if(bars[0].w<=0 || bars[1].w<=0)return false;
 if(portrait_panel.renderer!=renderer) {
  if(portrait_panel.texture)SDL_DestroyTexture(portrait_panel.texture);
  portrait_panel.renderer=renderer;
  portrait_panel.texture=NULL;
  portrait_panel.attempted=false;
 }
 if(!portrait_panel.attempted) {
  portrait_panel.texture=load_portrait_panel(renderer);
  portrait_panel.attempted=true;
 }
 return portrait_panel.texture &&
        !copy(renderer,portrait_panel.texture,NULL,&bars[0]) &&
        !rotate(renderer,portrait_panel.texture,NULL,&bars[1],0.0,NULL,1); /* SDL_FLIP_HORIZONTAL */
}
int SDL_RenderCopy(void *renderer,void *texture,const Rect *src,const Rect *dst) {
 static int (*next)(void*,void*,const Rect*,const Rect*);
 static int (*rotate)(void*,void*,const Rect*,const Rect*,double,const void*,int);
 static int (*get_color)(void*,uint8_t*,uint8_t*,uint8_t*,uint8_t*);
 static int (*set_color)(void*,uint8_t,uint8_t,uint8_t,uint8_t);
 static int (*fill)(void*,const Rect*),(*get_output)(void*,int*,int*);
 static void (*get_logical)(void*,int*,int*);
 static int (*get_blend)(void*,int*),(*set_blend)(void*,int);
 if(!next)next=dlsym(RTLD_NEXT,"SDL_RenderCopy");
 if(!next)return -1;
 if(is_active()&&!__atomic_load_n(&rotation_failed,__ATOMIC_ACQUIRE))for(unsigned i=0;i<STOCK_BEZEL_COUNT;i++)if(texture&&texture==__atomic_load_n(&bezel_textures[i],__ATOMIC_ACQUIRE)){
  __atomic_store_n(&bezel_seen,1,__ATOMIC_RELEASE);return 0;
 }
 if(!is_active() || __atomic_load_n(&rotation_failed,__ATOMIC_ACQUIRE) || !texture || texture!=__atomic_load_n(&game_texture,__ATOMIC_ACQUIRE))return next(renderer,texture,src,dst);
 if(!rotate){
  rotate=dlsym(RTLD_NEXT,"SDL_RenderCopyEx");get_color=dlsym(RTLD_NEXT,"SDL_GetRenderDrawColor");set_color=dlsym(RTLD_NEXT,"SDL_SetRenderDrawColor");fill=dlsym(RTLD_NEXT,"SDL_RenderFillRect");
  get_output=dlsym(RTLD_NEXT,"SDL_GetRendererOutputSize");get_logical=dlsym(RTLD_NEXT,"SDL_RenderGetLogicalSize");
  get_blend=dlsym(RTLD_NEXT,"SDL_GetRenderDrawBlendMode");set_blend=dlsym(RTLD_NEXT,"SDL_SetRenderDrawBlendMode");
 }
 unsigned turns=__atomic_load_n(&rotation,__ATOMIC_ACQUIRE);
 if(!rotate || !get_color || !set_color || !fill || !get_blend || !set_blend || !(turns&1))return next(renderer,texture,src,dst);
 Rect area;
 if(dst)area=*dst;
 else {
  area=(Rect){0,0,0,0};if(get_logical)get_logical(renderer,&area.w,&area.h);
  if((area.w<=0 || area.h<=0) && (!get_output || get_output(renderer,&area.w,&area.h)))return next(renderer,texture,src,dst);
 }
 float ratio;__atomic_load(&aspect,&ratio,__ATOMIC_ACQUIRE);Rect fitted;
 if(!fit_portrait(&area,ratio,turns,&fitted))return next(renderer,texture,src,dst);
 uint8_t r,g,b,a;int blend;
 if(get_color(renderer,&r,&g,&b,&a) || get_blend(renderer,&blend))return next(renderer,texture,src,dst);
 Rect canvas={0,0,0,0};if(get_logical)get_logical(renderer,&canvas.w,&canvas.h);
 if((canvas.w<=0||canvas.h<=0)&&get_output)get_output(renderer,&canvas.w,&canvas.h);
 bool decorated=canvas.w>0&&canvas.h>0&&draw_portrait_bezel(renderer,&canvas,&fitted,turns,next,rotate);
 int result=0;
 if(!decorated) {
  set_blend(renderer,0);set_color(renderer,0,0,0,255);result=fill(renderer,&area);
  set_color(renderer,r,g,b,a);set_blend(renderer,blend);
 }
 if(result)return next(renderer,texture,src,dst);
 /* libretro specifies CCW quarter turns; SDL specifies clockwise degrees. */
 result=rotate(renderer,texture,src,&fitted,(double)((4-turns)%4)*90.0,NULL,0);
 if(result) {
  __atomic_store_n(&rotation_failed,1,__ATOMIC_RELEASE);
  fprintf(stderr,"[CHA portrait] renderer rotation failed; reverting to original rendering for this game\n");
  return next(renderer,texture,src,dst);
 }
 return result;
}
