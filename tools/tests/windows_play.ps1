# Plays the scenes of windows_scenes.py on Windows: the real program, real keys, and pictures of
# the game's window. Each scene has a folder here with the game's files and its steps.
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Collections.Generic; using System.Diagnostics; using System.Drawing;
using System.IO; using System.Linq; using System.Net; using System.Runtime.InteropServices; using System.Threading;
public static class Player {
  [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h, out Rect r);
  [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern void keybd_event(byte key, byte scan, uint flags, IntPtr extra);
  [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint which);
  // The message over a window, also when the window was the last active one.
  static IntPtr Message(IntPtr h) { IntPtr popup = GetWindow(h, 6); return popup == IntPtr.Zero ? h : popup; }
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint message, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern int GetSystemMetrics(int index);
  [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr h, ref Point p);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int height, uint flags);
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] static extern void mouse_event(uint flags, int x, int y, int data, IntPtr extra);
  struct Rect { public int left, top, right, bottom; }

  // The sound of one program, as Windows mixes it.
  [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class Devices { }
  [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IDevices { void _1(); void GetDefault(int flow, int role, out IDevice device); }
  [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IDevice { void Activate(ref Guid id, int context, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); }
  [ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IManager { void _1(); void _2(); void GetSessions(out ISessions sessions); }
  [ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface ISessions { void GetCount(out int count); void Get(int i, [MarshalAs(UnmanagedType.IUnknown)] out object session); }
  [ComImport, Guid("BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface ISession { void _1(); void _2(); void _3(); void _4(); void _5(); void _6(); void _7(); void _8(); void _9(); void _10(); void _11(); void GetProcess(out int id); }
  [ComImport, Guid("C02216F6-8C67-4B5B-9D00-D008E73E0064"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMeter { void GetPeak(out float peak); }
  [ComImport, Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IVolume { void Set(float volume, ref Guid context); }
  static object Sound(int process) {
    IDevice device; object manager; ISessions sessions; int count; var id = typeof(IManager).GUID;
    ((IDevices)new Devices()).GetDefault(0, 1, out device);
    device.Activate(ref id, 23, IntPtr.Zero, out manager);
    ((IManager)manager).GetSessions(out sessions);
    sessions.GetCount(out count);
    for (int i = 0; i < count; i++) {
      object session; int owner;
      sessions.Get(i, out session); ((ISession)session).GetProcess(out owner);
      if (owner == process) return session;
    }
    return null;
  }
  static IntPtr window;
  static Process program, server;

  // Files come to a window as from Explorer.
  [DllImport("kernel32.dll")] static extern IntPtr GlobalAlloc(uint flags, UIntPtr size);
  [DllImport("kernel32.dll")] static extern IntPtr GlobalLock(IntPtr h);
  [DllImport("kernel32.dll")] static extern bool GlobalUnlock(IntPtr h);
  static void Drop(string path) {
    byte[] name = System.Text.Encoding.Unicode.GetBytes(path + "\0\0"), data = new byte[20 + name.Length];
    data[0] = 20;  // where the name starts
    data[16] = 1;  // its letters have two bytes
    name.CopyTo(data, 20);
    IntPtr h = GlobalAlloc(0x42, (UIntPtr)data.Length);
    Marshal.Copy(data, 0, GlobalLock(h), data.Length);
    GlobalUnlock(h);
    PostMessage(window, 0x233, h, IntPtr.Zero);
  }

  static Bitmap Picture(IntPtr window) {
    Rect r; GetClientRect(window, out r);
    var picture = new Bitmap(Math.Max(r.right, 1), Math.Max(r.bottom, 1));
    using (var g = Graphics.FromImage(picture)) {
      IntPtr dc = g.GetHdc(); PrintWindow(window, dc, 3); g.ReleaseHdc(dc);
    }
    return picture;
  }
  // Black, or one color, is no picture. The screen that asks for the ROM has two.
  static bool Draws() {
    var colors = new HashSet<int>();
    using (var p = Picture(window))
      for (int y = 0; y < p.Height; y += 16)
        for (int x = 0; x < p.Width; x += 16) colors.Add(p.GetPixel(x, y).ToArgb());
    return colors.Count > 1;
  }
  // The scan codes of Linux and Windows are the same, but for the arrows and Delete.
  static void Key(int code, bool down) {
    int other = Array.IndexOf(new[] { 103, 108, 105, 106, 111 }, code);
    byte scan = other < 0 ? (byte)code : new byte[] { 0x48, 0x50, 0x4B, 0x4D, 0x53 }[other];
    keybd_event(0, scan, 8u | (other < 0 ? 0u : 1u) | (down ? 0u : 2u), IntPtr.Zero);
  }
  static bool Front() {
    for (int i = 0; i < 20 && GetForegroundWindow() != window; i++) {
      keybd_event(0x12, 0, 0, IntPtr.Zero); SetForegroundWindow(window); keybd_event(0x12, 0, 2, IntPtr.Zero);
      Thread.Sleep(100);
    }
    return GetForegroundWindow() == window;
  }
  static void Hold(int ms) { var t = Stopwatch.StartNew(); while (t.ElapsedMilliseconds < ms - 20) Thread.Sleep(5); while (t.ElapsedMilliseconds < ms) { } }

  static string Start(string folder, bool loud) {
    var start = new ProcessStartInfo(Path.Combine(folder, "zelda3.exe")) { WorkingDirectory = folder, UseShellExecute = false };
    start.EnvironmentVariables["ZELDA3_MUSIC_PAGE"] = "http://127.0.0.1:48180/page";  // no scene asks the real one
    if (!loud) start.EnvironmentVariables["SDL_AUDIODRIVER"] = "dummy";
    program = Process.Start(start);
    for (int i = 0; i < 100 && program.MainWindowHandle == IntPtr.Zero; i++) { Thread.Sleep(50); program.Refresh(); }
    window = program.MainWindowHandle;
    if (window == IntPtr.Zero) return "no window";
    if (!Front()) return "the window does not come to the front";
    for (int i = 0; !Draws(); i++) {
      if (i == 100) { Picture(window).Save(folder + "-nothing.png"); return "no picture"; }
      Thread.Sleep(50);
    }
    return null;
  }
  static void Stop() {
    if (program.HasExited) return;
    program.CloseMainWindow();
    if (!program.WaitForExit(5000)) program.Kill();
    program.WaitForExit();
  }

  public static string Scene(string folder) {
    SetProcessDPIAware();
    string[] steps = File.ReadAllLines(Path.Combine(folder, "steps"));
    bool loud = steps.Any(s => s.StartsWith("sound"));
    string notes = GetSystemMetrics(0) + "x" + GetSystemMetrics(1);
    try {
      string problem = Start(folder, loud);
      if (problem != null) return problem;
      object sound = null; var none = Guid.Empty;
      for (int i = 0; loud && i < 60 && (sound = Sound(program.Id)) == null; i++) Thread.Sleep(50);
      if (loud && sound == null) return "Windows has no sound from it";
      if (loud) ((IVolume)sound).Set(0.05f, ref none);  // Only the meter listens.
      foreach (string line in steps) {
        // <keys, as 45+44 together or 45,44 one by one, or another action> <milliseconds> <picture>
        string[] part = line.Split(' ');
        int ms = int.Parse(part[1]);
        if (part[0].StartsWith("click@")) {  // in thousandths of the picture
          Rect r; GetClientRect(window, out r);
          int[] at = part[0].Substring(6).Split('/').Select(int.Parse).ToArray();
          var p = new Point(r.right * at[0] / 1000, r.bottom * at[1] / 1000);
          ClientToScreen(window, ref p); SetCursorPos(p.X, p.Y); Hold(100);
          mouse_event(2, 0, 0, 0, IntPtr.Zero); Hold(ms); mouse_event(4, 0, 0, 0, IntPtr.Zero); Hold(200);
          continue;
        }
        if (part[0].StartsWith("drop@")) {  // %20 is a space
          Drop(Path.Combine(folder, part[0].Substring(5).Replace("%20", " ")));
          var titles = new List<string>();  // while the program works on the file
          for (var t = Stopwatch.StartNew(); t.ElapsedMilliseconds < ms; Thread.Sleep(5)) { program.Refresh(); if (!titles.Contains(program.MainWindowTitle)) titles.Add(program.MainWindowTitle); }
          window = program.MainWindowHandle;  // after the setup the game has a window of its own
          if (Message(window) == window) Front();
          notes += " titles=" + string.Join("|", titles).Replace(" ", "");
          continue;
        }
        if (part[0] == "serve") {
          server = Process.Start(new ProcessStartInfo(Path.Combine(folder, "server.exe"), "serve pack.zip 48180") { WorkingDirectory = folder, UseShellExecute = false, CreateNoWindow = true });
          continue;
        }
        if (part[0].StartsWith("lock@")) { File.SetAttributes(Path.Combine(folder, part[0].Substring(5)), FileAttributes.ReadOnly); continue; }
        if (part[0].StartsWith("size@")) {  // as a player drags the corner
          int[] to = part[0].Substring(5).Split('/').Select(int.Parse).ToArray();
          SetWindowPos(window, IntPtr.Zero, 0, 0, to[0], to[1], 6); Hold(ms);
          continue;
        }
        if (part[0] == "again") {  // a cold start: the game's own save is left
          Stop();
          File.Delete(Path.Combine(folder, "saves", "save0.sav"));
          string error = Start(folder, loud);
          if (error != null) return error;
          Hold(ms);
          continue;
        }
        if (part[0] == "color") {
          long red = 0, others = 0;
          using (var p = Picture(window))
            for (int y = 0; y < p.Height; y += 16)
              for (int x = 0; x < p.Width; x += 16) { var c = p.GetPixel(x, y); red += c.R; others += c.G + c.B; }
          notes += " red=" + red + " others=" + others;
          continue;
        }
        if (part[0] == "message") {
          IntPtr message = window;
          for (int i = 0; i < 30 && message == window; i++) { Hold(100); message = Message(window); }
          Hold(700);  // until it is painted
          if (message == window) return "no message";
          if (part[2] != "") Picture(message).Save(Path.Combine(folder, "..", part[2] + ".png"));
          PostMessage(message, 16, IntPtr.Zero, IntPtr.Zero); Hold(ms); Front();
          continue;
        }
        if (part[0] == "sound") {
          var peaks = new List<float>();
          for (var t = Stopwatch.StartNew(); t.ElapsedMilliseconds < ms; Thread.Sleep(20)) { float peak; ((IMeter)sound).GetPeak(out peak); peaks.Add(peak); }
          notes += string.Format(" least={0} most={1}", peaks.Min(), peaks.Max());
          ((IVolume)sound).Set(1, ref none);
          continue;
        }
        if (part[0].StartsWith("get@")) {
          using (var web = new WebClient()) notes += " answer=" + web.DownloadString("http://127.0.0.1:" + part[0].Substring(4)).Replace("\n", "").Replace(" ", "");
          continue;
        }
        var keys = part[0].Split(new[] { '+', ',' }, StringSplitOptions.RemoveEmptyEntries).Select(int.Parse).ToArray();
        // The game starts again after a changed setting, in a window of its own.
        for (int i = 0; i < 20 && GetForegroundWindow() != window; i++) { Thread.Sleep(100); program.Refresh(); window = program.MainWindowHandle; }
        if (GetForegroundWindow() != window) return "another window came to the front";
        Thread camera = null;
        if (part[2] != "") {
          // A short press gets eight pictures, because a jump is over soon.
          int count = keys.Length > 0 && ms < 300 ? 8 : 1;
          camera = new Thread(() => {
            Hold(keys.Length > 0 ? ms * 2 / 5 : ms);
            var pictures = new List<Bitmap>();
            for (int i = 0; i < count; i++) { pictures.Add(Picture(window)); Thread.Sleep(count > 1 ? 40 : 0); }
            for (int i = 0; i < count; i++) pictures[i].Save(Path.Combine(folder, "..", part[2] + (i > 0 ? i.ToString() : "") + ".png"));
          });
          camera.Start();
        }
        var groups = part[0].Contains(",") ? keys.Select(k => new[] { k }) : new[] { keys };
        foreach (var group in groups) {
          foreach (int k in group) Key(k, true);
          Hold(ms);
          foreach (int k in group) Key(k, false);
          if (group.Length > 0) Hold(60);
        }
        if (camera != null) camera.Join();
        Hold(200);
      }
      return notes + " played";
    } finally { Stop(); if (server != null) { server.Kill(); server.WaitForExit(); server = null; } }
  }
}
'@
$scenes = $home_folder  # windows_scenes.py sets it
Get-ChildItem $scenes -Directory | Sort-Object Name | ForEach-Object { $_.Name + ' ' + [Player]::Scene($_.FullName) }
