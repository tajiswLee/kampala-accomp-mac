"""악보를 오선 줄 단위로 잘라 확대 저장. 사용: python3 -I rows.py <이미지> <출력폴더> <접두어> <배율> [위여백칸 아래여백칸]"""
import sys
from PIL import Image
sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.dirname(__import__("os").path.abspath(__file__))))  # 스킬 폴더의 find_bars
import find_bars as f
src, out, pre, scale = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
im = Image.open(src).convert("L"); w, h = im.size; px = im.load()
dark = [px[x, y] < 210 for y in range(h) for x in range(w)]
systems = f.staff_systems(dark, w, h)
for k, (top, bottom, sp) in enumerate(systems, 1):
    y0, y1 = max(0, int(top - sp * 5)), min(h, int(bottom + sp * 4.5))
    im.crop((0, y0, w, y1)).resize((int(w * scale), int((y1 - y0) * scale)), Image.LANCZOS).save(f"{out}/{pre}{k:02d}.png")
print(len(systems), "줄", [round(t) for t, b, s in systems])
