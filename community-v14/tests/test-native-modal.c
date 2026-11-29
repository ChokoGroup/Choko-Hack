#define _GNU_SOURCE
#undef _TIME_BITS
#define _TIME_BITS 32
#include <assert.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <sys/socket.h>
#include <unistd.h>
#include "fel-shortcut.h"
#include "game-options.h"
#include "libretro.h"

__asm__(".symver dlsym,dlsym@GLIBC_2.4");
__asm__(".symver clock_gettime,clock_gettime@GLIBC_2.17");

static uint32_t game[240];
static int phase, count, paused, cleared, draws, is_options;

unsigned cha_test_keys(int fd)
{
    if (fd) return 0;
    assert(game[129/4] & (UINT32_C(1) << 8));
    assert(paused==1);
    ++count;
    if (count==5) return 0x80;
    return 0;
}
int cha_test_direction(int fd) { (void)fd; return 0; }
void cha_test_reboot(void) { abort(); }
void SDL_PauseAudioDevice(unsigned id,int value) { assert(id==7); paused=value; }
int SDL_GetAudioDeviceStatus(unsigned id) { assert(id==7); return paused ? 2 : 1; }
void SDL_ClearQueuedAudio(unsigned id) { assert(id==7); ++cleared; }

static retro_environment_t test_environment;
static void game_environment(retro_environment_t cb) { test_environment=cb; }
static bool game_load(const struct retro_game_info *info)
{
    (void)info;
    struct retro_variable options[]={
        {"fbneo-diagnostic-input","Diagnostic Input; None|Hold Start"},
        {"fbneo-dipswitch-test-Lives","Lives; 3|4|5"}, {NULL,NULL}
    };
    test_environment(RETRO_ENVIRONMENT_SET_VARIABLES,options);
    test_environment(RETRO_ENVIRONMENT_GET_VARIABLE,&options[0]);
    return true;
}
void *SDL_LoadFunction(void *handle,const char *name)
{
    if (handle==(void *)256) {
        if (!strcmp(name,"retro_set_environment")) return game_environment;
        if (!strcmp(name,"retro_load_game")) return game_load;
        return NULL;
    }
    void *(*next)(void *,const char *)=dlsym(RTLD_NEXT,"SDL_LoadFunction");
    return next(handle,name);
}

static void request_fel(void)
{
    struct sockaddr_un address;
    socklen_t length=fel_socket_address(&address);
    uint32_t request=fel_monotonic_ms();
    int fd=socket(AF_UNIX,SOCK_DGRAM|SOCK_CLOEXEC,0);
    assert(fd>=0 && sendto(fd,&request,sizeof(request),0,(struct sockaddr *)&address,length)==sizeof(request));
    close(fd);
}

static void screenshot(void *r)
{
    const char *output=getenv("CHA_MODAL_CAPTURE");
    if (!output) return;
    int(*screen)(void*,int*,int*)=dlsym(RTLD_NEXT,"SDL_GetRendererOutputSize");
    int(*pixels)(void*,const void*,unsigned,void*,int)=dlsym(RTLD_NEXT,"SDL_RenderReadPixels");
    int w=0,h=0;
    if (!screen||!pixels||screen(r,&w,&h)||w<=0||h<=0||w>2000||h>1200) return;
    uint32_t *rgb=malloc((size_t)w*h*4);
    if (rgb && !pixels(r,NULL,0x16362004,rgb,w*4)) {
        FILE *f=fopen(output,"wb");
        if (f) {
            fprintf(f,"P6\n%d %d\n255\n",w,h);
            for (int i=0;i<w*h;++i) {
                unsigned char pixel[]={rgb[i]>>16,rgb[i]>>8,rgb[i]};
                fwrite(pixel,1,3,f);
            }
            fclose(f);
        }
    }
    free(rgb);
}

void SDL_RenderPresent(void *renderer)
{
    void (*present)(void *)=dlsym(RTLD_NEXT,"SDL_RenderPresent");
    if (phase==0 && *(void **)0x78e64 && *(void **)0x78e50) {
        phase=1;
        is_options=getenv("CHA_TEST_GAME_OPTIONS")!=NULL;
        game[144/4]=7;
        void (*show)(void *,void *)=dlsym(RTLD_DEFAULT,"cha_game_present");
        void (*request_options)(void)=dlsym(RTLD_DEFAULT,"cha_request_game_options");
        void *(*lookup)(void *,const char *)=dlsym(RTLD_DEFAULT,"SDL_LoadFunction");
        assert(lookup&&show&&request_options);
        void (*set_env)(retro_environment_t)=lookup((void *)256,"retro_set_environment");
        bool (*load)(const struct retro_game_info *)=lookup((void *)256,"retro_load_game");
        set_env(NULL);
        struct retro_game_info gameinfo={.path="test.zip"};
        assert(load(&gameinfo));
        if (is_options) {
            game[129/4]=UINT32_C(1)<<8;
            request_options();
        } else {
            request_fel();
            usleep(150000);
        }
        show(renderer,game);
        assert(count>=5 && cleared==1 && paused==0 && draws>=1);
        assert(game[129/4]==(is_options ? (UINT32_C(1)<<8) : 0));
        puts(is_options ? "PASS Game Options, native pause preserved" :
                          "PASS FEL prompt, game pause and audio stopped and restored");
        exit(0);
    }
    if (phase==1 && paused) {
        if (!draws) screenshot(renderer);
        ++draws;
    }
    present(renderer);
}
