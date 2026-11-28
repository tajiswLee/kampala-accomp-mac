"""멜로디·코드 맞음 정도: 박 시작에 울리는 멜로디 음이 그때 코드의 구성음인 비율. 사용: fit.py <곡.json>..."""
import json, re, sys
PC = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
def pc(n):
    v = PC[n[0]] + (1 if n[1:2] == "#" else -1 if n[1:2] == "b" else 0)
    return v % 12
def chord_tones(name):
    name = name.split("/")[0]
    root = pc(name); q = name[2:] if name[1:2] in "#b" and len(name) > 1 else name[1:]
    third = 3 if q.startswith("m") and not q.startswith("maj") else 4
    if "sus4" in q: third = 5
    if "sus2" in q: third = 2
    t = {0, third, 7}
    if "maj7" in q: t.add(11)
    elif "7" in q: t.add(10)
    if "6" in q: t.add(9)
    if "add9" in q or "9" in q: t.add(2)
    return {(root + i) % 12 for i in t}
def beats(tok):
    d = tok.split(":")[1].rstrip("~")
    t = d.endswith("t"); d = d.rstrip("t"); dot = d.endswith("."); d = d.rstrip(".")
    return 4 / int(d) * (1.5 if dot else 1) * (2 / 3 if t else 1)
for path in sys.argv[1:]:
    s = json.load(open(path, encoding="utf-8"))
    if "melody" not in s: print(s["title"], ": 멜로디 없음"); continue
    hit = tot = 0; bad = []
    for i, (bar, mel) in enumerate(zip(s["bars"], s["melody"]), 1):
        cells = bar.split(); cur = None; chords = []
        for c in cells: cur = c if c != "." else cur; chords.append(cur)
        pos = 0.0
        for tok in mel.split():
            b = beats(tok); n = tok.split(":")[0]
            if n != "r" and abs(pos - round(pos)) < 1e-6 and int(round(pos)) < len(chords):
                ok = pc(n) in chord_tones(chords[int(round(pos))]); tot += 1; hit += ok
                if not ok: bad.append(f"{i}마디 {int(pos)+1}박 {n}/{chords[int(round(pos))]}")
            pos += b
    print(f"{s['title']}: 박 시작 멜로디 음 {tot}개 중 코드 구성음 {hit} ({hit/tot:.0%})")
    print("   안 맞는 곳:", ", ".join(bad[:14]), "..." if len(bad) > 14 else "")
