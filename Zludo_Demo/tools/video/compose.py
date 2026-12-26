import json, subprocess, os, textwrap
from PIL import Image, ImageDraw, ImageFont, ImageFilter

FF = "/tmp/demo/ffmpeg"
W, H = 1920, 1080
BOLD = "/System/Library/Fonts/Supplemental/Arial Bold.ttf"
REG = "/System/Library/Fonts/Supplemental/Arial Unicode.ttf"
def font(p, s):
    f = ImageFont.truetype("/System/Library/Fonts/SFNS.ttf", s)
    f.set_variation_by_name("Bold" if p == BOLD else "Regular")
    return f
logo = Image.open("/tmp/logo_1024.png").convert("RGBA")

def gradient():
    img = Image.new("RGB", (W, H))
    px = img.load()
    c1, c2 = (62, 24, 150), (124, 77, 255)
    for y in range(H):
        for x in range(0, W):
            t = (x / W * 0.6 + y / H * 0.4)
            px[x, y] = tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(3))
    return img
BG = gradient()

def rrect(d, box, r, fill, outline=None, width=1):
    d.rounded_rectangle(box, r, fill=fill, outline=outline, width=width)

def logo_at(img, size, xy):
    l = logo.resize((size, size), Image.LANCZOS)
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size, size), size // 4, fill=255)
    img.paste(l, xy, mask)

def wrap(d, text, f, maxw):
    words, lines, cur = text.split(), [], ""
    for w in words:
        t = (cur + " " + w).strip()
        if d.textlength(t, font=f) <= maxw: cur = t
        else: lines.append(cur); cur = w
    lines.append(cur)
    return lines

def phone_bg(path, part, who, text, i, n):
    img = BG.copy(); d = ImageDraw.Draw(img, "RGBA")
    # bezel
    rrect(d, (118, 30, 118 + 540 + 44, 30 + 960 + 44), 44, (15, 12, 30, 255))
    rrect(d, (118, 30, 118 + 584, 30 + 1004), 44, None, (255, 255, 255, 60), 2)
    logo_at(img, 72, (W - 140, 40))
    d.text((W - 380, 60), "Zludo", font=font(BOLD, 40), fill="white")
    # panel
    px0, px1 = 780, 1820
    rrect(d, (px0, 180, px1, 900), 36, (255, 255, 255, 30))
    chip_f = font(BOLD, 28)
    label = f"{part}  \u2022  {who}"
    cw = d.textlength(label, font=chip_f) + 48
    rrect(d, (px0 + 48, 224, px0 + 48 + cw, 224 + 54), 27, (255, 255, 255, 255))
    d.text((px0 + 72, 232), label, font=chip_f, fill=(76, 36, 180))
    d.text((px0 + 48, 310), f"Step {i} of {n}", font=font(REG, 30), fill=(225, 215, 255))
    f = font(BOLD, 58)
    lines = wrap(d, text, f, px1 - px0 - 96)
    y = 380
    for ln in lines:
        d.text((px0 + 48, y), ln, font=f, fill="white"); y += 76
    # progress
    bx0, bx1, by = px0 + 48, px1 - 48, 850
    rrect(d, (bx0, by, bx1, by + 12), 6, (255, 255, 255, 60))
    rrect(d, (bx0, by, bx0 + int((bx1 - bx0) * i / n), by + 12), 6, (255, 255, 255, 255))
    img.save(path)

def admin_bg(path, text, i, n):
    img = BG.copy(); d = ImageDraw.Draw(img, "RGBA")
    rrect(d, (150, 14, 1770, 934), 18, (15, 12, 30, 255))
    rrect(d, (150, 960, 1770, 1056), 28, (255, 255, 255, 255))
    f = font(BOLD, 40)
    lines = wrap(d, text, f, 1480)
    tw = max(d.textlength(l, font=f) for l in lines)
    y = 1008 - 25 * len(lines)
    for ln in lines:
        d.text((960 - d.textlength(ln, font=f) / 2, y), ln, font=f, fill=(62, 24, 150)); y += 52
    # chip
    c = f"ADMIN  \u2022  Step {i} of {n}"
    cf = font(BOLD, 24)
    d.text((170, 922 + 0), "", font=cf)
    img.save(path)

def card(path, title, sub, bullets=None, small=None):
    img = BG.copy(); d = ImageDraw.Draw(img, "RGBA")
    if bullets is None:
        logo_at(img, 220, (W // 2 - 110, 190))
        tf = font(BOLD, 110); tw = d.textlength(title, font=tf)
        d.text((W / 2 - tw / 2, 450), title, font=tf, fill="white")
        sf = font(REG, 46); sw = d.textlength(sub, font=sf)
        d.text((W / 2 - sw / 2, 600), sub, font=sf, fill=(235, 226, 255))
        if small:
            smf = font(REG, 34); sw = d.textlength(small, font=smf)
            d.text((W / 2 - sw / 2, 760), small, font=smf, fill=(210, 195, 255))
    else:
        logo_at(img, 90, (120, 70))
        d.text((240, 80), title, font=font(BOLD, 64), fill="white")
        d.text((240, 160), sub, font=font(REG, 34), fill=(225, 215, 255))
        y = 300
        for k, (h, t) in enumerate(bullets, 1):
            rrect(d, (200, y, 1720, y + 150), 30, (255, 255, 255, 36))
            d.ellipse((240, y + 35, 320, y + 115), fill="white")
            nf = font(BOLD, 48); d.text((280 - d.textlength(str(k), font=nf) / 2, y + 44), str(k), font=nf, fill=(76, 36, 180))
            d.text((360, y + 28), h, font=font(BOLD, 44), fill="white")
            d.text((360, y + 88), t, font=font(REG, 32), fill=(228, 218, 255))
            y += 180
    img.save(path)

def run(*a):
    subprocess.run([FF, "-y", "-hide_banner", "-loglevel", "error", *a], check=True)

segs = []
def still(png, dur, name):
    out = f"/tmp/demo/seg/{name}.mp4"
    run("-loop", "1", "-t", str(dur), "-i", png, "-vf", "fps=25,format=yuv420p", "-c:v", "libx264", "-preset", "medium", "-crf", "20", out)
    segs.append(out)

def clip(src, bgpng, start, dur, speed, name, phone):
    out = f"/tmp/demo/seg/{name}.mp4"
    if phone:
        fc = f"[1:v]fps=25,tpad=stop_mode=clone:stop_duration=20,trim=start={start}:duration={dur},setpts=(PTS-STARTPTS)/{speed},fps=25,scale=540:960:flags=lanczos[v];[0:v][v]overlay=140:52:shortest=1,format=yuv420p"
    else:
        fc = f"[1:v]fps=25,tpad=stop_mode=clone:stop_duration=20,trim=start={start}:duration={dur},setpts=(PTS-STARTPTS)/{speed},fps=25,scale=1600:900:flags=lanczos[v];[0:v][v]overlay=160:24:shortest=1,format=yuv420p"
    run("-loop", "1", "-i", bgpng, "-i", src, "-filter_complex", fc, "-c:v", "libx264", "-preset", "medium", "-crf", "21", "-t", str(dur / speed), out)
    segs.append(out)

os.makedirs("/tmp/demo/png", exist_ok=True)
card("/tmp/demo/png/title.png", "Zludo", "Find trusted workers near you", small="Product demo  \u2022  one complete use case")
still("/tmp/demo/png/title.png", 4, "title")
card("/tmp/demo/png/story.png", "The use case", "Ramesh, an electrician, gets hired by Sunita, a hardware shop owner",
     [("Ramesh joins as a worker", "Signs up with OTP, adds his skill and goes Available."),
      ("Sunita joins as a business", "Searches for an electrician near her shop."),
      ("She subscribes and contacts him", "Pays for a plan and unlocks his phone number."),
      ("The admin team oversees it all", "Workers, businesses, payments and audit logs in one console.")])
still("/tmp/demo/png/story.png", 8, "story")

def speed_for(d): return max(1.0, min(1.8, d / 6.0))

def scene(name, jsonf, src, part, who, phone=True, off=0, total=None):
    data = json.load(open(jsonf)); caps = data["caps"]; end = data["end"]
    n = total or len(caps)
    for k, (t, text) in enumerate(caps):
        nxt = caps[k + 1][0] if k + 1 < len(caps) else end
        dur = max(1.5, nxt - t)
        bg = f"/tmp/demo/png/{name}_{k}.png"
        if phone: phone_bg(bg, part, who, text, off + k + 1, n)
        else: admin_bg(bg, text, off + k + 1, n)
        sp = 1.0 if not phone else speed_for(dur)
        clip(src, bg, t, dur, sp, f"{name}_{k}", phone)
    return n

scene("A", "/tmp/demo/sceneA.json", "/tmp/demo/sceneA.mp4", "WORKER", "Ramesh, electrician")
scene("B1", "/tmp/demo/sceneB1.json", "/tmp/demo/sceneB1.mp4", "BUSINESS", "Sunita Hardware", off=0, total=16)
# B2 continues the business story; merge into same step count by its own numbering
scene("B2", "/tmp/demo/sceneB2.json", "/tmp/demo/sceneB2.mp4", "BUSINESS", "Sunita Hardware", off=13, total=16)
scene("AD", "/tmp/demo/admin.json", "/tmp/demo/admin.webm", "ADMIN", "", phone=False)
card("/tmp/demo/png/outro.png", "Thank you", "Zludo connects skilled workers with the businesses that need them", small="Worker app  \u2022  Business app  \u2022  Admin console")
still("/tmp/demo/png/outro.png", 5, "outro")

lst = "/tmp/demo/seg/list.txt"
open(lst, "w").write("".join(f"file '{s}'\n" for s in segs))
out = "/Users/tkm09082/Learning_buddy/Own_app/Zludo_Demo/Videos/Zludo_Use_Case_Demo.mp4"
run("-f", "concat", "-safe", "0", "-i", lst, "-c:v", "libx264", "-preset", "medium", "-crf", "22", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out)
print("done", out)
