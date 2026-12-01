"""악보 이미지에서 마디 위치를 찾아 곡 파일의 barBoxes를 만든다.

사용: python3 -I find_bars.py <악보 이미지> <곡.json> --rows 4,3,3,... [--write] [--preview <png>]
- 오선(5줄 묶음)을 줄 단위로 찾고, 오선 높이 전체를 덮는 세로줄을 마디선으로 본다.
- --cuts: 자동 선택이 틀릴 때 줄마다 마디선 x(원본 픽셀)를 직접 지정. 예: --cuts "150,290,410;216,325,426"
  후보 x는 이 스크립트를 --rows 없이 고치지 말고, 악보 확대 그림의 코드 위치와 맞춰 고른다
- --rows: 줄(오선)마다 마디 수(악보를 읽으며 센 값). 후보 중 마디선다운 것을 그 수만큼 고른다. 없으면 기준값으로 추정(덜 정확)
- 찾은 마디 수가 곡 파일의 마디 수와 다르면 줄마다 찾은 수를 보여 주고 멈춘다(쓰지 않음).
- --write: 곡 파일에 마디 칸(이미지 크기 대비 0~1 비율 [x0, y0, x1, y1])을 넣는다. 마디 묶음(measures) 형식이면 각 마디의 "box", 목록 형식이면 "barBoxes"
- --preview: 찾은 마디 칸을 악보 위에 그려 저장(눈으로 확인용).
"""
import json, re, sys
from PIL import Image, ImageDraw


def staff_systems(dark, w, h):
    """오선(5줄 묶음)을 찾는다. 반환: [(맨윗줄 y, 맨아랫줄 y, 줄 간격)]
    가로로 절반 넘게 검은 행을 줄 후보로 본다. 빔(굵은 가로 막대)이 오선과 겹쳐 두꺼운 덩어리가 되면
    덩어리 안 어디든 줄일 수 있으니, 같은 간격으로 5개가 놓이는 자리를 찾는다."""
    rows = [y for y in range(h) if sum(dark[y * w + x] for x in range(w)) > w * 0.5]
    runs = []
    for y in rows:
        if runs and y - runs[-1][1] <= 1:
            runs[-1][1] = y
        else:
            runs.append([y, y])

    def hit(y):  # y가 어떤 덩어리 안(±1)에 있나
        return any(a - 1 <= y <= b + 1 for a, b in runs)

    # 1차: 5줄이 모두 얇게 보이는 깨끗한 오선에서 줄 간격을 잰다
    thin = [((a + b) / 2) for a, b in runs if b - a <= 2]
    clean = []
    for i in range(len(thin) - 4):
        gaps = [thin[i + k + 1] - thin[i + k] for k in range(4)]
        if max(gaps) - min(gaps) <= 1.5 and 4 <= min(gaps) <= 15:
            clean.append(sum(gaps) / 4)
    clean.sort()
    spacings = [clean[len(clean) // 2]] if clean else [x / 2 for x in range(8, 30)]

    systems, last = [], -1
    for a, b in runs:
        y0 = (a + b) / 2 if b - a <= 2 else a + 1  # 얇으면 가운데, 두꺼우면 윗부분을 맨윗줄 후보로
        if y0 <= last:
            continue
        for sp in spacings:   # 2차: 그 간격으로 5줄이 놓이는 자리(빔에 묻힌 줄 허용)
            if all(hit(round(y0 + k * sp)) for k in range(1, 5)):
                bottom = y0 + 4 * sp
                # 아랫줄도 얇은 덩어리면 그 가운데로 맞춤
                for c, d in runs:
                    if c - 1 <= bottom <= d + 1 and d - c <= 2:
                        bottom = (c + d) / 2
                systems.append((y0, bottom, (bottom - y0) / 4))
                last = bottom + sp
                break
    return systems


def barlines(dark, w, top, bottom, strict=True):
    """마디선 후보 [(왼쪽 x, 오른쪽 x, 끝 잉크)]. 끝 잉크가 작을수록 마디선답다.
    후보: 맨 윗줄~아랫줄에 딱 맞게 이어진 세로줄(오선 밖까지 이어진 것은 음표 기둥이라 뺌).
    끝 잉크: 세로줄 양옆, 맨 윗줄·아랫줄 근처의 잉크(오선 제외). 음표 기둥은 끝에 음표 머리가 붙어 크다(12~47),
    마디선은 0~7(옆에 박자표가 붙으면 12~16) — 「주님의 선하심」으로 측정."""
    t, b = int(round(top)), int(round(bottom))
    # strict=False: 오선 밖 검사를 뺌(배경 워터마크가 오선 위아래를 덮는 악보용)
    cols = [x for x in range(w) if all(dark[y * w + x] for y in range(t, b + 1))
            and (not strict or (not dark[(t - 2) * w + x] and not dark[(b + 2) * w + x]))]
    groups = []
    for x in cols:
        if groups and x - groups[-1][-1] <= 4:
            groups[-1].append(x)
        else:
            groups.append([x])
    staff = {y for y in range(t, b + 1) if sum(dark[y * w + x] for x in range(w)) > w * 0.5}
    ends = [y for y in list(range(b - 4, b + 5)) + list(range(t - 4, t + 5)) if all(abs(y - s) > 1 for s in staff)]

    def ink(x0, x1):
        return sum(dark[y * w + x] for y in ends for x in range(max(0, x0), min(w, x1)))

    return [(g[0], g[-1], ink(g[0] - 6, g[0]) + ink(g[-1] + 1, g[-1] + 7)) for g in groups]


def main():
    args = sys.argv[1:]
    image, song_path = args[0], args[1]
    im = Image.open(image).convert("L")
    w, h = im.size
    px = im.load()
    dark = [px[x, y] < 210 for y in range(h) for x in range(w)]  # 오선이 옅은 회색(190~210)인 악보가 있음  # 오선이 옅은 회색(190~210)인 악보가 있음
    song = json.load(open(song_path, encoding="utf-8"))
    n = len(song["measures"]) if "measures" in song else len(song["bars"])

    rows = [int(v) for v in args[args.index("--rows") + 1].split(",")] if "--rows" in args else None
    # --cuts: 자동 선택이 틀리는 악보(기울어진 스캔 등)용. 줄마다 마디선 x(원본 픽셀)를 ;로 줄 구분해 직접 준다
    cuts = [[int(v) for v in r.split(",") if v] for r in args[args.index("--cuts") + 1].split(";")] if "--cuts" in args else None
    boxes, counts = [], []
    for k, (top, bottom, sp) in enumerate(staff_systems(dark, w, h)):
        cands = barlines(dark, w, top, bottom)
        if rows and k < len(rows) and len(cands) < rows[k]:  # 후보가 모자라면 오선 밖 검사 없이 다시
            cands = barlines(dark, w, top, bottom, strict=False)
        if not cands:
            continue
        left = min(x for x in range(w) if dark[int(top) * w + x])
        right = max(x for x in range(w) if dark[int(top) * w + x])
        if right - cands[-1][1] > sp * 2:                         # 줄 끝 세로줄이 흐려 못 찾으면 오선 끝을 줄 끝으로
            cands.append((right, right, 0))
        end = cands[-1]                                            # 맨 오른쪽은 줄 끝 세로줄
        inner = [c for c in cands[:-1] if c[0] - left > sp * 10]   # 첫머리 음자리표·조표·박자표 영역은 제외
        if cuts and k < len(cuts):
            inner = [(x, x, 0) for x in cuts[k]]
        elif rows and k < len(rows):
            inner = sorted(sorted(inner, key=lambda c: c[2])[:rows[k] - 1])  # 끝 잉크가 작은 순으로 마디 수만큼
        else:
            inner = [c for c in inner if c[2] <= 7]
        edges = [left] + [c[1] for c in inner] + [end[1]]
        y0, y1 = top - sp * 3.5, bottom + sp * 4  # 위 코드 이름 ~ 아래 가사까지
        for a, b in zip(edges, edges[1:]):
            boxes.append([round(a / w, 4), round(max(0, y0) / h, 4), round(b / w, 4), round(min(h, y1) / h, 4)])
        counts.append(len(edges) - 1)

    print(f"줄 {len(counts)}개, 줄별 마디 {counts}, 합 {sum(counts)} / 곡 파일 {n}")
    if "--preview" in args:
        out = args[args.index("--preview") + 1]
        rgb = im.convert("RGB")
        d = ImageDraw.Draw(rgb)
        for i, (a, b, c, e) in enumerate(boxes, 1):
            d.rectangle([a * w, b * h, c * w, e * h], outline=(230, 80, 0), width=2)
            d.text((a * w + 3, b * h + 2), str(i), fill=(230, 80, 0))
        rgb.save(out)
    if sum(counts) != n:
        sys.exit("마디 수가 맞지 않아 쓰지 않음. 줄별 마디 수를 악보와 비교해 확인할 것")
    if "--write" in args and "measures" in song:
        # 마디 묶음 형식: 각 마디의 box만 바꾸고 tools/write_song.py 모양으로 다시 씀
        import subprocess
        for m, b in zip(song["measures"], boxes):
            m["box"] = b
        here = __file__.rsplit("/", 1)[0]
        subprocess.run([sys.executable, "-I", f"{here}/tools/write_song.py", song_path],
                       input=json.dumps(song, ensure_ascii=False), text=True, check=True)
        print("measures의 box 씀")
    elif "--write" in args:
        text = open(song_path, encoding="utf-8").read()
        block = '  "barBoxes": [\n' + ",\n".join(f"    {b}" for b in boxes) + "\n  ],\n"
        text = re.sub(r'  "barBoxes": \[.*?\n  \],\n', "", text, flags=re.S)  # 있으면 바꿈
        text = text.replace('  "order":', block + '  "order":', 1)
        open(song_path, "w", encoding="utf-8").write(text)
        print("barBoxes 씀")


if __name__ == "__main__":
    main()
