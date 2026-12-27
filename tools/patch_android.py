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




MAIN_ACTIVITY_MARK = "ZEUS: aether-channel-v2"



MAIN_ACTIVITY_CONTENT = r"""package {pkg}

// ZEUS: aether-channel-v2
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
                            result.success(AetherGate.start(this, mode, bind))
                        } catch (e: Exception) {
                            result.error("aether", e.message, null)
                        }
                    }
                    "lastError" -> result.success(AetherGate.lastErr())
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
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(channelId, "ZEUS VPN", NotificationManager.IMPORTANCE_LOW)
            nm.createNotificationChannel(ch)
        }
        val notif = NotificationCompat.Builder(this, channelId)
            .setContentTitle(title)
            .setContentText(body)
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build()
        nm.notify(notifId, notif)
    }
}

object AetherGate {
    @Volatile private var process: Process? = null
    @Volatile private var running = false

    fun isAvailable(ctx: android.content.Context): Boolean {
        return binCandidates(ctx).any { it.exists() && it.length() > 1000L }
    }

    fun isRunning(): Boolean {
        val p = process
        return running && p != null && p.isAlive
    }

    private fun installDir(ctx: android.content.Context): File {
        val d = File(ctx.filesDir, "aether")
        if (!d.exists()) d.mkdirs()
        return d
    }

    private fun installed(ctx: android.content.Context): File = File(installDir(ctx), "libaether.so")

    private fun binCandidates(ctx: android.content.Context): List<File> {
        val list = mutableListOf<File>()
        list.add(installed(ctx))
        list.add(File(ctx.applicationInfo.nativeLibraryDir, "libaether.so"))
        return list
    }

    private fun abiAssetPaths(): List<String> {
        val file = when {
            android.os.Build.SUPPORTED_ABIS.any { it == "arm64-v8a" } -> "aether-arm64"
            android.os.Build.SUPPORTED_ABIS.any { it == "armeabi-v7a" } -> "aether-armv7"
            android.os.Build.SUPPORTED_ABIS.any { it == "x86_64" } -> "aether-x64"
            else -> "aether-arm64"
        }
        return listOf(
            "flutter_assets/assets/aether/$file",
            "flutter_assets/aether/$file",
            "assets/aether/$file",
            "aether/$file",
        )
    }

    private fun chmod755(f: File) {
        try {
            f.setReadable(true, false)
            f.setExecutable(true, false)
            Runtime.getRuntime().exec(arrayOf("chmod", "755", f.absolutePath)).waitFor()
        } catch (_: Throwable) {}
    }

    private fun copyToInstall(ctx: android.content.Context, input: java.io.InputStream): File? {
        return try {
            val dest = installed(ctx)
            input.use { inp -> dest.outputStream().use { out -> inp.copyTo(out) } }
            chmod755(dest)
            if (dest.exists() && dest.length() > 1000L) dest else null
        } catch (_: Throwable) {
            null
        }
    }

    fun ensure(ctx: android.content.Context): Boolean {
        try {
            val inst = installed(ctx)
            if (inst.exists() && inst.length() > 1000L) {
                chmod755(inst)
                return true
            }
            // native lib dir (jniLibs in APK)
            val nat = File(ctx.applicationInfo.nativeLibraryDir, "libaether.so")
            if (nat.exists() && nat.length() > 1000L) {
                // can run directly from here; also copy
                copyToInstall(ctx, nat.inputStream())
                return true
            }
            // flutter assets
            for (path in abiAssetPaths()) {
                try {
                    val ok = copyToInstall(ctx, ctx.assets.open(path))
                    if (ok != null) return true
                } catch (_: Throwable) {}
            }
            return installed(ctx).exists() && installed(ctx).length() > 1000L
        } catch (_: Throwable) {
            return false
        }
    }

    private fun resolveRunBinary(ctx: android.content.Context): File? {
        // Prefer jniLibs path — Android marks it executable
        val nat = File(ctx.applicationInfo.nativeLibraryDir, "libaether.so")
        if (nat.exists() && nat.length() > 1000L) return nat
        val inst = installed(ctx)
        if (inst.exists() && inst.length() > 1000L) {
            chmod755(inst)
            return inst
        }
        return null
    }

    @Volatile private var lastError: String = ""

    fun lastErr(): String = lastError

    fun start(ctx: android.content.Context, mode: String, bind: String): Boolean {
        stop()
        lastError = ""
        if (!ensure(ctx)) {
            lastError = "ensure failed"
            return false
        }
        val bin = resolveRunBinary(ctx)
        if (bin == null) {
            lastError = "no binary"
            return false
        }
        val work = File(installDir(ctx), "work")
        if (!work.exists()) work.mkdirs()
        // PattNG-compatible CLI (aether 2.5.x)
        val args = mutableListOf(
            bin.absolutePath,
            "--bind", bind,
            "--protocol", when (mode) {
                "wg", "wireguard" -> "wg"
                "gool" -> "gool"
                "gool-classic" -> "gool-classic"
                "mim" -> "mim"
                else -> "masque"
            },
            "--scan", "turbo",
            "--ip", "v4",
            "--h2",
            "--quick-reconnect",
        )
        return try {
            val pb = ProcessBuilder(args).directory(work).redirectErrorStream(true)
            pb.environment()["HOME"] = work.absolutePath
            // help linker find any companion .so if needed
            val nat = ctx.applicationInfo.nativeLibraryDir
            val prev = pb.environment()["LD_LIBRARY_PATH"]
            pb.environment()["LD_LIBRARY_PATH"] = if (prev.isNullOrEmpty()) nat else "$nat:$prev"
            val p = pb.start()
            process = p
            running = true
            val logBuf = StringBuilder()
            Thread {
                try {
                    p.inputStream.bufferedReader().use { r ->
                        var line: String?
                        while (r.readLine().also { line = it } != null) {
                            val L = line ?: continue
                            if (logBuf.length < 4000) logBuf.append(L).append('\n')
                        }
                    }
                } catch (_: Throwable) {}
            }.also { it.isDaemon = true; it.start() }
            // process must stay alive; scan can take minutes — only fail if it exits immediately
            Thread.sleep(2500)
            if (!p.isAlive) {
                running = false
                process = null
                lastError = if (logBuf.isNotEmpty()) logBuf.toString().take(500) else "process exited"
                return false
            }
            true
        } catch (e: Throwable) {
            running = false
            process = null
            lastError = e.message ?: "start exception"
            false
        }
    }

    fun stop() {
        try {
            process?.destroy()
            process?.waitFor(2, java.util.concurrent.TimeUnit.SECONDS)
            process?.destroyForcibly()
        } catch (_: Throwable) {}
        process = null
        running = false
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
