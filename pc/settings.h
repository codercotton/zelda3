// The player's settings on Windows and Linux, in the game and in the launchers: the rules of
// launcher/Sources/LauncherCore (IniDocument, SettingsStore, Preset and ModernSchema) in C.
// The list itself is in settings_data.h. All files are in the current directory, as for the game.
#ifndef ZELDA3_PC_SETTINGS_H_
#define ZELDA3_PC_SETTINGS_H_

#include "src/types.h"

enum {
  kSetting_Toggle,
  kSetting_NumericToggle,  // the game reads the key with strtol, so only a number turns it on
  kSetting_Choice,
  kSetting_Percent,
  kSetting_Integer,
  kSetting_Aspect,
  kSetting_Keys,
  kSetting_Buttons,
  kSetting_Text,

  kStyle_Modern = 0,
  kStyle_Custom = -1,
};

typedef struct Setting {
  const char *section, *key, *label, *group, *builtin;
  uint8 kind;
  bool optional;             // an empty value comments the line out
  uint8 styles;              // bit 7: the styles set it; bit i: style i turns it on
  const char *const *list;   // a choice: value, label, ...; keys and buttons: what each one is for
  const char *help;
} Setting;
typedef struct SettingTheme { const char *name; const char *const *keys; } SettingTheme;
typedef struct SettingNeed { const char *key, *need_section, *need_key, *text; } SettingNeed;
typedef struct SettingStyle { const char *title, *summary; } SettingStyle;

extern const Setting kSettings[];
extern const int kSettingsCount;
extern const SettingTheme kSettingThemes[];
extern const SettingNeed kSettingNeeds[];
extern const SettingStyle kSettingStyles[];
extern const char *const kPadButtons[];
extern const char kMusicCredit[];

// Reads zelda3.ini, the template, and zelda3.user.ini. False when there is no template.
bool Settings_Load(void);
// The default style in full screen, as the launcher's setup. A settings file that is there stays.
void Settings_WriteFirst(void);
// Why the last change was not saved, or NULL.
const char *Settings_Error(void);
// True when something was saved since Settings_Load.
bool Settings_Changed(void);

int Settings_Find(const char *section, const char *key);
// The value lasts until the next change.
const char *Settings_Get(int id);
void Settings_Set(int id, const char *value);
bool Settings_IsOn(int id);
void Settings_Turn(int id, bool on);
bool Settings_IsModified(int id);
void Settings_Reset(const int *ids, int count);

// The parts of the aspect ratio's value. A 4:3 picture has only the first option.
enum { kAspect_240Lines, kAspect_OriginalSprites, kAspect_NoFixes, kAspect_Options };
extern const char *const kAspectRatios[];  // ends with NULL
int Settings_Ratio(void);  // an index of kAspectRatios
void Settings_SetRatio(int ratio);
bool Settings_AspectOption(int option);
void Settings_TurnAspectOption(int option, bool on);

// The style that matches the settings, or kStyle_Custom.
int Settings_Style(void);
void Settings_ApplyStyle(int style);
// What a feature needs and does not have, as texts. Returns how many.
int Settings_Missing(int id, const char *texts[4]);

// One item of a list of keys or buttons. A button that another row has changes places with it.
void Settings_GetItem(int id, int index, char *item, int size);
void Settings_SetItem(int id, int index, const char *item);
// True when another key of the game has this key too. The game keeps only the first one.
bool Settings_KeyIsDouble(const char *key);

#endif  // ZELDA3_PC_SETTINGS_H_
