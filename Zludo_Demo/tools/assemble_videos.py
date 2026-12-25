"""Assemble the final demo videos from the raw recordings in tools/_work.

Phone recordings (1080x1920 screenrecord) are placed in a 1920x1080 canvas with a step panel.
The admin recording (1920x1080 Playwright capture) gets a lower-third caption banner.
No frame of the recordings is altered apart from scaling and the added captions.
"""
import json, os, re, subprocess, sys
from PIL import Image, ImageDraw, ImageFont
import imageio_ffmpeg

HERE = os.path.dirname(os.path.abspath(__file__))
WORK = os.path.join(HERE, "_work")
VIDEOS = os.path.join(os.path.dirname(HERE), "Videos")
CAPS = os.path.join(WORK, "caps")
SEG = os.path.join(WORK, "seg")
for d in (VIDEOS, CAPS, SEG):
    os.makedirs(d, exist_ok=True)
FF = imageio_ffmpeg.get_ffmpeg_exe()
FONT = "/System/Library/Fonts/Supplemental/Arial.ttf"
BOLD = "/System/Library/Fonts/Supplemental/Arial Bold.ttf"
W, H = 1920, 1080
PHONE_W, PHONE_H = 540, 960
PX, PY = 1190, 60
PANEL_W = 1100
ACCENT = (37, 99, 235)
AMBER = (245, 165, 36)
DISCLAIMER = "Android emulator, debug build. Dummy data only. No real SMS, OTP or payment."


def font(size, bold=False):
    return ImageFont.truetype(BOLD if bold else FONT, size)


def run(cmd):
    r = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if r.returncode != 0:
        print(r.stdout[-3000:])
        raise SystemExit("ffmpeg failed: " + " ".join(cmd[:6]))
    return r.stdout


def duration(path):
    r = subprocess.run([FF, "-hide_banner", "-i", path], stderr=subprocess.PIPE, text=True)
    m = re.search(r"Duration: (\d+):(\d+):([\d.]+)", r.stderr)
    return int(m[1]) * 3600 + int(m[2]) * 60 + float(m[3])


def gradient():
    im = Image.new("RGB", (W, H))
    dr = ImageDraw.Draw(im)
    top, bot = (9, 24, 48), (17, 62, 118)
    for y in range(H):
        t = y / (H - 1)
        dr.line([(0, y), (W, y)], fill=tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3)))
    return im


def wrap(dr, text, fnt, width):
    lines, cur = [], ""
    for word in text.split():
        trial = (cur + " " + word).strip()
        if dr.textlength(trial, font=fnt) <= width:
            cur = trial
        else:
            lines.append(cur)
            cur = word
    if cur:
        lines.append(cur)
    return lines


def fit(dr, text, fnt, width):
    while dr.textlength(text, font=fnt) > width and len(text) > 4:
        text = text[:-2]
    return text


def panel(title, subtitle, steps, cur):
    """Left-hand panel (opaque, PANEL_W x H) with the current step highlighted."""
    im = gradient().crop((0, 0, PANEL_W, H))
    dr = ImageDraw.Draw(im)
    dr.rounded_rectangle((80, 70, 126, 116), 12, fill=AMBER)
    dr.text((103, 93), "K", font=font(32, True), fill=(10, 25, 50), anchor="mm")
    dr.text((142, 93), "Zludo", font=font(34, True), fill="white", anchor="lm")
    dr.text((80, 165), title, font=font(58, True), fill="white")
    y = 245
    for line in wrap(dr, subtitle, font(26), 880):
        dr.text((80, y), line, font=font(26), fill=(170, 190, 220))
        y += 34
    # current-step card
    dr.rounded_rectangle((80, 360, 1020, 590), 22, fill=(255, 255, 255))
    dr.text((115, 390), f"STEP {cur + 1} OF {len(steps)}", font=font(22, True), fill=ACCENT)
    f = font(42, True)
    y = 430
    for line in wrap(dr, steps[cur], f, 870)[:3]:
        dr.text((115, y), line, font=f, fill=(15, 23, 42))
        y += 52
    # windowed step list
    lo = max(0, min(cur - 2, len(steps) - 9))
    y = 630
    for i in range(lo, min(len(steps), lo + 9)):
        if i == cur:
            dr.rounded_rectangle((80, y - 4, 1020, y + 36), 10, fill=(30, 64, 120))
        col = "white" if i == cur else ((120, 140, 170) if i > cur else (150, 170, 200))
        mark = ">" if i == cur else ("-" if i > cur else "+")
        dr.text((98, y), mark, font=font(26, True), fill=AMBER if i == cur else col)
        dr.text((135, y), fit(dr, steps[i], font(26, i == cur), 850), font=font(26, i == cur), fill=col)
        y += 44
    dr.text((80, H - 55), DISCLAIMER, font=font(22), fill=(140, 160, 190))
    return im


def base_canvas(title, subtitle, steps):
    bg = gradient()
    dr = ImageDraw.Draw(bg)
    dr.rounded_rectangle((PX - 22, PY - 22, PX + PHONE_W + 22, PY + PHONE_H + 22), 58, fill=(4, 7, 14), outline=(60, 80, 110), width=3)
    bg.paste(panel(title, subtitle, steps, 0), (0, 0))
    return bg


def banner(text, idx, total, width=W):
    im = Image.new("RGBA", (width, 130), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    dr.rounded_rectangle((60, 10, width - 60, 112), 20, fill=(8, 20, 42, 225))
    dr.text((95, 61), f"{idx + 1}/{total}", font=font(26, True), fill=AMBER, anchor="lm")
    dr.text((175, 61), text, font=font(40, True), fill="white", anchor="lm")
    return im


def encode_args():
    return ["-c:v", "libx264", "-preset", "veryfast", "-crf", "22", "-pix_fmt", "yuv420p", "-r", "30", "-movflags", "+faststart"]


def windows(caps, total):
    out = []
    for i, (t, _) in enumerate(caps):
        end = caps[i + 1][0] if i + 1 < len(caps) else total + 1
        out.append((t, end))
    return out


def build_phone(name, title, subtitle, out_name):
    parts = json.load(open(os.path.join(WORK, f"{name}.parts.json")))
    steps = []
    for p in parts:
        steps += [c[1] for c in p["caps"]]
    base_path = os.path.join(CAPS, f"{name}_base.png")
    base_canvas(title, subtitle, steps).save(base_path)
    seg_files, offset = [], 0
    for pi, p in enumerate(parts):
        src = p["file"]
        dur = duration(src)
        caps = [tuple(c) for c in p["caps"]]
        caps[0] = (0.0, caps[0][1])
        gsteps = steps
        win = windows(caps, dur)
        inputs = ["-loop", "1", "-framerate", "30", "-t", f"{dur:.2f}", "-i", base_path, "-i", src]
        chain, last = [], "0:v"
        n_in = 2
        for k, ((a, b), (t, text)) in enumerate(zip(win, caps)):
            gi = offset + k
            pp = os.path.join(CAPS, f"{name}_p{pi}_{k}.png")
            panel(title, subtitle, gsteps, gi).save(pp)
            inputs += ["-loop", "1", "-framerate", "30", "-t", f"{dur:.2f}", "-i", pp]
            nxt = f"v{k}"
            chain.append(f"[{last}][{n_in}:v]overlay=0:0:enable='between(t,{a:.2f},{b:.2f})'[{nxt}]")
            last = nxt
            n_in += 1
        chain.insert(0, f"[1:v]fps=30,scale={PHONE_W}:{PHONE_H}:flags=lanczos,format=yuv420p[ph]")
        chain.append(f"[{last}][ph]overlay={PX}:{PY}:shortest=1,format=yuv420p[out]")
        seg = os.path.join(SEG, f"{name}_{pi}.mp4")
        run([FF, "-y", "-hide_banner", *inputs, "-filter_complex", ";".join(chain), "-map", "[out]", "-t", f"{dur:.2f}", *encode_args(), seg])
        seg_files.append(seg)
        offset += len(p["caps"])
        print("  part", pi, f"{dur:.1f}s")
    return seg_files


def build_admin(title):
    parts = json.load(open(os.path.join(WORK, "Admin_Demo.parts.json")))
    p = parts[0]
    src = p["file"]
    dur = duration(src)
    caps = [tuple(c) for c in p["caps"]]
    win = windows(caps, dur)
    inputs = ["-i", src]
    chain = ["[0:v]fps=30,scale=1920:1080:flags=lanczos,format=yuv420p[b0]"]
    last, n_in = "b0", 1
    for k, ((a, b), (t, text)) in enumerate(zip(win, caps)):
        bp = os.path.join(CAPS, f"Admin_{k}.png")
        banner(text, k, len(caps)).save(bp)
        inputs += ["-loop", "1", "-framerate", "30", "-t", f"{dur:.2f}", "-i", bp]
        chain.append(f"[{last}][{n_in}:v]overlay=0:{H - 150}:enable='between(t,{a:.2f},{b:.2f})'[b{k + 1}]")
        last = f"b{k + 1}"
        n_in += 1
    seg = os.path.join(SEG, "Admin_0.mp4")
    run([FF, "-y", "-hide_banner", *inputs, "-filter_complex", ";".join(chain) + f";[{last}]format=yuv420p[out]", "-map", "[out]", "-t", f"{dur:.2f}", *encode_args(), seg])
    print("  admin", f"{dur:.1f}s")
    return [seg]


def title_card(path, heading, sub, lines, seconds):
    im = gradient()
    dr = ImageDraw.Draw(im)
    dr.rounded_rectangle((W // 2 - 52, 250, W // 2 + 52, 354), 26, fill=AMBER)
    dr.text((W // 2, 303), "K", font=font(74, True), fill=(10, 25, 50), anchor="mm")
    dr.text((W // 2, 450), heading, font=font(78, True), fill="white", anchor="mm")
    dr.text((W // 2, 535), sub, font=font(34), fill=(170, 190, 220), anchor="mm")
    y = 640
    for line in lines:
        dr.text((W // 2, y), line, font=font(28), fill=(200, 214, 235), anchor="mm")
        y += 42
    png = path.replace(".mp4", ".png")
    im.save(png)
    run([FF, "-y", "-hide_banner", "-loop", "1", "-framerate", "30", "-t", str(seconds), "-i", png, *encode_args(), path])
    return path


def concat(files, out):
    lst = out + ".txt"
    with open(lst, "w") as f:
        for p in files:
            f.write(f"file '{p}'\n")
    run([FF, "-y", "-hide_banner", "-f", "concat", "-safe", "0", "-i", lst, "-c", "copy", "-movflags", "+faststart", out])
    os.remove(lst)


SPECS = [
    ("Worker_Demo", "Worker journey", "Language, role, phone sign-in, profile, skills, availability and account screens",
     ["Android emulator, debug build, isolated demo database", "Dummy phone numbers. The one-time code comes from the development console provider.", "No real SMS, notification or payment is involved."]),
    ("Business_User_Demo", "Business user journey", "Sign-up, worker search, worker details, subscription, contact and profile",
     ["Android emulator, debug build, isolated demo database", "Payment is simulated with a signed test webhook. No real checkout or money.", "Dummy phone numbers. No real SMS or notification."]),
    ("Admin_Demo", "Administrator console", "Secure sign-in with a second factor, then the platform management pages",
     ["Browser capture of the Angular admin console against the isolated demo API", "Demo administrator account. Dialogs are opened and closed without saving."]),
]


def main():
    finals = []
    only = sys.argv[1:]
    for name, title, sub, notes in SPECS:
        if only and name not in only:
            finals.append(os.path.join(VIDEOS, f"{name}.mp4"))
            continue
        print(name)
        card = title_card(os.path.join(SEG, f"{name}_card.mp4"), title, sub, notes, 4)
        parts = build_admin(title) if name == "Admin_Demo" else build_phone(name, title, sub, name)
        out = os.path.join(VIDEOS, f"{name}.mp4")
        concat([card] + parts, out)
        finals.append(out)
        print("  ->", out, f"{duration(out):.1f}s")
    print("Complete_Application_Demo")
    intro = title_card(os.path.join(SEG, "complete_intro.mp4"), "Zludo - Product Demonstration",
                       "Worker, business user and administrator walkthroughs",
                       ["Captured from the running application on an Android emulator and a browser.",
                        "Dummy data only. No real SMS, OTP, notification or payment."], 5)
    outro = title_card(os.path.join(SEG, "complete_outro.mp4"), "End of demonstration",
                       "Recorded against an isolated demo environment",
                       ["Features not shown here are not claimed as implemented.",
                        "See Documentation/Demo_Execution_Report.md for limitations and observations."], 5)
    out = os.path.join(VIDEOS, "Complete_Application_Demo.mp4")
    concat([intro] + finals + [outro], out)
    print("  ->", out, f"{duration(out):.1f}s")


if __name__ == "__main__":
    main()
