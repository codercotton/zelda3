#!/bin/bash
# Builds SDL2 and the game on Debian 12 (make-vm.sh makes such a machine), for ARM and for Intel
# and AMD. SDL2 goes into the program. It loads the sound, the window and the input of the
# player's desktop at the start, so the program needs only the C library.
#
# Output: build/linux/<arm64|x64>/zelda3 and zelda3-launcher (pc/launcher/linux)
set -euo pipefail
cd "$(dirname "$0")/../.."
root="$PWD"
. tools/sdl2-source.sh
build() {  # <folder> <the compiler's name for the system>
  local out="$root/build/linux/$1" sdl="$root/build/linux/$1/sdl2" work="$root/build/linux/$1/work"
  export CC="$2-gcc" PKG_CONFIG_LIBDIR="/usr/lib/$2/pkgconfig:/usr/share/pkgconfig"
  mkdir -p "$out"
  if [[ "$(cat "$sdl/VERSION" 2>/dev/null)" != "$version" ]]; then
    rm -rf "$sdl" "$out/sdl2-work"
    mkdir -p "$out/sdl2-work"
    (cd "$out/sdl2-work" && "$src/configure" --host="$2" --prefix="$sdl" --disable-shared --enable-static > configure.log && make -j"$(nproc)" > make.log 2>&1 && make install > install.log)
    echo "$version" > "$sdl/VERSION"
  fi
  rm -rf "$work"
  mkdir -p "$work"
  rsync -a --exclude '*.o' src snes third_party pc Makefile "$work/"
  (cd "$work" && PATH="$sdl/bin:$PATH" make -j"$(nproc)" zelda3 CC="$CC" > ../build.log 2>&1) || { grep -E 'error|warning|undefined' "$out/build.log" >&2 || tail -30 "$out/build.log" >&2; return 1; }
  cp "$work/zelda3" "$out/"
  # The launcher uses the player's own GTK 4 and libadwaita. Their headers are the same for both kinds.
  (
    cd "$work"
    glib-compile-resources --sourcedir pc/launcher/linux --generate-source --target launcher_resources.c pc/launcher/linux/launcher.gresource.xml
    "$CC" -O2 -Wall -Werror -Wno-format-truncation -Wno-unused-variable -I . -DSTB_IMAGE_IMPLEMENTATION -DGDK_VERSION_MIN_REQUIRED=GDK_VERSION_4_6 -DGDK_VERSION_MAX_ALLOWED=GDK_VERSION_4_6 -DADW_VERSION_MAX_ALLOWED=ADW_VERSION_1_1 \
      -I "/usr/lib/$2/glib-2.0/include" $(PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig pkg-config --cflags libadwaita-1) $("$sdl/bin/sdl2-config" --cflags) \
      pc/launcher/linux/main.c launcher_resources.c pc/launcher/core.c pc/{pages,settings,files,setup,sync,music}.c src/extract*.c src/util.c \
      -o "$out/zelda3-launcher" -L "/usr/lib/$2" -l:libadwaita-1.so.0 -l:libgtk-4.so.1 -lgio-2.0 -lgobject-2.0 -lglib-2.0 $("$sdl/bin/sdl2-config" --static-libs) -lm
  )
  echo "Built $out/zelda3 and zelda3-launcher"
}
if [[ ! -d "$src" ]]; then
  sdl2_source
  # SDL2's message box asks for a font that not every desktop has. Every X server has "fixed".
  sed -i 's/^\(static const char g_MessageBoxFont\[\] = ".*\)";$/\1,fixed";/' "$src/src/video/x11/SDL_x11messagebox.c"
  grep -q ',fixed";' "$src/src/video/x11/SDL_x11messagebox.c"
fi
for one in ${@:-arm64 x64}; do
  case $one in arm64) build arm64 aarch64-linux-gnu ;; x64) build x64 x86_64-linux-gnu ;; esac &
done
wait %1
[[ -z "$(jobs -p)" ]] || wait %2
