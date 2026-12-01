"""곡 사전(JSON 문자열을 표준입력)으로 곡 파일을 써서 사람이 읽기 좋은 모양으로 저장. 사용: write_song.py <곡.json 경로> < data.json
입력은 목록 셋(bars·melody·barBoxes)이나 마디 묶음(measures) 어느 쪽이든 받고, 마디 묶음으로 쓴다(마디 한 줄: n·bar·melody·box)."""
import json, sys
d = json.load(sys.stdin)
if "measures" in d:
    ms = d["measures"]
else:
    mel, box = d.get("melody") or [], d.get("barBoxes") or []
    ms = [{"n": i + 1, "bar": b, **({"melody": mel[i]} if i < len(mel) else {}), **({"box": box[i]} if i < len(box) else {})}
          for i, b in enumerate(d["bars"])]
def kv(k, v): return f'  "{k}": {json.dumps(v, ensure_ascii=False)}'
items = []
for k in ["format", "title", "subtitle", "source", "key", "tempo", "transpose"]:
    if k in d: items.append(kv(k, d[k]))
items.append('  "sections": [\n' + ",\n".join("    " + json.dumps(s, ensure_ascii=False) for s in d["sections"]) + "\n  ]")
# 열을 맞춰 사람이 마디 번호로 찾아 고치기 쉽게
wn = len(str(len(ms))) + 1
wb = max(len(json.dumps(m["bar"], ensure_ascii=False)) for m in ms) + 1
wm = max((len(json.dumps(m["melody"], ensure_ascii=False)) for m in ms if "melody" in m), default=0) + 1
def line(m):
    s = '{ "n": ' + f'{m["n"]},'.ljust(wn + 1) + ' "bar": ' + (json.dumps(m["bar"], ensure_ascii=False) + ",").ljust(wb + 1)
    if "melody" in m: s += ' "melody": ' + (json.dumps(m["melody"], ensure_ascii=False) + ("," if "box" in m else "")).ljust(wm + 1)
    if "box" in m: s += ' "box": ' + json.dumps(m["box"])
    return s.rstrip(", ") + " }"
items.append('  "measures": [\n' + ",\n".join("    " + line(m) for m in ms) + "\n  ]")
for k in ["melodyOn", "order", "introBars", "introOn"]:
    if k in d: items.append(kv(k, d[k]))
if d.get("cues"):
    items.append('  "cues": [\n' + ",\n".join("    " + json.dumps(c, ensure_ascii=False) for c in d["cues"]) + "\n  ]")
items.append('  "issues": [\n' + ",\n".join("    " + json.dumps(i, ensure_ascii=False) for i in d.get("issues", [])) + "\n  ]")
items.append('  "check": [\n' + ",\n".join("    " + json.dumps(c, ensure_ascii=False) for c in d.get("check", [])) + "\n  ]")
open(sys.argv[1], "w", encoding="utf-8").write("{\n" + ",\n".join(items) + "\n}\n")
