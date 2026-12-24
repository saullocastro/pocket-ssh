#!/usr/bin/env python3
"""Types on the real keyboard of a running Android emulator.

    python3 tool/phone_check.py APK SHOTS_DIR

APK is a release build of tool/phone_check.dart. The app's tests imitate a
keyboard; this shows that a real one offers words in the terminal, and that
what goes to the server is what it shows.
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


def visible():
    """Whether there is a keyboard, as the app was told."""
    return (re.findall(r"PHONE KEYBOARD (\w+)", adb("logcat", "-d", "-v", "raw", "-s", "flutter")) or ["never"])[-1]


def float_it():
    """A keyboard that floats takes no room; the app must know that it closes."""
    expect("the keyboard is there", visible, "true")
    for wanted in ("open features menu|.*features.*|.*more.*", "floating.*"):
        seen = nodes()
        at = next(((x, y) for name, x, y in seen if re.fullmatch(wanted, name, re.I)), None)
        if not at:
            fail("no %r on the keyboard: %s" % (wanted, seen))
        tap(at)
        time.sleep(2)
        shot("5-" + wanted[:8].strip(".*"))
    room = adb("shell", "dumpsys window InsetsStateController | grep -i -m3 'type=ime'", check=False)
    print("floating:", room)
    expect("it floats and is there", visible, "true")
    adb("shell", "input keyevent BACK")
    expect("it floats and closes", visible, "false")
    shot("6-closed")


def main():
    adb("install", "-r", APK)
    adb("logcat", "-c")
    adb("shell", "settings put secure show_ime_with_hard_keyboard 1")
    adb("shell", "am start -W -n %s/.MainActivity" % APP)
    for _ in range(60):
        if "mInputShown=true" in adb("shell", "dumpsys input_method"):
            break
        time.sleep(1)
    else:
        fail("no keyboard")
    time.sleep(8)
    shot("1-keyboard")
    print("keyboard:", adb("shell", "settings get secure default_input_method"))
    print(re.findall(r"inputType=\S+ imeOptions=\S+", adb("shell", "dumpsys input_method"))[:2])
    seen = nodes()
    print("nodes:", seen)
    keys = {name.lower(): (x, y) for name, x, y in seen if len(name) == 1}
    if not set("helowrd") <= set(keys):
        fail("the keyboard doesn't tell where its keys are")

    def word(text):
        for c in text:
            tap(keys[c])

    def named(pattern):
        return next(((x, y) for name, x, y in nodes() if re.fullmatch(pattern, name, re.I)), None)

    word("hel")
    expect("letters go at once", line, "hel")
    time.sleep(2)
    shot("2-suggestions")
    seen = nodes()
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
    tap(delete)
    expect("backspace", line, before[:-1])
    tap(space)
    expect("a space changes no word", line, before[:-1] + " ")
    tap(enter)
    expect("Enter", lambda: sent()[-1:], "\r")
    word("low")
    tap(enter)
    expect("Enter in the middle of a word", lambda: sent().split("\r")[-2:], ["low", ""])
    # A swipe from letter to letter.
    path = [keys[c] for c in "world"]
    steps = ["input motionevent DOWN %d %d" % path[0]]
    for (x0, y0), (x1, y1) in zip(path, path[1:]):
        steps += ["input motionevent MOVE %d %d" % (x0 + (x1 - x0) * i / 4, y0 + (y1 - y0) * i / 4) for i in range(1, 5)]
    adb("shell", "; ".join(steps + ["input motionevent UP %d %d" % path[-1]]))
    time.sleep(2)
    print("swiped: %r (sent %r)" % (line(), sent()))
    shot("4-swiped")
    float_it()
    if APP in adb("logcat", "-d", "-b", "crash"):
        fail("it crashed")
    print("All is well.")


if __name__ == "__main__":
    APK, SHOTS = sys.argv[1:]
    os.makedirs(SHOTS, exist_ok=True)
    main()
