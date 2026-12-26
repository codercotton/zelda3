// The Windows and Linux game from its first start: the ROM setup (pc/setup.c), then the game's
// own main loop (src/main.c) with the settings screen over it. No window shows.
// tools/tests/pc.sh runs it, in an empty folder that has only zelda3.ini.
//
// usage: pc_run <the US ROM> <the right zelda3_assets.dat> sdl|gl
#define ZELDA3_PC
#include <SDL.h>
#include "src/modern.h"
#include "src/variables.h"
#include "third_party/gl_core/gl_core_3_1.h"
#include "pc/screen.h"
#include "pc/settings.h"
#include "pc/setup.h"

static int g_failed;
static bool g_gl;

static void Check(bool ok, const char *name) {
  printf("%s  %s\n", ok ? "ok    " : "FAILED", name);
  g_failed += !ok;
}

// ---- The script. It runs in the main loop, once for each frame, and when the screen opens.

static int g_frames, g_opened, g_starts, g_frame_at_open, g_step_frames;

static void Key(SDL_Keycode sym, bool down) {
  SDL_Event e = { .key = { .type = down ? SDL_KEYDOWN : SDL_KEYUP, .state = down, .keysym = { .sym = sym } } };
  SDL_PushEvent(&e);
}
static void Tap(SDL_Keycode sym) { Key(sym, true), Key(sym, false); }
static void Stick(int button, bool down) {
  SDL_Event e = { .cbutton = { .type = down ? SDL_CONTROLLERBUTTONDOWN : SDL_CONTROLLERBUTTONUP, .button = button, .state = down } };
  SDL_PushEvent(&e);
}

static void EachFrame(void);
static void ScreenOpens(void);

#define CompanionApi_Poll() (CompanionApi_Poll(), EachFrame())
#define PcScreen_Run(...) (ScreenOpens(), PcScreen_Run(__VA_ARGS__))
#define SDL_CreateWindow(title, x, y, w, h, flags) SDL_CreateWindow(title, x, y, w, h, (flags) | SDL_WINDOW_HIDDEN)
#include "tools/main_copy.inc"

static void ScreenOpens(void) {
  g_opened++;
  g_frame_at_open = frame_counter;
  // Up was down when the screen opened, and goes up under it.
  Key(SDLK_UP, false);
  if (g_opened == 1) {           // no change
    Tap(SDLK_ESCAPE);
  } else if (g_opened == 2) {    // the orchestral music
    for (int i = 0; i < 4; i++)
      Tap(SDLK_DOWN);
    Tap(SDLK_RETURN), Tap(SDLK_ESCAPE);
  } else {                       // Classic widescreen, and then the window's close button
    SDL_Event quit = { SDL_QUIT };
    Tap(SDLK_DOWN), Tap(SDLK_RETURN), SDL_PushEvent(&quit);
  }
}

// The player presses a key for 3 frames.
static SDL_Keycode g_pressed;
static void Press(SDL_Keycode sym) { Key(g_pressed = sym, true); }

static void EachFrame(void) {
  static int step;
  if (++g_frames > 2000) {
    Check(false, "the script ends");
    exit(1);
  }
  if (++g_step_frames == 3 && g_pressed)
    Key(g_pressed, false), g_pressed = 0;
  if (g_step_frames < 30)
    return;
  g_step_frames = 0;
  switch (step++) {
  case 0:
    HandleCommand(kKeys_LoadRef + 0, true);  // Link in the game, not a title screen
    break;
  case 1:
    Check(g_opened == 0 && main_module_index == 7 && enhanced_features1 != 0, "the game runs in the Modern style");
    if (g_gl) {
      // The window is 600 x 600 and the frame is wide: the bars are as high above it as below.
      int at[4], w, h;
      glGetIntegerv(GL_VIEWPORT, at);
      SDL_GL_GetDrawableSize(g_window, &w, &h);
      Check(at[3] < h && abs(h - at[3] - 2 * at[1]) <= 1, "OpenGL draws the picture in the middle of a high window");
    }
    Key(SDLK_UP, true), Tap(SDLK_ESCAPE);
    break;
  case 2:
    Check(g_opened == 1 && g_starts == 1, "Escape opens the settings, and with no change the game goes on");
    Check(g_input1_state == 0, "a key that goes up under the screen is not held");
    Press(SDLK_RETURN);  // Start
    break;
  case 3:
    Check(detailmap_state == kDetailedMap_Menu, "Start opens the start menu");
    Press(SDLK_UP);
    break;
  case 4: Press(SDLK_LEFT); break;
  case 5: Press(SDLK_x); break;  // A
  case 6: {
    // The menu's picture has the size of the settings screen's. OpenGL has a new texture after
    // the new start, also for a picture of the same size.
    Check(g_opened == 2 && g_starts == 2, "the start menu's Settings entry opens them, and after a change the game starts again");
    Check((uint8)(frame_counter - g_frame_at_open) < 40 && detailmap_state == kDetailedMap_Menu, "it goes on at the same frame, in the menu");
    Check(g_config.enable_msu && (g_win_flags & SDL_WINDOW_RESIZABLE), "it has the new settings");
    if (g_gl) {
      int w = 0;
      glGetTexLevelParameteriv(GL_TEXTURE_2D, 0, GL_TEXTURE_WIDTH, &w);
      Check(w >= 256, "OpenGL has a picture after the new start");
    }
    Press(SDLK_RETURN);
    break;
  }
  case 7:
    Stick(SDL_CONTROLLER_BUTTON_LEFTSTICK, true), Stick(SDL_CONTROLLER_BUTTON_RIGHTSTICK, true);
    break;
  case 8:
    Check(false, "both sticks open them too, and the close button ends the game");
    exit(1);
  }
}

// ---- The setup

static bool SameFile(const char *a, const char *b) {
  size_t n = 0, m = 0;
  uint8 *x = ReadWholeFile(a, &n), *y = ReadWholeFile(b, &m);
  bool same = x && y && n == m && !memcmp(x, y, n);
  free(x), free(y);
  return same;
}

static bool Exists(const char *path) {
  FILE *f = fopen(path, "rb");
  if (f)
    fclose(f);
  return f != NULL;
}

// The setup's messages come here and not to the screen (tools/tests/pc.sh renames this one). The player does the next thing of the list.
static const char *const *g_player;
static char g_message[1024];
int SDLCALL SDL_ShowSimpleMessageBox(Uint32 flags, const char *title, const char *message, SDL_Window *window) {
  snprintf(g_message, sizeof(g_message), "%s", message);
  SDL_Surface *picture = SDL_CreateRGBSurfaceWithFormat(0, 640, 400, 32, SDL_PIXELFORMAT_ARGB8888);
  if (window && SDL_RenderReadPixels(SDL_GetRenderer(window), NULL, picture->format->format, picture->pixels, picture->pitch) == 0)
    SDL_SaveBMP(picture, "setup.bmp");
  SDL_FreeSurface(picture);
  SDL_Event e = { SDL_QUIT };
  if (g_player && *g_player)
    e.drop.type = SDL_DROPFILE, e.drop.file = SDL_strdup(*g_player++);
  SDL_PushEvent(&e);
  return 0;
}

static void CheckSetup(const char *rom, const char *assets) {
  Check(Setup_TakeRom("zelda3.ini") != NULL && !Exists("zelda3.sfc") && !Exists("zelda3_assets.dat") && !Exists("zelda3.user.ini"),
        "a wrong file gives a message and changes nothing");
  Check(Setup_TakeRom("nothing.sfc") != NULL, "a missing file gives a message");
  // The ROM with a copier header of 512 bytes.
  size_t size;
  uint8 *data = ReadWholeFile(rom, &size), *header = calloc(1, 512);
  FILE *f = fopen("copy.smc", "wb");
  fwrite(header, 1, 512, f), fwrite(data, 1, size, f), fclose(f);
  free(data), free(header);
  Check(!Setup_Run(NULL) && strstr(g_message, "A Link to the Past (USA)") && !Exists("zelda3_assets.dat"), "it asks for the ROM, and the player can quit");
  g_player = (const char *const[]) { "zelda3.ini", "copy.smc", NULL };
  Check(Setup_Run(NULL) && strstr(g_message, "not the US ROM") && Exists("zelda3_assets.dat"), "a wrong file gets a message, and the next one can be right");
  remove("zelda3_assets.dat"), remove("zelda3.user.ini");
  Check(Setup_Run(NULL) && Exists("zelda3_assets.dat"), "a ROM that is in the folder needs no question");
  remove("zelda3_assets.dat"), remove("zelda3.sfc"), remove("zelda3.user.ini");
  Check(Setup_TakeRom("copy.smc") == NULL && SameFile("zelda3_assets.dat", assets), "the ROM gives the right game data");
  Check(Exists("zelda3.sfc") && !Exists("zelda3.sfc.part"), "the ROM is in the folder");
  Settings_Load();
  Check(Settings_Style() == kStyle_Modern && !strcmp(Settings_Get(Settings_Find("Graphics", "Fullscreen")), "1"),
        "the first settings are the Modern style and full screen");
}

int main(int argc, char **argv) {
  setvbuf(stdout, NULL, _IONBF, 0);
  g_gl = !strcmp(argv[3], "gl");
  SDL_setenv("SDL_VIDEODRIVER", "dummy", 1);
  CheckSetup(argv[1], argv[2]);

  // No sound and no full screen for the check.
  Settings_Set(Settings_Find("Graphics", "Fullscreen"), "0");
  Settings_Set(Settings_Find("Sound", "EnableAudio"), "0");
  Settings_Set(Settings_Find("Graphics", "OutputMethod"), g_gl ? "OpenGL" : "SDL-Software");
  Settings_Set(Settings_Find("Graphics", "WindowSize"), "600x600");
  if (g_gl)
    unsetenv("SDL_VIDEODRIVER");
  char *args[] = { "zelda3", NULL };
  int result;
  do {
    SDL_SetHint(SDL_HINT_MAC_BACKGROUND_APP, "1");
    g_starts++;
    result = zelda3_sdl_main(1, args);
  } while (Zelda3_StartsAgain());
  Check(result == 0 && g_opened == 3 && g_starts == 2, "both sticks open them too, and the close button ends the game, also after a change");
  Settings_Load();
  Check(Settings_Style() == 1, "that change is in the file");
  printf(g_failed ? "FAILED: %d\n" : "All checks passed.\n", g_failed);
  return g_failed != 0;
}
