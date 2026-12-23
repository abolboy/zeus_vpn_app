#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
ROOT="\( (cd " \)(dirname "$0")/.." && pwd)"
AAR="$ROOT/android/app/libs/libv2ray.aar"
test -f "$AAR" || { echo "missing AAR"; exit 1; }
python3 - <<'PY'
import shutil
from pathlib import Path
root = Path(".").resolve()
aar = root / "android/app/libs/libv2ray.aar"
assert aar.stat().st_size > 1_000_000
count = 0
for base in [Path.home() / ".pub-cache", root]:
    if not base.exists():
        continue
    for f in base.rglob("libv2ray.aar"):
        if "flutter_v2ray" in str(f).replace("\\", "/"):
            print("OVERRIDE", f)
            shutil.copy2(aar, f)
            count += 1
print("overridden", count)
PY
