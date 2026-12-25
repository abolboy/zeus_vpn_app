#!/usr/bin/env python3
"""MainActivity: کانال zeus.vpn/singbox — آماده برای libbox.aar"""
from pathlib import Path

MARK = "zeus.vpn/singbox"
# بلاک کامل؛ available=true فقط وقتی کلاس LibboxGate لود شود
BLOCK = r'''
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zeus.vpn/singbox")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "available" -> result.success(LibboxGate.isAvailable())
                    "start" -> {
                        val config = call.argument<String>("config") ?: ""
                        val remark = call.argument<String>("remark") ?: "ZEUS"
                        result.success(LibboxGate.start(config, remark))
                    }
                    "stop" -> {
                        LibboxGate.stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
'''

GATE = r'''
/** دروازه libbox — تا وقتی AAR نباشد همیشه false */
object LibboxGate {
    fun isAvailable(): Boolean {
        return try {
            Class.forName("io.nekohasekai.libbox.Libbox")
            true
        } catch (_: Throwable) {
            false
        }
    }
    fun start(config: String, remark: String): Boolean {
        if (!isAvailable()) return false
        // TODO: BoxService.start(config) وقتی AAR اضافه شد
        return false
    }
    fun stop() {
        if (!isAvailable()) return
        // TODO: BoxService.stop()
    }
}
'''

def main():
    roots = [Path("android/app/src/main/kotlin"), Path("android/app/src/main/java")]
    found = False
    for root in roots:
        if not root.is_dir():
            continue
        for path in root.rglob("MainActivity.kt"):
            found = True
            text = path.read_text(encoding="utf-8")
            # همیشه بلاک را تازه بنویس اگر mark قدیمی با success(false) خام است
            if "LibboxGate" in text and MARK in text:
                print("libbox gate exists", path)
                continue
            # حذف کانال قدیمی singbox اگر هست
            if MARK in text and "LibboxGate" not in text:
                # ساده: فایل را از روی قالب stats+gate بازنویسی نکن — inject gate
                pass
            if "object LibboxGate" not in text:
                # قبل از آخرین }
                idx = text.rfind("}")
                if idx > 0:
                    text = text[:idx] + "\n" + GATE + "\n" + text[idx:]
            if MARK not in text:
                anchor = "private fun updateStatsNotification"
                if anchor in text:
                    text = text.replace(anchor, BLOCK + "\n    " + anchor, 1)
                else:
                    key = "super.configureFlutterEngine(flutterEngine)"
                    if key in text:
                        text = text.replace(key, key + "\n" + BLOCK, 1)
            path.write_text(text, encoding="utf-8")
            print("updated", path)
    if not found:
        print("MainActivity.kt not present yet (CI creates it)")

if __name__ == "__main__":
    main()
