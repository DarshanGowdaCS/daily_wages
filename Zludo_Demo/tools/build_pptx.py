"""Build Presentation/Zludo_Product_Demo.pptx from the captured screenshots (python-pptx)."""
import os
from PIL import Image
from pptx import Presentation
from pptx.util import Inches, Pt, Emu
from pptx.dml.color import RGBColor
from pptx.enum.shapes import MSO_SHAPE, MSO_CONNECTOR
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR
from pptx.oxml.ns import qn
from lxml import etree

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SHOTS = os.path.join(ROOT, "Screenshots")
OUT = os.path.join(ROOT, "Presentation", "Zludo_Product_Demo.pptx")
CACHE = os.path.join(HERE, "_work", "pptimg")
os.makedirs(CACHE, exist_ok=True)
os.makedirs(os.path.dirname(OUT), exist_ok=True)

NAVY = RGBColor(0x0B, 0x1F, 0x3A)
BLUE = RGBColor(0x25, 0x63, 0xEB)
LIGHT = RGBColor(0xF4, 0xF7, 0xFC)
AMBER = RGBColor(0xF5, 0xA5, 0x24)
INK = RGBColor(0x0F, 0x17, 0x2A)
GREY = RGBColor(0x64, 0x74, 0x8B)
LINE = RGBColor(0xD5, 0xDD, 0xEA)
WHITE = RGBColor(0xFF, 0xFF, 0xFF)
GREEN = RGBColor(0x15, 0x80, 0x3D)
ORANGE = RGBColor(0xC2, 0x5E, 0x08)
PURPLE = RGBColor(0x6D, 0x28, 0xD9)
BLACK = RGBColor(0x0A, 0x0D, 0x14)
STATUS = {"Implemented": GREEN, "Partial": ORANGE, "Proposed": PURPLE, "Simulated": BLUE}

prs = Presentation()
prs.slide_width = Inches(13.333)
prs.slide_height = Inches(7.5)
BLANK = prs.slide_layouts[6]
state = {"n": 0}


def img(kind, name, width=None):
    """Return a downscaled copy of a screenshot to keep the file size reasonable."""
    src = os.path.join(SHOTS, kind, name)
    dst = os.path.join(CACHE, f"{kind}_{name}")
    if not os.path.exists(dst):
        im = Image.open(src).convert("RGB")
        w = width or (600 if kind != "Admin" else 1600)
        im = im.resize((w, int(im.height * w / im.width)), Image.LANCZOS)
        im.save(dst, optimize=True)
    return dst


def rect(sl, x, y, w, h, fill=None, line=None, shape=MSO_SHAPE.RECTANGLE, radius=None, lw=0.75):
    s = sl.shapes.add_shape(shape, Inches(x), Inches(y), Inches(w), Inches(h))
    if fill is None:
        s.fill.background()
    else:
        s.fill.solid()
        s.fill.fore_color.rgb = fill
    if line is None:
        s.line.fill.background()
    else:
        s.line.color.rgb = line
        s.line.width = Pt(lw)
    s.shadow.inherit = False
    if radius is not None and shape == MSO_SHAPE.ROUNDED_RECTANGLE:
        s.adjustments[0] = radius
    return s


def text(sl, x, y, w, h, t, size=14, bold=False, color=INK, align=PP_ALIGN.LEFT, anchor=MSO_ANCHOR.TOP, shape=None):
    tb = shape if shape is not None else sl.shapes.add_textbox(Inches(x), Inches(y), Inches(w), Inches(h))
    tf = tb.text_frame
    tf.word_wrap = True
    tf.margin_left = tf.margin_right = Inches(0.05)
    tf.margin_top = tf.margin_bottom = Inches(0.03)
    tf.vertical_anchor = anchor
    lines = t if isinstance(t, list) else [t]
    for i, ln in enumerate(lines):
        p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        p.alignment = align
        r = p.add_run()
        r.text = ln
        r.font.size = Pt(size)
        r.font.bold = bold
        r.font.name = "Calibri"
        r.font.color.rgb = color
    return tb


def bullets(sl, x, y, w, items, size=16, gap=6, color=INK):
    tb = sl.shapes.add_textbox(Inches(x), Inches(y), Inches(w), Inches(0.4 * len(items)))
    tf = tb.text_frame
    tf.word_wrap = True
    for i, it in enumerate(items):
        p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        p.space_after = Pt(gap)
        r = p.add_run()
        r.text = "\u2022  " + it
        r.font.size = Pt(size)
        r.font.name = "Calibri"
        r.font.color.rgb = color
    return tb


def chip(sl, x, y, kind, w=1.25):
    s = rect(sl, x, y, w, 0.3, fill=STATUS[kind], shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.5)
    text(sl, 0, 0, 0, 0, kind.upper(), size=10, bold=True, color=WHITE, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE, shape=s)


def arrow(sl, x1, y1, x2, y2, color=GREY, w=1.5, dashed=False):
    c = sl.shapes.add_connector(MSO_CONNECTOR.STRAIGHT, Inches(x1), Inches(y1), Inches(x2), Inches(y2))
    c.line.color.rgb = color
    c.line.width = Pt(w)
    ln = c.line._get_or_add_ln()
    tail = etree.SubElement(ln, qn("a:tailEnd"))
    tail.set("type", "triangle")
    if dashed:
        d = etree.Element(qn("a:prstDash"))
        d.set("val", "dash")
        ln.insert(1, d)
    return c


def slide(title, section=None, notes=None, dark=False):
    sl = prs.slides.add_slide(BLANK)
    state["n"] += 1
    bg = sl.background.fill
    bg.solid()
    bg.fore_color.rgb = NAVY if dark else WHITE
    if not dark:
        rect(sl, 0, 0, 0.18, 7.5, fill=BLUE)
        if section:
            text(sl, 0.5, 0.28, 8, 0.3, section.upper(), size=11, bold=True, color=BLUE)
        text(sl, 0.5, 0.55, 12.3, 0.7, title, size=30, bold=True, color=NAVY)
        rect(sl, 0.5, 7.0, 12.33, 0.01, fill=LINE)
        text(sl, 0.5, 7.05, 9, 0.3, "Zludo product demonstration  |  Demo build, dummy data only", size=10, color=GREY)
        text(sl, 11.8, 7.05, 1.03, 0.3, str(state["n"]), size=10, color=GREY, align=PP_ALIGN.RIGHT)
    if notes:
        sl.notes_slide.notes_text_frame.text = notes
    return sl


def phone(sl, kind, name, x, y, h=4.3, caption=None, cap_w=None):
    """Device mockup holding a real screenshot (aspect 9:16)."""
    w = h * 9 / 16
    pad = 0.09
    rect(sl, x - pad, y - pad, w + 2 * pad, h + 2 * pad, fill=BLACK, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.09)
    sl.shapes.add_picture(img(kind, name), Inches(x), Inches(y), Inches(w), Inches(h))
    if caption:
        text(sl, x - 0.3, y + h + pad + 0.05, (cap_w or w + 0.6), 0.5, caption, size=11, color=GREY, align=PP_ALIGN.CENTER)
    return w


def browser(sl, name, x, y, w, caption=None):
    """Browser frame around an admin screenshot (16:9)."""
    h = w * 9 / 16
    bar = 0.28
    rect(sl, x, y, w, h + bar, fill=RGBColor(0xE8, 0xED, 0xF5), line=LINE, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.02)
    for i, c in enumerate([RGBColor(0xEF, 0x44, 0x44), AMBER, RGBColor(0x22, 0xC5, 0x5E)]):
        rect(sl, x + 0.12 + i * 0.18, y + 0.09, 0.1, 0.1, fill=c, shape=MSO_SHAPE.OVAL)
    sl.shapes.add_picture(img("Admin", name), Inches(x + 0.02), Inches(y + bar), Inches(w - 0.04), Inches(h - 0.04 * 9 / 16))
    if caption:
        text(sl, x, y + h + bar + 0.03, w, 0.35, caption, size=11, color=GREY, align=PP_ALIGN.CENTER)
    return h + bar


def box(sl, x, y, w, h, title, sub=None, fill=LIGHT, line=LINE, tcolor=NAVY, size=14, dashed=False):
    s = rect(sl, x, y, w, h, fill=fill, line=line, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.12, lw=1.25)
    if dashed:
        ln = s.line._get_or_add_ln()
        d = etree.SubElement(ln, qn("a:prstDash"))
        d.set("val", "dash")
    text(sl, x + 0.08, y + 0.08, w - 0.16, 0.4, title, size=size, bold=True, color=tcolor, align=PP_ALIGN.CENTER)
    if sub:
        text(sl, x + 0.08, y + 0.48, w - 0.16, h - 0.5, sub, size=size - 3, color=GREY, align=PP_ALIGN.CENTER)
    return s


def step_flow(sl, steps, x, y, w, h=0.7, gap=0.28, fill=BLUE):
    n = len(steps)
    bw = (w - gap * (n - 1)) / n
    for i, st in enumerate(steps):
        s = rect(sl, x + i * (bw + gap), y, bw, h, fill=fill, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.18)
        text(sl, 0, 0, 0, 0, st, size=12, bold=True, color=WHITE, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE, shape=s)
        if i < n - 1:
            arrow(sl, x + i * (bw + gap) + bw + 0.02, y + h / 2, x + (i + 1) * (bw + gap) - 0.02, y + h / 2, color=GREY)


def phone_row(sl, kind, names_caps, y=2.35, h=3.75, x0=0.7, total_w=11.9):
    n = len(names_caps)
    pw = h * 9 / 16 + 0.18
    gap = (total_w - n * pw) / max(n - 1, 1) if n > 1 else 0
    for i, (nm, cap) in enumerate(names_caps):
        phone(sl, kind, nm, x0 + i * (pw + gap) + 0.09, y, h=h, caption=cap, cap_w=pw + 0.3)


# ---------------------------------------------------------------- 1 Title
sl = slide("", dark=True, notes="Title slide. Screens are real captures from the demo build (Worker 19_home_with_skills, Business_User 17_results).")
rect(sl, 0.7, 1.0, 0.75, 0.75, fill=AMBER, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.2)
text(sl, 0.7, 1.0, 0.75, 0.75, "K", size=36, bold=True, color=NAVY, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE)
text(sl, 1.65, 1.1, 5, 0.6, "Zludo", size=30, bold=True, color=WHITE, anchor=MSO_ANCHOR.MIDDLE)
text(sl, 0.7, 2.4, 7, 1.4, ["Product", "Demonstration"], size=54, bold=True, color=WHITE)
text(sl, 0.7, 4.35, 6.8, 0.9, "Worker app, business app and administrator console, shown from the running application", size=20, color=RGBColor(0xB5, 0xC7, 0xE6))
text(sl, 0.7, 5.9, 6.8, 0.8, ["Demo build on an Android emulator and a browser", "Dummy data only. No real SMS, OTP, notification or payment."], size=14, color=RGBColor(0x8F, 0xA6, 0xCC))
phone(sl, "Worker", "19_home_with_skills.png", 7.6, 1.1, h=4.8)
phone(sl, "Business_User", "17_results.png", 10.6, 1.9, h=4.3)

# ---------------------------------------------------------------- 2 Overview
sl = slide("What Zludo is", "Overview", notes="Descriptions are limited to behaviour observed in the demo.")
text(sl, 0.5, 1.5, 7.2, 0.9, "A mobile marketplace that connects people looking for work with businesses that need workers nearby.", size=20, color=INK)
bullets(sl, 0.5, 2.7, 7.0, [
    "Workers sign in with a mobile number, create a profile, choose skills and mark themselves available.",
    "Business users search by area or device location and skill, and review matching available workers.",
    "Contacting a worker requires an active paid plan (payment was simulated in this demo).",
    "Administrators monitor workers, business users, skills, plans, subscriptions, payments and audit logs from a web console.",
], size=16, gap=10)
for i, (t, s, kind, nm) in enumerate([("Worker", "Android app", "Worker", "19_home_with_skills.png"), ("Business user", "Android app", "Business_User", "17_results.png")]):
    phone(sl, kind, nm, 8.0 + i * 2.7, 1.5, h=4.1, caption=t)
text(sl, 8.2, 6.35, 4.8, 0.5, "Administrator: web console (shown from slide 17)", size=12, color=GREY)

# ---------------------------------------------------------------- 3 Problem
sl = slide("The problem it addresses", "Context", notes="Product rationale only. No market statistics are claimed.")
chip(sl, 11.3, 0.35, "Proposed", w=1.5)
text(sl, 0.5, 1.35, 12, 0.5, "Product rationale (no market data is claimed in this deck)", size=14, color=GREY)
cards = [
    ("Finding workers is informal", "Businesses often depend on word of mouth to find a plumber, electrician or mason nearby."),
    ("Availability is unknown", "A business cannot easily tell which skilled workers are free right now and close by."),
    ("Contact needs control", "Workers want a say in whether their number is shared, and the platform needs a way to sustain itself."),
    ("Operators need oversight", "Someone must see who is registered, who has paid and what actions administrators took."),
]
for i, (t, d) in enumerate(cards):
    x = 0.5 + (i % 2) * 6.2
    y = 2.0 + (i // 2) * 2.4
    rect(sl, x, y, 5.9, 2.1, fill=LIGHT, line=LINE, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.06)
    rect(sl, x, y, 0.09, 2.1, fill=BLUE)
    text(sl, x + 0.3, y + 0.2, 5.4, 0.5, t, size=20, bold=True, color=NAVY)
    text(sl, x + 0.3, y + 0.85, 5.4, 1.2, d, size=15, color=INK)

# ---------------------------------------------------------------- 4 Solution
sl = slide("How the application responds", "Solution", notes="Each card maps to screens demonstrated later in the deck.")
cards = [
    ("Worker profile and availability", "Skills, location and an Available for Work switch in the worker app.", "Implemented"),
    ("Skill and location search", "Business users pick an area or use device location, choose skills and see available workers.", "Implemented"),
    ("Plan-gated contact", "A subscription unlocks worker phone numbers. Workers can keep their number private.", "Implemented"),
    ("Administrator console", "Sign-in with a second factor, records, skills, plans, subscriptions, payments, audit logs.", "Implemented"),
]
for i, (t, d, k) in enumerate(cards):
    x = 0.5 + i * 3.1
    rect(sl, x, 1.8, 2.9, 3.9, fill=LIGHT, line=LINE, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.05)
    rect(sl, x + 0.25, 2.05, 0.55, 0.55, fill=BLUE, shape=MSO_SHAPE.OVAL)
    text(sl, x + 0.25, 2.05, 0.55, 0.55, str(i + 1), size=18, bold=True, color=WHITE, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE)
    text(sl, x + 0.2, 2.8, 2.5, 0.9, t, size=17, bold=True, color=NAVY)
    text(sl, x + 0.2, 3.7, 2.5, 1.5, d, size=13, color=INK)
    chip(sl, x + 0.2, 5.25, k)
text(sl, 0.5, 6.1, 12.3, 0.6, "Implemented means observed working in this demo run. Payment, SMS and push channels were simulated or absent; see the Demo Execution Report.", size=13, color=GREY)

# ---------------------------------------------------------------- 5 Architecture
sl = slide("Architecture of the demo environment", "Architecture", notes="Components are those present in the repository and used in the demo run. External providers were not contacted.")
box(sl, 0.6, 2.0, 3.0, 1.5, "Flutter mobile app", "Worker and business roles\nRun on an Android emulator\n(iOS not run in this demo)", fill=RGBColor(0xE8, 0xF0, 0xFE), line=BLUE)
box(sl, 0.6, 4.4, 3.0, 1.5, "Admin console", "Angular web application\nBrowser, port 4210 in demo", fill=RGBColor(0xE8, 0xF0, 0xFE), line=BLUE)
box(sl, 5.0, 3.2, 3.0, 1.9, "REST API", "Node.js service\nOTP sign-in, roles, plans,\nsubscriptions, payments, audit", fill=NAVY, line=NAVY, tcolor=WHITE)
box(sl, 9.4, 1.9, 3.3, 1.3, "MongoDB", "Isolated demo database", fill=LIGHT)
box(sl, 9.4, 3.6, 3.3, 1.3, "OTP provider", "Console provider in the demo.\nNo SMS was sent.", fill=WHITE, line=BLUE, dashed=True)
box(sl, 9.4, 5.3, 3.3, 1.3, "Payment gateway", "Not contacted. Payment settled\nby a signed test webhook.", fill=WHITE, line=BLUE, dashed=True)
arrow(sl, 3.65, 2.75, 4.95, 3.8)
arrow(sl, 3.65, 5.15, 4.95, 4.7)
arrow(sl, 8.05, 3.5, 9.35, 2.6)
arrow(sl, 8.05, 4.15, 9.35, 4.25, dashed=True)
arrow(sl, 8.05, 4.8, 9.35, 5.9, dashed=True)
text(sl, 0.6, 6.25, 8, 0.4, "Solid arrows: used in the demo.  Dashed boxes and arrows: simulated stand-ins for external services.", size=12, color=GREY)

# ---------------------------------------------------------------- 6 Roles
sl = slide("User roles", "Roles", notes="See Documentation/Role_Access_Matrix.md for the full matrix.")
roles = [
    ("Worker", "Mobile app", ["Sign in with mobile number and one-time code", "Create and edit profile, change language", "Choose skills, toggle availability", "Privacy consent, help, delete account"], "19_home_with_skills.png", "Worker"),
    ("Business user", "Mobile app", ["Sign in and create a business profile", "Search workers by area or location and skill", "View worker details", "Subscribe to a plan, then contact workers"], "17_results.png", "Business_User"),
    ("Administrator", "Web console", ["Email, password and authenticator code", "View overview, workers, business users", "Manage skills and plans (dialogs)", "Review subscriptions, payments, audit logs"], None, "Admin"),
]
for i, (t, p, items, nm, kind) in enumerate(roles):
    x = 0.5 + i * 4.15
    rect(sl, x, 1.5, 3.95, 5.25, fill=LIGHT, line=LINE, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.04)
    rect(sl, x, 1.5, 3.95, 0.8, fill=NAVY, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.1)
    text(sl, x + 0.2, 1.55, 3.5, 0.45, t, size=22, bold=True, color=WHITE)
    text(sl, x + 0.2, 1.95, 3.5, 0.3, p, size=12, color=RGBColor(0xB5, 0xC7, 0xE6))
    bullets(sl, x + 0.2, 2.5, 3.6, items, size=14, gap=5)
    if nm:
        phone(sl, kind, nm, x + 1.2, 4.55, h=2.0)
    else:
        browser(sl, "04_overview.png", x + 0.45, 4.7, 3.05)

# ---------------------------------------------------------------- 7 Auth flow
sl = slide("Authentication flow", "Access", notes="Mobile sign-in uses a 6-digit code (console provider in the demo). The admin console adds an authenticator code.")
text(sl, 0.5, 1.4, 6, 0.35, "Mobile app (worker and business user)", size=15, bold=True, color=NAVY)
step_flow(sl, ["Language", "Role", "Mobile number", "6-digit code", "Profile", "Home"], 0.5, 1.8, 12.3)
phone_row(sl, "Worker", [("04_phone_entry.png", "Mobile number"), ("07_otp_entry.png", "One-time code"), ("08_otp_wrong_code.png", "Wrong code is rejected")], y=2.95, h=3.1, x0=0.5, total_w=6.6)
text(sl, 7.7, 2.95, 5.2, 0.35, "Administrator console", size=15, bold=True, color=NAVY)
step_flow(sl, ["Email + password", "Authenticator code", "Dashboard"], 7.7, 3.35, 5.1, h=0.6, gap=0.25)
browser(sl, "03_mfa_challenge.png", 7.7, 4.2, 2.45, "Second factor")
browser(sl, "02_login_filled.png", 10.3, 4.2, 2.45, "Password is masked")
text(sl, 0.5, 6.5, 12, 0.4, "Phone numbers shown are dummy numbers. The one-time code came from a development console provider; no SMS was sent.", size=12, color=GREY)

# ---------------------------------------------------------------- 8 Worker journey
sl = slide("Worker journey: sign-up", "Worker", notes="Worker screenshots 03, 06, 07, 10 and 15.")
step_flow(sl, ["Choose role", "Mobile number", "One-time code", "Name", "Location permission"], 0.5, 1.5, 12.3, h=0.6)
phone_row(sl, "Worker", [("03_role_selection.png", "Role: I Want to Work"), ("06_phone_entered.png", "Dummy mobile number"), ("07_otp_entry.png", "6-digit code"), ("10_name_entered.png", "Profile name"), ("15_location_permission.png", "System location dialog")], y=2.5, h=3.55)
chip(sl, 0.5, 6.55, "Implemented")
text(sl, 1.9, 6.52, 10.5, 0.4, "Language selection precedes the role screen. The photo step uses a placeholder image, not a real person.", size=12, color=GREY)

# ---------------------------------------------------------------- 9 Worker home
sl = slide("Worker home", "Worker", notes="Worker screenshots 16, 19, 20.")
phone_row(sl, "Worker", [("16_home_empty_skills.png", "Before choosing skills"), ("19_home_with_skills.png", "Skills chosen"), ("20_home_available.png", "Available for Work on")], y=1.55, h=3.8, x0=0.5, total_w=7.4)
bullets(sl, 8.4, 1.7, 4.5, [
    "The home screen shows availability and the chosen skills.",
    "Availability is a switch; the state is stored by the API.",
    "Worker area text and experience values shown by the app are client-side defaults (see Report).",
], size=15, gap=10)
chip(sl, 8.45, 5.0, "Implemented")
chip(sl, 9.85, 5.0, "Partial")

# ---------------------------------------------------------------- 10 Worker profile
sl = slide("Worker profile and settings", "Worker", notes="Worker screenshots 21, 23, 24.")
phone_row(sl, "Worker", [("21_profile_top.png", "Profile"), ("23_edit_profile.png", "Edit profile"), ("24_change_language.png", "Change language")], y=1.55, h=3.8, x0=0.5, total_w=7.4)
bullets(sl, 8.4, 1.7, 4.5, [
    "Profile with edit, change mobile number and change language.",
    "Privacy policy and consent, help and support, delete account and log out are in the same list.",
    "Delete account was opened but not submitted in the demo.",
], size=15, gap=10)
chip(sl, 8.45, 5.0, "Implemented")

# ---------------------------------------------------------------- 11 Skills and availability
sl = slide("Skills and availability", "Worker", notes="Worker screenshots 17, 18, 20.")
phone_row(sl, "Worker", [("17_skills_list.png", "Skills list"), ("18_skills_selected.png", "Skills selected"), ("20_home_available.png", "Available for Work")], y=1.55, h=3.8, x0=0.5, total_w=7.4)
bullets(sl, 8.4, 1.7, 4.5, [
    "Workers select the skills they offer.",
    "Only workers marked available appear in business searches.",
    "The same skills are the filter a business user picks when searching.",
], size=15, gap=10)
chip(sl, 8.45, 5.0, "Implemented")

# ---------------------------------------------------------------- 12 Business journey
sl = slide("Business user journey: sign-up", "Business user", notes="Business_User screenshots 02, 04, 05, 07, 09.")
step_flow(sl, ["Choose role", "Mobile number", "One-time code", "Business name", "Location permission"], 0.5, 1.5, 12.3, h=0.6)
phone_row(sl, "Business_User", [("02_role_selection.png", "Role: I Need Workers"), ("04_phone_entered.png", "Dummy mobile number"), ("05_otp_entry.png", "6-digit code"), ("07_business_name_entered.png", "Business name"), ("09_location_permission.png", "System location dialog")], y=2.5, h=3.55)
chip(sl, 0.5, 6.55, "Implemented")
text(sl, 1.9, 6.52, 10.5, 0.4, "The optional business photo was skipped in the demo.", size=12, color=GREY)

# ---------------------------------------------------------------- 13 Search
sl = slide("Business search", "Business user", notes="Business_User screenshots 10, 11, 15, 17.")
phone_row(sl, "Business_User", [("10_home.png", "Home: location and skills"), ("11_area_sheet.png", "Search by area name"), ("15_skills_selected.png", "Two skills selected"), ("17_results.png", "Workers found")], y=1.55, h=3.6, x0=0.5, total_w=9.3)
bullets(sl, 10.1, 1.7, 2.9, [
    "Choose one or more skills.",
    "Set the location by area name or the device location.",
    "Find Workers starts the search.",
], size=14, gap=8)
chip(sl, 10.15, 4.6, "Implemented")

# ---------------------------------------------------------------- 14 Location matching
sl = slide("Location-based matching", "Business user", notes="Business_User screenshots 14, 16, 17, 18. The map shows a grid without tiles because the emulator was offline.")
phone_row(sl, "Business_User", [("14_home_my_location.png", "Device location"), ("16_searching.png", "Searching, 5 km radius"), ("17_results.png", "Results on the map"), ("18_results_expanded.png", "Result list")], y=1.55, h=3.6, x0=0.5, total_w=9.3)
bullets(sl, 10.1, 1.7, 2.9, [
    "Search radius shown as Within 5 km.",
    "Distances appear as ranges such as Under 1 km.",
    "Only available workers with a matching skill are listed.",
], size=14, gap=8)
chip(sl, 10.15, 4.8, "Implemented")
chip(sl, 10.15, 5.2, "Partial")
text(sl, 0.5, 6.4, 12.3, 0.55, "Partial: in this run an area-name search returned the same workers as the GPS search, and the map had no tiles because the emulator had no map data.", size=12, color=GREY)

# ---------------------------------------------------------------- 15 Worker details
sl = slide("Worker details and privacy", "Business user", notes="Business_User screenshots 19 and 27. Screenshot 24 (contact sheet) shows a debug overflow stripe and is not used in the deck.")
phone_row(sl, "Business_User", [("19_worker_details.png", "Worker details"), ("27_contact_private_worker.png", "Worker has not allowed contact")], y=1.55, h=4.4, x0=0.5, total_w=5.9)
bullets(sl, 7.0, 1.8, 5.8, [
    "Worker details show name, availability, distance range and the skills matched.",
    "The Contact button reveals the worker number only for subscribed business users.",
    "A worker who has not allowed contact shows the message: This worker has not allowed contact yet.",
    "The contact sheet (Call Now) was displayed but no call or WhatsApp action was triggered.",
], size=16, gap=10)
chip(sl, 7.05, 5.5, "Implemented")

# ---------------------------------------------------------------- 16 Subscription
sl = slide("Subscription and simulated payment", "Business user", notes="Business_User screenshots 20, 21, 23, 28. The checkout page was unreachable by design; payment was settled with a signed test webhook.")
phone_row(sl, "Business_User", [("20_choose_plan.png", "Plans"), ("21_payment_pending.png", "Waiting for confirmation"), ("23_payment_confirmed.png", "Back at worker details"), ("28_subscription_tab.png", "Subscription active")], y=1.55, h=3.6, x0=0.5, total_w=9.3)
bullets(sl, 10.1, 1.7, 2.9, [
    "Monthly and quarterly plans are priced in rupees.",
    "Leaving checkout shows Payment pending, then Stop waiting cancels.",
    "A confirmed payment activates the plan.",
], size=14, gap=8)
chip(sl, 10.15, 4.6, "Simulated")
text(sl, 0.5, 6.35, 12.3, 0.6, "No real money moved. The checkout address is unreachable by design and the payment confirmation was a signed test webhook sent by the demo script.", size=12, color=GREY)

# ---------------------------------------------------------------- 17 Admin dashboard
sl = slide("Administrator dashboard", "Admin", notes="Admin screenshots 01, 03, 04.")
browser(sl, "04_overview.png", 0.5, 1.5, 8.0, "Overview after sign-in with MFA")
bullets(sl, 8.9, 1.6, 4.0, [
    "Sign-in needs email, password and an authenticator code.",
    "The overview summarises platform activity from the API.",
    "Navigation shows the pages the signed-in role may use.",
    "Phone numbers in lists are masked.",
], size=15, gap=10)
chip(sl, 8.95, 5.0, "Implemented")

# ---------------------------------------------------------------- 18 Admin management
sl = slide("Administrator management pages", "Admin", notes="Admin screenshots 05, 07, 08, 12.")
for i, (nm, cap) in enumerate([("05_workers.png", "Workers"), ("07_business_users.png", "Business users"), ("08_skills.png", "Skills"), ("12_plans.png", "Plans")]):
    browser(sl, nm, 0.5 + (i % 2) * 4.4, 1.4 + (i // 2) * 2.75, 3.9, cap)
bullets(sl, 9.5, 1.6, 3.4, [
    "Each page has search, filters and paging where relevant.",
    "Skills and plans open an edit dialog.",
    "Dialogs were opened and cancelled; nothing was saved.",
], size=14, gap=10)
chip(sl, 9.55, 4.6, "Implemented")

# ---------------------------------------------------------------- 19 Admin operations
sl = slide("Subscriptions, payments and audit logs", "Admin", notes="Admin screenshots 10, 11, 14. Data shows demo businesses and simulated payments only.")
for i, (nm, cap) in enumerate([("10_subscriptions.png", "Subscriptions"), ("11_payments.png", "Payments"), ("14_audit_logs.png", "Audit logs")]):
    browser(sl, nm, 0.5 + i * 4.15, 1.6, 3.95, cap)
bullets(sl, 0.5, 4.5, 12.3, [
    "Subscriptions and payments list the demo business accounts and their simulated plan purchases.",
    "One payment remains Pending: it is the order that was cancelled in the app, so no money state was invented.",
    "Audit logs record administrator activity such as sign-in.",
], size=15, gap=8)
chip(sl, 0.55, 6.1, "Implemented")
chip(sl, 1.95, 6.1, "Simulated")

# ---------------------------------------------------------------- 20 Security
sl = slide("Security and role-based access", "Security", notes="Only controls observed in this demo are listed. No penetration test, encryption review or compliance audit was performed.")
rect(sl, 0.5, 1.5, 6.0, 5.2, fill=LIGHT, line=LINE, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.03)
text(sl, 0.75, 1.6, 5.5, 0.4, "Observed in this build", size=18, bold=True, color=GREEN)
bullets(sl, 0.75, 2.15, 5.6, [
    "Mobile sign-in with a one-time code; wrong codes are rejected.",
    "Admin sign-in with password plus authenticator code.",
    "Navigation and routes gated by permission, with an access-denied page.",
    "Phone numbers masked in admin lists.",
    "Worker contact gated by an active plan and by worker consent.",
    "Payments settled only by a signed webhook.",
    "Rate limiting was encountered on repeated sign-in attempts.",
], size=14, gap=6)
rect(sl, 6.8, 1.5, 6.0, 5.2, fill=LIGHT, line=LINE, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.03)
text(sl, 7.05, 1.6, 5.5, 0.4, "Not verified in this demo", size=18, bold=True, color=ORANGE)
bullets(sl, 7.05, 2.15, 5.6, [
    "Penetration testing or a formal security review.",
    "Encryption at rest and key management.",
    "Compliance with any regulation or standard.",
    "Behaviour against a real SMS or payment provider.",
    "A full permission matrix for roles other than the demo administrator.",
], size=14, gap=6)

# ---------------------------------------------------------------- 21 Workflow
sl = slide("End-to-end workflow", "Workflow", notes="Swimlane built from shapes; each step was exercised in the demo.")
lanes = [("Worker", 1.4), ("Business user", 3.1), ("Administrator", 4.8)]
for nm, y in lanes:
    rect(sl, 0.5, y, 12.3, 1.5, fill=LIGHT, line=LINE)
    rect(sl, 0.5, y, 1.5, 1.5, fill=NAVY)
    text(sl, 0.5, y, 1.5, 1.5, nm, size=15, bold=True, color=WHITE, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE)
def node(x, y, t, w=1.95):
    s = rect(sl, x, y + 0.3, w, 0.9, fill=BLUE, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.15)
    text(sl, 0, 0, 0, 0, t, size=12, bold=True, color=WHITE, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE, shape=s)
node(2.3, 1.4, "Sign up with code, create profile")
node(4.5, 1.4, "Choose skills, set location")
node(6.7, 1.4, "Switch Available for Work")
node(6.7, 3.1, "Search area or location and skills")
node(8.9, 3.1, "View worker details")
node(11.0, 3.1, "Subscribe, then contact", w=1.7)
node(2.3, 3.1, "Sign up, create business profile")
node(8.9, 4.8, "Review workers and business users", w=1.95)
node(11.0, 4.8, "Review subscriptions, payments, audit", w=1.7)
node(2.3, 4.8, "Sign in with password and MFA", w=1.95)
arrow(sl, 4.27, 1.15 + 0.7, 4.5, 1.15 + 0.7)
arrow(sl, 6.47, 1.85, 6.7, 1.85)
arrow(sl, 4.27, 3.55, 6.7, 3.55)
arrow(sl, 8.65, 3.55, 8.9, 3.55)
arrow(sl, 10.85, 3.55, 11.0, 3.55)
arrow(sl, 7.7, 2.65, 7.7, 3.35, color=AMBER, w=2)
text(sl, 7.8, 2.65, 3.0, 0.4, "Available workers are searchable", size=11, color=GREY)
arrow(sl, 11.85, 4.35, 11.85, 5.1, color=AMBER, w=2)
text(sl, 9.0, 4.38, 2.8, 0.4, "Activity visible to admin", size=11, color=GREY, align=PP_ALIGN.RIGHT)
arrow(sl, 4.27, 5.25, 8.9, 5.25)

# ---------------------------------------------------------------- 22 Implemented
sl = slide("Implemented and demonstrated", "Status", notes="Each item was exercised in the captured runs. See Documentation/Feature_List.md.")
chip(sl, 11.3, 0.35, "Implemented", w=1.5)
left = ["Language selection and role selection", "Mobile sign-in with one-time code", "Worker profile: name, placeholder photo, edit", "Skills selection and availability switch", "Change language and change mobile number", "Privacy policy, consent, help and support", "Delete account screen (not submitted), log out"]
right = ["Business profile and sign-up", "Search by area name or device location and skills", "Nearby results with distance ranges", "Worker details and plan-gated contact", "Plans, simulated payment, subscription status", "Admin sign-in with MFA and overview", "Admin lists for workers, business users, skills, plans, subscriptions, payments, audit logs"]
bullets(sl, 0.6, 1.5, 6.0, left, size=16, gap=9)
bullets(sl, 6.9, 1.5, 6.0, right, size=16, gap=9)

# ---------------------------------------------------------------- 23 Partial
sl = slide("Partial or not present in this build", "Status", notes="Observed during the demo run; see Demo_Execution_Report.md for details.")
chip(sl, 11.3, 0.35, "Partial", w=1.5)
items = [
    ("Business profile fields", "Owner name, address and rating shown by the app are client-side placeholder defaults, not data entered or computed on the server.", "Partial"),
    ("Worker profile defaults", "Worker area and experience start from client-side defaults.", "Partial"),
    ("Map and area search", "The map shows a grid without tiles in the offline emulator. Area-name search returned the same results as the GPS search.", "Partial"),
    ("Contact sheet layout", "A debug overflow stripe appeared on the worker contact sheet in the debug build.", "Partial"),
    ("Admin modules", "Language management, application configuration and analytics pages do not exist in the admin console.", "Partial"),
]
for i, (t, d, k) in enumerate(items):
    y = 1.5 + i * 1.04
    rect(sl, 0.5, y, 12.3, 0.92, fill=LIGHT, line=LINE, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.1)
    text(sl, 0.7, y + 0.08, 3.2, 0.7, t, size=15, bold=True, color=NAVY, anchor=MSO_ANCHOR.MIDDLE)
    text(sl, 4.0, y + 0.08, 8.6, 0.8, d, size=13, color=INK, anchor=MSO_ANCHOR.MIDDLE)

# ---------------------------------------------------------------- 24 Future
sl = slide("Possible future enhancements", "Roadmap", notes="Proposed only. None of these were built or demonstrated.")
chip(sl, 11.3, 0.35, "Proposed", w=1.5)
text(sl, 0.5, 1.35, 12.3, 0.4, "Proposals for discussion. None of these items exist in the demo build.", size=14, color=GREY)
ideas = [
    ("Live providers", "Connect a real SMS provider and a real payment checkout, then test end to end."),
    ("Notifications", "Notify workers and businesses about contacts and plan expiry."),
    ("Admin analytics", "Add an analytics page with metrics defined by the business."),
    ("Language and configuration", "Admin pages for managing languages and application settings."),
    ("Profile completeness", "Collect owner name, address and rating from real data instead of defaults."),
    ("iOS validation", "Run the same flows on iOS devices."),
]
for i, (t, d) in enumerate(ideas):
    x = 0.5 + (i % 3) * 4.15
    y = 2.0 + (i // 3) * 2.45
    rect(sl, x, y, 3.95, 2.2, fill=WHITE, line=PURPLE, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.06, lw=1.5)
    text(sl, x + 0.2, y + 0.15, 3.6, 0.5, t, size=17, bold=True, color=PURPLE)
    text(sl, x + 0.2, y + 0.8, 3.6, 1.3, d, size=14, color=INK)

# ---------------------------------------------------------------- 25 Conclusion
sl = slide("Summary", "Conclusion", dark=True, notes="Closing slide.")
rect(sl, 0.7, 0.9, 0.6, 0.6, fill=AMBER, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.2)
text(sl, 0.7, 0.9, 0.6, 0.6, "K", size=28, bold=True, color=NAVY, align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE)
text(sl, 1.5, 0.9, 6, 0.6, "Zludo", size=26, bold=True, color=WHITE, anchor=MSO_ANCHOR.MIDDLE)
text(sl, 0.7, 2.0, 7.2, 0.9, "What this demo showed", size=36, bold=True, color=WHITE)
bullets(sl, 0.7, 3.0, 7.2, [
    "Workers sign up, choose skills and set availability.",
    "Business users search nearby, view workers, subscribe and contact.",
    "Administrators sign in with MFA and review platform records.",
    "Gaps and placeholders are listed openly on slides 22 and 23.",
], size=18, gap=12, color=RGBColor(0xDB, 0xE6, 0xF7))
text(sl, 0.7, 6.2, 7.2, 0.8, "Companion files: Screenshots, Videos and Documentation folders.", size=14, color=RGBColor(0x8F, 0xA6, 0xCC))
phone(sl, "Business_User", "28_subscription_tab.png", 9.0, 1.0, h=5.0)

prs.save(OUT)
print("saved", OUT, "slides:", len(prs.slides))
