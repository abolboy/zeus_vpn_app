# libbox / Sing-box native

## نصب AAR
1. `android/app/libs/libbox.aar` را قرار بده
2. `tools/patch_libbox_gradle.py` در CI آن را به dependencies اضافه می‌کند
3. `LibboxGate` با reflection کلاس‌های زیر را جستجو می‌کند:
   - `io.nekohasekai.libbox.Libbox` (setup / newService / start)
   - `io.nekohasekai.libbox.BoxService` (جایگزین)

## بدون AAR
`available=false` و `start=false` → اپ از هسته embed (flutter_v2ray) fallback می‌کند.

## با AAR
اگر API نسخه AAR فرق دارد، فقط متدهای `LibboxGate.start/stop` را با امضای همان نسخه هم‌تراز کن.
