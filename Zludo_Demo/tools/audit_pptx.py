"""Structural layout audit for the generated PPTX: text fit (conservative Arial metrics), bounds, picture count."""
import sys
from pptx import Presentation
from pptx.util import Emu
from PIL import ImageFont

path = sys.argv[1]
prs = Presentation(path)
FONT = "/System/Library/Fonts/Supplemental/Arial.ttf"
BOLD = "/System/Library/Fonts/Supplemental/Arial Bold.ttf"
SW, SH = prs.slide_width, prs.slide_height
problems = 0
for n, sl in enumerate(prs.slides, 1):
    pics = 0
    for sh in sl.shapes:
        if sh.shape_type == 13:
            pics += 1
        if sh.left is None or sh.width is None:
            continue
        if sh.left < 0 or sh.top < 0 or sh.left + sh.width > SW + 10 or sh.top + sh.height > SH + 10:
            print(f"slide {n}: shape out of bounds: {sh.name} {Emu(sh.left).inches:.2f},{Emu(sh.top).inches:.2f} {Emu(sh.width).inches:.2f}x{Emu(sh.height).inches:.2f}")
            problems += 1
        if not sh.has_text_frame or not sh.text_frame.text.strip() or sh.width == 0:
            continue
        tf = sh.text_frame
        avail_w = Emu(sh.width).pt - 8
        total_h = 0
        for p in tf.paragraphs:
            if not p.runs:
                continue
            r = p.runs[0]
            size = r.font.size.pt
            f = ImageFont.truetype(BOLD if r.font.bold else FONT, int(round(size * 4)))  # 4x for precision
            words = "".join(x.text for x in p.runs).split()
            lines, cur = 1, ""
            for w in words:
                t = (cur + " " + w).strip()
                if f.getlength(t) / 4 <= avail_w:
                    cur = t
                else:
                    lines += 1
                    cur = w
            gap = (p.space_after.pt if p.space_after else 0)
            total_h += lines * size * 1.2 + gap
        box_h = Emu(sh.height).pt
        # text boxes created with 0 height auto-grow; only flag shapes with explicit height and overflow beyond 10%
        if total_h > box_h * 1.1 + 6 and box_h > 1:
            # compare against bottom of slide instead for free text boxes
            bottom = Emu(sh.top).pt + total_h
            if sh.shape_type == 17 and bottom < Emu(SH).pt - 40:  # textbox: grows downwards, fine unless it hits the footer
                continue
            print(f"slide {n}: text may overflow ({total_h:.0f}pt needed, {box_h:.0f}pt box): {tf.text[:60]!r}")
            problems += 1
    print(f"slide {n}: {len(sl.shapes)} shapes, {pics} pictures")
print("problems:", problems)


# ---- overlap audit (estimated text heights for auto-growing text boxes)
def est_height(sh):
    tf = sh.text_frame
    avail_w = Emu(sh.width).pt - 8
    total = 0
    for p in tf.paragraphs:
        if not p.runs:
            continue
        r = p.runs[0]
        size = r.font.size.pt
        f = ImageFont.truetype(BOLD if r.font.bold else FONT, int(round(size * 4)))
        lines, cur = 1, ""
        for w in "".join(x.text for x in p.runs).split():
            t = (cur + " " + w).strip()
            if f.getlength(t) / 4 <= avail_w:
                cur = t
            else:
                lines += 1
                cur = w
        total += lines * size * 1.2 + (p.space_after.pt if p.space_after else 0)
    return total + 6


ov = 0
for n, sl in enumerate(prs.slides, 1):
    rects = []
    for sh in sl.shapes:
        if sh.width is None or sh.width == 0:
            continue
        l, t, w, h = Emu(sh.left).pt, Emu(sh.top).pt, Emu(sh.width).pt, Emu(sh.height).pt
        kind = "pic" if sh.shape_type == 13 else ("text" if sh.shape_type == 17 and sh.text_frame.text.strip() else "shape")
        if kind == "text":
            h = max(est_height(sh), 1) if h < est_height(sh) else h
            h = est_height(sh)
        rects.append((kind, sh, l, t, w, h))
    texts = [r for r in rects if r[0] == "text"]
    others = [r for r in rects if r[0] in ("pic",) or (r[0] == "shape" and r[1].has_text_frame and r[1].text_frame.text.strip())]
    for _, a, al, at, aw, ah in texts:
        for kind, b, bl, bt, bw, bh in others + [r for r in texts if r[1] is not a]:
            if b is a:
                continue
            ix = min(al + aw, bl + bw) - max(al, bl)
            iy = min(at + ah, bt + bh) - max(at, bt)
            if ix > 4 and iy > 4:
                print(f"slide {n}: overlap text {a.text_frame.text[:40]!r} with {kind} {(b.text_frame.text[:30] if b.has_text_frame else b.name)!r}  ({ix:.0f}x{iy:.0f}pt)")
                ov += 1
print("overlaps:", ov)
