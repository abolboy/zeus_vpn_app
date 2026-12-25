# Sing-box / libbox

1. فایل `libbox.aar` را بگذار در:
   `android/app/libs/libbox.aar`
2. CI با `tools/patch_libbox_gradle.py` آن را به dependencies اضافه می‌کند.
3. `LibboxGate` در MainActivity با reflection وجود کلاس
   `io.nekohasekai.libbox.Libbox` را چک می‌کند.
4. وقتی AAR بود، در `LibboxGate.start` سرویس واقعی را وصل کن.

بدون AAR: موتور SBOX از هسته embed (fallback) استفاده می‌کند.
