"""Shared helpers for the scripted mobile capture (screenshots + screenrecord)."""
import json
import os
import subprocess
import time

import adbdrive as d

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
SHOTS = os.path.join(ROOT, "Screenshots")
WORK = os.path.join(ROOT, "tools", "_work")
os.makedirs(WORK, exist_ok=True)
MANIFEST = os.path.join(WORK, "manifest.json")


def demo_bar():
    """Clean, neutral status bar (fixed clock, full battery, no notifications)."""
    base = ["shell", "am", "broadcast", "-a", "com.android.systemui.demo"]
    d.adb("shell", "settings", "put", "global", "sysui_demo_allowed", "1", check=False)
    # Emulator has a host keyboard attached: with value 0 Gboard draws a floating toolbar over the app.
    # Value 1 + restarting Gboard makes it re-read the setting and draw nothing over the screenshots.
    d.adb("shell", "settings", "put", "secure", "show_ime_with_hard_keyboard", "1", check=False)
    d.adb("shell", "am", "force-stop", "com.google.android.inputmethod.latin", check=False)
    for extra in (
        ["-e", "command", "enter"],
        ["-e", "command", "clock", "-e", "hhmm", "0930"],
        ["-e", "command", "battery", "-e", "level", "100", "-e", "plugged", "false"],
        ["-e", "command", "network", "-e", "wifi", "show", "-e", "level", "4", "-e", "fully", "true"],
        ["-e", "command", "network", "-e", "mobile", "show", "-e", "datatype", "lte", "-e", "level", "4", "-e", "fully", "true"],
        ["-e", "command", "notifications", "-e", "visible", "false"],
    ):
        d.adb(*base, *extra, check=False)


def set_gps(lat, lng):
    d.adb("emu", "geo", "fix", str(lng), str(lat), check=False)


def load_manifest():
    if os.path.exists(MANIFEST):
        with open(MANIFEST) as f:
            return json.load(f)
    return {}


def strip_border(path, margin=6):
    """While `screenrecord` runs, Android paints a thin green frame around the display.
    Remove it from still images by cropping the frame and scaling back to the original size."""
    from PIL import Image

    im = Image.open(path).convert("RGB")
    r, g, b = im.getpixel((0, im.height // 2))
    if g > 180 and r < 200 and b < 90:
        im = im.crop((margin, margin, im.width - margin, im.height - margin)).resize((1080, 1920), Image.LANCZOS)
        im.save(path)


def snap(folder, name, desc, check=None, settle=0.8):
    """Real screencap saved to Screenshots/<folder>/<name>.png and logged in the manifest."""
    out_dir = os.path.join(SHOTS, folder)
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, name + ".png")
    d.shot(path, settle=settle)
    strip_border(path)
    labels = d.visible_labels()
    if check:
        missing = [c for c in check if not any(c.lower() in l.lower() for l in labels)]
        if missing:
            print(f"  !! {name}: expected text not visible: {missing}; saw {labels[:12]}")
    m = load_manifest()
    m[f"{folder}/{name}.png"] = {"description": desc, "labels": labels[:40]}
    with open(MANIFEST, "w") as f:
        json.dump(m, f, indent=1, ensure_ascii=False)
    print(f"  shot {folder}/{name}.png  ({desc})")
    return path


class Recorder:
    """Chains adb screenrecord parts and logs captions relative to the part start."""

    def __init__(self, video):
        self.video = video
        self.parts = []
        self.proc = None
        self.t0 = None
        self.caps = None
        self.n = 0

    def start(self):
        self.n += 1
        remote = f"/sdcard/rec_{self.video}_{self.n}.mp4"
        self.remote = remote
        self.proc = subprocess.Popen(
            ["adb", "shell", "screenrecord", "--bit-rate", "8000000", "--time-limit", "175", remote],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        time.sleep(1.2)
        self.t0 = time.time()
        self.caps = []

    def cap(self, text):
        self.caps.append((round(time.time() - self.t0, 2), text))

    def stop(self):
        if not self.proc:
            return
        end = time.time() - self.t0
        d.adb("shell", "pkill", "-INT", "screenrecord", check=False)
        self.proc.wait(timeout=30)
        time.sleep(1.5)
        local = os.path.join(WORK, f"{self.video}_{self.n}.mp4")
        d.adb("pull", self.remote, local)
        d.adb("shell", "rm", self.remote, check=False)
        self.parts.append({"file": local, "duration": round(end, 2), "caps": self.caps})
        self.proc = None
        with open(os.path.join(WORK, f"{self.video}.parts.json"), "w") as f:
            json.dump(self.parts, f, indent=1, ensure_ascii=False)
