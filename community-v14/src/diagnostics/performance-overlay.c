#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <dlfcn.h>
#include "overlay-telemetry.h"

__asm__(".symver dlsym,dlsym@GLIBC_2.4");
extern int old_sscanf(const char *, const char *, ...);
__asm__(".symver old_sscanf,sscanf@GLIBC_2.4");

struct Rect { int x, y, w, h; };
static const unsigned char glyph[128][7] = {
    ['0']={14,17,19,21,25,17,14}, ['1']={4,12,4,4,4,4,14},
    ['2']={14,17,1,2,4,8,31}, ['3']={30,1,1,14,1,1,30},
    ['4']={2,6,10,18,31,2,2}, ['5']={31,16,16,30,1,1,30},
    ['6']={14,16,16,30,17,17,14}, ['7']={31,1,2,4,8,8,8},
    ['8']={14,17,17,14,17,17,14}, ['9']={14,17,17,15,1,1,14},
    ['F']={31,16,16,30,16,16,16}, ['P']={30,17,17,30,16,16,16},
    ['S']={15,16,16,14,1,1,30}, ['R']={30,17,17,30,20,18,17},
    ['E']={31,16,16,30,16,16,31}, ['M']={17,27,21,21,17,17,17},
    ['A']={14,17,17,31,17,17,17}, ['V']={17,17,17,17,17,10,4},
    ['I']={14,4,4,4,4,4,14}, ['L']={16,16,16,16,16,16,31},
    ['B']={30,17,17,30,17,17,30},
    ['a']={0,0,14,1,15,17,15}, ['b']={16,16,30,17,17,17,30},
    ['e']={0,0,14,17,31,16,14}, ['i']={4,0,12,4,4,4,14},
    ['l']={12,4,4,4,4,4,14}, ['r']={0,0,22,25,16,16,16},
    ['v']={0,0,17,17,17,10,4}, ['-']={0,0,0,31,0,0,0},
    ['C']={14,17,16,16,16,17,14}, ['%']={25,25,2,4,8,19,19},
    ['d']={1,1,15,17,17,17,15}, ['m']={0,0,26,21,21,21,21},
    ['n']={0,0,30,17,17,17,17}, ['o']={0,0,14,17,17,17,14},
    ['p']={0,0,30,17,30,16,16}, ['s']={0,0,15,16,14,1,30},
    ['u']={0,0,17,17,17,17,15}, ['x']={0,0,17,10,4,10,17}
};

enum { COMPACT_ROWS = 5, ROWS = 8, LABEL_SIZE = 27 };

static void update_label(char label[ROWS][LABEL_SIZE], unsigned fps, uint32_t elapsed_ms)
{
    FILE *file = fopen("/proc/meminfo", "r");
    unsigned free_kib = 0, available_kib = 0;
    int have_free = 0, have_available = 0;
    char line[128];
    if (file) {
        while (fgets(line, sizeof(line), file)) {
            if (old_sscanf(line, "MemFree: %u", &free_kib) == 1)
                have_free = 1;
            if (old_sscanf(line, "MemAvailable: %u", &available_kib) == 1)
                have_available = 1;
            if (have_free && have_available)
                break;
        }
        fclose(file);
    }
    snprintf(label[0], sizeof(label[0]), "%u FPS", fps);
    if (have_free)
        snprintf(label[3], LABEL_SIZE, "Free %u MiB", free_kib / 1024);
    else
        snprintf(label[3], LABEL_SIZE, "Free --");
    if (have_available)
        snprintf(label[4], LABEL_SIZE, "Available %u MiB", available_kib / 1024);
    else
        snprintf(label[4], LABEL_SIZE, "Available --");

    struct OverlaySample sample = overlay_sample(elapsed_ms);
    if (sample.valid_speed)
        snprintf(label[1], LABEL_SIZE, "Speed %u%%", sample.speed_percent);
    else
        snprintf(label[1], LABEL_SIZE, "Speed --");

    if (overlay_full()) {
        if (sample.longest_frame_ms)
            snprintf(label[5], LABEL_SIZE, "Frame max %u ms", sample.longest_frame_ms);
        else
            snprintf(label[5], LABEL_SIZE, "Frame max --");
        if (sample.valid_audio) {
            snprintf(label[6], LABEL_SIZE, "Audio min %u ms", sample.min_audio_ms);
            snprintf(label[7], LABEL_SIZE, "Clears %u", sample.audio_clears);
        } else {
            snprintf(label[6], LABEL_SIZE, "Audio min --");
            if (sample.audio_clears)
                snprintf(label[7], LABEL_SIZE, "Clears %u", sample.audio_clears);
            else
                snprintf(label[7], LABEL_SIZE, "Clears --");
        }
    }
}

void SDL_RenderPresent(void *renderer)
{
    static void (*present)(void *), (*viewport)(void *, struct Rect *);
    static uint32_t (*ticks)(void);
    static int (*get_color)(void *, uint8_t *, uint8_t *, uint8_t *, uint8_t *);
    static int (*set_color)(void *, uint8_t, uint8_t, uint8_t, uint8_t);
    static int (*fill)(void *, const struct Rect *, int);
    static uint32_t start;
    static unsigned frames;
    static char label[ROWS][LABEL_SIZE] = {"-- FPS", "Speed --", "RAM", "Free --", "Available --", "Frame max --", "Audio min --", "Clears --"};
    static struct Rect pixels[sizeof(label) * 35];
    static struct Rect box;
    static int count, previous_scale;
    if (!present) {
        present = dlsym(RTLD_NEXT, "SDL_RenderPresent");
        ticks = dlsym(RTLD_NEXT, "SDL_GetTicks");
        viewport = dlsym(RTLD_NEXT, "SDL_RenderGetViewport");
        get_color = dlsym(RTLD_NEXT, "SDL_GetRenderDrawColor");
        set_color = dlsym(RTLD_NEXT, "SDL_SetRenderDrawColor");
        fill = dlsym(RTLD_NEXT, "SDL_RenderFillRects");
    }
    if (!present) return;
    if (renderer && ticks && viewport && get_color && set_color && fill) {
        uint32_t now = ticks();
        int refresh = 0;
        if (!start) start = now;
        ++frames;
        if (now - start >= 1000) {
            update_label(label, frames * 1000 / (now - start), now - start);
            frames = 0;
            start = now;
            refresh = 1;
        }
        struct Rect area;
        viewport(renderer, &area);
        int scale = area.h >= 900 ? 2 : 1;
        if (refresh || scale != previous_scale) {
            count = 0;
            int widest = 0;
            int rows = overlay_full() ? ROWS : COMPACT_ROWS;
            for (int line = 0; line < rows; ++line) {
                int pos = (line == 3 || line == 4) ? 2 : 0;
                for (const unsigned char *c = (const unsigned char *)label[line]; *c; ++c, ++pos) {
                    for (int y = 0; y < 7; ++y)
                        for (int x = 0; x < 5; ++x)
                            if (glyph[*c][y] & (16 >> x))
                                pixels[count++] = (struct Rect){(pos*6+x+10)*scale, (line*9+y+10)*scale, scale, scale};
                }
                if (pos > widest) widest = pos;
            }
            box = (struct Rect){8*scale, 8*scale, (widest*6+3)*scale, (rows*9+2)*scale};
            previous_scale = scale;
        }
        uint8_t r, g, b, a;
        if (box.w + box.x <= area.w && box.h + box.y <= area.h && !get_color(renderer, &r, &g, &b, &a)) {
            set_color(renderer, 12, 16, 24, 255);
            fill(renderer, &box, 1);
            set_color(renderer, 246, 250, 255, 255);
            fill(renderer, pixels, count);
            set_color(renderer, r, g, b, a);
        }
    }
    present(renderer);
}
