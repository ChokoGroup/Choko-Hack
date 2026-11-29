#include <assert.h>
#include "game-shortcuts.h"

int main(void)
{
    struct GameShortcutState state={0};

    for (unsigned p1=0;p1<256;++p1) {
        for (unsigned p2=0;p2<256;++p2) {
            game_shortcut_update(&state,0,0,0,true);
            assert(game_shortcut_update(&state,p1,p2,100,true)==GAME_SHORTCUT_NONE);
            assert(game_shortcut_update(&state,p1,p2,599,true)==GAME_SHORTCUT_NONE);
            enum GameShortcut expected=GAME_SHORTCUT_NONE;
            if (!p2 && p1==CHA_QUIT_CHORD) expected=GAME_SHORTCUT_QUIT;
            if (!p2 && p1==CHA_RESTART_CHORD) expected=GAME_SHORTCUT_RESTART;
            assert(game_shortcut_update(&state,p1,p2,600,true)==expected);
            assert(game_shortcut_update(&state,p1,p2,900,true)==GAME_SHORTCUT_NONE);
            assert(game_shortcut_update(&state,0,0,910,true)==GAME_SHORTCUT_NONE);
        }
    }

    game_shortcut_update(&state,CHA_QUIT_CHORD,0,1000,true);
    game_shortcut_update(&state,CHA_QUIT_CHORD,0,1499,true);
    assert(game_shortcut_update(&state,0,0,1500,true)==GAME_SHORTCUT_NONE);

    game_shortcut_update(&state,CHA_QUIT_CHORD,0,2000,true);
    game_shortcut_update(&state,CHA_QUIT_CHORD,0,2400,true);
    assert(game_shortcut_update(&state,CHA_QUIT_CHORD,CHA_QUIT_CHORD,2500,true)==GAME_SHORTCUT_NONE);
    game_shortcut_update(&state,CHA_QUIT_CHORD,0,3000,true);
    assert(game_shortcut_update(&state,0,0,3010,true)==GAME_SHORTCUT_NONE);

    game_shortcut_update(&state,CHA_RESTART_CHORD,0,4000,true);
    game_shortcut_update(&state,CHA_RESTART_CHORD,0,4400,true);
    assert(game_shortcut_update(&state,CHA_MENU_PAIR,0,4410,true)==GAME_SHORTCUT_NONE);
    assert(game_shortcut_update(&state,CHA_BUTTON_START,0,4420,true)==GAME_SHORTCUT_NONE);
    assert(game_shortcut_update(&state,0,0,4430,true)==GAME_SHORTCUT_NONE);

    game_shortcut_update(&state,CHA_RESTART_CHORD,0,5000,false);
    game_shortcut_update(&state,CHA_RESTART_CHORD,0,6000,true);
    assert(game_shortcut_update(&state,0,0,6100,true)==GAME_SHORTCUT_NONE);
    return 0;
}
