"""Scripted business-user walkthrough: real screenshots + screen recording with caption timings.

Runs against the isolated demo API (127.0.0.1:8082). Uses a dummy placeholder number.
The simulated payment is settled with a signed demo webhook event while the (unreachable) checkout
page is open; the Chrome checkout page itself is never screenshotted or recorded.
"""
import re
import time

import adbdrive as d
import capture_common as c
import seed_businesses as b
import seed_demo as s

PHONE = "6000000301"
FULL = "+91" + PHONE
NAME = "Sharma Constructions"
F = "Business_User"
rec = c.Recorder("Business_User_Demo")


def step(label, fn):
    try:
        return fn()
    except Exception as exc:
        print(f"  !! step '{label}' failed: {str(exc)[:240]}")
        return None


def roll():
    if time.time() - rec.t0 > 150:
        rec.stop()
        rec.start()


def allow_location_if_asked():
    if d.wait_for("While using the app", timeout=6):
        c.snap(F, "09_location_permission", "Android location permission dialog", ["While using the app"])
        d.tap("While using the app", wait=4)
        return True
    return False


def open_card(name):
    """The card node spans the whole card; its View Details button sits ~346 px below the card top."""
    hit = d.find(f"View Details, {name}")
    if not hit:
        raise RuntimeError(f"card not found: {name}")
    d.tap_xy(540, hit[2][1] + 346)
    time.sleep(3.5)


def open_results():
    d.tap("Find Workers", exact=True, index=0, wait=4)
    d.wait_for("Workers Found", timeout=12)


def open_details_of_second_card():
    d.swipe(540, 1500, 540, 500, 600, 1.2)
    d.tap_xy(540, 1095)
    time.sleep(3.5)


def go_to_home_tab():
    for _ in range(5):
        labels = d.visible_labels()
        if any("What work do you need" in l for l in labels):
            return
        d.key(4, 1.3)
    d.tap("Find Workers", exact=True, index=0, wait=2)


def pay_in_checkout(amount):
    """Open the plan's Subscribe (opens a placeholder checkout page in the browser) and settle it
    with the signed demo event while it is open. Recording is paused while the browser is in front."""
    rec.stop()
    d.tap("Subscribe", exact=True, index=0, wait=4)
    m = re.search(r"checkout/([0-9a-f-]{36})", " ".join(d.visible_labels()))
    if not m:
        raise RuntimeError("checkout order id not found")
    status = b.confirm_payment(m.group(1), amount)
    print("  webhook status", status)
    d.key(4, 0.5)
    d.wait_for("Contact ", timeout=8)
    c.snap(F, "23_payment_confirmed", "Back on Worker Details after the simulated payment was confirmed (subscription now active)", settle=0.0)
    rec.start()


def main():
    c.demo_bar()
    c.set_gps(12.9716, 77.5946)
    d.adb("shell", "settings", "put", "system", "show_touches", "1")
    d.adb("shell", "pm", "grant", d.PKG, "android.permission.ACCESS_FINE_LOCATION", check=False)
    d.adb("shell", "pm", "revoke", d.PKG, "android.permission.ACCESS_FINE_LOCATION", check=False)

    rec.start()
    d.launch(clear=True)
    time.sleep(4)
    rec.cap("Launch the app - choose a language")
    c.snap(F, "01_language_selection", "Language selection", ["Choose your language"])
    d.tap("Continue", exact=True, wait=2.5)

    rec.cap("Choose a role - 'I Need Workers'")
    c.snap(F, "02_role_selection", "Role selection screen", ["What do you want to do"])
    d.tap("I Need Workers", wait=2.5)

    rec.cap("Enter a mobile number (dummy number)")
    time.sleep(1.5)
    d.hide_keyboard()
    c.snap(F, "03_phone_entry", "Mobile number entry", ["Enter Your Mobile Number"])
    d.tap_field(0)
    d.type_text(PHONE)
    d.hide_keyboard()
    c.snap(F, "04_phone_entered", "Valid dummy mobile number entered")
    d.tap("Continue", exact=True, wait=2.5)

    rec.cap("One-time code (development console provider - no real SMS)")
    time.sleep(1.5)
    d.hide_keyboard()
    c.snap(F, "05_otp_entry", "One-time code entry", ["Enter the Code"])
    d.tap("_", exact=True, index=0, wait=1)
    code = s.latest_code(FULL)
    d.type_text(code, wait=4)

    rec.cap("Create the business profile")
    d.wait_for("Business Name", timeout=15)
    time.sleep(1.0)
    d.hide_keyboard()
    c.snap(F, "06_business_name_entry", "Business name entry (new business)", ["Business Name"])
    d.tap_field(0)
    d.type_text(NAME)
    d.hide_keyboard()
    c.snap(F, "07_business_name_entered", "Business name entered")
    d.tap("Continue", exact=True, wait=3)

    rec.cap("Optional profile photo - skipped")
    c.snap(F, "08_photo_prompt", "Add a profile photo prompt (optional)", ["Skip for Now"])
    d.tap("Skip for Now", wait=3.5)

    rec.cap("Business home - location and skills")
    allow_location_if_asked()
    d.wait_for("What work do you need", timeout=12)
    time.sleep(2)
    c.snap(F, "10_home", "Business home: search location, nearby map area and skill choices", ["What work do you need"])

    d.tap("Search location", wait=2.5)
    rec.cap("Search by area name")
    c.snap(F, "11_area_sheet", "Which area? bottom sheet", ["Which area?"])
    d.tap_field(0)
    d.type_text("Indiranagar", wait=2.5)
    d.hide_keyboard()
    c.snap(F, "12_area_entered", "Area name typed in the sheet")
    d.tap("Show workers", wait=4)
    c.snap(F, "13_home_area_selected", "Home with the chosen area")
    d.tap("My location", exact=True, wait=4)
    rec.cap("Use the device location")
    c.snap(F, "14_home_my_location", "Home using the device location (My location)")

    rec.cap("Select more than one skill")
    d.tap("Electrician", wait=0.9)
    d.tap("Plumber", wait=0.9)
    c.snap(F, "15_skills_selected", "Two skills selected (Electrician, Plumber)", ["2 Skills Selected"])
    roll()
    d.tap("Find Workers", exact=True, index=0, wait=0.3)
    c.snap(F, "16_searching", "Search in progress / results loading", settle=0.1)
    d.wait_for("Workers Found", timeout=12)
    time.sleep(1.0)
    rec.cap("Nearby workers, with distance ranges")
    c.snap(F, "17_results", "Nearby workers found", ["Workers Found"])
    d.swipe(540, 1500, 540, 500, 600, 1.2)
    c.snap(F, "18_results_expanded", "Results list expanded")
    open_card("Ravi Kumar")
    rec.cap("Worker details")
    c.snap(F, "19_worker_details", "Worker details", ["Worker Details"])

    d.tap("Contact ", wait=3)
    rec.cap("Contacting needs an active plan")
    c.snap(F, "20_choose_plan", "Choose Your Plan (no active subscription)", ["Choose Your Plan"])

    # Cancelled payment first: going back from the placeholder checkout cancels the order.
    rec.stop()
    d.tap("Subscribe", exact=True, index=0, wait=4)
    d.key(4, 4)
    rec.start()
    rec.cap("Back from checkout without paying - the app waits for confirmation")
    d.wait_for("Stop waiting", timeout=10)
    c.snap(F, "21_payment_pending", "Payment pending screen (Check Again / Stop waiting)", ["Payment pending"], settle=0.3)
    d.tap("Stop waiting", wait=1.0)
    rec.cap("Stopping the wait cancels the order")
    c.snap(F, "22_payment_cancelled", "Payment cancelled message", ["Payment cancelled"], settle=0.1)

    pay_in_checkout(199)
    rec.cap("Simulated payment settled - subscription active")
    time.sleep(2)
    if d.find("Choose Your Plan"):
        d.key(4, 2)
    rec.cap("Contact a worker with an active plan")
    d.tap("Contact ", wait=3)
    c.snap(F, "24_worker_contact", "Worker contact dialog with dummy number (Call Now not pressed)", ["Worker contact"])
    d.tap("Close", exact=True, wait=1.5)
    roll()

    go_to_home_tab()
    # A worker who does not share their number
    c.set_gps(13.0200, 77.6400)
    time.sleep(1)
    d.tap("My location", exact=True, wait=4)
    rec.cap("A worker who keeps their number private")
    # With skills still selected, "My location" searches straight away.
    if not d.wait_for("Workers Found", timeout=6):
        open_results()
    c.snap(F, "25_results_kalyan_nagar", "Results near a second dummy location")
    d.swipe(540, 1500, 540, 500, 600, 1.2)
    open_card("Manjunath Rao")
    c.snap(F, "26_worker_private_details", "Worker who does not share their number - details")
    step("contact_private", lambda: (d.tap("Contact ", wait=3), c.snap(F, "27_contact_private_worker", "Contact attempt for a worker who keeps the number private")))
    if d.find("Close", exact=True):
        d.tap("Close", exact=True, wait=1.2)
    c.set_gps(12.9716, 77.5946)

    go_to_home_tab()
    d.tap("Subscription", exact=True, wait=3)
    rec.cap("Subscription tab")
    c.snap(F, "28_subscription_tab", "Subscription tab with an active plan", ["Subscription active"])

    d.tap("Profile", exact=True, wait=3)
    rec.cap("Business profile")
    c.snap(F, "29_profile_top", "Business profile (top)", ["Edit Profile"])
    d.swipe(540, 1500, 540, 500, 500, 1.0)
    c.snap(F, "30_profile_middle", "Business profile (subscription and business details)")
    d.swipe(540, 1500, 540, 400, 500, 1.0)
    c.snap(F, "31_profile_bottom", "Business profile (privacy, help, logout)", ["Logout"])

    step("help", lambda: (d.tap("Help & Support", wait=2.5), c.snap(F, "32_help_support", "Help and Support"), d.key(4, 1.5)))
    step("privacy", lambda: (d.tap("Manage Privacy & Consent", wait=2.5), c.snap(F, "33_privacy_consent", "Privacy and consent"), d.key(4, 1.5)))
    step("delete", lambda: (d.tap("Delete Account", wait=2.5), c.snap(F, "34_delete_account", "Delete Account information screen (not confirmed)"), d.key(4, 1.5)))

    d.tap("Logout", exact=True, index=0, wait=2)
    rec.cap("Log out")
    c.snap(F, "35_logout_confirm", "Logout confirmation dialog", ["Log out?"])
    d.tap("Logout", exact=True, index=0, wait=3)
    c.snap(F, "36_after_logout", "Role selection after logout")
    rec.stop()
    print("business run complete; parts:", len(rec.parts))


if __name__ == "__main__":
    main()
