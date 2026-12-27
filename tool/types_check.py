import os, re, sys, time
import phone_check as p
APK, p.SHOTS = sys.argv[1], "shots"
os.makedirs("shots", exist_ok=True)
p.adb("install", "-r", APK); p.adb("logcat", "-G", "16M"); p.adb("logcat", "-c")
p.adb("shell", "settings put secure show_ime_with_hard_keyboard 1")
p.adb("shell", "am start -W -n %s/.MainActivity" % p.APP)
time.sleep(15)
def swipe(keys, text):
    path = [keys[c] for c in text]
    steps = ["input motionevent DOWN %d %d" % path[0]]
    for (x0, y0), (x1, y1) in zip(path, path[1:]):
        steps += ["input motionevent MOVE %d %d" % (x0 + (x1 - x0) * i / 4, y0 + (y1 - y0) * i / 4) for i in range(1, 5)]
    p.adb("shell", "; ".join(steps + ["input motionevent UP %d %d" % path[-1]]))
    time.sleep(1.5)


for turn in range(14):
    p.adb("shell", "am force-stop com.google.android.inputmethod.latin")
    time.sleep(3)
    p.adb("logcat", "-c")
    p.tap((540, 260))
    time.sleep(8)
    kind = re.findall(r"PHONE TYPE (.+)", p.adb("logcat", "-d", "-v", "raw", "-s", "flutter"))
    print("=====", turn, kind, flush=True)
    seen = p.nodes()
    keys = {n.lower(): (x, y) for n, x, y in seen if len(n) == 1}
    def named(pattern):
        return next(((x, y) for n, x, y in seen if re.fullmatch(pattern, n, re.I)), None)
    keys["\x7f"], keys[" "], keys["\r"] = named("delete|backspace"), named("space.*"), named("enter|return|go|done|next|search|send")
    if not set("helowrd \r") <= {k for k, v in keys.items() if v}:
        print("keys missing:", [n for n, _, _ in seen], flush=True)
        continue
    def word(text):
        for c in text:
            p.tap(keys[c])
    def report(what):
        time.sleep(1)
        print("%s: %r" % (what, p.sent()), flush=True)
        p.adb("logcat", "-c")
    p.adb("logcat", "-c")
    for part, whole in (("hel", "hello"), ("wor", "world")):
        word(part)
        time.sleep(1.5)
        offered = [(n, x, y) for n, x, y in p.nodes() if y < keys["h"][1] - 250 and n and "eature" not in n and "oice" not in n]
        print("offered:", [n for n, _, _ in offered], flush=True)
        hit = [(x, y) for n, x, y in offered if n.strip() == whole]
        if hit:
            p.tap(hit[0])
            time.sleep(0.5)
    report("picked")
    word("\r")
    report("enter")
    swipe(keys, "helo")
    swipe(keys, "world")
    report("swiped twice")
    word("\r")
    word("\x7f\x7f\x7f")
    report("3 x backspace on an empty line")
    word("do  we")
    report("two spaces")
    word("\r")
    word("teh worl lo.we \r")
    report("teh worl lo.we")
