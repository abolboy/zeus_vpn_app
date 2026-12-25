#!/usr/bin/env python3
import os
from pathlib import Path

MARK = "zeus.vpn/singbox"
BLOCK = """
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zeus.vpn/singbox")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "available" -> result.success(false)
                    "start" -> result.success(false)
                    "stop" -> result.success(null)
                    else -> result.notImplemented()
                }
            }
"""

def main():
    roots = [
        Path("android/app/src/main/kotlin"),
        Path("android/app/src/main/java"),
    ]
    for root in roots:
        if not root.is_dir():
            continue
        for path in root.rglob("MainActivity.kt"):
            text = path.read_text(encoding="utf-8")
            if MARK in text:
                print("exists", path)
                continue
            key = "super.configureFlutterEngine(flutterEngine)"
            if key not in text:
                print("no engine", path)
                continue
            anchor = "private fun updateStatsNotification"
            if anchor in text:
                text = text.replace(anchor, BLOCK + "\n    " + anchor, 1)
            else:
                text = text.replace(key, key + "\n" + BLOCK, 1)
            path.write_text(text, encoding="utf-8")
            print("written", path)

if __name__ == "__main__":
    main()
