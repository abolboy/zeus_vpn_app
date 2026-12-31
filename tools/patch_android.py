#!/usr/bin/env python3
"""Patch the freshly generated `flutter create` android/ folder for the ZEUS VPN app:

1. AndroidManifest.xml -> add the permissions the VPN service needs
   (INTERNET / POST_NOTIFICATIONS / FOREGROUND_SERVICE[_SPECIAL_USE]),
   enable cleartext traffic and native-lib extraction.
2. app build.gradle(.kts) -> packaging { jniLibs.useLegacyPackaging = true }
   so the bundled Xray .so libraries are never stripped/compressed.
3. gradle.properties -> drop the obsolete enableUncompressedNativeLibs flag.
4. tools/icons/** -> copied over android/app/src/main/res (ZEUS launcher icon, adaptive + legacy).
5. Android Lint tasks (lintVital*, lintAnalyze*) are disabled: lint crashes on JDK 17 with
   NoSuchMethodError List.removeLast() while analysing plugin sources and is not needed to build the APK.

The script is idempotent: running it twice changes nothing the second time.
"""
import os
import re
import shutil
import sys

MANIFEST = os.path.join("android", "app", "src", "main", "AndroidManifest.xml")
GRADLE_KTS = os.path.join("android", "app", "build.gradle.kts")
GRADLE_GROOVY = os.path.join("android", "app", "build.gradle")
PROPS = os.path.join("android", "gradle.properties")
ICONS_SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "icons")
RES_DIR = os.path.join("android", "app", "src", "main", "res")
PERMS = [
    "android.permission.INTERNET",
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_SPECIAL_USE",
    "android.permission.QUERY_ALL_PACKAGES",
    "android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS",
]


def patch_manifest() -> None:
    if not os.path.exists(MANIFEST):
        sys.exit("ERROR: manifest not found: " + MANIFEST)
    with open(MANIFEST, encoding="utf-8") as f:
        text = f.read()
    original = text

    missing = [p for p in PERMS if p not in text]
    if missing and "<application" in text:
        insert = "".join(f'    <uses-permission android:name="{p}" />\n' for p in missing)
        text = text.replace("<application", insert + "    <application", 1)
    if "android:extractNativeLibs" not in text and "<application" in text:
        text = text.replace("<application", '<application android:extractNativeLibs="true"', 1)
    if "android:usesCleartextTraffic" not in text and "<application" in text:
        text = text.replace("<application", '<application android:usesCleartextTraffic="true"', 1)


    # Package visibility (Android 11+): allow listing installed apps for split-tunnel UI
    if "<queries>" not in text:
        q = """
    <queries>
        <intent>
            <action android:name="android.intent.action.MAIN" />
            <category android:name="android.intent.category.LAUNCHER" />
        </intent>
    </queries>
"""
        if "</manifest>" in text:
            text = text.replace("</manifest>", q + "</manifest>", 1)

    text = re.sub(r'android:label="[^"]*"', 'android:label="ZEUS VPN"', text, count=1)

    if text != original:
        with open(MANIFEST, "w", encoding="utf-8") as f:
            f.write(text)
    print("manifest patched" if text != original else "manifest already ok")


def patch_gradle() -> None:
    path = GRADLE_KTS if os.path.exists(GRADLE_KTS) else GRADLE_GROOVY
    if not os.path.exists(path):
        sys.exit("ERROR: gradle file not found")
    with open(path, encoding="utf-8") as f:
        text = f.read()

    block = (
        "    packaging {\n"
        "        jniLibs {\n"
        "            useLegacyPackaging = true\n"
        "        }\n"
        "    }\n"
    )
    if "useLegacyPackaging" in text:
        print("gradle already ok")
    elif "android {" in text:
        text = text.replace("android {", "android {\n" + block, 1)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        print("gradle patched: " + path)
    else:
        with open(path, "w", encoding="utf-8") as f:
            f.write(text + "\nandroid {\n" + block + "}\n")
        print("gradle patched (appended): " + path)


def patch_props() -> None:
    if not os.path.exists(PROPS):
        print("props ok (missing)")
        return
    with open(PROPS, encoding="utf-8") as f:
        lines = f.readlines()
    kept = [l for l in lines if "enableUncompressedNativeLibs" not in l]
    if lines and len(kept) != len(lines):
        with open(PROPS, "w", encoding="utf-8") as f:
            f.write("".join(kept))
        print("props cleaned")
    else:
        print("props ok")


LINT_MARK = "ZEUS: lint-vital-off"


def patch_lint() -> None:
    """Disable Android Lint tasks in every module (the CI JDK makes lint crash on url_launcher)."""
    kts = os.path.join("android", "build.gradle.kts")
    groovy = os.path.join("android", "build.gradle")
    if os.path.isfile(kts):
        path = kts
        block = (
            "\n// " + LINT_MARK + "\n"
            "subprojects {\n"
            "    tasks.configureEach {\n"
            "        if (name.startsWith(\"lintVital\") || name.startsWith(\"lintAnalyze\") || name == \"lint\") {\n"
            "            enabled = false\n"
            "        }\n"
            "    }\n"
            "}\n"
        )
    elif os.path.isfile(groovy):
        path = groovy
        block = (
            "\n// " + LINT_MARK + "\n"
            "subprojects {\n"
            "    tasks.configureEach { t ->\n"
            "        if (t.name.startsWith('lintVital') || t.name.startsWith('lintAnalyze') || t.name == 'lint') {\n"
            "            t.enabled = false\n"
            "        }\n"
            "    }\n"
            "}\n"
        )
    else:
        print("lint: no root gradle file found, skipped")
        return
    with open(path, encoding="utf-8") as f:
        text = f.read()
    if LINT_MARK in text:
        print("lint: already disabled")
        return
    with open(path, "a", encoding="utf-8") as f:
        f.write(block)
    print("lint tasks disabled in " + path)


def patch_icons() -> None:
    """Copy the ZEUS launcher icon resources over the default Flutter ones."""
    if not os.path.isdir(ICONS_SRC):
        print("icons: no tools/icons folder, skipped")
        return
    if not os.path.isdir(RES_DIR):
        sys.exit("ERROR: res folder not found: " + RES_DIR)
    count = 0
    for root, _dirs, files in os.walk(ICONS_SRC):
        rel = os.path.relpath(root, ICONS_SRC)
        dst_dir = RES_DIR if rel == "." else os.path.join(RES_DIR, rel)
        os.makedirs(dst_dir, exist_ok=True)
        for name in files:
            shutil.copy2(os.path.join(root, name), os.path.join(dst_dir, name))
            count += 1
    print(f"icons copied: {count} files")




MAIN_ACTIVITY_MARK = "ZEUS: aether-channel-v3"



MAIN_ACTIVITY_CONTENT = r"""package {pkg}

// ZEUS: aether-channel-v3
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import androidx.core.app.NotificationCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "zeus.vpn/stats_notification"
    private val notifId = 77001
    private val channelId = "A_FLUTTER_V2RAY_SERVICE_CH_ID"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        val title = call.argument<String>("title") ?: "ZEUS VPN"
                        val body = call.argument<String>("body") ?: ""
                        updateStatsNotification(title, body)
                        result.success(null)
                    }
                    "clear" -> {
                        (getSystemService(NOTIFICATION_SERVICE) as NotificationManager).cancel(notifId)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zeus.vpn/sbox")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val config = call.argument<String>("config") ?: ""
                        Thread {
                            val r = SingboxGate.start(applicationContext, config)
                            runOnUiThread { result.success(r) }
                        }.start()
                    }
                    "startPing" -> {
                        val config = call.argument<String>("config") ?: ""
                        Thread {
                            val r = SingboxGate.startPing(applicationContext, config)
                            runOnUiThread { result.success(r) }
                        }.start()
                    }
                    "stopPing" -> {
                        SingboxGate.stopPing(applicationContext)
                        result.success(null)
                    }
                    "stop" -> {
                        SingboxGate.stop(applicationContext)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zeus.vpn/power")
            .setMethodCallHandler { call, result ->
                val pm = getSystemService(android.content.Context.POWER_SERVICE) as android.os.PowerManager
                val ignoring = Build.VERSION.SDK_INT < 23 || pm.isIgnoringBatteryOptimizations(packageName)
                when (call.method) {
                    "isIgnoring" -> result.success(ignoring)
                    "request" -> {
                        try {
                            if (!ignoring) {
                                startActivity(
                                    android.content.Intent(
                                        android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                                        android.net.Uri.parse("package:$packageName")
                                    )
                                )
                            }
                            result.success(true)
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zeus.vpn/aether")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "available" -> result.success(AetherGate.isAvailable(this))
                    "ensure" -> result.success(AetherGate.ensure(this))
                    "running" -> result.success(AetherGate.isRunning())
                    "filesDir" -> result.success(filesDir.absolutePath)
                    "chmod755" -> {
                        val path = call.argument<String>("path")
                        if (path != null) {
                            try {
                                val f = File(path)
                                f.setReadable(true, false)
                                f.setExecutable(true, false)
                                Runtime.getRuntime().exec(arrayOf("chmod", "755", path)).waitFor()
                            } catch (_: Throwable) {}
                        }
                        result.success(null)
                    }
                    "start" -> {
                        val mode = call.argument<String>("mode") ?: "masque"
                        val bind = call.argument<String>("bind") ?: "127.0.0.1:1819"
                        try {
                            result.success(AetherGate.start(this, mode, bind, call.argument<Int>("attempt") ?: 0, call.argument<List<String>>("args")))
                        } catch (e: Exception) {
                            result.error("aether", e.message, null)
                        }
                    }
                    "lastError" -> result.success(AetherGate.report())
                    "stop" -> {
                        try { AetherGate.stop() } catch (_: Exception) {}
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun updateStatsNotification(title: String, body: String) {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        // فقط یک اعلان: متن روی همان اعلان سرویس VPN نوشته می‌شود تا دکمهٔ «قطع اتصال» بماند
        if (Build.VERSION.SDK_INT >= 24) {
            val others = nm.activeNotifications.filter { it.id != notifId }
            val host = others.firstOrNull { it.notification.actions?.isNotEmpty() == true }
                ?: others.firstOrNull {
                    (it.notification.flags and android.app.Notification.FLAG_FOREGROUND_SERVICE) != 0
                }
            if (host != null) {
                nm.cancel(notifId)
                val merged = android.app.Notification.Builder.recoverBuilder(this, host.notification)
                    .setContentTitle(title)
                    .setContentText(body)
                    .setStyle(android.app.Notification.BigTextStyle().bigText(body))
                    .setOnlyAlertOnce(true)
                    .build()
                nm.notify(host.tag, host.id, merged)
                return
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(channelId, "ZEUS VPN", NotificationManager.IMPORTANCE_LOW)
            nm.createNotificationChannel(ch)
        }
        val notif = NotificationCompat.Builder(this, channelId)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build()
        nm.notify(notifId, notif)
    }
}

object SingboxGate {
    private var proc: Process? = null
    private val tail = StringBuffer()

    @Synchronized
    fun start(ctx: android.content.Context, config: String): String {
        stop(ctx)
        return try {
            val bin = File(ctx.applicationInfo.nativeLibraryDir, "libsingbox.so")
            if (!bin.exists()) return "sing-box binary missing"
            val cfg = File(ctx.filesDir, "singbox.json")
            cfg.writeText(config)
            tail.setLength(0)
            val p = ProcessBuilder(bin.absolutePath, "run", "-c", cfg.absolutePath, "-D", ctx.filesDir.absolutePath)
                .redirectErrorStream(true)
                .start()
            proc = p
            Thread {
                try {
                    p.inputStream.bufferedReader().forEachLine {
                        if (tail.length > 2000) tail.setLength(0)
                        tail.append(it).append(' ')
                    }
                } catch (_: Throwable) {
                }
            }.start()
            Thread.sleep(700)
            try {
                p.exitValue()
                "sing-box exited: " + tail.toString()
            } catch (_: IllegalThreadStateException) {
                ""
            }
        } catch (e: Throwable) {
            "sing-box: " + e.message
        }
    }

    private var pingProc: Process? = null

    @Synchronized
    fun startPing(ctx: android.content.Context, config: String): String {
        stopPing(ctx)
        return try {
            val bin = File(ctx.applicationInfo.nativeLibraryDir, "libsingbox.so")
            if (!bin.exists()) return "sing-box binary missing"
            val cfg = File(ctx.filesDir, "singbox-ping.json")
            cfg.writeText(config)
            val log = StringBuffer()
            val p = ProcessBuilder(bin.absolutePath, "run", "-c", cfg.absolutePath, "-D", ctx.filesDir.absolutePath)
                .redirectErrorStream(true)
                .start()
            pingProc = p
            Thread {
                try {
                    p.inputStream.bufferedReader().forEachLine {
                        if (log.length < 600) log.append(it).append(' ')
                    }
                } catch (_: Throwable) {
                }
            }.start()
            Thread.sleep(600)
            try {
                p.exitValue()
                "sing-box exited: " + log.toString()
            } catch (_: IllegalThreadStateException) {
                ""
            }
        } catch (e: Throwable) {
            "sing-box: " + e.message
        }
    }

    @Synchronized
    fun stopPing(ctx: android.content.Context) {
        pingProc?.let {
            it.destroy()
            try { it.waitFor(1, java.util.concurrent.TimeUnit.SECONDS) } catch (_: Throwable) {}
        }
        pingProc = null
        File(ctx.filesDir, "singbox-ping.json").delete()
    }

    @Synchronized
    fun stop(ctx: android.content.Context) {
        proc?.let {
            it.destroy()
            try { it.waitFor(1, java.util.concurrent.TimeUnit.SECONDS) } catch (_: Throwable) {}
        }
        proc = null
        File(ctx.filesDir, "singbox.json").delete()
    }
}

object AetherGate {
    private var process: Process? = null
    @Volatile var lastError: String = ""
    private val logBuf = ArrayDeque<String>()

    fun report(): String {
        val tail = synchronized(logBuf) { logBuf.joinToString("\n") }
        return listOf(lastError, tail).filter { it.isNotBlank() }.joinToString("\n")
    }
    private const val TAG = "AetherGate"

    private fun candidates(ctx: android.content.Context): List<java.io.File> {
        val files = mutableListOf<java.io.File>()
        try {
            val nld = ctx.applicationInfo.nativeLibraryDir
            if (nld != null) {
                files += java.io.File(nld, "libaether.so")
                files += java.io.File(nld, "aether")
            }
        } catch (_: Throwable) {}
        files += java.io.File(ctx.filesDir, "aether")
        files += java.io.File(ctx.filesDir, "libaether.so")
        try {
            files += java.io.File(ctx.getDir("aether", 0), "aether")
        } catch (_: Throwable) {}
        return files
    }

    /** Alias for MethodChannel "available" */
    fun isAvailable(ctx: android.content.Context): Boolean {
        return candidates(ctx).any { it.exists() && it.length() > 1_000_000L }
    }

    /** Alias for MethodChannel "ensure" */
    fun ensure(ctx: android.content.Context): Boolean = ensureBinary(ctx)

    /** Alias for MethodChannel "lastError" older name */
    fun lastErr(): String = lastError

    fun isRunning(): Boolean {
        val p = process ?: return false
        return try { p.isAlive } catch (_: Throwable) { false }
    }

    fun ensureBinary(ctx: android.content.Context): Boolean {
        lastError = ""
        for (f in candidates(ctx)) {
            if (f.exists() && f.length() > 1_000_000L) {
                try { f.setExecutable(true, false) } catch (_: Throwable) {}
                return true
            }
        }
        val out = java.io.File(ctx.filesDir, "aether")
        val assetNames = listOf(
            "flutter_assets/assets/aether/aether-arm64",
            "flutter_assets/aether/aether-arm64",
            "assets/aether/aether-arm64",
            "aether/aether-arm64",
            "libaether.so"
        )
        for (name in assetNames) {
            try {
                ctx.assets.open(name).use { input ->
                    out.outputStream().use { output -> input.copyTo(output) }
                }
                out.setExecutable(true, false)
                if (out.exists() && out.length() > 1_000_000L) return true
            } catch (_: Throwable) {}
        }
        try {
            val nld = ctx.applicationInfo.nativeLibraryDir
            val src = java.io.File(nld, "libaether.so")
            if (src.exists() && src.length() > 1_000_000L) {
                src.inputStream().use { input ->
                    out.outputStream().use { output -> input.copyTo(output) }
                }
                out.setExecutable(true, false)
                if (out.exists() && out.length() > 1_000_000L) return true
            }
        } catch (e: Throwable) {
            lastError = "ensure: ${e.message}"
        }
        lastError = "binary missing"
        return false
    }

    fun start(ctx: android.content.Context, mode: String, bind: String, attempt: Int, custom: List<String>? = null): Boolean {
        // فقط process را fire-and-forget می‌کند؛ wait برای SOCKS در Dart انجام می‌شود
        // تا MethodChannel (main thread) بلاک نشود → رفع ANR
        stop()
        lastError = ""
        if (!ensureBinary(ctx)) {
            lastError = lastError.ifBlank { "binary missing" }
            return false
        }
        val bin = candidates(ctx).firstOrNull { it.exists() && it.length() > 1_000_000L }
            ?: run {
                lastError = "no binary file"
                return false
            }
        try { bin.setExecutable(true, false) } catch (_: Throwable) {}

        val dataDir = java.io.File(ctx.filesDir, "aether_data")
        if (!dataDir.exists()) dataDir.mkdirs()

        // ترکیب‌ها به‌ترتیب امتحان می‌شوند؛ حلقهٔ تلاش در Dart است
        val base = listOf(bin.absolutePath, "--bind", bind, "--masque")
        val attempts = listOf(
            base + listOf("--h2", "-4", "--scan", "turbo", "--quick-reconnect"),
            base + listOf("-4", "--scan", "turbo", "--quick-reconnect"),
            base + listOf("--h2", "-4", "--scan", "balanced", "--quick-reconnect")
        )

        synchronized(logBuf) { logBuf.clear() }
        val args = if (custom.isNullOrEmpty()) attempts[attempt.coerceIn(0, attempts.size - 1)]
            else listOf(bin.absolutePath) + custom
        return try {
            val pb = ProcessBuilder(args)
            pb.redirectErrorStream(true)
            pb.directory(dataDir)
            val env = pb.environment()
            env["HOME"] = dataDir.absolutePath
            val nld = ctx.applicationInfo.nativeLibraryDir ?: ""
            val prev = env["LD_LIBRARY_PATH"]
            env["LD_LIBRARY_PATH"] = if (prev.isNullOrEmpty()) nld else "$nld:$prev"
            val proc = pb.start()
            process = proc
            Thread {
                try {
                    // خروجی باید تا آخر خوانده شود؛ بستن pipe پردازه را از کار می‌اندازد
                    proc.inputStream.bufferedReader().forEachLine { raw ->
                        val line = raw.replace(Regex("\u001B\\[[0-9;]*m"), "")
                        synchronized(logBuf) {
                            logBuf.addLast(line)
                            while (logBuf.size > 200) logBuf.removeFirst()
                        }
                        android.util.Log.i(TAG, line)
                    }
                } catch (_: Throwable) {}
            }.start()
            // بدون Thread.sleep — فوری true برمی‌گردیم؛ SOCKS را Dart چک می‌کند
            true
        } catch (e: Throwable) {
            lastError = "start: ${e.message}"
            android.util.Log.e(TAG, lastError, e)
            false
        }
    }

    fun stop() {
        try {
            process?.let {
                it.destroy()
                if (!it.waitFor(1, java.util.concurrent.TimeUnit.SECONDS)) it.destroyForcibly()
            }
        } catch (_: Throwable) {}
        process = null
    }
}

"""


def patch_main_activity() -> None:
    """Rewrite MainActivity.kt so Flutter can update the VPN notification with live speeds."""
    roots = [
        os.path.join("android", "app", "src", "main", "kotlin"),
        os.path.join("android", "app", "src", "main", "java"),
    ]
    targets = []
    for root_dir in roots:
        if not os.path.isdir(root_dir):
            continue
        for dirpath, _dirs, files in os.walk(root_dir):
            for name in files:
                if name in ("MainActivity.kt", "MainActivity.java"):
                    targets.append(os.path.join(dirpath, name))
    if not targets:
        print("main activity: not found")
        return
    for path in targets:
        with open(path, encoding="utf-8") as f:
            text = f.read()
        if MAIN_ACTIVITY_MARK in text and "zeus.vpn/aether" in text:
            print("main activity: already patched", path)
            continue
        if not path.endswith(".kt"):
            print("main activity: skip non-kt", path)
            continue
        pkg = "ir.zeus.zeus_vpn"
        for line in text.splitlines():
            if line.startswith("package "):
                pkg = line.replace("package ", "").replace(";", "").strip()
                break
        content = MAIN_ACTIVITY_CONTENT.replace("{pkg}", pkg)

        with open(path, "w", encoding="utf-8") as f:
            f.write(content)
        print("main activity: written", path)




def patch_splash() -> None:
    """Cream window background so cold-start is not black."""
    values = os.path.join("android", "app", "src", "main", "res", "values")
    os.makedirs(values, exist_ok=True)
    colors = os.path.join(values, "colors.xml")
    if not os.path.exists(colors):
        with open(colors, "w", encoding="utf-8") as f:
            f.write('<?xml version="1.0" encoding="utf-8"?>\n<resources>\n    <color name="zeus_cream">#FFF5E6D5</color>\n</resources>\n')
        print("colors.xml written")
    else:
        with open(colors, encoding="utf-8") as f:
            c = f.read()
        if "zeus_cream" not in c:
            c = c.replace("</resources>", '    <color name="zeus_cream">#FFF5E6D5</color>\n</resources>')
            with open(colors, "w", encoding="utf-8") as f:
                f.write(c)
            print("colors.xml patched")
    styles = os.path.join(values, "styles.xml")
    if os.path.exists(styles):
        with open(styles, encoding="utf-8") as f:
            s = f.read()
        original = s
        # force LaunchTheme / NormalTheme background to cream
        import re as _re
        s2 = _re.sub(
            r'(name="android:windowBackground">)([^<]+)',
            r'\1@color/zeus_cream',
            s,
        )
        if s2 != original:
            with open(styles, "w", encoding="utf-8") as f:
                f.write(s2)
            print("styles.xml splash cream")
        else:
            print("styles.xml: no windowBackground or already set")
    else:
        print("styles.xml missing — skipped")


if __name__ == "__main__":
    patch_manifest()
    patch_gradle()
    patch_props()
    patch_icons()
    patch_lint()
    patch_main_activity()
    patch_splash()
    print("ALL PATCHES DONE")
