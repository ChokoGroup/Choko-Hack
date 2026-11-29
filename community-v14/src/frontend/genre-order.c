/* Included by badges.c so ordering and the badge use the same catalogue. */
#include <strings.h>

struct order_menu {
    void *vtable;
    unsigned focused, selected;
    void *card;
};
struct game_list {
    unsigned reserved[2];
    const char **games;
    const char **games_end;
    unsigned games_capacity;
    unsigned *order, *order_end;
};
struct sort_entry {
    unsigned index;
    const char *genre, *title;
};

static void *native_order_init(void *menu) __attribute__((naked));
static void *native_order_init(void *menu __attribute__((unused)))
{
    __asm__("movw r2, #0xefa4\n"
            "movt r2, #5\n"
            "movw r3, #0xf020\n"
            "movt r3, #5\n"
            "movw ip, #0x429c\n"
            "movt ip, #3\n"
            "bx ip\n");
}
static void native_order_sort(struct game_list *, const NativeString *) __attribute__((naked));
static void native_order_sort(struct game_list *list __attribute__((unused)),
                              const NativeString *mode __attribute__((unused)))
{
    __asm__("mov r3, r1\n"
            "movw r1, #0xefec\n"
            "push {r4, r5, r6, lr}\n"
            "movw ip, #0x1718\n"
            "movt ip, #5\n"
            "bx ip\n");
}

static void *order_init(struct order_menu *menu)
{
    void *result = native_order_init(menu);
    const char *settings = *(const char **)0x78e60;
    const char *config = settings ? *(const char *const *)(settings + 96) : NULL;
    if (config && strcmp(config, "genre") == 0)
        menu->selected = menu->focused = 3;
    return result;
}

static int order_left(struct order_menu *menu)
{
    if (menu->focused > 1 && menu->focused <= 3)
        --menu->focused;
    return 0;
}
static int order_right(struct order_menu *menu)
{
    if (menu->focused < 3)
        ++menu->focused;
    return 0;
}
static int order_up(struct order_menu *menu)
{
    if (menu->focused > 3)
        menu->focused -= 3;
    return 0;
}
static int order_down(struct order_menu *menu)
{
    if (menu->focused <= 3)
        menu->focused += 3;
    return 1;
}
static int order_select(struct order_menu *menu)
{
    static const char *const modes[] = {"az", "rand", "genre"};
    if (menu->focused >= 1 && menu->focused <= 3) {
        const char *mode = modes[menu->focused - 1];
        NativeString value = {.data = (char *)mode, .length = strlen(mode)};
        void (*set_order)(void *, const NativeString *) = (void *)0x39978;
        set_order(*(void **)0x78e60, &value);
        menu->selected = menu->focused;
    }
    return 0;
}

static void order_render(struct order_menu *menu)
{
    static const char *const labels[] = {"ALPHABETICAL", "RANDOM", "GENRE"};
    void *renderer = *(void **)0x78e40;
    void **textures = *(void ***)0x78e6c;
    int heading_box[] = {248, 225, 1425, 690};
    void (*draw_text)(const NativeString *, void *, void *, int, int, int, int) = (void *)0x38134;
    void (*draw_card)(void *, const NativeString *, int, int, int, int) = (void *)0x3dd4c;
    NativeString heading = {.data = "GAME SELECTION ORDER", .length = 20};
    SDL_RenderCopy(renderer, textures[6], NULL, heading_box);
    draw_text(&heading, *(void **)0x78e50, *(void **)0x78800, 298, 259, 1425, 690);
    for (unsigned i = 0; i < 3; ++i) {
        NativeString label = {.data = (char *)labels[i], .length = strlen(labels[i])};
        draw_card(menu->card, &label, 315 + 420 * i, 450,
                  menu->focused == i + 1, menu->selected == i + 1);
    }
}

static const char *order_genre(const char *game)
{
    Metadata *metadata = count ? lookup((void *)game) : NULL;
    const char *category = metadata ? metadata->genre : "";
    if (strcasecmp(category, "Shoot 'em up") == 0)
        return "Shooter";
    if (*category)
        return category;

    const NativeString *native = (const void *)(game + 168);
    if (native->length == 1 && native->data) {
        switch (*native->data) {
        case 'S': return "Shooter";
        case 'B': return "Beat 'em up";
        case 'Z': return "Puzzle";
        case 'F': return "Fighter";
        case 'P': return "Platformer";
        case 'R': return "Sports";
        }
    }
    return NULL;
}

static int compare_games(const void *first, const void *second)
{
    const struct sort_entry *a = first, *b = second;
    if (!!a->genre != !!b->genre)
        return a->genre ? -1 : 1;
    int result = a->genre ? strcasecmp(a->genre, b->genre) : 0;
    if (!result)
        result = strcasecmp(a->title, b->title);
    return result ? result : (a->index > b->index) - (a->index < b->index);
}

static void order_sort(struct game_list *list, const NativeString *mode)
{
    if (strcmp(mode->data, "genre") != 0) {
        native_order_sort(list, mode);
        return;
    }

    size_t n = list->order_end - list->order;
    size_t games = list->games_end - list->games;
    if (n < 2 || n > 1024 || n > games)
        return;
    struct sort_entry *entries = malloc(n * sizeof(*entries));
    if (!entries)
        return;
    for (size_t i = 0; i < n; ++i) {
        unsigned index = list->order[i];
        if (index >= games || !list->games[index]) {
            free(entries);
            return;
        }
        const char *game = list->games[index];
        const NativeString *title = (const void *)(game + 48);
        entries[i] = (struct sort_entry){index, order_genre(game), title->data ? title->data : ""};
    }
    qsort(entries, n, sizeof(*entries), compare_games);
    for (size_t i = 0; i < n; ++i)
        list->order[i] = entries[i].index;
    free(entries);
}

#include "carousel-controls.c"
#include "native-game-menu.c"

static void install_genre_order(void)
{
    static const struct {
        uintptr_t address;
        uint32_t words[3];
        void *target;
    } hooks[] = {
        {0x18990, {0xe3500000, 0xd3a02000, 0xc3a02001}, native_list_corner},
        {0x33f50, {0xe5903004, 0xe3530002, 0x03a03001}, order_left},
        {0x33f68, {0xe5903004, 0xe3530001, 0x03a03002}, order_right},
        {0x33f80, {0xe5903004, 0xe3530002, 0xc2433002}, order_up},
        {0x33f98, {0xe5903004, 0xe3530002, 0xd2833002}, order_down},
        {0x33fc8, {0xe92d40f0, 0xe24dd024, 0xe5904004}, order_select},
        {0x34094, {0xe30e3f8c, 0xe308ce6c, 0xe3403005}, order_render},
        {0x34290, {0xe59f20f0, 0xe30f3020, 0xe3403005}, order_init},
        {0x4c25c, {0xe595300c, 0xe3530000, 0x0a000002}, native_game_pause_gate},
        {0x50bf4, {0xe92d47f0, 0xe1a04000, 0xe24dd038}, draw_carousel},
        {0x4ce98, {0xe59f8b60, 0xe28d0090, 0xebff2884}, native_game_event},
        {0x4cee4, {0xe3530004, 0x979ff103, 0xea000046}, game_menu_select},
        {0x4d4cc, {0xe59f2550, 0xe1a00006, 0xe594835c}, game_menu_second_row},
        {0x4d5a4, {0xe5970000, 0xebff25b1, 0xeafffe36}, game_menu_present},
        {0x4d610, {0xe595236c, 0xe3540000, 0xaa000112}, game_menu_x},
        {0x4d99c, {0xe1520001, 0x9affff21, 0xe595236c}, game_menu_y},
        {0x5170c, {0xe1a03001, 0xe30e1fec, 0xe92d4070}, order_sort},
    };
    static const uintptr_t pages[] = {0x18000, 0x33000, 0x34000, 0x4c000, 0x4d000, 0x50000, 0x51000};
    if (sysconf(_SC_PAGESIZE) != 4096)
        return;
    for (size_t i = 0; i < sizeof(hooks) / sizeof(*hooks); ++i)
        if (memcmp((const void *)hooks[i].address, hooks[i].words, 12) != 0)
            return;
    size_t writable = 0;
    while (writable < sizeof(pages) / sizeof(*pages) &&
           mprotect((void *)pages[writable], 4096, PROT_READ | PROT_WRITE | PROT_EXEC) == 0)
        ++writable;
    if (writable == sizeof(pages) / sizeof(*pages)) {
        for (size_t i = 0; i < sizeof(hooks) / sizeof(*hooks); ++i) {
            uint32_t *code = (void *)hooks[i].address;
            code[0] = 0xe59fc000;
            code[1] = 0xe12fff1c;
            code[2] = (uintptr_t)hooks[i].target;
            __builtin___clear_cache((char *)code, (char *)code + 12);
        }
    }
    while (writable)
        mprotect((void *)pages[--writable], 4096, PROT_READ | PROT_EXEC);
}
