// The first start on Windows and Linux: the player's ROM gives the game data.
#ifndef ZELDA3_PC_SETUP_H_
#define ZELDA3_PC_SETUP_H_

#include <SDL.h>
#include "src/types.h"

// Builds the game data from this ROM, keeps the ROM as zelda3.sfc, and writes the first
// settings when there are none. Returns what is wrong, or NULL.
const char *Setup_TakeRom(const char *path);
// Asks for the ROM until the game data is there. |path| is a file to try first, or NULL.
// False when the player quits.
bool Setup_Run(const char *path);
// On a Steam Deck: finds the ROM in the folders where players keep one, below |home| and on the
// cards in |media|. False when there is none.
bool Setup_FindRom(const char *home, const char *media, char *path, int size);
// Gives the window the Triforce as its icon on Linux. Elsewhere it comes from the program's file.
void Setup_SetIcon(SDL_Window *window);

#endif  // ZELDA3_PC_SETUP_H_
