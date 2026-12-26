#!/bin/zsh
# Builds the headless runner (tools/headless.c) for Android, from the sources of the app and with
# the app's SDL2. tools/tests/android_game.sh runs the game's checks with it on an emulator.
# Run tools/android/build.sh first.
#
# Output: build/android/runner/headless_zelda3 and libSDL2.so
set -euo pipefail
setopt extended_glob
root="${0:A:h:h:h}"
cd "$root"
source tools/sdl2-source.sh
ndk="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}/ndk/28.2.13676358"
cc=("$ndk"/toolchains/llvm/prebuilt/*/bin/aarch64-linux-android29-clang)
out=build/android/runner
rm -rf $out
mkdir -p $out/obj
unzip -qjo build/android/app/outputs/apk/debug/app-debug.apk lib/arm64-v8a/libSDL2.so -d $out
# As in tools/headless.sh: a copy of src/main.c whose static helpers headless.c can call.
sed -e 's/^int main(int argc, char\*\* argv) {/int zelda3_sdl_main(int argc, char** argv) {/' \
    -e 's/^#undef main$//' src/main.c > $out/main_copy.inc
sed "s,\"main_copy.inc\",\"$root/$out/main_copy.inc\"," tools/headless.c > $out/headless.c
flags=(-O2 -Werror -I . -I src -I tools -I "$src/include" -DSYSTEM_VOLUME_MIXER_AVAILABLE=0 -DSDL_MAIN_HANDLED -Dzelda3_main=zelda3_sdl_main)
files=(src/*.c~src/(main|opengl|glsl_shader).c snes/*.c third_party/opus-1.3.1-stripped/opus_decoder_amalgam.c
       android/app/src/main/jni/host.c $out/headless.c)
print -l $files | xargs -P 8 -I{} sh -c '"$0" "$@" -c {} -o '$out'/obj/$(basename {} .c).o' $cc $flags
$cc $out/obj/*.o -o $out/headless_zelda3 -L $out -lSDL2 -lm -llog -landroid
echo "Built $out/headless_zelda3"
