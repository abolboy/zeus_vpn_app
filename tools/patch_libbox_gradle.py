#!/usr/bin/env python3
"""اگر android/app/libs/libbox.aar باشد، dependency اضافه می‌شود."""
from pathlib import Path

def main():
    app = Path("android/app/build.gradle")
    app_kts = Path("android/app/build.gradle.kts")
    target = app if app.exists() else app_kts if app_kts.exists() else None
    if target is None:
        print("no app gradle")
        return
    text = target.read_text(encoding="utf-8")
    mark = "ZEUS_LIBBOX_OPTIONAL"
    if mark in text:
        print("already patched")
        return
    libs = Path("android/app/libs")
    libs.mkdir(parents=True, exist_ok=True)
    (libs / ".gitkeep").write_text("")
    if target.suffix == ".kts":
        block = f"""
// {mark}
repositories {{
    flatDir {{ dirs("libs") }}
}}
dependencies {{
    val libbox = file("libs/libbox.aar")
    if (libbox.exists()) {{
        implementation(files(libbox))
    }}
}}
"""
    else:
        block = f"""
// {mark}
repositories {{
    flatDir {{ dirs 'libs' }}
}}
dependencies {{
    def libbox = file('libs/libbox.aar')
    if (libbox.exists()) {{
        implementation files(libbox)
    }}
}}
"""
    text = text.rstrip() + "\n" + block
    target.write_text(text, encoding="utf-8")
    print("gradle libbox optional OK", target)

if __name__ == "__main__":
    main()
