#include "screen.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "music.h"
#include "names.h"
#include "pages.h"
#include "settings.h"
#include "sync.h"
#include "pc/launcher/console.h"
#include "src/config.h"
#include "src/modern.h"
#include "src/util.h"

enum {
  kRow_Header = 0,  // no cursor goes there
  kRow_Close,       // back to the game
  kRow_Quit,
  kRow_Back,        // back to the first page
  kRow_Page,        // |id| is the page
  kRow_Style,       // |id| is the style
  kRow_Sprite,
  kRow_Music,
  kRow_MusicPage,
  kRow_Sync,
  kRow_ResetPage,
  kRow_AspectOption,  // |index| is the option
  kRow_Setting,       // |index| is the item of a list of keys or buttons

  kDo_Up = 1,
  kDo_Down,
  kDo_Left,
  kDo_Right,
  kDo_Choose,
  kDo_Back,
  kDo_Close,
  kDo_Clear,

  kWait_Nothing = 0,
  kWait_Key,
  kWait_Button,
  kWait_Text,

  kText = 0xe0e0e0,
  kDim = 0x808890,
  kValue = 0xf8e8b0,
  kWarn = 0xf0a860,
  kGold = 0xc8a050,
  kChosen = 0x2c3a52,
  kPanel = 0x1a202c,
  kRowHeight = 36,
  kLine = 32,
  kTop = kDmap_Top,
};

typedef struct Row {
  uint8 kind, index;
  short id;
  const char *label, *help;
} Row;

static struct {
  bool open, quit;
  bool pad;                   // the last press came from a controller
  uint8 page, wait;
  bool stick[2], trigger[2];  // held over the line, by axis
  int cursor, main_cursor, scroll, count;
  int height;                 // of the frame, from the last draw
  int help_bottom;
  const char *message;        // what the last action gave
  char text[256];             // the text that the player types
  Row rows[128];
} g;

// ---- The rows of a page

static void Add(int kind, int id, int index, const char *label) {
  if (g.count < countof(g.rows))
    g.rows[g.count++] = (Row) { kind, index, id, label };
}

static void OpenPage(int page) {
  g.page = page, g.count = 0, g.scroll = 0, g.wait = kWait_Nothing, g.message = NULL;
  if (page == kPage_Main) {
    Add(kRow_Header, 0, 0, "Style");
    for (int i = 0; kSettingStyles[i].title; i++)
      Add(kRow_Style, i, 0, kSettingStyles[i].title);
    Add(kRow_Header, 0, 0, "Your files");
    Add(kRow_Sprite, 0, 0, "Link's look");
    Add(kRow_Music, 0, 0, "Orchestral music");
    Add(kRow_Sync, 0, 0, "Sync folder");
    Add(kRow_Header, 0, 0, "Every setting");
    for (int i = 1; i < kPage_Count; i++)
      Add(kRow_Page, i, 0, kPageNames[i]);
    Add(kRow_Header, 0, 0, "On the web");
    Add(kRow_MusicPage, 0, 0, "The orchestral tracks");
    Add(kRow_Header, 0, 0, "Game");
    Add(kRow_Close, 0, 0, "Back to the game");
    Add(kRow_Quit, 0, 0, "Quit");
    g.cursor = g.main_cursor;
    return;
  }
  Add(kRow_Back, 0, 0, "Back");
  PageRow rows[kPage_MaxRows];
  for (int i = 0, n = Pages_Rows(page, rows); i < n; i++) {
    if (!i || strcmp(rows[i].group, rows[i - 1].group))
      Add(kRow_Header, 0, 0, rows[i].group);
    Add(rows[i].option ? kRow_AspectOption : kRow_Setting, rows[i].id, rows[i].index, rows[i].label);
    g.rows[g.count - 1].help = rows[i].help;
  }
  Add(kRow_Header, 0, 0, "");
  Add(kRow_ResetPage, 0, 0, "Reset this page");
  g.cursor = 0;
}

static bool MissesNeed(const Row *row) {
  const char *texts[4];
  return row->kind == kRow_Setting && Settings_Missing(row->id, texts) > 0;
}

// ---- What a row does

static void ChangeSprite(int step) {
  static char names[kFiles_MaxSprites][kFiles_NameSize];
  int at, count = Pages_Looks(names, &at);
  at = (at + step + count + 1) % (count + 1);
  Pages_SetLook(at ? names[at - 1] : "");
}

// |step|: 1 or -1 for right and left, 0 for a press, which goes on past the last choice.
static void ChangeSetting(const Row *row, int step) {
  const Setting *s = &kSettings[row->id];
  const char *now = Settings_Get(row->id);
  char value[32];
  int n = atoi(now), count = 0, at = -1;
  switch (s->kind) {
  case kSetting_Toggle:
  case kSetting_NumericToggle:
    Settings_Turn(row->id, step ? step > 0 : !Settings_IsOn(row->id));
    break;
  case kSetting_Aspect:
    for (; kAspectRatios[count]; count++) {}
    n = Settings_Ratio() + (step ? step : 1);
    Settings_SetRatio(step ? IntMax(IntMin(n, count - 1), 0) : n % count);
    break;
  case kSetting_Choice:
    for (; s->list[count]; count += 2)
      if (!strcmp(s->list[count], now))
        at = count;
    count /= 2, at = at < 0 ? -1 : at / 2;
    n = at + (step ? step : 1);
    Settings_Set(row->id, s->list[2 * (step ? IntMax(IntMin(n, count - 1), 0) : n % count)]);
    break;
  case kSetting_Percent:
    if (step) {
      snprintf(value, sizeof(value), "%d%%", IntMax(IntMin(n + 5 * step, 100), 0));
      Settings_Set(row->id, value);
    }
    break;
  case kSetting_Integer:
    if (step) {
      snprintf(value, sizeof(value), "%d", IntMax(IntMin(n + step, atoi(s->list[1])), atoi(s->list[0])));
      Settings_Set(row->id, value);
    }
    break;
  default:
    if (step)
      break;
    g.wait = s->kind == kSetting_Keys ? kWait_Key : s->kind == kSetting_Buttons ? kWait_Button : kWait_Text;
    if (g.wait == kWait_Text) {
      snprintf(g.text, sizeof(g.text), "%s", now);
      SDL_StartTextInput();
    }
  }
}

static void Move(int step) {
  do {
    g.cursor = (g.cursor + step + g.count) % g.count;
  } while (g.rows[g.cursor].kind == kRow_Header);
}

static void Back(void) {
  if (g.page == kPage_Main)
    g.open = false;
  else
    OpenPage(kPage_Main);
}

static void Choose(int step) {
  const Row *row = &g.rows[g.cursor];
  g.message = NULL;
  if (step && row->kind < kRow_Sprite)
    return;
  switch (row->kind) {
  case kRow_Quit: g.quit = true;  // fall through
  case kRow_Close: g.open = false; break;
  case kRow_Back: Back(); break;
  case kRow_Page: g.main_cursor = g.cursor, OpenPage(row->id); break;
  case kRow_Style: Settings_ApplyStyle(row->id); break;
  case kRow_Sprite: ChangeSprite(step ? step : 1); break;
  case kRow_Music:
    Files_TurnMusic(step ? step > 0 : !Files_MusicIsOn());
    Music_Check();
    break;
  case kRow_MusicPage:
    if (!step && SDL_OpenURL(Music_Page()) != 0)
      g.message = "No browser opens here.";
    break;
  case kRow_Sync:
    if (!step && *Sync_Folder())
      Sync_Choose("", kSync_Newest), g.message = "The sync ended. The files stay in both places.";
    break;
  case kRow_ResetPage:
    if (!step)
      Pages_Reset(g.page), g.message = "This page has its defaults again.";
    break;
  case kRow_AspectOption:
    if (row->index == kAspect_240Lines || Settings_Ratio())
      Settings_TurnAspectOption(row->index, step ? step > 0 : !Settings_AspectOption(row->index));
    break;
  case kRow_Setting:
    if (!MissesNeed(row))
      ChangeSetting(row, step);
    break;
  }
}

static void Do(int action) {
  const Row *row = &g.rows[g.cursor];
  switch (action) {
  case kDo_Up: Move(-1); break;
  case kDo_Down: Move(1); break;
  case kDo_Left: Choose(-1); break;
  case kDo_Right: Choose(1); break;
  case kDo_Choose: Choose(0); break;
  case kDo_Back: Back(); break;
  case kDo_Close: g.open = false; break;
  case kDo_Clear:  // a key goes away; another setting gets its default
    if (row->kind == kRow_Setting && kSettings[row->id].kind == kSetting_Keys)
      Settings_SetItem(row->id, row->index, "");
    else if (row->kind == kRow_Setting && kSettings[row->id].kind != kSetting_Buttons)
      Settings_Reset((int[]) { row->id }, 1);
    break;
  }
}

// ---- Input

static void EndWait(void) {
  if (g.wait == kWait_Text)
    SDL_StopTextInput();
  g.wait = kWait_Nothing;
}

// The player must say which saves to keep. The game just saved, so its own are always the newer ones.
static const char *AddFolder(const char *folder, SDL_Window *window) {
  int wins = kSync_Newest;
  if (Sync_HasSaves(folder)) {
    const SDL_MessageBoxButtonData buttons[] = {
      { SDL_MESSAGEBOX_BUTTON_RETURNKEY_DEFAULT, kSync_TheirSaves, "The folder's saves" },
      { 0, kSync_MySaves, "The saves here" },
      { SDL_MESSAGEBOX_BUTTON_ESCAPEKEY_DEFAULT, -1, "Cancel" },
    };
    const SDL_MessageBoxData box = { SDL_MESSAGEBOX_INFORMATION, window, "This folder has saves",
      "Which saves do you want to keep? They replace the others on each device.", countof(buttons), buttons };
    if (SDL_ShowMessageBox(&box, &wins) != 0 || wins < 0)
      return "Nothing changed.";
  }
  Sync_Choose(folder, wins);
  return NULL;
}

static void TakeItem(const char *item) {
  Settings_SetItem(g.rows[g.cursor].id, g.rows[g.cursor].index, item);
  EndWait();
}

// The name of a key as the game reads it (ParseKeyArray in src/config.c).
static void TakeKey(SDL_Keysym key) {
  char item[64];
  if (Names_Key(key.sym, key.mod, item, sizeof(item))) {
    TakeItem(item);
  } else {
    g.message = "The game cannot take this key.";
    EndWait();
  }
}

static void WaitEvent(const SDL_Event *e) {
  SDL_Keycode key = e->type == SDL_KEYDOWN ? e->key.keysym.sym : 0;
  bool modifier = (e->type == SDL_KEYDOWN || e->type == SDL_KEYUP) && e->key.keysym.sym >= SDLK_LCTRL && e->key.keysym.sym <= SDLK_RGUI;
  size_t n = strlen(g.text);
  if (key == SDLK_ESCAPE || e->type == SDL_MOUSEBUTTONDOWN) {
    EndWait();
  } else if (g.wait == kWait_Key) {
    // Shift can be a key too: alone, when it goes up.
    if (e->type == SDL_KEYUP && modifier)
      TakeKey((SDL_Keysym) { .sym = e->key.keysym.sym });
    else if (key && !modifier && !e->key.repeat)
      TakeKey(e->key.keysym);
  } else if (g.wait == kWait_Text) {
    if (e->type == SDL_TEXTINPUT) {
      snprintf(g.text + n, sizeof(g.text) - n, "%s", e->text.text);
    } else if (key == SDLK_BACKSPACE && n) {
      do n--; while (n && (g.text[n] & 0xc0) == 0x80);  // the whole letter
      g.text[n] = 0;
    } else if (key == SDLK_v && (e->key.keysym.mod & (KMOD_CTRL | KMOD_GUI))) {
      char *paste = SDL_GetClipboardText();
      snprintf(g.text + n, sizeof(g.text) - n, "%s", paste ? paste : "");
      SDL_free(paste);
    } else if (key == SDLK_RETURN || key == SDLK_KP_ENTER) {
      Settings_Set(g.rows[g.cursor].id, g.text);
      EndWait();
    }
  }
}

static int ButtonAction(int button) {
  switch (button) {
  case SDL_CONTROLLER_BUTTON_DPAD_UP: return kDo_Up;
  case SDL_CONTROLLER_BUTTON_DPAD_DOWN: return kDo_Down;
  case SDL_CONTROLLER_BUTTON_DPAD_LEFT: return kDo_Left;
  case SDL_CONTROLLER_BUTTON_DPAD_RIGHT: return kDo_Right;
  case SDL_CONTROLLER_BUTTON_A: return kDo_Choose;
  case SDL_CONTROLLER_BUTTON_B: return kDo_Back;
  case SDL_CONTROLLER_BUTTON_X: return kDo_Clear;
  case SDL_CONTROLLER_BUTTON_START: return kDo_Close;
  default: return 0;
  }
}

static int KeyAction(const SDL_KeyboardEvent *key) {
  int action = 0;
  switch (key->keysym.sym) {
  case SDLK_UP: return kDo_Up;
  case SDLK_DOWN: return kDo_Down;
  case SDLK_LEFT: return kDo_Left;
  case SDLK_RIGHT: return kDo_Right;
  case SDLK_RETURN: case SDLK_KP_ENTER: case SDLK_SPACE: action = kDo_Choose; break;
  case SDLK_ESCAPE: case SDLK_BACKSPACE: action = kDo_Back; break;
  case SDLK_DELETE: action = kDo_Clear; break;
  }
  return key->repeat ? 0 : action;  // only the arrows repeat while they are held
}

static int RowHeight(const Row *row) { return row->kind == kRow_Header ? kRowHeight + 6 : kRowHeight; }

static int RowTop(int row) {
  int y = 0;
  for (int i = 0; i < row; i++)
    y += RowHeight(&g.rows[i]);
  return y;
}

static bool PointAt(int y) {
  int bottom = g.height - kDmap_Bottom;
  for (int i = 0; i < g.count && y >= kTop && y < bottom; i++) {
    int top = kTop + RowTop(i) - g.scroll;
    if (g.rows[i].kind != kRow_Header && y >= top && y < top + RowHeight(&g.rows[i])) {
      g.cursor = i;
      return true;
    }
  }
  return false;
}

void PcScreen_Event(const SDL_Event *e, int mouse_x, int mouse_y) {
  if (!g.open)
    return;
  int action = 0;
  const char *button = NULL;
  switch (e->type) {
  case SDL_CONTROLLERBUTTONDOWN:
    g.pad = true;
    button = Names_Button(e->cbutton.button);
    action = ButtonAction(e->cbutton.button);
    break;
  case SDL_CONTROLLERAXISMOTION: {
    // A push counts once, until the stick or the trigger is back.
    int axis = e->caxis.axis, value = e->caxis.value;
    bool stick = axis <= SDL_CONTROLLER_AXIS_LEFTY, trigger = axis >= SDL_CONTROLLER_AXIS_TRIGGERLEFT;
    if (!stick && !trigger)
      return;
    bool *held = stick ? &g.stick[axis] : &g.trigger[axis - SDL_CONTROLLER_AXIS_TRIGGERLEFT];
    int far = value < 0 ? -value : value;
    if (far < 10000)
      *held = false;
    if (*held || far < 18000)
      return;
    *held = g.pad = true;
    if (stick)
      action = axis == SDL_CONTROLLER_AXIS_LEFTX ? (value < 0 ? kDo_Left : kDo_Right) : (value < 0 ? kDo_Up : kDo_Down);
    else
      button = axis == SDL_CONTROLLER_AXIS_TRIGGERLEFT ? "L2" : "R2";
    break;
  }
  case SDL_KEYDOWN:
    g.pad = false;
    action = KeyAction(&e->key);
    break;
  case SDL_MOUSEMOTION:
    g.pad = false;
    if (!g.wait)
      PointAt(mouse_y);
    return;
  case SDL_MOUSEWHEEL:
    action = e->wheel.y > 0 ? kDo_Up : kDo_Down;
    break;
  case SDL_MOUSEBUTTONDOWN:
    if (e->button.button == SDL_BUTTON_RIGHT)
      action = kDo_Back;
    else if (e->button.button == SDL_BUTTON_LEFT && !g.wait && PointAt(mouse_y))
      action = kDo_Choose;
    break;
  case SDL_DROPFILE:
    EndWait();
    g.message = Files_IsFolder(e->drop.file) ? AddFolder(e->drop.file, SDL_GetWindowFromID(e->drop.windowID)) : Files_Add(e->drop.file);
    SDL_free(e->drop.file);
    return;
  }
  if (!g.wait) {
    Do(action);
  } else if (button) {
    if (g.wait == kWait_Button)
      TakeItem(button);
  } else {
    WaitEvent(e);
  }
}

// ---- Drawing

// What stands at the right of a row.
static void RowValue(const Row *row, char *out, int size) {
  const char *value = "", *slash;
  char item[64];
  const Setting *s = &kSettings[row->id];
  switch (row->kind) {
  case kRow_Style: value = Settings_Style() == row->id ? "*" : ""; break;
  case kRow_Page: case kRow_MusicPage: value = ">"; break;
  case kRow_Music: value = Files_MusicIsOn() ? "On" : "Off"; break;
  case kRow_Sync:
    value = Sync_Folder();
    for (const char *s = value; *s; s++)
      if ((*s == '/' || *s == '\\') && s[1])
        value = s + 1;
    value = *value ? value : "None";
    break;
  case kRow_AspectOption: value = Settings_AspectOption(row->index) ? "On" : "Off"; break;
  case kRow_Sprite:
    value = Settings_Get(Settings_Find("Graphics", "LinkGraphics"));
    slash = strrchr(value, '/');
    value = !*value ? "Link" : slash ? slash + 1 : value;
    snprintf(out, size, "%.*s", (int)strlen(value) - (strstr(value, ".zspr") ? 5 : 0), value);
    return;
  case kRow_Setting:
    value = Settings_Get(row->id);
    if (s->kind == kSetting_Toggle || s->kind == kSetting_NumericToggle) {
      value = Settings_IsOn(row->id) ? "On" : "Off";
    } else if (s->kind == kSetting_Aspect) {
      value = kAspectRatios[Settings_Ratio()];
    } else if (s->kind == kSetting_Integer) {
      snprintf(out, size, "%s%s", value, s->list[2]);
      return;
    } else if (s->kind == kSetting_Choice) {
      const char *now = value;
      for (int i = 0; s->list[i]; i += 2)
        if (!strcmp(s->list[i], now))
          value = s->list[i + 1];
    } else if (g.wait && row == &g.rows[g.cursor]) {
      value = g.wait == kWait_Key ? "Press a key..." : g.wait == kWait_Button ? "Press a button..." : g.text;
    } else if (s->kind == kSetting_Keys || s->kind == kSetting_Buttons) {
      Settings_GetItem(row->id, row->index, item, sizeof(item));
      value = s->kind == kSetting_Buttons ? Names_ButtonLabel(item) : *item ? item : "None";
    } else if (!*value) {
      value = "None";
    }
    break;
  }
  snprintf(out, size, "%s", value);
}

static int DrawWrapped(DmapCanvas *cv, int x, int y, int width, const char *text, uint32 color) {
  while (*text) {
    char line[128];
    int fits = 0;
    for (int n = 0; n < (int)sizeof(line) - 1; n++) {
      if (!text[n] || text[n] == ' ') {
        snprintf(line, sizeof(line), "%.*s", n, text);
        if (fits && Dmap_TextWidth(line, kDmap_FontScale) > width)
          break;
        fits = n;
      }
      if (!text[n])
        break;
    }
    if (!fits)
      fits = IntMin((int)strlen(text), (int)sizeof(line) - 1);
    snprintf(line, sizeof(line), "%.*s", fits, text);
    Dmap_Text(cv, x, y, line, kDmap_FontScale, color);
    y += kLine;
    text += fits;
    text += strspn(text, " ");
  }
  return y;
}

static const char *RowHelp(const Row *row) {
  static char text[512];
  switch (row->kind) {
  case kRow_Style: return kSettingStyles[row->id].summary;
  case kRow_Sprite: return "Changes how Link looks. Drop a .zspr file on this window to add it.";
  case kRow_Music: return Pages_MusicHelp();
  case kRow_MusicPage: return "Opens the page of the Master Orchestral Set by JUD6MENT, where the tracks come from.";
  case kRow_Sync:
    snprintf(text, sizeof(text), "%s%s", Pages_SyncHelp(), *Sync_Folder() ? " A press ends the sync." : "");
    return text;
  case kRow_Close: return "The game goes on where it was. After a change it starts again in place.";
  case kRow_Quit: return "Ends the game. With Autosave on, it goes on from here at the next start.";
  case kRow_ResetPage: return "Gives each setting of this page its default.";
  case kRow_Setting:
    if (kSettings[row->id].kind == kSetting_Buttons)
      return "Choose the row, then press the button on the controller. A button that another row has changes places "
             "with it. The left stick always moves Link.";
    return row->help;
  case kRow_AspectOption: return row->help;
  default: return "";
  }
}

static void DrawHelp(DmapCanvas *cv, int x, int width) {
  const Row *row = &g.rows[g.cursor];
  const char *needs[4], *error = Settings_Error();
  char item[64];
  int y = kTop + 12, w = width - 40;
  Dmap_Fill(cv, x, kTop, width, cv->h - kTop - kDmap_Bottom, kPanel, 256);
  Dmap_Fill(cv, x, kTop, width, 3, kGold, 256);
  x += 20;
  y = DrawWrapped(cv, x, y, w, row->label, kDmap_TitleColor) + 4;
  if (error)
    y = DrawWrapped(cv, x, y, w, error, kWarn);
  if (g.message)
    y = DrawWrapped(cv, x, y, w, g.message, 0xa0f0a0);
  if (row->kind == kRow_Music && Music_Status())
    y = DrawWrapped(cv, x, y, w, Music_Status(), kGold);
  for (int i = 0, n = row->kind == kRow_Setting ? Settings_Missing(row->id, needs) : 0; i < n; i++)
    y = DrawWrapped(cv, x, y, w, needs[i], kWarn);
  y = DrawWrapped(cv, x, y, w, RowHelp(row), kText);
  if (row->kind == kRow_Setting && kSettings[row->id].kind == kSetting_Keys) {
    Settings_GetItem(row->id, row->index, item, sizeof(item));
    if (Settings_KeyIsDouble(item))
      y = DrawWrapped(cv, x, y, w, "Another command has this key too. The game uses only the first one.", kWarn);
    y = DrawWrapped(cv, x, y, w, "Delete takes the key away.", kDim);
  }
  if (Settings_Style() == kStyle_Custom && row->kind == kRow_Style)
    y = DrawWrapped(cv, x, y, w, "Now: Custom. The settings match no style.", kDim);
  g.help_bottom = y;
}

void PcScreen_Draw(DmapCanvas *cv) {
  g.height = cv->h;
  Dmap_Fill(cv, 0, 0, cv->w, cv->h, kDmap_Frame, 256);
  Dmap_Text(cv, kDmap_Side, kDmap_TitleY, kPageNames[g.page], kDmap_FontScale, kDmap_TitleColor);

  // The list scrolls only when the cursor would leave it.
  int view = cv->h - kTop - kDmap_Bottom, top = RowTop(g.cursor), end = top + kRowHeight;
  g.scroll = IntMin(g.scroll, IntMax(top - kRowHeight - 6, 0));  // with the header above it
  g.scroll = IntMax(g.scroll, end - view);
  int list = cv->w * 13 / 24, right = list - 16;
  DmapCanvas rows = *cv;
  rows.clip_y0 = kTop, rows.clip_y1 = cv->h - kDmap_Bottom, rows.clip_x1 = list;
  for (int i = 0, y = kTop - g.scroll; i < g.count; y += RowHeight(&g.rows[i++])) {
    const Row *row = &g.rows[i];
    if (y + RowHeight(row) <= kTop || y >= rows.clip_y1)
      continue;
    if (row->kind == kRow_Header) {
      Dmap_Text(&rows, kDmap_Side, y + 8, row->label, kDmap_FontScale, kGold);
      continue;
    }
    if (i == g.cursor)
      Dmap_Fill(&rows, 8, y, list - 8, kRowHeight, kChosen, 256);
    bool dim = MissesNeed(row) || (row->kind == kRow_AspectOption && row->index != kAspect_240Lines && !Settings_Ratio());
    int x = Dmap_Text(&rows, kDmap_Side + 12, y + 3, row->label, kDmap_FontScale, dim ? kDim : kText) + 20;
    char value[256];
    RowValue(row, value, sizeof(value));
    if (row->kind == kRow_Style) {
      if (*value)
        Dmap_CheckMark(&rows, right - 24, y + 8, 3, kValue);
      continue;
    }
    // A long value shows its end, for example a path.
    const char *shown = value;
    while (*shown && Dmap_TextWidth(shown, kDmap_FontScale) > right - x)
      shown++;
    Dmap_Text(&rows, right - Dmap_TextWidth(shown, kDmap_FontScale), y + 3, shown, kDmap_FontScale, dim ? kDim : kValue);
  }
  if (g.count && RowTop(g.count) > view) {  // where the list stands
    int all = RowTop(g.count);
    Dmap_Fill(cv, list, kTop + g.scroll * view / all, 4, view * view / all, kDim, 256);
  }
  DrawHelp(cv, list + 16, cv->w - list - 16 - kDmap_Side);
  Dmap_DrawHint(cv, g.wait == kWait_Text ? "Return Save   Escape Cancel" : g.wait ? "Escape Cancel"
                    : g.pad ? "\5 Choose and change   \1 OK   \2 Back   \3 Default   Start Close"
                            : "Arrows Choose and change   Return OK   Escape Back   Delete Default");
}

const char *PcScreen_Row(char *value, int size) {
  value[0] = 0;
  if (!g.open)
    return "";
  RowValue(&g.rows[g.cursor], value, size);
  return g.rows[g.cursor].label;
}

int PcScreen_HelpBottom(void) { return g.help_bottom; }
bool PcScreen_IsOpen(void) { return g.open; }

void PcScreen_Open(void) {
  Settings_Load();
  memset(&g, 0, sizeof(g));
  g.open = true;
  g.pad = Launcher_IsConsole(kConsole_Product);  // it has no keyboard
  g.main_cursor = 1 + IntMax(Settings_Style(), 0);
  OpenPage(kPage_Main);
}

void PcScreen_FromWindow(int window_w, int window_h, int w, int h, bool fills, int *x, int *y) {
  float across = (float)w / window_w, down = (float)h / window_h;
  if (!fills)
    across = down = SDL_max(across, down);
  *x = w / 2 + (int)((*x - window_w / 2) * across);
  *y = h / 2 + (int)((*y - window_h / 2) * down);
}

void PcScreen_NameButtons(void) {
  static const char kLetters[] = "ABXY";
  bool console = Launcher_IsConsole(kConsole_Product);
  for (int i = 0; i < 4; i++) {
    char item[64] = "";
    if (console)
      Settings_GetItem(Settings_Find("GamepadMap", "Controls"), 6 + i, item, sizeof(item));
    const char *at = item[0] && !item[1] ? strchr(kLetters, item[0]) : NULL;
    g_host_buttons[i] = at ? (int)(at - kLetters) : i;
  }
}

bool PcScreen_Run(SDL_Window *window, const struct RendererFuncs *funcs, int w, int h) {
  int cursor = SDL_ShowCursor(SDL_ENABLE);
  bool quit = false;
  PcScreen_Open();
  for (int i = 0; i < 4; i++)  // this screen means the controller's own letters
    g_host_buttons[i] = i;
  while (g.open && !quit) {
    int window_w, window_h, x, y, pitch;
    uint8 *pixels;
    funcs->BeginDraw(w, h, &pixels, &pitch);
    PcScreen_Draw(&(DmapCanvas) { (uint32 *)pixels, pitch / 4, w, h, 0, 0, w, h });
    funcs->EndDraw();
    SDL_GetWindowSize(window, &window_w, &window_h);
    SDL_Event e;
    // Nothing moves by itself here.
    for (bool more = SDL_WaitEventTimeout(&e, 100); more && g.open; more = SDL_PollEvent(&e)) {
      if (e.type == SDL_CONTROLLERDEVICEADDED)
        SDL_GameControllerOpen(e.cdevice.which);
      quit |= e.type == SDL_QUIT;
      SDL_GetMouseState(&x, &y);
      PcScreen_FromWindow(window_w, window_h, w, h, g_config.ignore_aspect_ratio, &x, &y);
      PcScreen_Event(&e, x, y);
    }
  }
  SDL_ShowCursor(cursor);
  PcScreen_NameButtons();
  // The game's loop ends at the event, which saves the game.
  if (quit || g.quit)
    SDL_PushEvent(&(SDL_Event) { SDL_QUIT });
  bool changed = !quit && !g.quit && Settings_Changed();
#ifdef _WIN32
  // The game starts again now. Its end unloads OPENGL32.DLL, and Windows can put that in another place
  // the next time. Parallels' driver stays and still calls the old place, so OPENGL32.DLL stays too.
  if (changed)
    SDL_LoadObject("OPENGL32.DLL");
#endif
  return changed;
}
