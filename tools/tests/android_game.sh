#!/bin/sh
# Runs the checks of the game (run.sh) on an Android emulator or phone: the same sources, built by
# the NDK, on Android's own C library. The checks run here and start the runner over adb.
# Run tools/tests/run.sh first: it makes the game folder build/tests.
#
# usage: tools/tests/android_game.sh <adb serial> [check...]
set -eu
cd "$(dirname "$0")/../.."
export ANDROID_SERIAL="$1"
# common.py starts half as many plays as there are cores, and the runner takes 7. With more, a play
# can wait for its turn until its time is over.
export PYTHON_CPU_COUNT=14
shift
[ $# -gt 0 ] || set -- classic.sh rumble.py landing.py doors.py seamless.py lockon.py horse.py maps.py fog.py tablet.py
tools/android/build-runner.sh
home=/data/local/tmp/zelda3
adb shell "rm -rf $home; mkdir -p $home"
adb push -q build/android/runner/headless_zelda3 build/android/runner/libSDL2.so $home/
adb push -q build/tests $home/game
failed=""
for check in "$@"; do
  echo "== $check"
  "tools/tests/$check" build/tests tools/tests/android_runner.py || failed="$failed $check"
done
[ -z "$failed" ] && echo "All checks passed on Android." || { echo "FAILED:$failed"; exit 1; }
