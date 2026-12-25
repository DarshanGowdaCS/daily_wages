"""Scripted worker walkthrough: real screenshots + a screen recording with caption timings.

Runs against the isolated demo API (127.0.0.1:8082). Uses a dummy placeholder number.
"""
import re
import sys
import time

import adbdrive as d
import capture_common as c
import seed_demo as s

PHONE = "6000000101"
FULL = "+91" + PHONE
NAME = "Mohan Das"
F = "Worker"
rec = c.Recorder("Worker_Demo")


def step(label, fn):
    try:
        return fn()
    except Exception as exc:  # keep going: a missed optional screen must not abort the run
        print(f"  !! step '{label}' failed: {str(exc)[:200]}")
        return None


def clear_field(n=16):
    d.key(123, 0.2)  # MOVE_END
    for _ in range(n):
        d.adb("shell", "input", "keyevent", "67")
    time.sleep(0.5)


def roll():
    if time.time() - rec.t0 > 150:
        rec.stop()
        rec.start()


def scroll_down():
    d.swipe(540, 1500, 540, 500, 500, 1.0)


def back_to_profile_top():
    for _ in range(4):
        if d.find("Change Mobile Number") or d.find("Edit Profile", exact=True):
            break
        d.key(4, 1.2)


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
    c.snap(F, "01_language_selection", "Language selection (English pre-selected)", ["Choose your language"])
    step("hindi", lambda: (d.tap("हिन्दी", wait=1.5), c.snap(F, "02_language_hindi_selected", "Hindi selected on the language screen"), d.tap("English", exact=True, wait=1.2)))
    d.tap("Continue", exact=True, wait=2.5)

    rec.cap("Choose a role - 'I Want to Work'")
    c.snap(F, "03_role_selection", "Role selection screen", ["What do you want to do"])
    d.tap("I Want to Work", wait=2.5)

    rec.cap("Enter a mobile number (dummy number)")
    time.sleep(1.5)
    d.hide_keyboard()
    c.snap(F, "04_phone_entry", "Mobile number entry", ["Enter Your Mobile Number"])
    d.tap_field(0)
    d.type_text("12345")
    d.hide_keyboard()
    step("invalid", lambda: (d.tap("Continue", exact=True, wait=1.5), c.snap(F, "05_phone_validation_error", "Too-short mobile number (12345) entered and Continue pressed")))
    d.tap_field(0)
    clear_field()
    d.type_text(PHONE)
    d.hide_keyboard()
    c.snap(F, "06_phone_entered", "Valid dummy mobile number entered")
    d.tap("Continue", exact=True, wait=2.5)

    rec.cap("One-time code (development console provider - no real SMS)")
    time.sleep(1.5)
    d.hide_keyboard()
    c.snap(F, "07_otp_entry", "One-time code entry", ["Enter the Code"])
    d.tap("_", exact=True, index=0, wait=1)
    d.type_text("000000", wait=3)
    step("wrongotp", lambda: (d.hide_keyboard(), c.snap(F, "08_otp_wrong_code", "Feedback after a wrong code")))
    code = s.latest_code(FULL)
    d.tap("_", exact=True, index=0, wait=1)
    d.type_text(code, wait=4)

    rec.cap("Create the profile - name")
    d.wait_for("What's Your Name", timeout=15)
    time.sleep(1.0)
    d.hide_keyboard()
    c.snap(F, "09_name_entry", "Name entry (new worker)")
    d.tap_field(0)
    d.type_text(NAME)
    d.hide_keyboard()
    c.snap(F, "10_name_entered", "Name entered")
    d.tap("Continue", exact=True, wait=3)

    rec.cap("Profile photo (placeholder image, not a real person)")
    c.snap(F, "11_photo_prompt", "Add a profile photo prompt", ["Add Your Photo"])
    d.adb("shell", "ls", "/sdcard/Pictures/mohan_das.jpg")
    d.tap("Choose from Gallery", wait=2.5)
    rec.stop()  # the system picker is not recorded or captured
    d.tap(r"[A-Z][a-z]{2} \d{1,2}, \d{4}", wait=3)
    rec.start()
    rec.cap("Crop and preview the photo")
    c.snap(F, "12_photo_crop", "Crop the selected photo", ["Crop"])
    d.tap("Crop", exact=True, wait=3)
    c.snap(F, "13_photo_preview", "Photo preview with Save / Cancel", ["Save"])
    d.tap("Save", exact=True, wait=3.5)
    c.snap(F, "14_photo_saved", "Photo saved")
    d.tap("Continue", exact=True, wait=3)

    rec.cap("Location permission (system dialog)")
    c.snap(F, "15_location_permission", "Android location permission dialog", ["While using the app"])
    d.tap("While using the app", wait=4)

    rec.cap("Worker home - availability and skills")
    c.snap(F, "16_home_empty_skills", "Worker home with no skills yet (empty state)", ["My Skills"])
    d.tap("Add skills", wait=2.5)
    rec.cap("Select skills")
    c.snap(F, "17_skills_list", "Select Your Skills", ["Select Your Skills"])
    d.tap("Electrician", wait=1.0)
    d.tap("Plumber", wait=1.0)
    c.snap(F, "18_skills_selected", "Two skills selected")
    d.tap("Save Skills", wait=3)
    roll()
    c.snap(F, "19_home_with_skills", "Worker home with saved skills (not available yet)")

    rec.cap("Toggle availability: Available for Work")
    d.tap("Not Available", wait=2.5)
    c.snap(F, "20_home_available", "Availability switched on", ["Available"])
    roll()

    rec.cap("Profile")
    d.tap("Profile", exact=True, wait=2.5)
    c.snap(F, "21_profile_top", "Worker profile (top)", ["Edit Profile"])
    scroll_down()
    c.snap(F, "22_profile_bottom", "Worker profile (privacy, help, logout)", ["Logout"])

    rec.cap("Edit profile")
    d.swipe(540, 600, 540, 1500, 500, 1.0)
    d.tap("Edit Profile", exact=True, index=0, wait=2.5)
    c.snap(F, "23_edit_profile", "Edit Profile details", ["Personal Information"])
    d.key(4, 1.5)
    roll()

    rec.cap("Change language")
    d.tap("Change Language", wait=2.5)
    c.snap(F, "24_change_language", "Change Language (8 languages listed)", ["Change Language"])
    d.key(4, 1.5)

    step("changephone", lambda: (d.tap("Change Mobile Number", wait=2.5), c.snap(F, "25_change_mobile_number", "Change Mobile Number (not completed)"), d.key(4, 1.5)))
    scroll_down()
    for label, name, desc in [
        ("Privacy Policy", "26_privacy_policy", "Privacy Policy text"),
        ("Manage Privacy & Consent", "27_privacy_consent", "Privacy and consent controls (phone sharing toggle)"),
        ("Help & Support", "28_help_support", "Help and Support"),
    ]:
        rec.cap(label)
        step(label, lambda: (d.tap(label, wait=2.5), c.snap(F, name, desc), d.key(4, 1.5)))
    rec.cap("Delete account screen (not submitted)")
    step("delete", lambda: (d.tap("Delete Account", wait=2.5), c.snap(F, "29_delete_account", "Delete Account information screen (not confirmed)"), d.key(4, 1.5)))
    roll()

    rec.cap("Logout")
    d.tap("Logout", exact=True, wait=2)
    c.snap(F, "30_logout_confirm", "Logout confirmation dialog", ["Log out?"])
    d.tap("Logout", exact=True, index=0, wait=3)
    c.snap(F, "31_after_logout", "Role selection after logout")
    time.sleep(2)
    rec.stop()
    d.adb("shell", "settings", "put", "system", "show_touches", "0")
    print("worker run complete; parts:", len(rec.parts))


if __name__ == "__main__":
    main()
