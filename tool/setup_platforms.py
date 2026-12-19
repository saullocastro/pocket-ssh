#!/usr/bin/env python3
"""Creates the android/ and ios/ project folders with `flutter create` and
applies the settings Pocket SSH needs. Safe to run more than once.

Usage (from the project folder):  python3 tool/setup_platforms.py
"""
import pathlib
import plistlib
import re
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP_NAME = "Pocket SSH"
ORG = "io.github.saullocastro"


def main() -> None:
    flutter = shutil.which("flutter")
    if not flutter:
        sys.exit("flutter was not found on PATH. Install Flutter first: https://docs.flutter.dev/get-started/install")

    # flutter create only adds missing files; it leaves lib/, pubspec.yaml etc. alone.
    subprocess.run(
        [flutter, "create", ".", "--project-name", "pocket_ssh", "--org", ORG,
         "--platforms", "android,ios"],
        cwd=ROOT,
        check=True,
    )

    # Android: release builds need the INTERNET permission (debug builds get it
    # automatically, which hides the problem until you build a release APK).
    manifest = ROOT / "android/app/src/main/AndroidManifest.xml"
    text = manifest.read_text(encoding="utf-8")
    if "android.permission.INTERNET" not in text:
        text = re.sub(
            r"(<manifest[^>]*>)",
            r'\1\n    <uses-permission android:name="android.permission.INTERNET"/>',
            text,
            count=1,
        )
    text = re.sub(r'android:label="[^"]*"', f'android:label="{APP_NAME}"', text, count=1)
    manifest.write_text(text, encoding="utf-8")
    print("Patched", manifest.relative_to(ROOT))

    # iOS: display name, and the message shown when iOS asks for permission to
    # reach devices on the local network (e.g. a server at 192.168.x.x).
    plist_path = ROOT / "ios/Runner/Info.plist"
    with plist_path.open("rb") as f:
        plist = plistlib.load(f)
    plist["CFBundleDisplayName"] = APP_NAME
    plist.setdefault(
        "NSLocalNetworkUsageDescription",
        "Pocket SSH connects to SSH servers on your local network.",
    )
    # SSH uses only standard encryption, which is exempt from US export filings.
    plist.setdefault("ITSAppUsesNonExemptEncryption", False)
    with plist_path.open("wb") as f:
        plistlib.dump(plist, f)
    print("Patched", plist_path.relative_to(ROOT))

    print("\nDone. Next: flutter pub get, then flutter run (or flutter build apk).")


if __name__ == "__main__":
    main()
