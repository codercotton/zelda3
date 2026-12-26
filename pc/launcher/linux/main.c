// The launcher on Linux, in GTK 4 and libadwaita: it sets up the game, starts it, and has every
// setting. The Mac's launcher (launcher/) is the model, and the rules are the shared ones of pc/.
// It needs GTK 4.6 and libadwaita 1.1, which Ubuntu 22.04 has, so no newer widget is used.
#include <adwaita.h>
#include <SDL.h>
#include <unistd.h>
#include "pc/launcher/console.h"
#include "pc/launcher/core.h"
#include "pc/music.h"
#include "pc/names.h"
#include "pc/pages.h"
#include "pc/settings.h"
#include "pc/setup.h"
#include "pc/sync.h"

typedef struct Row {
  PageRow page;
  GtkWidget *row, *control, *reset;
  char value[64];  // of the key or the button
} Row;

static struct {
  GtkApplication *app;
  char *program;  // the game
  GtkWidget *window, *toasts, *dot, *title, *detail, *open_settings, *play;
  GtkWidget *setup, *setup_text;
  GtkWidget *settings, *settings_toasts, *pages, *page_view;
  GtkWidget *styles[4], *look, *music, *sync, *sync_end;
  GSubprocess *game;
  int page, count, waits;  // the row that waits for a key or a button, or -1
  Row rows[kPage_MaxRows];
  bool updating;           // the controls get the values, and are not the player's
  GThread *pads;
  gint pads_stop;
  bool pad_found;
} g;

static void Refresh(void);
static void ShowSetup(const char *error);

void NORETURN Die(const char *error) {
  g_printerr("Error: %s\n", error);
  exit(1);
}

// ---- Small helpers

static GtkWidget *Label(const char *text, const char *style) {
  GtkWidget *label = gtk_label_new(text);
  gtk_widget_add_css_class(label, style);
  gtk_label_set_wrap(GTK_LABEL(label), TRUE);
  return label;
}

static void Name(GtkWidget *widget, const char *name) {
  gtk_accessible_update_property(GTK_ACCESSIBLE(widget), GTK_ACCESSIBLE_PROPERTY_LABEL, name, -1);
}

static GtkWidget *Button(const char *name, const char *icon, const char *style, GCallback clicked, gpointer data) {
  GtkWidget *button = icon ? gtk_button_new_from_icon_name(icon) : gtk_button_new_with_label(name);
  if (icon) {
    gtk_widget_set_tooltip_text(button, name);
    Name(button, name);
  }
  gtk_widget_add_css_class(button, style);
  gtk_widget_set_valign(button, GTK_ALIGN_CENTER);
  g_signal_connect(button, "clicked", clicked, data);
  return button;
}

// A click changes a switch at the end of its animation, and a set of any value ends that early.
static void SetSwitch(GtkWidget *control, bool on) {
  if (gtk_switch_get_active(GTK_SWITCH(control)) != on)
    gtk_switch_set_active(GTK_SWITCH(control), on);
}

// The titles and texts of the rows are Pango markup.
static void SetTexts(GtkWidget *row, const char *title, const char *text) {
  char *a = g_markup_escape_text(title, -1), *b = g_markup_escape_text(text, -1);
  adw_preferences_row_set_title(ADW_PREFERENCES_ROW(row), a);
  adw_action_row_set_subtitle(ADW_ACTION_ROW(row), b);
  g_free(a), g_free(b);
}

static void Tell(const char *text) {
  if (!text)
    return;
  char *title = g_markup_escape_text(text, -1);
  adw_toast_overlay_add_toast(ADW_TOAST_OVERLAY(g.settings ? g.settings_toasts : g.toasts), adw_toast_new(title));
  g_free(title);
}

// After each change of a setting.
static void Changed(void) {
  Tell(Settings_Error());
  Refresh();
}

// ---- The player's files: dropped on a window, or chosen

static void SaveAnswer(GtkDialog *dialog, int answer, char *folder) {
  gtk_window_destroy(GTK_WINDOW(dialog));
  if (answer == kSync_TheirSaves || answer == kSync_MySaves)
    Sync_Choose(folder, answer);
  Changed();
}

static void TakeFolder(const char *folder) {
  if (!Sync_HasSaves(folder)) {
    Sync_Choose(folder, kSync_Newest);
    Changed();
    return;
  }
  GtkWidget *dialog = gtk_message_dialog_new(GTK_WINDOW(g.settings ? g.settings : g.window), GTK_DIALOG_MODAL, GTK_MESSAGE_QUESTION, GTK_BUTTONS_NONE, "This folder has saves");
  gtk_window_set_title(GTK_WINDOW(dialog), "This folder has saves");
  gtk_message_dialog_format_secondary_text(GTK_MESSAGE_DIALOG(dialog), "Which saves do you want to keep? They replace the others on each device.");
  gtk_dialog_add_buttons(GTK_DIALOG(dialog), "Cancel", GTK_RESPONSE_CANCEL, "The saves here", kSync_MySaves, "The folder's saves", kSync_TheirSaves, NULL);
  g_signal_connect_data(dialog, "response", G_CALLBACK(SaveAnswer), g_strdup(folder), (GClosureNotify)g_free, 0);
  gtk_window_present(GTK_WINDOW(dialog));
}

static void TakeFile(const char *path) {
  if (g.game) {
    Tell("Stop the game first.");
  } else if (Files_IsFolder(path)) {
    TakeFolder(path);
  } else if (g.setup) {
    const char *error = Setup_TakeRom(path);
    if (error) {
      gtk_label_set_text(GTK_LABEL(g.setup_text), error);
      gtk_widget_add_css_class(g.setup_text, "error");
    } else {
      gtk_window_destroy(GTK_WINDOW(g.setup));
      Tell("The game is ready.");
    }
    Refresh();
  } else {
    Tell(Files_Add(path));
    Changed();
  }
}

static gboolean TakeDropped(char *path) {
  TakeFile(path);
  g_free(path);
  return G_SOURCE_REMOVE;
}

// The file waits for the end of the drop, because it can close the window.
static gboolean Dropped(GtkDropTarget *target, const GValue *value) {
  for (GSList *file = g_value_get_boxed(value); file; file = file->next) {
    char *path = g_file_get_path(file->data);
    if (path)
      g_idle_add((GSourceFunc)TakeDropped, path);
  }
  return TRUE;
}

static void TakesFiles(GtkWidget *window) {
  GtkDropTarget *target = gtk_drop_target_new(GDK_TYPE_FILE_LIST, GDK_ACTION_COPY);
  g_signal_connect(target, "drop", G_CALLBACK(Dropped), NULL);
  gtk_widget_add_controller(window, GTK_EVENT_CONTROLLER(target));
}

static void Chosen(GtkNativeDialog *dialog, int answer, gpointer shader) {
  GFile *file = answer == GTK_RESPONSE_ACCEPT ? gtk_file_chooser_get_file(GTK_FILE_CHOOSER(dialog)) : NULL;
  char *path = file ? g_file_get_path(file) : NULL;
  g_object_unref(dialog);
  if (path && shader) {
    Settings_Set(Settings_Find("Graphics", "Shader"), path);
    Changed();
  } else if (path) {
    TakeFile(path);
  }
  g_free(path);
  g_clear_object(&file);
}

// |patterns|: the names of the files, or NULL for a folder.
static void ChooseFile(const char *title, const char *patterns, bool shader) {
  GtkFileChooserNative *dialog = gtk_file_chooser_native_new(title, GTK_WINDOW(g.setup ? g.setup : g.settings ? g.settings : g.window),
      patterns ? GTK_FILE_CHOOSER_ACTION_OPEN : GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER, NULL, NULL);
  gtk_native_dialog_set_modal(GTK_NATIVE_DIALOG(dialog), TRUE);
  if (patterns) {
    GtkFileFilter *filter = gtk_file_filter_new();
    char **each = g_strsplit(patterns, " ", -1);
    for (int i = 0; each[i]; i++)
      gtk_file_filter_add_pattern(filter, each[i]);
    g_strfreev(each);
    gtk_file_filter_set_name(filter, patterns);
    gtk_file_chooser_add_filter(GTK_FILE_CHOOSER(dialog), filter);
  }
  g_signal_connect(dialog, "response", G_CALLBACK(Chosen), shader ? dialog : NULL);
  gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
}

static void ChooseRom(void) { ChooseFile("Choose your ROM", "*.sfc *.smc *.SFC *.SMC", false); }
static void ChooseLook(void) { ChooseFile("Choose a sprite", "*.zspr", false); }
static void ChooseMusic(void) { ChooseFile("Choose the zip of an MSU-1 music pack", "*.zip", false); }
static void ChooseShader(void) { ChooseFile("Choose a shader", "*.glsl *.glslp", true); }
static void ChooseFolder(void) { ChooseFile("Choose the sync folder", NULL, false); }

// ---- The rows of a page

static void EndWait(void) {
  g.waits = -1;
  Refresh();
}

static void Waits(GtkWidget *button, Row *row) {
  int index = row - g.rows;
  g.waits = g.waits == index ? -1 : index;
  Refresh();
}

static void TakeItem(const char *item) {
  Row *row = &g.rows[g.waits];
  g.waits = -1;
  Settings_SetItem(row->page.id, row->page.index, item);
  Changed();
}

static void ClearItem(GtkWidget *button, Row *row) {
  Settings_SetItem(row->page.id, row->page.index, "");
  Changed();
}

static void ResetRow(GtkWidget *button, Row *row) {
  int id = row->page.id;
  Settings_Reset(&id, 1);
  Changed();
}

static void SwitchTurned(GtkSwitch *control, GParamSpec *spec, Row *row) {
  if (g.updating)
    return;
  bool on = gtk_switch_get_active(control);
  if (row->page.option)
    Settings_TurnAspectOption(row->page.index, on);
  else
    Settings_Turn(row->page.id, on);
  Changed();
}

static void ChoiceMade(AdwComboRow *control, GParamSpec *spec, Row *row) {
  const Setting *s = &kSettings[row->page.id];
  int at = adw_combo_row_get_selected(control);
  if (g.updating || at == (int)GTK_INVALID_LIST_POSITION)
    return;
  if (s->kind == kSetting_Aspect)
    Settings_SetRatio(at);
  else if (s->kind == kSetting_Buttons)
    Settings_SetItem(row->page.id, row->page.index, at ? kPadButtons[2 * (at - 1)] : "");
  else if (at < (int)g_strv_length((char **)s->list) / 2)  // the one after them is the player's own value
    Settings_Set(row->page.id, s->list[2 * at]);
  Changed();
}

static void NumberChanged(GtkWidget *control, Row *row) {
  if (g.updating)
    return;
  char value[16];
  if (kSettings[row->page.id].kind == kSetting_Percent)
    snprintf(value, sizeof(value), "%d%%", (int)(gtk_range_get_value(GTK_RANGE(control)) / 5 + .5) * 5);
  else
    snprintf(value, sizeof(value), "%d", gtk_spin_button_get_value_as_int(GTK_SPIN_BUTTON(control)));
  if (strcmp(value, Settings_Get(row->page.id))) {
    Settings_Set(row->page.id, value);
    Changed();
  }
}

static char *PercentText(GtkScale *scale, double value) { return g_strdup_printf("%d%%", (int)(value / 5 + .5) * 5); }

static void TextDone(GtkWidget *control, Row *row) {
  const char *text = gtk_editable_get_text(GTK_EDITABLE(row->control));
  if (!g.updating && strcmp(text, Settings_Get(row->page.id))) {
    Settings_Set(row->page.id, text);
    Changed();
  }
}

static void TextLeft(GtkEventController *focus, Row *row) { TextDone(NULL, row); }

// |step|: 2 for a list of pairs, a value and its text.
static GtkWidget *Combo(const char *const *texts, int step) {
  GtkStringList *list = gtk_string_list_new(NULL);
  for (; *texts; texts += step)
    gtk_string_list_append(list, texts[step - 1]);
  GtkWidget *row = adw_combo_row_new();
  adw_combo_row_set_model(ADW_COMBO_ROW(row), G_LIST_MODEL(list));
  g_object_unref(list);
  return row;
}

static void AddRow(GtkWidget *group, Row *row) {
  const Setting *s = &kSettings[row->page.id];
  GtkWidget *control = NULL;
  if (row->page.option || s->kind == kSetting_Toggle || s->kind == kSetting_NumericToggle) {
    control = gtk_switch_new();
    g_signal_connect(control, "notify::active", G_CALLBACK(SwitchTurned), row);
  } else if (s->kind == kSetting_Integer) {
    control = gtk_spin_button_new_with_range(atoi(s->list[0]), atoi(s->list[1]), 1);
    g_signal_connect(control, "value-changed", G_CALLBACK(NumberChanged), row);
  } else if (s->kind == kSetting_Percent) {
    control = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, 0, 100, 5);
    gtk_widget_set_size_request(control, 220, -1);
    gtk_scale_set_draw_value(GTK_SCALE(control), TRUE);
    gtk_scale_set_value_pos(GTK_SCALE(control), GTK_POS_RIGHT);
    gtk_scale_set_format_value_func(GTK_SCALE(control), (GtkScaleFormatValueFunc)PercentText, NULL, NULL);
    g_signal_connect(control, "value-changed", G_CALLBACK(NumberChanged), row);
  } else if (s->kind == kSetting_Text) {
    control = gtk_entry_new();
    gtk_editable_set_width_chars(GTK_EDITABLE(control), 22);
    g_signal_connect(control, "activate", G_CALLBACK(TextDone), row);
    GtkEventController *focus = gtk_event_controller_focus_new();
    g_signal_connect(focus, "leave", G_CALLBACK(TextLeft), row);
    gtk_widget_add_controller(control, focus);
  } else if (s->kind == kSetting_Keys) {
    // With a label of its own, the button keeps the name of its row.
    control = gtk_button_new();
    gtk_button_set_child(GTK_BUTTON(control), gtk_label_new(""));
    gtk_widget_set_size_request(control, 130, -1);
    g_signal_connect(control, "clicked", G_CALLBACK(Waits), row);
  }
  if (control) {
    row->row = adw_action_row_new();
  } else {
    row->row = control = s->kind == kSetting_Aspect ? Combo(kAspectRatios, 1) : Combo(s->kind == kSetting_Buttons ? kPadButtons : s->list, 2);
    if (s->kind == kSetting_Buttons) {
      GListModel *old = adw_combo_row_get_model(ADW_COMBO_ROW(control));
      gtk_string_list_splice(GTK_STRING_LIST(old), 0, 0, (const char *const[]) { "None", NULL });
    }
    g_signal_connect(control, "notify::selected", G_CALLBACK(ChoiceMade), row);
  }
  row->control = control;
  if (s->kind == kSetting_Buttons) {
    char *name = g_strdup_printf("Press the button for %s", row->page.label);
    row->control = Button(name, "zelda3-pad-symbolic", "flat", G_CALLBACK(Waits), row);
    adw_action_row_add_suffix(ADW_ACTION_ROW(row->row), row->control);
    g_free(name);
  } else {
    char *name = g_strdup_printf(s->kind == kSetting_Keys ? "Remove the key of %s" : "Reset %s", row->page.label);
    row->reset = Button(name, s->kind == kSetting_Keys ? "edit-clear-symbolic" : "zelda3-reset-symbolic", "flat",
                        s->kind == kSetting_Keys ? G_CALLBACK(ClearItem) : G_CALLBACK(ResetRow), row);
    adw_action_row_add_suffix(ADW_ACTION_ROW(row->row), row->reset);
    g_free(name);
  }
  if (!strcmp(s->key, "Shader") || !strcmp(s->key, "LinkGraphics"))
    adw_action_row_add_suffix(ADW_ACTION_ROW(row->row), Button("Choose…", "document-open-symbolic", "flat", !strcmp(s->key, "Shader") ? ChooseShader : ChooseLook, NULL));
  if (control != row->row) {
    gtk_widget_set_valign(control, GTK_ALIGN_CENTER);
    adw_action_row_add_suffix(ADW_ACTION_ROW(row->row), control);
    adw_action_row_set_activatable_widget(ADW_ACTION_ROW(row->row), control);
  }
  adw_preferences_group_add(ADW_PREFERENCES_GROUP(group), row->row);
}

static void UpdateRow(Row *row) {
  const Setting *s = &kSettings[row->page.id];
  const char *needs[4], *value = Settings_Get(row->page.id);
  int missing = row->page.option ? 0 : Settings_Missing(row->page.id, needs), at = -1;
  bool waits = g.waits == row - g.rows;
  // A list of keys has its text once, at its header.
  GString *text = g_string_new(s->kind == kSetting_Keys || s->kind == kSetting_Buttons ? "" : row->page.help);
  for (int i = 0; i < missing; i++)
    g_string_append_printf(text, "%s%s", text->len ? "\n" : "", needs[i]);
  gtk_widget_set_sensitive(row->row, !missing && (!row->page.option || row->page.index == kAspect_240Lines || Settings_Ratio()));
  if (row->page.option) {
    SetSwitch(row->control, Settings_AspectOption(row->page.index));
  } else if (s->kind == kSetting_Toggle || s->kind == kSetting_NumericToggle) {
    SetSwitch(row->control, Settings_IsOn(row->page.id));
  } else if (s->kind == kSetting_Integer) {
    gtk_spin_button_set_value(GTK_SPIN_BUTTON(row->control), atoi(value));
  } else if (s->kind == kSetting_Percent) {
    gtk_range_set_value(GTK_RANGE(row->control), atoi(value));
  } else if (s->kind == kSetting_Text) {
    if (strcmp(gtk_editable_get_text(GTK_EDITABLE(row->control)), value))
      gtk_editable_set_text(GTK_EDITABLE(row->control), value);
  } else if (s->kind == kSetting_Aspect) {
    adw_combo_row_set_selected(ADW_COMBO_ROW(row->row), Settings_Ratio());
  } else if (s->kind == kSetting_Choice) {
    int count = 0;
    for (; s->list[2 * count]; count++)
      if (!strcmp(s->list[2 * count], value))
        at = count;
    if (at < 0) {  // the player wrote a value of their own in the file
      GtkStringList *list = GTK_STRING_LIST(adw_combo_row_get_model(ADW_COMBO_ROW(row->row)));
      gtk_string_list_splice(list, count, g_list_model_get_n_items(G_LIST_MODEL(list)) - count, (const char *const[]) { *value ? value : "Not set", NULL });
      at = count;
    }
    adw_combo_row_set_selected(ADW_COMBO_ROW(row->row), at);
  } else {
    Settings_GetItem(row->page.id, row->page.index, row->value, sizeof(row->value));
    if (s->kind == kSetting_Buttons) {
      GtkStringList *list = GTK_STRING_LIST(adw_combo_row_get_model(ADW_COMBO_ROW(row->row)));
      at = 0;
      for (int i = 0; kPadButtons[2 * i]; i++) {
        // The letters of a controller that came meanwhile.
        const char *label = Names_ButtonLabel(kPadButtons[2 * i]);
        if (strcmp(gtk_string_list_get_string(list, i + 1), label))
          gtk_string_list_splice(list, i + 1, 1, (const char *const[]) { label, NULL });
        if (!strcmp(kPadButtons[2 * i], row->value))
          at = i + 1;
      }
      adw_combo_row_set_selected(ADW_COMBO_ROW(row->row), at);
      if (waits)
        g_string_append(text, g.pad_found ? "Press a button… Escape cancels." : "No controller found. Escape cancels.");
    } else {
      bool twice = *row->value && Settings_KeyIsDouble(row->value);
      gtk_label_set_text(GTK_LABEL(gtk_button_get_child(GTK_BUTTON(row->control))), waits ? "Press a key…" : *row->value ? row->value : "None");
      (twice ? gtk_widget_add_css_class : gtk_widget_remove_css_class)(row->control, "error");
      if (twice)
        g_string_append(text, "Another command has this key too. The game uses only the first one.");
    }
  }
  if (row->reset)
    gtk_widget_set_visible(row->reset, s->kind == kSetting_Keys ? *row->value : !row->page.option && Settings_IsModified(row->page.id));
  SetTexts(row->row, row->page.label, text->str);
  g_string_free(text, TRUE);
}

static void ResetPage(void) {
  Pages_Reset(g.page);
  Changed();
  Tell("This page has its defaults again.");
}

static GtkWidget *Group(GtkWidget *page, const char *title, const char *text) {
  GtkWidget *group = adw_preferences_group_new();
  char *a = g_markup_escape_text(title, -1), *b = g_markup_escape_text(text, -1);
  adw_preferences_group_set_title(ADW_PREFERENCES_GROUP(group), a);
  adw_preferences_group_set_description(ADW_PREFERENCES_GROUP(group), b);
  g_free(a), g_free(b);
  adw_preferences_page_add(ADW_PREFERENCES_PAGE(page), ADW_PREFERENCES_GROUP(group));
  return group;
}

// ---- The first page: the style and the player's files

static void StyleChosen(GtkCheckButton *button, GParamSpec *spec, gpointer style) {
  if (g.updating || !gtk_check_button_get_active(button))
    return;
  Settings_ApplyStyle(GPOINTER_TO_INT(style));
  Changed();
}

static void LookChosen(AdwComboRow *row) {
  static char names[kFiles_MaxSprites][kFiles_NameSize];
  int now, count = Pages_Looks(names, &now), at = adw_combo_row_get_selected(row);
  if (g.updating || at < 0 || at > count)
    return;
  Pages_SetLook(at ? names[at - 1] : "");
  Changed();
}

static void MusicTurned(GtkSwitch *control) {
  if (g.updating)
    return;
  Files_TurnMusic(gtk_switch_get_active(control));
  Music_Check();
  Changed();
}

static void EndSync(void) {
  Sync_Choose("", kSync_Newest);
  Tell("The sync ended. The files stay in both places.");
  Refresh();
}

static void OpenMusicPage(void) { gtk_show_uri(GTK_WINDOW(g.settings), Music_Page(), GDK_CURRENT_TIME); }

static void OpenGameFolder(void) {
  char *folder = g_get_current_dir(), *uri = g_filename_to_uri(folder, NULL, NULL);
  gtk_show_uri(GTK_WINDOW(g.settings), uri, GDK_CURRENT_TIME);
  g_free(uri), g_free(folder);
}

static GtkWidget *AddPlainRow(GtkWidget *group, const char *title, const char *text) {
  GtkWidget *row = adw_action_row_new();
  SetTexts(row, title, text);
  adw_preferences_group_add(ADW_PREFERENCES_GROUP(group), row);
  return row;
}

static void AddMainPage(GtkWidget *page) {
  GtkWidget *group = Group(page, "Style", "A style changes many settings at once. Every setting is in the pages at the left.");
  GtkWidget *first = NULL;
  for (int i = 0; i < countof(g.styles); i++) {
    bool custom = !kSettingStyles[i].title;
    GtkWidget *row = AddPlainRow(group, custom ? "Custom" : kSettingStyles[i].title, custom ? "Your own mix of settings." : kSettingStyles[i].summary);
    g.styles[i] = gtk_check_button_new();
    gtk_check_button_set_group(GTK_CHECK_BUTTON(g.styles[i]), GTK_CHECK_BUTTON(first));
    first = first ? first : g.styles[i];
    gtk_widget_set_valign(g.styles[i], GTK_ALIGN_CENTER);
    adw_action_row_add_prefix(ADW_ACTION_ROW(row), g.styles[i]);
    if (!custom) {
      adw_action_row_set_activatable_widget(ADW_ACTION_ROW(row), g.styles[i]);
      g_signal_connect(g.styles[i], "notify::active", G_CALLBACK(StyleChosen), GINT_TO_POINTER(i));
    }
  }
  group = Group(page, "Your files", "");
  g.look = Combo((const char *const[]) { "Link", NULL }, 1);
  SetTexts(g.look, "Link’s look", "Add a .zspr file, or drop it on this window.");
  adw_action_row_add_suffix(ADW_ACTION_ROW(g.look), Button("Add…", NULL, "flat", ChooseLook, NULL));
  g_signal_connect(g.look, "notify::selected", G_CALLBACK(LookChosen), NULL);
  adw_preferences_group_add(ADW_PREFERENCES_GROUP(group), g.look);
  GtkWidget *row = AddPlainRow(group, "Orchestral music", "");
  g.music = gtk_switch_new();
  gtk_widget_set_valign(g.music, GTK_ALIGN_CENTER);
  adw_action_row_add_suffix(ADW_ACTION_ROW(row), Button("Choose a music pack…", "document-open-symbolic", "flat", ChooseMusic, NULL));
  adw_action_row_add_suffix(ADW_ACTION_ROW(row), g.music);
  adw_action_row_set_activatable_widget(ADW_ACTION_ROW(row), g.music);
  g_signal_connect(g.music, "notify::active", G_CALLBACK(MusicTurned), NULL);
  row = AddPlainRow(group, "The orchestral tracks", "Opens the page of the Master Orchestral Set by JUD6MENT, where the tracks come from.");
  adw_action_row_add_suffix(ADW_ACTION_ROW(row), Button("Open", NULL, "flat", OpenMusicPage, NULL));
  g.sync = AddPlainRow(group, "Sync folder", "");
  g.sync_end = Button("End the sync", NULL, "flat", EndSync, NULL);
  adw_action_row_add_suffix(ADW_ACTION_ROW(g.sync), g.sync_end);
  adw_action_row_add_suffix(ADW_ACTION_ROW(g.sync), Button("Choose…", NULL, "flat", ChooseFolder, NULL));
  group = Group(page, "The game", "");
  char *folder = g_get_current_dir();
  row = AddPlainRow(group, "Game folder", folder);
  g_free(folder);
  adw_action_row_add_suffix(ADW_ACTION_ROW(row), Button("Open", NULL, "flat", OpenGameFolder, NULL));
  row = AddPlainRow(group, "Game data", "Builds the data again from your ROM.");
  adw_action_row_add_suffix(ADW_ACTION_ROW(row), Button("Choose ROM…", NULL, "flat", ChooseRom, NULL));
}

static void UpdateMusic(void) {
  SetTexts(gtk_widget_get_ancestor(g.music, ADW_TYPE_ACTION_ROW), "Orchestral music", Music_Status() ? Music_Status() : Pages_MusicHelp());
  SetSwitch(g.music, Files_MusicIsOn());
}

static void UpdateMainPage(void) {
  static char names[kFiles_MaxSprites][kFiles_NameSize];
  int now, count = Pages_Looks(names, &now), style = Settings_Style();
  for (int i = 0; i < countof(g.styles); i++) {
    bool on = i == (style == kStyle_Custom ? countof(g.styles) - 1 : style);
    if (on)
      gtk_check_button_set_active(GTK_CHECK_BUTTON(g.styles[i]), TRUE);
    if (i == countof(g.styles) - 1)
      gtk_widget_set_visible(gtk_widget_get_ancestor(g.styles[i], ADW_TYPE_ACTION_ROW), on);
  }
  // The list changes only when it must: this can run in a signal of the list itself.
  GtkStringList *list = GTK_STRING_LIST(adw_combo_row_get_model(ADW_COMBO_ROW(g.look)));
  for (int i = 0; i < count; i++) {
    names[i][strlen(names[i]) - 5] = 0;  // .zspr
    const char *has = gtk_string_list_get_string(list, i + 1);
    if (!has || strcmp(has, names[i]))
      gtk_string_list_splice(list, i + 1, has != NULL, (const char *const[]) { names[i], NULL });
  }
  int extra = g_list_model_get_n_items(G_LIST_MODEL(list)) - count - 1;
  if (extra)
    gtk_string_list_splice(list, count + 1, extra, NULL);
  adw_combo_row_set_selected(ADW_COMBO_ROW(g.look), now);
  UpdateMusic();
  char *text = g_strdup_printf("%s%s%s", Sync_Folder(), *Sync_Folder() ? "\n" : "", Pages_SyncHelp());
  SetTexts(g.sync, "Sync folder", text);
  g_free(text);
  gtk_widget_set_visible(g.sync_end, *Sync_Folder());
}

// ---- The keys and the controllers, for the row that waits

static gboolean KeyMoved(GtkEventControllerKey *keys, unsigned keyval, unsigned keycode, GdkModifierType state, bool down) {
  if (g.waits < 0)
    return FALSE;
  // The letter of the key alone, in the player's layout.
  GdkEvent *event = gtk_event_controller_get_current_event(GTK_EVENT_CONTROLLER(keys));
  unsigned alone = 0;
  gdk_display_translate_key(gtk_widget_get_display(g.settings), keycode, 0, gdk_key_event_get_layout(event), &alone, NULL, NULL, NULL);
  int mods = (state & GDK_SHIFT_MASK ? kKey_Shift : 0) | (state & GDK_CONTROL_MASK ? kKey_Ctrl : 0) |
             (state & GDK_ALT_MASK ? kKey_Alt : 0) | (state & GDK_SUPER_MASK ? kKey_Super : 0);
  int result = Launcher_TakeKey(keycode - 8, gdk_keyval_to_unicode(alone), mods, down);
  bool key = kSettings[g.rows[g.waits].page.id].kind == kSetting_Keys;
  if (result == kKey_Cancels) {
    EndWait();
  } else if (key && result == kKey_Taken) {
    TakeItem(Launcher_KeyItem());
  } else if (key && result == kKey_Refused) {
    EndWait();
    Tell("The game cannot take this key.");
  }
  return TRUE;
}

static gboolean KeyDown(GtkEventControllerKey *keys, unsigned keyval, unsigned keycode, GdkModifierType state) {
  return KeyMoved(keys, keyval, keycode, state, true);
}
static void KeyUp(GtkEventControllerKey *keys, unsigned keyval, unsigned keycode, GdkModifierType state) {
  KeyMoved(keys, keyval, keycode, state, false);
}

static gboolean PadPressed(const char *press) {
  if (!g.pads)
    return G_SOURCE_REMOVE;
  if (g.pad_found != (press != NULL)) {
    g.pad_found = press != NULL;
    Refresh();
  }
  if (press && *press && g.waits >= 0)
    TakeItem(press);
  return G_SOURCE_REMOVE;
}

// On a thread, because SDL2 takes more than a second to open some controllers.
static gpointer ReadPads(gpointer unused) {
  Launcher_OpenPads();
  const char *last = "?";
  while (!g_atomic_int_get(&g.pads_stop)) {
    const char *press = Launcher_PadPress();
    if (press != last && (!press || *press || !last || !strcmp(last, "?")))
      g_idle_add((GSourceFunc)PadPressed, (gpointer)press);
    last = press;
    g_usleep(G_USEC_PER_SEC / 60);
  }
  Launcher_ClosePads();
  return NULL;
}

static void StopPads(void) {
  if (g.pads) {
    g_atomic_int_set(&g.pads_stop, 1);
    g_thread_join(g.pads);
    g.pads = NULL;
  }
}

// ---- The settings window

static void ShowPage(int page) {
  static const char *const kTexts[kPage_Count] = {
    [kPage_Modern] = "Optional features of this version. With all of them off, the game plays exactly like the original.",
    [kPage_Keyboard] = "Click a key, then press the new one. Escape cancels.",
    [kPage_Buttons] = "Choose the button of the controller, or click the controller and press it. Escape cancels.",
  };
  g.waits = -1, g.page = page;
  StopPads();
  GtkWidget *view = adw_preferences_page_new(), *group = NULL;
  static PageRow rows[kPage_MaxRows];
  g.count = Pages_Rows(page, rows);
  memset(g.rows, 0, sizeof(g.rows)), g.music = NULL;
  g.updating = true;
  if (page == kPage_Main)
    AddMainPage(view);
  for (int i = 0; i < g.count; i++) {
    if (!i || strcmp(rows[i].group, rows[i - 1].group)) {
      bool list = kSettings[rows[i].id].kind == kSetting_Keys || kSettings[rows[i].id].kind == kSetting_Buttons;
      char *text = g_strconcat(!i && kTexts[page] ? kTexts[page] : "", !i && kTexts[page] && list && *rows[i].help ? "\n" : "", list ? rows[i].help : "", NULL);
      group = Group(view, rows[i].group, text);
      g_free(text);
    }
    g.rows[i].page = rows[i];
    AddRow(group, &g.rows[i]);
  }
  if (g.count) {
    GtkWidget *reset = Button("Reset this page", NULL, "pill", ResetPage, NULL);
    gtk_widget_set_halign(reset, GTK_ALIGN_CENTER);
    adw_preferences_group_add(ADW_PREFERENCES_GROUP(Group(view, "", "")), reset);
  }
  g.updating = false;
  if (g.page_view)
    gtk_box_remove(GTK_BOX(g.pages), g.page_view);
  g.page_view = view;
  gtk_widget_set_hexpand(view, TRUE);
  gtk_box_append(GTK_BOX(g.pages), view);
  if (page == kPage_Buttons) {
    g.pads_stop = 0, g.pad_found = false;
    g.pads = g_thread_new("controllers", ReadPads, NULL);
  }
  Refresh();
}

static void PageChosen(GtkListBox *list, GtkListBoxRow *row) {
  if (row && g.settings)
    ShowPage(gtk_list_box_row_get_index(row));
}

static void SettingsClosed(void) {
  StopPads();
  g.settings = g.page_view = g.music = NULL, g.waits = -1, g.count = 0;
  Refresh();
}

static void ShowSettings(void) {
  if (g.settings) {
    gtk_window_present(GTK_WINDOW(g.settings));
    return;
  }
  g.settings = adw_window_new();
  gtk_window_set_title(GTK_WINDOW(g.settings), "Settings");
  gtk_window_set_transient_for(GTK_WINDOW(g.settings), GTK_WINDOW(g.window));
  gtk_window_set_default_size(GTK_WINDOW(g.settings), 940, 700);
  g_signal_connect(g.settings, "destroy", G_CALLBACK(SettingsClosed), NULL);
  TakesFiles(g.settings);
  GtkEventController *keys = gtk_event_controller_key_new();
  gtk_event_controller_set_propagation_phase(keys, GTK_PHASE_CAPTURE);
  g_signal_connect(keys, "key-pressed", G_CALLBACK(KeyDown), NULL);
  g_signal_connect(keys, "key-released", G_CALLBACK(KeyUp), NULL);
  gtk_widget_add_controller(g.settings, keys);

  GtkWidget *list = gtk_list_box_new(), *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
  gtk_widget_add_css_class(list, "navigation-sidebar");
  gtk_widget_add_css_class(list, "pages");
  for (int i = 0; i < kPage_Count; i++) {
    GtkWidget *label = gtk_label_new(i == kPage_Main ? "Style" : kPageNames[i]);
    gtk_label_set_xalign(GTK_LABEL(label), 0);
    gtk_list_box_append(GTK_LIST_BOX(list), label);
  }
  gtk_widget_set_size_request(list, 210, -1);
  g.pages = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
  gtk_widget_set_vexpand(g.pages, TRUE);
  gtk_box_append(GTK_BOX(g.pages), list);
  gtk_box_append(GTK_BOX(g.pages), gtk_separator_new(GTK_ORIENTATION_VERTICAL));
  gtk_box_append(GTK_BOX(box), adw_header_bar_new());
  gtk_box_append(GTK_BOX(box), g.pages);
  g.settings_toasts = adw_toast_overlay_new();
  adw_toast_overlay_set_child(ADW_TOAST_OVERLAY(g.settings_toasts), box);
  adw_window_set_content(ADW_WINDOW(g.settings), g.settings_toasts);
  gtk_list_box_select_row(GTK_LIST_BOX(list), gtk_list_box_get_row_at_index(GTK_LIST_BOX(list), 0));
  g_signal_connect(list, "row-selected", G_CALLBACK(PageChosen), NULL);
  ShowPage(kPage_Main);
  gtk_window_present(GTK_WINDOW(g.settings));
}

// ---- The first start

static void SetupClosed(void) { g.setup = NULL; }

static void ShowSetup(const char *error) {
  if (g.setup)
    return;
  g.setup = adw_window_new();
  gtk_window_set_title(GTK_WINDOW(g.setup), "Welcome");
  gtk_window_set_transient_for(GTK_WINDOW(g.setup), GTK_WINDOW(g.window));
  gtk_window_set_modal(GTK_WINDOW(g.setup), TRUE);
  gtk_window_set_default_size(GTK_WINDOW(g.setup), 520, -1);
  g_signal_connect(g.setup, "destroy", G_CALLBACK(SetupClosed), NULL);
  TakesFiles(g.setup);
  GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0), *body = gtk_box_new(GTK_ORIENTATION_VERTICAL, 18), *emblem = gtk_image_new_from_icon_name("com.tenneytech.zelda3");
  gtk_image_set_pixel_size(GTK_IMAGE(emblem), 96);
  gtk_box_append(GTK_BOX(body), emblem);
  g.setup_text = Label(error ? error : "The game needs your own copy of the ROM:\nThe Legend of Zelda: A Link to the Past (USA)\n\nDrop the file on this window, or choose it. The launcher keeps a copy and builds the game data from it.", error ? "error" : "body");
  gtk_label_set_justify(GTK_LABEL(g.setup_text), GTK_JUSTIFY_CENTER);
  gtk_box_append(GTK_BOX(body), g.setup_text);
  GtkWidget *choose = Button("Choose ROM…", NULL, "suggested-action", ChooseRom, NULL);
  gtk_widget_add_css_class(choose, "pill");
  gtk_widget_set_halign(choose, GTK_ALIGN_CENTER);
  gtk_box_append(GTK_BOX(body), choose);
  gtk_widget_set_margin_top(body, 12), gtk_widget_set_margin_bottom(body, 36);
  gtk_widget_set_margin_start(body, 36), gtk_widget_set_margin_end(body, 36);
  gtk_box_append(GTK_BOX(box), adw_header_bar_new());
  gtk_box_append(GTK_BOX(box), body);
  adw_window_set_content(ADW_WINDOW(g.setup), box);
  gtk_window_present(GTK_WINDOW(g.setup));
}

// ---- The launcher window

static void GameEnded(GObject *game, GAsyncResult *result, gpointer unused) {
  char *said = NULL;
  g_subprocess_communicate_utf8_finish(G_SUBPROCESS(game), result, NULL, &said, NULL);
  bool ok = g_subprocess_get_successful(G_SUBPROCESS(game));
  g_clear_object(&g.game);
  if (!gtk_widget_get_visible(g.window)) {
    g_application_quit(G_APPLICATION(g.app));
  } else {
    // The game has a settings screen of its own, for the same file.
    Settings_Load();
    Files_FitMusic();
    Music_Check();
    Refresh();
    if (!ok) {
      char *line = strrchr(g_strchomp(said ? said : g_strdup("")), '\n'), *text = g_strdup_printf("The game stopped with an error. %s", line ? line + 1 : said ? said : "");
      Tell(text);
      g_free(text);
    }
  }
  g_free(said);
}

static void Play(void) {
  if (!Files_Exist("zelda3_assets.dat")) {
    ShowSetup(NULL);
    return;
  }
  if (g.game) {
    g_subprocess_send_signal(g.game, SIGTERM);  // as a closed window: the game saves
    return;
  }
  if (g.settings)
    gtk_window_destroy(GTK_WINDOW(g.settings));
  Music_Stop();  // the game goes on with the download
  GError *error = NULL;
  g.game = g_subprocess_new(G_SUBPROCESS_FLAGS_STDERR_PIPE, &error, g.program, NULL);
  if (g.game)
    g_subprocess_communicate_utf8_async(g.game, NULL, NULL, GameEnded, NULL);
  else
    Tell(error->message), g_clear_error(&error);
  Refresh();
}

static gboolean Closed(GtkWindow *window) {
  if (!g.game)
    return FALSE;
  gtk_widget_set_visible(GTK_WIDGET(window), FALSE);  // until the game ends
  return TRUE;
}

static void Refresh(void) {
  bool ready = Files_Exist("zelda3_assets.dat");
  const char *work = Music_Status(), *play = g.game ? "Stop" : ready ? "Play" : "Set Up";
  g.updating = true;
  gtk_label_set_text(GTK_LABEL(g.title), g.game ? "Playing" : ready ? "Ready to play" : "Setup needed");
  gtk_label_set_text(GTK_LABEL(g.detail), g.game ? "The game runs in its own window." : !ready ? "Choose your ROM to set up the game." : work ? work : Launcher_Summary());
  (ready ? gtk_widget_remove_css_class : gtk_widget_add_css_class)(g.dot, "waits");
  gtk_button_set_label(GTK_BUTTON(g.play), play);
  gtk_widget_set_sensitive(g.open_settings, ready && !g.game);
  for (int i = 0; i < g.count; i++)
    UpdateRow(&g.rows[i]);
  if (g.music)
    UpdateMainPage();
  g.updating = false;
}

// The download of the music has news all the time.
static gboolean EachHalfSecond(gpointer unused) {
  static bool worked;
  bool works = Music_Status() != NULL;
  if (works || worked) {
    g.updating = true;
    if (!g.game && Files_Exist("zelda3_assets.dat"))
      gtk_label_set_text(GTK_LABEL(g.detail), works ? Music_Status() : Launcher_Summary());
    if (g.music)
      UpdateMusic();
    g.updating = false;
  }
  worked = works;
  return G_SOURCE_CONTINUE;
}

static void MakeWindow(void) {
  g.window = adw_application_window_new(g.app);
  gtk_window_set_title(GTK_WINDOW(g.window), "Zelda3");
  gtk_window_set_default_size(GTK_WINDOW(g.window), 880, 560);
  gtk_widget_add_css_class(g.window, "launcher");
  g_signal_connect(g.window, "close-request", G_CALLBACK(Closed), NULL);
  TakesFiles(g.window);

  GtkWidget *header = adw_header_bar_new(), *picture = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0), *emblem = gtk_image_new_from_icon_name("com.tenneytech.zelda3");
  adw_header_bar_set_title_widget(ADW_HEADER_BAR(header), gtk_label_new(""));
  gtk_image_set_pixel_size(GTK_IMAGE(emblem), 170);
  gtk_widget_add_css_class(emblem, "emblem");
  gtk_box_append(GTK_BOX(picture), emblem);
  gtk_box_append(GTK_BOX(picture), Label("THE LEGEND OF ZELDA", "series"));
  // The script goes over the end of "Past" and on to the right.
  GtkWidget *over = gtk_overlay_new(), *mark = Label("Definitive Version", "mark");
  gtk_label_set_wrap(GTK_LABEL(mark), FALSE);
  gtk_overlay_set_child(GTK_OVERLAY(over), Label("A Link to the Past", "title"));
  gtk_overlay_add_overlay(GTK_OVERLAY(over), mark);
  gtk_widget_set_halign(mark, GTK_ALIGN_END), gtk_widget_set_valign(mark, GTK_ALIGN_END);
  gtk_widget_set_halign(over, GTK_ALIGN_CENTER);
  gtk_box_append(GTK_BOX(picture), over);
  gtk_widget_set_valign(picture, GTK_ALIGN_CENTER);
  // A message shows over the picture, never over the buttons.
  g.toasts = adw_toast_overlay_new();
  adw_toast_overlay_set_child(ADW_TOAST_OVERLAY(g.toasts), picture);
  gtk_widget_set_vexpand(g.toasts, TRUE);

  GtkWidget *bar = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12), *texts = gtk_box_new(GTK_ORIENTATION_VERTICAL, 2);
  gtk_widget_add_css_class(bar, "bar");
  g.dot = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
  gtk_widget_add_css_class(g.dot, "dot");
  gtk_widget_set_valign(g.dot, GTK_ALIGN_CENTER);
  g.title = Label("", "heading"), g.detail = Label("", "detail");
  gtk_label_set_xalign(GTK_LABEL(g.title), 0), gtk_label_set_xalign(GTK_LABEL(g.detail), 0);
  gtk_box_append(GTK_BOX(texts), g.title);
  gtk_box_append(GTK_BOX(texts), g.detail);
  gtk_widget_set_valign(texts, GTK_ALIGN_CENTER);
  gtk_widget_set_hexpand(texts, TRUE);
  g.open_settings = Button("Settings", NULL, "plain", ShowSettings, NULL);
  g.play = Button("Play", NULL, "gold", Play, NULL);
  gtk_widget_add_css_class(g.open_settings, "pill");
  gtk_widget_add_css_class(g.play, "pill");
  gtk_box_append(GTK_BOX(bar), g.dot);
  gtk_box_append(GTK_BOX(bar), texts);
  gtk_box_append(GTK_BOX(bar), g.open_settings);
  gtk_box_append(GTK_BOX(bar), g.play);

  GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
  gtk_box_append(GTK_BOX(box), header);
  gtk_box_append(GTK_BOX(box), g.toasts);
  gtk_box_append(GTK_BOX(box), bar);
  adw_application_window_set_content(ADW_APPLICATION_WINDOW(g.window), box);
  gtk_window_set_focus(GTK_WINDOW(g.window), g.play);
}

static void Activate(void) {
  if (g.window) {
    gtk_window_present(GTK_WINDOW(g.window));
    return;
  }
  gtk_window_set_default_icon_name("com.tenneytech.zelda3");
  MakeWindow();
  bool has_ini = Settings_Load(), ready = Files_Exist("zelda3_assets.dat");
  // A ROM beside the program needs no question.
  const char *error = !has_ini ? "The file zelda3.ini is missing. It must be beside the launcher, as in the download." :
                      !ready && Files_Exist("zelda3.sfc") ? Setup_TakeRom("zelda3.sfc") : NULL;
  if (has_ini && ready)
    Sync_Run(), Files_FitMusic(), Music_Check();
  Refresh();
  gtk_window_present(GTK_WINDOW(g.window));
  if (!Files_Exist("zelda3_assets.dat") || error)
    ShowSetup(error);
  g_timeout_add(500, EachHalfSecond, NULL);
}

int main(int argc, char **argv) {
  // The files are beside the program. A file manager can start it in any folder.
  char *beside = SDL_GetBasePath();
  g.program = g_build_filename(beside, "zelda3", NULL);
  if (!Files_Exist("zelda3.ini") && chdir(beside) != 0)
    perror(beside);
  if (Launcher_IsConsole(kConsole_Product)) {
    execv(g.program, (char *[]) { g.program, NULL });
    perror(g.program);
    return 1;
  }
  g.waits = -1;
  g.app = GTK_APPLICATION(adw_application_new("com.tenneytech.zelda3", 0));
  g_signal_connect(g.app, "activate", G_CALLBACK(Activate), NULL);
  int result = g_application_run(G_APPLICATION(g.app), argc, argv);
  Music_Stop();
  return result;
}
