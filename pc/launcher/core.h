// What the launchers of Linux (linux/) and Windows (windows/) share. The rest of their work is in
// pc/ too: settings.h, files.h, setup.h, sync.h and music.h. C# calls all of it in a library.
#ifndef ZELDA3_PC_LAUNCHER_CORE_H_
#define ZELDA3_PC_LAUNCHER_CORE_H_

#include "src/types.h"

// The settings in a line, for example "Widescreen 16:9 · Full screen · Autosave on".
const char *Launcher_Summary(void);

// A key that goes down or up while a row waits for one. |code|: Linux's number of the key
// (linux/input-event-codes.h), which has no layout. |letter|: what it types with no modifier, or 0.
// A modifier alone counts when it goes up, so that it can start a combination.
enum { kKey_Waits, kKey_Cancels, kKey_Refused, kKey_Taken };
enum { kKey_Shift = 1, kKey_Ctrl = 2, kKey_Alt = 4, kKey_Super = 8 };
int Launcher_TakeKey(int code, int letter, int mods, bool down);
// The key of the last kKey_Taken, by the game's name.
const char *Launcher_KeyItem(void);

// The controllers. PadPress gives the game's name of a button that went down since the last call,
// "" for none, and NULL when no controller is connected.
void Launcher_OpenPads(void);
const char *Launcher_PadPress(void);
const char *Launcher_ButtonLabel(const char *button);
void Launcher_ClosePads(void);

#endif  // ZELDA3_PC_LAUNCHER_CORE_H_
