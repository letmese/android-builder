#!/usr/bin/env bash
# Glassdoor deep-link battery — runs INSIDE the emulator-runner action (adb available).
# APK expected at $APK (env, set by workflow) — installed first.
set -uo pipefail
PKG=com.glassdoor.app
OUT=deeplink-results
mkdir -p "$OUT"

echo "== device =="
adb wait-for-device
adb shell getprop ro.build.version.sdk > "$OUT/device_sdk.txt"
adb shell getprop ro.product.model >> "$OUT/device_sdk.txt"

echo "== install =="
APK_DIR=$(dirname "$APK")
# split-APK build (from XAPK): install base + available config splits together
SPLITS=""
for s in "$APK_DIR"/config.en.apk "$APK_DIR"/config.mdpi.apk; do
  [ -s "$s" ] && SPLITS="$SPLITS $s"
done
if [ -n "$SPLITS" ]; then
  adb install-multiple -r "$APK" $SPLITS > "$OUT/install.txt" 2>&1 || { echo "INSTALL FAILED"; cat "$OUT/install.txt"; exit 1; }
else
  adb install -r "$APK" > "$OUT/install.txt" 2>&1 || { echo "INSTALL FAILED"; cat "$OUT/install.txt"; exit 1; }
fi
cat "$OUT/install.txt"
adb shell dumpsys package "$PKG" > "$OUT/dumpsys_package.txt" 2>&1
echo "== registered intent filters (installed build) =="
grep -B3 -A12 "filter" "$OUT/dumpsys_package.txt" | head -120 > "$OUT/intent_filters.txt"

echo "== logcat start =="
adb logcat -c
( adb logcat -v time > "$OUT/logcat_full.txt" 2>&1 ) &
LOGPID=$!

echo "== launch (logged out) =="
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1 || true
sleep 30
adb exec-out screencap -p > "$OUT/00_launch.png"
adb shell "dumpsys activity activities | grep -A4 'topResumedActivity\|ResumedActivity'" > "$OUT/00_top_activity.txt" 2>&1 || true

# Deep-link battery. Each: fresh logcat window, am start -W, settle, screenshot + top activity.
# Formats from the installed build's resolver table (v1 battery guessed wrong hosts —
# real filters: glassdoor://indeed/code, glassdoor://indeed/signout/completed,
# com.googleusercontent.apps.141714232794-56003casgbi5ijupte7sdgk3p40qu45u://oauth2redirect,
# https://glassdoor.onelink.me/*)
GOOGLE_SCHEME="com.googleusercontent.apps.141714232794-56003casgbi5ijupte7sdgk3p40qu45u"
LINKS=(
  "glassdoor://indeed/code?code=BCFAKE0001"
  "glassdoor://indeed/Code?code=BCFAKE0002"
  "glassdoor://indeed/code/?code=BCFAKE0003"
  "glassdoor://indeed/signout/completed"
  "${GOOGLE_SCHEME}://oauth2redirect?code=BCFAKE0004&state=bcstate0004"
  "https://glassdoor.onelink.me/BCFAKE0005"
  "indeed://code?code=BCFAKE0006"
  "glassdoor://code?code=BCFAKE0007"
)
i=1
for link in "${LINKS[@]}"; do
  i=$((i+1))
  echo "== link $i: $link =="
  adb logcat -c
  adb shell "am start -W -a android.intent.action.VIEW -d '$link'" > "$OUT/am_start_$(printf '%02d' $i).txt" 2>&1
  sleep 15
  adb exec-out screencap -p > "$OUT/link_$(printf '%02d' $i).png"
  adb shell "dumpsys activity activities | grep -A4 'topResumedActivity\|ResumedActivity'" > "$OUT/top_$(printf '%02d' $i).txt" 2>&1 || true
  # API 34+ dumpsys no longer exposes topResumedActivity; window focus is the reliable signal
  adb shell "dumpsys window windows | grep -E 'mCurrentFocus|mFocusedApp'" >> "$OUT/top_$(printf '%02d' $i).txt" 2>&1 || true
done

kill "$LOGPID" 2>/dev/null || true

echo "== logcat filter =="
grep -iE "oauth|indeed|auth|invalid_grant|AndroidRuntime|FATAL EXCEPTION|glassdoor.*(intent|code|login|signout)|Exception" \
  "$OUT/logcat_full.txt" | head -600 > "$OUT/logcat_filtered.txt"

echo "== DONE =="
ls -la "$OUT"
echo "ARTIFACTS READY"
