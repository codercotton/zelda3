// The sync folder of Windows and Linux (pc/sync.c): the rule, the settings screen, and a save that
// comes while the game runs. No window shows. tools/tests/pc.sh runs it, in a game folder with
// zelda3_assets.dat.
//
// usage: pc_sync <a save state> <another one> <folder for the picture>
#define ZELDA3_PC
#include <SDL.h>
#include <sys/stat.h>
#include <utime.h>
#include "src/types.h"
#include "src/modern.h"
#include "src/variables.h"
#include "pc/files.h"
#include "pc/screen.h"
#include "pc/settings.h"
#include "pc/sync.h"

static int g_failed;

static void Check(bool ok, const char *name) {
  printf("%s  %s\n", ok ? "ok    " : "FAILED", name);
  g_failed += !ok;
}

int SDLCALL SDL_ShowSimpleMessageBox(Uint32 flags, const char *title, const char *message, SDL_Window *window) { return 0; }

// The question that a folder with saves asks (tools/tests/pc.sh renames this one). The player presses this button.
static int g_answer, g_asked;
int SDLCALL SDL_ShowMessageBox(const SDL_MessageBoxData *box, int *button) {
  g_asked++;
  *button = g_answer < box->numbuttons ? box->buttons[g_answer].buttonid : -1;
  return 0;
}

// ---- The script of the running game

static int g_frames, g_opened;
static uint16 g_room_before, g_room_after;

static void Tap(SDL_Keycode sym) {
  SDL_Event e = { .key = { .type = SDL_KEYDOWN, .state = SDL_PRESSED, .keysym = { .sym = sym } } };
  SDL_PushEvent(&e);
  e.type = SDL_KEYUP;
  SDL_PushEvent(&e);
}

static void EachFrame(void);
static void ScreenOpens(void);

#define CompanionApi_Poll() (CompanionApi_Poll(), EachFrame())
#define PcScreen_Run(...) (ScreenOpens(), PcScreen_Run(__VA_ARGS__))
#define SDL_CreateWindow(title, x, y, w, h, flags) SDL_CreateWindow(title, x, y, w, h, (flags) | SDL_WINDOW_HIDDEN)
#include "tools/main_copy.inc"

static void Drop(const char *path) {
  SDL_Event e = { .drop = { .type = SDL_DROPFILE, .file = SDL_strdup(path) } };
  SDL_PushEvent(&e);
}

static void ScreenOpens(void) {
  g_opened++;
  Drop("far"), Tap(SDLK_ESCAPE);
}

static void EachFrame(void) {
  if (++g_frames == 30)
    g_room_before = dungeon_room_index, Tap(SDLK_ESCAPE);
  if (g_frames == 60) {
    g_room_after = dungeon_room_index;
    SDL_PushEvent(&(SDL_Event) { SDL_QUIT });
  }
}

// ---- Files

enum { kOld = 1500000000, kNew = 1600000000 };

static void Put(const char *path, const char *text, int date) {
  FILE *f = fopen(path, "wb");
  fputs(text, f), fclose(f);
  utime(path, &(struct utimbuf) { date, date });
}
static bool Has(const char *path, const char *text) {
  char *data = SDL_LoadFile(path, NULL);
  bool same = data ? text && !strcmp(data, text) : !text;
  SDL_free(data);
  return same;
}
static int Date(const char *path) {
  struct stat s;
  return stat(path, &s) == 0 ? (int)s.st_mtime : 0;
}
// The music comes on a thread of its own.
static bool Arrives(const char *path, const char *text) {
  for (int i = 0; i < 200 && !Has(path, text); i++)
    SDL_Delay(10);
  return Has(path, text);
}

static bool On(const char *label) {
  char value[256];
  return !strcmp(PcScreen_Row(value, sizeof(value)), label);
}
static bool Shows(const char *expected) {
  char value[256];
  PcScreen_Row(value, sizeof(value));
  return !strcmp(value, expected);
}
static void Send(SDL_Event e) { PcScreen_Event(&e, 0, 0); }
static void Press(SDL_Keycode sym) { Send((SDL_Event) { .key = { .type = SDL_KEYDOWN, .state = SDL_PRESSED, .keysym = { .sym = sym } } }); }

static void CheckRule(void) {
  Put("saves/save0.sav", "here", kOld), Put("far/saves/save0.sav", "there", kNew);
  Put("saves/save1.sav", "here", kNew), Put("far/saves/save1.sav", "there", kOld);
  Put("saves/save2.sav", "same", kOld), Put("far/saves/save2.sav", "same", kNew);
  Put("far/saves/sram.dat", "there", kOld), Put("saves/modern-slot1.dat", "here", kOld);
  Put("far/saves/save3.sav.part", "half", kNew), Put("far/saves/save.sav", "none", kNew), Put("saves/notes.txt", "mine", kNew);
  Put("sprites/Near.zspr", "near", kOld), Put("far/sprites/Far.zspr", "far", kOld);
  Check(!*Sync_Folder() && !Sync_Run() && Has("saves/save0.sav", "here"), "with no folder nothing happens");
  Sync_Choose("far", kSync_Newest);
  Check(!strcmp(Sync_Folder(), "far") && Sync_Works(), "the folder is chosen");
  Check(Has("saves/save0.sav", "there") && Has("saves/replaced/save0.sav", "here") && Date("saves/save0.sav") == kNew, "a newer save comes, and the old one is kept");
  Check(Has("far/saves/save1.sav", "here") && Date("far/saves/save1.sav") == kNew, "a newer save goes to the folder");
  Check(Date("saves/save2.sav") == kNew && Has("saves/replaced/save2.sav", NULL), "the same save only gets the newer date");
  Check(Has("saves/sram.dat", "there") && Has("far/saves/modern-slot1.dat", "here"), "each side gets the saves that it lacks");
  Check(Has("saves/save3.sav.part", NULL) && Has("saves/save.sav", NULL) && Has("far/saves/notes.txt", NULL), "another file stays where it is");
  Check(Has("sprites/Far.zspr", "far") && Has("far/sprites/Near.zspr", "near"), "the sprites go both ways");
  Check(Sync_TakeNews() && !Sync_TakeNews(), "the game hears of the newer saves once");
  Check(!Sync_Run() && !Sync_TakeNews(), "a second sync does nothing");

  Put("msu/alttp_msu-1.pcm", "near", kOld), Put("far/msu/alttp_msu-2.pcm", "far", kOld);
  Sync_Run();
  SDL_Delay(100);
  Check(Has("msu/alttp_msu-2.pcm", NULL), "the music stays where it is while it is off");
  Files_TurnMusic(true);
  Sync_Run();
  Check(Arrives("msu/alttp_msu-2.pcm", "far") && Arrives("far/msu/alttp_msu-1.pcm", "near"), "the music goes both ways while it is on");

  Put("saves/save0.sav", "here", kNew + 9), Put("far/saves/save0.sav", "there", kNew);
  Sync_Choose("far", kSync_TheirSaves);
  Check(Has("saves/save0.sav", "there") && Has("saves/replaced/save0.sav", "here"), "the folder's saves win when the player says so");
  Put("saves/save0.sav", "here", kOld);
  Sync_Choose("far", kSync_MySaves);
  Check(Has("saves/save0.sav", "here") && Has("far/saves/save0.sav", "here"), "and so do the ones here");

  Sync_Choose("gone", kSync_Newest);
  Check(!Sync_Works() && !Files_IsFolder("gone"), "a folder that is not there is not made");
  Sync_Choose("", kSync_Newest);
  Put("saves/save0.sav", "last", kNew + 99);
  Check(!*Sync_Folder() && !Sync_Run() && Has("far/saves/save0.sav", "here"), "the sync ends");
}

static void DropHere(const char *path) { Send((SDL_Event) { .drop = { .type = SDL_DROPFILE, .file = SDL_strdup(path) } }); }

static void CheckScreen(const char *pictures) {
  PcScreen_Open();
  for (int i = 0; i < 100 && !On("Sync folder"); i++)
    Press(SDLK_DOWN);
  Check(On("Sync folder") && Shows("None"), "the settings have the sync folder");
  g_answer = 9;
  DropHere("far");
  Check(g_asked == 1 && Shows("None"), "a folder with saves asks, and the player can say no");
  DropHere("empty");
  Check(g_asked == 1 && Shows("empty") && Has("empty/saves/save0.sav", "last"), "a folder with no saves gets the ones here");
  Press(SDLK_RIGHT);
  Check(Shows("empty"), "right does not end the sync");
  Press(SDLK_RETURN);
  Check(Shows("None") && Has("empty/saves/save0.sav", "last"), "Enter ends it, and the files stay");
  g_answer = 1;
  DropHere("empty");
  Check(g_asked == 2 && Shows("empty"), "a folder that has saves now asks, and the player can keep the ones here");
  static uint32 pixels[1024 * 896];
  DmapCanvas cv = { pixels, 1024, 1024, 896, 0, 0, 1024, 896 };
  PcScreen_Draw(&cv);
  Check(PcScreen_HelpBottom() < 896, "the text fits");
  SDL_Surface *picture = SDL_CreateRGBSurfaceWithFormatFrom(pixels, 1024, 896, 32, 4096, SDL_PIXELFORMAT_XRGB8888);
  char path[512];
  snprintf(path, sizeof(path), "%s/sync.bmp", pictures);
  SDL_SaveBMP(picture, path), SDL_FreeSurface(picture);
  Press(SDLK_RETURN);
}

int main(int argc, char **argv) {
  setvbuf(stdout, NULL, _IONBF, 0);
  SDL_setenv("SDL_VIDEODRIVER", "dummy", 1);
  SDL_Init(0);
  Settings_Load();
  Settings_WriteFirst();
  Settings_Set(Settings_Find("Graphics", "Fullscreen"), "0");
  Settings_Set(Settings_Find("Graphics", "OutputMethod"), "SDL-Software");
  Settings_Set(Settings_Find("Sound", "EnableAudio"), "0");
  ParseConfigFile(NULL);
  LoadAssets();
  ZeldaInitialize();
  ZeldaSetLanguage(NULL);
  CheckRule();
  CheckScreen(argv[3]);

  // The game runs with one save, and the player chooses a folder that has another, older one.
  Files_Copy(argv[1], "saves/save0.sav"), Files_Copy(argv[2], "far/saves/save0.sav");
  utime("far/saves/save0.sav", &(struct utimbuf) { kOld, kOld });
  g_answer = 0;
  char *args[] = { "zelda3", NULL };
  int result = zelda3_sdl_main(1, args);
  Check(result == 0 && g_opened == 1, "the game runs, and the settings open");
  Check(g_room_before != g_room_after, "the running game takes the save that the player chose");
  printf(g_failed ? "FAILED: %d\n" : "All checks passed.\n", g_failed);
  return g_failed != 0;
}
