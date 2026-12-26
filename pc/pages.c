#include "pages.h"
#include <stdio.h>
#include <string.h>
#include "settings.h"
#include "sync.h"

const char *const kPageNames[kPage_Count] = {
  "Settings", "Modern features", "General", "Graphics", "Sound", "Features", "Keyboard", "Controller buttons",
};
static const char *const kSections[kPage_Count] = {
  NULL, "Features", "General", "Graphics", "Sound", "Features", "KeyMap", "GamepadMap",
};
static const struct { const char *label, *help; } kAspectOptionTexts[kAspect_Options] = {
  { "Show 240 lines", "Shows a little more at the top and bottom: 240 lines instead of 224." },
  { "Original sprite behavior", "Enemies appear and vanish as in the original game. Keeps replays compatible. Needs a wide picture." },
  { "Skip widescreen fixes", "Leaves some graphics glitches (for example with the Cape) as they are. Needs a wide picture." },
};

static int AddSetting(PageRow *rows, int n, const char *group, int id) {
  const Setting *s = &kSettings[id];
  bool list = (s->kind == kSetting_Keys || s->kind == kSetting_Buttons) && s->list[1];
  if (!list)
    rows[n++] = (PageRow) { group, s->label, s->help, id };
  for (int i = 0; list && s->list[i]; i++)
    rows[n++] = (PageRow) { group, s->list[i], s->help, id, i };
  for (int i = 0; s->kind == kSetting_Aspect && i < kAspect_Options; i++)
    rows[n++] = (PageRow) { group, kAspectOptionTexts[i].label, kAspectOptionTexts[i].help, id, i, true };
  return n;
}

int Pages_Rows(int page, PageRow *rows) {
  int n = 0;
  if (page == kPage_Modern) {
    for (const SettingTheme *theme = kSettingThemes; theme->name; theme++)
      for (int i = 0; theme->keys[i]; i++)
        n = AddSetting(rows, n, theme->name, Settings_Find("Features", theme->keys[i]));
    return n;
  }
  for (int id = 0; kSections[page] && id < kSettingsCount; id++) {
    const Setting *s = &kSettings[id];
    if (!strcmp(s->section, kSections[page]) && strcmp(s->group, "Modern"))
      // A list of keys has a header of its own: its rows have only the name of the item.
      n = AddSetting(rows, n, s->kind == kSetting_Keys && s->list[1] ? s->label : s->group, id);
  }
  return n;
}

void Pages_Reset(int page) {
  PageRow rows[kPage_MaxRows];
  int ids[kPage_MaxRows], count = 0;
  for (int i = 0, n = Pages_Rows(page, rows); i < n; i++)
    if (!rows[i].index && !rows[i].option)
      ids[count++] = rows[i].id;
  Settings_Reset(ids, count);
}

static int LookId(void) { return Settings_Find("Graphics", "LinkGraphics"); }

int Pages_Looks(char (*names)[kFiles_NameSize], int *now) {
  int count = Files_Sprites(names);
  const char *value = Settings_Get(LookId());
  *now = 0;
  for (int i = 0; i < count; i++)
    if (!strncmp(value, "sprites/", 8) && !strcmp(value + 8, names[i]))
      *now = i + 1;
  return count;
}

void Pages_SetLook(const char *name) {
  char value[kFiles_NameSize + 8];
  snprintf(value, sizeof(value), *name ? "sprites/%s" : "%s", name);
  Settings_Set(LookId(), value);
}

const char *Pages_MusicHelp(void) {
  static char text[512];
  bool opus;
  int tracks = Files_Tracks(&opus);
  snprintf(text, sizeof(text), "Recorded tracks in place of the game's own music. ");
  if (tracks)
    snprintf(text + strlen(text), 40, "%d track%s here. ", tracks, tracks == 1 ? " is" : "s are");
  else
    strcat(text, "Turn this on to download them (553 MB). You can play meanwhile. Or drop the zip of an MSU-1 music pack on this window. ");
  // The credit is Markdown. The address of its link is too long for a help text.
  for (const char *s = kMusicCredit; *s && strlen(text) < sizeof(text) - 1; s++) {
    if (*s == '(')
      s = strchr(s, ')');
    else if (*s != '[' && *s != ']')
      strncat(text, s, 1);
  }
  return text;
}

const char *Pages_SyncHelp(void) {
  if (!*Sync_Folder())
    return "A folder that an app such as Syncthing or iCloud keeps the same on your devices. Drop it on this window. "
           "Your saves and sprites go there, and your tracks while Orchestral music is on.";
  return Sync_Works() ? "The files here and in this folder are made the same when the game starts and when it ends."
                      : "The game cannot read or write this folder. It tries again when it ends and at the next start.";
}
