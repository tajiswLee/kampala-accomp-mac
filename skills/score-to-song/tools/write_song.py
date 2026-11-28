"""곡 사전(JSON 문자열을 표준입력)으로 곡 파일을 써서 사람이 읽기 좋은 모양으로 저장. 사용: write_song.py <곡.json 경로> < data.json"""
import json, sys
d = json.load(sys.stdin)
out = ["{"]
def kv(k, v): return f'  "{k}": {json.dumps(v, ensure_ascii=False)}'
items = []
for k in ["format", "title", "subtitle", "source", "key", "tempo", "transpose"]:
    if k in d: items.append(kv(k, d[k]))
items.append('  "sections": [\n' + ",\n".join("    " + json.dumps(s, ensure_ascii=False) for s in d["sections"]) + "\n  ]")
items.append('  "bars": [\n' + ",\n".join("    " + json.dumps(b) for b in d["bars"]) + "\n  ]")
if "melody" in d:
    items.append('  "melody": [\n' + ",\n".join("    " + json.dumps(m) for m in d["melody"]) + "\n  ]")
if d.get("barBoxes"):
    items.append('  "barBoxes": [\n' + ",\n".join("    " + json.dumps(b) for b in d["barBoxes"]) + "\n  ]")
for k in ["melodyOn", "order", "introBars", "introOn"]:
    if k in d: items.append(kv(k, d[k]))
if d.get("cues"):
    items.append('  "cues": [\n' + ",\n".join("    " + json.dumps(c, ensure_ascii=False) for c in d["cues"]) + "\n  ]")
items.append('  "issues": [\n' + ",\n".join("    " + json.dumps(i, ensure_ascii=False) for i in d.get("issues", [])) + "\n  ]")
items.append('  "check": [\n' + ",\n".join("    " + json.dumps(c, ensure_ascii=False) for c in d.get("check", [])) + "\n  ]")
open(sys.argv[1], "w", encoding="utf-8").write("{\n" + ",\n".join(items) + "\n}\n")
