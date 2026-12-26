#!/bin/sh
# Checks the parts for Windows and Linux: the settings file, the settings screen, the setup and
# the start in place. No window shows.
# usage: tools/tests/pc.sh    (CC names another compiler)
set -eu
cd "$(dirname "$0")/../.."
root="$PWD"
# No check asks the real page of the music.
export ZELDA3_MUSIC_PAGE=http://127.0.0.1:1/page
rm -rf build/tests-pc
mkdir -p build/tests-pc/files
${CC:-cc} -O1 -g -Wall -Werror -fsanitize=address,undefined -fno-sanitize-recover=all -I . tools/tests/pc_settings.c pc/settings.c -o build/tests-pc/pc_settings
cp zelda3.ini build/tests-pc/files/
cd build/tests-pc/files
../pc_settings "$root/android/app/src/test/resources"

# The settings screen needs the game's font, and the setup needs the ROM.
cd "$root"
if [ ! -f zelda3_assets.dat ] || [ ! -f zelda3.sfc ]; then
  echo "No zelda3.sfc or zelda3_assets.dat: the settings screen and the setup are not checked."
  exit
fi
make -s zelda3
tools/headless.sh > /dev/null  # makes tools/main_copy.inc
out="$root/build/tests-pc"
mkdir -p "$out/game" "$out/pictures"
# On the Mac, Homebrew's sdl2 is a layer over SDL3. The packages have the real SDL2, and so does
# the Mac app's build (tools/macos/build-sdl2.sh).
sdl_cflags=$(sdl2-config --cflags) sdl_libs=$(sdl2-config --libs)
if [ -x build/sdl2/bin/sdl2-config ]; then
  sdl_cflags=$(build/sdl2/bin/sdl2-config --cflags) sdl_libs=$(build/sdl2/bin/sdl2-config --static-libs)
elif [ "$(uname)" = Darwin ]; then
  echo "Run tools/macos/build-sdl2.sh first." >&2
  exit 1
fi
build() {
  ${CC:-cc} -O1 -g -Wall -Wno-unused-function -Wno-deprecated-declarations -Werror \
    -fsanitize=address,undefined -fno-sanitize-recover=all \
    -I . -iquote src $sdl_cflags -DSYSTEM_VOLUME_MIXER_AVAILABLE=0 $2 \
    pc/screen.c pc/pages.c pc/settings.c pc/files.c pc/setup.c pc/sync.c pc/music.c $(ls src/*.o snes/*.o | grep -v '^src/main.o$') \
    third_party/gl_core/gl_core_3_1.o third_party/opus-1.3.1-stripped/opus_decoder_amalgam.o \
    -o "$out/$1" $sdl_libs -lm
}
boxes="-DSDL_ShowSimpleMessageBox=TestMessageBox"
build pc_screen "$boxes tools/tests/pc_screen.c" & one=$!
build pc_run "$boxes tools/tests/pc_run.c" & two=$!
build pc_sync "$boxes -DSDL_ShowMessageBox=TestQuestion tools/tests/pc_sync.c" & three=$!
build zelda3 "-DZELDA3_PC -DZELDA3_MAIN=zelda3_main pc/main.c src/main.c" & four=$!
build pc_system "$boxes tools/tests/pc_system.c" & five=$!
build pc_music "$boxes -DSDL_OpenURL=TestOpenURL tools/tests/pc_music.c" & six=$!
build pc_launcher "$boxes tools/tests/pc_launcher.c pc/launcher/core.c" & seven=$!
${CC:-cc} -O1 -g -Wall -Werror -fsanitize=address,undefined -fno-sanitize-recover=all -I . -iquote src $sdl_cflags \
  tools/tests/pc_crt.c src/crt.c -o "$out/pc_crt" $sdl_libs -lm & eight=$!
build pc_deck "$boxes -DSDL_RenderPresent=TestPresent tools/tests/pc_deck.c" & nine=$!
wait $eight; wait $one; wait $two; wait $three; wait $four; wait $five; wait $six; wait $seven; wait $nine
# The CRT filters, and on a Mac with its GPU too.
"$out/pc_crt"
[ "$(uname)" != Darwin ] || "$out/pc_crt" gpu
cp zelda3.ini zelda3_assets.dat "$out/game/"
(cd "$out/game" && ../pc_screen "$out/pictures")
mkdir -p "$out/system"
cp zelda3.ini zelda3_assets.dat "$out/system/"
(cd "$out/system" && ../pc_system)
mkdir -p "$out/launcher"
cp zelda3.ini "$out/launcher/"
(cd "$out/launcher" && ../pc_launcher)
mkdir -p "$out/deck"
cp zelda3.ini "$out/deck/"
(cd "$out/deck" && ../pc_deck "$root/zelda3.sfc" "$out/pictures")

# The program as RecompLauncher sets it up and starts it.
mkdir -p "$out/recomp"
cp "$out/zelda3" zelda3.ini pc/recomplauncher.json "$out/recomp/"
python3 tools/tests/recomplauncher.py "$out/recomp" zelda3.sfc zelda3_assets.dat android/app/src/test/resources

# The music download, with a server and small zips of its own.
mkdir -p "$out/music/far/msu" "$out/zips"
python3 tools/tests/music_zips.py "$out/zips"
cp zelda3.ini zelda3_assets.dat "$out/music/"
echo track > "$out/music/far/msu/alttp_msu-1.pcm"
(cd "$out/music" && ../pc_music "$out/zips" "$out/pictures")

# The sync folder: its rule, the screen and the running game.
sync="$out/sync"
mkdir -p "$sync/saves" "$sync/sprites" "$sync/msu" "$sync/far/saves" "$sync/far/sprites" "$sync/far/msu" "$sync/empty"
cp zelda3.ini zelda3_assets.dat "$sync/"
(cd "$sync" && ../pc_sync "$root/saves/ref/Chapter 5 - After Hyrule Castle Tower.sav" "$root/saves/ref/Chapter 2 - After Eastern Palace.sav" "$out/pictures")

# The program itself syncs at its start and at its end.
run="$out/program" far="$out/program-far/saves"
mkdir -p "$run" "$far"
cp zelda3.ini zelda3_assets.dat "$run/"
sed -e 's/^EnableAudio = .*/EnableAudio = 0/' -e 's/^Autosave = .*/Autosave = 1/' -e 's/^OutputMethod = .*/OutputMethod = SDL-Software/' zelda3.ini > "$run/zelda3.user.ini"
printf '%s\n' "$out/program-far" > "$run/sync-folder.txt"
cp "saves/ref/Chapter 5 - After Hyrule Castle Tower.sav" "$far/save0.sav"
touch -t 202401011200 "$far/save0.sav"
cp "$far/save0.sav" "$out/first.sav"
(cd "$run" && SDL_VIDEODRIVER=dummy exec "$out/zelda3" > "$out/program.log" 2>&1) & program=$!
wait_for() { for i in 1 2 3 4 5 6 7 8 9 10; do eval "$1" && return; sleep 0.5; done; echo "FAILED  $2"; cat "$out/program.log"; kill $program 2> /dev/null; exit 1; }
wait_for 'cmp -s "$run/saves/save0.sav" "$out/first.sav"' "the program takes the save of the folder at its start"
sleep 1
kill -TERM $program  # SDL makes it a click on the close button
wait_for '! kill -0 $program 2> /dev/null' "the program ends"
wait $program || { echo "FAILED  the program ends well"; cat "$out/program.log"; exit 1; }
wait_for '! cmp -s "$far/save0.sav" "$out/first.sav" && cmp -s "$far/save0.sav" "$run/saves/save0.sav"' "the program gives its save to the folder at its end"
echo "ok      the program syncs at its start and at its end"

# The setup and the main loop, with the SDL renderer and no display, and with OpenGL.
run() {
  mkdir -p "$out/run-$1/saves"
  cp zelda3.ini "$out/run-$1/"
  cp -R saves/ref "$out/run-$1/saves/"
  (cd "$out/run-$1" && ../pc_run "$root/zelda3.sfc" "$root/zelda3_assets.dat" $1) > "$out/run-$1.log" 2>&1
}
run sdl & one=$!
two=
if [ "$(uname)" = Darwin ] || [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
  run gl & two=$!
else
  echo "No display: OpenGL is not checked."
fi
failed=0
wait $one || failed=1
[ -z "$two" ] || wait $two || failed=1
for log in "$out"/run-*.log; do echo "$(basename "$log" .log):" && cat "$log"; done
exit $failed
