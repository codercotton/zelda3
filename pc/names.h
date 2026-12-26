// The keys and the controller buttons by the game's names, for the settings screen and the launchers.
#ifndef ZELDA3_PC_NAMES_H_
#define ZELDA3_PC_NAMES_H_

#include <SDL.h>
#include <stdio.h>
#include <string.h>
#include "settings.h"

// A key with the modifiers that are held, for example "Shift+Ctrl+F5". False when the settings
// file cannot hold the key.
static inline bool Names_Key(SDL_Keycode key, int mod, char *item, int size) {
  const char *name = SDL_GetKeyName(key);
  if (!*name || !strcmp(name, "#") || !strcmp(name, ","))
    return false;
  char letter[2] = { SDL_tolower(name[0]) };
  snprintf(item, size, "%s%s%s%s%s", mod & KMOD_SHIFT ? "Shift+" : "", mod & KMOD_CTRL ? "Ctrl+" : "",
           mod & KMOD_ALT ? "Alt+" : "", mod & KMOD_GUI ? "Cmd+" : "", name[1] ? name : letter);
  return true;
}

// The game's name of an SDL_GameControllerButton, or NULL.
static inline const char *Names_Button(int button) {
  static const char *const kNames[] = {
    "A", "B", "X", "Y", "Back", "Guide", "Start", "L3", "R3", "Lb", "Rb", "DpadUp", "DpadDown", "DpadLeft", "DpadRight",
  };
  return button >= 0 && button < countof(kNames) ? kNames[button] : NULL;
}

// What the player reads. A Nintendo controller has its own letters: A and B, and X and Y, have
// each other's place there.
static inline const char *Names_ButtonLabel(const char *button) {
  static const char *const kSwap[] = { "A", "B", "X", "Y" };
  bool nintendo = false;
  for (int i = 0; i < SDL_NumJoysticks(); i++) {
    int type = SDL_IsGameController(i) ? SDL_GameControllerTypeForIndex(i) : 0;
    nintendo |= type == SDL_CONTROLLER_TYPE_NINTENDO_SWITCH_PRO || type == SDL_CONTROLLER_TYPE_NINTENDO_SWITCH_JOYCON_PAIR;
  }
  for (int i = 0; nintendo && i < countof(kSwap); i++)
    if (!strcmp(button, kSwap[i]))
      return kSwap[i ^ 1];
  for (int i = 0; kPadButtons[i]; i += 2)
    if (!strcmp(button, kPadButtons[i]))
      return kPadButtons[i + 1];
  return *button ? button : "None";
}

#endif  // ZELDA3_PC_NAMES_H_
