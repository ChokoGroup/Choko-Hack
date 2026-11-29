#define _GNU_SOURCE
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "list-framebuffer.h"

struct rect { int x,y,w,h; };
struct color { uint8_t r,g,b,a; };
static const struct color white={255,255,255,255};
static int renderer, texture, font;
static unsigned copies, uploads, releases, messages, framebuffer_writes;
static bool fail_capture;

static int output_size(void *r,int *w,int *h)
{
    assert(r==&renderer);
    *w=320; *h=190;
    return 0;
}

static int read_pixels(void *r,const struct rect *rect,uint32_t format,void *data,int pitch)
{
    assert(r==&renderer && !rect && format==0x16362004 && pitch==1280);
    if (fail_capture) return -1;
    uint32_t *pixels=data;
    for (unsigned i=0;i<320*190;++i) pixels[i]=i;
    return 0;
}

static void *create_texture(void *r,uint32_t format,int access,int w,int h)
{
    assert(r==&renderer && format==0x16362004 && access==0 && w==320 && h==190);
    return &texture;
}

static int upload_texture(void *t,const struct rect *rect,const void *data,int pitch)
{
    assert(t==&texture && !rect && pitch==1280);
    const uint32_t *pixels=data;
    assert(pixels[0]==0 && pixels[1]==1 && pixels[320]==320);
    assert(pixels[320*189+319]==320*190-1);
    ++uploads;
    return 0;
}

static int copy_texture(void *r,void *t,const struct rect *src,const struct rect *dest)
{
    assert(r==&renderer && t==&texture && !src && !dest);
    ++copies;
    return 0;
}

static void free_texture(void *t) { assert(t==&texture); ++releases; }
static void *open_font(const char *path,int size) { assert(path && size==7); return &font; }
static void close_font(void *f) { assert(f==&font); }
static void *label(void *r,void *f,const char *text,struct color c)
{
    assert(r==&renderer && f==&font && !strcmp(text,"Loading...") && c.r==255);
    return &texture;
}
static void draw_label(void *r,void *t,int x,int y)
{
    assert(r==&renderer && t==&texture && x==160 && y==95);
    ++messages;
}
static struct {
    int (*copy)(void *,void *,const struct rect *,const struct rect *);
    void (*destroy_texture)(void *);
    void *(*open_font)(const char *,int);
    void (*close_font)(void *);
} sdl={copy_texture,free_texture,open_font,close_font};

#define RTLD_NEXT NULL
static void *dlsym(void *unused,const char *name)
{
    (void)unused;
    if (!strcmp(name,"SDL_GetRendererOutputSize")) return output_size;
    if (!strcmp(name,"SDL_RenderReadPixels")) return read_pixels;
    if (!strcmp(name,"SDL_CreateTexture")) return create_texture;
    if (!strcmp(name,"SDL_UpdateTexture")) return upload_texture;
    return NULL;
}

static bool observe_framebuffer(const struct ChaListFrame *frame)
{
    assert(frame->width==320 && frame->height==190);
    struct fb_fix_screeninfo fixed={.type=FB_TYPE_PACKED_PIXELS,.visual=FB_VISUAL_TRUECOLOR,
                                   .line_length=322*4,.smem_len=322*191*4};
    struct fb_var_screeninfo var={.xres=320,.yres=190,.xoffset=1,.yoffset=1,.bits_per_pixel=32,
                                  .red={16,8,0},.green={8,8,0},.blue={0,8,0}};
    uint32_t *console=calloc(1,fixed.smem_len);
    assert(console && cha_fb_copy(console,&fixed,&var,frame));
    assert(console[322]==0 && console[324]==1 && console[322*190+320]==320*190-1);
    var.xoffset=3;
    assert(!cha_fb_copy(console,&fixed,&var,frame));
    var.xoffset=0; var.yoffset=0; var.bits_per_pixel=16;
    var.red=(struct fb_bitfield){11,5,0};
    var.green=(struct fb_bitfield){5,6,0};
    var.blue=(struct fb_bitfield){0,5,0};
    fixed.line_length=320*2;
    assert(cha_fb_copy(console,&fixed,&var,frame));
    uint16_t *rgb565=(uint16_t *)console;
    assert(rgb565[0]==0 && rgb565[255]==0x1f && rgb565[256]==0);
    free(console);
    ++framebuffer_writes;
    return true;
}

#define cha_fb_show observe_framebuffer
#include "../src/frontend/list-transition.c"

int main(void)
{
    char session[]="/dev/shm/cha-list-transition.XXXXXX", frame[192];
    assert(mkdtemp(session) && !setenv("CHA_LIST_SESSION",session,1));
    assert(list_transition_path(frame));
    assert(!cha_list_transition_pending());
    list_switch_pending=true;
    list_switch_time=1;
    assert(cha_list_transition_pending() && list_switch_time==1);
    const struct rect area={0,0,320,190};
    show_loading_message(&renderer,&area);
    assert(messages==1 && releases==1);
    fail_capture=true;
    save_loading_frame(&renderer);
    assert(access(frame,F_OK)!=0 && framebuffer_writes==0);
    fail_capture=false;
    save_loading_frame(&renderer);
    assert(access(frame,F_OK)==0 && framebuffer_writes==1);
    paint_loading_frame(&renderer);
    assert(!copies && !uploads);
    assert(!setenv("CHA_LIST_RELOAD","1",1));
    paint_loading_frame(&renderer);
    paint_loading_frame(&renderer);
    assert(copies==2 && uploads==1);
    discard_loading_frame(&renderer);
    paint_loading_frame(&renderer);
    assert(copies==2 && releases==2 && access(frame,F_OK)!=0);
    assert(!rmdir(session));
    puts("PASS a full-resolution frame is copied to the framebuffer, reused without scaling, and released on the first carousel frame");
}
