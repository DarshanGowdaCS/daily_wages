"""Small Android UI driver (adb + uiautomator) used to capture the demo.

It finds elements by visible text or content description, taps their centre and saves
real emulator screenshots. Nothing here fakes UI: every screenshot is `adb screencap`.
"""
import re
import subprocess
import time
import xml.etree.ElementTree as ET

PKG = "com.tkm.ownapp.my_app"


def adb(*args, check=True, binary=False):
    out = subprocess.run(["adb", *args], capture_output=True, check=check)
    return out.stdout if binary else out.stdout.decode("utf-8", "replace")


def launch(clear=False):
    if clear:
        adb("shell", "pm", "clear", PKG)
    adb("shell", "am", "force-stop", PKG)
    adb("shell", "am", "start", "-n", f"{PKG}/.MainActivity")


def dump():
    for _ in range(4):
        adb("shell", "uiautomator", "dump", "/sdcard/ui.xml", check=False)
        xml = adb("shell", "cat", "/sdcard/ui.xml", check=False)
        if "<hierarchy" in xml:
            return ET.fromstring(xml[xml.index("<hierarchy"):])
        time.sleep(0.5)
    raise RuntimeError("no UI dump")


def bounds(node):
    m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", node.get("bounds", ""))
    return tuple(map(int, m.groups())) if m else None


def nodes():
    root = dump()
    for n in root.iter("node"):
        label = " ".join(x for x in (n.get("text"), n.get("content-desc")) if x).strip()
        b = bounds(n)
        if b and b[2] > b[0] and b[3] > b[1]:
            yield label, n, b


def visible_labels():
    return [label for label, _, _ in nodes() if label]


def find(pattern, exact=False, index=0):
    rx = re.compile(pattern if not exact else f"^{re.escape(pattern)}$", re.I | re.S)
    hits = [(label, n, b) for label, n, b in nodes() if rx.search(label)]
    return hits[index] if len(hits) > index else None


def tap_xy(x, y):
    adb("shell", "input", "tap", str(x), str(y))


def tap(pattern, exact=False, index=0, wait=1.0, retries=6):
    for _ in range(retries):
        hit = find(pattern, exact=exact, index=index)
        if hit:
            _, _, b = hit
            tap_xy((b[0] + b[2]) // 2, (b[1] + b[3]) // 2)
            time.sleep(wait)
            return hit[0]
        time.sleep(0.8)
    raise RuntimeError(f"not found: {pattern!r}; visible: {visible_labels()[:25]}")


def type_text(text, wait=0.6):
    adb("shell", "input", "text", text.replace(" ", "%s"))
    time.sleep(wait)


def key(code, wait=0.8):
    adb("shell", "input", "keyevent", str(code))
    time.sleep(wait)


def ime_shown():
    out = adb("shell", "dumpsys", "input_method", check=False)
    return "mInputShown=true" in out


def hide_keyboard():
    # Back closes the soft keyboard first when it is open; it must not navigate when no IME is shown.
    if ime_shown():
        key(4, 0.8)


def swipe(x1, y1, x2, y2, ms=400, wait=0.8):
    adb("shell", "input", "swipe", str(x1), str(y1), str(x2), str(y2), str(ms))
    time.sleep(wait)


def shot(path, settle=0.6):
    time.sleep(settle)
    data = adb("exec-out", "screencap", "-p", binary=True)
    with open(path, "wb") as f:
        f.write(data)
    return path


def wait_for(pattern, timeout=12):
    end = time.time() + timeout
    while time.time() < end:
        if find(pattern):
            return True
        time.sleep(0.7)
    return False


def edit_fields():
    return [(n, bounds(n)) for n in dump().iter("node") if n.get("class") == "android.widget.EditText" and bounds(n)]


def tap_field(index=0, wait=0.6):
    fields = edit_fields()
    if len(fields) <= index:
        raise RuntimeError("no text field")
    b = fields[index][1]
    tap_xy((b[0] + b[2]) // 2, (b[1] + b[3]) // 2)
    time.sleep(wait)
