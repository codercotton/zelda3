// The settings of Windows and Linux (pc/settings.c) against files that the launcher's own code
// made (tools/settings/export.sh). tools/tests/pc.sh builds and runs it in an empty folder.
//
// usage: pc_settings <folder with first-launch.ini, classic.ini, ...>    (zelda3.ini is here)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <direct.h>
#define mkdir(path, mode) _mkdir(path)
#define rmdir _rmdir
#else
#include <sys/stat.h>
#include <unistd.h>
#endif
#include "pc/settings.h"

static int g_failed;
static const char *g_expected;
#define kUser "zelda3.user.ini"

static void Check(bool ok, const char *name) {
  printf("%s  %s\n", ok ? "ok    " : "FAILED", name);
  g_failed += !ok;
}

static char *ReadText(const char *path) {
  FILE *f = fopen(path, "rb");
  if (!f)
    return calloc(1, 1);
  char *text = calloc(1, 1 << 20);
  fread(text, 1, (1 << 20) - 1, f);
  fclose(f);
  return text;
}

static void WriteText(const char *path, const char *text) {
  FILE *f = fopen(path, "wb");
  fputs(text, f);
  fclose(f);
}

// The settings file is the expected one, byte for byte.
static bool UserIs(const char *expected) {
  char path[1024];
  snprintf(path, sizeof(path), "%s/%s", g_expected, expected);
  char *a = ReadText(kUser), *b = ReadText(path);
  bool same = *a && !strcmp(a, b);
  free(a), free(b);
  return same;
}

static int Id(const char *id) {
  char section[32];
  const char *dot = strchr(id, '.');
  snprintf(section, sizeof(section), "%.*s", (int)(dot - id), id);
  return Settings_Find(section, dot + 1);
}
static void Set(const char *id, const char *value) { Settings_Set(Id(id), value); }
static bool Is(const char *id, const char *value) { return !strcmp(Settings_Get(Id(id)), value); }
static int Missing(const char *id, const char *text) {  // how many, or -1 when |text| is not the first
  const char *texts[4] = { 0 };
  int n = Settings_Missing(Id(id), texts);
  return n && strcmp(texts[0], text) ? -1 : n;
}
static bool Item(const char *id, int index, const char *expected) {
  char item[64];
  Settings_GetItem(Id(id), index, item, sizeof(item));
  return !strcmp(item, expected);
}
// Starts again with no settings file, or with |text|.
static void Fresh(const char *text) {
  remove(kUser);
  if (text)
    WriteText(kUser, text);
  Settings_Load();
}

int main(int argc, char **argv) {
  setvbuf(stdout, NULL, _IONBF, 0);
  g_expected = argv[1];
  char *shipped = ReadText("zelda3.ini");

  Fresh(NULL);
  Settings_WriteFirst();
  Check(UserIs("first-launch.ini"), "the first settings are the launcher's, byte for byte");
  Fresh("[General]\r\nAutosave = 0\r\n");
  Settings_WriteFirst();
  char *text = ReadText(kUser);
  Check(!strcmp(text, "[General]\r\nAutosave = 0\r\n"), "a settings file that is there stays");
  free(text);

  Fresh(NULL);
  Settings_WriteFirst();
  Settings_ApplyStyle(1);
  Check(UserIs("classic-widescreen.ini"), "Classic widescreen writes the launcher's file");
  Fresh(NULL);
  Settings_WriteFirst();
  Settings_ApplyStyle(2);
  Check(UserIs("classic.ini"), "Classic writes the launcher's file");

  Fresh(NULL);
  Check(Settings_Style() == kStyle_Custom, "the shipped file is no style");
  bool each = true;
  for (int i = 0; kSettingStyles[i].title; i++) {
    Settings_ApplyStyle(i);
    each &= Settings_Style() == i;
  }
  Check(each, "each style matches only itself");
  Settings_ApplyStyle(kStyle_Modern);
  Settings_Turn(Id("Features.Jump"), false);
  Check(Is("Features.Jump", "0") && Settings_Style() == kStyle_Custom, "one feature less is no style");

  Fresh(NULL);
  Set("General.ExtendedAspectRatio", "extend_y, 16:10");
  Set("Features.ZoomOut", "200");
  Set("Features.MapAllSecrets", "1");
  Settings_ApplyStyle(kStyle_Modern);
  Check(Is("General.ExtendedAspectRatio", "extend_y, 16:10") && Is("Features.ZoomOut", "200") && Is("Features.MapAllSecrets", "1"),
        "a style keeps what does not change it");
  Settings_ApplyStyle(2);
  Check(Is("General.ExtendedAspectRatio", "extend_y, 4:3") && Is("Features.ZoomOut", "100"), "Classic turns the wide picture and the zoom off");
  Set("General.ExtendedAspectRatio", "16:9, unchanged_sprites, no_visual_fixes");
  Check(Settings_IsOn(Id("General.ExtendedAspectRatio")), "16:9 with options is wide");
  Settings_Turn(Id("General.ExtendedAspectRatio"), true);
  Check(Is("General.ExtendedAspectRatio", "16:9, unchanged_sprites, no_visual_fixes"), "a wide picture keeps its options");

  Fresh(NULL);
  Settings_ApplyStyle(kStyle_Modern);
  Check(Missing("Features.ZoomOut", "") == 0, "the Modern style has what zoom out needs");
  Set("Graphics.NewRenderer", "0");
  Check(Missing("Features.ZoomOut", "Requires the optimized PPU renderer in Graphics") == 1, "zoom out needs what the seamless overworld needs");
  Set("Features.SeamlessOverworld", "0");
  Check(Missing("Features.ZoomOut", "Requires the seamless overworld") == 1, "zoom out needs the seamless overworld");
  Set("General.ExtendedAspectRatio", "4:3");
  Check(Missing("Features.WideTitleScreen", "Requires widescreen: choose an aspect ratio such as 16:9 in General") == 2, "the wide title screen misses two things");

  Fresh(NULL);
  Set("Graphics.LinkGraphics", "sprites/a.zspr");
  bool was = Is("Graphics.LinkGraphics", "sprites/a.zspr");
  Set("Graphics.LinkGraphics", "");
  text = ReadText(kUser);
  Check(was && Is("Graphics.LinkGraphics", "") && strstr(text, "\n#LinkGraphics = sprites/a.zspr"), "an empty optional value leaves the file");
  free(text);
  Set("Sound.MSUPath", "a#b\nc");
  Check(Is("Sound.MSUPath", "abc"), "a value cannot start a comment or a line");

  Fresh(NULL);
  Set("Sound.MSUVolume", "40%");
  was = Settings_IsModified(Id("Sound.MSUVolume"));
  int ids[] = { Id("Sound.MSUVolume"), Id("Sound.EnableMSU") };
  Settings_Reset(ids, 2);
  text = ReadText(kUser);
  char *template = ReadText("zelda3.ini");
  Check(was && !Settings_IsModified(ids[0]) && *shipped && !strcmp(text, shipped) && !strcmp(template, shipped), "a reset goes back to the template and keeps it");
  free(text), free(template);

  Fresh(NULL);
  was = !Settings_Error();
  mkdir(kUser, 0755);
  Set("Features.Jump", "1");
  Check(was && Settings_Error() && strstr(Settings_Error(), "Could not save zelda3.user.ini"), "a file that cannot be written gives an error");
  rmdir(kUser);

  Fresh(NULL);
  Check(Item("GamepadMap.Controls", 6, "B") && Item("GamepadMap.Controls", 7, "A") && Item("GamepadMap.Controls", 10, "Lb"), "the shipped buttons");
  Settings_SetItem(Id("GamepadMap.Controls"), 6, "A");
  Check(Item("GamepadMap.Controls", 6, "A") && Item("GamepadMap.Controls", 7, "B"), "a button that another row has changes places with it");
  Settings_SetItem(Id("GamepadMap.Controls"), 6, "A");
  Check(Item("GamepadMap.Controls", 6, "A") && Item("GamepadMap.Controls", 7, "B"), "the button that it has already changes nothing");
  Set("GamepadMap.Controls", "DpadUp, DpadDown, DpadLeft, DpadRight, Back, Start, b, A, Y, X, L1, r1");
  Check(Item("GamepadMap.Controls", 10, "Lb") && Item("GamepadMap.Controls", 11, "Rb") && Item("GamepadMap.Controls", 6, "B"), "L1 and R1 are the bumpers, and the case does not count");

  Fresh(NULL);
  Check(Item("KeyMap.Controls", 0, "Up") && !Settings_KeyIsDouble("x"), "the shipped keys");
  Settings_SetItem(Id("KeyMap.Controls"), 6, "q");
  Check(Item("KeyMap.Controls", 6, "q") && Item("KeyMap.Controls", 0, "Up") && Item("KeyMap.Controls", 11, "v"), "one key of a list changes alone");
  Settings_SetItem(Id("KeyMap.Turbo"), 0, "Q");
  Check(Settings_KeyIsDouble("q"), "a key that two commands have is double");
  text = ReadText(kUser);
  Check(!strstr(text, " ,"), "no space goes before a comma: the game trims only on the left");
  free(text);
  Settings_SetItem(Id("KeyMap.LoadRef"), 12, "F13");  // the longest list
  Check(Item("KeyMap.LoadRef", 12, "F13") && Item("KeyMap.LoadRef", 0, ""), "the last key of the longest list");

  printf(g_failed ? "FAILED: %d\n" : "All checks passed.\n", g_failed);
  return g_failed != 0;
}
