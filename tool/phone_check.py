#!/usr/bin/env python3
"""Types on the real keyboard of a running Android emulator.

    python3 tool/phone_check.py --add-keyboard   (before the build)
    python3 tool/phone_check.py APK SHOTS_DIR

APK is a release build of tool/phone_check.dart. The app's tests imitate a
keyboard; this shows that a real one offers words in the terminal, and that
what goes to the server is what it shows. And that the app hears of a keyboard
that floats, with one of its own.
"""
import base64
import io
import json
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

APP = "io.github.saullocastro.pocket_ssh"


def adb(*args, check=True):
    r = subprocess.run(["adb", *args], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    out = r.stdout.decode(errors="replace").strip()
    if check and r.returncode:
        sys.exit("adb %s: %s" % (" ".join(args), out))
    return out


def shot(name):
    with open(os.path.join(SHOTS, name + ".png"), "wb") as f:
        subprocess.run(["adb", "exec-out", "screencap", "-p"], stdout=f)
    try:
        from PIL import Image
    except ImportError:
        return
    # Also in the log, for who can't get at the files.
    small = Image.open(f.name).convert("RGB")
    small.thumbnail((400, 900))
    out = io.BytesIO()
    small.save(out, "JPEG", quality=60)
    print("SHOT", name, base64.b64encode(out.getvalue()).decode(), flush=True)


def fail(why):
    shot("failed")
    print(adb("logcat", "-d", "-s", "flutter", "AndroidRuntime")[-4000:])
    sys.exit("FAILED " + why)


def sent():
    """All that went to the server so far."""
    log = adb("logcat", "-d", "-v", "raw", "-s", "flutter")
    return "".join(json.loads(m) for m in re.findall(r'PHONE SENT (".*")', log))


def line():
    """What a program would have on its line."""
    text = []
    for c in sent().split("\r")[-1]:
        if c != "\x7f":
            text.append(c)
        elif text:
            text.pop()
        else:
            fail("a backspace too many in %r" % sent())
    return "".join(text)


def expect(what, found, wanted):
    for _ in range(20):
        now = found()
        if now == wanted or (hasattr(wanted, "fullmatch") and wanted.fullmatch(now)):
            print("ok   %s: %r (sent %r)" % (what, now, sent()), flush=True)
            return now
        time.sleep(0.5)
    fail("%s: %r, not %r (sent %r)" % (what, now, wanted, sent()))


def nodes():
    """What the keyboard says is on it: description and middle."""
    for _ in range(5):
        adb("shell", "uiautomator dump --windows /sdcard/w.xml", check=False)
        try:
            tree = ET.fromstring(adb("shell", "cat /sdcard/w.xml"))
            break
        except ET.ParseError:
            time.sleep(2)
    else:
        fail("can't read the screen")
    found = []
    for n in tree.iter("node"):
        if "inputmethod" in n.get("package", ""):
            l, t, r, b = map(int, re.findall(r"-?\d+", n.get("bounds")))
            found.append((n.get("content-desc") or n.get("text") or "", (l + r) // 2, (t + b) // 2))
    return found


def tap(at):
    adb("shell", "input tap %d %d" % at)
    time.sleep(0.4)


def noticed():
    """How often the keyboard told the app something, or a key was sent."""
    return len(re.findall(r"PHONE (?:HEARD|SENT)", adb("logcat", "-d", "-v", "raw", "-s", "flutter")))


def gboard():
    """Whether the keyboard is Google's, as the app was told."""
    return (re.findall(r"PHONE GBOARD (\w+)", adb("logcat", "-d", "-v", "raw", "-s", "flutter")) or ["never"])[-1]


def field():
    """The kind of field that the app last asked the keyboard for."""
    return (re.findall(r"PHONE FIELD TextInputType\.(\w+)", adb("logcat", "-d", "-v", "raw", "-s", "flutter")) or ["none"])[-1]


def told():
    """Whether there is a keyboard, and the room it takes, as the app was told."""
    return (re.findall(r"PHONE KEYBOARD (\w+ \S+)", adb("logcat", "-d", "-v", "raw", "-s", "flutter")) or ["never"])[-1]


# A keyboard that floats, as Gboard does on a phone held sideways: a window
# like any keyboard's, that says it takes no room. Its key hides it.
KEYBOARD = """package io.github.saullocastro.pocket_ssh

import android.inputmethodservice.InputMethodService
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout

class FloatingKeyboard : InputMethodService() {
    // High enough for its key to be above the buttons of Android.
    override fun onCreateInputView() = FrameLayout(this).apply {
        minimumHeight = 900
        addView(Button(context).apply {
            text = "hide me"
            setOnClickListener { requestHideSelf(0) }
        })
    }

    override fun onEvaluateFullscreenMode() = false

    override fun onComputeInsets(outInsets: Insets) {
        super.onComputeInsets(outInsets)
        // Of the whole screen: the window also covers the navigation bar.
        val height = getSystemService(WindowManager::class.java).maximumWindowMetrics.bounds.height()
        outInsets.contentTopInsets = height
        outInsets.visibleTopInsets = height
        outInsets.touchableInsets = Insets.TOUCHABLE_INSETS_FRAME
    }
}
"""


def add_keyboard():
    """Puts it into the app of this check, before that is built."""
    main = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../android/app/src/main")
    with open(main + "/kotlin/io/github/saullocastro/pocket_ssh/FloatingKeyboard.kt", "w") as f:
        f.write(KEYBOARD)
    os.makedirs(main + "/res/xml", exist_ok=True)
    with open(main + "/res/xml/keyboard.xml", "w") as f:
        f.write('<input-method xmlns:android="http://schemas.android.com/apk/res/android"/>')
    with open(main + "/AndroidManifest.xml") as f:
        text = f.read()
    with open(main + "/AndroidManifest.xml", "w") as f:
        f.write(text.replace("</application>", """
        <service android:name=".FloatingKeyboard" android:process=":keyboard" android:exported="true"
            android:permission="android.permission.BIND_INPUT_METHOD">
            <intent-filter><action android:name="android.view.InputMethod"/></intent-filter>
            <meta-data android:name="android.view.im" android:resource="@xml/keyboard"/>
        </service>
    </application>""", 1))


def floating(tries=3):
    """The app must know that it closes, though that frees no room."""
    # With gestures, Android adds room for the buttons below a keyboard.
    adb("shell", "cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.threebutton")
    time.sleep(5)
    adb("shell", "am force-stop " + APP)  # and its keyboard, so that first
    for do in ("enable", "set"):
        print(adb("shell", "ime %s %s/.FloatingKeyboard" % (do, APP)))
    adb("logcat", "-c")
    adb("shell", "am start -W -n %s/.MainActivity" % APP)
    expect("a keyboard is there", lambda: told().split()[0], "true")
    time.sleep(5)
    used = adb("shell", "settings get secure default_input_method")
    if not used.endswith(".FloatingKeyboard") and tries > 1:
        # Android sometimes goes back to its own right after an app restarts.
        print("again: " + used)
        return floating(tries - 1)
    if not used.endswith(".FloatingKeyboard"):
        fail("another keyboard is used: " + used)
    print("it takes", told().split()[1], "of room")
    if told() != "true 0.0":
        print("WARNING: so this doesn't show the case without any room")
    shot("5-floating")
    adb("shell", "uiautomator dump --windows /sdcard/w.xml", check=False)
    key = re.search(r'text="hide me"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', adb("shell", "cat /sdcard/w.xml"), re.I)
    if not key:
        fail("its key is not on the screen")
    l, t, r, b = map(int, key.groups())
    tap(((l + r) // 2, (t + b) // 2))
    expect("and hides itself", told, "false 0.0")
    time.sleep(2)
    shot("6-hidden")


def main():
    adb("install", "-r", APK)
    adb("logcat", "-G", "16M")  # or the beginning is gone before the end is read
    adb("logcat", "-c")
    adb("shell", "settings put secure show_ime_with_hard_keyboard 1")
    adb("shell", "am start -W -n %s/.MainActivity" % APP)
    for _ in range(60):
        if "mInputShown=true" in adb("shell", "dumpsys input_method", check=False):
            break
        time.sleep(1)
    else:
        fail("no keyboard")
    time.sleep(8)
    shot("1-keyboard")
    print("keyboard:", adb("shell", "settings get secure default_input_method"))
    expect("the app knows it is Google's", gboard, "true")
    expect("and asks for a field in which it corrects nothing", field, "url")
    print(re.findall(r"inputType=\S+ imeOptions=\S+", adb("shell", "dumpsys input_method", check=False))[:2])
    seen = nodes()
    print("nodes:", seen)
    keys = {name.lower(): (x, y) for name, x, y in seen if len(name) == 1}
    if not set("helowrd") <= set(keys):
        fail("the keyboard doesn't tell where its keys are")

    missed = []

    def press(at):
        """Taps a key, again if the keyboard didn't notice: an emulated phone
        loses one now and then in its first minutes, whatever the app does.
        What the app loses is not made up for: it was told by then."""
        for _ in range(3):
            before = noticed()
            tap(at)
            for _ in range(6):
                if noticed() > before:
                    return
                time.sleep(0.3)
            missed.append(at)
            print("::warning::The keyboard took no notice of a tap", flush=True)
            if len(missed) > 1:
                break  # too often for chance
        fail("the keyboard takes no notice of taps")

    def word(text):
        for c in text:
            press(keys[c])

    def named(pattern):
        return next(((x, y) for name, x, y in nodes() if re.fullmatch(pattern, name, re.I)), None)

    word("hel")
    expect("letters go at once", line, "hel")
    time.sleep(2)
    shot("2-suggestions")
    seen = nodes()
    # Without a blank before it, or it took what the app has there for a part of the word.
    offered = [(n, x, y) for n, x, y in seen if y < keys["h"][1] - 250 and re.fullmatch(r"hel\w+", n, re.I)]
    print("offered:", offered)
    if not offered:
        fail("no words offered: %s" % seen)
    name, x, y = offered[0]
    tap((x, y))
    expect("a suggestion completes the word", lambda: line().strip(), name)
    word("world")
    expect("the next word", lambda: line().split()[-1], "world")
    shot("3-second-word")
    delete, space, enter = named("delete|backspace"), named("space.*"), named("enter|return|go|done|next")
    print("delete %s, space %s, enter %s" % (delete, space, enter))
    before = line()
    press(delete)
    expect("backspace", line, before[:-1])
    press(space)
    expect("a space changes no word", line, before[:-1] + " ")
    press(enter)
    expect("Enter", lambda: sent()[-1:], "\r")
    word("low")
    press(enter)
    expect("Enter in the middle of a word", lambda: sent().split("\r")[-2:], ["low", ""])
    # Words that it would correct in other fields.
    keys[" "], keys["\r"], keys["/"] = space, enter, named("slash|/")
    if not keys["/"]:
        fail("no / on the keyboard: is it the one for web addresses?")
    for text in ("teh ", "git comit ", "recieve ", " ls ", "./teh "):
        word(text)
        expect("typed as it is", lambda: sent().split("\r")[-1], text)
        word("\r")
    # A swipe from letter to letter.
    path = [keys[c] for c in "world"]
    steps = ["input motionevent DOWN %d %d" % path[0]]
    for (x0, y0), (x1, y1) in zip(path, path[1:]):
        steps += ["input motionevent MOVE %d %d" % (x0 + (x1 - x0) * i / 4, y0 + (y1 - y0) * i / 4) for i in range(1, 5)]
    adb("shell", "; ".join(steps + ["input motionevent UP %d %d" % path[-1]]))
    time.sleep(2)
    print("swiped: %r (sent %r)" % (line(), sent()))
    shot("4-swiped")
    for do in ("enable", "set"):
        print(adb("shell", "ime %s %s/.FloatingKeyboard" % (do, APP)))
    expect("the app hears of another keyboard", gboard, "false")
    expect("and asks for a text field", field, "text")
    floating()
    if APP in adb("logcat", "-d", "-b", "crash"):
        fail("it crashed")
    print("All is well.")


if __name__ == "__main__":
    if sys.argv[1:] == ["--add-keyboard"]:
        sys.exit(add_keyboard())
    APK, SHOTS = sys.argv[1:]
    os.makedirs(SHOTS, exist_ok=True)
    main()
