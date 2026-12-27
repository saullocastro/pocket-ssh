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

MAIN_ACTIVITY = """package io.github.saullocastro.pocket_ssh

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.provider.Settings
import android.view.WindowInsets
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pocket_ssh/keyboard")
        channel.setMethodCallHandler { call, result ->
            if (call.method == "name") result.success(keyboardName()) else result.notImplemented()
        }
        changed = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                channel.invokeMethod("name", keyboardName())
            }
        }
        // Only the system may send this one.
        registerReceiver(changed, IntentFilter(Intent.ACTION_INPUT_METHOD_CHANGED))
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        var visible = false
        window.decorView.setOnApplyWindowInsetsListener { view, insets ->
            val now = insets.isVisible(WindowInsets.Type.ime())
            if (now != visible) {
                visible = now
                channel.invokeMethod("visible", now)
            }
            view.onApplyWindowInsets(insets)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        changed?.let { unregisterReceiver(it) }
        changed = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private var changed: BroadcastReceiver? = null

    /** The keyboard in use, as in com.example.keyboard/.Service. */
    private fun keyboardName(): String? =
        Settings.Secure.getString(contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD)
}
"""


def main() -> None:
    flutter = shutil.which("flutter")
    if not flutter:
        sys.exit("flutter was not found on PATH. Install Flutter first: https://docs.flutter.dev/get-started/install")

    # flutter create only adds missing files; it leaves lib/, pubspec.yaml etc. alone.
    # But it takes the newest library versions that pubspec.yaml allows: keep
    # those in pubspec.lock, which are the ones that were tested.
    lock = ROOT / "pubspec.lock"
    versions = lock.read_bytes()
    try:
        subprocess.run(
            [flutter, "create", ".", "--project-name", "pocket_ssh", "--org", ORG,
             "--platforms", "android,ios"],
            cwd=ROOT,
            check=True,
        )
    finally:
        lock.write_bytes(versions)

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
    # Keep the (encrypted) hosts and keys out of Google backups: the key
    # that decrypts them stays in this phone's Keystore anyway.
    if "android:allowBackup" not in text:
        text = text.replace("<application", '<application\n        android:allowBackup="false"', 1)
    manifest.write_text(text, encoding="utf-8")
    print("Patched", manifest.relative_to(ROOT))

    # Android release signing: a stable key from the environment (the CI
    # secrets), so an update installs over the previous version. Without it,
    # the debug key of the machine that builds (a new one on each CI run).
    # POCKET_SSH_UNSIGNED leaves the APK unsigned, for F-Droid to sign.
    gradle = ROOT / "android/app/build.gradle.kts"
    text = gradle.read_text(encoding="utf-8")
    if "POCKET_SSH_KEYSTORE" not in text:
        debug = 'signingConfig = signingConfigs.getByName("debug")'
        if text.count(debug) != 1 or text.count("\n    buildTypes {") != 1:
            sys.exit(f"Unexpected {gradle.relative_to(ROOT)}: update the signing patch in setup_platforms.py")
        text = text.replace(
            "\n    buildTypes {",
            """
    signingConfigs {
        create("release") {
            System.getenv("POCKET_SSH_KEYSTORE")?.let {
                storeFile = file(it)
                storePassword = System.getenv("POCKET_SSH_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("POCKET_SSH_KEY_ALIAS")
                keyPassword = System.getenv("POCKET_SSH_KEY_PASSWORD")
            }
        }
    }

    buildTypes {""",
        )
        text = text.replace(
            debug,
            """signingConfig = when {
                System.getenv("POCKET_SSH_KEYSTORE") != null -> signingConfigs.getByName("release")
                System.getenv("POCKET_SSH_UNSIGNED") != null -> null
                else -> signingConfigs.getByName("debug")
            }""",
        )
        gradle.write_text(text, encoding="utf-8")
        print("Patched", gradle.relative_to(ROOT))

    # Android: tell the app when a keyboard comes and goes, also a floating one,
    # which takes no room, and which it is (lib/services/soft_keyboard.dart).
    activity = ROOT / "android/app/src/main/kotlin/io/github/saullocastro/pocket_ssh/MainActivity.kt"
    text = activity.read_text(encoding="utf-8")
    if text != MAIN_ACTIVITY:
        # As Flutter made it, or as an earlier version of this script did.
        if "pocket_ssh/keyboard" not in text and text.split() != """package io.github.saullocastro.pocket_ssh
                import io.flutter.embedding.android.FlutterActivity
                class MainActivity : FlutterActivity()""".split():
            sys.exit(f"Unexpected {activity.relative_to(ROOT)}: update the keyboard patch in setup_platforms.py")
        activity.write_text(MAIN_ACTIVITY, encoding="utf-8")
        print("Patched", activity.relative_to(ROOT))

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

    # The app icon, from assets/icon (settings in pubspec.yaml).
    dart = pathlib.Path(flutter).resolve().parent / "dart"
    subprocess.run([str(dart), "run", "flutter_launcher_icons"], cwd=ROOT, check=True)

    print("\nDone. Next: flutter pub get, then flutter run (or flutter build apk).")


if __name__ == "__main__":
    main()
