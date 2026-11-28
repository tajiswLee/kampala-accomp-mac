"""줄 단위로 잘라 확대하고 위쪽에 원본 x 눈금(10px마다 짧게, 50px마다 숫자)을 그린다."""
import sys
from PIL import Image, ImageDraw
sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.dirname(__import__("os").path.abspath(__file__))))  # 스킬 폴더의 find_bars
import find_bars as f
src, out, pre, scale = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
im = Image.open(src).convert("L"); w, h = im.size; px = im.load()
dark = [px[x, y] < 210 for y in range(h) for x in range(w)]
for k, (top, bottom, sp) in enumerate(f.staff_systems(dark, w, h), 1):
    y0, y1 = max(0, int(top - sp * 5)), min(h, int(bottom + sp * 3))
    c = im.crop((0, y0, w, y1)).resize((int(w * scale), int((y1 - y0) * scale)), Image.LANCZOS)
    canvas = Image.new("L", (c.width, c.height + 30), 255); canvas.paste(c, (0, 30))
    d = ImageDraw.Draw(canvas)
    for x in range(0, w, 10):
        d.line([(x * scale, 0 if x % 50 == 0 else 18), (x * scale, 28)], fill=0, width=1)
        if x % 50 == 0: d.text((x * scale + 2, 0), str(x), fill=0)
    canvas.save(f"{out}/{pre}{k:02d}.png")
