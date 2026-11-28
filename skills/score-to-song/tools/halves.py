"""줄을 왼쪽/오른쪽 반으로 나눠 크게. 사용: rows.py와 같음 + 배율"""
import sys
from PIL import Image
sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.dirname(__import__("os").path.abspath(__file__))))  # 스킬 폴더의 find_bars
import find_bars as f
src, out, pre, scale = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
only = [int(v) for v in sys.argv[5].split(",")] if len(sys.argv) > 5 else None
im = Image.open(src).convert("L"); w, h = im.size; px = im.load()
dark = [px[x, y] < 210 for y in range(h) for x in range(w)]
for k, (top, bottom, sp) in enumerate(f.staff_systems(dark, w, h), 1):
    if only and k not in only: continue
    y0, y1 = max(0, int(top - sp * 4)), min(h, int(bottom + sp * 3))
    for s, (x0, x1) in zip("ab", [(0, w // 2 + 20), (w // 2 - 20, w)]):
        im.crop((x0, y0, x1, y1)).resize((int((x1 - x0) * scale), int((y1 - y0) * scale)), Image.LANCZOS).save(f"{out}/{pre}{k:02d}{s}.png")
