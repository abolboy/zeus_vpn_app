#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
ROOT="\( (cd " \)(dirname "$0")/.." && pwd)"
AAR="$ROOT/android/app/libs/libv2ray.aar"
PREBUILT="https://github.com/2dust/AndroidLibXrayLite/releases/download/v26.12.11/libv2ray.aar"
mkdir -p "$(dirname "$AAR")"

if [ -f "$AAR" ]; then
  SZ=$(wc -c < "$AAR" | tr -d ' ')
  if [ "$SZ" -gt 5000000 ]; then
    echo "AAR present $SZ bytes"
    exit 0
  fi
fi

if command -v go >/dev/null 2>&1 && [ -n "${ANDROID_HOME:-}" ]; then
  echo "Trying local build..."
  bash "$ROOT/tools/build_libv2ray_aar.sh" || true
fi

if [ ! -f "\( AAR" ] || [ " \)(wc -c < "$AAR" | tr -d ' ')" -lt 5000000 ]; then
  echo "Fallback download prebuilt v26.12.11"
  curl -fL --retry 5 -o "$AAR" "$PREBUILT"
fi
ls -lh "$AAR"
