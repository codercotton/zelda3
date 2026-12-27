#!/bin/zsh
# Runs the checks on Windows. It builds the test programs of pc.sh and the headless runner with
# mingw-w64 (x64), and starts them in a Windows machine of Parallels Desktop, in a folder of their
# own on its disk: %LOCALAPPDATA%\zelda3-tests. The folder has the ROM, so `clean` removes it.
#
#   pc            the test programs of pc.sh
#   game [every]  the checks of run.sh: Windows repeats each 8th of their plays (1: all, in about
#                 15 minutes), and all that a play writes must be equal to the Mac's, byte for byte
#   scenes <folder for the pictures> [S1 M2...]
#                 the package for players, with real keys and a real mouse: windows_scenes.py
#   launcher <folder for the pictures> [setup play...]
#                 the launcher of the package, with real clicks and keys: windows_launcher.ps1
#                 (PACKAGE=old takes the package that is there)
#   recomp        the program as RecompLauncher sets it up and starts it: recomplauncher.ps1
#   clean         removes the folder
#
# usage: tools/tests/windows.sh pc|game|scenes|launcher|recomp|clean    (ZELDA3_VM names another machine than "Windows 11")
set -euo pipefail
cd "${0:A:h:h:h}"
root="$PWD" out=build/windows/tests
mkdir -p $out
# Runs a command there, with the file $input as its input. Now and then prlctl fails with a line of
# its own and does not start the command: then once more. It refuses an output that is a file, so
# a pipe is always between.
input=/dev/null
win() {
  local log=$(mktemp) code
  for try in {1..9}; do
    cat $input | prlctl exec "${ZELDA3_VM:-Windows 11}" --current-user "$@" 2>&1 | tr -d '\r' > $log && code=0 || code=$pipestatus[2]
    [[ $code == 255 ]] && grep -q '^Prl[A-Za-z_]*: ' $log || break
  done
  cat $log
  rm $log
  return $code
}
home="$(win cmd /c 'echo %LOCALAPPDATA%\zelda3-tests')"
[[ "$home" == ?:\\*\\zelda3-tests ]] || { echo "Windows gives no folder: $home" >&2; exit 1; }
# Runs a line of cmd.exe in a folder of the tests.
at() { win cmd /c "cd /d $home\\$1 && $2"; }
# Takes files or folders from here to there.
give() { tar --no-mac-metadata --no-xattrs -czf $out.tgz -C "$1" "${@:3}" && input=$out.tgz win cmd /c "(if not exist $home\\$2 mkdir $home\\$2) && tar -xzf - -C $home\\$2"; }

if [[ "${1:-}" == clean ]]; then
  win cmd /c "if exist $home rmdir /s /q $home"
  exit
fi

[[ -f zelda3.sfc && -f zelda3_assets.dat ]] || { echo "Put your own ROM in $root as zelda3.sfc and run make first." >&2; exit 2; }
if [[ "${1:-}" == scenes || "${1:-}" == launcher ]]; then
  make -s zelda3
  [[ "${PACKAGE:-}" == old ]] || tools/windows/package.sh
else
  tools/windows/build-game.sh
fi
if [[ "${1:-}" == recomp ]]; then
  rm -rf $out
  mkdir -p $out/Zelda3
  cp build/windows/zelda3.exe zelda3.ini pc/recomplauncher.json $out/Zelda3/
  cp zelda3.sfc $out/rom.sfc
  cp zelda3_assets.dat $out/data
  cp android/app/src/test/resources/first-launch.ini $out/
  { printf '$folder = "%s"\n' "$home\\recomp"; cat tools/tests/recomplauncher.ps1; } > $out/run.ps1
  win cmd /c "if exist $home\\recomp rmdir /s /q $home\\recomp"
  give $out recomp Zelda3 rom.sfc data first-launch.ini run.ps1
  win powershell -NoProfile -ExecutionPolicy Bypass -File "$home\\recomp\\run.ps1" | tee $out/recomp.txt
  grep -q '^All checks passed' $out/recomp.txt
  exit
fi
tools/headless.sh > /dev/null  # makes tools/main_copy.inc
rm -rf $out
mkdir -p $out
objs=(build/windows/work/{src,snes}/*.o build/windows/work/third_party/**/*.o)
objs=(${objs:#*/src/main.o} build/windows/work/zelda3.res)
# The flags of the program itself, from the Makefile. The tests set ZELDA3_PC where they need it.
path=($root/build/sdl2-windows/bin $path)
flags() { print 'include Makefile\nprint:; @echo $(filter-out -DZELDA3%,$('$1'))' | make -s -f - print OS=Windows_NT; }
cflags=($(flags CFLAGS)) libs=($(flags SDLFLAGS))
build() {  # <name> <flags and files>
  x86_64-w64-mingw32-gcc $cflags -I src ${@:2} $objs -s -o $out/$1.exe $libs -mconsole
}
pc=(-DSDL_ShowSimpleMessageBox=TestMessageBox '-Dunsetenv(name)=SDL_setenv(name,"",1)' pc/{screen,pages,settings,files,setup,sync,music}.c)
pc_music=(pc_music $pc -DSDL_OpenURL=TestOpenURL tools/tests/pc_music.c)
if [[ "$1" == scenes ]]; then
  build $pc_music  # the server for the music
  exec python3 tools/tests/windows_scenes.py "${2:?a folder for the pictures}" "$home" "${@:3}"
fi
if [[ "$1" == launcher ]]; then
  build $pc_music  # the server for the music
  python3 tools/tests/music_zips.py $out/zips
  mv $out/zips/pack.zip $out/
  cp zelda3.sfc $out/rom.sfc
  cp zelda3_assets.dat $out/data
  cp -R android/app/src/test/resources $out/
  cp -R build/windows/Zelda3 $out/package
  { printf '\xef\xbb\xbf$folder = "%s"; $parts = @(%s)\n' "$home\\launcher" "${(j:,:)${(@qq)${@:3}}}"; cat tools/tests/windows_launcher.ps1; } > $out/run.ps1
  win cmd /c "if exist $home\\launcher rmdir /s /q $home\\launcher"
  give $out launcher pc_music.exe pack.zip rom.sfc data resources package run.ps1
  mkdir -p "${2:?a folder for the pictures}"
  code=0
  win powershell -NoProfile -ExecutionPolicy Bypass -File "$home\\launcher\\run.ps1" | tee $out/launcher.txt || code=$?
  win cmd /c "tar -cf $home\\pictures.tar -C $home\\launcher\\pictures ."
  prlctl exec "${ZELDA3_VM:-Windows 11}" --current-user cmd /c "type $home\\pictures.tar" | tar xf - -C $2
  grep -q '^All checks passed' $out/launcher.txt
  exit
fi
jobs=()
build pc_screen $pc tools/tests/pc_screen.c & jobs+=$!
build pc_run $pc tools/tests/pc_run.c & jobs+=$!
build pc_run_move $pc tools/tests/{pc_run,windows_move}.c & jobs+=$!
build pc_sync $pc -DSDL_ShowMessageBox=TestQuestion tools/tests/pc_sync.c & jobs+=$!
build pc_system $pc tools/tests/pc_system.c & jobs+=$!
x86_64-w64-mingw32-gcc $cflags -I src tools/tests/pc_crt.c src/crt.c -s -o $out/pc_crt.exe $libs -mconsole & jobs+=$!  # it has no game
build pc_launcher $pc tools/tests/pc_launcher.c pc/launcher/core.c & jobs+=$!
build $pc_music & jobs+=$!
build headless_zelda3 tools/headless.c & jobs+=$!
x86_64-w64-mingw32-gcc -O2 -g -Wall -Werror -I . tools/tests/pc_settings.c pc/settings.c -o $out/pc_settings.exe & jobs+=$!
for job in $jobs; do wait $job; done

if [[ "$1" == game ]]; then
  # The Mac makes the plays: the checks run with a runner that notes them.
  base=build/windows/game
  rm -rf $base
  mkdir -p $base/plays $base/game/saves
  cp zelda3.ini zelda3.sfc zelda3_assets.dat $base/game/
  cp -R saves/ref $base/game/saves/
  jobs=() checks=(classic.sh rumble.py landing.py doors.py seamless.py lockon.py horse.py maps.py fog.py tablet.py)
  for check in $checks; do
    tools/tests/$check $base/game tools/tests/record_runner.py > $out/$check.log 2>&1 & jobs+=$!
  done
  for i in {1..$#jobs}; do wait $jobs[i] || { cat $out/$checks[i].log; exit 1; }; done
  plays=($base/plays/*(N:t)) chosen=()
  for (( i = 1; i <= $#plays; i += ${2:-8} )); do chosen+=$plays[i]; done
  echo "$#chosen of $#plays plays"
  cat $base/plays/${^chosen}/sha1 | sort > $out/mac.txt
  cp $out/headless_zelda3.exe $base/
  win cmd /c "if exist $home\\game rmdir /s /q $home\\game"
  give $base game game headless_zelda3.exe plays/${^chosen}/{args,ini}
  # Four workers, one for each processor of the machine. The empty line at the end starts the loop.
  jobs=()
  for worker in {0..3}; do
    cat > $out/worker$worker.ps1 <<PS
\$plays = @(Get-ChildItem '$home\\game\\plays' | Sort-Object Name)
for (\$i = $worker; \$i -lt \$plays.Count; \$i += 4) {
  Set-Location \$plays[\$i].FullName
  \$line = Get-Content args
  cmd /c "..\\..\\headless_zelda3.exe \$line > out 2> errors"
  Get-ChildItem -Exclude args, ini, errors | ForEach-Object {
    \$plays[\$i].Name + ' ' + \$_.Name + ' ' + (Get-FileHash -Algorithm SHA1 \$_).Hash.ToLower()
    Remove-Item \$_
  }
}

PS
    input=$out/worker$worker.ps1 win powershell -NoProfile -Command - > $out/worker$worker.txt & jobs+=$!
  done
  for job in $jobs; do wait $job; done
  sort $out/worker?.txt | sed '/^$/d' > $out/windows.txt
  if diff $out/mac.txt $out/windows.txt > $out/diff.txt; then
    echo "All $(wc -l < $out/mac.txt | tr -d ' ') files of the plays are equal on Windows."
    exit
  fi
  head -20 $out/diff.txt
  echo "FAILED: $(grep -c '^<' $out/diff.txt) files differ. $out/diff.txt has them."
  exit 1
fi

# The folders that pc.sh makes.
for name in files game system sync music launcher run-sdl run-gl run-move; do
  mkdir -p $out/$name
  cp zelda3.ini $out/$name/
done
for name in game system sync music .; do cp zelda3_assets.dat $out/$name/; done
cp zelda3.sfc $out/
mkdir -p $out/sync/{saves,sprites,msu,empty} $out/sync/far/{saves,sprites,msu} $out/run-{sdl,gl,move}/saves
python3 tools/tests/music_zips.py $out/zips
mkdir -p $out/music/far/msu
echo track > $out/music/far/msu/alttp_msu-1.pcm
cp -R saves/ref $out/run-sdl/saves/
cp -R saves/ref $out/run-gl/saves/
cp -R saves/ref $out/run-move/saves/
cp "saves/ref/Chapter 5 - After Hyrule Castle Tower.sav" $out/one.sav
cp "saves/ref/Chapter 2 - After Eastern Palace.sav" $out/two.sav
cp -R android/app/src/test/resources $out/expected
win cmd /c "if exist $home\\pc rmdir /s /q $home\\pc"
give $out pc .

jobs=() names=()
check() {  # <name> <folder> <line>
  at pc\\$2 "set ZELDA3_MUSIC_PAGE=http://127.0.0.1:1/page&& $3" > "$out/$1.log" & jobs+=$! names+=$1
}
check pc_settings files '..\pc_settings.exe ../expected'
check pc_screen game '..\pc_screen.exe ..'
check pc_sync sync '..\pc_sync.exe ../one.sav ../two.sav ..'
check pc_music music '..\pc_music.exe ../zips ..'
check pc_crt files '..\pc_crt.exe && ..\pc_crt.exe gpu'
check pc_system system '..\pc_system.exe 2>&1'
check pc_launcher launcher '..\pc_launcher.exe 2>&1'
check pc_run-sdl run-sdl '..\pc_run.exe ../zelda3.sfc ../zelda3_assets.dat sdl 2>&1'
check pc_run-gl run-gl '..\pc_run.exe ../zelda3.sfc ../zelda3_assets.dat gl 2>&1'
check pc_run-move run-move '..\pc_run_move.exe ../zelda3.sfc ../zelda3_assets.dat gl 2>&1'
failed=""
for i in {1..$#jobs}; do
  wait $jobs[i] || failed+=" $names[i]"
  echo "== $names[i]" && cat "$out/$names[i].log"
done
[[ -z "$failed" ]] && echo "All checks passed on Windows." || { echo "FAILED:$failed"; exit 1; }
