import os, re, sys, time
import phone_check as p
APK, p.SHOTS = sys.argv[1], "shots"
os.makedirs("shots", exist_ok=True)
p.adb("install", "-r", APK); p.adb("logcat", "-G", "16M"); p.adb("logcat", "-c")
p.adb("shell", "settings put secure show_ime_with_hard_keyboard 1")
p.adb("shell", "am start -W -n %s/.MainActivity" % p.APP)
time.sleep(15)
for turn in range(12):
    p.adb("logcat", "-c")
    p.tap((540, 260))
    time.sleep(6)
    kind = re.findall(r"PHONE TYPE (\w+)", p.adb("logcat", "-d", "-v", "raw", "-s", "flutter"))
    print("=====", turn, kind, re.findall(r"inputType=\S+", p.adb("shell", "dumpsys input_method"))[:2], flush=True)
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
    word("hel")
    time.sleep(1.5)
    print("offered:", [n for n, x, y in p.nodes() if y < keys["h"][1] - 250 and n], flush=True)
    if turn < 6:
        p.shot(kind[-1])
    word("lo\r")
    for text in ("hello world\x7f \r", "hello worl \r", "teh \r", "recieve \r", "strucutre \r", "ssh pyton \r", "git comit \r", "thsi. \r"):
        p.adb("logcat", "-c")
        word(text)
        time.sleep(0.6)
        got = p.sent()
        print("%-8s %r -> %r" % ("same" if got == text else "CHANGED", text, got), flush=True)
    p.adb("logcat", "-c")
    path = [keys[c] for c in "world"]
    steps = ["input motionevent DOWN %d %d" % path[0]]
    for (x0, y0), (x1, y1) in zip(path, path[1:]):
        steps += ["input motionevent MOVE %d %d" % (x0 + (x1 - x0) * i / 4, y0 + (y1 - y0) * i / 4) for i in range(1, 5)]
    p.adb("shell", "; ".join(steps + ["input motionevent UP %d %d" % path[-1]]))
    time.sleep(2)
    print("swiped: %r" % p.sent(), flush=True)
