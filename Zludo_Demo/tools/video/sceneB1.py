import sys, time
sys.path.insert(0, "/tmp/demo")
from lib import *

PHONE = "9845067890"


def tap_card_button(label, wait=3):
    for _ in range(6):
        hits = [b for l, c, b in nodes() if l == label]
        if hits:
            b = hits[0]
            SH(f"adb shell input tap 540 {min(b[3], 1700) - 100}")
            time.sleep(wait)
            return
        time.sleep(1)


SH("adb shell pm clear com.zludo.app")
SH("adb shell am start -n com.zludo.app/.MainActivity")
time.sleep(6)
r = Rec("sceneB1")
r.start()

r.cap("Sunita runs a hardware shop and needs an electrician. She opens Zludo.", 2.5)
tap("English", wait=1.2); tap("Continue", wait=2)
r.cap("She chooses \u201cI Need Workers\u201d.", 2.5)
shot("11_role_business")
tap("Need Workers", wait=2)
r.cap("She signs in with her mobile number.", 1)
focus_field(); type_slow(PHONE); hide_kb()
mark_log(); time.sleep(0.5); tap("Continue", wait=3)
r.cap("She verifies the one-time code.", 1.5)
code = otp_for(PHONE)
SH("adb shell input tap 540 500"); time.sleep(0.8)
type_slow(code, 0.4)
time.sleep(4)
r.cap("She enters her business name.", 1)
focus_field(); type_slow("Sunita Hardware"); hide_kb()
shot("12_business_name")
time.sleep(1); tap("Continue", wait=3)
r.cap("Photo is optional here too.", 2)
tap("Skip for Now", wait=3.5)
if any("While using the app" in l for l, c, b in nodes()):
    r.cap("She allows location to search near her shop.", 2)
    tap("While using the app", wait=3.5)
r.cap("She picks the skill she needs: Electrician.", 2.5)
shot("13_business_home")
tap("Electrician", wait=1.5)
r.cap("Then taps \u201cFind Workers\u201d.", 1.5)
tap("Find Workers", idx=0, wait=5)
r.cap("Zludo lists available electricians within 5 km.", 3)
shot("14_results")
SH("adb shell input swipe 540 1500 540 700 500"); time.sleep(2)
shot("15_results_scrolled")
r.cap("She finds Ramesh, who is Available and under 1 km away.", 2.5)
tap_card_button("View Details, Ramesh Kumar", wait=3)
shot("16_worker_details")
r.cap("His phone number stays private until she subscribes.", 3)
tap("Contact Ramesh Kumar", wait=3)
shot("17_plans")
r.cap("She chooses the Monthly plan (\u20b9199 for 30 days).", 4)
r.stop()
print(open("/tmp/demo/sceneB1.json").read())
