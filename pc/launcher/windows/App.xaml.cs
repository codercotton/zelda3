using System.Runtime.InteropServices;
using Microsoft.UI.Xaml;

namespace Zelda3;

/// The launcher on Windows. The Mac's launcher (launcher/) is the model, and the rules are the
/// shared C code of pc/, which Core.cs calls.
public partial class App : Application {
  static Mutex? only;

  public App() {
    UnhandledException += (_, e) => Console.Error.WriteLine(e.Exception);
    InitializeComponent();
  }

  protected override void OnLaunched(LaunchActivatedEventArgs args) {
    only = new Mutex(true, @"Local\Zelda3Launcher", out bool first);
    if (first) {
      new LauncherWindow().Activate();
    } else {
      nint window = FindWindow("WinUIDesktopWin32WindowClass", "Zelda3");
      ShowWindow(window, 9);  // it can be hidden while the game runs
      SetForegroundWindow(window);
      Exit();
    }
  }

  [LibraryImport("user32.dll", StringMarshalling = StringMarshalling.Utf16, EntryPoint = "FindWindowW")]
  private static partial nint FindWindow(string type, string title);
  [LibraryImport("user32.dll")]
  [return: MarshalAs(UnmanagedType.Bool)]
  private static partial bool SetForegroundWindow(nint window);
  [LibraryImport("user32.dll")]
  private static partial int ShowWindow(nint window, int how);
}
