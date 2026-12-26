#!/bin/zsh
# Builds the Android app (android/) and runs its unit tests.
# Needs a JDK 17 and the Android SDK with ndk;28.2.13676358 (docs/android-build.md).
#
# usage: tools/android/build.sh [Gradle tasks] (default: the unit tests, lint and the debug app)
# Output: build/android/app/outputs/apk/
set -euo pipefail
root="${0:A:h:h:h}"
source "$root/tools/sdl2-source.sh"
[[ -d "$src" ]] || sdl2_source
export JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk@17}"
export ANDROID_HOME="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"
tasks=($@)
(( $#tasks )) || tasks=(testDebugUnitTest lintDebug assembleDebug)
cd "$root/android"
./gradlew --console=plain $tasks
