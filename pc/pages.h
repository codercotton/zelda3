// The pages of the settings, with the rows and the texts of each one: for the screen in the game
// (screen.c) and for the launchers (launcher/).
#ifndef ZELDA3_PC_PAGES_H_
#define ZELDA3_PC_PAGES_H_

#include "files.h"

enum {
  kPage_Main,  // the style and the player's files: no rows from here
  kPage_Modern,
  kPage_General,
  kPage_Graphics,
  kPage_Sound,
  kPage_Features,
  kPage_Keyboard,
  kPage_Buttons,
  kPage_Count,

  kPage_MaxRows = 110,
};

typedef struct PageRow {
  const char *group, *label, *help;
  short id;     // the setting
  uint8 index;  // the item of a list of keys or buttons, or the option of the aspect ratio
  bool option;  // an option of the aspect ratio
} PageRow;

extern const char *const kPageNames[];
// Fills |rows|, which holds kPage_MaxRows. Returns how many.
int Pages_Rows(int page, PageRow *rows);
// Gives the settings of a page their defaults.
void Pages_Reset(int page);

// Link's looks: 0 is his own, and the others are the sprites by name. |names| holds
// kFiles_MaxSprites. Returns how many sprites there are, and which one is on.
int Pages_Looks(char (*names)[kFiles_NameSize], int *now);
void Pages_SetLook(const char *name);  // a file in sprites, or "" for his own
const char *Pages_MusicHelp(void);
const char *Pages_SyncHelp(void);

#endif  // ZELDA3_PC_PAGES_H_
