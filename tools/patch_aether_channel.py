#!/usr/bin/env python3
from pathlib import Path
import re

MARK = "zeus.vpn/aether"

BLOCK = (
"        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, \"zeus.vpn/aether\").setMethodCallHandler { call, result ->\n"
"            when (call.method) {\n"
"                \"available\" -> result.success(AetherGate.isAvailable(this@MainActivity))\n"
"                \"ensure\" -> result.success(AetherGate.ensure(this@MainActivity))\n"
"                \"running\" -> result.success(AetherGate.isRunning())\n"
"                \"start\" -> {\n"
"                    val mode = call.argument<String>(\"mode\") ?: \"masque\"\n"
"                    val bind = call.argument<String>(\"bind\") ?: \"127.0.0.1:1819\"\n"
"                    try {\n"
"                        result.success(AetherGate.start(this@MainActivity, mode, bind))\n"
"                    } catch (e: Exception) {\n"
"                        result.error(\"aether\", e.message, null)\n"
"                    }\n"
"                }\n"
"                \"stop\" -> {\n"
"                    try { AetherGate.stop() } catch (_: Exception) {}\n"
"                    result.success(null)\n"
"                }\n"
"                else -> result.notImplemented()\n"
"            }\n"
"        }\n"
)

GATE = (
"object AetherGate {\n"
"    @Volatile private var process: Process? = null\n"
"    @Volatile private var running = false\n"
"\n"
"    fun isAvailable(ctx: android.content.Context): Boolean {\n"
"        return binaryFile(ctx)?.canExecute() == true || nativeLib(ctx) != null\n"
"    }\n"
"\n"
"    fun isRunning(): Boolean {\n"
"        val p = process\n"
"        return running && p != null && p.isAlive\n"
"    }\n"
"\n"
"    private fun nativeLib(ctx: android.content.Context): java.io.File? {\n"
"        val dir = java.io.File(ctx.applicationInfo.nativeLibraryDir)\n"
"        val f = java.io.File(dir, \"libaether.so\")\n"
"        return if (f.exists()) f else null\n"
"    }\n"
"\n"
"    private fun binaryFile(ctx: android.content.Context): java.io.File? {\n"
"        val f = java.io.File(ctx.filesDir, \"aether/libaether.so\")\n"
"        return if (f.exists()) f else null\n"
"    }\n"
"\n"
"    fun ensure(ctx: android.content.Context): Boolean {\n"
"        try {\n"
"            val destDir = java.io.File(ctx.filesDir, \"aether\")\n"
"            if (!destDir.exists()) destDir.mkdirs()\n"
"            val dest = java.io.File(destDir, \"libaether.so\")\n"
"            val src = nativeLib(ctx) ?: return dest.exists() && dest.canExecute()\n"
"            if (!dest.exists() || dest.length() != src.length()) {\n"
"                src.inputStream().use { input ->\n"
"                    dest.outputStream().use { output -> input.copyTo(output) }\n"
"                }\n"
"            }\n"
"            dest.setExecutable(true, false)\n"
"            dest.setReadable(true, false)\n"
"            return dest.canExecute()\n"
"        } catch (_: Throwable) {\n"
"            return false\n"
"        }\n"
"    }\n"
"\n"
"    fun start(ctx: android.content.Context, mode: String, bind: String): Boolean {\n"
"        stop()\n"
"        if (!ensure(ctx)) return false\n"
"        val bin = binaryFile(ctx) ?: return false\n"
"        val work = java.io.File(ctx.filesDir, \"aether/work\")\n"
"        if (!work.exists()) work.mkdirs()\n"
"        val args = mutableListOf(bin.absolutePath)\n"
"        when (mode) {\n"
"            \"wg\", \"wireguard\" -> args.add(\"--wg\")\n"
"            \"gool\" -> args.add(\"--gool\")\n"
"            \"gool-classic\" -> args.add(\"--gool-classic\")\n"
"            \"mim\" -> args.add(\"--mim\")\n"
"            else -> args.add(\"--masque\")\n"
"        }\n"
"        args.addAll(listOf(\"--bind\", bind, \"--scan\", \"balanced\"))\n"
"        return try {\n"
"            val pb = ProcessBuilder(args).directory(work).redirectErrorStream(true)\n"
"            val p = pb.start()\n"
"            process = p\n"
"            running = true\n"
"            Thread {\n"
"                try { p.inputStream.bufferedReader().use { r -> while (r.readLine() != null) { } } } catch (_: Throwable) {}\n"
"            }.also { it.isDaemon = true; it.start() }\n"
"            Thread.sleep(400)\n"
"            val alive = p.isAlive\n"
"            if (!alive) { running = false; process = null }\n"
"            alive\n"
"        } catch (_: Throwable) {\n"
"            running = false\n"
"            process = null\n"
"            false\n"
"        }\n"
"    }\n"
"\n"
"    fun stop() {\n"
"        try {\n"
"            process?.destroy()\n"
"            process?.waitFor(2, java.util.concurrent.TimeUnit.SECONDS)\n"
"            process?.destroyForcibly()\n"
"        } catch (_: Throwable) {}\n"
"        process = null\n"
"        running = false\n"
"    }\n"
"}\n"
)

def main():
    roots = [Path("android/app/src/main/kotlin"), Path("android/app/src/main/java")]
    any_file = False
    for root in roots:
        if not root.is_dir():
            continue
        for path in root.rglob("MainActivity.kt"):
            any_file = True
            text = path.read_text(encoding="utf-8")
            text = re.sub(
                r"\n\s*MethodChannel\(flutterEngine\.dartExecutor\.binaryMessenger, \"zeus\.vpn/aether\"\)[\s\S]*?(\n\s*MethodChannel|\n\s*private fun |\n\})",
                r"\1",
                text, count=1,
            )
            text = re.sub(r"\nobject AetherGate \{[\s\S]*?\n\}\n", "\n", text, count=1)
            if MARK not in text:
                key = "super.configureFlutterEngine(flutterEngine)"
                if key in text:
                    text = text.replace(key, key + "\n" + BLOCK, 1)
                else:
                    anchor = "private fun updateStatsNotification"
                    if anchor in text:
                        text = text.replace(anchor, BLOCK + "\n    " + anchor, 1)
            if "object AetherGate" not in text:
                idx = text.rfind("}")
                if idx > 0:
                    text = text[:idx] + "\n" + GATE + "\n" + text[idx:]
            path.write_text(text, encoding="utf-8")
            print("aether channel written", path)
    if not any_file:
        print("MainActivity.kt not present yet (CI will create)")

if __name__ == "__main__":
    main()
