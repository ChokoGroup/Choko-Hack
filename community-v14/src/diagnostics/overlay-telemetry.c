#define _GNU_SOURCE
#undef _TIME_BITS
#define _TIME_BITS 32
#include "overlay-telemetry.h"
#include "libretro.h"
#include <dlfcn.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

__asm__(".symver dlsym,dlsym@GLIBC_2.4");
__asm__(".symver clock_gettime,clock_gettime@GLIBC_2.17");

static unsigned game, active, expected_millihz, completed;
static unsigned longest_frame_ms, last_frame_ms;
static unsigned audio_device, audio_bytes_per_second, min_audio_bytes = UINT_MAX, audio_clears;

static unsigned get(unsigned *value) { return __atomic_load_n(value,__ATOMIC_RELAXED); }
static void set(unsigned *value, unsigned n) { __atomic_store_n(value,n,__ATOMIC_RELAXED); }
static unsigned reset(unsigned *value, unsigned n) { return __atomic_exchange_n(value,n,__ATOMIC_RELAXED); }

static int full_mode;
__attribute__((constructor)) static void read_overlay_mode(void)
{
    char selection[32] = "";
#ifdef CHA_OVERLAY_TEST
    FILE *file = fopen("performance-overlay", "r");
#else
    FILE *file = fopen("/.choko/performance-overlay", "r");
#endif
    if (file) {
        if (!fgets(selection,sizeof(selection),file)) selection[0] = 0;
        fclose(file);
    }
    selection[strcspn(selection,"\r\n")] = 0;
    /* Existing empty markers represented the RAM overlay. */
    full_mode = strcmp(selection,"Compact") != 0;
}

int overlay_full(void)
{
    return full_mode;
}

static unsigned now_ms(void)
{
    struct timespec time;
    if (clock_gettime(CLOCK_MONOTONIC,&time))
        return 0;
    return (unsigned)time.tv_sec*1000u + time.tv_nsec/1000000;
}

static void clear_game(void)
{
    set(&active,0);
    set(&expected_millihz,0);
    set(&completed,0);
    set(&longest_frame_ms,0);
    last_frame_ms=0;
    set(&audio_device,0);
    set(&audio_bytes_per_second,0);
    set(&min_audio_bytes,UINT_MAX);
    set(&audio_clears,0);
    __atomic_add_fetch(&game,1,__ATOMIC_RELAXED);
}

static void (*real_run)(void), (*real_get_av)(struct retro_system_av_info *), (*real_unload)(void);
static bool (*real_load)(const struct retro_game_info *);

static bool load_game(const struct retro_game_info *info)
{
    clear_game();
    bool loaded = real_load(info);
    set(&active,loaded);
    return loaded;
}

static void unload_game(void)
{
    clear_game();
    real_unload();
}

static void get_av(struct retro_system_av_info *info)
{
    real_get_av(info);
    double fps = info->timing.fps;
    if (fps >= 1 && fps <= 1000)
        set(&expected_millihz,(unsigned)(fps*1000 + 0.5));
}

static void run_game(void)
{
    real_run();
    if (!get(&active))
        return;
    __atomic_add_fetch(&completed,1,__ATOMIC_RELAXED);
    if (overlay_full()) {
        unsigned now = now_ms(), gap = now-last_frame_ms;
        if (last_frame_ms && gap && gap <= 1000) {
            unsigned old = get(&longest_frame_ms);
            while (gap > old &&
                   !__atomic_compare_exchange_n(&longest_frame_ms,&old,gap,0,__ATOMIC_RELAXED,__ATOMIC_RELAXED)) {}
        }
        last_frame_ms = now;
    }
}

void *SDL_LoadFunction(void *handle, const char *name)
{
    static void *(*next)(void *,const char *);
    if (!next) next = dlsym(RTLD_NEXT,"SDL_LoadFunction");
    void *function = next ? next(handle,name) : NULL;
    if (!function || !name)
        return function;
    if (!strcmp(name,"retro_load_game")) { real_load=function; return load_game; }
    if (!strcmp(name,"retro_get_system_av_info")) { real_get_av=function; return get_av; }
    if (!strcmp(name,"retro_run")) { real_run=function; return run_game; }
    if (!strcmp(name,"retro_unload_game")) { real_unload=function; return unload_game; }
    return function;
}

struct AudioSpec {
    int freq;
    unsigned short format;
    unsigned char channels, silence;
    unsigned short samples, padding;
    unsigned size;
    void (*callback)(void *,unsigned char *,int);
    void *userdata;
};

unsigned SDL_OpenAudioDevice(const char *name, int capture, const struct AudioSpec *wanted,
                             struct AudioSpec *obtained, int options)
{
    static unsigned (*next)(const char *,int,const struct AudioSpec *,struct AudioSpec *,int);
    if (!next) next=dlsym(RTLD_NEXT,"SDL_OpenAudioDevice");
    unsigned id=next ? next(name,capture,wanted,obtained,options) : 0;
    if (id && !capture && wanted && !wanted->callback && get(&active) && overlay_full()) {
        const struct AudioSpec *format = obtained ? obtained : wanted;
        unsigned bytes = (format->format & 255u)/8 * format->channels;
        if (format->freq > 0 && format->freq <= 384000 && bytes && bytes <= 32) {
            set(&audio_bytes_per_second, (unsigned)format->freq*bytes);
            set(&min_audio_bytes,UINT_MAX);
            set(&audio_device,id);
        }
    }
    return id;
}

unsigned SDL_GetQueuedAudioSize(unsigned id)
{
    static unsigned (*next)(unsigned);
    if (!next) next=dlsym(RTLD_NEXT,"SDL_GetQueuedAudioSize");
    unsigned count=next ? next(id) : 0;
    if (id && id == get(&audio_device)) {
        unsigned old=get(&min_audio_bytes);
        while (count < old &&
               !__atomic_compare_exchange_n(&min_audio_bytes,&old,count,0,__ATOMIC_RELAXED,__ATOMIC_RELAXED)) {}
    }
    return count;
}

void SDL_ClearQueuedAudio(unsigned id)
{
    static void (*next)(unsigned);
    if (!next) next=dlsym(RTLD_NEXT,"SDL_ClearQueuedAudio");
    if (id && id == get(&audio_device))
        __atomic_add_fetch(&audio_clears,1,__ATOMIC_RELAXED);
    if (next) next(id);
}

void SDL_CloseAudioDevice(unsigned id)
{
    static void (*next)(unsigned);
    if (!next) next=dlsym(RTLD_NEXT,"SDL_CloseAudioDevice");
    if (id && id == get(&audio_device)) {
        set(&audio_device,0);
        set(&audio_bytes_per_second,0);
        set(&min_audio_bytes,UINT_MAX);
        set(&audio_clears,0);
    }
    if (next) next(id);
}

struct OverlaySample overlay_sample(uint32_t elapsed_ms)
{
    static unsigned previous_game, previous_count;
    struct OverlaySample sample = {0};
    unsigned serial = get(&game), count = get(&completed), target=get(&expected_millihz);
    if (get(&active) && serial == previous_game && count != previous_count && elapsed_ms && target) {
        double speed = (double)(count-previous_count)*100000000.0 / (target*(double)elapsed_ms);
        sample.speed_percent = speed < 1000 ? (unsigned)(speed+0.5) : 999;
        sample.valid_speed = 1;
    }
    previous_game = serial;
    previous_count = count;
    if (overlay_full()) {
        unsigned queue = reset(&min_audio_bytes,UINT_MAX), rate=get(&audio_bytes_per_second);
        sample.longest_frame_ms = reset(&longest_frame_ms,0);
        sample.audio_clears = reset(&audio_clears,0);
        if (queue != UINT_MAX && rate) {
            sample.valid_audio = 1;
            sample.min_audio_ms = (unsigned)((uint64_t)queue*1000/rate);
        }
    }
    return sample;
}
