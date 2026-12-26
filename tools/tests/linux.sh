#!/bin/zsh
# Runs the checks on Linux: in the machine of tools/linux/make-vm.sh, for ARM and for Intel and AMD
# (x64, which Rosetta runs there). Its folders there have the ROM, so `clean` removes them.
#
#   build         the programs, from the sources of this folder
#   pc            pc.sh, on the machine's desktop
#   game          run.sh, the checks of the game itself
#   package       the downloads for players, in build/linux here
#   scenes <folder for the pictures> [S1 M2...]
#                 the package, with real keys on the machine's desktop: linux_scenes.py (after pc)
#   launcher <folder for the pictures> [setup play...]
#                 the launcher of the package, with real clicks and keys: linux_launcher.py (after pc)
#   recomp        the package as RecompLauncher sets it up and starts it, with no window: recomplauncher.py
#   clean         removes the folders
#
# usage: tools/tests/linux.sh build|pc|game|package|recomp|clean [arm64|x64]
#        KIND=arm64|x64 tools/tests/linux.sh scenes|launcher <folder> [S1 M2...|setup play...]
set -euo pipefail
cd "${0:A:h:h:h}"
on() { tools/linux/ssh.sh "$@"; }
what="${1:?build, pc, game, package, scenes, launcher, recomp or clean}" which=(arm64 x64)
[[ $what == scenes ]] && exec python3 tools/tests/linux_scenes.py "${2:?a folder for the pictures}" ${KIND:-arm64} "${@:3}"
if [[ $what == launcher ]]; then
  kind=${KIND:-arm64} pictures="${2:?a folder for the pictures}" home=launcher-${KIND:-arm64} pack=$(mktemp -d)
  mkdir $pack/package
  tar xzf build/linux/zelda3-*-linux-$kind.tar.gz -C $pack/package --strip-components 1
  cp zelda3.sfc $pack/rom.sfc
  cp zelda3_assets.dat $pack/data
  cp -R android/app/src/test/resources $pack/
  cp tools/tests/linux_(play|launcher).py $pack/
  tar --no-mac-metadata --no-xattrs -czf - -C $pack . | on "rm -rf $home && mkdir $home && cd $home && tar xzf - && cp ~/pc-$kind/build/tests-pc/pc_music server && cp ~/pc-$kind/build/tests-pc/zips/pack.zip ."
  rm -r $pack
  code=0
  on "cd $home && DISPLAY=:0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus python3 linux_launcher.py . ${@:3} 2>&1" || code=$?
  mkdir -p $pictures
  on "cd $home/pictures && tar cf - ." | tar xf - -C $pictures
  on "rm -rf $home"
  exit $code
fi
[[ -n "${2:-}" ]] && which=($2)
if [[ $what == recomp ]]; then
  [[ -n ${2:-} ]] && which=($2)
  jobs=() code=0
  for kind in $which; do
    { cat build/linux/zelda3-*-linux-$kind.tar.gz > build/linux/recomp-$kind.tgz
      tar --no-mac-metadata --no-xattrs -czf - build/linux/recomp-$kind.tgz tools/tests/recomplauncher.py android/app/src/test/resources zelda3.sfc zelda3_assets.dat |
        on "rm -rf recomp-$kind && mkdir recomp-$kind && cd recomp-$kind && tar xzf - && tar xzf build/linux/recomp-$kind.tgz &&
            python3 tools/tests/recomplauncher.py Zelda3 zelda3.sfc zelda3_assets.dat android/app/src/test/resources 2>&1; code=\$?; cd; rm -rf recomp-$kind; exit \$code"
    } > build/linux/recomp-$kind.txt & jobs+=$!
  done
  for i in {1..$#which}; do wait $jobs[i] || code=1; echo "$which[i]:"; cat build/linux/recomp-$which[i].txt; done
  exit $code
fi
if [[ $what == clean ]]; then
  on 'rm -rf zelda3 pc-* game-* scenes-* launcher-* recomp-*'
  exit
fi
[[ -f zelda3.sfc && -f zelda3_assets.dat ]] || { echo "Put your own ROM in $PWD as zelda3.sfc and run make first." >&2; exit 2; }
[[ -f build/deps/SDL2-2.32.10.tar.gz ]] || tools/windows/build-sdl2.sh > /dev/null  # it downloads SDL2
# SDL2 stays in the machine's folder `zelda3` from build to build.
tar --no-mac-metadata --no-xattrs -czf - --exclude '*.o' src snes third_party pc assets Makefile zelda3.ini LICENSE.txt zelda3.sfc zelda3_assets.dat \
  tools/*.(sh|c) tools/{linux,tests} saves/ref android/app/src/test/resources android/app/build.gradle.kts build/deps/SDL2-*.tar.gz |
  on "mkdir -p zelda3 && cd zelda3 && rm -rf src snes pc tools build/linux/*.tar.gz && tar xzf - && tools/linux/$([[ $what == package ]] && echo package || echo build-game).sh $which"
if [[ $what == package ]]; then
  mkdir -p build/linux
  on "cd zelda3/build/linux && tar cf - *.tar.gz" | tar xf - -C build/linux
fi
[[ $what == build || $what == package ]] && exit
script=$([[ $what == pc ]] && echo pc.sh || echo run.sh)
check() {  # <arm64|x64>
  local log=build/linux-$what-$1.txt
  if on bash -s > $log 2>&1 <<EOF
set -e
rm -rf ~/$what-$1
mkdir ~/$what-$1
cd ~/zelda3
tar cf - --exclude ./build . | tar xf - -C ~/$what-$1
cd ~/$what-$1
export PATH="\$HOME/zelda3/build/linux/$1/sdl2/bin:\$PATH" DISPLAY=:0
export ASAN_OPTIONS=detect_leaks=0  # as on the Mac
[ $1 = arm64 ] || export CC=x86_64-linux-gnu-gcc
mv zelda3_assets.dat mac.dat
make -s -j4 zelda3 zelda3_assets.dat
cmp zelda3_assets.dat mac.dat
echo "The game data is equal to the Mac's."
tools/tests/$script
EOF
  then
    echo "ok      $1: $(tail -1 $log)"
  else
    echo "FAILED  $1: $log"
    return 1
  fi
}
# One after the other: two of pc.sh would ask for the same port.
failed=0
for one in $which; do check $one || failed=1; done
exit $failed
