using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.Windows.Storage.Pickers;

namespace Zelda3;

/// Every setting, on the pages of pc/pages.c. Each row knows how to show its value: |updates|.
/// A control tells the C code only what differs from it, so a value that the code sets does nothing.
sealed partial class SettingsWindow : Window {
  readonly LauncherWindow launcher;
  readonly NavigationView pages = new() { PaneDisplayMode = NavigationViewPaneDisplayMode.Left, IsPaneToggleButtonVisible = false, IsBackButtonVisible = NavigationViewBackButtonVisible.Collapsed, IsSettingsVisible = false, OpenPaneLength = 230 };
  public readonly InfoBar Message = new() { VerticalAlignment = VerticalAlignment.Bottom, HorizontalAlignment = HorizontalAlignment.Center, Margin = new(24), MaxWidth = 640 };
  readonly List<Action> updates = [];
  StackPanel list = new();
  int page;
  Row? waits;  // for a key or a button
  Thread? pads;
  volatile bool stopPads;
  bool padFound;

  public SettingsWindow(LauncherWindow launcher) {
    this.launcher = launcher;
    Title = "Settings";
    SystemBackdrop = new MicaBackdrop();
    LauncherWindow.SetUpWindow(this, 1000, 720);
    var root = new Grid { AllowDrop = true };
    root.Children.Add(pages);
    root.Children.Add(Message);
    Content = root;
    LauncherWindow.TakesFiles(root, launcher.TakeFile);
    string[] glyphs = ["\uE771", "\uE735", "\uE713", "\uE7F4", "\uE767", "\uE9E9", "\uE765", "\uE7FC"];
    for (int i = 0; i < Core.Pages; i++)
      pages.MenuItems.Add(new NavigationViewItem { Content = i == Core.MainPage ? "Style" : Core.PageNames[i], Icon = new FontIcon { Glyph = glyphs[i] }, Tag = i });
    pages.SelectionChanged += (_, chosen) => ShowPage((int)((NavigationViewItem)chosen.SelectedItem).Tag);
    pages.SelectedItem = pages.MenuItems[0];
    // Before any control: a row can wait for Tab or Return too.
    root.PreviewKeyDown += (_, key) => key.Handled = TakeKey(key, true);
    root.PreviewKeyUp += (_, key) => key.Handled = TakeKey(key, false);
    Closed += (_, _) => StopPads();
  }

  public void Refresh() {
    foreach (var update in updates)
      update();
  }

  // ---- The parts of a page

  static Style Named(string style) => (Style)Application.Current.Resources[style];
  static TextBlock Text(string text, string style, double top = 0) => new() { Text = text, Style = Named(style), TextWrapping = TextWrapping.Wrap, Margin = new(0, top, 0, 0) };

  void Header(string title, string help = "") {
    list.Children.Add(Text(title, "BodyStrongTextBlockStyle", list.Children.Count > 0 ? 20 : 0));
    if (help != "")
      list.Children.Add(Text(help, "Help"));
  }

  /// A row with its name, a help text and its controls. Returns the row and the help text.
  (Grid, TextBlock) Card(string title, string help, params FrameworkElement[] controls) {
    var card = new Grid { Style = Named("Card") };
    card.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) });
    var texts = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
    var text = Text(help, "Help");
    texts.Children.Add(Text(title, "BodyTextBlockStyle"));
    texts.Children.Add(text);
    card.Children.Add(texts);
    foreach (var control in controls) {
      card.ColumnDefinitions.Add(new() { Width = GridLength.Auto });
      control.VerticalAlignment = VerticalAlignment.Center;
      Grid.SetColumn(control, card.ColumnDefinitions.Count - 1);
      card.Children.Add(control);
    }
    list.Children.Add(card);
    return (card, text);
  }

  static void Show(TextBlock text, string value) {
    text.Text = value;
    text.Visibility = value == "" ? Visibility.Collapsed : Visibility.Visible;
  }

  static T Name<T>(T control, string name) where T : DependencyObject {
    AutomationProperties.SetName(control, name);
    return control;
  }

  static Button Push(string text, Action act) {
    var button = new Button { Content = text };
    button.Click += (_, _) => act();
    return button;
  }

  static Button Icon(string glyph, string name, Action act) {
    var button = Name(Push("", act), name);
    button.Content = new FontIcon { Glyph = glyph, FontSize = 14 };
    button.Style = Named("DefaultButtonStyle");
    button.Background = button.BorderBrush = null;
    ToolTipService.SetToolTip(button, name);
    return button;
  }

  static ToggleSwitch Switch(string name, Func<bool> isOn, Action<bool> turn, out Action update) {
    var control = Name(new ToggleSwitch { MinWidth = 0 }, name);
    control.Toggled += (_, _) => {
      if (control.IsOn != isOn())
        turn(control.IsOn);
    };
    update = () => control.IsOn = isOn();
    return control;
  }

  /// |choices| can change. |now| is an index of them.
  static ComboBox Combo(string name, Func<IList<string>> choices, Func<int> now, Action<int> choose, out Action update) {
    var control = Name(new ComboBox { MinWidth = 180 }, name);
    control.SelectionChanged += (_, _) => {
      if (control.SelectedIndex >= 0 && control.SelectedIndex != now())
        choose(control.SelectedIndex);
    };
    update = () => {
      var wanted = choices();
      for (int i = 0; i < wanted.Count; i++) {
        if (i == control.Items.Count)
          control.Items.Add(wanted[i]);
        else if ((string)control.Items[i] != wanted[i])
          control.Items[i] = wanted[i];
      }
      while (control.Items.Count > wanted.Count)
        control.Items.RemoveAt(wanted.Count);
      control.SelectedIndex = now();
    };
    return control;
  }

  // ---- A page

  void ShowPage(int page) {
    this.page = page;
    waits = null;
    StopPads();
    updates.Clear();
    list = new StackPanel { Spacing = 4, MaxWidth = 900, Margin = new(36, 24, 36, 90) };
    if (page == Core.MainPage)
      AddMainPage();
    var rows = Core.Rows(page);
    for (int i = 0; i < rows.Length; i++) {
      if (i == 0 || rows[i].Group != rows[i - 1].Group) {
        string text = i > 0 ? "" : page switch {
          Core.ModernPage => "Optional features of this version. With all of them off, the game plays exactly like the original.",
          Core.KeyboardPage => "Click a key, then press the new one. Escape cancels.",
          Core.ButtonsPage => "Choose the button of the controller, or click the controller and press it. Escape cancels.",
          _ => "",
        };
        // A list of keys has its text once, at its header.
        if (page >= Core.KeyboardPage)
          text = string.Join("\n", new[] { text, rows[i].Help }.Where(part => part != ""));
        Header(rows[i].Group, text);
      }
      AddRow(rows[i]);
    }
    if (rows.Length > 0) {
      var reset = Push("Reset this page", () => {
        Core.Pages_Reset(page);
        launcher.Changed();
        launcher.Tell("This page has its defaults again.");
      });
      reset.HorizontalAlignment = HorizontalAlignment.Center;
      reset.Margin = new(0, 20, 0, 0);
      list.Children.Add(reset);
    }
    pages.Content = new ScrollViewer { Content = list };
    if (page == Core.ButtonsPage)
      StartPads();
    Refresh();
  }

  void AddRow(Row row) {
    int id = row.Id, kind = Core.Kind(id);
    Action update;
    FrameworkElement control;
    void Set(string value) {
      if (value != Core.Get(id)) {
        Core.Settings_Set(id, value);
        launcher.Changed();
      }
    }
    if (row.Option) {
      control = Switch(row.Label, () => Core.Settings_AspectOption(row.Index), on => { Core.Settings_TurnAspectOption(row.Index, on); launcher.Changed(); }, out update);
    } else if (kind is Core.Toggle or Core.NumericToggle) {
      control = Switch(row.Label, () => Core.Settings_IsOn(id), on => { Core.Settings_Turn(id, on); launcher.Changed(); }, out update);
    } else if (kind == Core.Aspect) {
      control = Combo(row.Label, () => Core.Ratios, Core.Settings_Ratio, i => { Core.Settings_SetRatio(i); launcher.Changed(); }, out update);
    } else if (kind == Core.Choice) {
      var values = Core.List(id);  // a value, then its text
      int Now() => Enumerable.Range(0, values.Length / 2).FirstOrDefault(i => values[2 * i] == Core.Get(id), values.Length / 2);
      List<string> Choices() {
        List<string> texts = [.. values.Where((_, i) => i % 2 == 1)];
        if (Now() == texts.Count)  // the player wrote a value of their own in the file
          texts.Add(Core.Get(id) is var own && own == "" ? "Not set" : own);
        return texts;
      }
      control = Combo(row.Label, Choices, Now, i => Set(values[2 * i]), out update);
    } else if (kind == Core.Integer) {
      var range = Core.List(id);
      var number = Name(new NumberBox { SpinButtonPlacementMode = NumberBoxSpinButtonPlacementMode.Inline, Minimum = int.Parse(range[0]), Maximum = int.Parse(range[1]) }, row.Label);
      number.ValueChanged += (_, _) => Set(double.IsNaN(number.Value) ? Core.Get(id) : ((int)number.Value).ToString());
      update = () => number.Value = int.TryParse(Core.Get(id), out int now) ? now : number.Minimum;
      control = number;
    } else if (kind == Core.Percent) {
      var slider = Name(new Slider { Minimum = 0, Maximum = 100, StepFrequency = 5, SmallChange = 5, Width = 200 }, row.Label);
      slider.ValueChanged += (_, _) => Set($"{(int)slider.Value}%");
      update = () => slider.Value = int.TryParse(Core.Get(id).TrimEnd('%'), out int now) ? now : 100;
      control = slider;
    } else if (kind == Core.Text) {
      var text = Name(new TextBox { Width = 240 }, row.Label);
      text.LostFocus += (_, _) => Set(text.Text);
      text.KeyDown += (_, key) => { if (key.Key == Windows.System.VirtualKey.Enter) Set(text.Text); };
      update = () => text.Text = Core.Get(id);
      control = text;
    } else if (kind == Core.Keys) {
      var key = Name(Push("", () => Wait(row)), row.Label);
      key.MinWidth = 140;
      update = () => {
        var now = waits == row ? "Press a key…" : Core.Item(id, row.Index) is var item && item == "" ? "None" : item;
        key.Content = now;
        AutomationProperties.SetItemStatus(key, now);  // the row's name hides the text from a screen reader
      };
      control = key;
    } else {
      // The buttons' names, with "None" first.
      control = Combo(row.Label, () => [.. Core.PadButtons.Where((_, i) => i % 2 == 0).Select(Core.ButtonLabel).Prepend("None")],
                      () => Array.IndexOf(Core.PadButtons, Core.Item(id, row.Index)) / 2 + (Core.Item(id, row.Index) == "" ? 0 : 1),
                      i => TakeItem(row, i == 0 ? "" : Core.PadButtons[2 * i - 2]), out update);
    }
    var more = new List<FrameworkElement>();
    Func<bool> clears = () => false;
    Button? clear = null;
    if (kind == Core.Buttons) {
      more.Add(Icon("\uE7FC", $"Press the button for {row.Label}", () => Wait(row)));
    } else {
      clear = kind == Core.Keys ? Icon("\uE711", $"Remove the key of {row.Label}", () => TakeItem(row, ""))
                                    : Icon("\uE7A7", $"Reset {row.Label}", () => { Core.Reset(id); launcher.Changed(); });
      more.Add(clear);
      clears = () => kind == Core.Keys ? Core.Item(id, row.Index) != "" : !row.Option && Core.Settings_IsModified(id);
    }
    if (Core.Key(id) is "Shader" or "LinkGraphics")
      more.Add(Icon("\uE838", "Choose…", Core.Key(id) == "Shader" ? async () => { if (await LauncherWindow.Choose(this, ".glsl", ".glslp") is { } path) Set(path); } : ChooseLook));
    var (card, help) = Card(row.Label, "", [.. more, control]);
    updates.Add(() => {
      update();
      var texts = new List<string>();
      if (kind < Core.Keys || kind == Core.Text)
        texts.Add(row.Help);
      var missing = row.Option ? [] : Core.Missing(id);
      texts.AddRange(missing);
      if (kind == Core.Buttons && waits == row)
        texts.Add(padFound ? "Press a button… Escape cancels." : "No controller found. Escape cancels.");
      if (kind == Core.Keys && Core.Item(id, row.Index) is var item && item != "" && Core.Settings_KeyIsDouble(item))
        texts.Add("Another command has this key too. The game uses only the first one.");
      Show(help, string.Join("\n", texts.Where(text => text != "")));
      bool usable = missing.Length == 0 && (!row.Option || row.Index == 0 || Core.Settings_Ratio() > 0);
      foreach (var part in more.Append(control).OfType<Control>())
        part.IsEnabled = usable;
      if (clear != null)
        clear.Visibility = usable && clears() ? Visibility.Visible : Visibility.Collapsed;
      card.Opacity = usable ? 1 : .6;
    });
  }

  // ---- The first page: the style and the player's files

  void AddMainPage() {
    Header("Style", "A style changes many settings at once. Every setting is in the pages at the left.");
    for (int i = 0; i <= Core.Styles.Length / 2; i++) {
      int style = i;
      bool custom = i == Core.Styles.Length / 2;
      var button = Name(new RadioButton { MinWidth = 0, GroupName = "Style" }, custom ? "Custom" : Core.Styles[2 * i]);
      button.Checked += (_, _) => {
        if (!custom && Core.Settings_Style() != style) {
          Core.Settings_ApplyStyle(style);
          launcher.Changed();
        }
      };
      var (card, _) = Card(custom ? "Custom" : Core.Styles[2 * i], custom ? "Your own mix of settings." : Core.Styles[2 * i + 1], button);
      updates.Add(() => {
        button.IsChecked = Core.Settings_Style() == (custom ? -1 : style);
        if (custom)
          card.Visibility = button.IsChecked == true ? Visibility.Visible : Visibility.Collapsed;
      });
    }
    Header("Your files");
    var look = Combo("Link’s look", () => [.. Core.Looks().Names.Select(name => name[..^5]).Prepend("Link")], () => Core.Looks().Now,
                     i => { Core.Pages_SetLook(i == 0 ? "" : Core.Looks().Names[i - 1]); launcher.Changed(); }, out var updateLook);
    Card("Link’s look", "Add a .zspr file, or drop it on this window.", Push("Add…", ChooseLook), look);
    var music = Switch("Orchestral music", Core.Files_MusicIsOn, on => { Core.Files_TurnMusic(on); Core.Music_Check(); launcher.Changed(); }, out var updateMusic);
    var (_, musicHelp) = Card("Orchestral music", "", Icon("\uE838", "Choose a music pack…", async () => { if (await LauncherWindow.Choose(this, ".zip") is { } path) launcher.TakeFile(path); }), music);
    Card("The orchestral tracks", "Opens the page of the Master Orchestral Set by JUD6MENT, where the tracks come from.", Push("Open", () => Open(Core.MusicPage)));
    var end = Push("End the sync", () => {
      Core.Sync_Choose("", Core.Newest);
      launcher.Tell("The sync ended. The files stay in both places.");
      launcher.Refresh();
    });
    var (_, syncHelp) = Card("Sync folder", "", end, Push("Choose…", async () => {
      if ((await new FolderPicker(AppWindow.Id).PickSingleFolderAsync())?.Path is { } path)
        launcher.TakeFile(path);
    }));
    Header("The game");
    Card("Game folder", Directory.GetCurrentDirectory(), Push("Open", () => Open(Directory.GetCurrentDirectory())));
    Card("Game data", "Builds the data again from your ROM.", Push("Choose ROM…", async () => { if (await LauncherWindow.Choose(this, ".sfc", ".smc") is { } path) launcher.TakeFile(path); }));
    updates.Add(() => {
      updateLook();
      updateMusic();
      Show(musicHelp, Core.MusicStatus ?? Core.MusicHelp);
      Show(syncHelp, Core.SyncFolder == "" ? Core.SyncHelp : Core.SyncFolder + "\n" + Core.SyncHelp);
      end.Visibility = Core.SyncFolder == "" ? Visibility.Collapsed : Visibility.Visible;
    });
  }

  async void ChooseLook() {
    if (await LauncherWindow.Choose(this, ".zspr") is { } path)
      launcher.TakeFile(path);
  }

  static void Open(string place) => Process.Start(new ProcessStartInfo(place) { UseShellExecute = true })?.Dispose();

  // ---- The keys and the controllers, for the row that waits

  void Wait(Row row) {
    waits = waits == row ? null : row;
    Refresh();
  }

  void TakeItem(Row row, string item) {
    waits = null;
    Core.Settings_SetItem(row.Id, row.Index, item);
    launcher.Changed();
  }

  bool TakeKey(KeyRoutedEventArgs key, bool down) {
    if (waits is not { } row)
      return false;
    // The number of the key on Linux, which pc/launcher/core.h takes. The first 88 are the same here.
    int scan = (int)key.KeyStatus.ScanCode, code = !key.KeyStatus.IsExtendedKey ? scan == 0x45 ? 119 : scan : scan switch {
      0x1C => 96, 0x1D => 97, 0x35 => 98, 0x36 => 54, 0x37 => 99, 0x38 => 100, 0x45 => 69, 0x47 => 102, 0x48 => 103, 0x49 => 104, 0x4B => 105, 0x4D => 106,
      0x4F => 107, 0x50 => 108, 0x51 => 109, 0x52 => 110, 0x53 => 111, 0x5B => 125, 0x5C => 126, 0x5D => 127, _ => 0,
    };
    int letter = char.ToLowerInvariant((char)(MapVirtualKey((uint)key.OriginalKey, 2) & 0x7FFF));
    int mods = (Held(0x10) ? 1 : 0) | (Held(0x11) ? 2 : 0) | (Held(0x12) ? 4 : 0) | (Held(0x5B) || Held(0x5C) ? 8 : 0);
    int result = Core.Launcher_TakeKey(code, letter, mods, down);
    bool wantsKey = Core.Kind(row.Id) == Core.Keys;
    if (result == Core.KeyCancels)
      Wait(row);
    else if (wantsKey && result == Core.KeyTaken)
      TakeItem(row, Core.KeyItem);
    else if (wantsKey && result == Core.KeyRefused) {
      Wait(row);
      launcher.Tell("The game cannot take this key.");
    }
    return true;
  }

  static bool Held(int key) => GetKeyState(key) < 0;
  [LibraryImport("user32.dll")] private static partial short GetKeyState(int key);
  [LibraryImport("user32.dll", EntryPoint = "MapVirtualKeyW")] private static partial uint MapVirtualKey(uint code, uint how);

  /// On a thread, because SDL2 takes more than a second to open some controllers.
  void StartPads() {
    stopPads = padFound = false;
    pads = new Thread(() => {
      Core.Launcher_OpenPads();
      for (bool found = false; !stopPads; Thread.Sleep(16)) {
        var press = Core.PadPress();
        if (found != (press != null) || !string.IsNullOrEmpty(press))
          DispatcherQueue.TryEnqueue(() => TakePress(press));
        found = press != null;
      }
      Core.Launcher_ClosePads();
    }) { IsBackground = true };
    pads.Start();
  }

  void StopPads() {
    stopPads = true;
    pads?.Join();
    pads = null;
  }

  void TakePress(string? press) {
    if (pads == null)
      return;
    if (padFound != (press != null)) {
      padFound = press != null;
      Refresh();
    }
    if (!string.IsNullOrEmpty(press) && waits is { } row)
      TakeItem(row, press);
  }
}
