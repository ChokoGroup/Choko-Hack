/* Native Capcom 1.71 carousel and in-game menu input extensions. */
extern short SDL_JoystickGetAxis(void *, int);
extern unsigned SDL_GetTicks(void);
extern unsigned char SDL_JoystickGetButton(void *, int);
extern int SDL_PollEvent(void *);
#include "game-shortcuts.h"

static void *player_joystick(unsigned player)
{
    return ((void **)0x78e2c)[player];
}

static unsigned joystick_buttons(unsigned player)
{
    void *joystick=player_joystick(player);
    unsigned mask=0;
    if (joystick)
        for (unsigned button=0;button<8;++button)
            if (SDL_JoystickGetButton(joystick,button))
                mask|=1u<<button;
    return mask;
}

__attribute__((used,noinline)) static int game_event(void *event, const char *game)
{
    static struct GameShortcutState shortcut={.blocked=true};
    int pending=SDL_PollEvent(event);
    unsigned p1=joystick_buttons(0), p2=joystick_buttons(1);
    bool playing=__atomic_load_n(game+129,__ATOMIC_RELAXED)==0;
    unsigned now=(p1==CHA_QUIT_CHORD || p1==CHA_RESTART_CHORD) ? SDL_GetTicks() : 0;
    enum GameShortcut action=game_shortcut_update(&shortcut,p1,p2,now,playing);
    return action==GAME_SHORTCUT_NONE ? pending : -(int)action;
}

/* This point is shared by the native game's render and idle loops, before taking
   the event mutex. On a shortcut, enter the same cleanup used by Quit/Restart. */
static void native_game_event(void) __attribute__((naked));
static void native_game_event(void)
{
    __asm__("add r0,sp,#144\n"
            "mov r1,r4\n"
            "bl game_event\n"
            "cmp r0,#0\n"
            "bge 1f\n"
            "cmn r0,#2\n"
            "streq sl,[sp,#40]\n"
            "mov r3,#0\n"
            "strb r3,[r4,#129]\n"
            "strb r3,[r4,#128]\n"
            "movw ip,#0xd0c8\n"
            "movt ip,#4\n"
            "bx ip\n"
            "1:\n"
            "movw r8,#0x9228\n"
            "movt r8,#7\n"
            "movw ip,#0xcea4\n"
            "movt ip,#4\n"
            "bx ip\n");
}


static int same_genre(const char *a, const char *b)
{
    return a && b ? strcasecmp(a,b) == 0 : a == b;
}

static unsigned genre_target(const char **games, const unsigned *order, unsigned size,
                             unsigned current, int direction)
{
    if (size < 2 || current >= size)
        return current;
    unsigned start = current;
    const char *category = order_genre(games[order[current]]);
    while (start && same_genre(category,order_genre(games[order[start-1]])))
        --start;
    if (direction > 0) {
        unsigned next = current + 1;
        while (next < size && same_genre(category,order_genre(games[order[next]])))
            ++next;
        return next < size ? next : 0;
    }
    unsigned previous = start ? start-1 : size-1;
    category = order_genre(games[order[previous]]);
    while (previous && same_genre(category,order_genre(games[order[previous-1]])))
        --previous;
    return previous;
}

static void native_draw_carousel(struct game_list *) __attribute__((naked));
static void native_draw_carousel(struct game_list *list __attribute__((unused)))
{
    __asm__("push {r4-r9, sl, lr}\n"
            "mov r4, r0\n"
            "sub sp, sp, #56\n"
            "movw ip, #0x0c00\n"
            "movt ip, #5\n"
            "bx ip\n");
}

static void draw_carousel(struct game_list *list)
{
    static int previous;
    const char *settings = *(const char **)0x78e60;
    const char *mode = settings ? *(const char *const *)(settings+96) : NULL;
    void *joystick = *(void **)0x78e30;
    if (mode && !strcmp(mode,"genre") && joystick) {
        short axis = SDL_JoystickGetAxis(joystick,0);
        int direction = axis < -12000 ? -1 : axis > 12000 ? 1 : 0;
        if (direction && direction != previous && list->games && list->order) {
            unsigned count = list->order_end - list->order;
            unsigned games = list->games_end - list->games;
            unsigned *selection = *(unsigned **)((char *)list+64);
            if (count && count <= 1024 && selection && selection[0] < count &&
                selection[1] >= count-1) {
                unsigned i = 0;
                while (i < count && list->order[i] < games && list->games[list->order[i]])
                    ++i;
                if (i == count) {
                    unsigned current = selection[0];
                    unsigned target = genre_target(list->games,list->order,count,current,direction);
                    if (target != current) {
                        void (*const stop_tile_music)(const char *) = (void *)0x46508;
                        stop_tile_music(list->games[list->order[current]]);
                        selection[0] = target;
                        /* Let the native draw path play the scroll sound, including its mute check. */
                        ((unsigned char *)selection)[84] = 1;
                    }
                }
            }
        }
        previous = direction;
    } else {
        previous = 0;
    }
    if (!cha_list_transition_pending())
        native_draw_carousel(list);
    cha_list_carousel_frame(player_joystick(0));
}

__attribute__((used,noinline)) static int stop_scroll_at_list_corner(int y, int x, void *screen)
{
    if (x>=-12000 || y<=12000 || !cha_list_corner_focused())
        return 0;
    /* The factory Down+Right branch calls this same virtual stop method. */
    void *carousel=*(void **)((char *)screen+80);
    if (!carousel) return 0;
    void (**methods)(void *)=*(void (***)(void *))carousel;
    methods[9](carousel);
    return 1;
}

static void native_list_corner(void) __attribute__((naked));
static void native_list_corner(void)
{
    __asm__("push {r0-r3, ip, lr}\n"
            "mov r1, r7\n"
            "mov r2, r4\n"
            "bl stop_scroll_at_list_corner\n"
            "cmp r0, #0\n"
            "pop {r0-r3, ip, lr}\n"
            "beq 1f\n"
            "movw ip, #0x8084\n"
            "movt ip, #1\n"
            "bx ip\n"
            "1:\n"
            "cmp r0, #0\n"
            "movle r2, #0\n"
            "movgt r2, #1\n"
            "movw ip, #0x899c\n"
            "movt ip, #1\n"
            "bx ip\n");
}

/* The native pause handler only acts on Start+Coin for either player. */
struct pause_gate { unsigned since; int pair, blocked, fired; };

static unsigned read_pause_delay(const char *path)
{
    static const char key[] = "pause_delay ";
    unsigned delay = 150;
    FILE *settings = fopen(path, "r");
    if (!settings)
        return delay;

    char line[512];
    while (fgets(line, sizeof(line), settings)) {
        if (strncmp(line, key, sizeof(key) - 1))
            continue;
        char *value = line + sizeof(key) - 1;
        value[strcspn(value, "\r\n")] = '\0';
        if (!strcmp(value, "50"))
            delay = 50;
        else if (!strcmp(value, "150"))
            delay = 150;
        else if (!strcmp(value, "300"))
            delay = 300;
        else if (!strcmp(value, "500"))
            delay = 500;
    }
    fclose(settings);
    return delay;
}

static int pause_gate_update(struct pause_gate *gate, unsigned mask, unsigned now,
                             unsigned delay, bool p1_action)
{
    if (!mask) {
        *gate = (struct pause_gate){0};
        return 0;
    }
    /* Either player can pause. If both participate, wait for complete release. */
    if (((mask & 3) && (mask & 12)) || ((mask & 3)==3 && p1_action))
        gate->blocked = 1;
    int pair = (mask & 3) == 3 || (mask & 12) == 12;
    if (gate->blocked || !pair || gate->fired) {
        gate->pair = 0;
        return 0;
    }
    if (!gate->pair) {
        gate->pair = 1;
        gate->since = now;
        return 0;
    }
    if (now - gate->since < delay)
        return 0;
    gate->fired = 1;
    return 1;
}

__attribute__((used,noinline)) static int pause_requested(const unsigned *buttons)
{
    static struct pause_gate gate;
    unsigned mask = (!!buttons[2]) | ((!!buttons[3])<<1) |
                    ((!!buttons[18])<<2) | ((!!buttons[19])<<3);
    static unsigned delay;
    if (!delay && mask)
        delay = read_pause_delay("/.choko/boot-settings.conf");
    void *p1=(mask & 3)==3 ? player_joystick(0) : NULL;
    bool p1_action=p1 && (SDL_JoystickGetButton(p1,0) || SDL_JoystickGetButton(p1,3));
    return pause_gate_update(&gate,mask,mask ? SDL_GetTicks() : 0,delay,p1_action);
}

static void native_game_pause_gate(void) __attribute__((naked));
static void native_game_pause_gate(void)
{
    __asm__("mov r0, r5\n"
            "bl pause_requested\n"
            "cmp r0, #0\n"
            "popeq {r3-r9, sl, fp, pc}\n"
            "movw ip, #0xc28c\n"
            "movt ip, #4\n"
            "bx ip\n");
}
