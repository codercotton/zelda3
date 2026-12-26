#!/bin/zsh
# Makes the Android app for players, signed with the key of tools/android/make-key.sh.
#
# Output: build/android/zelda3-<version>-android-universal.apk
set -euo pipefail
root="${0:A:h:h:h}"
export ZELDA3_KEY="${ZELDA3_KEY:-$HOME/.config/zelda3/android-key.p12}"
[[ -f "$ZELDA3_KEY" ]] || { echo "No key to sign with. Run tools/android/make-key.sh once." >&2; exit 1; }
export ZELDA3_KEY_PASSWORD="$(security find-generic-password -a zelda3 -s "zelda3 Android key" -w ${ZELDA3_KEYCHAIN:-})"
# The cache of the configuration would keep the password.
"$root/tools/android/build.sh" --no-configuration-cache testDebugUnitTest lintRelease assembleRelease
version="$(sed -n 's/.*versionName = "\(.*\)"/\1/p' "$root/android/app/build.gradle.kts")"
app="$root/build/android/zelda3-$version-android-universal.apk"
made="$root/build/android/app/outputs/apk/release/app-release.apk"
if unzip -p "$made" | grep -ac "$HOME" > /dev/null; then echo "The app names a folder of this Mac." >&2; exit 1; fi
cp "$made" "$app"
export JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk@17}"
tools=("${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"/build-tools/*(On))
"$tools[1]/apksigner" verify --print-certs "$app" | grep -E 'certificate (DN|SHA-256)'
echo "Made $app"
