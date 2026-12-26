#!/bin/zsh
# Makes the download for players on Windows (x64): the launcher, the game, the settings file and
# the licenses.
# No ROM, no game data. The program asks for the player's own ROM at its first start.
#
# Output: build/windows/zelda3-windows-x64.zip
set -euo pipefail
cd "${0:A:h:h:h}"
tools/windows/build-game.sh
tools/windows/build-launcher.sh
cd build/windows
rm -rf Zelda3 zelda3-windows-x64.zip
mkdir Zelda3
x86_64-w64-mingw32-strip -o Zelda3/zelda3.exe zelda3.exe
cp ../../zelda3.ini ../../pc/recomplauncher.json "Zelda3 Launcher.exe" Zelda3/
cp -R launcher Zelda3/
license() { printf '\n\n---- %s\n\n' "$1"; cat "$2"; }
{
  cat ../../LICENSE.txt
  license "SDL2" ../deps/windows/SDL2-*/LICENSE.txt
  license "Opus" ../../third_party/opus-1.3.1-stripped/COPYING
  license "mingw-w64" "$(brew --prefix mingw-w64)/COPYING"
  printf '\n\n---- .NET and the Windows App SDK, which the launcher uses: launcher\\licenses\n'
} | sed 's/\r*$/\r/' > Zelda3/LICENSE.txt
if grep -rla "$HOME" Zelda3; then echo "These files name a folder of this Mac." >&2; exit 1; fi
zip -qrX zelda3-windows-x64.zip Zelda3
echo "Made $PWD/zelda3-windows-x64.zip"
