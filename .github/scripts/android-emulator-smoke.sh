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

capture_screenshot() {
  local name="$1"
  timeout 30s adb shell screencap -p "/sdcard/miora-$name.png"
  timeout 30s adb pull "/sdcard/miora-$name.png" "artifacts/emulator/$name.png"
  local screenshot_size
  screenshot_size="$(stat -c '%s' "artifacts/emulator/$name.png")"
  if (( screenshot_size < 40000 )); then
    echo "::error::Screenshot $name is only $screenshot_size bytes; the Qt UI may be blank or not rendered."
    return 1
  fi
}

capture_screenshot first-launch

# Exercise each top-level destination and keep a screenshot for visual review.
device_size="$(timeout 15s adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -n 1)"
screen_width="${device_size%x*}"
screen_height="${device_size#*x}"
nav_y="$((screen_height * 88 / 100))"

for tab in 0 1 2 3; do
  tap_x="$((screen_width * (tab * 2 + 1) / 8))"
  timeout 15s adb shell input tap "$tap_x" "$nav_y"
  sleep 2
  pid="$(timeout 15s adb shell pidof -s com.bulldogshot10.miora | tr -d '\\r')"
  if [ -z "$pid" ]; then
    echo "::error::Miora process died after navigating to tab index $tab."
    capture_state
    exit 1
  fi
  capture_screenshot "tab-$tab"
  echo "Miora tab $tab rendered (pid $pid)."
done

# Return to Home so the second launch test has a predictable foreground screen.
timeout 15s adb shell input tap "$((screen_width / 8))" "$nav_y"
sleep 1

timeout 15s adb shell am force-stop com.bulldogshot10.miora
sleep 1
launch_and_assert second

# Keep a copy of UI runtime logs before the widget smoke test clears logcat.
timeout 30s adb logcat -d -v threadtime > artifacts/emulator/ui-logcat.txt

# Catch QML binding and runtime warnings which can leave controls blank or unstable.
if grep -E 'QML .* (Binding loop detected|ReferenceError|TypeError|Unable to assign|Cannot assign)' \
  artifacts/emulator/ui-logcat.txt; then
  echo "::error::Android UI logcat contains a QML binding or runtime warning."
  exit 1
fi

# Prevent regressions in the broken custom-button label lookup.
if grep -nF 'parent.parent.text' native/ui/Main.qml; then
  echo "::error::A custom QML button still resolves its caption through the wrong parent."
  exit 1
fi

# Exercise the same action handler used by the launcher widget. The debug-only
# receiver verifies encrypted drafts, the native SQLCipher bridge, save/read
# round-trip, and protection against stale PendingIntents crossing midnight.
adb logcat -c
timeout 20s adb shell am broadcast \
  -n com.bulldogshot10.miora/.MioraWidgetSmokeTestReceiver \
  -a com.bulldogshot10.miora.CI_WIDGET_ACTION_ROUND_TRIP \
  --eia appWidgetIds 31415
sleep 5
timeout 30s adb logcat -d -s MioraWidget:D > artifacts/emulator/widget-smoke.log
if ! grep -Fq "widget_action_round_trip_ok" artifacts/emulator/widget-smoke.log; then
  echo "::error::Native Android widget round-trip smoke test did not complete successfully."
  cat artifacts/emulator/widget-smoke.log
  capture_state
  exit 1
fi

capture_state
if grep -E 'FATAL EXCEPTION|Fatal signal [0-9]+|Process: com[.]bulldogshot10[.]miora' \
  artifacts/emulator/logcat.txt; then
  echo "::error::Android logcat contains a fatal app error."
  exit 1
fi
