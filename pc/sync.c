#include "sync.h"
#include <SDL.h>
#include <dirent.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <utime.h>
#include "files.h"

typedef bool IsFile(const char *name);

static const char kSetting[] = "sync-folder.txt";
enum { kPathSize = kFiles_FolderSize + 16 };
static char g_folder[kFiles_FolderSize], g_music[kFiles_FolderSize], g_their_music[kPathSize], g_stem[kFiles_FolderSize];
static bool g_read, g_news;
static SDL_atomic_t g_failed, g_music_runs;

const char *Sync_Folder(void) {
  FILE *f = g_read ? NULL : fopen(kSetting, "rb");
  g_read = true;
  if (f) {
    if (fgets(g_folder, sizeof(g_folder), f))
      g_folder[strcspn(g_folder, "\r\n")] = 0;
    fclose(f);
  }
  return g_folder;
}

bool Sync_Works(void) { return !SDL_AtomicGet(&g_failed); }

bool Sync_TakeNews(void) {
  bool news = g_news;
  g_news = false;
  return news;
}

// SaveSync.swift: the battery save, the save states and each save file's Modern data.
static bool IsSave(const char *name) {
  int a = 0, b = 0, c = 0;
  sscanf(name, "save%*[0-9].sav%n", &a);
  sscanf(name, "modern-slot%*[0-9].dat%n", &b);
  sscanf(name, "modern-fog%*[0-9].dat%n", &c);
  return !strcmp(name, "sram.dat") || (a && !name[a]) || (b && !name[b]) || (c && !name[c]);
}
static bool IsTrack(const char *name) { return Files_IsTrack(name, g_stem); }

// In seconds, which every disk keeps. -1: the file is not there.
static int64 Date(const char *path) {
  struct stat s;
  return stat(path, &s) == 0 ? s.st_mtime : -1;
}
static void SetDate(const char *path, int64 date) { utime(path, &(struct utimbuf) { date, date }); }

static bool Same(const char *a, const char *b) {
  size_t n, m;
  void *x = SDL_LoadFile(a, &n), *y = SDL_LoadFile(b, &m);
  bool same = x && y && n == m && !memcmp(x, y, n);
  SDL_free(x), SDL_free(y);
  return same;
}

// Copies the file to the side that lacks it or has an older one. True when it changed in |mine|.
static bool SyncFile(const char *mine, const char *theirs, const char *name) {
  char here[kPathSize + 300], there[kPathSize + 300], old[kPathSize + 300];
  snprintf(here, sizeof(here), "%s/%s", mine, name);
  snprintf(there, sizeof(there), "%s/%s", theirs, name);
  snprintf(old, sizeof(old), "%s/replaced/%s", mine, name);
  int64 my_date = Date(here), date = Date(there);
  if (my_date == date)
    return false;
  bool comes = date > my_date, copy = my_date < 0 || date < 0 || !Same(here, there);
  const char *from = comes ? there : here, *to = comes ? here : there;
  if (copy && ((comes && my_date >= 0 && !Files_Copy(here, old)) || !Files_Copy(from, to))) {
    SDL_AtomicSet(&g_failed, 1);
    return false;
  }
  SetDate(to, comes ? date : my_date);
  return comes && copy;
}

static bool SyncFolder(const char *mine, const char *theirs, IsFile *is_file) {
  const char *folders[] = { theirs, mine };
  bool news = false;
  for (int i = 0; i < 2; i++) {
    DIR *dir = opendir(folders[i]);
    for (struct dirent *e; dir && (e = readdir(dir)); )
      if (is_file(e->d_name))
        news |= SyncFile(mine, theirs, e->d_name);
    if (dir)
      closedir(dir);
  }
  return news;
}

static const char *Theirs(char *out, const char *folder, const char *name) {
  snprintf(out, kPathSize, "%s/%s", folder, name);
  return out;
}

bool Sync_HasMusic(void) {
  char theirs[kPathSize], folder[kFiles_FolderSize], stem[kFiles_FolderSize];
  Files_MusicPlace(folder, stem);
  DIR *dir = *Sync_Folder() ? opendir(Theirs(theirs, g_folder, "msu")) : NULL;
  bool found = false;
  for (struct dirent *e; dir && !found && (e = readdir(dir)); )
    found = Files_IsTrack(e->d_name, stem);
  if (dir)
    closedir(dir);
  return found;
}

// A music pack can have hundreds of megabytes. The game does not wait for it.
static int SDLCALL SyncMusic(void *unused) {
  SyncFolder(g_music, g_their_music, IsTrack);
  SDL_AtomicSet(&g_music_runs, 0);
  return 0;
}

bool Sync_Run(void) {
  char theirs[kPathSize];
  if (!*Sync_Folder())
    return false;
  // The disk of the folder can be away. The game must not make a new folder in its place.
  SDL_AtomicSet(&g_failed, !Files_IsFolder(g_folder));
  if (!Sync_Works())
    return false;
  SyncFolder("sprites", Theirs(theirs, g_folder, "sprites"), Files_IsSprite);
  bool news = SyncFolder("saves", Theirs(theirs, g_folder, "saves"), IsSave);
  if (Files_MusicIsOn() && !SDL_AtomicGet(&g_music_runs)) {
    Files_MusicPlace(g_music, g_stem);
    Theirs(g_their_music, g_folder, "msu");
    SDL_AtomicSet(&g_music_runs, 1);
    SDL_Thread *thread = SDL_CreateThread(SyncMusic, "music", NULL);
    if (thread)
      SDL_DetachThread(thread);
    else
      SyncMusic(NULL);
  }
  return news;
}

// Goes over the saves of a folder. With |age| each of them becomes older than any other.
static bool FindSaves(const char *folder, bool age) {
  char path[kPathSize + 300];
  bool found = false;
  DIR *dir = opendir(folder);
  for (struct dirent *e; dir && (e = readdir(dir)); ) {
    if (!IsSave(e->d_name))
      continue;
    found = true;
    snprintf(path, sizeof(path), "%s/%s", folder, e->d_name);
    if (age)
      SetDate(path, 2 * 86400);
  }
  if (dir)
    closedir(dir);
  return found;
}

bool Sync_HasSaves(const char *folder) {
  char theirs[kPathSize];
  return FindSaves(Theirs(theirs, folder, "saves"), false);
}

void Sync_Choose(const char *folder, int wins) {
  char theirs[kPathSize];
  snprintf(g_folder, sizeof(g_folder), "%s", folder);
  g_read = true;
  FILE *f = *folder ? fopen(kSetting, "wb") : NULL;
  if (f)
    fprintf(f, "%s\n", folder), fclose(f);
  else
    remove(kSetting);
  if (wins != kSync_Newest)
    FindSaves(wins == kSync_TheirSaves ? "saves" : Theirs(theirs, folder, "saves"), true);
  g_news |= Sync_Run();
}
