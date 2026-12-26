# Plays the launcher on Windows with a real mouse and real keys. It finds each control by its name
# through UI Automation, as a screen reader does, and reads the files that are left. windows.sh
# launcher starts it in the machine, in a folder with `package` (the download), rom.sfc, `data` (the
# Mac's zelda3_assets.dat), `resources` (files that the Mac launcher's code made), pc_music.exe and
# its pack.zip. The pictures come to `pictures`. windows.sh sets $folder and $parts.
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms
Add-Type -ReferencedAssemblies System.Drawing, System.Windows.Forms -TypeDefinition @'
using System; using System.Drawing; using System.Runtime.InteropServices; using System.Threading; using System.Windows.Forms;
public static class Hand {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint message, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out Rect r);
  [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int what, out Rect r, int size);
  [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
  [DllImport("user32.dll")] static extern void keybd_event(byte key, byte scan, uint flags, IntPtr extra);
  [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint how);
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] static extern void mouse_event(uint flags, int x, int y, int data, IntPtr extra);
  struct Rect { public int left, top, right, bottom; }
  public static void Click(int x, int y) {
    SetCursorPos(x, y); Thread.Sleep(60);
    mouse_event(2, 0, 0, 0, IntPtr.Zero); Thread.Sleep(50); mouse_event(4, 0, 0, 0, IntPtr.Zero); Thread.Sleep(550);  // no double click
  }
  static void Move(byte key, bool down) {
    bool extended = key >= 0x21 && key <= 0x2E || key == 0xA3 || key == 0xA5;  // the arrows, End, the right Ctrl and Alt
    keybd_event(key, (byte)MapVirtualKey(key, 0), (extended ? 1u : 0) | (down ? 0u : 2), IntPtr.Zero); Thread.Sleep(40);
  }
  public static void Keys(params byte[] keys) {
    foreach (byte key in keys) Move(key, true);
    for (int i = keys.Length; i-- > 0; ) Move(keys[i], false);
    Thread.Sleep(200);
  }
  public static Bitmap Picture(IntPtr h) {
    Rect all, r; GetWindowRect(h, out all); DwmGetWindowAttribute(h, 9, out r, 16);  // with and without the shadow
    using (var picture = new Bitmap(all.right - all.left, all.bottom - all.top)) {
      using (var g = Graphics.FromImage(picture)) { IntPtr dc = g.GetHdc(); PrintWindow(h, dc, 2); g.ReleaseHdc(dc); }
      return picture.Clone(new Rectangle(r.left - all.left, r.top - all.top, r.right - r.left, r.bottom - r.top), picture.PixelFormat);
    }
  }
  public static int Colors(IntPtr h) {
    var seen = new System.Collections.Generic.HashSet<int>();
    using (var p = Picture(h)) for (int y = 40; y < p.Height; y += 16) for (int x = 0; x < p.Width; x += 16) seen.Add(p.GetPixel(x, y).ToArgb());
    return seen.Count;
  }
  // A file comes as from Explorer: a small window of our own starts the drag.
  public static void Drag(string path, int x, int y) {
    var thread = new Thread(() => {
      var form = new Form { StartPosition = FormStartPosition.Manual, Location = new Point(0, 0), Size = new Size(140, 80), TopMost = true, FormBorderStyle = FormBorderStyle.None, ShowInTaskbar = false };
      form.MouseDown += (s, e) => { form.DoDragDrop(new DataObject(DataFormats.FileDrop, new[] { path }), DragDropEffects.Copy); form.Close(); };
      Application.Run(form);
    });
    thread.SetApartmentState(ApartmentState.STA); thread.Start(); Thread.Sleep(500);
    SetCursorPos(40, 40); Thread.Sleep(100); mouse_event(2, 0, 0, 0, IntPtr.Zero); Thread.Sleep(200);
    for (int i = 1; i <= 10; i++) { SetCursorPos(40 + (x - 40) * i / 10, 40 + (y - 40) * i / 10); Thread.Sleep(40); }
    Thread.Sleep(300); mouse_event(4, 0, 0, 0, IntPtr.Zero); thread.Join(5000); Thread.Sleep(300);
  }
}
'@
[void][Hand]::SetProcessDPIAware()
$UIA = [Windows.Automation.AutomationElement]; $All = [Windows.Automation.Condition]::TrueCondition
$CODES = @{ Return = 13; Escape = 27; Down = 40; Up = 38; Left = 37; Right = 39; Shift = 0xA0; Ctrl = 0xA2; J = 74; F5 = 116; Tab = 9; KP1 = 0x61; RightAlt = 0xA5; End = 35; Comma = 0xBC }
$script:failed = 0; $script:app = $null
function Check($name, $ok, $detail = '') {
  if ($ok) { "ok      $name" } else { $script:failed++; "FAILED  $name $detail" }
}
function Wait($what, $seconds = 5) {
  for ($t = [Diagnostics.Stopwatch]::StartNew(); ; Start-Sleep -Milliseconds 100) {
    $found = & $what
    if ($found) { return $found }
    if ($t.Elapsed.TotalSeconds -gt $seconds) { return $null }
  }
}
# The windows of the launcher, or of the game that it started.
function Windows([string]$program = 'Zelda3Launcher') {
  $ids = @(Get-Process $program -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$folder\run\*" } | ForEach-Object Id)
  @($UIA::RootElement.FindAll('Children', $All) | Where-Object { $ids -contains $_.Current.ProcessId })
}
function Window($name, $program = 'Zelda3Launcher') {
  $w = Wait { Windows $program | Where-Object { $_.Current.Name -like $name } | Select-Object -First 1 } 20
  if (!$w) { throw "no window $name, but $((Windows $program | ForEach-Object { $_.Current.Name }) -join ', ')" }
  $w
}
function Find($name, $type, $seconds = 5) {
  $condition = New-Object Windows.Automation.PropertyCondition($UIA::NameProperty, $name)
  if ($type) { $condition = New-Object Windows.Automation.AndCondition($condition, (New-Object Windows.Automation.PropertyCondition($UIA::ControlTypeProperty, [Windows.Automation.ControlType]::$type))) }
  $found = Wait { foreach ($w in Windows) { $e = $w.FindFirst('Descendants', $condition); if ($e) { return $e } } } $seconds
  if (!$found) { throw "no $type $name, but $((Texts) -join ' | ')" }
  $found
}
function Texts { foreach ($w in Windows) { $w.FindAll('Descendants', (New-Object Windows.Automation.PropertyCondition($UIA::ControlTypeProperty, [Windows.Automation.ControlType]::Text))) | ForEach-Object { $_.Current.Name } } }
function Says($text, $seconds = 5) { [bool](Wait { @(Texts) | Where-Object { $_.Contains($text) } | Select-Object -First 1 } $seconds) }
function Click($name, $type) {
  $e = Find $name $type
  if ($e.Current.IsOffscreen) { $e.SetFocus(); Press 'Shift+Tab'; Press 'Tab'; Start-Sleep -Milliseconds 500 }  # Tab scrolls the page to it
  $r = $e.Current.BoundingRectangle
  # A switch is at the left of its place, and so is the text of a number.
  [Hand]::Click($(if ($type -eq 'Spinner' -or $e.Current.ClassName -eq 'ToggleSwitch') { $r.Left + 20 } else { $r.Left + $r.Width / 2 }), $r.Top + $r.Height / 2)
  if ($type -eq 'ComboBox') { Start-Sleep -Milliseconds 700 }  # its list opens
}
function Press($keys) { [Hand]::Keys([byte[]]@($keys -split '\+' | ForEach-Object { $CODES[$_] })) }
function Picture($window, $what, $program = 'Zelda3Launcher') {
  Start-Sleep -Milliseconds 700
  $p = [Hand]::Picture((Window $window $program).Current.NativeWindowHandle); $p.Save("$folder\pictures\$script:name-$what.png"); $p.Dispose()
}
function Drop($path, $window = 'Zelda3') {
  $w = Window $window; [void][Hand]::SetForegroundWindow($w.Current.NativeWindowHandle); $r = $w.Current.BoundingRectangle
  [Hand]::Drag($path, $r.Left + $r.Width * 0.6, $r.Top + $r.Height * 0.4)
}
function Lines { [IO.File]::ReadAllLines("$script:app\zelda3.user.ini") }
function Changed($before) { $now = @(Lines); if ($now.Count -ne $before.Count) { return 'another count of lines' }; (0..($now.Count - 1) | Where-Object { $now[$_] -cne $before[$_] } | ForEach-Object { $now[$_] }) -join '; ' }
function Same($a, $b) { (Get-FileHash $a).Hash -eq (Get-FileHash $b).Hash }
# A new folder with the files of the download, and more files: name = source.
function Start-Launcher($name, $more) {
  $script:name = $name; $script:app = "$folder\run\$name"
  if (Test-Path $script:app) { Remove-Item -Recurse -Force $script:app }
  [void](New-Item -ItemType Directory -Force $script:app)
  Copy-Item -Recurse "$folder\package\*" $script:app
  foreach ($file in $more.Keys) { [void](New-Item -ItemType Directory -Force (Split-Path "$script:app\$file")); Copy-Item $more[$file] "$script:app\$file" }
  # No check asks the real page of the music, and nobody hears the game.
  $env:ZELDA3_MUSIC_PAGE = 'http://127.0.0.1:48180/page'; $env:SDL_AUDIODRIVER = 'dummy'
  Start-Process "$script:app\Zelda3 Launcher.exe" -WorkingDirectory 'C:\'
}
function Stop-Launcher {
  # The starter first: it starts the game when the launcher ends with an error.
  Get-Process 'Zelda3 Launcher', Zelda3Launcher, zelda3 -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$folder\run\*" } | ForEach-Object { $_.Kill(); $_.WaitForExit() }
}
function Part($name, $more, $script) {
  if ($parts -and $parts -notcontains ($name -replace '-.*')) { return }
  try { Start-Launcher $name $more; & $script } catch { Check "${name}: $_" $false $_.ScriptStackTrace.Split("`n")[0] } finally { Stop-Launcher }
}

$first = "$folder\resources\first-launch.ini"; $ready = "$folder\ready.ini"
$window = { param($from, $to) [IO.File]::WriteAllText($to, [IO.File]::ReadAllText($from).Replace("`nFullscreen = 1", "`nFullscreen = 0")) }
& $window $first $ready
& $window "$folder\resources\classic.ini" "$folder\classic.ini"
[void](New-Item -ItemType Directory -Force "$folder\pictures", "$folder\run", "$folder\in", "$folder\my sync é\saves")
[IO.File]::WriteAllText("$folder\in\wrong.sfc", 'This is no ROM. ' * 65536); [IO.File]::WriteAllText("$folder\in\no.txt", 'no')
[IO.File]::WriteAllText("$folder\in\mine", 'mine'); [IO.File]::WriteAllText("$folder\my sync é\saves\save0.sav", 'theirs')
$sprite = New-Object byte[] (29 + 0x7000 + 124); ([byte[]]@(0x5a, 0x53, 0x50, 0x52, 1, 0, 0, 0, 0, 29, 0, 0, 0, 0, 0x70, 29, 0x70, 0, 0, 124, 0, 1, 0)).CopyTo($sprite, 0)
[IO.File]::WriteAllBytes("$folder\in\Nobody.zspr", $sprite)
$FILES = @{ 'zelda3_assets.dat' = "$folder\data"; 'zelda3.sfc' = "$folder\rom.sfc"; 'zelda3.user.ini' = $ready }
$game = 'The Legend of Zelda*'

Part 'setup' @{} {
  [void](Window 'Zelda3')
  Check 'setup: the first start asks for the ROM' ((Says 'your own copy of the ROM' 20) -and (Says 'Setup needed'))
  Picture 'Zelda3' 'asks'
  for ($i = 0; $i -lt 6; $i++) { Drop "$folder\in\wrong.sfc" }  # a drop that is not kept is lost only now and then
  Check 'setup: a wrong file gets a message and changes nothing' ((Says 'not the US ROM') -and !(Test-Path "$app\zelda3_assets.dat"))
  Picture 'Zelda3' 'wrong'
  # The right one comes from the window of Windows that chooses a file.
  Click 'Choose ROM…' 'Button'
  $dialog = Wait { Windows | ForEach-Object { $_.FindFirst('Descendants', (New-Object Windows.Automation.PropertyCondition($UIA::AutomationIdProperty, '1148'))) } | Where-Object { $_ } | Select-Object -Last 1 } 15
  Check 'setup: Windows asks for the file' $dialog
  Start-Sleep 1; [Windows.Forms.SendKeys]::SendWait("$folder\rom.sfc{ENTER}")
  Check 'setup: the right one makes the launcher ready' ((Says 'Ready to play' 20) -and (Says "Widescreen 16:9 $([char]0xb7) Full screen $([char]0xb7) Autosave on")) ((Texts) -join ' | ')
  Check "setup: the game data equals the Mac's" (Same "$app\zelda3_assets.dat" "$folder\data")
  Check 'setup: so do the first settings' (Same "$app\zelda3.user.ini" $first)
  Picture 'Zelda3' 'ready'
}
Part 'setup-beside' @{ 'zelda3.sfc' = "$folder\rom.sfc" } { Check 'setup: a ROM beside the program needs no question' (Says 'Ready to play' 20) }

Part 'play' $FILES {
  Click 'Play' 'Button'
  $w = Window $game 'zelda3'
  Check 'play: Play starts the game' (Says 'Playing')
  Check 'play: the game draws' (Wait { [Hand]::Colors($w.Current.NativeWindowHandle) -gt 3 } 10)
  Picture 'Zelda3' 'playing'
  [void][Hand]::SetForegroundWindow((Window 'Zelda3').Current.NativeWindowHandle)
  Click 'Stop' 'Button'
  Check 'play: Stop ends it, and it saves' ((Says 'Ready to play') -and (Test-Path "$app\saves\save0.sav"))
  # The player ends the game, and changes a setting in it. The launcher reads the file again.
  Click 'Play' 'Button'
  $w = Window $game 'zelda3'
  [void](Wait { [Hand]::Colors($w.Current.NativeWindowHandle) -gt 3 } 10)
  [IO.File]::WriteAllText("$app\zelda3.user.ini", [IO.File]::ReadAllText("$app\zelda3.user.ini").Replace("`nAutosave = 1", "`nAutosave = 0"))
  [void][Hand]::PostMessage($w.Current.NativeWindowHandle, 16, [IntPtr]::Zero, [IntPtr]::Zero)
  Check 'play: after the game the launcher has its settings' (Says 'Autosave off')
  # A closed launcher waits, hidden, for the end of the game. Another start shows it again.
  $close = { [void][Hand]::PostMessage((Window 'Zelda3').Current.NativeWindowHandle, 16, [IntPtr]::Zero, [IntPtr]::Zero) }
  $runs = { Get-Process Zelda3Launcher -ErrorAction SilentlyContinue }
  Click 'Play' 'Button'
  $w = Window $game 'zelda3'
  [void](Wait { [Hand]::Colors($w.Current.NativeWindowHandle) -gt 3 } 10)
  & $close
  Check 'play: the launcher goes, and the game goes on' ((Wait { !(Windows) }) -and (& $runs) -and (Windows 'zelda3'))
  Start-Process "$app\Zelda3 Launcher.exe"
  Check 'play: another start shows the same launcher' ((Says 'Playing' 20) -and @(& $runs).Count -eq 1)
  & $close; [void](Wait { !(Windows) })
  [void][Hand]::PostMessage($w.Current.NativeWindowHandle, 16, [IntPtr]::Zero, [IntPtr]::Zero)
  Check 'play: it ends with the game' (Wait { !(& $runs) } 10)
}

$env:SteamDeck = '1'
Part 'deck' $FILES {
  [void](Window $game 'zelda3'); Start-Sleep 2
  Check 'deck: a Steam Deck starts the game with no launcher' (!(Windows) -and !(Get-Process Zelda3Launcher -ErrorAction SilentlyContinue))
}
$env:SteamDeck = $null
Part 'deck-broken' $FILES {
  [void](Window 'Zelda3'); Stop-Launcher
  [void](Wait { Remove-Item "$app\launcher\coreclr.dll" -ErrorAction SilentlyContinue; !(Test-Path "$app\launcher\coreclr.dll") } 10)
  Start-Process "$app\Zelda3 Launcher.exe"
  Check 'deck: where the launcher cannot run, the game starts' (Window $game 'zelda3')
}

Part 'style' $FILES {
  Click 'Settings' 'Button'; [void](Window 'Settings')
  Picture 'Settings' 'page'
  Click 'Classic' 'RadioButton'
  Check "style: Classic is the Mac's Classic" (Wait { Same "$app\zelda3.user.ini" "$folder\classic.ini" })
  Click 'Modern' 'RadioButton'
  Check 'style: Modern is the first settings again' (Wait { Same "$app\zelda3.user.ini" $ready }) (Changed ([IO.File]::ReadAllLines($ready)))
  Click 'General' 'ListItem'; Click 'Show performance in title bar' 'Button'; Click 'Style' 'ListItem'
  Check 'style: a setting that no style has changes no style' (!(Says 'Your own mix' 1))
  Click 'General' 'ListItem'; Click 'Autosave' 'Button'; Click 'Style' 'ListItem'
  Check 'style: another one makes it Custom' (Says 'Your own mix')
  Picture 'Settings' 'custom'
}

Part 'pages' $FILES {
  Click 'Settings' 'Button'; [void](Window 'Settings')
  $before = @(Lines)
  function Expect($name, $lines) { $now = Changed $before; Check "pages: $name" ($now -ceq $lines) $now }
  Click 'Modern features' 'ListItem'; Picture 'Settings' 'modern'
  Click 'Widescreen camera' 'Button'; Expect 'a switch' 'WidescreenCamera = 0'
  Click 'Widescreen camera' 'Button'; Expect 'the switch back' ''
  Click 'Graphics' 'ListItem'; Picture 'Settings' 'graphics'
  Click 'Full screen' 'ComboBox'; Press 'Down'; Press 'Return'; Expect 'a choice' 'Fullscreen = 1'
  Click 'Full screen' 'ComboBox'; Press 'Up'; Press 'Return'
  Click 'Window scale' 'Spinner'; Press 'Up'; Press 'Return'; Expect 'a number' 'WindowScale = 4'
  Press 'Down'; Press 'Return'
  Click 'Sound' 'ListItem'; Picture 'Settings' 'sound'
  Click 'MSU volume' 'Slider'; Press 'End'; Press 'Left'; Expect 'a slider' 'MSUVolume = 95%'
  Press 'Right'; Expect 'the slider back' ''
  Click 'General' 'ListItem'; Picture 'Settings' 'general'
  Click 'Aspect ratio' 'ComboBox'; Press 'Up'; Press 'Return'; Expect 'the aspect ratio' 'ExtendedAspectRatio = 4:3'
  Click 'Modern features' 'ListItem'
  Check 'pages: a feature says what it needs' (Says 'Requires widescreen')
  Picture 'Settings' 'needs'
  Click 'Widescreen camera' 'Button'; Expect 'such a feature does not change' 'ExtendedAspectRatio = 4:3'
  Click 'General' 'ListItem'; Click 'Reset this page' 'Button'
  $now = @(Lines)
  Check 'pages: the page has its defaults again' (($now -ccontains 'ExtendedAspectRatio = 4:3') -and ($now -ccontains 'Autosave = 0')) (Changed $before)
  Click 'Features' 'ListItem'; Picture 'Settings' 'features'
}

Part 'keys' $FILES {
  Click 'Settings' 'Button'; [void](Window 'Settings')
  Click 'Keyboard' 'ListItem'; Picture 'Settings' 'page'
  $before = @(Lines)
  function Key($row, $key, $line) { Click $row 'Button'; Press $key; Check "keys: $key for $row" (@(Lines) -ccontains $line) (Changed $before) }
  Key 'Up' 'J' 'Controls = j, Down, Left, Right, Right Shift, Return, x, z, s, a, c, v'
  Key 'Up' 'KP1' 'Controls = Keypad 1, Down, Left, Right, Right Shift, Return, x, z, s, a, c, v'
  Key 'Up' 'RightAlt' 'Controls = Right Alt, Down, Left, Right, Right Shift, Return, x, z, s, a, c, v'
  Key 'Up' 'Up' 'Controls = Up, Down, Left, Right, Right Shift, Return, x, z, s, a, c, v'
  Key 'Start' 'Return' 'Controls = Up, Down, Left, Right, Right Shift, Return, x, z, s, a, c, v'
  Key 'Refill health' 'Ctrl+Shift+F5' 'CheatLife = Shift+Ctrl+F5'
  Click 'Up' 'Button'
  Check 'keys: the button waits' ((Find 'Up' 'Button').Current.ItemStatus -ceq 'Press a key…')
  Picture 'Settings' 'waits'
  Press 'Escape'
  Key 'Up' 'Comma' 'Controls = Up, Down, Left, Right, Right Shift, Return, x, z, s, a, c, v'
  Check 'keys: a key that the file cannot hold gets a message' (Says 'cannot take this key')
}

Part 'pad' $FILES {
  Click 'Settings' 'Button'; [void](Window 'Settings')
  Click 'Controller buttons' 'ListItem'; Picture 'Settings' 'page'
  Click 'Press the button for A' 'Button'
  Check 'pad: with no controller the row says so' (Says 'No controller found')
  Press 'J'
  Check 'pad: a key is no button' (Says 'No controller found')
  Press 'Escape'
  Check 'pad: Escape cancels' (Wait { !(@(Texts) -match 'No controller found') })
  $before = @(Lines)
  Click 'A' 'ComboBox'; Press 'Down'; Press 'Return'
  Check 'pad: the list gives another button' ((Changed $before) -cmatch '^Controls = ') (Changed $before)
}

Part 'files-é' ($FILES + @{ 'saves\save0.sav' = "$folder\in\mine" }) {
  [void](Window 'Zelda3'); [void](Says 'Ready to play' 20)
  $before = @(Lines)
  Drop "$folder\in\Nobody.zspr"
  Check "files: a dropped sprite is Link's look" ((Wait { (Changed $before) -ceq 'LinkGraphics = sprites/Nobody.zspr' }) -and (Says "The sprite is Link's look now.")) (Changed $before)
  Drop "$folder\in\no.txt"
  Check 'files: another file gets a message' (Says 'This is no sprite')
  Click 'Settings' 'Button'; [void](Window 'Settings')
  Click "Link$([char]0x2019)s look" 'ComboBox'; Press 'Up'; Press 'Return'
  Check 'files: the list gives Link his own look' (!(@(Lines) -cmatch '^LinkGraphics')) (Changed $before)
  Drop "$folder\my sync é" 'Settings'
  Check 'files: a folder with saves asks which to keep' (Says 'Which saves do you want to keep?')
  Picture 'Settings' 'question'
  Click "The folder's saves" 'Button'
  Check "files: the folder's saves came" ((Wait { [IO.File]::ReadAllText("$app\saves\save0.sav") -ceq 'theirs' }) -and (Test-Path "$app\saves\replaced\save0.sav"))
  Check 'files: the page names the folder' (Says 'my sync é')
  Picture 'Settings' 'sync'
  Click 'End the sync' 'Button'
  Check 'files: the sync ends, and the files stay' ((Wait { !(Test-Path "$app\sync-folder.txt") }) -and (Test-Path "$folder\my sync é\saves\save0.sav"))
}

Part 'music' $FILES {
  $server = Start-Process "$folder\pc_music.exe" -ArgumentList 'serve', 'pack.zip', '48180' -WorkingDirectory $folder -WindowStyle Hidden -PassThru
  try {
    $tracks = { @(Get-ChildItem "$app\msu\*.pcm" -ErrorAction SilentlyContinue).Count }
    Click 'Settings' 'Button'; [void](Window 'Settings')
    Click 'Orchestral music' 'Button'
    Check 'music: the download says how far it is' (Says 'Downloading the tracks')
    Picture 'Settings' 'part'
    Check 'music: the tracks come, and the switch is on' (Wait { (& $tracks) -eq 5 -and @(Lines) -ccontains 'EnableMSU = true' } 40)
    Click 'Orchestral music' 'Button'
    Check 'music: the switch turns it off, and the tracks stay' ((@(Lines) -ccontains 'EnableMSU = false') -and (& $tracks) -eq 5)
  } finally { $server.Kill() }
}
[void](Wait { Remove-Item -Recurse -Force "$folder\run" -ErrorAction SilentlyContinue; !(Test-Path "$folder\run") } 10)
if ($script:failed) { "FAILED: $script:failed" } else { 'All checks passed.' }
