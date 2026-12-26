// The settings screen of Windows and Linux, in place of the launcher. It draws on the game's
// frame with the game's own font, for a keyboard, a mouse and a controller. The game stands still.
#ifndef ZELDA3_PC_SCREEN_H_
#define ZELDA3_PC_SCREEN_H_

#include <SDL.h>
#include "src/detailed_map.h"
#include "src/util.h"

// Shows the screen until the player closes it. True when the settings changed, and the game must
// start again with them. |w| and |h| are the size of the frame that it draws.
bool PcScreen_Run(SDL_Window *window, const struct RendererFuncs *funcs, int w, int h);

// On a Steam Deck the game's texts name the Deck's letters: the SNES has its A where the Deck has
// its B. Follows the player's buttons in the settings.
void PcScreen_NameButtons(void);

// The parts of it, for the check (tools/tests/pc_screen.c).
void PcScreen_Open(void);
bool PcScreen_IsOpen(void);
// The mouse's place is in pixels of the frame.
void PcScreen_Event(const SDL_Event *event, int mouse_x, int mouse_y);
void PcScreen_Draw(DmapCanvas *cv);
// Where a place in the window is in the frame. |fills|: the frame stretches over the window, with no bars.
void PcScreen_FromWindow(int window_w, int window_h, int w, int h, bool fills, int *x, int *y);
// The row with the cursor: its label, and what stands at its right.
const char *PcScreen_Row(char *value, int size);
// The bottom of the help text that the last draw drew.
int PcScreen_HelpBottom(void);

#endif  // ZELDA3_PC_SCREEN_H_
