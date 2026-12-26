using System.Runtime.InteropServices;

namespace Zelda3;

/// A row of a page of the settings: PageRow in pc/pages.h.
record Row(string Group, string Label, string Help, int Id, int Index, bool Option);

/// The C code of pc/, in zelda3-core.dll. The headers there say what each function does.
static partial class Core {
  const string Dll = "zelda3-core.dll";
  // pc/settings.h
  public const int Toggle = 0, NumericToggle = 1, Choice = 2, Percent = 3, Integer = 4, Aspect = 5, Keys = 6, Buttons = 7, Text = 8;
  public const int Pages = 8, MainPage = 0, ModernPage = 1, KeyboardPage = 6, ButtonsPage = 7;
  public const int Newest = 0, TheirSaves = 1, MySaves = 2;
  public const int KeyWaits = 0, KeyCancels = 1, KeyRefused = 2, KeyTaken = 3;

  [LibraryImport(Dll)] [return: MarshalAs(UnmanagedType.U1)] public static partial bool Settings_Load();
  [LibraryImport(Dll)] private static partial nint Settings_Error();
  [LibraryImport(Dll, StringMarshalling = StringMarshalling.Utf8)] public static partial int Settings_Find(string section, string key);
  [LibraryImport(Dll)] private static partial nint Settings_Get(int id);
  [LibraryImport(Dll, StringMarshalling = StringMarshalling.Utf8)] public static partial void Settings_Set(int id, string value);
  [LibraryImport(Dll)] [return: MarshalAs(UnmanagedType.U1)] public static partial bool Settings_IsOn(int id);
  [LibraryImport(Dll)] public static partial void Settings_Turn(int id, [MarshalAs(UnmanagedType.U1)] bool on);
  [LibraryImport(Dll)] [return: MarshalAs(UnmanagedType.U1)] public static partial bool Settings_IsModified(int id);
  [LibraryImport(Dll)] private static partial void Settings_Reset(ref int id, int count);
  [LibraryImport(Dll)] public static partial int Settings_Ratio();
  [LibraryImport(Dll)] public static partial void Settings_SetRatio(int ratio);
  [LibraryImport(Dll)] [return: MarshalAs(UnmanagedType.U1)] public static partial bool Settings_AspectOption(int option);
  [LibraryImport(Dll)] public static partial void Settings_TurnAspectOption(int option, [MarshalAs(UnmanagedType.U1)] bool on);
  [LibraryImport(Dll)] public static partial int Settings_Style();
  [LibraryImport(Dll)] public static partial void Settings_ApplyStyle(int style);
  [LibraryImport(Dll)] private static partial int Settings_Missing(int id, [Out] nint[] texts);
  [LibraryImport(Dll)] private static partial void Settings_GetItem(int id, int index, [Out] byte[] item, int size);
  [LibraryImport(Dll, StringMarshalling = StringMarshalling.Utf8)] public static partial void Settings_SetItem(int id, int index, string item);
  [LibraryImport(Dll, StringMarshalling = StringMarshalling.Utf8)] [return: MarshalAs(UnmanagedType.U1)] public static partial bool Settings_KeyIsDouble(string key);
  [LibraryImport(Dll)] private static partial int Pages_Rows(int page, nint rows);
  [LibraryImport(Dll)] public static partial void Pages_Reset(int page);
  [LibraryImport(Dll)] private static partial int Pages_Looks([Out] byte[] names, out int now);
  [LibraryImport(Dll, StringMarshalling = StringMarshalling.Utf8)] public static partial void Pages_SetLook(string name);
  [LibraryImport(Dll)] private static partial nint Pages_MusicHelp();
  [LibraryImport(Dll)] private static partial nint Pages_SyncHelp();
  [LibraryImport(Dll, StringMarshalling = StringMarshalling.Utf8)] private static partial nint Files_Add(string path);
  [LibraryImport(Dll)] [return: MarshalAs(UnmanagedType.U1)] public static partial bool Files_MusicIsOn();
  [LibraryImport(Dll)] public static partial void Files_TurnMusic([MarshalAs(UnmanagedType.U1)] bool on);
  [LibraryImport(Dll)] public static partial void Files_FitMusic();
  [LibraryImport(Dll, StringMarshalling = StringMarshalling.Utf8)] private static partial nint Setup_TakeRom(string path);
  [LibraryImport(Dll)] private static partial nint Sync_Folder();
  [LibraryImport(Dll, StringMarshalling = StringMarshalling.Utf8)] public static partial void Sync_Choose(string folder, int wins);
  [LibraryImport(Dll, StringMarshalling = StringMarshalling.Utf8)] [return: MarshalAs(UnmanagedType.U1)] public static partial bool Sync_HasSaves(string folder);
  [LibraryImport(Dll)] [return: MarshalAs(UnmanagedType.U1)] public static partial bool Sync_Run();
  [LibraryImport(Dll)] private static partial nint Music_Page();
  [LibraryImport(Dll)] public static partial void Music_Check();
  [LibraryImport(Dll)] public static partial void Music_Stop();
  [LibraryImport(Dll)] private static partial nint Music_Status();
  [LibraryImport(Dll)] private static partial nint Launcher_Summary();
  [LibraryImport(Dll)] public static partial int Launcher_TakeKey(int code, int letter, int mods, [MarshalAs(UnmanagedType.U1)] bool down);
  [LibraryImport(Dll)] private static partial nint Launcher_KeyItem();
  [LibraryImport(Dll)] public static partial void Launcher_OpenPads();
  [LibraryImport(Dll)] private static partial nint Launcher_PadPress();
  [LibraryImport(Dll, StringMarshalling = StringMarshalling.Utf8)] private static partial nint Launcher_ButtonLabel(string button);
  [LibraryImport(Dll)] public static partial void Launcher_ClosePads();

  static string? Read(nint text) => Marshal.PtrToStringUTF8(text);
  public static string? Error => Read(Settings_Error());
  public static string Get(int id) => Read(Settings_Get(id))!;
  public static void Reset(int id) => Settings_Reset(ref id, 1);
  public static string MusicHelp => Read(Pages_MusicHelp())!;
  public static string SyncHelp => Read(Pages_SyncHelp())!;
  public static string Add(string path) => Read(Files_Add(path))!;
  public static string? TakeRom(string path) => Read(Setup_TakeRom(path));
  public static string SyncFolder => Read(Sync_Folder())!;
  public static string MusicPage => Read(Music_Page())!;
  public static string? MusicStatus => Read(Music_Status());
  public static string Summary => Read(Launcher_Summary())!;
  public static string KeyItem => Read(Launcher_KeyItem())!;
  public static string? PadPress() => Read(Launcher_PadPress());
  public static string ButtonLabel(string button) => Read(Launcher_ButtonLabel(button))!;

  public static string[] Missing(int id) {
    var texts = new nint[4];
    return [.. texts.Take(Settings_Missing(id, texts)).Select(text => Read(text)!)];
  }

  public static string Item(int id, int index) {
    var item = new byte[64];
    Settings_GetItem(id, index, item, item.Length);
    return Read(item, 0);
  }

  static string Read(byte[] bytes, int at) => System.Text.Encoding.UTF8.GetString(bytes, at, Array.IndexOf<byte>(bytes, 0, at) - at);

  /// The sprites, and which one is on: 0 is Link's own look.
  public static (string[] Names, int Now) Looks() {
    const int most = 200, size = 128;  // pc/files.h
    var names = new byte[most * size];
    int count = Pages_Looks(names, out int now);
    return ([.. Enumerable.Range(0, count).Select(i => Read(names, i * size))], now);
  }

  public static unsafe Row[] Rows(int page) {
    var rows = stackalloc PageRow[110];  // kPage_MaxRows
    int count = Pages_Rows(page, (nint)rows);
    var result = new Row[count];
    for (int i = 0; i < count; i++)
      result[i] = new(Read(rows[i].Group)!, Read(rows[i].Label)!, Read(rows[i].Help)!, rows[i].Id, rows[i].Index, rows[i].Option != 0);
    return result;
  }

#pragma warning disable CS0649  // the C code sets these
  struct PageRow { public nint Group, Label, Help; public short Id; public byte Index, Option; }
  struct Setting { public nint Section, Key, Label, Group, Builtin; public byte Kind, Optional, Styles; public nint List, Help; }
#pragma warning restore CS0649

  static readonly nint library = NativeLibrary.Load(Dll, typeof(Core).Assembly, null);
  static unsafe Setting* At(int id) => (Setting*)NativeLibrary.GetExport(library, "kSettings") + id;
  public static unsafe int Kind(int id) => At(id)->Kind;
  public static unsafe string Key(int id) => Read(At(id)->Key)!;
  public static unsafe string[] List(int id) => Texts(At(id)->List);

  /// A list of texts in C, which ends with NULL or after |most|.
  static string[] Texts(nint at, int most = int.MaxValue) {
    var texts = new List<string>();
    for (; texts.Count < most && Read(Marshal.ReadIntPtr(at)) is { } text; at += nint.Size)
      texts.Add(text);
    return [.. texts];
  }
  static string[] Exported(string name, int most = int.MaxValue) => Texts(NativeLibrary.GetExport(library, name), most);
  public static readonly string[] PageNames = Exported("kPageNames", Pages);
  public static readonly string[] Ratios = Exported("kAspectRatios");
  public static readonly string[] PadButtons = Exported("kPadButtons");
  /// Each style's title and its summary.
  public static readonly string[] Styles = Exported("kSettingStyles");
}
