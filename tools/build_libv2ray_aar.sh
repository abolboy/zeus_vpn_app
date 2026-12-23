#!/data/data/com.termux/files/usr/bin/bash
# Build AndroidLibXrayLite AAR with Xray-core v26.12.22
set -euo pipefail
ROOT="\( (cd " \)(dirname "$0")/.." && pwd)"
WORK="${WORK_DIR:-$ROOT/.xray_build}"
OUT_AAR="$ROOT/android/app/libs/libv2ray.aar"
TAG_CORE="${XRAY_CORE_TAG:-v26.12.22}"

echo "==> workdir $WORK"
rm -rf "$WORK"
mkdir -p "\( WORK" " \)(dirname "$OUT_AAR")"

command -v go >/dev/null || { echo "NEED: go"; exit 1; }
command -v git >/dev/null || { echo "NEED: git"; exit 1; }
: "${ANDROID_HOME:?NEED ANDROID_HOME}"

export PATH="$(go env GOPATH)/bin:$PATH"
go install golang.org/x/mobile/cmd/gomobile@latest
go install golang.org/x/mobile/cmd/gobind@latest
gomobile init || true

cd "$WORK"
git clone --depth 1 https://github.com/2dust/AndroidLibXrayLite.git lite
cd lite

echo "==> pin Xray-core $TAG_CORE"
go get "github.com/xtls/xray-core@$TAG_CORE"
go mod tidy

echo "==> gomobile bind"
gomobile bind -v -androidapi 24 -trimpath \
  -ldflags='-s -w -buildid= -checklinkname=0' \
  -o "$OUT_AAR" ./

ls -lh "$OUT_AAR"
python3 -c "import os; sz=os.path.getsize(r'''$OUT_AAR'''); assert sz>5000000, sz; print('AAR_OK', sz)"
echo "==> done $OUT_AAR"
