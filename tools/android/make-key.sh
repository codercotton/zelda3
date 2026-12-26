#!/bin/zsh
# Makes the key that signs the Android app for players. The owner of the app runs it once.
# Android accepts an update only with the same key, so keep a copy of both parts away from this Mac:
# the file, and its password from Keychain Access ("zelda3 Android key").
set -euo pipefail
key="${ZELDA3_KEY:-$HOME/.config/zelda3/android-key.p12}"
[[ ! -e "$key" ]] || { echo "There is a key already: $key"; exit 1; }
export JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk@17}"
mkdir -p "${key:h}"
umask 077
export ZELDA3_KEY_PASSWORD="$(openssl rand -hex 24)"
security -i <<< "add-generic-password -a zelda3 -s \"zelda3 Android key\" -w $ZELDA3_KEY_PASSWORD ${ZELDA3_KEYCHAIN:-}"
[[ "$(security find-generic-password -a zelda3 -s "zelda3 Android key" -w ${ZELDA3_KEYCHAIN:-})" == "$ZELDA3_KEY_PASSWORD" ]]
"$JAVA_HOME/bin/keytool" -genkeypair -keystore "$key" -storetype PKCS12 -alias zelda3 -keyalg RSA -keysize 4096 \
  -validity 10950 -dname "CN=zelda3" -storepass:env ZELDA3_KEY_PASSWORD
echo "Made the key: $key"
echo "Its password is in Keychain Access, with the name \"zelda3 Android key\"."
echo "Now put the file and the password in your password manager. With the key lost, no player can update the app."
