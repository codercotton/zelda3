// The settings screen of Windows and Linux (pc/screen.c): plays keys, controller buttons and the
// mouse as SDL events, with no window, and reads the settings file. tools/tests/pc.sh runs it.
//
// usage: pc_screen <folder for the pictures>    (in a game folder with zelda3_assets.dat)
#include "tools/main_copy.inc"
#include "pc/screen.h"
#include "pc/settings.h"

// The setup is in the program too, but nothing here calls it (tools/tests/pc.sh renames this one).
int SDLCALL SDL_ShowSimpleMessageBox(Uint32 flags, const char *title, const char *message, SDL_Window *window) { return 0; }

static int g_failed;

static void Check(bool ok, const char *name) {
  printf("%s  %s\n", ok ? "ok    " : "FAILED", name);
  g_failed += !ok;
}

static void Key(SDL_Keycode sym, int mod) {
  SDL_Event e = { .key = { .type = SDL_KEYDOWN, .state = SDL_PRESSED, .keysym = { .sym = sym, .mod = mod } } };
  PcScreen_Event(&e, 0, 0);
  e.type = SDL_KEYUP;
  PcScreen_Event(&e, 0, 0);
}
static void Press(SDL_Keycode sym) { Key(sym, 0); }

static void Pad(int button) {
  SDL_Event e = { .cbutton = { .type = SDL_CONTROLLERBUTTONDOWN, .button = button, .state = SDL_PRESSED } };
  PcScreen_Event(&e, 0, 0);
  e.type = SDL_CONTROLLERBUTTONUP;
  PcScreen_Event(&e, 0, 0);
}

static void Axis(int axis, int value) {
  SDL_Event e = { .caxis = { .type = SDL_CONTROLLERAXISMOTION, .axis = axis, .value = value } };
  PcScreen_Event(&e, 0, 0);
}

static void Mouse(int type, int button, int x, int y) {
  SDL_Event e = { .type = type };
  if (type != SDL_MOUSEMOTION)
    e.button.button = button;
  PcScreen_Event(&e, x, y);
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

// Moves the cursor down to the next row with this label.
static void Go(const char *label) {
  for (int i = 0; i < 100; i++) {
    Press(SDLK_DOWN);
    if (On(label))
      return;
  }
  char name[128];
  snprintf(name, sizeof(name), "there is a row \"%s\"", label);
  Check(false, name);
}

// Opens the screen from the start, on a page.
static void Open(const char *page) {
  while (PcScreen_IsOpen())
    Press(SDLK_ESCAPE);
  PcScreen_Open();
  if (page) {
    Go("Quit");  // the last row, so the page's row and not the style of the same name comes next
    for (int i = 0; i < 100 && !On(page); i++)
      Press(SDLK_UP);
    Press(SDLK_RETURN);
  }
}

static const char *Get(const char *section, const char *key) { return Settings_Get(Settings_Find(section, key)); }
static bool Is(const char *section, const char *key, const char *value) { return !strcmp(Get(section, key), value); }

static int g_width = 1592;
static uint32 *Draw(void) {
  int h = 896;
  uint32 *px = calloc(g_width * h, 4);
  DmapCanvas cv = { px, g_width, g_width, h, 0, 0, g_width, h };
  PcScreen_Draw(&cv);
  return px;
}

static void Picture(const char *folder, const char *name) {
  char path[1024];
  snprintf(path, sizeof(path), "%s/%s.bmp", folder, name);
  uint32 *px = Draw();
  SDL_Surface *s = SDL_CreateRGBSurfaceFrom(px, g_width, 896, 32, g_width * 4, 0xff0000, 0xff00, 0xff, 0);
  SDL_SaveBMP(s, path);
  SDL_FreeSurface(s);
  free(px);
}

// Draws the page with the cursor on each row, in a wide frame and in a 4:3 one.
static void DrawAll(const char *page) {
  int bottom = 0, rows = 0;
  char first[128], value[256], name[256];
  Open(page);
  Go("Back");
  snprintf(first, sizeof(first), "%s", PcScreen_Row(value, sizeof(value)));
  do {
    for (g_width = 1024; g_width <= 1592; g_width += 568) {
      free(Draw());
      bottom = IntMax(bottom, PcScreen_HelpBottom());
    }
    g_width = 1592;
    Press(SDLK_DOWN);
  } while (++rows < 100 && !On(first));
  snprintf(name, sizeof(name), "%s: %d rows, and each help text fits (it ends at %d)", page, rows, bottom);
  Check(rows > 2 && rows < 100 && bottom > 0 && bottom <= 896 - kDmap_Bottom, name);
}

int main(int argc, char **argv) {
  setvbuf(stdout, NULL, _IONBF, 0);
  const char *pictures = argv[1];
  SDL_Init(0);
  remove("zelda3.user.ini");
  Settings_Load();
  Settings_WriteFirst();
  ParseConfigFile(NULL);
  LoadAssets();
  ZeldaInitialize();
  ZeldaSetLanguage(NULL);

  int x = 400, below = 600;
  PcScreen_FromWindow(800, 800, 1600, 800, false, &x, &below);
  bool bars = x == 800 && below == 800;
  x = 400, below = 600;
  PcScreen_FromWindow(800, 800, 1600, 800, true, &x, &below);
  Check(bars && x == 800 && below == 600, "a place in the window is a place in the frame, with bars and stretched");

  Open(NULL);
  Check(PcScreen_IsOpen() && On("Modern") && Shows("*"), "it opens on the style in use");
  Picture(pictures, "main");
  Go("Classic");
  Press(SDLK_RETURN);
  Check(Settings_Style() == 2 && Shows("*"), "Return chooses a style");
  Press(SDLK_UP), Press(SDLK_UP);
  Pad(SDL_CONTROLLER_BUTTON_A);
  Check(Settings_Style() == kStyle_Modern, "A on a controller chooses too");
  Pad(SDL_CONTROLLER_BUTTON_B);
  Check(!PcScreen_IsOpen(), "B closes the screen");

  Open("Modern features");
  Picture(pictures, "modern");
  Go("Jump");
  Check(Shows("On"), "the page shows a feature's state");
  Press(SDLK_RETURN);
  Check(Is("Features", "Jump", "0") && Shows("Off"), "Return turns a feature off");
  Go("Jump attack");
  Press(SDLK_RETURN);
  Check(Is("Features", "JumpAttack", "1"), "a feature that misses what it needs does not change");
  Picture(pictures, "needs");
  Pad(SDL_CONTROLLER_BUTTON_DPAD_UP);
  Pad(SDL_CONTROLLER_BUTTON_DPAD_RIGHT);
  Check(Is("Features", "Jump", "1"), "right on the d-pad turns it on");
  Pad(SDL_CONTROLLER_BUTTON_DPAD_RIGHT);
  Check(Is("Features", "Jump", "1"), "right again leaves it on");
  Axis(SDL_CONTROLLER_AXIS_LEFTY, 30000);
  bool moved = On("Jump attack");
  Axis(SDL_CONTROLLER_AXIS_LEFTY, 31000);
  Check(moved && On("Jump attack"), "the stick moves one row for each push");
  Axis(SDL_CONTROLLER_AXIS_LEFTY, 0);
  Press(SDLK_ESCAPE);
  Check(PcScreen_IsOpen() && On("Modern features"), "Escape goes back to the row of the page");
  Press(SDLK_ESCAPE);
  Check(!PcScreen_IsOpen(), "Escape closes the first page");

  Open("Modern features");
  Go("Targeting type");
  Check(Shows("Hold"), "a choice shows its label");
  Press(SDLK_RIGHT);
  Check(Is("Features", "LockOnToggle", "1") && Shows("Toggle"), "right takes the next choice");
  Go("Zoom out");
  Check(Shows("150%"), "the zoom");
  Open("Sound");
  Go("MSU volume");
  Press(SDLK_RIGHT);
  Check(Is("Sound", "MSUVolume", "100%"), "a volume ends at 100%");
  Press(SDLK_LEFT), Press(SDLK_LEFT);
  Check(Is("Sound", "MSUVolume", "90%"), "left takes 5% away");
  Go("Reset this page");
  Press(SDLK_RETURN);
  Check(Is("Sound", "MSUVolume", "100%"), "a page goes back to the defaults");
  Open("Graphics");
  Go("Window scale");
  Press(SDLK_LEFT);
  Check(Is("Graphics", "WindowScale", "2"), "a number goes down by one");
  Open("General");
  Go("Aspect ratio");
  Check(Shows("16:9"), "the aspect ratio");
  Press(SDLK_RIGHT);
  Check(Is("General", "ExtendedAspectRatio", "16:10"), "the next aspect ratio");

  Open("Sound");
  Go("MSU file prefix");
  Press(SDLK_RETURN);
  for (int i = 0; i < 100; i++)
    Press(SDLK_BACKSPACE);
  SDL_Event text = { .text = { .type = SDL_TEXTINPUT, .text = "music/z" } };
  PcScreen_Event(&text, 0, 0);
  Press(SDLK_RETURN);
  Check(Is("Sound", "MSUPath", "music/z"), "a text is typed");
  Press(SDLK_RETURN);
  PcScreen_Event(&text, 0, 0);
  Press(SDLK_ESCAPE);
  Check(Is("Sound", "MSUPath", "music/z") && PcScreen_IsOpen(), "Escape leaves the text as it was");

  Open("Keyboard");
  Go("Turbo");
  Press(SDLK_RETURN);
  Check(Shows("Press a key..."), "a key row waits for a key");
  Press(SDLK_F9);
  Check(Is("KeyMap", "Turbo", "F9") && Shows("F9"), "the next key is the new one");
  Press(SDLK_RETURN);
  Key(SDLK_x, KMOD_LCTRL);
  Check(Is("KeyMap", "Turbo", "Ctrl+x"), "a key with Ctrl");
  Press(SDLK_RETURN);
  Press(SDLK_RSHIFT);
  Check(Is("KeyMap", "Turbo", "Right Shift"), "a key that is only Shift, when it goes up");
  Press(SDLK_RETURN);
  Press(SDLK_ESCAPE);
  Check(Is("KeyMap", "Turbo", "Right Shift") && PcScreen_IsOpen(), "Escape keeps the key");
  Press(SDLK_DELETE);
  Check(Is("KeyMap", "Turbo", ""), "Delete takes the key away");
  Go("Zoom in");
  Check(Shows("Ctrl+="), "the zoom keys have Ctrl");
  Picture(pictures, "keyboard");

  Open("Controller buttons");
  Go("A");
  Check(Shows("B"), "the game's A is the right button");
  Pad(SDL_CONTROLLER_BUTTON_A);
  Check(Shows("Press a button..."), "a button row waits for a button");
  Pad(SDL_CONTROLLER_BUTTON_Y);
  char item[32];
  Settings_GetItem(Settings_Find("GamepadMap", "Controls"), 8, item, sizeof(item));
  Check(Shows("Y") && !strcmp(item, "B"), "the button changes places with the row that had it");
  Press(SDLK_RETURN);
  Axis(SDL_CONTROLLER_AXIS_TRIGGERLEFT, 30000);
  Axis(SDL_CONTROLLER_AXIS_TRIGGERLEFT, 0);
  Check(Shows("Left trigger (L2)"), "a trigger is a button too");

  // A sprite and a track, dropped on the window as files. They hold nobody's work.
  uint8 *sprite = calloc(1, 29 + 0x7000 + 124);
  memcpy(sprite, "ZSPR\1", 5);
  FILE *f = fopen("Nobody.zspr", "wb");
  fwrite(sprite, 1, 29 + 0x7000 + 124, f), fclose(f), free(sprite);
  f = fopen("silence-2.pcm", "wb");
  fwrite("MSU1\0\0\0\0", 1, 8, f), fclose(f);
  Open(NULL);
  const char *files[] = { "Nobody.zspr", "silence-2.pcm", "zelda3.ini" };
  for (int i = 0; i < countof(files); i++) {
    SDL_Event drop = { .drop = { .type = SDL_DROPFILE, .file = SDL_strdup(files[i]) } };
    PcScreen_Event(&drop, 0, 0);
    if (i == 0)
      Check(Is("Graphics", "LinkGraphics", "sprites/Nobody.zspr"), "a sprite that is dropped on the window is Link's look");
    if (i == 1) {
      f = fopen("music/z2.pcm", "rb");  // the prefix that was typed above
      Check(f != NULL, "a track that is dropped on the window goes to the music");
      if (f) fclose(f);
    }
  }
  Go("Link's look");
  Check(Shows("Nobody"), "the row shows the sprite");
  Press(SDLK_LEFT);
  Check(Is("Graphics", "LinkGraphics", "") && Shows("Link"), "left goes back to Link");
  Go("Orchestral music");
  Press(SDLK_RETURN);
  Check(Is("Sound", "EnableMSU", "true") && Is("Sound", "AudioFreq", "44100") && Shows("On"), "the music switch takes the form of the tracks");

  // The mouse: the second row of the first page is Classic widescreen.
  Open(NULL);
  Picture(pictures, "mouse");
  int y = 0;
  for (; y < 896 && !On("Classic widescreen"); y += 4)
    Mouse(SDL_MOUSEMOTION, 0, 200, y);
  Mouse(SDL_MOUSEBUTTONDOWN, SDL_BUTTON_LEFT, 200, y);
  Check(Settings_Style() == 1, "the mouse chooses the row under it");
  Mouse(SDL_MOUSEBUTTONDOWN, SDL_BUTTON_RIGHT, 200, y);
  Check(!PcScreen_IsOpen(), "the right button goes back");

  Settings_ApplyStyle(kStyle_Modern);
  Settings_SetRatio(1);  // a style keeps the wide picture that the player chose
  Open("General");
  Go("Show 240 lines");
  Press(SDLK_RETURN);
  Go("Original sprite behavior");
  Press(SDLK_RETURN);
  Check(Is("General", "ExtendedAspectRatio", "extend_y, 16:9, unchanged_sprites"), "the options of the aspect ratio");
  Go("Aspect ratio");
  Press(SDLK_LEFT);
  Check(Is("General", "ExtendedAspectRatio", "extend_y, 4:3"), "4:3 has no options for a wide picture");
  Press(SDLK_DELETE);
  Check(!Settings_IsModified(Settings_Find("General", "ExtendedAspectRatio")), "Delete gives one setting its default");
  Settings_ApplyStyle(kStyle_Modern);

  const char *const pages[] = { "Modern features", "General", "Graphics", "Sound", "Features", "Keyboard", "Controller buttons" };
  for (int i = 0; i < countof(pages); i++)
    DrawAll(pages[i]);

  printf(g_failed ? "FAILED: %d\n" : "All checks passed.\n", g_failed);
  return g_failed != 0;
}
