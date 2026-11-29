/* Included by the FEL prompt to reuse its rendering and controller input. */
#include "game-options.h"

static _Thread_local char *game_context;
static bool requested_options;
enum { NATIVE_GAME_PAUSE_OFFSET=129 };

static bool game_is_paused(void)
{
    return game_context &&
        __atomic_load_n((unsigned char *)game_context+NATIVE_GAME_PAUSE_OFFSET,__ATOMIC_RELAXED);
}

void SDL_RenderPresent(void *renderer);

void cha_game_present(void *renderer, void *game)
{
    game_context=game;
    SDL_RenderPresent(renderer);
    game_context=NULL;
}

void cha_request_game_options(void)
{
    requested_options=cha_game_options_available();
}

struct GamePause {
    char *game;
    unsigned char prior;
    unsigned device;
    bool was_playing;
};

static struct GamePause pause_game(void)
{
    struct GamePause pause={.game=game_context};
    if (!pause.game)
        return pause;

    /* Match the native menu's mutex and gameplay pause flag in Capcom 1.71. */
    int (*lock_native)(void *)=(void *)0x16c2c;
    int (*unlock_native)(void *)=(void *)0x17c34;
    void *mutex=(void *)0x79228;
    if (lock_native(mutex)) {
        pause.game=NULL;
        return pause;
    }
    pause.prior=__atomic_load_n(pause.game+NATIVE_GAME_PAUSE_OFFSET,__ATOMIC_RELAXED);
    __atomic_store_n(pause.game+NATIVE_GAME_PAUSE_OFFSET,1,__ATOMIC_RELAXED);
    unlock_native(mutex);

    pause.device=*(unsigned *)(pause.game+144);
    int (*status)(unsigned)=dlsym(RTLD_NEXT,"SDL_GetAudioDeviceStatus");
    void (*audio_pause)(unsigned,int)=dlsym(RTLD_NEXT,"SDL_PauseAudioDevice");
    if (pause.device && status && audio_pause && status(pause.device)==1) {
        audio_pause(pause.device,1);
        pause.was_playing=true;
    }
    return pause;
}

static void restore_game(const struct GamePause *pause, bool resume)
{
    if (!pause->game)
        return;
    if (pause->was_playing) {
        void (*audio_pause)(unsigned,int)=dlsym(RTLD_NEXT,"SDL_PauseAudioDevice");
        void (*clear)(unsigned)=dlsym(RTLD_NEXT,"SDL_ClearQueuedAudio");
        if (clear) clear(pause->device);
        if (audio_pause) audio_pause(pause->device,0);
    }
    int (*lock_native)(void *)=(void *)0x16c2c;
    int (*unlock_native)(void *)=(void *)0x17c34;
    void *mutex=(void *)0x79228;
    if (!lock_native(mutex)) {
        __atomic_store_n(pause->game+NATIVE_GAME_PAUSE_OFFSET,resume ? 0 : pause->prior,__ATOMIC_RELAXED);
        unlock_native(mutex);
    }
}

#ifndef FEL_PROMPT_TEST
static int vertical_axis(int fd)
{
    struct input_absinfo y;
    if (!old_ioctl(fd,EVIOCGABS(ABS_Y),&y) && y.maximum>y.minimum) {
        int span=y.maximum-y.minimum;
        if (y.value<y.minimum+span/4) return -1;
        if (y.value>y.maximum-span/4) return 1;
    }
    if (!old_ioctl(fd,EVIOCGABS(ABS_HAT0Y),&y))
        return (y.value>0)-(y.value<0);
    return 0;
}
#else
static int vertical_axis(int fd) { (void)fd; return 0; }
#endif

static void options_label(void *renderer, void *font, const char *text, int x, int y,int width,
                          struct color tint)
{
    void *texture=label(renderer,font,text,tint);
    if (!texture)
        return;
    int w=0,h=0;
    if (!sdl.query(texture,NULL,NULL,&w,&h) && w>0 && h>0) {
        if (w>width) {
            h=h*width/w;
            w=width;
        }
        struct rect target={x,y,w,h};
        sdl.copy(renderer,texture,NULL,&target);
    }
    sdl.destroy_texture(texture);
}

static void option_page(unsigned selected,unsigned entries,unsigned rows,unsigned *first,unsigned *end)
{
    unsigned last=(entries-1)/rows*rows;
    if (last && entries-last==1) --last;
    if (selected>=last) {
        *first=last;
        *end=entries;
    } else {
        *first=selected/rows*rows;
        *end=*first+rows;
        if (*end>last) *end=last;
    }
}

enum { OPTIONS_BACK=1, OPTIONS_SAVE, OPTIONS_RESET, OPTIONS_AUTOFIRE, OPTIONS_REMAP };

static void paint_options(void *renderer,void *font,const struct rect *area,
                          const struct ChaDip *dips,unsigned n,bool service,
                          unsigned selected,unsigned rows,unsigned cell,bool error)
{
    const struct rect background={0,0,area->w,area->h};
    color(renderer,(struct color){13,23,52,255});
    sdl.fill(renderer,&background);
    int left=area->w/6, width=area->w-2*left;
    int base=(area->h-(int)(rows+3)*cell)/2;
    if (base<4) base=4;
    options_label(renderer,font,"GAME OPTIONS",left,base,width,yellow);

    const unsigned entries=n+service+OPTIONS_REMAP;
    unsigned first,end;
    option_page(selected,entries,rows,&first,&end);
    for (unsigned i=first;i<end;++i) {
        int y=base+(int)(i-first+1)*cell;
        if (i==selected) {
            struct rect bar={left-7,y,width+14,cell-2};
            color(renderer,(struct color){28,89,164,255});
            sdl.fill(renderer,&bar);
        }
        const char *title;
        if (service && i==0) title="Open Service Menu";
        else if (i==entries-OPTIONS_REMAP) title="Button remapping";
        else if (i==entries-OPTIONS_AUTOFIRE) title="Autofire";
        else if (i==entries-OPTIONS_RESET) title="Reset to default";
        else if (i==entries-OPTIONS_SAVE) title="Save and Exit";
        else if (i==entries-OPTIONS_BACK) title="Back";
        else {
            const struct ChaDip *dip=&dips[i-service];
            title=dip->title;
            options_label(renderer,font,dip->choices[dip->selected],left+width*3/5,y,width*2/5,white);
        }
        options_label(renderer,font,title,left,y,width*3/5,i==selected ? yellow : white);
    }
    const char *hint=error ? "Unable to save settings" :
        "P1 Up/down: Choose   Left/right: Change   Action: Select   Coin: Cancel";
    int hint_y=base+(int)(rows+1)*cell+cell/2;
    options_label(renderer,font,hint,left,hint_y,width,white);
}

enum { AUTOFIRE_ROWS=10, REMAP_ROWS=9, ACTION_SPEED_ROW=CHA_PANEL_ACTIONS+1 };
enum ActionOptionsPage { ACTION_OPTIONS_CLOSED, ACTION_OPTIONS_REMAP, ACTION_OPTIONS_AUTOFIRE };
static const unsigned action_order[]={3,4,5,0,1,2};

static enum ChaAutofireMode autofire_mode(const struct ChaAutofire *settings,unsigned player,unsigned button)
{
    unsigned bit=1u<<button;
    if (settings->toggles[player]&bit) return CHA_AUTOFIRE_TOGGLE;
    return settings->masks[player]&bit ? CHA_AUTOFIRE_HOLD : CHA_AUTOFIRE_OFF;
}

static int autofire_font_size(int normal_size,int height)
{
    int cell_limit=(height-8)/(AUTOFIRE_ROWS+3);
    int smaller=cell_limit*2/3;
    return normal_size<smaller ? normal_size : smaller;
}

static void paint_action_options(void *renderer,void *font,const struct rect *area,
                                 const struct ChaAutofire *settings,const struct ChaButtonRemap *remap,
                                 enum ActionOptionsPage page,unsigned player,unsigned selected,unsigned cell)
{
    const struct rect background={0,0,area->w,area->h};
    color(renderer,(struct color){13,23,52,255});
    sdl.fill(renderer,&background);
    int left=area->w/6, width=area->w-2*left;
    bool rapid=page==ACTION_OPTIONS_AUTOFIRE;
    unsigned rows=rapid ? AUTOFIRE_ROWS : REMAP_ROWS;
    int base=(area->h-((int)rows+3)*(int)cell)/2;
    if (base<4) base=4;
    options_label(renderer,font,rapid ? "AUTOFIRE" : "BUTTON REMAPPING",left,base,width,yellow);
    const char *const positions[]={"Top left","Top middle","Top right",
                                   "Bottom left","Bottom middle","Bottom right"};
    const char *const modes[]={"Off","Hold","Toggle"};
    char player_label[16], speed_label[16];
    snprintf(player_label,sizeof(player_label),"%u",player+1);
    snprintf(speed_label,sizeof(speed_label),"%u",settings->speeds[player]);
    for (unsigned i=0;i<rows;++i) {
        int y=base+(int)(i+1)*cell;
        if (i==selected) {
            struct rect bar={left-7,y,width+14,cell-2};
            color(renderer,(struct color){28,89,164,255});
            sdl.fill(renderer,&bar);
        }
        const char *title="Back";
        const char *value="";
        char panel_label[32];
        if (i==0) {
            title="Player";
            value=player_label;
        } else if (i<=CHA_PANEL_ACTIONS) {
            unsigned physical=action_order[i-1];
            snprintf(panel_label,sizeof(panel_label),"%s  %s",cha_panel_action_label(physical),positions[i-1]);
            title=panel_label;
            int button=cha_autofire_action_id(player,physical);
            if (button<0) value="Unavailable";
            else if (rapid) value=modes[autofire_mode(settings,player,(unsigned)button)];
            else value=cha_panel_action_label(remap->targets[player][physical]);
        } else if (rapid && i==ACTION_SPEED_ROW) {
            title="Speed";
            value=speed_label;
        } else if (i==rows-2) {
            title="Reset to default";
            value="Both players";
        }
        options_label(renderer,font,title,left,y,width*3/5,i==selected ? yellow : white);
        if (*value) options_label(renderer,font,value,left+width*3/5,y,width*2/5,white);
    }
    options_label(renderer,font,"P1 Up/down: Choose   Left/right: Change   Action: Select   Coin: Back",
                  left,base+(int)(rows+1)*cell+cell/2,width,white);
}

static bool show_game_options(void *renderer, int players[2])
{
    struct ChaDip *dips=calloc(CHA_DIP_COUNT,sizeof(*dips));
    if (!dips) return false;
    unsigned n=cha_copy_dips(dips,CHA_DIP_COUNT);
    bool service=cha_service_available();
    struct ChaAutofire autofire;
    struct ChaButtonRemap remap;
    cha_copy_autofire(&autofire);
    cha_copy_button_remap(&remap);
    struct rect viewport;
    sdl.viewport(renderer,&viewport);
    if (viewport.w<320 || viewport.h<190) { free(dips); return false; }

    int size=viewport.w/40;
    if (size<14) size=14;
    if (size>36) size=36;
    if (size>viewport.h/8) size=viewport.h/8;
    unsigned cell=(unsigned)size*3/2;
    unsigned rows=viewport.h/cell-3;
    if (!rows) rows=1;
    if (rows>15) rows=15;
    const unsigned entries=n+service+OPTIONS_REMAP;
    static const char font_path[]="assets/fonts/Helvetica LT 77 Bold Condensed.ttf";
    void *font=sdl.open_font(font_path,size);
    if (!font) { free(dips); return false; }
    int autofire_size=autofire_font_size(size,viewport.h);
    void *autofire_font=autofire_size==size ? font : NULL;
    struct color original={0,0,0,255};
    sdl.get_color(renderer,&original.r,&original.g,&original.b,&original.a);

    bool armed=false, exit=false, service_request=false, error=false, dirty=false, redraw=true;
    enum ActionOptionsPage action_page=ACTION_OPTIONS_CLOSED;
    bool actions_dirty=cha_autofire_unsaved();
    unsigned selected=0, old_buttons=0, player=0, action_row=0;
    int old_x=0,old_y=0;
    uint32_t last_input=fel_monotonic_ms();
    union sdl_event event;
    while (!exit && fel_monotonic_ms()-last_input<60000) {
        unsigned a=read_keys(players[0]), b=read_keys(players[1]);
        if (a==UINT32_MAX || b==UINT32_MAX) break;
        int x=read_direction(players[0]),y=vertical_axis(players[0]);
        if (!armed) {
            armed=!a && !b && !x && !y;
        } else {
            unsigned pressed=a&~old_buttons;
            if (pressed || x!=old_x || y!=old_y) { last_input=fel_monotonic_ms(); redraw=true; }
            if (action_page) {
                bool rapid=action_page==ACTION_OPTIONS_AUTOFIRE;
                unsigned action_rows=rapid ? AUTOFIRE_ROWS : REMAP_ROWS;
                if (pressed&0x80u || (action_row==action_rows-1 && (pressed&0x3fu)))
                    action_page=ACTION_OPTIONS_CLOSED;
                else if (y && y!=old_y)
                    action_row=(action_row+(y>0?1:action_rows-1))%action_rows;
                else if ((x && x!=old_x) || (pressed&0x3fu)) {
                    if (action_row==0)
                        player=1-player;
                    else if (action_row<=CHA_PANEL_ACTIONS) {
                        unsigned physical=action_order[action_row-1];
                        int button=cha_autofire_action_id(player,physical);
                        if (button>=0) {
                            if (rapid) {
                                unsigned bit=1u<<button;
                                unsigned mode=(autofire_mode(&autofire,player,(unsigned)button)+(x<0?2:1))%3;
                                autofire.masks[player]&=~bit;
                                autofire.toggles[player]&=~bit;
                                if (mode==CHA_AUTOFIRE_HOLD) autofire.masks[player]|=bit;
                                if (mode==CHA_AUTOFIRE_TOGGLE) autofire.toggles[player]|=bit;
                                actions_dirty=true;
                            } else {
                                unsigned *target=&remap.targets[player][physical];
                                unsigned next=*target;
                                for (unsigned i=0;i<CHA_PANEL_ACTIONS;++i) {
                                    next=(next+(x<0?CHA_PANEL_ACTIONS-1:1))%CHA_PANEL_ACTIONS;
                                    if (cha_autofire_action_id(player,next)>=0) {
                                        *target=next;
                                        actions_dirty=true;
                                        break;
                                    }
                                }
                            }
                        }
                    } else if (rapid && action_row==ACTION_SPEED_ROW) {
                        autofire.speeds[player]=(autofire.speeds[player]+(x<0?7:0))%9+1;
                        actions_dirty=true;
                    } else if (action_row==action_rows-2 && (pressed&0x3fu)) {
                        if (rapid) cha_reset_autofire(&autofire);
                        else cha_reset_button_remap(&remap);
                        actions_dirty=true;
                    }
                }
            } else if (pressed&0x80u) {
                break;
            } else if (y && y!=old_y)
                selected=(selected+(y>0?1:entries-1))%entries;
            else if (selected>=service && selected<entries-OPTIONS_REMAP && x && x!=old_x) {
                struct ChaDip *dip=&dips[selected-service];
                dip->selected=(dip->selected+(x>0?1:dip->count-1))%dip->count;
                dip->overridden=true;
                dirty=true;
            } else if (pressed&0x3fu) {
                if (service && selected==0) {
                    service_request=true;
                    exit=true;
                } else if (selected==entries-OPTIONS_REMAP || selected==entries-OPTIONS_AUTOFIRE) {
                    if (!autofire_font) autofire_font=sdl.open_font(font_path,autofire_size);
                    if (autofire_font)
                        action_page=selected==entries-OPTIONS_AUTOFIRE ? ACTION_OPTIONS_AUTOFIRE : ACTION_OPTIONS_REMAP;
                    else error=true;
                    action_row=0;
                } else if (selected==entries-OPTIONS_RESET) {
                    cha_reset_dips(dips,n);
                    cha_reset_button_remap(&remap);
                    cha_reset_autofire(&autofire);
                    dirty=n>0;
                    actions_dirty=true;
                    selected=entries-OPTIONS_SAVE;
                } else if (selected==entries-OPTIONS_SAVE) {
                    if (dirty && cha_save_dips(dips,n)) dirty=false;
                    if (!dirty && actions_dirty && cha_save_game_inputs(&autofire,&remap)) actions_dirty=false;
                    if (!dirty && !actions_dirty) exit=true;
                    else error=true;
                } else if (selected==entries-OPTIONS_BACK) {
                    exit=true;
                }
            }
        }
        old_x=x; old_y=y; old_buttons=a;
        if (exit) break;
        if (redraw) {
            if (action_page)
                paint_action_options(renderer,autofire_font,&viewport,&autofire,&remap,
                                     action_page,player,action_row,(unsigned)autofire_size*3/2);
            else
                paint_options(renderer,font,&viewport,dips,n,service,selected,rows<entries?rows:entries,cell,error);
            sdl.present(renderer);
            redraw=false;
        }
        if (pump_events(&event)) {
            sdl.push_event(&event);
            break;
        }
        sdl.delay(35);
    }
    uint32_t now=fel_monotonic_ms();
    while (read_keys(players[0]) && fel_monotonic_ms()-now<750) {
        if (pump_events(&event)) { sdl.push_event(&event); break; }
        sdl.delay(25);
    }
    sdl.set_color(renderer,original.r,original.g,original.b,original.a);
    if (autofire_font && autofire_font!=font) sdl.close_font(autofire_font);
    sdl.close_font(font);
    free(dips);
    return service_request;
}

static void process_game_prompt(void *renderer,bool options)
{
#ifndef FEL_PROMPT_TEST
    int players[]={
        open("/dev/input/event2",O_RDONLY|O_CLOEXEC),
        open("/dev/input/event3",O_RDONLY|O_CLOEXEC)
    };
#else
    int players[]={0,1};
#endif
    if (players[0]>=0 && players[1]>=0) {
        struct GamePause pause=pause_game();
        bool service=false;
        if (options) service=show_game_options(renderer,players);
        else show_prompt(renderer,players);
        if (service) cha_request_service();
        restore_game(&pause,service);
    }
#ifndef FEL_PROMPT_TEST
    for (int i=0;i<2;++i)
        if (players[i]>=0) close(players[i]);
#endif
}
