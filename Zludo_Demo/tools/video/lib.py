import subprocess, time, json, re, sys
sys.path.insert(0, "/tmp")
from tap import nodes, tap as _tap, show

SH = lambda c: subprocess.run(c, shell=True, capture_output=True, text=True).stdout


class Rec:
    def __init__(self, name):
        self.name, self.caps, self.t0 = name, [], None

    def start(self):
        SH("adb shell rm -f /sdcard/rec.mp4")
        self.p = subprocess.Popen(
            "adb shell screenrecord --size 720x1280 --bit-rate 6000000 /sdcard/rec.mp4",
            shell=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(1.2)
        self.t0 = time.time()

    def cap(self, text, hold=0.0):
        self.caps.append((round(time.time() - self.t0, 2), text))
        if hold: time.sleep(hold)

    def stop(self):
        self.end = round(time.time() - self.t0, 2)
        time.sleep(1.0)
        SH("adb shell pkill -2 screenrecord")
        time.sleep(2.5)
        SH(f"adb pull /sdcard/rec.mp4 /tmp/demo/{self.name}.mp4")
        json.dump({"caps": self.caps, "end": self.end}, open(f"/tmp/demo/{self.name}.json", "w"), ensure_ascii=False)


def shot(name):
    open(f"/Users/tkm09082/Learning_buddy/Own_app/Zludo_Demo/Screenshots/{name}.png", "wb").write(
        subprocess.run("adb exec-out screencap -p", shell=True, capture_output=True).stdout)


def tap(label, idx=0, wait=1.6):
    for _ in range(8):
        if _tap(label, idx): break
        time.sleep(0.8)
    time.sleep(wait)


def type_slow(text, delay=0.16):
    parts = []
    for ch in text:
        parts.append(("%s" if ch == " " else ch))
    cmd = "; ".join(f"input text '{p}'; sleep {delay}" for p in parts)
    SH(f"adb shell \"{cmd}\"")


def focus_field():
    e = [b for l, c, b in nodes() if "EditText" in c]
    b = e[0]
    SH(f"adb shell input tap {(b[0]+b[2])//2} {(b[1]+b[3])//2}")
    time.sleep(0.8)


def hide_kb():
    SH("adb shell input keyevent 4"); time.sleep(0.8)


MARK = 0


def mark_log():
    global MARK
    out = SH("cd /Users/tkm09082/Learning_buddy/Own_app && docker compose logs api --no-log-prefix")
    MARK = len(out.splitlines())


def otp_for(phone):
    for _ in range(12):
        out = SH("cd /Users/tkm09082/Learning_buddy/Own_app && docker compose logs api --no-log-prefix")
        new = "\n".join(out.splitlines()[MARK:])
        codes = re.findall(r"code for \+91" + phone + r": (\d+)", new)
        if codes: return codes[-1]
        time.sleep(1)
    raise RuntimeError("no otp")
