#include "files.h"
#include <SDL.h>
#include <ctype.h>
#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <direct.h>
#define mkdir(path, mode) _mkdir(path)
#else
#include <sys/stat.h>
#endif
#include "music.h"
#include "settings.h"
#include "setup.h"

static bool HasEnding(const char *name, const char *ending) {
  size_t n = strlen(name), m = strlen(ending);
  return n > m && !SDL_strcasecmp(name + n - m, ending);
}

bool Files_Exist(const char *path) {
  FILE *f = fopen(path, "rb");
  if (f)
    fclose(f);
  return f != NULL;
}

bool Files_IsFolder(const char *path) {
  DIR *dir = opendir(path);
  if (dir)
    closedir(dir);
  return dir != NULL;
}

bool Files_IsSprite(const char *name) {
  return isalnum((uint8)*name) && HasEnding(name, ".zspr") && strlen(name) < kFiles_NameSize;
}

static int Compare(const void *a, const void *b) { return SDL_strcasecmp(a, b); }

int Files_Sprites(char (*names)[kFiles_NameSize]) {
  int count = 0;
  DIR *dir = opendir("sprites");
  for (struct dirent *e; dir && count < kFiles_MaxSprites && (e = readdir(dir)); )
    if (Files_IsSprite(e->d_name))
      strcpy(names[count++], e->d_name);
  if (dir)
    closedir(dir);
  qsort(names, count, kFiles_NameSize, Compare);
  return count;
}

void Files_MusicPlace(char *folder, char *stem) {
  const char *path = Settings_Get(Settings_Find("Sound", "MSUPath")), *slash = strrchr(path, '/');
  snprintf(folder, kFiles_FolderSize, "%.*s", slash ? (int)(slash - path) : 1, slash ? path : ".");
  snprintf(stem, kFiles_FolderSize, "%s", slash ? slash + 1 : path);
}

bool Files_IsTrack(const char *name, const char *stem) {
  const char *number = name + strlen(stem);
  if (strncmp(name, stem, strlen(stem)))
    return false;
  const char *end = number + strspn(number, "0123456789");
  return end != number && (!strcmp(end, ".pcm") || !strcmp(end, ".opuz"));
}

int Files_Tracks(bool *opus) {
  char folder[kFiles_FolderSize], stem[kFiles_FolderSize];
  Files_MusicPlace(folder, stem);
  int count = 0;
  *opus = true;
  DIR *dir = opendir(folder);
  for (struct dirent *e; dir && (e = readdir(dir)); ) {
    if (!Files_IsTrack(e->d_name, stem))
      continue;
    count++;
    *opus &= HasEnding(e->d_name, ".opuz");
  }
  if (dir)
    closedir(dir);
  *opus &= count != 0;
  return count;
}

bool Files_MusicIsOn(void) {
  static const char *const kOn[] = { "1", "true", "yes", "on", "deluxe", "opuz", "deluxe-opuz" };
  const char *value = Settings_Get(Settings_Find("Sound", "EnableMSU"));
  for (int i = 0; i < countof(kOn); i++)
    if (!SDL_strcasecmp(value, kOn[i]))
      return true;
  return false;
}

void Files_TurnMusic(bool on) {
  bool opus;
  Files_Tracks(&opus);
  Settings_Set(Settings_Find("Sound", "EnableMSU"), !on ? "false" : opus ? "opuz" : "true");
  if (on)
    Settings_Set(Settings_Find("Sound", "AudioFreq"), opus ? "48000" : "44100");
}

void Files_FitMusic(void) {
  bool opus, is_opus = strstr(Settings_Get(Settings_Find("Sound", "EnableMSU")), "opuz") != NULL;
  if (Files_MusicIsOn() && Files_Tracks(&opus) && opus != is_opus)
    Files_TurnMusic(true);
}

void Files_MakeFolders(const char *path) {
  char part[900];
  for (const char *s = path; (s = strchr(s, '/')); s++) {
    snprintf(part, sizeof(part), "%.*s", (int)(s - path), path);
    mkdir(part, 0755);
  }
}

bool Files_Copy(const char *from, const char *to) {
  char part[900];
  Files_MakeFolders(to);
  snprintf(part, sizeof(part), "%s.part", to);
  SDL_RWops *in = SDL_RWFromFile(from, "rb"), *out = in ? SDL_RWFromFile(part, "wb") : NULL;
  char buffer[65536];
  bool ok = out != NULL;
  for (size_t n; ok && (n = SDL_RWread(in, buffer, 1, sizeof(buffer))); )
    ok = SDL_RWwrite(out, buffer, 1, n) == n;
  if (in)
    SDL_RWclose(in);
  if (out)
    ok = SDL_RWclose(out) == 0 && ok;
  // The game can open a track at any moment, so the file gets its name when it is complete.
  remove(to);
  return ok && rename(part, to) == 0;
}

static const char *AddSprite(const char *path, const char *name) {
  char magic[4] = "", to[kFiles_NameSize + 16] = "sprites/";
  SDL_RWops *f = SDL_RWFromFile(path, "rb");
  if (f)
    SDL_RWread(f, magic, 1, 4), SDL_RWclose(f);
  if (memcmp(magic, "ZSPR", 4))
    return "This file is no sprite. The game takes .zspr files.";
  // A name that the settings file and the game's font can hold.
  int n = 8;
  for (int left = (int)strlen(name) - 5; left > 0 && n < kFiles_NameSize; name++, left--) {
    bool plain = isalnum((uint8)*name) && (uint8)*name < 128;
    if (((uint8)*name & 0xc0) == 0x80 || (n == 8 && !plain))
      continue;  // the rest of a letter that is not ASCII, or a sign at the start
    to[n++] = plain || strchr(" ._()-", *name) ? *name : '-';
  }
  strcpy(to + n, n == 8 ? "Sprite.zspr" : ".zspr");
  if (!Files_Copy(path, to))
    return "This file cannot be copied to the folder sprites.";
  Settings_Set(Settings_Find("Graphics", "LinkGraphics"), to);
  return "The sprite is Link's look now.";
}

const char *Files_Add(const char *path) {
  const char *name = path;
  for (const char *s = path; *s; s++)
    if (*s == '/' || *s == '\\')
      name = s + 1;
  if (HasEnding(name, ".zspr"))
    return AddSprite(path, name);
  if (HasEnding(name, ".sfc") || HasEnding(name, ".smc")) {
    const char *error = Setup_TakeRom(path);
    return error ? error : "The game data is built again.";
  }
  if (HasEnding(name, ".zip"))
    return Music_TakeZip(path);
  bool opus = HasEnding(name, ".opuz");
  const char *end = name + strlen(name) - (opus ? 5 : 4), *number = end;
  if (!opus && !HasEnding(name, ".pcm"))
    return "This is no sprite (.zspr) and no music (.zip, .pcm or .opuz).";
  while (number > name && isdigit((uint8)number[-1]))
    number--;
  if (number == end)
    return "A track's name ends in its number, as alttp_msu-2.pcm.";
  Music_Stop();  // a pack from the web would replace it
  char to[640];
  snprintf(to, sizeof(to), "%s%d%s", Settings_Get(Settings_Find("Sound", "MSUPath")), atoi(number), opus ? ".opuz" : ".pcm");
  return Files_Copy(path, to) ? "The track is in the music folder." : "This track cannot be copied to the music folder.";
}
