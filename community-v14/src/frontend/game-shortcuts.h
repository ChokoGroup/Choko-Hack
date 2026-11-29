#ifndef CHA_GAME_SHORTCUTS_H
#define CHA_GAME_SHORTCUTS_H

#include <stdbool.h>

enum {
    CHA_BUTTON_D=1u<<0,
    CHA_BUTTON_A=1u<<3,
    CHA_BUTTON_START=1u<<6,
    CHA_BUTTON_COIN=1u<<7,
    CHA_MENU_PAIR=CHA_BUTTON_START|CHA_BUTTON_COIN,
    CHA_QUIT_CHORD=CHA_MENU_PAIR|CHA_BUTTON_D,
    CHA_RESTART_CHORD=CHA_MENU_PAIR|CHA_BUTTON_A,
    CHA_GAME_SHORTCUT_HOLD_MS=500
};

enum GameShortcut { GAME_SHORTCUT_NONE, GAME_SHORTCUT_QUIT, GAME_SHORTCUT_RESTART };

struct GameShortcutState {
    unsigned chord, since;
    bool blocked;
};

static inline enum GameShortcut game_shortcut_update(struct GameShortcutState *state,
                                                      unsigned p1, unsigned p2,
                                                      unsigned now, bool playing)
{
    if (p2 || !playing)
        state->blocked=true;

    if (!p1 && !p2) {
        *state=(struct GameShortcutState){0};
        return GAME_SHORTCUT_NONE;
    }
    if (state->blocked)
        return GAME_SHORTCUT_NONE;

    if (!state->chord) {
        if (p1==CHA_QUIT_CHORD || p1==CHA_RESTART_CHORD) {
            state->chord=p1;
            state->since=now;
        }
    } else if (p1==state->chord) {
        if (now-state->since>=CHA_GAME_SHORTCUT_HOLD_MS) {
            state->blocked=true;
            return state->chord==CHA_QUIT_CHORD ? GAME_SHORTCUT_QUIT : GAME_SHORTCUT_RESTART;
        }
    } else {
        state->blocked=true;
    }
    return GAME_SHORTCUT_NONE;
}
#endif
