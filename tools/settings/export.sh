#!/bin/zsh
# Prints the settings list of the launcher (launcher/Sources/LauncherCore) for the platforms
# that are not Swift. Run it after a change to that list, and commit what it writes.
#
# usage: tools/settings/export.sh [--check]
#   --check: writes nothing, and fails when a printed file is older than the list.
set -euo pipefail
root="${0:A:h:h:h}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}"
out="$root/build/settings"
swift run --package-path "$root/tools/settings" --scratch-path "$root/build/settings-tool" -q \
  export-settings "$root/zelda3.ini" "$out"

app="$root/android/app/src"
failed=0
for pair in "SettingsData.kt $app/main/java/com/tenneytech/zelda3" "settings_data.h $root/pc" "recomplauncher.json $root/pc" "first-launch.ini $app/test/resources" \
            "classic-widescreen.ini $app/test/resources" "classic.ini $app/test/resources"; do
  read -r name folder <<< "$pair"
  cmp -s "$out/$name" "$folder/$name" && continue
  if [[ "${1:-}" == --check ]]; then
    echo "$folder/$name is not the launcher's list. Run tools/settings/export.sh."
    failed=1
  else
    mkdir -p "$folder"
    cp "$out/$name" "$folder/$name"
    echo "Wrote $folder/$name"
  fi
done
exit $failed
