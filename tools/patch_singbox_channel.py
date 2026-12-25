#!/usr/bin/env python3
"""MainActivity: کانال zeus.vpn/singbox + LibboxGate با reflection."""
from pathlib import Path
import re

MARK = "zeus.vpn/singbox"

BLOCK = r'''
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zeus.vpn/singbox")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "available" -> result.success(LibboxGate.isAvailable())
                    "start" -> {
                        val config = call.argument<String>("config") ?: ""
                        val remark = call.argument<String>("remark") ?: "ZEUS"
                        try {
                            result.success(LibboxGate.start(this@MainActivity, config, remark))
                        } catch (e: Exception) {
                            result.error("sbox", e.message, null)
                        }
                    }
                    "stop" -> {
                        try { LibboxGate.stop() } catch (_: Exception) {}
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
'''

GATE = r'''
/**
 * دروازه libbox با reflection:
 * - بدون AAR → isAvailable=false و start=false (fallback به هسته embed)
 * - با AAR → setup + newService/start را صدا می‌زند
 */
object LibboxGate {
    @Volatile private var service: Any? = null
    @Volatile private var started = false

    fun isAvailable(): Boolean {
        return try {
            Class.forName("io.nekohasekai.libbox.Libbox")
            true
        } catch (_: Throwable) {
            try {
                Class.forName("io.nekohasekai.libbox.BoxService")
                true
            } catch (_: Throwable) {
                false
            }
        }
    }

    fun start(ctx: android.content.Context, config: String, remark: String): Boolean {
        if (!isAvailable()) return false
        if (config.isBlank()) return false
        stop()
        return try {
            val base = java.io.File(ctx.filesDir, "singbox")
            if (!base.exists()) base.mkdirs()
            val work = java.io.File(base, "work")
            val tmp = java.io.File(base, "tmp")
            if (!work.exists()) work.mkdirs()
            if (!tmp.exists()) tmp.mkdirs()
            val cfgFile = java.io.File(base, "config.json")
            cfgFile.writeText(config)

            val libboxCls = try {
                Class.forName("io.nekohasekai.libbox.Libbox")
            } catch (_: Throwable) {
                null
            }

            if (libboxCls != null) {
                // Libbox.setup(basePath, workingPath, tempPath, fixAndroidStack)
                try {
                    val setup = libboxCls.methods.firstOrNull { it.name == "setup" && it.parameterTypes.size >= 3 }
                    setup?.invoke(
                        null,
                        base.absolutePath,
                        work.absolutePath,
                        tmp.absolutePath,
                        false
                    )
                } catch (_: Throwable) {}

                // Libbox.newService(config content or path)
                val newService = libboxCls.methods.firstOrNull { it.name == "newService" }
                val svc = when {
                    newService == null -> null
                    newService.parameterTypes.size >= 1 &&
                        newService.parameterTypes[0] == String::class.java ->
                        try {
                            newService.invoke(null, config)
                        } catch (_: Throwable) {
                            try {
                                newService.invoke(null, cfgFile.absolutePath)
                            } catch (_: Throwable) {
                                null
                            }
                        }
                    else -> try {
                        newService.invoke(null)
                    } catch (_: Throwable) {
                        null
                    }
                }
                if (svc != null) {
                    val startM = svc.javaClass.methods.firstOrNull {
                        it.name == "start" && it.parameterTypes.isEmpty()
                    }
                    startM?.invoke(svc)
                    service = svc
                    started = true
                    return true
                }
            }

            // مسیر جایگزین: BoxService
            try {
                val boxCls = Class.forName("io.nekohasekai.libbox.BoxService")
                val startM = boxCls.methods.firstOrNull { it.name == "start" }
                if (startM != null) {
                    if (java.lang.reflect.Modifier.isStatic(startM.modifiers)) {
                        startM.invoke(null, config)
                    } else {
                        val inst = boxCls.getDeclaredConstructor().newInstance()
                        startM.invoke(inst, config)
                        service = inst
                    }
                    started = true
                    return true
                }
            } catch (_: Throwable) {}

            false
        } catch (_: Throwable) {
            false
        }
    }

    fun stop() {
        try {
            val svc = service
            if (svc != null) {
                val closeM = svc.javaClass.methods.firstOrNull {
                    it.name == "close" || it.name == "stop" || it.name == "shutdown"
                }
                closeM?.invoke(svc)
            }
        } catch (_: Throwable) {
        } finally {
            service = null
            started = false
        }
        try {
            val libboxCls = Class.forName("io.nekohasekai.libbox.Libbox")
            val shutdown = libboxCls.methods.firstOrNull {
                it.name == "shutdown" || it.name == "stop" || it.name == "close"
            }
            if (shutdown != null && java.lang.reflect.Modifier.isStatic(shutdown.modifiers)) {
                shutdown.invoke(null)
            }
        } catch (_: Throwable) {}
    }
}
'''

def main():
    roots = [Path("android/app/src/main/kotlin"), Path("android/app/src/main/java")]
    any_file = False
    for root in roots:
        if not root.is_dir():
            continue
        for path in root.rglob("MainActivity.kt"):
            any_file = True
            text = path.read_text(encoding="utf-8")

            # حذف LibboxGate قبلی
            text2 = re.sub(
                r"\n/\*\*[\s\S]*?\*/\s*object LibboxGate \{[\s\S]*?\n\}\n",
                "\n",
                text,
                count=1,
            )
            if text2 == text:
                text2 = re.sub(
                    r"\nobject LibboxGate \{[\s\S]*?\n\}\n",
                    "\n",
                    text,
                    count=1,
                )
            text = text2

            # حذف کانال قدیمی singbox (برای جایگزینی)
            if MARK in text:
                text = re.sub(
                    r"\n\s*MethodChannel\(flutterEngine\.dartExecutor\.binaryMessenger, \"zeus\.vpn/singbox\"\)[\s\S]*?(\n\s*private fun |\n\})",
                    r"\1",
                    text,
                    count=1,
                )

            # inject channel
            anchor = "private fun updateStatsNotification"
            if anchor in text and MARK not in text:
                text = text.replace(anchor, BLOCK + "\n    " + anchor, 1)
            elif MARK not in text:
                key = "super.configureFlutterEngine(flutterEngine)"
                if key in text:
                    text = text.replace(key, key + "\n" + BLOCK, 1)

            # inject gate before last closing brace of file
            if "object LibboxGate" not in text:
                idx = text.rfind("}")
                if idx > 0:
                    text = text[:idx] + "\n" + GATE + "\n" + text[idx:]

            path.write_text(text, encoding="utf-8")
            print("libbox gate written", path)

    if not any_file:
        print("MainActivity.kt not present yet (CI will create)")

if __name__ == "__main__":
    main()
