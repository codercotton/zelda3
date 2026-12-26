// The player's own files in the game's folder: character sprites and an MSU-1 music pack.
// The rules are the launcher's: CloudSprites.swift and CloudMusic.swift.
#ifndef ZELDA3_PC_FILES_H_
#define ZELDA3_PC_FILES_H_

#include "src/types.h"

enum { kFiles_MaxSprites = 200, kFiles_NameSize = 128, kFiles_FolderSize = 512 };

bool Files_Exist(const char *path);
bool Files_IsFolder(const char *path);
// Makes the folders of a file.
void Files_MakeFolders(const char *path);
// Makes the folders of |to| and copies the file there. |from| can be any path of the system, in UTF-8.
bool Files_Copy(const char *from, const char *to);
bool Files_IsSprite(const char *name);
// The sprites here, by name. Returns how many.
int Files_Sprites(char (*names)[kFiles_NameSize]);
// Copies a .zspr, .pcm or .opuz file to its place, and a sprite becomes Link's look. A zip gives
// its tracks (music.h). A ROM builds the game data again.
// Returns what to tell the player.
const char *Files_Add(const char *path);
// The folder of the tracks, and how the name of each one starts. Both have kFiles_FolderSize bytes.
void Files_MusicPlace(char *folder, char *stem);
bool Files_IsTrack(const char *name, const char *stem);
// How many tracks the game finds. |opus|: they are all .opuz files.
int Files_Tracks(bool *opus);
bool Files_MusicIsOn(void);
void Files_TurnMusic(bool on);
// The settings take the form of tracks that came from another device.
void Files_FitMusic(void);

#endif  // ZELDA3_PC_FILES_H_
