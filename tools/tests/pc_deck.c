// The first start on a Steam Deck (pc/setup.c), with a controller only, and the letters of its
// buttons. No window shows. tools/tests/pc.sh runs it, in a folder that has only zelda3.ini.
//
// usage: pc_deck <the ROM> <folder for the pictures>
#include <stdlib.h>
#include <unistd.h>
#include "tools/main_copy.inc"
#include "src/detailed_map.h"
#include "src/modern.h"
#include "pc/files.h"
#include "pc/screen.h"
#include "pc/settings.h"
#include "pc/setup.h"

#ifdef _WIN32
#define SetEnv(name, value) _putenv_s(name, value)
#else
#define SetEnv(name, value) setenv(name, value, 1)
#endif

static int g_failed, g_boxes, g_shown;
static const char *g_rom, *g_pictures, *g_put;
static bool g_fits = true;

static void Check(bool ok, const char *name) {
  printf("%s  %s\n", ok ? "ok    " : "FAILED", name);
  g_failed += !ok;
}

int SDLCALL SDL_ShowSimpleMessageBox(Uint32 flags, const char *title, const char *message, SDL_Window *window) {
  return g_boxes++, 0;
}

// Each picture of the setup comes here. The player puts the ROM in a folder, or presses B.
#undef SDL_RenderPresent
void TestPresent(SDL_Renderer *renderer) {
  int w, h;
  SDL_GetRendererOutputSize(renderer, &w, &h);
  SDL_Surface *s = SDL_CreateRGBSurfaceWithFormat(0, w, h, 32, SDL_PIXELFORMAT_ARGB8888);
  SDL_RenderReadPixels(renderer, NULL, SDL_PIXELFORMAT_ARGB8888, s->pixels, s->pitch);
  uint32 *p = s->pixels;
  for (int y = 0; y < h; y++)  // no letter is cut
    for (int x = 0; x < w; x++)
      g_fits &= p[y * w + x] == p[0] || (x >= 8 && x < w - 8 && y >= 8 && y < h - 8);
  if (!g_shown++) {
    char path[600];
    snprintf(path, sizeof(path), "%s/deck-%d.bmp", g_pictures, g_put != NULL);
    SDL_SaveBMP(s, path);
  }
  SDL_FreeSurface(s);
  if (g_put)
    Files_Copy(g_rom, g_put);
  else
    SDL_PushEvent(&(SDL_Event) { .cbutton = { .type = SDL_CONTROLLERBUTTONDOWN, .button = SDL_CONTROLLER_BUTTON_B } });
}

static void Write(const char *path, const char *start, int size, const char *more, int skip) {
  Files_MakeFolders(path);
  SDL_RWops *f = SDL_RWFromFile(path, "wb");
  for (int i = 0; i < size; i++)
    SDL_RWwrite(f, start ? start : "", 1, 1);
  size_t n;
  void *rom = more ? SDL_LoadFile(more, &n) : NULL;
  if (rom)
    SDL_RWwrite(f, (char *)rom + skip, 1, n - skip);
  SDL_free(rom);
  SDL_RWclose(f);
}

// A fan-made version: another byte in it, and the name of the real one.
static void WriteChanged(const char *path) {
  Write(path, NULL, 0, g_rom, 0);
  SDL_RWops *f = SDL_RWFromFile(path, "r+b");
  SDL_RWseek(f, 0x80000, RW_SEEK_SET);
  uint8 byte = ~SDL_ReadU8(f);
  SDL_RWseek(f, 0x80000, RW_SEEK_SET);
  SDL_WriteU8(f, byte);
  SDL_RWclose(f);
}

static bool Finds(const char *expected) {
  char path[600] = "";
  bool found = Setup_FindRom("home", "media", path, sizeof(path));
  bool ok = found == (expected != NULL) && (!found || !strcmp(path, expected));
  if (!ok)
    printf("        it found \"%s\"\n", path);
  if (expected)
    remove(expected);
  return ok;
}

static bool Letters(int a, int b, int x, int y) {
  PcScreen_NameButtons();
  return g_host_buttons[0] == a && g_host_buttons[1] == b && g_host_buttons[2] == x && g_host_buttons[3] == y;
}

// The settings screen as it opens, and after a press of a controller's button that does nothing.
static bool NamesPadAtOnce(void) {
  static uint32 before[1280 * 800], after[1280 * 800];
  DmapCanvas cv = { .px = before, .pitch = 1280, .w = 1280, .h = 800, .clip_x1 = 1280, .clip_y1 = 800 };
  PcScreen_Open();
  PcScreen_Draw(&cv);
  PcScreen_Event(&(SDL_Event) { .cbutton = { .type = SDL_CONTROLLERBUTTONDOWN, .button = SDL_CONTROLLER_BUTTON_GUIDE } }, 0, 0);
  cv.px = after;
  PcScreen_Draw(&cv);
  return !memcmp(before, after, sizeof(before));
}

int main(int argc, char **argv) {
  setvbuf(stdout, NULL, _IONBF, 0);
  g_rom = argv[1], g_pictures = argv[2];
  SetEnv("HOME", "home"), SetEnv("SDL_VIDEODRIVER", "dummy"), SetEnv("SteamDeck", "1"), SetEnv("SteamGamepadUI", "1");

  Write("home/Downloads/Zelda.sfc", "x", 0x100000, NULL, 0);
  Write("home/Downloads/small.sfc", NULL, 0, g_rom, 0x100000 - 700);
  Write("home/Downloads/Zelda.txt", NULL, 0, g_rom, 0);
  Check(Finds(NULL), "another file is no ROM");
  Write("home/Downloads/A Link to the Past (USA).SMC", "x", 512, g_rom, 0);
  Check(Finds("home/Downloads/A Link to the Past (USA).SMC"), "the ROM is in Downloads, with a copier's 512 bytes");
  Write("home/Emulation/roms/snes/a.sfc", NULL, 0, g_rom, 0);
  Check(Finds("home/Emulation/roms/snes/a.sfc"), "the ROM is with the player's other games");
  Write("media/deck/CARD/Emulation/roms/snes/a.sfc", NULL, 0, g_rom, 0);
  Check(Finds("media/deck/CARD/Emulation/roms/snes/a.sfc"), "the ROM is on a card");
  Write("media/mmcblk0p1/a.sfc", NULL, 0, g_rom, 0);
  Check(Finds("media/mmcblk0p1/a.sfc"), "the ROM is on a card with the older name");
  Write("./mine.sfc", NULL, 0, g_rom, 0);
  Check(Finds("./mine.sfc"), "the ROM is beside the program with a name of its own");
  for (int i = 0; i < 2; i++) {  // the folder can give the two in any order, so each name is the changed one once
    const char *names[] = { "home/Downloads/a.sfc", "home/Downloads/b.sfc" };
    WriteChanged(names[i]);
    Write(names[!i], NULL, 0, g_rom, 0);
    Check(Finds(names[!i]), i ? "a changed ROM with the name b hides no real one" : "a changed ROM with the name a hides no real one");
    Check(Finds(NULL), "a changed ROM alone is no ROM");
    remove(names[i]);
  }
  WriteChanged("home/Downloads/a.sfc"), WriteChanged("media/deck/A/a.sfc"), WriteChanged("media/deck/C/a.sfc");
  Write("media/deck/B/a.sfc", NULL, 0, g_rom, 0);
  Check(Finds("media/deck/B/a.sfc"), "changed ROMs in a folder and on other cards hide no real one on a card");
  remove("home/Downloads/a.sfc"), remove("media/deck/A/a.sfc"), remove("media/deck/C/a.sfc");

  Check(!Setup_Run(NULL) && !g_boxes && g_shown, "with no ROM a screen says what to do, and B ends the program");
  Check(g_fits, "its text fits");
  g_put = "home/Downloads/a.sfc", g_shown = 0;
  Check(Setup_Run(NULL) && !g_boxes && Files_Exist("zelda3_assets.dat") && Files_Exist("zelda3.sfc"), "when the ROM comes, the setup goes on by itself");
  Settings_Load();
  Check(!strcmp(kAspectRatios[Settings_Ratio()], "16:10") && Settings_Style() == 0 && Settings_IsOn(Settings_Find("Graphics", "Fullscreen")),
        "the first settings have the shape of the Deck's screen");
  LoadAssets(), ZeldaInitialize(), ZeldaSetLanguage(NULL);  // the letters of the settings screen
  Settings_SetRatio(1);
  remove("zelda3_assets.dat"), g_put = NULL, g_shown = 0;
  Check(Setup_Run(NULL) && !g_shown, "a ROM that is there needs no question");
  Settings_Load();
  Check(!strcmp(kAspectRatios[Settings_Ratio()], "16:9"), "the player's own shape stays");
  Write("zelda3.sfc", "x", 0x100000, NULL, 0);
  remove("zelda3_assets.dat"), remove("home/Downloads/a.sfc"), g_shown = 0;
  Check(!Setup_Run(NULL) && g_shown && g_fits, "a wrong ROM gives a text that fits");

  // The game's A is at the place of the Deck's B.
  int buttons = Settings_Find("GamepadMap", "Controls");
  Check(Letters(1, 0, 3, 2), "the game's texts name the Deck's letters");
  Settings_SetItem(buttons, 6, "Y"), Settings_SetItem(buttons, 7, "Rb");
  Check(Letters(3, 1, 1, 2), "they follow the player's buttons, and a shoulder button has no letter");
  Settings_Reset(&buttons, 1);
  Check(NamesPadAtOnce(), "the settings name the controller's buttons from the start");
  SetEnv("SteamDeck", "0"), SetEnv("SteamGamepadUI", "0");
  Check(Letters(0, 1, 2, 3), "a PC keeps the letters of the SNES");
  Check(!NamesPadAtOnce(), "a PC's settings name the keys until a controller is used");

  printf(g_failed ? "FAILED: %d\n" : "All checks passed.\n", g_failed);
  return g_failed != 0;
}
