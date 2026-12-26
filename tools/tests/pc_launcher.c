// What the launchers of Windows and Linux share (pc/launcher/core.c). No window shows.
// tools/tests/pc.sh runs it, in a folder that has only zelda3.ini.
#include "tools/main_copy.inc"
#include "pc/launcher/console.h"
#include "pc/launcher/core.h"
#include "pc/pages.h"
#include "pc/settings.h"

static int g_failed;

static void Check(bool ok, const char *name) {
  printf("%s  %s\n", ok ? "ok    " : "FAILED", name);
  g_failed += !ok;
}

int SDLCALL SDL_ShowSimpleMessageBox(Uint32 flags, const char *title, const char *message, SDL_Window *window) { return 0; }

// The file that names the device on Linux.
static bool IsConsole(const char *product) {
  SDL_RWops *f = SDL_RWFromFile("product", "wb");
  SDL_RWwrite(f, product, 1, strlen(product));
  SDL_RWclose(f);
  return Launcher_IsConsole("product");
}

// What getenv answers. SDL_setenv changes another copy on Windows.
#ifdef _WIN32
#define SetEnv(name, value) _putenv_s(name, value)
#else
#define SetEnv(name, value) setenv(name, value, 1)
#endif

// The keys go down and up as the system says it: the code, the letter, the modifiers held then.
static bool Key(int code, int letter, int mods, const char *item) {
  return Launcher_TakeKey(code, letter, mods, true) == kKey_Taken && !strcmp(Launcher_KeyItem(), item);
}

static bool Presses(const char *name, SDL_Event e) {
  SDL_PushEvent(&e);
  const char *press = Launcher_PadPress();
  return name ? press && !strcmp(press, name) : !press || !*press;
}
#define BUTTON(b) (SDL_Event) { .cbutton = { .type = SDL_CONTROLLERBUTTONDOWN, .button = b } }
#define AXIS(a, v) (SDL_Event) { .caxis = { .type = SDL_CONTROLLERAXISMOTION, .axis = a, .value = v } }

int main(int argc, char **argv) {
  setvbuf(stdout, NULL, _IONBF, 0);
  SetEnv("SteamDeck", "0"), SetEnv("SteamGamepadUI", "");
  Check(!IsConsole("HP Pavilion\n") && !Launcher_IsConsole("nothing"), "a PC has the launcher, with Steam too");
  Check(IsConsole("Jupiter\n") && IsConsole("Galileo\n"), "a Steam Deck goes to the game, also from its desktop");
  SetEnv("SteamDeck", "1");
  Check(IsConsole("HP Pavilion\n"), "so does the Windows program on a Steam Deck");
  SetEnv("SteamDeck", "0"), SetEnv("SteamGamepadUI", "1");
  Check(IsConsole("HP Pavilion\n"), "and Steam's screen for a controller");

  Settings_Load();
  Settings_WriteFirst();
  Check(!strcmp(Launcher_Summary(), "Widescreen 16:9 \u00b7 Full screen \u00b7 Autosave on"), "the summary of the first settings");
  Settings_ApplyStyle(2);
  Settings_Set(Settings_Find("Graphics", "Fullscreen"), "0");
  Check(!strcmp(Launcher_Summary(), "Original 4:3 \u00b7 Windowed \u00b7 Autosave off"), "the summary of Classic in a window");

  // Every setting is on one page, and no page has more rows than its place holds.
  static PageRow rows[kPage_MaxRows * 4];
  static bool seen[200];
  int most = 0, settings = 0;
  for (int page = 1; page < kPage_Count; page++) {
    int n = Pages_Rows(page, rows);
    most = IntMax(most, n);
    for (int i = 0; i < n; i++)
      settings += !seen[rows[i].id], seen[rows[i].id] = true;
  }
  Check(settings == kSettingsCount && most <= kPage_MaxRows && Pages_Rows(kPage_Main, rows) == 0, "the pages have every setting");
  int music = Settings_Find("Sound", "MSUVolume"), autosave = Settings_Find("General", "Autosave");
  Settings_Set(music, "20%"), Settings_Set(autosave, "1");
  Pages_Reset(kPage_Sound);
  Check(!strcmp(Settings_Get(music), "100%") && Settings_IsOn(autosave), "a page gets its defaults, and the others stay");

  Check(Key(36, 'j', 0, "j") && Key(57, ' ', 0, "Space") && Key(28, '\r', 0, "Return") && Key(108, 0, 0, "Down"), "a key has the game's name");
  Check(Key(79, 0, 0, "Keypad 1") && Key(79, '1', 0, "Keypad 1") && Key(96, '\r', 0, "Keypad Enter") && Key(2, '1', 0, "1"), "the number keys at the side are others, with Num Lock on or off");
  Check(Key(63, 0, kKey_Shift | kKey_Ctrl, "Shift+Ctrl+F5") && Key(13, '=', kKey_Super, "Cmd+=") && Key(1, 27, kKey_Alt, "Alt+Escape"), "a combination");
  Check(Launcher_TakeKey(54, 0, 0, true) == kKey_Waits && Launcher_TakeKey(54, 0, kKey_Shift, false) == kKey_Taken && !strcmp(Launcher_KeyItem(), "Right Shift"), "a modifier alone");
  Check(Launcher_TakeKey(29, 0, 0, true) == kKey_Waits && Key(46, 'c', kKey_Ctrl, "Ctrl+c") && Launcher_TakeKey(29, 0, kKey_Ctrl, false) == kKey_Waits, "a modifier that began a combination is no key");
  Check(Launcher_TakeKey(1, 27, 0, true) == kKey_Cancels && Launcher_TakeKey(51, ',', 0, true) == kKey_Refused && Launcher_TakeKey(4, '#', 0, true) == kKey_Refused && Launcher_TakeKey(240, 0, 0, true) == kKey_Refused, "Escape cancels, and the file cannot hold a comma");

  Launcher_OpenPads();
  while (SDL_PollEvent(&(SDL_Event) { 0 })) {}
  Check(Presses("A", BUTTON(SDL_CONTROLLER_BUTTON_A)) && Presses("L3", BUTTON(SDL_CONTROLLER_BUTTON_LEFTSTICK)) &&
        Presses("DpadRight", BUTTON(SDL_CONTROLLER_BUTTON_DPAD_RIGHT)), "a press has the game's name of the button");
  Check(Presses("L2", AXIS(SDL_CONTROLLER_AXIS_TRIGGERLEFT, 30000)) && Presses("R2", AXIS(SDL_CONTROLLER_AXIS_TRIGGERRIGHT, 30000)) &&
        Presses(NULL, AXIS(SDL_CONTROLLER_AXIS_TRIGGERLEFT, 9000)) && Presses(NULL, AXIS(SDL_CONTROLLER_AXIS_LEFTX, 30000)), "the triggers are buttons, and the stick is none");
  Launcher_ClosePads();

  printf(g_failed ? "FAILED: %d\n" : "All checks passed.\n", g_failed);
  return g_failed != 0;
}
