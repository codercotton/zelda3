#!/bin/zsh
# Builds SDL2 as a static library for Windows on x64, with mingw-w64 (Homebrew: mingw-w64).
#
# Output: build/sdl2-windows/include/SDL2, lib/libSDL2.a and bin/sdl2-config
# The SDL2 release and where it comes from: tools/sdl2-source.sh.
set -euo pipefail
root="${0:A:h:h:h}"
source "$root/tools/sdl2-source.sh"
out="$root/build/sdl2-windows"
if [[ -f "$out/lib/libSDL2.a" && "$(cat "$out/VERSION" 2>/dev/null)" == "$version" ]]; then
  echo "SDL2 $version is already built in $out"
  exit 0
fi
# A source folder of its own: the Android build reads the shared one.
deps+=/windows
SDL2_TARBALL="${SDL2_TARBALL:-$root/build/deps/SDL2-$version.tar.gz}"
[[ -f "$SDL2_TARBALL" ]] || unset SDL2_TARBALL
src="$deps/SDL2-$version"
sdl2_source
rm -rf "$out" "$deps/work"
mkdir -p "$deps/work"
cd "$deps/work"
# SDL2 keeps the names of its source files: without the folder of the build Mac.
"$src/configure" --host=x86_64-w64-mingw32 --prefix="$out" --disable-shared --enable-static \
  CC="x86_64-w64-mingw32-gcc -ffile-prefix-map=$deps=build" > configure.log
make -j"$(sysctl -n hw.ncpu)" > make.log
make install > install.log
echo "$version" > "$out/VERSION"
echo "Built $out/lib/libSDL2.a (x64)"
