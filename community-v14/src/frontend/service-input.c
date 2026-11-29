#define _GNU_SOURCE
#undef _TIME_BITS
#define _TIME_BITS 32
#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include "libretro.h"
#include "game-options.h"
#include "fel-shortcut.h"

__asm__(".symver dlsym,dlsym@GLIBC_2.4");
__asm__(".symver clock_gettime,clock_gettime@GLIBC_2.17");
extern int lock(pthread_mutex_t *);
extern int unlock(pthread_mutex_t *);
extern int old_fscanf(FILE *,const char *,...);
__asm__(".symver lock,pthread_mutex_lock@GLIBC_2.4");
__asm__(".symver unlock,pthread_mutex_unlock@GLIBC_2.4");
__asm__(".symver old_fscanf,fscanf@GLIBC_2.4");

#ifndef CHA_SERVICE_DIR
#define CHA_SERVICE_DIR "/.choko"
#endif

static retro_environment_t frontend_environment;
static void (*core_set_environment)(retro_environment_t);
static void (*set_input)(retro_input_state_t);
static void (*set_input_poll)(retro_input_poll_t);
static retro_input_state_t frontend_input;
static retro_input_poll_t frontend_poll;
static bool (*core_load_game)(const struct retro_game_info *);
static void (*core_unload_game)(void), (*core_run)(void);
static pthread_mutex_t options_lock = PTHREAD_MUTEX_INITIALIZER;
static struct ChaDip definitions[CHA_DIP_COUNT];
enum { SERVICE_HOLD_FRAMES=145, SERVICE_WAIT_RELEASE=146 };
static unsigned dip_count, service_frames;
static bool can_service, options_changed, active;
static bool start_blocked, filter_start, solo_start, inject_start;
static bool input_sampled, frame_running;
static unsigned injected_frames;
static char rom_name[128], save_path[384];
static unsigned autofire_mask[2], autofire_blocked[2];
static unsigned autofire_latched[2], autofire_pressed[2], autofire_generated[2];
static unsigned char autofire_phase[2][16];
static unsigned autofire_config[2], autofire_previous[2];
static unsigned autofire_saved[2], autofire_panel[2];
static bool autofire_shortcuts_enabled, native_panel_input;
static unsigned remap_config[2], remap_inputs[2], remap_output[2];
static unsigned pending_panel_masks[2], pending_panel_toggles[2];
enum {
    PANEL_MASK_UNSET=1u<<CHA_PANEL_ACTIONS,
    REMAP_IDENTITY=(1u<<3)|(2u<<6)|(3u<<9)|(4u<<12)|(5u<<15)
};
static struct {
    uint32_t down_since;
    unsigned previous_actions, swallowed;
    bool armed, down, start_chord, shortcut_blocked;
    unsigned credit;
} coin_state[2];
enum { AUTOFIRE_COIN_HOLD_MS=667, COIN_PULSE_FRAMES=3, SPEED_SHIFT=16, TOGGLE_SHIFT=20 };
enum { AUTOFIRE_DEFAULT_SPEED=5 };
#define AUTOFIRE_ACTIONS ((1u<<RETRO_DEVICE_ID_JOYPAD_A) | (1u<<RETRO_DEVICE_ID_JOYPAD_B) | \
    (1u<<RETRO_DEVICE_ID_JOYPAD_X) | (1u<<RETRO_DEVICE_ID_JOYPAD_Y) | \
    (1u<<RETRO_DEVICE_ID_JOYPAD_L) | (1u<<RETRO_DEVICE_ID_JOYPAD_R))

static void set_autofire(const struct ChaAutofire *settings)
{
    for (unsigned port=0;port<2;++port) {
        unsigned speed=settings->speeds[port];
        if (speed<1 || speed>9) speed=AUTOFIRE_DEFAULT_SPEED;
        unsigned toggles=settings->toggles[port]&AUTOFIRE_ACTIONS;
        unsigned value=(settings->masks[port]&AUTOFIRE_ACTIONS&~toggles) |
            (speed<<SPEED_SHIFT) | (toggles<<TOGGLE_SHIFT);
        __atomic_store_n(&autofire_config[port],value,__ATOMIC_RELAXED);
    }
}

static unsigned remap_target(unsigned mapping,unsigned source)
{
    return (mapping>>(source*3))&7u;
}

static unsigned valid_remap(unsigned mapping)
{
    if (mapping>>(3*CHA_PANEL_ACTIONS)) return REMAP_IDENTITY;
    for (unsigned i=0;i<CHA_PANEL_ACTIONS;++i)
        if (remap_target(mapping,i)>=CHA_PANEL_ACTIONS) return REMAP_IDENTITY;
    return mapping;
}

static void remember_autofire(void)
{
    for (unsigned port=0;port<2;++port)
        __atomic_store_n(&autofire_saved[port],__atomic_load_n(&autofire_config[port],__ATOMIC_RELAXED),__ATOMIC_RELAXED);
}

void cha_reset_autofire(struct ChaAutofire *settings)
{
    *settings=(struct ChaAutofire){.speeds={AUTOFIRE_DEFAULT_SPEED,AUTOFIRE_DEFAULT_SPEED}};
}

static void load_autofire(void)
{
    struct ChaAutofire settings;
    cha_reset_autofire(&settings);
    unsigned maps[2]={REMAP_IDENTITY,REMAP_IDENTITY};
    pending_panel_masks[0]=pending_panel_masks[1]=PANEL_MASK_UNSET;
    pending_panel_toggles[0]=pending_panel_toggles[1]=PANEL_MASK_UNSET;
    char path[sizeof(CHA_SERVICE_DIR)+sizeof(rom_name)+20];
    if (rom_name[0]) {
        snprintf(path,sizeof(path),CHA_SERVICE_DIR "/game-autofire/%s",rom_name);
        FILE *file=fopen(path,"r");
        if (file) {
            if (old_fscanf(file,"%u %u %u %u",&settings.masks[0],&settings.masks[1],
                           &settings.speeds[0],&settings.speeds[1])!=4)
                cha_reset_autofire(&settings);
            else {
                unsigned p1,p2,m1,m2;
                if (old_fscanf(file," panel %u %u %u %u",&p1,&p2,&m1,&m2)==4) {
                    maps[0]=valid_remap(m1);
                    maps[1]=valid_remap(m2);
                    if (p1<PANEL_MASK_UNSET) pending_panel_masks[0]=p1;
                    if (p2<PANEL_MASK_UNSET) pending_panel_masks[1]=p2;
                    unsigned t1,t2;
                    if (old_fscanf(file," toggle %u %u %u %u",&t1,&t2,
                                   &settings.toggles[0],&settings.toggles[1])==4) {
                        if (t1<PANEL_MASK_UNSET) pending_panel_toggles[0]=t1;
                        if (t2<PANEL_MASK_UNSET) pending_panel_toggles[1]=t2;
                    } else settings.toggles[0]=settings.toggles[1]=0;
                }
            }
            fclose(file);
        }
    }
    set_autofire(&settings);
    remember_autofire();
    for (unsigned port=0;port<2;++port) {
        __atomic_store_n(&remap_config[port],maps[port],__ATOMIC_RELAXED);
        __atomic_store_n(&autofire_panel[port],0,__ATOMIC_RELAXED);
        remap_inputs[port]=remap_output[port]=0;
    }
    autofire_shortcuts_enabled=rom_name[0] && cha_service_access();
    memset(coin_state,0,sizeof(coin_state));
    memset(autofire_previous,0,sizeof(autofire_previous));
    memset(autofire_mask,0,sizeof(autofire_mask));
    memset(autofire_blocked,0,sizeof(autofire_blocked));
    memset(autofire_latched,0,sizeof(autofire_latched));
    memset(autofire_pressed,0,sizeof(autofire_pressed));
    memset(autofire_generated,0,sizeof(autofire_generated));
    memset(autofire_phase,0,sizeof(autofire_phase));
}

bool cha_autofire_unsaved(void)
{
    for (unsigned port=0;port<2;++port)
        if (__atomic_load_n(&autofire_saved[port],__ATOMIC_RELAXED)!=
            __atomic_load_n(&autofire_config[port],__ATOMIC_RELAXED))
            return true;
    return false;
}

struct ChaButtonBinding { unsigned physical,retro,axis; int direction; };

static int panel_action_id(const volatile struct ChaButtonBinding *bindings,unsigned physical)
{
    /* UI and saved settings use A, B, C, X, Y, Z. The CHA reports the top
       row first, so translate the label index before looking up its binding. */
    static const unsigned native_buttons[CHA_PANEL_ACTIONS]={3,4,5,0,1,2};
    if (physical>=CHA_PANEL_ACTIONS) return -1;
    for (unsigned i=0;i<16;++i) {
        if (bindings[i].axis || bindings[i].physical!=native_buttons[physical]) continue;
        unsigned id=bindings[i].retro;
        if (id<16 && (AUTOFIRE_ACTIONS&(1u<<id))) return (int)id;
    }
    return -1;
}

int cha_autofire_action_id(unsigned player,unsigned physical)
{
    /* Capcom 1.71 passes 0x4b154 as its input callback. Its poll callback
       reads these two tables after applying the selected game's profile. */
    if (player>=2 || !native_panel_input) return -1;
    const volatile struct ChaButtonBinding *bindings=
        (const volatile struct ChaButtonBinding *)(uintptr_t)(0x79028u+0x100u*player);
    return panel_action_id(bindings,physical);
}

const char *cha_panel_action_label(unsigned physical)
{
    static const char *const labels[]={"A","B","C","X","Y","Z"};
    return labels[physical];
}

unsigned cha_autofire_panel(unsigned player)
{
    return __atomic_load_n(&autofire_panel[player],__ATOMIC_RELAXED);
}

void cha_copy_autofire(struct ChaAutofire *settings)
{
    for (unsigned port=0;port<2;++port) {
        unsigned value=__atomic_load_n(&autofire_config[port],__ATOMIC_RELAXED);
        settings->masks[port]=value&AUTOFIRE_ACTIONS;
        settings->toggles[port]=(value>>TOGGLE_SHIFT)&AUTOFIRE_ACTIONS;
        settings->speeds[port]=(value>>SPEED_SHIFT)&15u;
        if (!settings->speeds[port]) settings->speeds[port]=AUTOFIRE_DEFAULT_SPEED;
    }
}

void cha_copy_button_remap(struct ChaButtonRemap *remap)
{
    for (unsigned port=0;port<2;++port) {
        unsigned packed=__atomic_load_n(&remap_config[port],__ATOMIC_RELAXED);
        for (unsigned i=0;i<CHA_PANEL_ACTIONS;++i)
            remap->targets[port][i]=remap_target(packed,i);
    }
}

void cha_reset_button_remap(struct ChaButtonRemap *remap)
{
    for (unsigned port=0;port<2;++port)
        for (unsigned i=0;i<CHA_PANEL_ACTIONS;++i) remap->targets[port][i]=i;
}

bool cha_save_game_inputs(const struct ChaAutofire *settings,const struct ChaButtonRemap *remap)
{
    lock(&options_lock);
    bool ok=false;
    if (!active || !rom_name[0] || !cha_service_access()) goto done;
    unsigned maps[2]={0}, panel_masks[2]={0}, panel_toggles[2]={0};
    for (unsigned port=0;port<2;++port) {
        for (unsigned i=0;i<CHA_PANEL_ACTIONS;++i) {
            unsigned target=remap->targets[port][i];
            if (target>=CHA_PANEL_ACTIONS) goto done;
            maps[port]|=target<<(i*3);
            int id=cha_autofire_action_id(port,i);
            if (id<0) continue;
            if (settings->masks[port]&(1u<<id)) panel_masks[port]|=1u<<i;
            if (settings->toggles[port]&(1u<<id)) panel_toggles[port]|=1u<<i;
        }
        if (!native_panel_input) panel_masks[port]=panel_toggles[port]=PANEL_MASK_UNSET;
    }
    if (mkdir(CHA_SERVICE_DIR "/game-autofire",0700) && errno!=EEXIST) goto done;
    char path[sizeof(CHA_SERVICE_DIR)+sizeof(rom_name)+20];
    char temporary[sizeof(path)+8];
    snprintf(path,sizeof(path),CHA_SERVICE_DIR "/game-autofire/%s",rom_name);
    snprintf(temporary,sizeof(temporary),"%s.XXXXXX",path);
    int fd=mkstemp(temporary);
    if (fd<0) goto done;
    FILE *file=fdopen(fd,"w");
    if (!file) { close(fd); unlink(temporary); goto done; }
    ok=fprintf(file,"%u %u %u %u\n",settings->masks[0],settings->masks[1],
               settings->speeds[0],settings->speeds[1])>0;
    if (ok) ok=fprintf(file,"panel %u %u %u %u\n",panel_masks[0],panel_masks[1],maps[0],maps[1])>0;
    if (ok) ok=fprintf(file,"toggle %u %u %u %u\n",panel_toggles[0],panel_toggles[1],
                      settings->toggles[0],settings->toggles[1])>0;
    if (fflush(file) || fsync(fd)) ok=false;
    if (fclose(file)) ok=false;
    if (ok && rename(temporary,path)) ok=false;
    if (!ok) unlink(temporary);
    else {
        set_autofire(settings);
        remember_autofire();
        for (unsigned port=0;port<2;++port)
            __atomic_store_n(&remap_config[port],maps[port],__ATOMIC_RELAXED);
    }
done:
    unlock(&options_lock);
    return ok;
}

static void publish_autofire_panel(unsigned port,bool ready)
{
    unsigned panel=0;
    if (ready) {
        unsigned config=__atomic_load_n(&autofire_config[port],__ATOMIC_RELAXED);
        unsigned enabled=(config&AUTOFIRE_ACTIONS)|(autofire_latched[port]&(config>>TOGGLE_SHIFT));
        panel=CHA_AUTOFIRE_PANEL_VISIBLE;
        for (unsigned physical=0;physical<CHA_PANEL_ACTIONS;++physical) {
            int id=cha_autofire_action_id(port,physical);
            if (id>=0 && (enabled&(1u<<id))) panel|=1u<<physical;
        }
    }
    __atomic_store_n(&autofire_panel[port],panel,__ATOMIC_RELAXED);
}

static void step_coin_shortcuts(uint32_t now)
{
    if (!frontend_input || !autofire_shortcuts_enabled) return;
    bool coins[2], start=false;
    for (unsigned port=0;port<2;++port) {
        coins[port]=frontend_input(port,RETRO_DEVICE_JOYPAD,0,RETRO_DEVICE_ID_JOYPAD_SELECT)!=0;
        if (frontend_input(port,RETRO_DEVICE_JOYPAD,0,RETRO_DEVICE_ID_JOYPAD_START)) start=true;
    }
    for (unsigned port=0;port<2;++port) {
        if (coin_state[port].credit) --coin_state[port].credit;
        if (!coin_state[port].armed) {
            coin_state[port].armed=!coins[port];
            continue;
        }
        if (!coins[port] && !coin_state[port].down && !coin_state[port].swallowed) continue;
        bool ready=false;
        unsigned actions=0;
        for (unsigned button=0;button<16;++button)
            if ((AUTOFIRE_ACTIONS&(1u<<button)) && frontend_input(port,RETRO_DEVICE_JOYPAD,0,button))
                actions|=1u<<button;
        coin_state[port].swallowed&=actions;
        if (coins[port]) {
            if (!coin_state[port].down) {
                coin_state[port].credit=0;
                coin_state[port].down_since=now;
                coin_state[port].start_chord=false;
                coin_state[port].shortcut_blocked=false;
                coin_state[port].previous_actions=actions;
            }
            coin_state[port].start_chord|=start;
            coin_state[port].shortcut_blocked|=start || coins[1-port];
            ready=!coin_state[port].shortcut_blocked && now-coin_state[port].down_since>=AUTOFIRE_COIN_HOLD_MS;
            if (ready) {
                unsigned pressed=actions&~coin_state[port].previous_actions;
                coin_state[port].swallowed|=pressed;
                if (pressed) {
                    unsigned config=__atomic_load_n(&autofire_config[port],__ATOMIC_RELAXED);
                    unsigned toggles=pressed&(config>>TOGGLE_SHIFT);
                    __atomic_fetch_xor(&autofire_config[port],pressed&~toggles,__ATOMIC_RELAXED);
                    autofire_latched[port]^=toggles;
                }
            }
            coin_state[port].previous_actions=actions;
        } else if (coin_state[port].down && !start && !coin_state[port].start_chord &&
                   now-coin_state[port].down_since<AUTOFIRE_COIN_HOLD_MS) {
            coin_state[port].credit=COIN_PULSE_FRAMES;
        }
        coin_state[port].down=coins[port];
        publish_autofire_panel(port,ready);
    }
}

static void step_autofire(void)
{
    if (!frontend_input) return;
    for (unsigned port=0;port<2;++port) {
        unsigned config=__atomic_load_n(&autofire_config[port],__ATOMIC_RELAXED);
        unsigned toggles=(config>>TOGGLE_SHIFT)&AUTOFIRE_ACTIONS;
        unsigned new_toggles=toggles&~(autofire_previous[port]>>TOGGLE_SHIFT);
        if (config!=autofire_previous[port]) {
            memset(autofire_phase[port],0,sizeof(autofire_phase[port]));
            autofire_previous[port]=config;
        }
        autofire_mask[port]=(config&AUTOFIRE_ACTIONS)|toggles;
        autofire_blocked[port]=autofire_generated[port]=0;
        autofire_latched[port]&=toggles;
        autofire_pressed[port]&=toggles;
        if (!autofire_mask[port]) continue;
        unsigned period=20-2*((config>>SPEED_SHIFT)&15u);
        for (unsigned button=0;button<16;++button) {
            unsigned bit=1u<<button;
            if (!(autofire_mask[port]&bit)) continue;
            unsigned char *phase=&autofire_phase[port][button];
            bool held=frontend_input(port,RETRO_DEVICE_JOYPAD,0,button)!=0;
            if (toggles&bit) {
                if (held && !((autofire_pressed[port]|new_toggles|coin_state[port].swallowed)&bit))
                    autofire_latched[port]^=bit;
                if (held) autofire_pressed[port]|=bit;
                else autofire_pressed[port]&=~bit;
                autofire_blocked[port]|=bit;
                held=(autofire_latched[port]&bit)!=0;
                if (held && *phase<period/2) autofire_generated[port]|=bit;
            }
            if (held) {
                if (*phase>=period/2) autofire_blocked[port]|=bit;
                *phase=(*phase+1)%period;
            } else {
                *phase=0;
            }
        }
    }
}

static void restore_panel_autofire(void)
{
    if (!native_panel_input) return;
    for (unsigned port=0;port<2;++port) {
        unsigned pending=pending_panel_masks[port];
        if (pending==PANEL_MASK_UNSET) continue;
        unsigned logical=0, toggles=0, available=0;
        for (unsigned i=0;i<CHA_PANEL_ACTIONS;++i) {
            int id=cha_autofire_action_id(port,i);
            if (id<0) continue;
            available|=1u<<i;
            if (pending&(1u<<i)) logical|=1u<<id;
            if (pending_panel_toggles[port]!=PANEL_MASK_UNSET && (pending_panel_toggles[port]&(1u<<i)))
                toggles|=1u<<id;
        }
        if (available!=PANEL_MASK_UNSET-1) continue;
        unsigned config=__atomic_load_n(&autofire_config[port],__ATOMIC_RELAXED);
        config=(config&~(AUTOFIRE_ACTIONS|(AUTOFIRE_ACTIONS<<TOGGLE_SHIFT))) |
            (logical&~toggles) | (toggles<<TOGGLE_SHIFT);
        __atomic_store_n(&autofire_config[port],config,__ATOMIC_RELAXED);
        __atomic_store_n(&autofire_saved[port],config,__ATOMIC_RELAXED);
        pending_panel_masks[port]=PANEL_MASK_UNSET;
        pending_panel_toggles[port]=PANEL_MASK_UNSET;
    }
}

static unsigned apply_button_remap(const int ids[CHA_PANEL_ACTIONS],unsigned mapping,
                                   unsigned active_inputs,unsigned *handled)
{
    unsigned output=0;
    *handled=0;
    for (unsigned source=0;source<CHA_PANEL_ACTIONS;++source) {
        int src=ids[source], dest=ids[remap_target(mapping,source)];
        if (src<0) continue;
        if (dest<0) dest=src;
        *handled|=1u<<src;
        if (active_inputs&(1u<<src)) output|=1u<<dest;
    }
    return output;
}

static void remap_player_actions(unsigned port,unsigned mapping,const int ids[CHA_PANEL_ACTIONS])
{
    unsigned pressed=0;
    for (unsigned i=0;i<CHA_PANEL_ACTIONS;++i)
        if (ids[i]>=0 && frontend_input(port,RETRO_DEVICE_JOYPAD,0,(unsigned)ids[i]))
            pressed|=1u<<ids[i];
    /* Apply rapid-fire and shortcut suppression to each source before
       merging several physical buttons into the same game input. */
    pressed=((pressed&~autofire_blocked[port])|autofire_generated[port])&~coin_state[port].swallowed;
    remap_output[port]=apply_button_remap(ids,mapping,pressed,&remap_inputs[port]);
}

static void step_button_remap(void)
{
    for (unsigned port=0;port<2;++port) {
        unsigned mapping=__atomic_load_n(&remap_config[port],__ATOMIC_RELAXED);
        remap_inputs[port]=remap_output[port]=0;
        if (!native_panel_input || mapping==REMAP_IDENTITY) continue;
        int ids[CHA_PANEL_ACTIONS];
        for (unsigned i=0;i<CHA_PANEL_ACTIONS;++i) ids[i]=cha_autofire_action_id(port,i);
        remap_player_actions(port,mapping,ids);
    }
}

/* Keep option strings valid across a frontend query until the next content load. */
static const char *const diagnostic_keys[] = {
    "fba-diagnostic-input", "fbneo-diagnostic-input", "fbalpha2012_cps3_diagnostic_input"
};

bool cha_service_access(void)
{
    return access(CHA_SERVICE_DIR "/service-menu-off",F_OK) != 0;
}

static bool diagnostic(const char *key)
{
    for (unsigned i=0;i<sizeof(diagnostic_keys)/sizeof(diagnostic_keys[0]);++i)
        if (!strcmp(key,diagnostic_keys[i])) return true;
    return false;
}

static const char *dip_core(const char *key)
{
    if (!strncmp(key,"fba-dipswitch-",sizeof("fba-dipswitch-")-1)) return "fba";
    if (!strncmp(key,"fbneo-dipswitch-",16)) return "fbneo";
    if (!strncmp(key,"fbalpha2012_cps3_dipswitch_",sizeof("fbalpha2012_cps3_dipswitch_")-1)) return "cps3";
    return NULL;
}

static void copy_text(char *out, size_t capacity, const char *value, size_t length)
{
    if (length >= capacity) length = capacity-1;
    memcpy(out,value,length);
    out[length]=0;
}

static bool valid_rom(const char *name)
{
    return name && *name && strlen(name)<sizeof(rom_name) &&
           strspn(name,"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")==strlen(name) &&
           strcmp(name,".") && strcmp(name,"..");
}

static void load_saved_dips(void)
{
    if (!save_path[0])
        return;
    FILE *file=fopen(save_path,"r");
    if (!file)
        return;
    char line[CHA_DIP_TEXT*3+8];
    while (fgets(line,sizeof(line),file)) {
        char *sep=strchr(line,'\t');
        if (!sep) continue;
        *sep++=0;
        sep[strcspn(sep,"\r\n")]=0;
        for (unsigned i=0;i<dip_count;++i) {
            struct ChaDip *dip=&definitions[i];
            if (strcmp(line,dip->key)) continue;
            for (unsigned j=0;j<dip->count;++j)
                if (!strcmp(sep,dip->choices[j])) { dip->selected=j; dip->overridden=true; }
        }
    }
    fclose(file);
}

static struct ChaDip *begin_dip(const char *key,const char *title,size_t width)
{
    if (!dip_core(key) || dip_count==CHA_DIP_COUNT || strlen(key)>=sizeof(definitions[0].key))
        return NULL;
    struct ChaDip *dip=&definitions[dip_count];
    *dip=(struct ChaDip){0};
    strcpy(dip->key,key);
    copy_text(dip->title,sizeof(dip->title),title,width);
    return dip;
}

static void finish_dips(void)
{
    if (dip_count && valid_rom(rom_name)) {
        const char *family=dip_core(definitions[0].key);
        snprintf(save_path,sizeof(save_path),CHA_SERVICE_DIR "/game-dips/%s-%s.tsv",family,rom_name);
        load_saved_dips();
    }
    unlock(&options_lock);
}

static void read_legacy_dips(const struct retro_variable *entry)
{
    lock(&options_lock);
    dip_count=0;
    save_path[0]=0;
    for (; entry->key; ++entry) {
        if (!entry->value) continue;
        const char *semicolon=strchr(entry->value,';');
        if (!semicolon) continue;
        struct ChaDip *dip=begin_dip(entry->key,entry->value,semicolon-entry->value);
        if (!dip) continue;
        const char *p=semicolon+1;
        while (*p==' ') ++p;
        while (*p && dip->count<CHA_DIP_CHOICES) {
            size_t width=strcspn(p,"|");
            if (!width || width>=CHA_DIP_TEXT || strcspn(p,"\t\r\n")<width)
                break;
            copy_text(dip->choices[dip->count++],CHA_DIP_TEXT,p,width);
            p+=width;
            if (*p=='|') ++p;
        }
        if (dip->count>=2 && !*p) ++dip_count;
    }
    finish_dips();
}

static void read_core_dips(const struct retro_core_option_definition *entry)
{
    if (!entry) return;
    lock(&options_lock);
    dip_count=0;
    save_path[0]=0;
    for (; entry->key; ++entry) {
        const char *title=entry->desc ? entry->desc : entry->key;
        struct ChaDip *dip=begin_dip(entry->key,title,strlen(title));
        if (!dip) continue;
        unsigned j=0;
        for (; j<CHA_DIP_CHOICES && entry->values[j].value; ++j) {
            const char *value=entry->values[j].value;
            size_t width=strlen(value);
            if (!width || width>=CHA_DIP_TEXT || strcspn(value,"\t\r\n")!=width)
                break;
            if (entry->default_value && !strcmp(value,entry->default_value))
                dip->selected=dip->default_choice=j;
            strcpy(dip->choices[dip->count++],value);
        }
        if (dip->count>=2 && !entry->values[j].value) ++dip_count;
    }
    finish_dips();
}
static bool service_environment(unsigned command, void *data)
{
    if (command==RETRO_ENVIRONMENT_SET_VARIABLES && data) {
        read_legacy_dips(data);
    } else if (command==RETRO_ENVIRONMENT_SET_CORE_OPTIONS && data) {
        read_core_dips(data);
    } else if (command==RETRO_ENVIRONMENT_SET_CORE_OPTIONS_INTL && data) {
        const struct retro_core_options_intl *options=data;
        read_core_dips(options->us);
    } else if (command==RETRO_ENVIRONMENT_GET_VARIABLE && data) {
        struct retro_variable *option=data;
        if (option->key && diagnostic(option->key)) {
            lock(&options_lock);
            bool enabled=cha_service_access();
            __atomic_store_n(&can_service,enabled,__ATOMIC_RELAXED);
            option->value=enabled ? "Hold Start" : "None";
            unlock(&options_lock);
            return true;
        }
        if (option->key && dip_core(option->key)) {
            lock(&options_lock);
            for (unsigned i=0;i<dip_count;++i) {
                if (!strcmp(definitions[i].key,option->key) && definitions[i].overridden) {
                    option->value=definitions[i].choices[definitions[i].selected];
                    unlock(&options_lock);
                    return true;
                }
            }
            unlock(&options_lock);
            bool provided=frontend_environment && frontend_environment(command,data);
            if (provided && option->value) {
                lock(&options_lock);
                for (unsigned i=0;i<dip_count;++i) {
                    struct ChaDip *dip=&definitions[i];
                    if (!strcmp(dip->key,option->key) && !dip->overridden)
                        for (unsigned j=0;j<dip->count;++j)
                            if (!strcmp(dip->choices[j],option->value)) dip->selected=dip->default_choice=j;
                }
                unlock(&options_lock);
            }
            return provided;
        }
    } else if (command==RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE && data) {
        lock(&options_lock);
        bool dirty=options_changed;
        options_changed=false;
        unlock(&options_lock);
        if (dirty) {
            *(bool *)data=true;
            return true;
        }
    }
    return frontend_environment ? frontend_environment(command,data) : false;
}

static void set_service_environment(retro_environment_t environment)
{
    frontend_environment=environment;
    core_set_environment(service_environment);
}

static bool load_content(const struct retro_game_info *info)
{
    lock(&options_lock);
    active=false;
    __atomic_store_n(&can_service,false,__ATOMIC_RELAXED);
    options_changed=false;
    start_blocked=filter_start=solo_start=inject_start=false;
    dip_count=0;
    save_path[0]=0;
    __atomic_store_n(&service_frames,0,__ATOMIC_RELAXED);
    rom_name[0]=0;
    if (info && info->path) {
        const char *name=strrchr(info->path,'/');
        name=name ? name+1 : info->path;
        if (valid_rom(name)) strcpy(rom_name,name);
    }
    load_autofire();
    unlock(&options_lock);
    bool loaded=core_load_game(info);
    lock(&options_lock);
    active=loaded;
    unlock(&options_lock);
    return loaded;
}

static void unload_content(void)
{
    lock(&options_lock);
    active=false;
    for (unsigned port=0;port<2;++port) publish_autofire_panel(port,false);
    __atomic_store_n(&service_frames,0,__ATOMIC_RELAXED);
    unlock(&options_lock);
    core_unload_game();
}

static void sample_game_input(void);

static int16_t input_proxy(unsigned port,unsigned device,unsigned index,unsigned id)
{
    if (frame_running && !input_sampled) sample_game_input();
    if (port<2 && device==RETRO_DEVICE_JOYPAD && !index) {
        if (port==0 && filter_start && id==RETRO_DEVICE_ID_JOYPAD_START)
            return inject_start || solo_start;
        if (autofire_shortcuts_enabled && id==RETRO_DEVICE_ID_JOYPAD_SELECT)
            return coin_state[port].credit!=0;
        if (id==RETRO_DEVICE_ID_JOYPAD_MASK &&
            ((port==0 && filter_start) || autofire_mask[port] || autofire_shortcuts_enabled || remap_inputs[port])) {
            unsigned mask=0;
            for (unsigned button=0;button<16;++button)
                if (input_proxy(port,device,index,button)) mask|=1u<<button;
            return (int16_t)mask;
        }
        if (id<16 && (remap_inputs[port]&(1u<<id))) return (remap_output[port]&(1u<<id))!=0;
        if (id<16 && (coin_state[port].swallowed&(1u<<id))) return 0;
        if (id<16 && (autofire_blocked[port]&(1u<<id))) return (autofire_generated[port]&(1u<<id))!=0;
    }
    return frontend_input ? frontend_input(port,device,index,id) : 0;
}

static void set_input_proxy(retro_input_state_t input)
{
    const char *verified=getenv("CHA_BADGES");
    native_panel_input=(uintptr_t)input==0x4b154 && verified && !strcmp(verified,"1");
    frontend_input=input;
    set_input(input_proxy);
}

static void poll_game_input(void)
{
    if (frontend_poll) frontend_poll();
    if (frame_running && !input_sampled) sample_game_input();
}

static void set_poll_proxy(retro_input_poll_t poll)
{
    frontend_poll=poll;
    set_input_poll(poll_game_input);
}

static bool other_control_held(void)
{
    for (unsigned port=0;port<2;++port)
        for (unsigned id=0;id<16;++id)
            if ((port || id!=RETRO_DEVICE_ID_JOYPAD_START) &&
                frontend_input(port,RETRO_DEVICE_JOYPAD,0,id))
                return true;
    return false;
}

static void sample_game_input(void)
{
    input_sampled=true;
    unsigned frames=__atomic_load_n(&service_frames,__ATOMIC_RELAXED);
    filter_start=__atomic_load_n(&can_service,__ATOMIC_RELAXED);
    if (filter_start && frontend_input) {
        bool start=frontend_input(0,RETRO_DEVICE_JOYPAD,0,RETRO_DEVICE_ID_JOYPAD_START)!=0;
        bool other=(start || frames==SERVICE_WAIT_RELEASE) && other_control_held();
        /* A chord cancels the entire physical hold, even if its other buttons release first. */
        start_blocked=start && (start_blocked || other);
        solo_start=start && !start_blocked;
        if (frames==SERVICE_WAIT_RELEASE && !start && !other) {
            unsigned pending=SERVICE_WAIT_RELEASE;
            if (__atomic_compare_exchange_n(&service_frames,&pending,SERVICE_HOLD_FRAMES,false,
                                            __ATOMIC_RELAXED,__ATOMIC_RELAXED))
                frames=SERVICE_HOLD_FRAMES;
        }
    }
    inject_start=filter_start && frames>0 && frames<=SERVICE_HOLD_FRAMES;
    injected_frames=frames;
    restore_panel_autofire();
    if (autofire_shortcuts_enabled) step_coin_shortcuts(fel_monotonic_ms());
    step_autofire();
    step_button_remap();
}

static void run_content(void)
{
    /* The native frontend populates its button table inside the core's poll
       callback. Process that frame's input only after the table is refreshed. */
    input_sampled=false;
    frame_running=true;
    core_run();
    frame_running=false;
    unsigned frames=injected_frames;
    if (input_sampled && inject_start)
        __atomic_compare_exchange_n(&service_frames,&frames,frames-1,false,__ATOMIC_RELAXED,__ATOMIC_RELAXED);
}

bool cha_service_available(void)
{
    lock(&options_lock);
    bool result=active && __atomic_load_n(&can_service,__ATOMIC_RELAXED) && cha_service_access();
    unlock(&options_lock);
    return result;
}

bool cha_dips_available(void)
{
    lock(&options_lock);
    bool result=active && dip_count && save_path[0] && cha_service_access();
    unlock(&options_lock);
    return result;
}

bool cha_game_options_available(void)
{
    lock(&options_lock);
    bool result=active && rom_name[0] && cha_service_access();
    unlock(&options_lock);
    return result;
}

unsigned cha_copy_dips(struct ChaDip *dips,unsigned capacity)
{
    lock(&options_lock);
    unsigned n=active && save_path[0] ? dip_count : 0;
    if (n>capacity) n=capacity;
    memcpy(dips,definitions,n*sizeof(*dips));
    unlock(&options_lock);
    return n;
}

void cha_reset_dips(struct ChaDip *dips,unsigned count)
{
    for (unsigned i=0;i<count;++i) {
        dips[i].selected=dips[i].default_choice;
        dips[i].overridden=false;
    }
}

bool cha_save_dips(const struct ChaDip *dips,unsigned count)
{
    lock(&options_lock);
    bool ok=false;
    if (!active || !save_path[0] || count!=dip_count) goto done;
    for (unsigned i=0;i<count;++i)
        if (strcmp(dips[i].key,definitions[i].key) || dips[i].selected>=definitions[i].count)
            goto done;

    char temporary[420];
    if (mkdir(CHA_SERVICE_DIR "/game-dips",0700) && errno!=EEXIST) goto done;
    snprintf(temporary,sizeof(temporary),"%s.XXXXXX",save_path);
    int fd=mkstemp(temporary);
    if (fd<0) goto done;
    FILE *file=fdopen(fd,"w");
    if (!file) { close(fd); unlink(temporary); goto done; }
    ok=true;
    for (unsigned i=0;i<count;++i) {
        const struct ChaDip *dip=&definitions[i];
        if (dips[i].overridden &&
            fprintf(file,"%s\t%s\n",dip->key,dip->choices[dips[i].selected])<0)
            ok=false;
    }
    if (fflush(file) || fsync(fd)) ok=false;
    if (fclose(file)) ok=false;
    if (ok && rename(temporary,save_path)) ok=false;
    if (!ok) { unlink(temporary); goto done; }
    for (unsigned i=0;i<count;++i) {
        definitions[i].selected=dips[i].selected;
        definitions[i].overridden=dips[i].overridden;
    }
    options_changed=true;
done:
    unlock(&options_lock);
    return ok;
}

bool cha_request_service(void)
{
    if (!cha_service_available())
        return false;
    __atomic_store_n(&service_frames,SERVICE_WAIT_RELEASE,__ATOMIC_RELAXED);
    return true;
}

void *SDL_LoadFunction(void *handle, const char *name)
{
    static void *(*next)(void *,const char *);
    if (!next) next=dlsym(RTLD_NEXT,"SDL_LoadFunction");
    void *symbol=next ? next(handle,name) : NULL;
    if (!symbol || !name) return symbol;
    if (!strcmp(name,"retro_set_environment")) { core_set_environment=symbol; return set_service_environment; }
    if (!strcmp(name,"retro_set_input_state")) { set_input=symbol; return set_input_proxy; }
    if (!strcmp(name,"retro_set_input_poll")) { set_input_poll=symbol; return set_poll_proxy; }
    if (!strcmp(name,"retro_load_game")) { core_load_game=symbol; return load_content; }
    if (!strcmp(name,"retro_unload_game")) { core_unload_game=symbol; return unload_content; }
    if (!strcmp(name,"retro_run")) { core_run=symbol; return run_content; }
    return symbol;
}
