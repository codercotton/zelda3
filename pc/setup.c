#include "setup.h"
#include <SDL.h>
#include <dirent.h>
#include <stdio.h>
#include <string.h>
#include "files.h"
#include "font.h"
#include "launcher/console.h"
#include "settings.h"
#include "src/extract.h"

static const char kData[] = "zelda3_assets.dat", kRom[] = "zelda3.sfc", kNewRom[] = "zelda3.sfc.new";

const char *Setup_TakeRom(const char *path) {
  if (!Files_Copy(path, kNewRom))
    return "This file cannot be copied to the game's folder.";
  const char *error = ExtractAssets(kNewRom, kData);
  if (error) {
    remove(kNewRom);
    return error;
  }
  remove(kRom);
  rename(kNewRom, kRom);
  bool first = !Files_Exist("zelda3.user.ini");
  Settings_Load();
  Settings_WriteFirst();
  // A Steam Deck's own screen is 16:10. On a television the first settings stay at 16:9.
  SDL_DisplayMode mode;
  if (first && Launcher_IsConsole(kConsole_Product) && SDL_InitSubSystem(SDL_INIT_VIDEO) == 0) {
    if (SDL_GetDesktopDisplayMode(0, &mode) == 0 && mode.w * 10 < mode.h * 17)
      Settings_SetRatio(2);
    SDL_QuitSubSystem(SDL_INIT_VIDEO);
  }
  return Settings_Error();
}

// ---- The ROM in the player's folders

// The US ROM has this name and the region 1, after the 512 bytes that some copiers add. A fan-made
// version often has them too, so its checksum decides. Only a file with the name is read whole.
static bool IsRom(const char *path) {
  enum { kSize = 0x100000 };
  static const char kName[] = "THE LEGEND OF ZELDA  ";
  char head[26] = "";
  SDL_RWops *f = SDL_RWFromFile(path, "rb");
  if (!f)
    return false;
  Sint64 more = SDL_RWsize(f) - kSize;
  if (more == 0 || more == 512)
    SDL_RWseek(f, more + 0x7fc0, RW_SEEK_SET), SDL_RWread(f, head, 1, sizeof(head));
  bool is = false;
  void *rom = !memcmp(head, kName, sizeof(kName) - 1) && head[25] == 1 ? SDL_malloc(kSize) : NULL;
  if (rom) {
    SDL_RWseek(f, more, RW_SEEK_SET);
    is = SDL_RWread(f, rom, 1, kSize) == kSize && SDL_crc32(0, rom, kSize) == 0x777aac2f;
    SDL_free(rom);
  }
  SDL_RWclose(f);
  return is;
}

static bool FindBelow(const char *base, char *path, int size) {
  static const char *const kPlaces[] = { "", "/Downloads", "/Documents", "/Desktop", "/roms/snes", "/Emulation/roms/snes", "/retrodeck/roms/snes" };
  bool found = false;
  for (int i = 0; i < countof(kPlaces) && !found; i++) {
    char folder[600];
    snprintf(folder, sizeof(folder), "%s%s", base, kPlaces[i]);
    DIR *dir = opendir(folder);
    for (struct dirent *e; dir && !found && (e = readdir(dir)); ) {
      const char *end = strrchr(e->d_name, '.');
      if (end && (!SDL_strcasecmp(end, ".sfc") || !SDL_strcasecmp(end, ".smc")))
        snprintf(path, size, "%s/%s", folder, e->d_name), found = IsRom(path);
    }
    if (dir)
      closedir(dir);
  }
  return found;
}

// A card is media/<its name>, or media/<the player>/<its name>.
static bool FindOnCards(const char *media, int depth, char *path, int size) {
  bool found = false;
  DIR *dir = opendir(media);
  for (struct dirent *e; dir && !found && (e = readdir(dir)); ) {
    char card[600];
    snprintf(card, sizeof(card), "%s/%s", media, e->d_name);
    found = e->d_name[0] != '.' && (FindBelow(card, path, size) || (depth < 2 && FindOnCards(card, depth + 1, path, size)));
  }
  if (dir)
    closedir(dir);
  return found;
}

bool Setup_FindRom(const char *home, const char *media, char *path, int size) {
  return FindBelow(".", path, size) || (home && FindBelow(home, path, size)) || FindOnCards(media, 1, path, size);
}

static bool TakeFoundRom(void) {
  char path[900];
  return Setup_FindRom(SDL_getenv("HOME"), "/run/media", path, sizeof(path)) && !Setup_TakeRom(path);
}

static void Tell(SDL_Window *window, const char *text) { SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_INFORMATION, "Zelda3", text, window); }

// The Triforce, which the app's icon has too.
static void DrawEmblem(SDL_Renderer *renderer, int w, int h) {
  SDL_SetRenderDrawColor(renderer, 16, 20, 28, 255);
  SDL_RenderClear(renderer);
  SDL_SetRenderDrawColor(renderer, 232, 184, 72, 255);
  int side = SDL_min(w, h) / 3;
  for (int y = 0; y < 2 * side; y++) {
    int row = y % side, half = row * 4 / 7, left = w / 2 - half, top = h / 2 - side + y;
    if (y < side) {
      SDL_RenderDrawLine(renderer, left, top, left + 2 * half, top);
    } else {
      SDL_RenderDrawLine(renderer, left - side * 4 / 7, top, left - side * 4 / 7 + 2 * half, top);
      SDL_RenderDrawLine(renderer, left + side * 4 / 7, top, left + side * 4 / 7 + 2 * half, top);
    }
  }
}

static void Draw(SDL_Renderer *renderer) {
  int w, h;
  SDL_GetRendererOutputSize(renderer, &w, &h);
  DrawEmblem(renderer, w, h);
  SDL_RenderPresent(renderer);
}

// The text in lines of at most 50 letters, in the middle below the Triforce.
static void DrawText(SDL_Renderer *renderer, const char *text) {
  int w, h;
  SDL_GetRendererOutputSize(renderer, &w, &h);
  DrawEmblem(renderer, w, h * 2 / 5);
  SDL_SetRenderDrawColor(renderer, 224, 224, 224, 255);
  int dot = SDL_max(SDL_min(w / (52 * 8), h / 230), 1);
  for (int y = h * 2 / 5; *text; y += 11 * dot) {
    int n = (int)strcspn(text, "\n");
    if (n > 50) {
      for (n = 50; n && text[n] != ' '; n--) {}
      n = n ? n : 50;  // a path can have no space
    }
    for (int i = 0; i < n * 64; i++) {
      int letter = (uint8)text[i / 64] - ' ';
      if (letter >= 0 && letter < countof(kFont) && kFont[letter][i / 8 % 8] >> (i % 8) & 1)
        SDL_RenderFillRect(renderer, &(SDL_Rect) { w / 2 + (i / 64 * 8 + i % 8 - n * 4) * dot, y + i / 8 % 8 * dot, dot, dot });
    }
    text += n;
    text += *text == ' ' || *text == '\n';
  }
  SDL_RenderPresent(renderer);
}

// Steam's screen has no mouse for a message box, and nothing to drop a file from. The card or the
// file can come while this screen waits.
static bool AskOnConsole(const char *error) {
  char text[1200], *here = SDL_GetBasePath();
  snprintf(text, sizeof(text), "%s\n\nPress the STEAM button, choose Power, then Switch to Desktop. "
           "Put the file in Downloads, or in the game's folder:\n%s\nThen start the game again.\n\nB  Quit",
           error ? error : "The game needs your own copy of the ROM:\nThe Legend of Zelda: A Link to the Past (USA)", here ? here : "");
  SDL_free(here);
  SDL_Window *window;
  SDL_Renderer *renderer;
  if (SDL_Init(SDL_INIT_VIDEO | SDL_INIT_GAMECONTROLLER) != 0 ||
      SDL_CreateWindowAndRenderer(1280, 800, SDL_WINDOW_FULLSCREEN_DESKTOP, &window, &renderer) != 0)
    return false;
  SDL_ShowCursor(SDL_DISABLE);
  bool done = false, quit = false;
  while (!done && !quit) {
    DrawText(renderer, text);
    SDL_Event e;
    for (bool more = SDL_WaitEventTimeout(&e, 1000); more; more = SDL_PollEvent(&e)) {
      if (e.type == SDL_CONTROLLERDEVICEADDED)
        SDL_GameControllerOpen(e.cdevice.which);
      quit |= e.type == SDL_QUIT || (e.type == SDL_CONTROLLERBUTTONDOWN && e.cbutton.button == SDL_CONTROLLER_BUTTON_B) ||
              (e.type == SDL_KEYDOWN && e.key.keysym.sym == SDLK_ESCAPE);
    }
    done = !quit && TakeFoundRom();
  }
  SDL_Quit();
  return done;
}

void Setup_SetIcon(SDL_Window *window) {
#ifdef __linux__
  SDL_Surface *icon = SDL_CreateRGBSurfaceWithFormat(0, 128, 128, 32, SDL_PIXELFORMAT_ARGB8888);
  SDL_Renderer *renderer = SDL_CreateSoftwareRenderer(icon);
  if (renderer) {
    Draw(renderer);
    SDL_SetWindowIcon(window, icon);
    SDL_DestroyRenderer(renderer);
  }
  SDL_FreeSurface(icon);
#endif
}

bool Setup_Run(const char *path) {
  if (!Files_Exist("zelda3.ini")) {
    Tell(NULL, "The file zelda3.ini is missing. It must be beside the program, as in the download.");
    return false;
  }
  if (!path && Files_Exist(kRom))
    path = kRom;
  const char *error = path ? Setup_TakeRom(path) : NULL;
  if ((path && !error) || (Launcher_IsConsole(kConsole_Product) && TakeFoundRom()))
    return true;
  if (Launcher_IsConsole(""))
    return AskOnConsole(error);
  SDL_Window *window;
  SDL_Renderer *renderer;
  if (SDL_Init(SDL_INIT_VIDEO) != 0 || SDL_CreateWindowAndRenderer(640, 400, 0, &window, &renderer) != 0) {
    fprintf(stderr, "Put your ROM in this folder with the name %s. %s\n", kRom, error ? error : "");
    return false;
  }
  static const char kAsk[] = "Drop your ROM on this window";
  SDL_SetWindowTitle(window, kAsk);
  Setup_SetIcon(window);
  Draw(renderer);
  Tell(window, error ? error : "The game needs your own copy of the ROM:\nThe Legend of Zelda: A Link to the Past (USA)\n\n"
       "Drop the file on the window behind this message. Or put it beside the program with the name zelda3.sfc and start the game again.");
  bool done = false;
  for (SDL_Event e; !done && SDL_WaitEvent(&e) && e.type != SDL_QUIT; Draw(renderer)) {
    if (e.type != SDL_DROPFILE)
      continue;
    SDL_SetWindowTitle(window, "Building the game data...");
    error = Setup_TakeRom(e.drop.file);
    SDL_free(e.drop.file);
    done = !error;
    SDL_SetWindowTitle(window, kAsk);
    if (error)
      Tell(window, error);
  }
  SDL_Quit();
  return done;
}
