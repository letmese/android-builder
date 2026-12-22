#!/usr/bin/env bash
# Fetch the Glassdoor APK at runtime (nothing committed to the repo).
# Output: $OUT_DIR/com.glassdoor.app.apk
set -uo pipefail
OUT_DIR="${1:-.}"
PKG=com.glassdoor.app
DEST="$OUT_DIR/${PKG}.apk"
mkdir -p "$OUT_DIR"

# 0) private POC store (env-provided; first choice — apkpure CF-blocks US runners)
if [ -n "${POC_APK_URL:-}" ] && [ -n "${POC_APK_TOKEN:-}" ]; then
  echo "trying: private POC store"
  curl -sL --max-time 300 -H "Authorization: token ${POC_APK_TOKEN}" -o "$DEST.part" "$POC_APK_URL" || true
  sz=$(stat -c%s "$DEST.part" 2>/dev/null || echo 0)
  if [ "$sz" -lt 20000000 ]; then
    echo "  too small: ${sz} bytes"
    rm -f "$DEST.part"
  elif unzip -l "$DEST.part" 2>/dev/null | grep -q "AndroidManifest.xml"; then
    mv "$DEST.part" "$DEST"
    echo "OK: $DEST ($sz bytes)"
    # pull the config splits (XAPK build — base alone fails INSTALL_FAILED_MISSING_SPLIT)
    base_url="${POC_APK_URL%/*}"
    for split in config.en.apk config.mdpi.apk config.arm64_v8a.apk; do
      curl -sL --max-time 120 -H "Authorization: token ${POC_APK_TOKEN}" -o "$OUT_DIR/$split" "$base_url/$split" || true
      [ -s "$OUT_DIR/$split" ] && echo "OK split: $split ($(stat -c%s "$OUT_DIR/$split") bytes)" || rm -f "$OUT_DIR/$split"
    done
    exit 0
  else
    echo "  not a valid APK (no AndroidManifest.xml)"
    rm -f "$DEST.part"
  fi
fi

try_url() {
  local url="$1"
  echo "trying: $url"
  curl -sL --max-time 300 -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36" \
    -o "$DEST.part" "$url" || return 1
  local sz
  sz=$(stat -c%s "$DEST.part" 2>/dev/null || echo 0)
  if [ "$sz" -lt 20000000 ]; then echo "  too small: ${sz} bytes"; rm -f "$DEST.part"; return 1; fi
  # zip/APK sanity: AndroidManifest.xml must be listed
  if ! unzip -l "$DEST.part" 2>/dev/null | grep -q "AndroidManifest.xml"; then
    echo "  not a valid APK (no AndroidManifest.xml)"; rm -f "$DEST.part"; return 1
  fi
  mv "$DEST.part" "$DEST"
  echo "OK: $DEST ($sz bytes)"
  return 0
}

# 1) apkpure direct binary endpoint (known-good pattern from the 2026-12-21 local pull)
try_url "https://d.apkpure.com/b/APK/${PKG}?version=13.17.0" && exit 0
# 2) apkpure current latest
try_url "https://d.apkpure.com/b/APK/${PKG}" && exit 0
# 3) apkcombo mirror (scrape direct link from the page first)
PAGE=$(curl -sL --max-time 120 -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36" \
  "https://apkcombo.com/glassdoor/com.glassdoor.app/android/" || true)
LINK=$(printf '%s' "$PAGE" | grep -oE 'https://d\.apkcombo\.net/download/APK/[^"'"'"' ]+' | head -1 || true)
if [ -n "$LINK" ]; then
  try_url "$LINK" && exit 0
fi

echo "FAILED: all APK sources failed (apkpure/apkcombo likely CF-blocked this runner)."
echo "Fallback: commit the APK to security-tests/glassdoor-deeplink/apk/${PKG}.apk (PRIVATE repo only) and adjust the workflow."
exit 1
