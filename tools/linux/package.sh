#!/bin/bash
# Makes the downloads for players on Linux, for ARM and for Intel and AMD: the launcher, the game,
# the settings file and the licenses. No ROM, no game data. The launcher, or the game alone, asks
# for the player's own ROM at its first start. Runs on Debian 12: tools/tests/linux.sh package starts it in the machine.
#
# Output: build/linux/zelda3-<version>-linux-<arm64|x64>.tar.gz
set -euo pipefail
cd "$(dirname "$0")/../.."
tools/linux/build-game.sh "$@"
version="$(sed -n 's/.*versionName = "\(.*\)"/\1/p' android/app/build.gradle.kts)"
license() { printf '\n\n---- %s\n\n' "$1"; cat "$2"; }
for one in ${@:-arm64 x64}; do
  out="build/linux/$one/Zelda3"
  rm -rf "$out"
  mkdir "$out"
  for program in zelda3 zelda3-launcher; do
    "$([[ $one == x64 ]] && echo x86_64 || echo aarch64)-linux-gnu-strip" -o "$out/$program" "build/linux/$one/$program"
  done
  cp zelda3.ini pc/recomplauncher.json "$out/"
  {
    cat LICENSE.txt
    license "SDL2" build/deps/SDL2-*/LICENSE.txt
    license "Opus" third_party/opus-1.3.1-stripped/COPYING
  } > "$out/LICENSE.txt"
  file="build/linux/zelda3-$version-linux-$one.tar.gz"
  tar czf "$file" --owner=0 --group=0 -C "build/linux/$one" Zelda3
  echo "Made $file"
done
