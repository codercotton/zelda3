using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.UI;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Microsoft.Windows.Storage.Pickers;
using Windows.ApplicationModel.DataTransfer;

namespace Zelda3;

/// The launcher's window: the state of the game, Settings and Play.
public sealed partial class LauncherWindow : Window {
  const string Data = "zelda3_assets.dat", Rom = "zelda3.sfc";
  SettingsWindow? settings;
  ContentDialog? setup;
  TextBlock setupText = new();
  Process? game;
  readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(500) };
  readonly DispatcherTimer closeMessage = new() { Interval = TimeSpan.FromSeconds(6) };

  public LauncherWindow() {
    // The game's folder has this one in it. The C code works in the current folder, as in the game.
    var folder = AppContext.BaseDirectory;
    Directory.SetCurrentDirectory(File.Exists(Path.Combine(folder, "..", "zelda3.ini")) ? Path.GetFullPath(Path.Combine(folder, "..")) : folder);
    InitializeComponent();
    SetUpWindow(this, 880, 560);
    ExtendsContentIntoTitleBar = true;
    AppWindow.TitleBar.ButtonForegroundColor = AppWindow.TitleBar.ButtonHoverForegroundColor = Colors.White;
    AppWindow.TitleBar.ButtonHoverBackgroundColor = ColorHelper.FromArgb(40, 255, 255, 255);
    TakesFiles(Root, TakeFile);
    AppWindow.Closing += (_, closing) => {
      if (game != null) {  // the launcher waits, hidden, for the end of the game
        closing.Cancel = true;
        AppWindow.Hide();
      }
    };
    Closed += (_, _) => {
      settings?.Close();
      Core.Music_Stop();
    };
    closeMessage.Tick += (_, _) => { closeMessage.Stop(); Message.IsOpen = false; };
    bool worked = false;
    timer.Tick += (_, _) => {  // the download of the music has news all the time
      bool works = Core.MusicStatus != null;
      if (works || worked)
        Refresh();
      worked = works;
    };
    Root.Loaded += (_, _) => Start();
  }

  void Start() {
    string? error = !Core.Settings_Load() ? "The file zelda3.ini is missing. It must be beside the launcher, as in the download."
                  : !File.Exists(Data) && File.Exists(Rom) ? Core.TakeRom(Rom) : null;  // a ROM here needs no question
    if (File.Exists(Data) && error == null) {
      Core.Sync_Run();
      Core.Files_FitMusic();
      Core.Music_Check();
    } else {
      ShowSetup(error);
    }
    Refresh();
    PlayButton.Focus(FocusState.Programmatic);
    timer.Start();
  }

  /// Shows what is now true, here and in the settings.
  public void Refresh() {
    bool ready = File.Exists(Data), plays = game != null;
    State.Text = plays ? "Playing" : ready ? "Ready to play" : "Setup needed";
    Detail.Text = plays ? "The game runs in its own window." : !ready ? "Choose your ROM to set up the game." : Core.MusicStatus ?? Core.Summary;
    Dot.Fill = new SolidColorBrush(ready ? ColorHelper.FromArgb(255, 87, 196, 120) : ColorHelper.FromArgb(255, 240, 168, 96));
    PlayButton.Content = plays ? "Stop" : ready ? "Play" : "Set Up";
    OpenSettings.IsEnabled = ready && !plays;
    settings?.Refresh();
  }

  /// After each change of a setting.
  public void Changed() {
    Tell(Core.Error);
    Refresh();
  }

  /// A message over the window that the player looks at.
  public void Tell(string? text) {
    if (text == null)
      return;
    var bar = settings?.Message ?? Message;
    bar.Message = text;
    bar.IsOpen = true;
    closeMessage.Stop();
    closeMessage.Start();
  }

  // ---- The game

  void Play(object sender, RoutedEventArgs e) {
    if (!File.Exists(Data)) {
      ShowSetup(null);
      return;
    }
    if (game != null) {
      game.CloseMainWindow();  // the game saves, as when the player closes it
      return;
    }
    settings?.Close();
    Core.Music_Stop();  // the game goes on with the download
    try {
      game = Process.Start(new ProcessStartInfo(Path.GetFullPath("zelda3.exe")) { UseShellExecute = false, RedirectStandardError = true })!;
      var said = game.StandardError.ReadToEndAsync();
      game.Exited += (_, _) => DispatcherQueue.TryEnqueue(() => GameEnded(said));
      game.EnableRaisingEvents = true;
    } catch (Win32Exception problem) {
      Tell("The game does not start. " + problem.Message);
    }
    Refresh();
  }

  async void GameEnded(Task<string> said) {
    bool ok = game!.ExitCode == 0;
    game = null;
    if (!AppWindow.IsVisible) {
      Close();
      return;
    }
    // The game has a settings screen of its own, for the same file.
    Core.Settings_Load();
    Core.Files_FitMusic();
    Core.Music_Check();
    Refresh();
    if (!ok)
      Tell("The game stopped with an error. " + (await said).TrimEnd().Split('\n')[^1]);
  }

  // ---- The first start

  async void ShowSetup(string? error) {
    if (setup != null)
      return;
    setupText = new TextBlock { TextWrapping = TextWrapping.Wrap, TextAlignment = TextAlignment.Center,
      Text = error ?? "The game needs your own copy of the ROM:\nThe Legend of Zelda: A Link to the Past (USA)\n\nDrop the file on this window, or choose it. The launcher keeps a copy and builds the game data from it." };
    var body = new StackPanel { Spacing = 16 };
    body.Children.Add(new Image { Width = 96, Height = 96, Source = new SvgImageSource(new Uri("ms-appx:///icon.svg")) });
    body.Children.Add(setupText);
    setup = new ContentDialog { XamlRoot = Root.XamlRoot, RequestedTheme = ElementTheme.Dark, Title = "Welcome", Content = body, AllowDrop = true,
      PrimaryButtonText = "Choose ROM…", CloseButtonText = "Not Now", DefaultButton = ContentDialogButton.Primary };
    TakesFiles(setup, TakeRom);
    setup.PrimaryButtonClick += async (_, click) => {
      click.Cancel = true;  // it stays until the game data is there
      if (await Choose(this, ".sfc", ".smc") is { } path)
        TakeRom(path);
    };
    await setup.ShowAsync();
    setup = null;
  }

  void TakeRom(string path) {
    var error = Core.TakeRom(path);
    if (error == null) {
      setup?.Hide();
      Tell("The game is ready.");
    } else {
      setupText.Text = error;
      setupText.Foreground = new SolidColorBrush(ColorHelper.FromArgb(255, 255, 153, 164));
    }
    Refresh();
  }

  // ---- The player's files: dropped on a window, or chosen

  public void TakeFile(string path) {
    if (game != null)
      Tell("Stop the game first.");
    else if (Directory.Exists(path))
      TakeFolder(path);
    else if (!File.Exists(Data))
      TakeRom(path);
    else {
      Tell(Core.Add(path));
      Changed();
    }
  }

  async void TakeFolder(string folder) {
    int wins = Core.Newest;
    if (Core.Sync_HasSaves(folder)) {
      var question = new ContentDialog { XamlRoot = (settings?.Content ?? Root).XamlRoot, Title = "This folder has saves",
        Content = "Which saves do you want to keep? They replace the others on each device.",
        PrimaryButtonText = "The folder's saves", SecondaryButtonText = "The saves here", CloseButtonText = "Cancel" };
      wins = await question.ShowAsync() switch { ContentDialogResult.Primary => Core.TheirSaves, ContentDialogResult.Secondary => Core.MySaves, _ => -1 };
    }
    if (wins < 0)
      return;
    Core.Sync_Choose(folder, wins);
    Changed();
  }

  public static void TakesFiles(UIElement place, Action<string> take) {
    place.AllowDrop = true;
    place.DragOver += (_, e) => {
      if (e.DataView.Contains(StandardDataFormats.StorageItems))
        e.AcceptedOperation = DataPackageOperation.Copy;
      e.Handled = true;
    };
    place.Drop += async (_, e) => {
      e.Handled = true;
      if (!e.DataView.Contains(StandardDataFormats.StorageItems))
        return;
      var keep = e.GetDeferral();  // the files are gone after an await without it
      var items = await e.DataView.GetStorageItemsAsync();
      keep.Complete();
      foreach (var item in items)
        take(item.Path);
    };
  }

  public static async Task<string?> Choose(Window window, params string[] endings) {
    var picker = new FileOpenPicker(window.AppWindow.Id);
    foreach (var ending in endings)
      picker.FileTypeFilter.Add(ending);
    return (await picker.PickSingleFileAsync())?.Path;
  }

  // ---- The windows

  void ShowSettings(object sender, RoutedEventArgs e) {
    if (settings == null) {
      settings = new SettingsWindow(this);
      settings.Closed += (_, _) => { settings = null; Refresh(); };
    }
    settings.Activate();
  }

  /// A size in the units of XAML, and the Triforce as the icon.
  public static void SetUpWindow(Window window, int width, int height) {
    double scale = GetDpiForWindow(Win32Interop.GetWindowFromWindowId(window.AppWindow.Id)) / 96.0;
    window.AppWindow.ResizeClient(new((int)(width * scale), (int)(height * scale)));
    window.AppWindow.TitleBar.PreferredTheme = TitleBarTheme.UseDefaultAppMode;  // dark with the system
    window.AppWindow.SetIcon(Path.Combine(AppContext.BaseDirectory, "triforce.ico"));
    ((OverlappedPresenter)window.AppWindow.Presenter).PreferredMinimumWidth = (int)(640 * scale);
    ((OverlappedPresenter)window.AppWindow.Presenter).PreferredMinimumHeight = (int)(480 * scale);
  }

  [LibraryImport("user32.dll")]
  private static partial uint GetDpiForWindow(nint window);
}
