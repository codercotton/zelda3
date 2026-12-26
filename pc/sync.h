// Keeps the player's saves, sprites and music the same as in a folder that they chose. Another
// app, such as Syncthing or iCloud for Windows, keeps that folder the same on their devices.
// The rule is the launcher's: docs/icloud-saves.md, "The rule".
#ifndef ZELDA3_PC_SYNC_H_
#define ZELDA3_PC_SYNC_H_

#include "src/types.h"

enum { kSync_Newest, kSync_TheirSaves, kSync_MySaves };

// The folder, or "".
const char *Sync_Folder(void);
// Starts the sync with a folder, or ends it with "". |wins|: which saves replace the others.
void Sync_Choose(const char *folder, int wins);
bool Sync_HasSaves(const char *folder);
// Syncs the saves and the sprites. The music comes on a thread of its own, while it is on.
// True when newer saves came.
bool Sync_Run(void);
// False when the last sync could not read or write a file.
bool Sync_Works(void);
// True once after Sync_Choose brought newer saves, which the running game must load.
bool Sync_TakeNews(void);
// True when the folder has tracks, which come at the next start.
bool Sync_HasMusic(void);

#endif  // ZELDA3_PC_SYNC_H_
