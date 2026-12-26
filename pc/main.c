// The program on Windows and Linux: the setup, then the game (main in src/main.c, which the
// Makefile names zelda3_main here).
#include <SDL.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include "files.h"
#include "launcher/console.h"
#include "music.h"
#include "screen.h"
#include "settings.h"
#include "setup.h"
#include "sync.h"

int zelda3_main(int argc, char **argv);
bool Zelda3_StartsAgain(void);

// The setup with no window, for a launcher that has its own: its lines say how far it is, and what
// is wrong. |rom| is NULL for the ROM that the last setup kept.
static int Prepare(const char *rom) {
  puts("progress 0.1 Building the game data from your ROM");
  fflush(stdout);
  const char *error = Setup_TakeRom(rom ? rom : "zelda3.sfc");
  if (error)
    printf(Settings_Error() ? "%s\n" : "wrong-input game %s\n", error);
  else
    puts("progress 1 The game is ready");
  return error != NULL;
}

int main(int argc, char **argv) {
  // --extract-assets and --config are for a developer, who names the files.
  bool prepare = argc > 1 && !strcmp(argv[1], "--prepare");
  bool player = argc < 2 || prepare || strncmp(argv[1], "--", 2);
  // SDL2 leaves out Steam's virtual controller, a Steam Deck's own controls, unless Steam names this.
  // It is no hint, because SDL_Quit clears those.
  if (Launcher_IsConsole(""))
    SDL_setenv("SDL_GAMECONTROLLER_ALLOW_STEAM_VIRTUAL_GAMEPAD", "1", 0);
  // On a screen with small pixels a window gets the size that it has elsewhere, and stays sharp.
  SDL_SetHint(SDL_HINT_WINDOWS_DPI_SCALING, "1");
  if (player) {
    // The game's files are beside the program. A file manager can start it in any folder.
    char *beside = SDL_GetBasePath();
    if (!Files_Exist("zelda3.ini") && beside && chdir(beside) != 0)
      perror(beside);
    SDL_free(beside);
    // RecompLauncher names a folder for all that the game writes (docs/recomplauncher.md).
    const char *data = SDL_getenv("RECOMPLAUNCHER_DATA");
    if (data && *data) {
      char ini[1200];
      snprintf(ini, sizeof(ini), "%s/zelda3.ini", data);
      if (!Files_Copy("zelda3.ini", ini) || chdir(data) != 0) {
        perror(data);
        return 1;
      }
    }
    if (prepare)
      return Prepare(argc > 2 ? argv[2] : NULL);
    if (!Files_Exist("zelda3_assets.dat")) {
      if (!Setup_Run(argc > 1 ? argv[1] : NULL))
        return 0;
      argc = 1;  // the file was the ROM for the setup
    }
    Settings_Load();
    Sync_Run();
    Files_FitMusic();
  }
  int result;
  // The settings screen ends the game to start it again with the new settings.
  do {
    if (player)
      Music_Check(), PcScreen_NameButtons();
    // [GamepadMap] names a button by its place, as on an Xbox controller (ios/Zelda3/main.c).
    SDL_SetHint(SDL_HINT_GAMECONTROLLER_USE_BUTTON_LABELS, "0");
    result = zelda3_main(argc, argv);
  } while (Zelda3_StartsAgain());
  if (player)
    Music_Stop(), Sync_Run();
  return result;
}
