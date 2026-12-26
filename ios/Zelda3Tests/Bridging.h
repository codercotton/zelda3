// The app's C names, SDL2 for a controller that is not there, the game's settings parser and the lock-on.
#include <SDL.h>
#include "../Zelda3/Host.h"
#include "../../src/config.h"
#include "../../src/features.h"
#include "../../src/modern.h"

// The settings that the game has now. Swift does not read a C variable that can change.
static inline const Config *Game_Config(void) { return &g_config; }
