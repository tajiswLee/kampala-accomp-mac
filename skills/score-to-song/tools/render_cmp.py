"""원본 줄 아래에 받아 적은 멜로디·코드를 그려 비교 그림을 만든다.
사용: render_cmp.py <곡.json> <이미지> <줄번호(1부터)> <첫 마디 번호> <마디 수> <출력.png>"""
import json, sys
from PIL import Image, ImageDraw, ImageFont
sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.dirname(__import__("os").path.abspath(__file__))))  # 스킬 폴더의 find_bars
import find_bars as f
song = json.load(open(sys.argv[1], encoding="utf-8"))
im = Image.open(sys.argv[2]).convert("L"); w, h = im.size; px = im.load()
row, first, count, out = int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]), sys.argv[6]
dark = [px[x, y] < 210 for y in range(h) for x in range(w)]
top, bottom, sp = f.staff_systems(dark, w, h)[row - 1]
boxes = song.get("barBoxes")
y0, y1 = int(top - sp * 5), int(bottom + sp * 4)
scale = 3
orig = im.crop((0, y0, w, y1)).resize((w * scale, (y1 - y0) * scale))
H = (y1 - y0) * scale
canvas = Image.new("L", (w * scale, H * 2), 255); canvas.paste(orig, (0, 0))
d = ImageDraw.Draw(canvas)
try: font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", 30)
except Exception: font = ImageFont.load_default()
ls = sp * scale; base = H + (top - y0) * scale  # 맨윗줄(F5) 위치
for k in range(5): d.line([(0, base + k * ls), (w * scale, base + k * ls)], fill=0, width=2)
STEP = {"C": 0, "D": 1, "E": 2, "F": 3, "G": 4, "A": 5, "B": 6}
def ypos(n):  # F5 = 맨윗줄, 한 음계 = 반 칸
    step = STEP[n[0]] + 7 * int(n[-1]); f5 = STEP["F"] + 7 * 5
    return base + (f5 - step) * ls / 2
for i in range(count):
    b = first + i
    x0, x1 = (boxes[b - 1][0] * w * scale, boxes[b - 1][2] * w * scale) if boxes else (i * w * scale / count, (i + 1) * w * scale / count)
    d.line([(x0, base), (x0, base + 4 * ls)], fill=0, width=2)
    beats = len(song["bars"][b - 1].split()); left = x0 + (x1 - x0) * 0.08; span = (x1 - x0) * 0.9
    for j, c in enumerate(song["bars"][b - 1].split()):
        if c != ".": d.text((left + span * j / beats, base - 3.5 * ls), c, fill=0, font=font)
    pos = 0.0
    for tok in song.get("melody", [""] * len(song["bars"]))[b - 1].split():
        n, dur = tok.split(":"); dd = dur.rstrip("~"); t = dd.endswith("t"); dd = dd.rstrip("t"); dot = dd.endswith("."); dd = dd.rstrip(".")
        beat = 4 / int(dd) * (1.5 if dot else 1) * (2 / 3 if t else 1)
        x = left + span * pos / beats
        if n != "r":
            y = ypos(n); r = ls * 0.55
            d.ellipse([x - r * 1.2, y - r, x + r * 1.2, y + r], fill=0 if int(dd) >= 4 else None, outline=0, width=3)
            d.text((x - 12, base + 5 * ls + (i % 2) * 0), n.replace("#", "♯"), fill=0, font=font)
        else:
            d.text((x - 6, base + 1.5 * ls), "r", fill=0, font=font)
        pos += beat
canvas.save(out)
