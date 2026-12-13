#!/usr/bin/env bash
set -euo pipefail

if [[ "$#" -ne 3 ]]; then
  echo "usage: verify-sqlcipher-apk.sh <apk> <abi> <build-tools-version>" >&2
  exit 2
fi

apk="$1"
abi="$2"
build_tools="$3"
tools_dir="$ANDROID_HOME/build-tools/$build_tools"

[[ -s "$apk" ]] || { echo "::error::APK is missing or empty: $apk"; exit 1; }
badging="$("$tools_dir/aapt" dump badging "$apk")"
grep -F "package: name='com.bulldogshot10.miora'" <<< "$badging"
unzip -l "$apk" | grep -F "lib/$abi/libsqlcipher.so"
unzip -l "$apk" | grep -F "lib/$abi/libmiora_widget.so"
unzip -l "$apk" | grep -F "lib/$abi/libcrypto_3.so"
unzip -l "$apk" | grep -F "lib/$abi/libssl_3.so"

class_found=false
tmp_dex="$(mktemp)"
trap 'rm -f "$tmp_dex"' EXIT
while IFS= read -r dex_entry; do
  unzip -p "$apk" "$dex_entry" > "$tmp_dex"
  if strings "$tmp_dex" | grep -F 'SQLiteCustomFunction' > /dev/null; then
    class_found=true
    break
  fi
done < <(unzip -Z1 "$apk" | grep -E '^classes([0-9]+)?[.]dex')

if [[ "$class_found" != true ]]; then
  echo "::error::SQLCipher Android JNI class SQLiteCustomFunction is missing from APK DEX files."
  exit 1
fi

"$tools_dir/apksigner" verify --verbose "$apk"
echo "Verified package, SQLCipher, native widget, OpenSSL 3 runtime libraries, SQLiteCustomFunction DEX class, and APK signature."
