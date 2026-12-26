"""Builds Zludo_Presentation.pptx from the screenshots in ../Screenshots."""
from pathlib import Path
from pptx import Presentation
from pptx.dml.color import RGBColor
from pptx.enum.shapes import MSO_SHAPE
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR
from pptx.util import Inches, Pt

ROOT = Path(__file__).resolve().parent.parent
SHOTS = ROOT / "Screenshots"
OUT = ROOT / "Presentation" / "Zludo_Presentation.pptx"
PURPLE = RGBColor(0x4B, 0x24, 0xB0)
LIGHT = RGBColor(0xF4, 0xF0, 0xFF)
INK = RGBColor(0x22, 0x1B, 0x3A)
MUTED = RGBColor(0x6B, 0x62, 0x85)
WHITE = RGBColor(0xFF, 0xFF, 0xFF)

prs = Presentation()
prs.slide_width, prs.slide_height = Inches(13.333), Inches(7.5)
BLANK = prs.slide_layouts[6]


def rect(slide, x, y, w, h, fill, shape=MSO_SHAPE.RECTANGLE):
    s = slide.shapes.add_shape(shape, Inches(x), Inches(y), Inches(w), Inches(h))
    s.fill.solid(); s.fill.fore_color.rgb = fill; s.line.fill.background()
    return s


def text(slide, x, y, w, h, value, size=18, bold=False, color=INK, align=PP_ALIGN.LEFT, anchor=MSO_ANCHOR.TOP):
    tb = slide.shapes.add_textbox(Inches(x), Inches(y), Inches(w), Inches(h))
    tf = tb.text_frame; tf.word_wrap = True; tf.vertical_anchor = anchor
    lines = value if isinstance(value, list) else [value]
    for i, ln in enumerate(lines):
        p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        p.alignment = align
        r = p.add_run(); r.text = ln
        r.font.size = Pt(size); r.font.bold = bold; r.font.color.rgb = color; r.font.name = "Arial"
        p.space_after = Pt(8)
    return tb


def bullets(slide, x, y, w, items, size=20):
    tb = slide.shapes.add_textbox(Inches(x), Inches(y), Inches(w), Inches(4.5))
    tf = tb.text_frame; tf.word_wrap = True
    for i, it in enumerate(items):
        p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        r = p.add_run(); r.text = "\u2022  " + it
        r.font.size = Pt(size); r.font.color.rgb = INK; r.font.name = "Arial"
        p.space_after = Pt(14)


def base(title, subtitle=None):
    s = prs.slides.add_slide(BLANK)
    rect(s, 0, 0, 13.333, 1.25, PURPLE)
    text(s, 0.6, 0.2, 11, 0.7, title, 30, True, WHITE, anchor=MSO_ANCHOR.MIDDLE)
    if subtitle:
        text(s, 0.6, 0.78, 12, 0.4, subtitle, 15, False, RGBColor(0xE4, 0xDA, 0xFF))
    return s


def phone(slide, name, x, y, h, caption=None):
    img = slide.shapes.add_picture(str(SHOTS / name), Inches(x), Inches(y), height=Inches(h))
    img.line.color.rgb = RGBColor(0x22, 0x1B, 0x3A); img.line.width = Pt(2.5)
    if caption:
        text(slide, x - 0.3, y + h + 0.05, img.width / 914400 + 0.6, 0.4, caption, 13, False, MUTED, PP_ALIGN.CENTER)


# 1. Title
s = prs.slides.add_slide(BLANK)
rect(s, 0, 0, 13.333, 7.5, PURPLE)
s.shapes.add_picture(str(SHOTS.parent / "tools" / "logo.png"), Inches(5.67), Inches(1.2), height=Inches(2.0))
text(s, 0, 3.5, 13.333, 1.2, "Zludo", 66, True, WHITE, PP_ALIGN.CENTER)
text(s, 0, 4.7, 13.333, 0.6, "Find trusted workers near you", 26, False, RGBColor(0xE4, 0xDA, 0xFF), PP_ALIGN.CENTER)
text(s, 0, 5.6, 13.333, 0.5, "Product presentation  \u2022  one complete use case", 18, False, RGBColor(0xC9, 0xBB, 0xFF), PP_ALIGN.CENTER)

# 2. Problem
s = base("The problem", "Local hiring still runs on word of mouth")
for i, (h, t) in enumerate([
    ("Skilled workers are hard to find", "Electricians, plumbers, masons and others wait at street corners or depend on referrals."),
    ("Businesses lose time", "Shop owners phone around to find someone available nearby, today."),
    ("Trust and privacy are weak", "Phone numbers get shared widely, with no consent and no record."),
]):
    y = 1.8 + i * 1.7
    rect(s, 0.8, y, 11.7, 1.45, LIGHT, MSO_SHAPE.ROUNDED_RECTANGLE)
    text(s, 1.1, y + 0.15, 11, 0.5, h, 22, True, PURPLE)
    text(s, 1.1, y + 0.72, 11, 0.6, t, 16, False, INK)

# 3. Solution
s = base("The solution", "One platform, three experiences")
for i, (h, t) in enumerate([
    ("Worker app", ["Sign up with a phone OTP", "Add skills, go Available", "Be found by nearby businesses"]),
    ("Business app", ["Search workers by skill and distance", "Subscribe to a plan", "Unlock the number and call"]),
    ("Admin console", ["Manage workers, businesses, plans", "Track subscriptions and payments", "Audit log of every admin action"]),
]):
    x = 0.8 + i * 4.1
    rect(s, x, 1.8, 3.8, 4.6, LIGHT, MSO_SHAPE.ROUNDED_RECTANGLE)
    rect(s, x, 1.8, 3.8, 0.9, PURPLE, MSO_SHAPE.ROUNDED_RECTANGLE)
    text(s, x, 1.8, 3.8, 0.9, h, 24, True, WHITE, PP_ALIGN.CENTER, MSO_ANCHOR.MIDDLE)
    bullets(s, x + 0.25, 3.0, 3.4, t, 17)

# 4. Worker journey
s = base("Worker journey: Ramesh, electrician", "From install to being visible in about a minute")
for i, (n, c) in enumerate([("02_role.png", "Choose \u201cI Want to Work\u201d"), ("04_otp.png", "Verify with a one-time code"),
                            ("08_skills.png", "Pick a skill"), ("09_available.png", "Go Available")]):
    phone(s, n, 0.7 + i * 3.1, 1.5, 5.2, c)

# 5. Business journey
s = base("Business journey: Sunita Hardware", "Search by skill and distance")
for i, (n, c) in enumerate([("13_business_home.png", "Pick the skill needed"), ("14_results.png", "Available workers nearby"),
                            ("16_worker_details.png", "Review the worker"), ("17_plans.png", "Choose a plan")]):
    phone(s, n, 0.7 + i * 3.1, 1.5, 5.2, c)

# 6. Contact
s = base("Subscribe, then contact", "The number is private until the business pays")
phone(s, "16_worker_details.png", 0.9, 1.5, 5.2, "Number locked before payment")
phone(s, "19_contact.png", 4.0, 1.5, 5.2, "Unlocked after payment")
bullets(s, 7.3, 1.9, 5.5, [
    "Payment is confirmed by a signed webhook from the payment service",
    "Only Available workers who agreed to share can be contacted",
    "Call Now opens the phone dialer; the app never dials on its own",
], 19)

# 7. Admin
s = base("Admin console", "Operations, support and accountability")
for i, (n, c) in enumerate([("21_admin_dashboard.png", "Live dashboard"), ("24_admin_subscriptions.png", "Subscriptions"),
                            ("25_admin_payments.png", "Payments")]):
    pic = s.shapes.add_picture(str(SHOTS / n), Inches(0.6 + i * 4.2), Inches(1.9), width=Inches(4.0))
    pic.line.color.rgb = INK; pic.line.width = Pt(1.5)
    text(s, 0.6 + i * 4.2, 1.9 + 4.0 * 0.5625 + 0.1, 4.0, 0.4, c, 14, False, MUTED, PP_ALIGN.CENTER)
for i, (n, c) in enumerate([("22_admin_workers.png", "Workers"), ("26_admin_plans.png", "Plans"), ("27_admin_audit.png", "Audit logs")]):
    pic = s.shapes.add_picture(str(SHOTS / n), Inches(0.6 + i * 4.2), Inches(4.75), width=Inches(4.0))
    pic.line.color.rgb = INK; pic.line.width = Pt(1.5)
    text(s, 0.6 + i * 4.2, 4.75 + 4.0 * 0.5625 + 0.05, 4.0, 0.4, c, 14, False, MUTED, PP_ALIGN.CENTER)

# 8. Architecture
s = base("How it is built", "Simple, containerised services")
boxes = [("Flutter app", "Worker + business\nAndroid / iOS", 0.8, 1.9), ("Angular admin", "Admin web console\n(MFA sign-in)", 0.8, 4.3),
         ("Node.js API", "Auth, search, plans,\nadmin, webhooks", 5.0, 3.1), ("MongoDB", "Users, workers,\nsubscriptions, audit", 9.4, 2.0),
         ("Payment service", "Signed webhook\nconfirms payments", 9.4, 4.3)]
for h, t, x, y in boxes:
    rect(s, x, y, 3.2, 1.7, LIGHT, MSO_SHAPE.ROUNDED_RECTANGLE)
    text(s, x, y + 0.15, 3.2, 0.5, h, 20, True, PURPLE, PP_ALIGN.CENTER)
    text(s, x, y + 0.75, 3.2, 0.9, t.split("\n"), 14, False, INK, PP_ALIGN.CENTER)
for x1, y1, x2, y2 in [(4.0, 2.75, 5.0, 3.6), (4.0, 5.15, 5.0, 4.4), (8.2, 3.6, 9.4, 2.85), (9.4, 5.15, 8.2, 4.4)]:
    c = s.shapes.add_connector(1, Inches(x1), Inches(y1), Inches(x2), Inches(y2))
    c.line.color.rgb = PURPLE; c.line.width = Pt(2.5)

# 9. Privacy and security
s = base("Privacy and security", "Designed so phone numbers stay protected")
bullets(s, 0.9, 1.8, 11.5, [
    "Phone OTP sign-in; the number is masked in the app and in the admin console (+91 ******7890)",
    "A worker's number is shared only while Available, and only with businesses holding an active subscription",
    "Payments are confirmed by HMAC-signed webhooks, not by the app",
    "Admin sign-in requires a password plus a one-time authenticator code",
    "Every admin action is recorded in an audit log",
    "Users can request a copy, a correction or deletion of their data from inside the app",
], 20)

# 10. Quality and next steps
s = base("Quality and next steps")
rect(s, 0.8, 1.7, 5.8, 4.9, LIGHT, MSO_SHAPE.ROUNDED_RECTANGLE)
text(s, 1.1, 1.85, 5.2, 0.5, "Verified", 24, True, PURPLE)
bullets(s, 1.1, 2.6, 5.3, ["Flutter app: 328 automated tests pass", "Server: 27 tests pass", "Admin web: 13 unit tests, 48 UI checks", "Full worker \u2192 business \u2192 admin flow run end to end on an emulator"], 17)
rect(s, 6.8, 1.7, 5.8, 4.9, LIGHT, MSO_SHAPE.ROUNDED_RECTANGLE)
text(s, 7.1, 1.85, 5.2, 0.5, "Next", 24, True, PURPLE)
bullets(s, 7.1, 2.6, 5.3, ["Connect the live payment gateway (this demo used a simulated, signed payment confirmation)", "Production hosting and monitoring", "Real map tiles and a pilot with local workers"], 17)

OUT.parent.mkdir(parents=True, exist_ok=True)
prs.save(OUT)
print("saved", OUT)
