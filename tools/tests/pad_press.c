// Prints what the launcher's Gamepad pane reads (GameMode_PadPress) from a controller that SDL2 makes up.
#include <SDL.h>
#include <stdio.h>
#include "../../launcher/Sources/GameMode/include/GameMode.h"

int zelda3_main(int argc, char **argv) { return 0; }

static void Print(const char *press) { printf("%s\n", press ? *press ? press : "-" : "none"); }

int main(void) {
  SDL_SetHint(SDL_HINT_JOYSTICK_MFI, "0");  // no controller of this Mac
  SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI, "0");
  SDL_SetHint("SDL_JOYSTICK_IOKIT", "0");
  SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");
  GameMode_OpenPads();
  Print(GameMode_PadPress());
  SDL_Joystick *pad = SDL_JoystickOpen(SDL_JoystickAttachVirtual(SDL_JOYSTICK_TYPE_GAMECONTROLLER, SDL_CONTROLLER_AXIS_MAX, SDL_CONTROLLER_BUTTON_MAX, 0));
  for (int axis = SDL_CONTROLLER_AXIS_TRIGGERLEFT; axis <= SDL_CONTROLLER_AXIS_TRIGGERRIGHT; axis++)
    SDL_JoystickSetVirtualAxis(pad, axis, -32768);
  GameMode_PadPress();
  Print(GameMode_PadPress());
  for (int button = 0; button <= SDL_CONTROLLER_BUTTON_DPAD_RIGHT; button++) {
    SDL_JoystickSetVirtualButton(pad, button, 1);
    Print(GameMode_PadPress());
    SDL_JoystickSetVirtualButton(pad, button, 0);
    GameMode_PadPress();
  }
  for (int axis = 0; axis < SDL_CONTROLLER_AXIS_MAX; axis++) {
    SDL_JoystickSetVirtualAxis(pad, axis, 32767);
    Print(GameMode_PadPress());
    SDL_JoystickSetVirtualAxis(pad, axis, axis < SDL_CONTROLLER_AXIS_TRIGGERLEFT ? 0 : -32768);
    GameMode_PadPress();
  }
  GameMode_ClosePads();
}
