import sys, os, glob
from PIL import Image, ImageDraw
folder, out, start, end = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
files = sorted(glob.glob(os.path.join(folder, "*.png")))[start:end]
w, h, cols = 270, 480, 6
rows = (len(files) + cols - 1) // cols
sheet = Image.new("RGB", (cols * w, rows * (h + 22)), "white")
dr = ImageDraw.Draw(sheet)
for i, f in enumerate(files):
    im = Image.open(f).convert("RGB").resize((w, h))
    x, y = (i % cols) * w, (i // cols) * (h + 22)
    sheet.paste(im, (x, y + 22)); dr.text((x + 3, y + 5), os.path.basename(f)[:34], fill="black")
sheet.save(out)
