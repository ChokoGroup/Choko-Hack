#define _GNU_SOURCE
#include <assert.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

__asm__(".symver dlsym,dlsym@GLIBC_2.4");

static short axis;
static unsigned frames, initial, right, scroll_sounds, music_plays;
static unsigned scroll_before, music_before;
static char music_file[256];

void *SDL_JoystickOpen(int n) { return (void *)(uintptr_t)(n+1); }
void SDL_JoystickClose(void *j) { (void)j; }
short SDL_JoystickGetAxis(void *j,int a) { return j==(void *)2 && !a ? axis : 0; }
unsigned char SDL_JoystickGetButton(void *j,int b) { (void)j; (void)b; return 0; }
int SDL_JoystickNumButtons(void *j) { (void)j; return 8; }
int SDL_JoystickNumAxes(void *j) { (void)j; return 2; }
void SDL_JoystickUpdate(void) {}

int Mix_PlayChannelTimed(int channel,void *chunk,int loops,int limit)
{
    int (*next)(int,void *,int,int)=dlsym(RTLD_NEXT,"Mix_PlayChannelTimed");
    int result=next(channel,chunk,loops,limit);
    if (frames>=16 && channel==3 && result==channel)
        ++scroll_sounds;
    return result;
}

void *Mix_LoadMUS(const char *file)
{
    void *(*next)(const char *)=dlsym(RTLD_NEXT,"Mix_LoadMUS");
    void *handle=next(file);
    if (handle)
        snprintf(music_file,sizeof(music_file),"%s",file);
    return handle;
}

int Mix_PlayMusic(void *music,int loops)
{
    int (*next)(void *,int)=dlsym(RTLD_NEXT,"Mix_PlayMusic");
    int result=next(music,loops);
    if (music && result==0)
        ++music_plays;
    return result;
}

static void check_audio(const char *list,unsigned index)
{
    const unsigned *order=*(const unsigned *const *)(list+20);
    const char *const *games=*(const char *const *const *)(list+8);
    const char *expected=*(const char *const *)(games[order[index]]+72);
    const char *basename=strrchr(music_file,'/');
    assert(music_plays==music_before+1);
    assert(basename && !strcmp(basename+1,expected));
    assert(scroll_sounds==scroll_before+(getenv("CHA_TEST_SCROLL_MUTED")==NULL));
    printf("PASS destination music %s, scroll sound %s\n",expected,
           getenv("CHA_TEST_SCROLL_MUTED") ? "muted" : "played");
    music_before=music_plays;
    scroll_before=scroll_sounds;
}

void SDL_RenderPresent(void *renderer)
{
    void (*present)(void *)=dlsym(RTLD_NEXT,"SDL_RenderPresent");
    const char *list=*(const char **)0x78e64;
    if (list && *(const void **)(list+20) && *(void **)0x78e50) {
        const unsigned *control=*(const unsigned *const *)(list+64);
        if (control && control[1]>=2) {
            switch (++frames) {
            case 16:
                initial=control[0];
                music_before=music_plays;
                scroll_before=scroll_sounds;
                axis=32767;
                break;
            case 21:
                right=control[0];
                assert(right!=initial && right!=initial+1);
                check_audio(list,right);
                axis=0;
                break;
            case 23: axis=-32767; break;
            case 28:
                assert(control[0]==initial);
                check_audio(list,initial);
                exit(0);
            }
        }
    }
    present(renderer);
}
