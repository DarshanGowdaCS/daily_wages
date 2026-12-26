import sys, time
sys.path.insert(0, "/tmp/demo")
from lib import *

def tap_card_button(label, wait=3):
    for _ in range(6):
        hits = [b for l, c, b in nodes() if l == label]
        if hits:
            b = hits[0]
            SH(f"adb shell input tap 540 {min(b[3], 1700) - 100}")
            time.sleep(wait)
            return
        time.sleep(1)

SH("adb shell am force-stop com.zludo.app")
SH("adb shell am start -n com.zludo.app/.MainActivity")
time.sleep(6)
r = Rec("sceneB2")
r.start()
r.cap("The payment is confirmed and her Monthly plan is now active.", 3.5)
tap("Electrician", wait=1.5)
tap("Find Workers", idx=0, wait=5)
SH("adb shell input swipe 540 1500 540 700 500"); time.sleep(2)
r.cap("She opens Ramesh\u2019s profile again.", 1.5)
tap_card_button("View Details, Ramesh Kumar", wait=3)
shot("18_after_payment")
tap("Contact Ramesh Kumar", wait=3)
shot("19_contact")
r.cap("Now Ramesh\u2019s number is unlocked, so she can call him directly.", 5)
for l, c, b in nodes():
    if l.strip(): print(l[:80], b)
r.stop()
print(open("/tmp/demo/sceneB2.json").read())
