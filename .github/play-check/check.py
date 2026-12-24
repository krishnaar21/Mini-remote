"""python3 check.py <apk> <folder> <reviewer code> [checks to run, by name]

Uses the shrunk Play build on an emulator like a person would: adds four pretend TVs (tvs.py),
presses keys, opens the unlock sheet and the reviewer page. Fails if any of it doesn't work.
"""
import os, re, subprocess, sys, time, traceback
import xml.etree.ElementTree as ET

APK, OUT, CODE = sys.argv[1], sys.argv[2], sys.argv[3]
HERE = os.path.dirname(os.path.abspath(__file__))
PKG = "com.krishna.miniremote"
os.makedirs(OUT, exist_ok=True)
shots = 0


def adb(*a, t=60):
    try: return subprocess.run(["adb", *a], capture_output=True, timeout=t).stdout
    except subprocess.TimeoutExpired: return b""


def shot(name):
    global shots
    shots += 1
    open(f"{OUT}/{shots:02d}-{name}.png", "wb").write(adb("exec-out", "screencap", "-p"))


def nodes():
    adb("shell", "rm", "-f", "/sdcard/ui.xml")
    adb("shell", "uiautomator", "dump", "/sdcard/ui.xml", t=40)
    try: found = list(ET.fromstring(adb("exec-out", "cat", "/sdcard/ui.xml")).iter("node"))
    except ET.ParseError: return []
    # A slow emulator can say its own home screen isn't responding, which covers the app.
    # If it is ever Mini Remote that hangs, leave the message up so the check fails.
    texts = [n.get("text") or "" for n in found]
    if any(t.endswith("isn't responding") and not t.startswith("Mini Remote") for t in texts):
        tap(next(n for n in found if n.get("text") == "Wait"))
        return []
    return found


def find(*want, prefix=False):
    for n in nodes():
        for s in (n.get("text"), n.get("content-desc")):
            if s and (s in want or prefix and s.startswith(want)): return n
    return None


def wait(*want, secs=60, prefix=False):
    end = time.time() + secs
    while time.time() < end:
        n = find(*want, prefix=prefix)
        if n is not None: return n
        time.sleep(1)
    raise AssertionError(f"never saw {want}")


def tap(n):
    x1, y1, x2, y2 = map(int, re.findall(r"\d+", n.get("bounds")))
    adb("shell", "input", "tap", str((x1 + x2) // 2), str((y1 + y2) // 2))
    time.sleep(1.5)


def press(*want, **k): tap(wait(*want, **k))


def scroll_to(text):
    for _ in range(8):
        n = find(text)
        if n is not None: return tap(n)
        adb("shell", "input", "swipe", "540", "1700", "540", "900", "400"); time.sleep(1.5)
    raise AssertionError(f"never saw {text}")


def field(text):
    n = next(n for n in nodes() if n.get("class") == "android.widget.EditText")
    tap(n); adb("shell", "input", "text", text); time.sleep(1)


def heard(brand, want, secs=30):
    end = time.time() + secs
    while time.time() < end:
        try: lines = open(f"{OUT}/{brand}.log").read().splitlines()
        except FileNotFoundError: lines = []
        if want in lines: return
        time.sleep(1)
    raise AssertionError(f"{brand} never got: {want}; it got {lines}")


def open_app():
    adb("shell", "am", "force-stop", PKG)
    adb("shell", "am", "start", "-W", "-n", f"{PKG}/.IconPebble")
    time.sleep(6)


def fresh():
    adb("shell", "pm", "clear", PKG)
    adb("shell", "pm", "grant", PKG, "android.permission.POST_NOTIFICATIONS")
    open_app()
    press("Skip"); press("Skip tour")


def tv(brand, connected, keys):
    p = subprocess.Popen([sys.executable, f"{HERE}/tvs.py", brand, OUT])
    try:
        heard(brand, "ready")
        fresh()
        press("Choose a TV"); press("Add a TV"); press("Continue"); press("Enter IP", secs=90)
        field("10.0.2.2"); adb("shell", "input", "keyevent", "66")
        if brand == "android_tv":
            wait("Type the code on the TV.", secs=60)
            field(open(f"{OUT}/code").read().strip()); shot("android_tv-code"); press("Connect", "Pair", "Continue")
            heard(brand, "paired True")
        heard(brand, connected, 60)
        # A TV that answers at once leaves the "is ready" page up until Done.
        n = wait("OK", "Done")
        if n.get("text") == "Done": tap(n); wait("OK")
        shot(f"{brand}-connected")
        press("OK"); heard(brand, keys[0]); press("Up"); heard(brand, keys[1])
        # Closed and opened again: the saved TV, its token and its certificate must all still load.
        os.rename(f"{OUT}/{brand}.log", f"{OUT}/{brand}-first.log")
        open_app(); press("OK"); heard(brand, keys[0])
        if brand in ("samsung", "lg"): heard(brand, "connect token")
        shot(f"{brand}-again")
    finally:
        p.kill(); p.wait()


def settings():
    press("Choose a TV", "TV: ", prefix=True); press("Settings")


def buying():
    fresh(); settings(); shot("settings"); press("Unlock more")
    wait("Basic"); time.sleep(4); shot("unlock"); press("Unlock Basic", prefix=True)
    # No Google account here, so the shop must say so. That answer comes from Google Play itself.
    wait("Google Play isn't available", "Couldn't reach Google Play", "Google Play couldn't", "Google Play can't", prefix=True)
    shot("unlock-answer")


def reviewer():
    fresh(); settings(); scroll_to("About"); press("Reviewer access")
    field("WRONG"); press("Open everything"); wait("That code doesn't match. Check it and try again.")
    adb("shell", "input", "keyevent", "123")
    for _ in range(5): adb("shell", "input", "keyevent", "67")
    field(CODE); press("Open everything"); time.sleep(2); shot("reviewer-in")
    for _ in range(8):
        if find("Mini Remote Full") is not None: return
        adb("shell", "input", "swipe", "540", "900", "540", "1700", "400"); time.sleep(1.5)
    raise AssertionError("the code didn't open everything")


def privacy():
    fresh(); settings(); scroll_to("Privacy & data"); time.sleep(3); shot("privacy")
    text = " ".join(n.get("text") or "" for n in nodes())
    assert len(text) > 400, f"the policy looks empty: {text}"


def more():
    """The More sheet, with quick access at its top."""
    press("More: ", prefix=True)
    return wait("QUICK ACCESS")


def box(n): return [int(x) for x in re.findall(r"\d+", n.get("bounds"))]


def logos():
    """The two app logos that ship inside the app (shrinking must not drop them)."""
    fresh()
    # With no TV yet, the app opens the TV sheet by itself.
    if find("Close") is not None: press("Close")
    under = box(more())[3]
    # The first empty place: a button with no words on it.
    spots = [n for n in nodes() if n.get("clickable") == "true" and not n.get("text") and not n.get("content-desc") and box(n)[1] >= under]
    tap(spots[0]); wait("Add to quick access"); shot("apps")
    scroll_to("JioHotstar"); scroll_to("SonyLIV"); time.sleep(1); shot("apps-picked")
    adb("shell", "input", "keyevent", "4"); time.sleep(2)
    more(); wait("JioHotstar"); wait("SonyLIV"); time.sleep(2); shot("logos")


def crashes():
    t = adb("logcat", "-d", "-b", "crash").decode(errors="replace")
    open(f"{OUT}/crash.txt", "w").write(t)
    assert PKG not in t, "the app crashed, see crash.txt"


adb("wait-for-device", t=200)
adb("uninstall", PKG)
subprocess.run(["adb", "install", "-r", APK], check=True, timeout=300)
adb("shell", "settings", "put", "global", "hide_error_dialogs", "1")
adb("logcat", "-c")
checks = {
    "Roku": lambda: tv("roku", "ready", ["key /keypress/Select", "key /keypress/Up"]),
    "Samsung": lambda: tv("samsung", "connect new", ["key KEY_ENTER", "key KEY_UP"]),
    "LG": lambda: tv("lg", "connect new", ["key type:button name:ENTER", "key type:button name:UP"]),
    "Android TV": lambda: tv("android_tv", "connect com.krishna.miniremote", ["key 23", "key 19"]),
    "Unlock sheet": buying,
    "Reviewer page": reviewer,
    "Privacy policy": privacy,
    "App logos": logos,
    "No crashes": crashes,
}
bad = 0
with open(f"{OUT}/result.txt", "w") as r:
    for name, run in checks.items():
        if len(sys.argv) > 4 and name not in sys.argv[4:]: continue
        try: run(); line = f"PASS {name}"
        except Exception as e:
            bad += 1
            line = f"FAIL {name}: {e}\n{traceback.format_exc()}"
            shot("fail-" + name.replace(" ", "-"))
            line += "on screen: " + str([n.get("text") or n.get("content-desc") for n in nodes() if n.get("text") or n.get("content-desc")])
        print(line, flush=True); print(line, file=r, flush=True)
sys.exit(1 if bad else 0)
