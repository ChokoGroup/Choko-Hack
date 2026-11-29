#define _GNU_SOURCE
#undef _TIME_BITS
#define _TIME_BITS 32
#include "fel-shortcut.h"
#include <dlfcn.h>
#include <fcntl.h>
#include <linux/input.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

__asm__(".symver dlsym,dlsym@GLIBC_2.4");
__asm__(".symver clock_gettime,clock_gettime@GLIBC_2.17");
extern int old_ioctl(int, unsigned long, ...);
__asm__(".symver old_ioctl,ioctl@GLIBC_2.4");

struct rect { int x, y, w, h; };
struct color { uint8_t r, g, b, a; };
static const struct color white = {246, 250, 255, 255};
static const struct color yellow = {255, 211, 33, 255};

static struct {
    void (*present)(void *);
    void (*viewport)(void *, struct rect *);
    int (*get_color)(void *, uint8_t *, uint8_t *, uint8_t *, uint8_t *);
    int (*set_color)(void *, uint8_t, uint8_t, uint8_t, uint8_t);
    int (*fill)(void *, const struct rect *);
    int (*fill_rects)(void *, const struct rect *, int);
    int (*copy)(void *, void *, const struct rect *, const struct rect *);
    int (*query)(void *, void *, void *, int *, int *);
    void *(*create_texture)(void *, void *);
    void (*destroy_texture)(void *);
    void (*free_surface)(void *);
    void *(*open_font)(const char *, int);
    void (*close_font)(void *);
    void *(*text)(void *, const char *, struct color);
    int (*poll_event)(void *);
    int (*push_event)(void *);
    void (*delay)(uint32_t);
} sdl;

static int open_receiver(void)
{
    int fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (fd < 0)
        return -1;
    struct sockaddr_un address;
    socklen_t length = fel_socket_address(&address);
    if (bind(fd, (const struct sockaddr *)&address, length)) {
        close(fd);
        return -1;
    }
    return fd;
}

static int initialize(void)
{
#define FIND(field, symbol) do { sdl.field = dlsym(RTLD_NEXT, #symbol); if (!sdl.field) return -1; } while (0)
    FIND(viewport, SDL_RenderGetViewport);
    FIND(get_color, SDL_GetRenderDrawColor);
    FIND(set_color, SDL_SetRenderDrawColor);
    FIND(fill, SDL_RenderFillRect);
    sdl.fill_rects = dlsym(RTLD_NEXT,"SDL_RenderFillRects");
    FIND(copy, SDL_RenderCopy);
    FIND(query, SDL_QueryTexture);
    FIND(create_texture, SDL_CreateTextureFromSurface);
    FIND(destroy_texture, SDL_DestroyTexture);
    FIND(free_surface, SDL_FreeSurface);
    FIND(open_font, TTF_OpenFont);
    FIND(close_font, TTF_CloseFont);
    FIND(text, TTF_RenderUTF8_Blended);
    FIND(poll_event, SDL_PollEvent);
    FIND(push_event, SDL_PushEvent);
    FIND(delay, SDL_Delay);
#undef FIND

    const char *enabled = getenv("CHA_BADGES");
    char exe[512];
    ssize_t length = readlink("/proc/self/exe", exe, sizeof(exe)-1);
    if (!enabled || strcmp(enabled,"1") || length < 1)
        return -1;
    exe[length] = 0;
    const char *base = strrchr(exe, '/');
    return base && !strcmp(base + 1, "capcom") ? open_receiver() : -1;
}

static void *label(void *renderer, void *font, const char *text, struct color color)
{
    void *surface = sdl.text(font, text, color);
    if (!surface)
        return NULL;
    void *texture = sdl.create_texture(renderer, surface);
    sdl.free_surface(surface);
    return texture;
}

static void draw_label(void *renderer, void *texture, int center, int y)
{
    int width = 0, height = 0;
    if (texture && !sdl.query(texture, NULL, NULL, &width, &height)) {
        const struct rect dest = {center - width / 2, y, width, height};
        sdl.copy(renderer, texture, NULL, &dest);
    }
}

static void color(void *renderer, struct color value)
{
    sdl.set_color(renderer, value.r, value.g, value.b, value.a);
}

#ifndef FEL_PROMPT_TEST
static unsigned read_keys(int fd)
{
    unsigned char keys[(KEY_MAX+8)/8] = {0};
    if (old_ioctl(fd, EVIOCGKEY(sizeof(keys)), keys) < 0)
        return UINT32_MAX;
    unsigned buttons = 0;
    for (unsigned i = 0; i < 8; ++i) {
        unsigned key = BTN_JOYSTICK + i;
        if (keys[key / 8] & (1u << (key % 8)))
            buttons |= 1u << i;
    }
    return buttons;
}

static int read_direction(int fd)
{
    struct input_absinfo x;
    if (!old_ioctl(fd, EVIOCGABS(ABS_X), &x) && x.maximum > x.minimum) {
        int span = x.maximum - x.minimum;
        if (x.value < x.minimum + span/4) return -1;
        if (x.value > x.maximum - span/4) return 1;
    }
    struct input_absinfo hat;
    if (!old_ioctl(fd, EVIOCGABS(ABS_HAT0X), &hat))
        return (hat.value > 0) - (hat.value < 0);
    return 0;
}

static void reboot(void)
{
    FILE *child = popen("/opt/capcom/reboot-fel.sh && exec /etc/init.d/S11chokopoweroff rebootnow", "r");
    if (child) {
        char output[160];
        while (fgets(output,sizeof(output),child)) {}
        pclose(child);
    }
}
#else
extern unsigned cha_test_keys(int fd);
extern int cha_test_direction(int fd);
extern void cha_test_reboot(void);
#define read_keys cha_test_keys
#define read_direction cha_test_direction
#define reboot cha_test_reboot
#endif

union sdl_event {
    uint32_t type;
    uint64_t alignment;
    unsigned char bytes[64];
};

static int pump_events(union sdl_event *event)
{
    for (int i = 0; i < 64 && sdl.poll_event(event); ++i) {
        if (event->type == 0x100u) /* SDL_QUIT */
            return 1;
    }
    return 0;
}

static void show_prompt(void *renderer, int players[2])
{
    struct rect viewport;
    sdl.viewport(renderer, &viewport);
    if (viewport.w < 320 || viewport.h < 190)
        return;

    const char *font_path = "assets/fonts/Helvetica LT 77 Bold Condensed.ttf";
    int size = viewport.w / 36;
    if (size > 46) size = 46;
    if (size < 15) size = 15;
    void *font = sdl.open_font(font_path,size);
    void *small = sdl.open_font(font_path,size*2/3);
    if (!font || !small) {
        if (font) sdl.close_font(font);
        if (small) sdl.close_font(small);
        return;
    }
    void *title = label(renderer, font, "REBOOT INTO FEL MODE?", white);
    void *cancel = label(renderer, small, "Cancel", white);
    void *confirm = label(renderer, small, "Reboot into FEL mode", white);
    void *hint = label(renderer, small, "P1 Left/right or Start: Choose   Action: Select   Coin: Cancel", white);
    void *failed = label(renderer, small, "FEL reboot could not be started", yellow);
    sdl.close_font(small);
    sdl.close_font(font);
    if (!title || !cancel || !confirm || !hint || !failed)
        goto cleanup;

    struct color original = {0,0,0,255};
    sdl.get_color(renderer, &original.r, &original.g, &original.b, &original.a);
    int center = viewport.w / 2;
    int y = viewport.h / 2 - size*2;
    struct rect choices[2] = {{center-size*7, y+size*2, size*6, size},
                              {center+size, y+size*2, size*6, size}};
    unsigned selected = 0, previous = 0;
    int armed = 0, last_direction = 0, quit = 0, error = 0;
    uint32_t start = fel_monotonic_ms();
    uint32_t error_at = 0;
    union sdl_event event;
    while (!quit && fel_monotonic_ms() - start < 30000) {
        unsigned a = read_keys(players[0]), b = read_keys(players[1]);
        if (a == UINT32_MAX || b == UINT32_MAX)
            break;
        int direction = read_direction(players[0]);
        if (!armed) {
            armed = !a && !b && !direction;
        } else if (!error) {
            unsigned pressed = a & ~previous;
            if (pressed & 0x80u) {
                break;
            }
            if (direction && direction != last_direction)
                selected = direction > 0;
            else if (pressed & 0x40u)
                selected ^= 1;
            else if (pressed & 0x3fu) {
                if (!selected)
                    break;
                reboot();
                error = 1;
                error_at = fel_monotonic_ms();
            }
        }
        if (error && fel_monotonic_ms() - error_at >= 2500)
            break;
        previous = a;
        last_direction = direction;

        const struct rect background = {0,0,viewport.w,viewport.h};
        color(renderer, (struct color){13,23,52,255});
        sdl.fill(renderer,&background);
        draw_label(renderer,title,center,y);
        for (unsigned i=0;i<2;++i) {
            color(renderer, i == selected ? (struct color){28,89,164,255} : (struct color){35,45,67,255});
            sdl.fill(renderer,&choices[i]);
            if (i == selected) {
                struct rect underline = choices[i];
                underline.y += underline.h-2;
                underline.h = 2;
                color(renderer,yellow);
                sdl.fill(renderer,&underline);
            }
            draw_label(renderer,i ? confirm : cancel,choices[i].x+choices[i].w/2,choices[i].y+size/12);
        }
        draw_label(renderer,error ? failed : hint,center,y+size*4);
        sdl.present(renderer);

        quit = pump_events(&event);
        sdl.delay(25);
    }
    /* Give the player a moment to release the selection button before resuming. */
    uint32_t dismissed = fel_monotonic_ms();
    while (!quit && fel_monotonic_ms() - dismissed < 1000) {
        quit = pump_events(&event);
        if (read_keys(players[0]) == 0)
            break;
        sdl.delay(25);
    }
    if (quit)
        sdl.push_event(&event);
    sdl.set_color(renderer,original.r,original.g,original.b,original.a);
cleanup:
    if (title) sdl.destroy_texture(title);
    if (cancel) sdl.destroy_texture(cancel);
    if (confirm) sdl.destroy_texture(confirm);
    if (hint) sdl.destroy_texture(hint);
    if (failed) sdl.destroy_texture(failed);
}

#include "game-modal.c"
#include "list-transition.c"
#include "list-switch-modal.c"

static void draw_autofire_panel(void *renderer,unsigned player,unsigned panel)
{
    enum { MAX_RADIUS=8 };
    struct rect viewport;
    sdl.viewport(renderer,&viewport);
    if (viewport.w<100 || viewport.h<60) return;
    int radius=viewport.w/150;
    if (radius<3) radius=3;
    if (radius>MAX_RADIUS) radius=MAX_RADIUS;
    int step=3*radius+1, padding=radius+4, inset=radius+6;
    int width=2*(padding+radius)+1+2*step;
    struct rect background={player ? viewport.w-inset-width : inset,inset,
                            width,2*(padding+radius)+1+step};
    struct color original;
    if (sdl.get_color(renderer,&original.r,&original.g,&original.b,&original.a)) return;

    struct rect spans[2][CHA_PANEL_ACTIONS*(2*MAX_RADIUS+1)];
    int counts[2]={0,0};
    for (unsigned position=0;position<CHA_PANEL_ACTIONS;++position) {
        // The native action table stores A/B/C first. The top row is X/Y/Z.
        unsigned physical=(position+3)%CHA_PANEL_ACTIONS;
        unsigned enabled=(panel>>physical)&1u;
        int x=background.x+padding+radius+(int)(position%3)*step;
        int y=background.y+padding+radius+(int)(position/3)*step;
        for (int dy=-radius;dy<=radius;++dy) {
            int dx=radius;
            while (dx*dx+dy*dy>radius*radius) --dx;
            spans[enabled][counts[enabled]++]=(struct rect){x-dx,y+dy,2*dx+1,1};
        }
    }

    color(renderer,(struct color){12,15,21,255});
    sdl.fill(renderer,&background);
    if (counts[0]) {
        color(renderer,white);
        sdl.fill_rects(renderer,spans[0],counts[0]);
    }
    if (counts[1]) {
        color(renderer,(struct color){255,60,66,255});
        sdl.fill_rects(renderer,spans[1],counts[1]);
    }
    color(renderer,original);
}

void SDL_RenderPresent(void *renderer)
{
    static int socket_fd = -2;
    static uint32_t last_poll;
    if (!sdl.present)
        sdl.present = dlsym(RTLD_NEXT,"SDL_RenderPresent");
    if (!sdl.present)
        return;
    if (renderer && socket_fd == -2)
        socket_fd = initialize();
    list_visible=list_frame && !game_context;
    list_frame=false;
    if (renderer && list_switch_pending &&
        (list_visible || fel_monotonic_ms()-list_switch_time>=350)) {
        struct rect area;
        sdl.viewport(renderer,&area);
        if (list_visible) paint_list_icon(renderer,&area);
        show_loading_message(renderer,&area);
        if (list_visible) save_loading_frame(renderer);
        sdl.present(renderer);
        cha_handoff_note("old loading frame presented, exiting carousel");
        _exit(73);
    }
    if (renderer && list_visible && socket_fd>=0) {
        discard_loading_frame(renderer);
        struct rect area;
        sdl.viewport(renderer,&area);
        if (list_prompt) {
            list_prompt=false;
            choose_list(renderer,&area);
            return;
        }
        paint_list_icon(renderer,&area);
        mark_carousel_ready();
    } else {
        list_prompt=false;
        if (renderer && socket_fd>=0) paint_loading_frame(renderer);
    }
    if (renderer && game_context && requested_options && socket_fd>=0) {
        requested_options=false;
        process_game_prompt(renderer,true);
        return;
    }
    if (renderer && socket_fd >= 0) {
        uint32_t now = fel_monotonic_ms();
        if (now - last_poll >= 125) {
            last_poll = now;
            uint32_t request;
            if (recv(socket_fd,&request,sizeof(request),0) == sizeof(request) && fel_monotonic_ms()-request < 3000) {
                process_game_prompt(renderer,false);
                while (recv(socket_fd,&request,sizeof(request),0) > 0) {}
                return;
            }
        }
    }
    if (renderer && !game_is_paused() && !list_visible && sdl.fill_rects) {
        for (unsigned player=0;player<2;++player) {
            unsigned panel=cha_autofire_panel(player);
            if (panel&CHA_AUTOFIRE_PANEL_VISIBLE) draw_autofire_panel(renderer,player,panel);
        }
    }
    sdl.present(renderer);
}
