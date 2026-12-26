#include "core.h"
#include <SDL.h>
#include <stdio.h>
#include <string.h>
#include "pc/names.h"
#include "pc/settings.h"

const char *Launcher_Summary(void) {
  static char text[100];
  const char *ratio = kAspectRatios[Settings_Ratio()];
  bool window = !strcmp(Settings_Get(Settings_Find("Graphics", "Fullscreen")), "0");
  snprintf(text, sizeof(text), "%s %s \u00b7 %s \u00b7 Autosave %s", Settings_Ratio() ? "Widescreen" : "Original", ratio,
           window ? "Windowed" : "Full screen", Settings_IsOn(Settings_Find("General", "Autosave")) ? "on" : "off");
  return text;
}

static char g_item[64];
static int g_modifier;  // the code of a modifier that is down alone

int Launcher_TakeKey(int code, int letter, int mods, bool down) {
  // The keys that type nothing, or whose letter another key has too.
  static const int kCodes[][2] = {
    { 1, SDLK_ESCAPE }, { 14, SDLK_BACKSPACE }, { 15, SDLK_TAB }, { 28, SDLK_RETURN },
    { 29, SDLK_LCTRL }, { 42, SDLK_LSHIFT }, { 54, SDLK_RSHIFT }, { 55, SDLK_KP_MULTIPLY },
    { 56, SDLK_LALT }, { 58, SDLK_CAPSLOCK }, { 59, SDLK_F1 }, { 60, SDLK_F2 },
    { 61, SDLK_F3 }, { 62, SDLK_F4 }, { 63, SDLK_F5 }, { 64, SDLK_F6 },
    { 65, SDLK_F7 }, { 66, SDLK_F8 }, { 67, SDLK_F9 }, { 68, SDLK_F10 },
    { 69, SDLK_NUMLOCKCLEAR }, { 70, SDLK_SCROLLLOCK }, { 71, SDLK_KP_7 }, { 72, SDLK_KP_8 },
    { 73, SDLK_KP_9 }, { 74, SDLK_KP_MINUS }, { 75, SDLK_KP_4 }, { 76, SDLK_KP_5 },
    { 77, SDLK_KP_6 }, { 78, SDLK_KP_PLUS }, { 79, SDLK_KP_1 }, { 80, SDLK_KP_2 },
    { 81, SDLK_KP_3 }, { 82, SDLK_KP_0 }, { 83, SDLK_KP_PERIOD }, { 87, SDLK_F11 },
    { 88, SDLK_F12 }, { 96, SDLK_KP_ENTER }, { 97, SDLK_RCTRL }, { 98, SDLK_KP_DIVIDE },
    { 99, SDLK_PRINTSCREEN }, { 100, SDLK_RALT }, { 102, SDLK_HOME }, { 103, SDLK_UP },
    { 104, SDLK_PAGEUP }, { 105, SDLK_LEFT }, { 106, SDLK_RIGHT }, { 107, SDLK_END },
    { 108, SDLK_DOWN }, { 109, SDLK_PAGEDOWN }, { 110, SDLK_INSERT }, { 111, SDLK_DELETE },
    { 119, SDLK_PAUSE }, { 125, SDLK_LGUI }, { 126, SDLK_RGUI }, { 127, SDLK_APPLICATION },
  };
  SDL_Keycode key = letter;
  for (int i = 0; i < countof(kCodes); i++)
    if (kCodes[i][0] == code)
      key = kCodes[i][1];
  bool modifier = key >= SDLK_LCTRL && key <= SDLK_RGUI;
  if (!down && (!modifier || g_modifier != code))
    return kKey_Waits;
  g_modifier = down && modifier ? code : 0;
  if (g_modifier)
    return kKey_Waits;
  if (key == SDLK_ESCAPE && !mods)
    return kKey_Cancels;
  int mod = (mods & kKey_Shift ? KMOD_SHIFT : 0) | (mods & kKey_Ctrl ? KMOD_CTRL : 0) | (mods & kKey_Alt ? KMOD_ALT : 0) | (mods & kKey_Super ? KMOD_GUI : 0);
  return Names_Key(key, modifier ? 0 : mod, g_item, sizeof(g_item)) ? kKey_Taken : kKey_Refused;
}

const char *Launcher_KeyItem(void) { return g_item; }

void Launcher_OpenPads(void) {
  // Else SDL2 takes SIGTERM, and it no longer ends the launcher.
  SDL_SetHint(SDL_HINT_NO_SIGNAL_HANDLERS, "1");
  // The window is not SDL2's, so to SDL2 the launcher is never in front.
  SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");
  // A button's name is its place, as in the game (pc/main.c).
  SDL_SetHint(SDL_HINT_GAMECONTROLLER_USE_BUTTON_LABELS, "0");
  SDL_Init(SDL_INIT_GAMECONTROLLER);
}

const char *Launcher_PadPress(void) {
  const char *press = NULL;
  for (SDL_Event e; SDL_PollEvent(&e); ) {
    if (e.type == SDL_CONTROLLERDEVICEADDED)
      SDL_GameControllerOpen(e.cdevice.which);
    else if (e.type == SDL_CONTROLLERBUTTONDOWN)
      press = Names_Button(e.cbutton.button);
    else if (e.type == SDL_CONTROLLERAXISMOTION && e.caxis.axis >= SDL_CONTROLLER_AXIS_TRIGGERLEFT && e.caxis.value >= 16000)
      press = e.caxis.axis == SDL_CONTROLLER_AXIS_TRIGGERLEFT ? "L2" : "R2";
  }
  for (int i = 0; i < SDL_NumJoysticks() && !press; i++)
    if (SDL_IsGameController(i))
      press = "";
  return press;
}

const char *Launcher_ButtonLabel(const char *button) { return Names_ButtonLabel(button); }

void Launcher_ClosePads(void) { SDL_QuitSubSystem(SDL_INIT_GAMECONTROLLER); }
