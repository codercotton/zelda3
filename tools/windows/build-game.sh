#!/bin/zsh
# Builds the game for Windows on x64, with mingw-w64 (Homebrew: mingw-w64). It builds from a fresh
# copy of the sources with the Makefile, so the objects of a normal `make` stay as they are.
#
# Output: build/windows/zelda3.exe
set -euo pipefail
root="${0:A:h:h:h}"
"$root/tools/windows/build-sdl2.sh"
out="$root/build/windows"
work="$out/work"
rm -rf "$work"
mkdir -p "$work"
rsync -a --exclude '*.o' "$root"/{src,snes,third_party,pc,Makefile} "$work/"
cd "$work"
PATH="$root/build/sdl2-windows/bin:$PATH" make -j"$(sysctl -n hw.ncpu)" -k zelda3 OS=Windows_NT \
  CC=x86_64-w64-mingw32-gcc WINDRES=x86_64-w64-mingw32-windres > ../build.log 2>&1 || {
  grep -E ' error: |warning: |undefined reference|: No such' ../build.log >&2 || tail -30 ../build.log >&2
  exit 1
}
cp zelda3.exe ../
echo "Built $out/zelda3.exe (x64)"
