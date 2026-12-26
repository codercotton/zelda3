#ifdef _WIN32
#include <windows.h>  // before src/types.h, which has its own WORD and DWORD
#endif
#include "settings.h"
#include <ctype.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include "settings_data.h"

#define kUserIni "zelda3.user.ini"
enum { kMaxSettings = 160, kMaxItems = 16, kMaxValue = 512 };

// ---- A .ini file that keeps every line, comment and blank line. launcher/.../IniDocument.swift
// says how the game reads a file and what an edit changes.

typedef struct Ini {
  char **line;  // each with its \r, without its \n
  int count;
  const char *cr;  // the end of a new line
} Ini;

typedef struct Span {
  const char *s;
  int n;
} Span;

typedef struct IniLine {
  Span section, key, value;  // what the line has not is {NULL}
} IniLine;

static Ini g_template, g_user;
static char *g_value[kMaxSettings];  // by setting, from g_user or the defaults
static bool g_has_user, g_changed;
static char g_error[256];

static Span Trim(Span a) {
  for (; a.n && isspace((uint8)*a.s); a.s++, a.n--) {}
  for (; a.n && isspace((uint8)a.s[a.n - 1]); a.n--) {}
  return a;
}

static Span Upto(const char *s, const char *end) {
  return (Span) { s, (int)strcspn(s, end) };
}

static bool SpanIs(Span a, const char *text) {
  return a.s && a.n == (int)strlen(text) && !strncasecmp(a.s, text, a.n);
}

static char *CopyText(const char *s, int n) {
  char *p = malloc(n + 1);
  memcpy(p, s, n);
  p[n] = 0;
  return p;
}

static IniLine Ini_Parse(const char *line) {
  IniLine r = { { NULL } };
  Span text = Trim(Upto(line, "#"));
  const char *equal = memchr(text.s, '=', text.n);
  if (text.n && *text.s == '[') {
    r.section = Upto(text.s + 1, "]#");
  } else if (text.n && *text.s != '!' && equal) {
    r.key = Trim((Span) { text.s, (int)(equal - text.s) });
    r.value = Trim((Span) { equal + 1, (int)(text.s + text.n - equal - 1) });
  }
  return r;
}

static void Ini_Insert(Ini *ini, int at, char *line) {
  ini->line = realloc(ini->line, (ini->count + 1) * sizeof(char *));
  memmove(ini->line + at + 1, ini->line + at, (ini->count++ - at) * sizeof(char *));
  ini->line[at] = line;
}

static void Ini_Replace(Ini *ini, int at, char *line) {
  free(ini->line[at]);
  ini->line[at] = line;
}

static void Ini_Read(Ini *ini, const char *text) {
  while (ini->count)
    free(ini->line[--ini->count]);
  int cr = 0;
  for (;; text++) {
    Span line = Upto(text, "\n");
    cr += line.n && line.s[line.n - 1] == '\r';
    Ini_Insert(ini, ini->count, CopyText(line.s, line.n));
    text += line.n;
    if (!*text)
      break;
  }
  ini->cr = cr * 2 > ini->count - 1 ? "\r" : "";
}

// The last line that sets the key, or -1. With |comment|, the first commented line of the key.
// |end|: the line after the section's last key, or -1 when there is no such section.
static int Ini_Find(const Ini *ini, const char *section, const char *key, bool comment, int *end) {
  int found = -1, first = -1;
  bool inside = false, in_first = false;
  if (end)
    *end = -1;
  for (int i = 0; i < ini->count; i++) {
    IniLine line = Ini_Parse(ini->line[i]);
    if (line.section.s) {
      inside = SpanIs(line.section, section);
      in_first = inside && first < 0;
      if (in_first)
        first = i;
    }
    if (end && in_first && (line.key.s || first == i))
      *end = i + 1;
    if (!inside)
      continue;
    if (comment) {
      const char *s = ini->line[i] + strspn(ini->line[i], " \t");
      if (*s == '#' && found < 0 && SpanIs(Ini_Parse(s + strspn(s, "# \t")).key, key))
        found = i;
    } else if (SpanIs(line.key, key)) {
      found = i;
    }
  }
  return found;
}

static char *Ini_Join(const char *a, int n, const char *b, const char *c, const char *d) {
  size_t size = n + strlen(b) + strlen(c) + strlen(d) + 1;
  char *p = malloc(size);
  snprintf(p, size, "%.*s%s%s%s", n, a, b, c, d);
  return p;
}

// Sets the key. NULL comments it out.
static void Ini_Set(Ini *ini, const char *section, const char *key, const char *value) {
  int at = Ini_Find(ini, section, key, false, NULL), end;
  if (!value) {
    for (; at >= 0; at = Ini_Find(ini, section, key, false, NULL))
      Ini_Replace(ini, at, Ini_Join("#", 1, ini->line[at], "", ""));
    return;
  }
  if (at >= 0) {  // the spacing and a comment after the value stay
    const char *line = ini->line[at], *rest = strchr(line, '=') + 1, *hash = strchr(rest, '#');
    int space = (int)strspn(rest, " \t");
    bool empty = !Trim(Upto(rest, "#")).n;
    char *head = Ini_Join(line, (int)(rest - line) + space, space || !empty ? "" : " ", value, hash ? " " : "");
    Ini_Replace(ini, at, Ini_Join(head, (int)strlen(head), hash ? hash : line[strlen(line) - 1] == '\r' ? "\r" : "", "", ""));
    free(head);
    return;
  }
  char head[64];
  char *line = Ini_Join(head, snprintf(head, sizeof(head), "%s = ", key), value, ini->cr, "");
  at = Ini_Find(ini, section, key, true, &end);
  if (at >= 0) {
    Ini_Replace(ini, at, line);
  } else if (end >= 0) {
    Ini_Insert(ini, end, line);
  } else {
    snprintf(head, sizeof(head), "[%s]%s", section, ini->cr);
    Ini_Insert(ini, ini->count - 1, CopyText(ini->cr, (int)strlen(ini->cr)));
    Ini_Insert(ini, ini->count - 1, CopyText(head, (int)strlen(head)));
    Ini_Insert(ini, ini->count - 1, line);
  }
}

// ---- The settings

static char *ReadText(const char *path) {
  FILE *f = fopen(path, "rb");
  if (!f)
    return NULL;
  char *text = NULL;
  size_t size = 0, n;
  do {
    text = realloc(text, size + 65537);
    size += n = fread(text + size, 1, 65536, f);
  } while (n);
  text[size] = 0;
  fclose(f);
  return text;
}

static char *Value(const Ini *ini, const Setting *s) {
  int at = Ini_Find(ini, s->section, s->key, false, NULL);
  Span v = at >= 0 ? Ini_Parse(ini->line[at]).value : (Span) { NULL };
  return v.s ? CopyText(v.s, v.n) : NULL;
}

static char *Default(int id) {
  char *value = Value(&g_template, &kSettings[id]);
  return value ? value : CopyText(kSettings[id].builtin, (int)strlen(kSettings[id].builtin));
}

static void Refresh(void) {
  for (int i = 0; i < kSettingsCount; i++) {
    free(g_value[i]);
    g_value[i] = Value(&g_user, &kSettings[i]);
    if (!g_value[i])
      g_value[i] = Default(i);
  }
}

bool Settings_Load(void) {
  g_changed = false;
  char *text = ReadText("zelda3.ini"), *user = ReadText(kUserIni);
  if (text) {
    Ini_Read(&g_template, text);
    Ini_Read(&g_user, user ? user : text);
    Refresh();
  }
  g_has_user = user != NULL;
  g_error[0] = 0;
  free(user);
  bool ok = text != NULL;
  free(text);
  return ok;
}

// Writes a new file and puts it in the place of the old one, so a failure leaves the old one.
static void Save(void) {
  FILE *f = fopen(kUserIni ".new", "wb");
  bool ok = f != NULL;
  for (int i = 0; ok && i < g_user.count; i++)
    ok = fprintf(f, i ? "\n%s" : "%s", g_user.line[i]) >= 0;
  if (f)
    ok = fclose(f) == 0 && ok;
#ifdef _WIN32
  ok = ok && MoveFileExA(kUserIni ".new", kUserIni, MOVEFILE_REPLACE_EXISTING);
  const char *why = "Windows does not let the game write there.";
#else
  ok = ok && rename(kUserIni ".new", kUserIni) == 0;
  const char *why = strerror(errno);
#endif
  g_error[0] = 0;
  if (!ok) {
    snprintf(g_error, sizeof(g_error), "Could not save zelda3.user.ini: %s", why);
    remove(kUserIni ".new");
  }
  g_has_user |= ok, g_changed |= ok;
  Refresh();
}

// Changes the document only. Save writes it.
static void Put(int id, const char *value) {
  char clean[kMaxValue];
  int n = 0;
  for (; *value && n < kMaxValue - 1; value++)
    if (!strchr("#\r\n", *value))
      clean[n++] = *value;
  Span s = Trim((Span) { clean, n });
  clean[s.s - clean + s.n] = 0;
  Ini_Set(&g_user, kSettings[id].section, kSettings[id].key, kSettings[id].optional && !s.n ? NULL : s.s);
}

bool Settings_Changed(void) { return g_changed; }
const char *Settings_Error(void) { return g_error[0] ? g_error : NULL; }

int Settings_Find(const char *section, const char *key) {
  for (int i = 0; i < kSettingsCount; i++)
    if (!strcmp(kSettings[i].section, section) && !strcmp(kSettings[i].key, key))
      return i;
  return -1;
}

const char *Settings_Get(int id) { return g_value[id]; }

void Settings_Set(int id, const char *value) {
  Put(id, value);
  Save();
}

// The next item of a list, without the spaces around it. False at the end.
static bool NextItem(const char **s, Span *item) {
  if (!*s)
    return false;
  *item = Upto(*s, ",");
  *s = (*s)[item->n] ? *s + item->n + 1 : NULL;
  *item = Trim(*item);
  return true;
}

const char *const kAspectRatios[] = { "4:3", "16:9", "16:10", "18:9", NULL };
static const char *const kAspectOptions[] = { "extend_y", "unchanged_sprites", "no_visual_fixes" };

// `[extend_y, ]ratio[, unchanged_sprites][, no_visual_fixes]`
typedef struct Aspect {
  int ratio;
  bool option[kAspect_Options];
} Aspect;

static Aspect Aspect_Read(const char *value) {
  Aspect a = { 0 };
  for (Span item; NextItem(&value, &item); ) {
    for (int i = 0; kAspectRatios[i]; i++)
      if (SpanIs(item, kAspectRatios[i]))
        a.ratio = i;
    for (int i = 0; i < kAspect_Options; i++)
      a.option[i] |= SpanIs(item, kAspectOptions[i]);
  }
  return a;
}

static const char *Aspect_Write(Aspect a) {
  static char out[64];
  snprintf(out, sizeof(out), "%s%s%s%s", a.option[0] ? "extend_y, " : "", kAspectRatios[a.ratio],
           a.ratio && a.option[1] ? ", unchanged_sprites" : "", a.ratio && a.option[2] ? ", no_visual_fixes" : "");
  return out;
}

static bool IsOn(const Setting *s, const char *value) {
  static const char *const kTrue[] = { "1", "true", "yes", "on" };
  switch (s->kind) {
  case kSetting_NumericToggle:
    return atoi(value) != 0;
  case kSetting_Toggle:
    for (int i = 0; i < countof(kTrue); i++)
      if (!strcasecmp(value, kTrue[i]))
        return true;
    return false;
  case kSetting_Aspect:
    return Aspect_Read(value).ratio != 0;
  default:
    return *value && strcmp(value, s->builtin);
  }
}

bool Settings_IsOn(int id) { return IsOn(&kSettings[id], g_value[id]); }

// What the styles write. It keeps details that do not change the style: the aspect ratio's
// options and a zoom that is on.
static void PutOn(int id, bool on) {
  const Setting *s = &kSettings[id];
  if (s->kind == kSetting_Aspect) {
    Aspect a = Aspect_Read(g_value[id]);
    a.ratio = !on ? 0 : a.ratio ? a.ratio : 1;
    Put(id, Aspect_Write(a));
  } else if (s->kind == kSetting_Toggle || s->kind == kSetting_NumericToggle)
    Put(id, on ? "1" : "0");
  else if (!on)
    Put(id, s->builtin);
  else if (!Settings_IsOn(id) && !strcmp(s->key, "ZoomOut"))
    Put(id, "150");
  else
    Put(id, g_value[id]);
}

void Settings_Turn(int id, bool on) {
  PutOn(id, on);
  Save();
}

static int AspectId(void) { return Settings_Find("General", "ExtendedAspectRatio"); }
static Aspect GetAspect(void) { return Aspect_Read(g_value[AspectId()]); }
int Settings_Ratio(void) { return GetAspect().ratio; }
bool Settings_AspectOption(int option) { return GetAspect().option[option]; }

void Settings_SetRatio(int ratio) {
  Aspect a = GetAspect();
  a.ratio = ratio;
  Settings_Set(AspectId(), Aspect_Write(a));
}

void Settings_TurnAspectOption(int option, bool on) {
  Aspect a = GetAspect();
  a.option[option] = on;
  Settings_Set(AspectId(), Aspect_Write(a));
}

static void PutStyle(int style) {
  for (int i = 0; i < kSettingsCount; i++)
    if (kSettings[i].styles & 0x80)
      PutOn(i, kSettings[i].styles >> style & 1);
}

void Settings_ApplyStyle(int style) {
  PutStyle(style);
  Save();
}

int Settings_Style(void) {
  for (int style = 0; kSettingStyles[style].title; style++) {
    bool same = true;
    for (int i = 0; same && i < kSettingsCount; i++)
      same = !(kSettings[i].styles & 0x80) || Settings_IsOn(i) == (kSettings[i].styles >> style & 1);
    if (same)
      return style;
  }
  return kStyle_Custom;
}

void Settings_WriteFirst(void) {
  if (g_has_user)
    return;
  PutStyle(kStyle_Modern);
  Settings_Set(Settings_Find("Graphics", "Fullscreen"), "1");
}

// Compares with no spaces, and the case does not count.
static bool SameValue(const char *a, const char *b) {
  for (;; a++, b++) {
    for (; isspace((uint8)*a); a++) {}
    for (; isspace((uint8)*b); b++) {}
    if (tolower((uint8)*a) != tolower((uint8)*b))
      return false;
    if (!*a)
      return true;
  }
}

bool Settings_IsModified(int id) {
  char *value = Default(id);
  bool same = SameValue(value, g_value[id]);
  free(value);
  return !same;
}

void Settings_Reset(const int *ids, int count) {
  for (int i = 0; i < count; i++) {
    char *value = Default(ids[i]);
    Put(ids[i], value);
    free(value);
  }
  Save();
}

int Settings_Missing(int id, const char *texts[4]) {
  int count = 0;
  for (const SettingNeed *need = kSettingNeeds; need->key; need++) {
    if (strcmp(need->key, kSettings[id].key) || strcmp(kSettings[id].section, "Features"))
      continue;
    // A need that is on gives the needs that it misses.
    const char *more[4] = { need->text };
    int need_id = Settings_Find(need->need_section, need->need_key);
    int n = Settings_IsOn(need_id) ? Settings_Missing(need_id, more) : 1;
    for (int i = 0; i < n; i++) {
      bool has = false;
      for (int j = 0; j < count; j++)
        has |= !strcmp(texts[j], more[i]);
      if (!has && count < 4)
        texts[count++] = more[i];
    }
  }
  return count;
}

void Settings_GetItem(int id, int index, char *item, int size) {
  const char *s = g_value[id];
  Span span = { "", 0 };
  for (int i = 0; i <= index; i++)
    if (!NextItem(&s, &span))
      span = (Span) { "", 0 };
  snprintf(item, size, "%.*s", span.n, span.s);
  if (kSettings[id].kind != kSetting_Buttons)
    return;
  const char *name = !strcasecmp(item, "L1") ? "Lb" : !strcasecmp(item, "R1") ? "Rb" : item;
  for (int i = 0; kPadButtons[i]; i += 2)
    if (!strcasecmp(kPadButtons[i], name))
      snprintf(item, size, "%s", kPadButtons[i]);
}

void Settings_SetItem(int id, int index, const char *item) {
  char items[kMaxItems][64], value[kMaxValue] = "";
  int count = 0;
  for (; kSettings[id].list[count] && count < kMaxItems; count++)
    Settings_GetItem(id, count, items[count], sizeof(items[0]));
  for (int i = 0; i < count; i++)
    if (kSettings[id].kind == kSetting_Buttons && *item && !strcmp(items[i], item))
      memmove(items[i], items[index], sizeof(items[0]));
  snprintf(items[index], sizeof(items[0]), "%s", item);
  // The game trims only on the left, so no space goes before a comma.
  for (int i = 0, n = 0; i < count; i++)
    n += snprintf(value + n, sizeof(value) - n, i ? ", %s" : "%s", items[i]);
  Settings_Set(id, value);
}

bool Settings_KeyIsDouble(const char *key) {
  int count = 0;
  char item[64];
  for (int id = 0; id < kSettingsCount; id++)
    for (int i = 0; kSettings[id].kind == kSetting_Keys && kSettings[id].list[i]; i++) {
      Settings_GetItem(id, i, item, sizeof(item));
      count += *key && !strcasecmp(item, key);
    }
  return count > 1;
}
