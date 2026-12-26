// The check for a device where the settings screen in the game is enough.
#ifndef ZELDA3_PC_LAUNCHER_CONSOLE_H_
#define ZELDA3_PC_LAUNCHER_CONSOLE_H_

#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// The file that names the device on Linux.
#define kConsole_Product "/sys/class/dmi/id/product_name"

// True on a Steam Deck and in Steam's screen for a controller: the game starts with no launcher.
// |product| is that file, or "" to ask only Steam's marks: a Steam Deck's desktop has none.
static inline bool Launcher_IsConsole(const char *product) {
  char name[32] = "";
  FILE *f = fopen(product, "r");
  if (f) {
    if (!fgets(name, sizeof(name), f))
      name[0] = 0;
    fclose(f);
  }
  name[strcspn(name, "\n")] = 0;
  // Steam gives its programs these two, and Proton passes them on.
  const char *deck = getenv("SteamDeck"), *steam = getenv("SteamGamepadUI");
  return (deck && *deck == '1') || (steam && *steam == '1') || !strcmp(name, "Jupiter") || !strcmp(name, "Galileo");
}

#endif  // ZELDA3_PC_LAUNCHER_CONSOLE_H_
