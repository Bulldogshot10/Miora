#!/usr/bin/env bash
set -euo pipefail

mkdir -p artifacts/emulator

capture_state() {
  timeout 45s adb logcat -d -v threadtime > artifacts/emulator/logcat.txt || true
  timeout 30s adb shell dumpsys activity activities > artifacts/emulator/activities.txt || true
  timeout 30s adb shell dumpsys meminfo com.bulldogshot10.miora > artifacts/emulator/meminfo.txt || true
}
trap capture_state EXIT

timeout 120s adb wait-for-device
boot_state="$(timeout 15s adb shell getprop sys.boot_completed | tr -d '\r')"
if [ "$boot_state" != "1" ]; then
  echo "::error::Android emulator did not report a completed boot."
  capture_state
  exit 1
fi

adb logcat -c
timeout 120s adb install -r "${MIORA_EMULATOR_APK:?MIORA_EMULATOR_APK is not set}"

launch_and_assert() {
  local label="$1"
  timeout 45s adb shell monkey -p com.bulldogshot10.miora -c android.intent.category.LAUNCHER 1 \
    2>&1 | tee "artifacts/emulator/launch-$label.txt"
  sleep 8
  local pid
  pid="$(timeout 15s adb shell pidof -s com.bulldogshot10.miora | tr -d '\r')"
  if [ -z "$pid" ]; then
    echo "::error::Miora process died after $label launch."
    capture_state
    return 1
  fi
  echo "Miora is alive after $label launch (pid $pid)."
}

launch_and_assert first
timeout 30s adb shell screencap -p /sdcard/miora-emulator.png
timeout 30s adb pull /sdcard/miora-emulator.png artifacts/emulator/first-launch.png

timeout 15s adb shell am force-stop com.bulldogshot10.miora
sleep 1
launch_and_assert second

capture_state
if grep -E 'FATAL EXCEPTION|Fatal signal [0-9]+|Process: com[.]bulldogshot10[.]miora' \
  artifacts/emulator/logcat.txt; then
  echo "::error::Android logcat contains a fatal app error."
  exit 1
fi
