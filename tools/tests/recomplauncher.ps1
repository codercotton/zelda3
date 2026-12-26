# The part of recomplauncher.py that Windows must show: the setup step with no window, with its
# lines in a pipe, and Play. windows.sh recomp puts $folder before it, where the download is.
$ErrorActionPreference = 'Stop'
$failed = 0
function Check($ok, $name) { if ($ok) { "ok      $name" } else { "FAILED  $name"; $script:failed++ } }
function Same($a, $b) { (Get-FileHash $a).Hash -eq (Get-FileHash $b).Hash }
function Run($arguments) {
  $start = New-Object System.Diagnostics.ProcessStartInfo "$folder\Zelda3\zelda3.exe", $arguments
  $start.WorkingDirectory = "$folder\Zelda3"
  $start.UseShellExecute = $false
  $start.EnvironmentVariables['RECOMPLAUNCHER'] = '1'
  $start.EnvironmentVariables['RECOMPLAUNCHER_DATA'] = $data
  $start.EnvironmentVariables['SDL_AUDIODRIVER'] = 'dummy'
  $start.EnvironmentVariables['ZELDA3_MUSIC_PAGE'] = 'http://127.0.0.1:1/page'
  $start.RedirectStandardOutput = $true
  $start.StandardOutputEncoding = [Text.Encoding]::UTF8
  [Diagnostics.Process]::Start($start)
}
function Prepare($arguments) {
  $run = Run "--prepare $arguments"
  $script:lines = @($run.StandardOutput.ReadToEnd().Trim() -split "`r?`n")
  $run.WaitForExit()
  $run.ExitCode
}
function Others { (Get-ChildItem "$folder\Zelda3" -Recurse | Where-Object { -not $_.FullName.StartsWith($data) } | ForEach-Object FullName) -join "`n" }

# A name with a space and a letter outside ASCII, for the ROM and for the data.
$rom = "$folder\My " + [char]0x17D + "elda.sfc"
Move-Item "$folder\rom.sfc" $rom
$data = "$folder\Zelda3\recompdata"
$null = mkdir $data
$before = Others
Check ((Prepare "`"$folder\Zelda3\recomplauncher.json`"") -ne 0 -and $lines[-1].StartsWith('wrong-input game This is not the US ROM')) 'a wrong ROM is named as the wrong input'
Check ((Prepare "`"$rom`"") -eq 0 -and $lines[0] -match '^progress 0\.\d+ \S' -and $lines[-1].StartsWith('progress 1 ')) 'the setup step works and says how far it is'
Check (Same "$data\zelda3_assets.dat" "$folder\data") 'the game data equals the right one'
Check (Same "$data\zelda3.user.ini" "$folder\first-launch.ini") 'the first settings are the launcher''s own'
Remove-Item "$data\zelda3_assets.dat"
Check ((Prepare '') -eq 0 -and (Same "$data\zelda3_assets.dat" "$folder\data")) 'the step runs again with no copy'
$game = Run ''
for ($i = 0; $i -lt 100 -and $game.MainWindowHandle -eq 0; $i++) { Start-Sleep -Milliseconds 100; $game.Refresh() }
Start-Sleep 3
$title = $game.MainWindowTitle
$null = $game.CloseMainWindow()
$ended = $game.WaitForExit(10000)
if (-not $ended) { $game.Kill() }
Check ($title -like 'The Legend of Zelda*' -and $ended -and $game.ExitCode -eq 0 -and (Test-Path "$data\saves\save0.sav")) "Play starts the game, and it saves in the data folder ($title)"
Check ((Others) -eq $before) 'nothing is written beside the data folder'
if ($failed) { "$failed failed"; exit 1 } else { 'All checks passed.' }
