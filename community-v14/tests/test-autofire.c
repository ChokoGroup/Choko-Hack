#include "../src/frontend/service-input.c"
#include <assert.h>
#include <sys/mman.h>

static unsigned held[2];
static unsigned next_held, sampled_buttons;
static retro_input_poll_t backend_poll;
static retro_input_state_t backend_input;

static int16_t raw_input(unsigned port,unsigned device,unsigned index,unsigned id)
{
    if (port>=2 || device!=RETRO_DEVICE_JOYPAD || index) return 0;
    if (id==RETRO_DEVICE_ID_JOYPAD_MASK) return (int16_t)held[port];
    return id<16 && (held[port]&(1u<<id));
}

static void tick(uint32_t now,unsigned p1,unsigned p2)
{
    held[0]=p1;
    held[1]=p2;
    step_coin_shortcuts(now);
    step_autofire();
}

static bool save_autofire(const struct ChaAutofire *settings)
{
    struct ChaButtonRemap remap;
    cha_copy_button_remap(&remap);
    return cha_save_game_inputs(settings,&remap);
}

static void refresh_buttons(void) { held[0]=next_held; }
static void capture_poll(retro_input_poll_t poll) { backend_poll=poll; }
static void capture_input(retro_input_state_t input) { backend_input=input; }
static void poll_then_read(void)
{
    backend_poll();
    backend_poll();  /* A second poll during the same frame must not consume credit. */
    sampled_buttons=(uint16_t)backend_input(0,RETRO_DEVICE_JOYPAD,0,RETRO_DEVICE_ID_JOYPAD_MASK);
}

int main(void)
{
    /* Capcom's active input table captured while running Cadillacs and Dinosaurs. */
    const struct ChaButtonBinding dino[16]={
        {3,0,0,0},{5,1,0,0},{6,3,0,0},{7,2,0,0},
        {8,4,2,-1},{9,5,2,1},{10,6,1,-1},{11,7,1,1},
        {4,8,0,0},{1,9,0,0},{2,10,0,0},{0,11,0,0},
        {12,12,0,0},{13,13,0,0},{14,14,0,0},{15,15,0,0}
    };
    /* The native table's raw 3/4/5 are bottom A/B/C; 0/1/2 are top X/Y/Z. */
    const int dino_ids[]={0,8,1,11,9,10};
    for (unsigned i=0;i<6;++i) assert(panel_action_id(dino,i)==dino_ids[i]);
    assert(!strcmp(cha_panel_action_label(0),"A"));
    assert(!strcmp(cha_panel_action_label(3),"X"));
    assert(panel_action_id(dino,6)<0 && panel_action_id(dino,7)<0);
    struct ChaButtonBinding reordered[16];
    memcpy(reordered,dino,sizeof(reordered));
    reordered[0].physical=0;
    reordered[11].physical=3;
    assert(panel_action_id(reordered,0)==11 && panel_action_id(reordered,3)==0);
    puts("PASS bottom A/B/C and top X/Y/Z follow the active Capcom profile");
    const unsigned a=RETRO_DEVICE_ID_JOYPAD_A, b=RETRO_DEVICE_ID_JOYPAD_B;
    const unsigned start=RETRO_DEVICE_ID_JOYPAD_START;
    struct ChaAutofire settings={.masks={(1u<<b)|(1u<<start),1u<<a},.speeds={1,9}};
    frontend_input=raw_input;
    strcpy(rom_name,"dino.zip");
    load_autofire();
    struct ChaAutofire saved;
    cha_copy_autofire(&saved);
    assert(!saved.masks[0] && !saved.masks[1]);
    assert(!save_autofire(&settings));
    active=true;
    assert(save_autofire(&settings));
    load_autofire();
    cha_copy_autofire(&saved);
    assert(saved.masks[0]==(1u<<b) && saved.masks[1]==(1u<<a));
    assert(saved.speeds[0]==1 && saved.speeds[1]==9);
    held[0]=(1u<<a)|(1u<<b)|(1u<<start);
    held[1]=1u<<a;
    for (unsigned frame=0;frame<36;++frame) {
        step_autofire();
        assert(input_proxy(0,RETRO_DEVICE_JOYPAD,0,b)==(frame%18<9));
        assert(input_proxy(1,RETRO_DEVICE_JOYPAD,0,a)==(frame%2==0));
        assert(input_proxy(0,RETRO_DEVICE_JOYPAD,0,a));
        assert(input_proxy(0,RETRO_DEVICE_JOYPAD,0,start));
        unsigned mask=(unsigned)(uint16_t)input_proxy(0,RETRO_DEVICE_JOYPAD,0,RETRO_DEVICE_ID_JOYPAD_MASK);
        assert(!!(mask&(1u<<b))==(frame%18<9));
    }
    held[0]&=~(1u<<b);
    step_autofire();
    held[0]|=1u<<b;
    step_autofire();
    assert(input_proxy(0,RETRO_DEVICE_JOYPAD,0,b));
    strcpy(rom_name,"vsav.zip");
    load_autofire();
    cha_copy_autofire(&saved);
    assert(!saved.masks[0] && !saved.masks[1]);
    const unsigned coin=RETRO_DEVICE_ID_JOYPAD_SELECT;
    const unsigned credit=1u<<coin, shot=1u<<b, restart=1u<<start;
    tick(0,credit,0);
    tick(20,0,0);
    assert(!input_proxy(0,RETRO_DEVICE_JOYPAD,0,coin));
    tick(30,credit,0);
    assert(!input_proxy(0,RETRO_DEVICE_JOYPAD,0,coin));
    tick(85,0,0);
    assert(input_proxy(0,RETRO_DEVICE_JOYPAD,0,coin));
    assert((uint16_t)input_proxy(0,RETRO_DEVICE_JOYPAD,0,RETRO_DEVICE_ID_JOYPAD_MASK)&credit);
    tick(101,0,0);
    assert(input_proxy(0,RETRO_DEVICE_JOYPAD,0,coin));
    tick(117,0,0);
    assert(input_proxy(0,RETRO_DEVICE_JOYPAD,0,coin));
    tick(133,0,0);
    assert(!input_proxy(0,RETRO_DEVICE_JOYPAD,0,coin));

    tick(200,credit,0);
    tick(866,credit|shot,0);
    assert(input_proxy(0,RETRO_DEVICE_JOYPAD,0,b));
    assert(!cha_autofire_panel(0));
    tick(867,credit|shot,0);
    assert(cha_autofire_panel(0)==CHA_AUTOFIRE_PANEL_VISIBLE);
    cha_copy_autofire(&saved);
    assert(!saved.masks[0]);
    tick(877,credit,0);
    tick(887,credit|shot,0);
    assert(!input_proxy(0,RETRO_DEVICE_JOYPAD,0,b));
    assert(!input_proxy(0,RETRO_DEVICE_JOYPAD,0,coin));
    tick(1300,shot,0);
    assert(!cha_autofire_panel(0));
    assert(!input_proxy(0,RETRO_DEVICE_JOYPAD,0,b));
    assert(!input_proxy(0,RETRO_DEVICE_JOYPAD,0,coin));
    tick(1310,0,0);
    tick(1320,shot,0);
    assert(input_proxy(0,RETRO_DEVICE_JOYPAD,0,b));
    assert(cha_autofire_unsaved());
    tick(1400,credit,0);
    tick(2066,0,0);
    assert(input_proxy(0,RETRO_DEVICE_JOYPAD,0,coin));
    tick(2100,credit,0);
    tick(2767,0,0);
    assert(!input_proxy(0,RETRO_DEVICE_JOYPAD,0,coin));

    tick(3100,credit|restart,0);
    tick(4200,credit,0);
    tick(4210,credit|shot,0);
    assert(!cha_autofire_panel(0));
    tick(4220,0,0);
    assert(!input_proxy(0,RETRO_DEVICE_JOYPAD,0,coin));

    tick(4300,0,credit);
    tick(4967,0,credit|shot);
    assert(!cha_autofire_panel(0) && (cha_autofire_panel(1)&CHA_AUTOFIRE_PANEL_VISIBLE));
    assert(!input_proxy(1,RETRO_DEVICE_JOYPAD,0,b));
    tick(5310,0,credit);
    tick(5320,0,credit|shot);
    tick(5330,0,0);
    assert(!cha_autofire_panel(1));
    assert(!input_proxy(1,RETRO_DEVICE_JOYPAD,0,coin));
    cha_copy_autofire(&saved);
    assert(saved.masks[0]==shot && !saved.masks[1]);
    assert(save_autofire(&saved));
    assert(!cha_autofire_unsaved());
    puts("PASS per-game, per-player autofire, speed 1 and 9, bitmask, and six-action-button filter");
    puts("PASS delayed coin tap, protected hold, press edge, chord precedence, indicator timing, and persistence");

    load_autofire();
    set_input_poll=capture_poll;
    set_input=capture_input;
    core_run=poll_then_read;
    set_input_proxy(raw_input);
    set_poll_proxy(refresh_buttons);
    can_service=true;
    held[0]=held[1]=0;
    next_held=0;
    run_content();
    next_held=credit;
    run_content();
    assert(!(sampled_buttons&credit));
    next_held=0;
    for (unsigned i=0;i<COIN_PULSE_FRAMES;++i) {
        run_content();
        assert(sampled_buttons&credit);
    }
    run_content();
    assert(!(sampled_buttons&credit));
    next_held=restart;
    run_content();
    assert(sampled_buttons&restart);
    next_held=0;
    run_content();
    assert(!(sampled_buttons&restart));
    next_held=restart|credit;
    run_content();
    assert(!(sampled_buttons&(restart|credit)));
    next_held=restart;
    run_content();
    assert(!(sampled_buttons&restart));
    next_held=0;
    run_content();
    assert(cha_request_service());
    run_content();
    assert((sampled_buttons&restart) && service_frames==SERVICE_HOLD_FRAMES-1);
    service_frames=0;
    can_service=false;
    puts("PASS Coin, Start and service injection use fresh polled input in the same core frame");

    /* Exercise the two active native mapping tables at the frontend offsets. */
    void *native_tables=mmap((void *)0x79000,4096,PROT_READ|PROT_WRITE,
                             MAP_PRIVATE|MAP_ANONYMOUS|MAP_FIXED_NOREPLACE,-1,0);
    assert(native_tables==(void *)0x79000);
    memcpy((char *)native_tables+0x28,dino,sizeof(dino));
    memcpy((char *)native_tables+0x128,dino,sizeof(dino));
    native_panel_input=true;
    strcpy(rom_name,"remap-test.zip");
    load_autofire();
    struct ChaButtonRemap remap;
    cha_copy_button_remap(&remap);
    unsigned rapid_mask=0;
    for (unsigned i=0;i<3;++i) {
        remap.targets[0][i+3]=i;
        rapid_mask|=1u<<dino_ids[i+3];
    }
    remap.targets[1][5]=4;
    settings=(struct ChaAutofire){.masks={rapid_mask,0},.speeds={9,5}};
    assert(cha_save_game_inputs(&settings,&remap));
    load_autofire();
    restore_panel_autofire();
    cha_copy_button_remap(&remap);
    assert(remap.targets[0][3]==0 && remap.targets[0][4]==1 && remap.targets[0][5]==2);
    assert(remap.targets[1][5]==4);
    const unsigned top_row=7u<<3, visible=CHA_AUTOFIRE_PANEL_VISIBLE;
    const unsigned bottom_left=1u<<dino_ids[0], bottom_middle=1u<<dino_ids[1];
    tick(0,0,0);
    tick(10,credit,0);
    tick(676,credit,0);
    assert(!cha_autofire_panel(0));
    tick(677,credit,0);
    assert(cha_autofire_panel(0)==(visible|top_row));
    tick(690,credit|bottom_left|bottom_middle,0);
    assert(cha_autofire_panel(0)==(visible|top_row|3u));
    tick(706,credit,0);
    tick(722,credit|bottom_left,0);
    assert(cha_autofire_panel(0)==(visible|top_row|2u));
    tick(738,0,0);
    assert(!cha_autofire_panel(0));
    load_autofire();
    restore_panel_autofire();
    held[0]=rapid_mask;
    held[1]=1u<<dino_ids[5];
    unsigned normal_mask=(1u<<dino_ids[0])|(1u<<dino_ids[1])|(1u<<dino_ids[2]);
    for (unsigned frame=0;frame<6;++frame) {
        step_autofire();
        step_button_remap();
        unsigned out=(uint16_t)input_proxy(0,RETRO_DEVICE_JOYPAD,0,RETRO_DEVICE_ID_JOYPAD_MASK);
        assert((out & (normal_mask|rapid_mask))==(frame%2 ? 0 : normal_mask));
        assert(input_proxy(1,RETRO_DEVICE_JOYPAD,0,dino_ids[4]));
        assert(!input_proxy(1,RETRO_DEVICE_JOYPAD,0,dino_ids[5]));
    }
    for (unsigned button=0;button<3;++button) {
        held[0]=1u<<dino_ids[button];
        for (unsigned frame=0;frame<4;++frame) {
            step_autofire();
            step_button_remap();
            unsigned out=(uint16_t)input_proxy(0,RETRO_DEVICE_JOYPAD,0,RETRO_DEVICE_ID_JOYPAD_MASK);
            assert((out&(normal_mask|rapid_mask))==held[0]);
        }
    }
    held[0]=rapid_mask|(1u<<dino_ids[0]);
    for (unsigned frame=0;frame<4;++frame) {
        step_autofire();
        step_button_remap();
        assert(input_proxy(0,RETRO_DEVICE_JOYPAD,0,dino_ids[0]));
    }
    // Changed stock profiles keep rapid-fire attached to the same panel source.
    memcpy((char *)native_tables+0x28,reordered,sizeof(reordered));
    load_autofire();
    restore_panel_autofire();
    cha_copy_autofire(&saved);
    assert(!(saved.masks[0]&(1u<<dino_ids[3])) && (saved.masks[0]&(1u<<dino_ids[0])));

    memcpy((char *)native_tables+0x28,dino,sizeof(dino));
    unsigned toggle_button=1u<<dino_ids[0];
    settings=(struct ChaAutofire){.toggles={toggle_button,0},.speeds={9,5}};
    remap.targets[0][0]=1;
    assert(cha_save_game_inputs(&settings,&remap));
    load_autofire();
    restore_panel_autofire();
    cha_copy_autofire(&saved);
    assert(saved.toggles[0]==toggle_button && !saved.masks[0] && saved.speeds[0]==9);
    held[0]=held[1]=0;
    step_autofire();
    held[0]=toggle_button;
    step_autofire();
    step_button_remap();
    assert(input_proxy(0,RETRO_DEVICE_JOYPAD,0,dino_ids[1]));
    assert(!input_proxy(0,RETRO_DEVICE_JOYPAD,0,dino_ids[0]));
    for (unsigned frame=1;frame<=4;++frame) {
        held[0]=frame==1 ? toggle_button : 0;
        step_autofire();
        step_button_remap();
        assert(input_proxy(0,RETRO_DEVICE_JOYPAD,0,dino_ids[1])==(frame%2==0));
    }
    held[0]=toggle_button;
    step_autofire();
    step_button_remap();
    assert(!input_proxy(0,RETRO_DEVICE_JOYPAD,0,dino_ids[1]));
    held[0]=0;
    step_autofire();
    step_button_remap();
    assert(!input_proxy(0,RETRO_DEVICE_JOYPAD,0,dino_ids[1]));
    assert(!cha_autofire_unsaved());
    cha_reset_button_remap(&remap);
    assert(cha_save_game_inputs(&saved,&remap));
    load_autofire();
    restore_panel_autofire();
    cha_copy_button_remap(&remap);
    cha_copy_autofire(&saved);
    for (unsigned port=0;port<2;++port)
        for (unsigned i=0;i<CHA_PANEL_ACTIONS;++i) assert(remap.targets[port][i]==i);
    assert(saved.toggles[0]==toggle_button);
    assert(!autofire_latched[0]);
    tick(0,0,0);
    tick(10,credit,0);
    tick(677,credit,0);
    assert(cha_autofire_panel(0)==visible);
    tick(690,credit|toggle_button,0);
    assert(cha_autofire_panel(0)==(visible|1u));
    tick(706,credit,0);
    tick(722,credit|toggle_button,0);
    assert(cha_autofire_panel(0)==visible);
    tick(738,0,0);
    assert(!cha_autofire_panel(0));
    puts("PASS indicator shows all physical buttons, follows Hold and Toggle, and hides on release");
    puts("PASS Toggle pulses after release through remapping and resets its latch on launch");
    puts("PASS Reset to default restores both players' mappings and preserves autofire");

    settings=(struct ChaAutofire){.masks={0,shot},.toggles={toggle_button,0},.speeds={9,1}};
    remap.targets[0][0]=1;
    remap.targets[1][5]=4;
    assert(cha_save_game_inputs(&settings,&remap));
    cha_copy_autofire(&saved);
    cha_reset_autofire(&saved);
    assert(save_autofire(&saved));
    load_autofire();
    restore_panel_autofire();
    cha_copy_autofire(&saved);
    cha_copy_button_remap(&remap);
    for (unsigned port=0;port<2;++port) {
        assert(!saved.masks[port] && !saved.toggles[port]);
        assert(saved.speeds[port]==5);
    }
    assert(remap.targets[0][0]==1 && remap.targets[1][5]==4);
    puts("PASS Autofire reset clears both players' modes, restores speed and preserves remapping");

    static const struct retro_core_option_definition core_options[]={
        {.key="fba-dipswitch-Difficulty",.desc="Difficulty",
         .values={{"Easy",NULL},{"Normal",NULL},{"Hard",NULL}},.default_value="Normal"},
        {0}
    };
    read_core_dips(core_options);
    struct ChaDip dip;
    assert(cha_copy_dips(&dip,1)==1 && dip.selected==1);
    dip.selected=2;
    dip.overridden=true;
    assert(cha_save_dips(&dip,1));
    read_core_dips(core_options);
    assert(cha_copy_dips(&dip,1)==1 && dip.selected==2 && dip.overridden);
    cha_reset_dips(&dip,1);
    assert(dip.selected==1 && !dip.overridden);
    assert(cha_save_dips(&dip,1));
    read_core_dips(core_options);
    assert(cha_copy_dips(&dip,1)==1 && dip.selected==1 && !dip.overridden);
    puts("PASS Game Options reset clears a saved DIP override and restores the core default");

    strcpy(rom_name,"other-game.zip");
    load_autofire();
    cha_copy_button_remap(&remap);
    cha_copy_autofire(&saved);
    assert(remap.targets[0][3]==3 && remap.targets[1][5]==5 && !saved.masks[0]);
    munmap(native_tables,4096);
    puts("PASS independent X/Y/Z rapid-fire aliases for normal A/B/C, per-game saves, and profile changes");
    return 0;
}
