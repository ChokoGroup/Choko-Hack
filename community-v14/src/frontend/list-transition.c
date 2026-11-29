/* Hold a single loading frame across carousel processes. */
#include "list-framebuffer.h"
#include "list-handoff-trace.h"
#define LIST_FRAME_FORMAT 0x16362004u /* SDL_PIXELFORMAT_ARGB8888 */

static struct {
    void *renderer, *texture;
    bool attempted, finished;
} list_transition;
static bool list_switch_pending;
static uint32_t list_switch_time;

bool cha_list_transition_pending(void)
{
    return list_switch_pending;
}

static bool list_transition_path(char path[192])
{
    const char *session=getenv("CHA_LIST_SESSION");
    return session && snprintf(path,192,"%s/loading-frame",session)<192;
}

static bool list_readback_room(size_t size)
{
    FILE *file=fopen("/proc/meminfo","r");
    if (!file) return false;
    char line[96];
    unsigned kib=0;
    while (fgets(line,sizeof(line),file)) {
        if (!strncmp(line,"MemAvailable:",13)) {
            const char *digit=line+13;
            while (*digit==' ' || *digit=='\t') ++digit;
            while (*digit>='0' && *digit<='9' && kib<1000000)
                kib=kib*10+(unsigned)(*digit++-'0');
            break;
        }
    }
    fclose(file);
    return kib>=size/1024+12*1024;
}

static void save_loading_frame(void *renderer)
{
    cha_handoff_note("capture started");
    int (*output_size)(void *,int *,int *)=dlsym(RTLD_NEXT,"SDL_GetRendererOutputSize");
    int (*read_pixels)(void *,const struct rect *,uint32_t,void *,int)=dlsym(RTLD_NEXT,"SDL_RenderReadPixels");
    char dest[192], temp[224];
    int w=0,h=0;
    if (!output_size || !read_pixels || !list_transition_path(dest) ||
        output_size(renderer,&w,&h))
        return;
    size_t length=cha_frame_size((uint32_t)w,(uint32_t)h);
    if (!length || !list_readback_room(length)) {
        cha_handoff_note("capture skipped for resolution or memory");
        return;
    }
    snprintf(temp,sizeof(temp),"%s.XXXXXX",dest);
    int fd=mkstemp(temp);
    if (fd<0) return;
    /* Reserve tmpfs pages first so a full tmpfs cannot fault SDL during capture. */
    if (posix_fallocate(fd,0,(off_t)length)==0) {
        void *map=mmap(NULL,length,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0);
        if (map!=MAP_FAILED) {
            struct ChaListFrame *frame=map;
            frame->width=(uint32_t)w;
            frame->height=(uint32_t)h;
            if (!read_pixels(renderer,NULL,LIST_FRAME_FORMAT,frame->pixels,w*4) &&
                !rename(temp,dest)) {
                cha_handoff_note(cha_fb_show(frame) ? "old framebuffer painted" : "old framebuffer unavailable");
            } else {
                cha_handoff_note("could not capture loading frame");
            }
            munmap(map,length);
        }
    }
    close(fd);
    unlink(temp);
}

static void show_loading_message(void *renderer, const struct rect *area)
{
    void *font=sdl.open_font("assets/fonts/Helvetica LT 77 Bold Condensed.ttf",area->h/26);
    if (!font) return;
    void *text=label(renderer,font,"Loading...",white);
    if (text) {
        draw_label(renderer,text,area->w/2,area->h/2);
        sdl.destroy_texture(text);
    }
    sdl.close_font(font);
}

static void finish_list_transition(void *renderer)
{
    if (list_transition.renderer==renderer) {
        if (list_transition.texture) sdl.destroy_texture(list_transition.texture);
        list_transition.renderer=list_transition.texture=NULL;
        list_transition.attempted=false;
    }
}

static void discard_loading_frame(void *renderer)
{
    if (list_transition.finished || !getenv("CHA_LIST_RELOAD")) return;
    finish_list_transition(renderer);
    list_transition.finished=true;
    char path[192];
    if (list_transition_path(path)) unlink(path);
}

static void *load_loading_frame(void *renderer)
{
    void *(*create)(void *,uint32_t,int,int,int)=dlsym(RTLD_NEXT,"SDL_CreateTexture");
    int (*upload)(void *,const struct rect *,const void *,int)=dlsym(RTLD_NEXT,"SDL_UpdateTexture");
    char path[192];
    if (!create || !upload || !list_transition_path(path)) return NULL;
    size_t length;
    const struct ChaListFrame *frame=cha_frame_open(path,&length);
    if (!frame) return NULL;
    void *texture=create(renderer,LIST_FRAME_FORMAT,0,(int)frame->width,(int)frame->height);
    if (texture && upload(texture,NULL,frame->pixels,(int)frame->width*4)) {
        sdl.destroy_texture(texture);
        texture=NULL;
    }
    munmap((void *)frame,length);
    return texture;
}

static void paint_loading_frame(void *renderer)
{
    if (list_transition.finished || !getenv("CHA_LIST_RELOAD")) return;
    if (list_transition.renderer!=renderer) {
        finish_list_transition(list_transition.renderer);
        list_transition.renderer=renderer;
    }
    if (!list_transition.attempted) {
        list_transition.attempted=true;
        list_transition.texture=load_loading_frame(renderer);
        cha_handoff_note(list_transition.texture ? "SDL has loading texture" : "SDL using splash fallback");
    }
    if (list_transition.texture)
        sdl.copy(renderer,list_transition.texture,NULL,NULL);
}
