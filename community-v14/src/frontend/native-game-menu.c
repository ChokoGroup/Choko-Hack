/* Included in the known Capcom 1.71 hooks alongside the genre controls. */
#include "game-options.h"

static void (*const native_card)(void *,const NativeString *,int,int,int,int)=(void *)0x3dd4c;

__attribute__((used,noinline)) static void draw_game_menu_second_row(const char *game)
{
    unsigned selected=*(const unsigned *)(game+876);
    void *card=*(void *const *)(game+860);
    bool extra=cha_game_options_available() || cha_service_available();
    NativeString config={.data="CONFIG",.length=6};
    NativeString save={.data="SAVE STATE",.length=10};
    NativeString mode={.data="GAME OPTIONS",.length=12};
    native_card(card,&config,extra ? 315 : 525,350,selected==3,selected==3);
    native_card(card,&save,extra ? 735 : 955,350,selected==4,selected==4);
    if (extra) native_card(card,&mode,1155,350,selected==5,selected==5);
}

__attribute__((used,noinline)) static void game_menu_move(char *game, int value,int vertical)
{
    unsigned *cursor=(unsigned *)(game+876);
    unsigned current=*cursor;
    bool extra=cha_game_options_available() || cha_service_available();
    if (current>4 && !extra) current=4;
    if (vertical) {
        if (extra) {
            if (value<0 && current>=3) current-=3;
            if (value>0 && current<=2) current+=3;
        } else {
            if (value<0 && current>=3) current=current==3 ? 1 : 2;
            if (value>0 && current<3) current=current==2 ? 4 : 3;
        }
    } else {
        if (value<0 && current!=0 && current!=3) --current;
        if (value>0 && current!=2 && current<(extra?5u:4u)) ++current;
    }
    *cursor=current;
}

__attribute__((used,noinline)) static bool activate_extra_card(void)
{
    if (cha_game_options_available()) {
        cha_request_game_options();
        return false;
    }
    return cha_request_service();
}

#define NATIVE_JUMP(low,high) "movw ip, #" #low "\n" "movt ip, #" #high "\n" "bx ip\n"

static void game_menu_second_row(void) __attribute__((naked));
static void game_menu_second_row(void)
{
    __asm__("mov r0,r4\n"
            "bl draw_game_menu_second_row\n"
            NATIVE_JUMP(0xd574,4));
}

static void game_menu_x(void) __attribute__((naked));
static void game_menu_x(void)
{
    __asm__("mov r0,r5\n"
            "mov r1,r4\n"
            "mov r2,#0\n"
            "bl game_menu_move\n"
            NATIVE_JUMP(0xd62c,4));
}

static void game_menu_y(void) __attribute__((naked));
static void game_menu_y(void)
{
    __asm__("cmp r2,r1\n"
            "bls 1f\n"
            "mov r1,r0\n"
            "mov r0,r5\n"
            "mov r2,#1\n"
            "bl game_menu_move\n"
            "1:\n"
            NATIVE_JUMP(0xd62c,4));
}

static void game_menu_select(void) __attribute__((naked));
static void game_menu_select(void)
{
    __asm__("cmp r3,#4\n"
            "movwls ip,#0xcef0\n"
            "movtls ip,#4\n"
            "ldrls pc,[ip,r3,lsl #2]\n"
            "cmp r3,#5\n"
            "bne 1f\n"
            "bl activate_extra_card\n"
            "cmp r0,#0\n"
            "beq 1f\n"
            /* Resume through the native menu path after queuing the service input. */
            NATIVE_JUMP(0xd320,4)
            "1:\n"
            NATIVE_JUMP(0xd00c,4));
}

static void game_menu_present(void) __attribute__((naked));
static void game_menu_present(void)
{
    __asm__("ldr r0,[r7]\n"
            "mov r1,r4\n"
            "bl cha_game_present\n"
            NATIVE_JUMP(0xce8c,4));
}

#undef NATIVE_JUMP
