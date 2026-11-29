#ifndef CHA_GAME_OPTIONS_H
#define CHA_GAME_OPTIONS_H
#include <stdbool.h>
#include <stdint.h>

enum { CHA_DIP_COUNT = 32, CHA_DIP_CHOICES = 32, CHA_DIP_TEXT = 96 };
struct ChaDip {
    char key[CHA_DIP_TEXT*2], title[CHA_DIP_TEXT];
    char choices[CHA_DIP_CHOICES][CHA_DIP_TEXT];
    unsigned count, selected, default_choice;
    bool overridden;
};
enum ChaAutofireMode { CHA_AUTOFIRE_OFF, CHA_AUTOFIRE_HOLD, CHA_AUTOFIRE_TOGGLE };
struct ChaAutofire {
    unsigned masks[2], toggles[2], speeds[2];
};
enum { CHA_PANEL_ACTIONS=6, CHA_AUTOFIRE_PANEL_VISIBLE=1u<<CHA_PANEL_ACTIONS };
struct ChaButtonRemap {
    unsigned targets[2][CHA_PANEL_ACTIONS];
};

bool cha_service_access(void);
bool cha_service_available(void);
bool cha_dips_available(void);
bool cha_game_options_available(void);
void cha_copy_autofire(struct ChaAutofire *settings);
void cha_reset_autofire(struct ChaAutofire *settings);
void cha_copy_button_remap(struct ChaButtonRemap *remap);
void cha_reset_button_remap(struct ChaButtonRemap *remap);
bool cha_save_game_inputs(const struct ChaAutofire *settings,const struct ChaButtonRemap *remap);
bool cha_autofire_unsaved(void);
unsigned cha_autofire_panel(unsigned player);
int cha_autofire_action_id(unsigned player,unsigned physical);
const char *cha_panel_action_label(unsigned physical);
unsigned cha_copy_dips(struct ChaDip *dips, unsigned capacity);
void cha_reset_dips(struct ChaDip *dips, unsigned count);
bool cha_save_dips(const struct ChaDip *dips, unsigned count);
bool cha_request_service(void);

void cha_game_present(void *renderer, void *game);
void cha_request_game_options(void);
void cha_list_carousel_frame(void *joystick);
void cha_list_renderer_destroyed(void *renderer);
bool cha_list_corner_focused(void);
bool cha_list_transition_pending(void);
#endif
