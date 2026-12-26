// The orchestral music for a computer with no tracks: from the pack's page on the web, or from a
// zip that the player has. The pack is other people's work, so it comes from where its maker put
// it. The rules are those of launcher/Sources/LauncherCore/MusicDownload.swift.
#ifndef ZELDA3_PC_MUSIC_H_
#define ZELDA3_PC_MUSIC_H_

#include "src/types.h"

// Where JUD6MENT put the pack.
const char *Music_Page(void);
// Makes the work fit the settings: the download starts, or goes on, while the music is on and no
// tracks are here. It stops when the music is off.
void Music_Check(void);
// Takes the tracks of a zip and turns the music on. Returns what to tell the player.
const char *Music_TakeZip(const char *path);
// Stops the work, as at the end of the program. The part of the pack that is here stays.
void Music_Stop(void);
// How far the work is, or why it stopped. NULL when there is nothing to say.
const char *Music_Status(void);
bool Music_IsBusy(void);

#endif  // ZELDA3_PC_MUSIC_H_
