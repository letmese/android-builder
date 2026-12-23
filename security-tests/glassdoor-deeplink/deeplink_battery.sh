#!/usr/bin/env bash
# Glassdoor deep-link battery — runs INSIDE the emulator-runner action (adb available).
# APK expected at $APK (env, set by workflow) — installed first.
#
# Round 28 (adversarial expansion after round-27.1 findings):
#  - param variants on the code route (no query / state / duplicate / error / oversized)
#  - arbitrary + encoded + extra-segment paths (dispatcher fallback branch)
#  - case-host probe (resolver is case-insensitive, app check may not be)
#  - oauth2redirect variants (no query / error param / unknown path)
#  - localized-domain app link (de.glassdoor.ch /recruiter/messages/ prefix)
#  - COLD-START phase (force-stop between probes: exercises MainActivity.onCreate,
#    which round-27 never hit — everything there was onNewIntent)
#  - fixed top-activity capture (API 34: `dumpsys window windows` is invalid)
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

top_act() {
  # API 34-compatible: `dumpsys window windows` no longer exists
  {
    adb shell "dumpsys window 2>/dev/null | grep -E 'mCurrentFocus|mFocusedApp'" 2>/dev/null
    adb shell "dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity|ResumedActivity|topActivity='" 2>/dev/null
    adb shell "dumpsys activity top 2>/dev/null | grep -E '^  ACTIVITY|mResumed=true'" 2>/dev/null
  } > "$1" 2>&1 || true
}

probe() {
  i=$1; link=$2
  echo "== link $i: $link =="
  date -u +%Y-%m-%dT%H:%M:%SZ > "$OUT/probe_time_$(printf '%02d' $i).txt"
  adb logcat -c
  adb shell "am start -W -a android.intent.action.VIEW -d '$link'" > "$OUT/am_start_$(printf '%02d' $i).txt" 2>&1
  sleep 15
  adb exec-out screencap -p > "$OUT/link_$(printf '%02d' $i).png"
  top_act "$OUT/top_$(printf '%02d' $i).txt"
  adb shell "pidof $PKG" > "$OUT/pid_$(printf '%02d' $i).txt" 2>&1 || echo "DEAD" > "$OUT/pid_$(printf '%02d' $i).txt"
}

echo "== launch (logged out) =="
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1 || true
sleep 30
adb exec-out screencap -p > "$OUT/00_launch.png"
top_act "$OUT/00_top_activity.txt"

GOOGLE_SCHEME="com.googleusercontent.apps.141714232794-56003casgbi5ijupte7sdgk3p40qu45u"
LONGCODE=$(printf 'A%.0s' {1..500})

i=1
# ---- warm phase (app running: onNewIntent path) ----
for link in \
  "glassdoor://indeed/code?code=BCFAKE0001" \
  "glassdoor://indeed/code" \
  "glassdoor://indeed/code?code=BCFAKE0001&state=bcst_forged01" \
  "glassdoor://indeed/code?state=bcst_onlystate" \
  "glassdoor://indeed/code?code=BCFAKE0001&code=SECONDFAKE02" \
  "glassdoor://indeed/code?code=BCFAKE0001&error=access_denied&error_description=denied%20by%20idp" \
  "glassdoor://indeed/" \
  "glassdoor://indeed/other" \
  "glassdoor://indeed/%63ode?code=BCFAKE0001" \
  "glassdoor://indeed/code/inject?code=BCFAKE0001" \
  "glassdoor://indeed/signout/completed?code=BCFAKE0001&session=fakesess01" \
  "${GOOGLE_SCHEME}://oauth2redirect" \
  "${GOOGLE_SCHEME}://oauth2redirect?error=access_denied&state=bcstate0004" \
  "${GOOGLE_SCHEME}://otherpath?code=BCFAKE0001" \
  "glassdoor://INDEED/code?code=BCFAKE0001" \
  "glassdoor://indeed/code?code=${LONGCODE}" \
  "https://de.glassdoor.ch/recruiter/messages/fakeid" \
  ; do
  i=$((i+1))
  probe "$i" "$link"
done

# ---- cold-start phase (MainActivity.onCreate path) ----
echo "== cold-start phase =="
adb shell am force-stop "$PKG"
sleep 5
i=17
for link in \
  "glassdoor://indeed/code?code=BCFAKE0018&state=coldstate018" \
  "glassdoor://indeed/signout/completed" \
  "${GOOGLE_SCHEME}://oauth2redirect?code=BCFAKE0020&state=coldstate020" \
  ; do
  i=$((i+1))
  probe "$i" "$link"
  adb shell am force-stop "$PKG"
  sleep 5
done

kill "$LOGPID" 2>/dev/null || true

echo "== logcat filter =="
grep -iE "oauth|indeed|auth|invalid|glassdoor.*(intent|code|login|signout)|Exception|AndroidRuntime|FATAL|has died" \
  "$OUT/logcat_full.txt" | head -1000 > "$OUT/logcat_filtered.txt"

echo "== DONE =="
ls -la "$OUT"
echo "ARTIFACTS READY"
