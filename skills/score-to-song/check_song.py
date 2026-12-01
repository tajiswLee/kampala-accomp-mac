"""곡 파일(format 1, 마디 묶음 measures 또는 목록 셋) 검사기. 사용: python3 -I check_song.py <곡.json> | --selftest"""
import json, os, re, sys
from fractions import Fraction

CHORD = re.compile(r"^[A-G][#b]?[A-Za-z0-9#b+()]*(/[A-G][#b]?)?$")
ISSUES = ["멜로디없음", "멜로디추정", "코드불명", "박추정", "순서추정", "칸없음"]  # SKILL.md "이슈 파일명 규칙"


def check_file(path, song):
    """파일 이름·악보 파일·issues 검사(곡 내용 검사는 check)"""
    errs = []
    folder, name = os.path.split(path)
    stem = os.path.splitext(name)[0]
    src = song.get("source")
    if src and not os.path.exists(os.path.join(folder, src)):
        errs.append(f"source 악보 파일 없음: {src}")
    if src and os.path.splitext(src)[0] != stem:
        errs.append(f"악보 파일명({src})과 곡 파일명({name})이 다름")
    issues = song.get("issues", [])
    keys = [i.get("keyword") for i in issues]
    for i in issues:
        if i.get("keyword") not in ISSUES:
            errs.append(f"모르는 이슈 키워드 {i.get('keyword')} (쓸 수 있는 것: {ISSUES})")
        if not i.get("detail"):
            errs.append(f"이슈 {i.get('keyword')}에 detail(내용)이 없음")
    if len(set(keys)) != len(keys):
        errs.append("issues에 같은 키워드가 두 번 있음")
    # 파일명 규칙(12/1 사용자 결정): <제목>(<키워드1>_<키워드2>…), 예: 임재(박추정).json. 이슈가 없으면 괄호 없이 <제목>
    expected = [k for k in ISSUES if k in keys]
    m = re.fullmatch(r"(.+?)\(([^()]*)\)", stem)
    words = m.group(2).split("_") if m else []
    if stem.startswith("!!_"):
        errs.append(f"예전 파일명 규칙(!!_) → <제목>({'_'.join(expected) or '키워드'}) 모양으로 바꿀 것")
    elif expected and not m:
        errs.append(f"issues가 있는데 파일명에 괄호 키워드가 없음 → <제목>({'_'.join(expected)})")
    elif m and words != expected:
        errs.append(f"파일명 괄호 키워드 {words} ≠ issues 키워드(표 순서) {expected}")
    if "멜로디없음" in keys and song.get("melody"):
        errs.append("멜로디없음인데 melody가 있음")
    if "칸없음" in keys and song.get("barBoxes"):
        errs.append("칸없음인데 barBoxes가 있음")
    return errs


NOTE = re.compile(r"^(r|[A-G][#b]?[0-8]):(1|2|4|8|16|32)(\.?)(t?)(~?)$")


def note_beats(token):
    """'C#4:8.' -> 박 수(4분음표=1). 형식이 틀리면 None"""
    m = NOTE.match(token)
    if not m:
        return None
    beats = Fraction(4, int(m.group(2)))
    if m.group(3):
        beats *= Fraction(3, 2)
    if m.group(4):
        beats *= Fraction(2, 3)
    return beats


def flatten(song):
    """마디 묶음(measures: [{n, bar, melody, box}])을 목록 셋(bars·melody·barBoxes)으로 풀어 같은 검사를 하게 함.
    앱(Song.decode)과 같은 규칙: 멜로디가 모두 비면 멜로디 없음, 칸이 하나라도 없으면 barBoxes 없음. 반환: (곡, 오류)"""
    ms = song.get("measures")
    if ms is None:
        return song, []
    errs = [f"measures {i}번째 마디 번호(n)가 {m.get('n')} (1부터 차례대로여야 함)" for i, m in enumerate(ms, 1) if m.get("n") != i]
    errs += [f"measures와 {k}가 함께 있음(앱은 measures만 읽음)" for k in ("bars", "melody", "barBoxes") if k in song]
    out = {k: v for k, v in song.items() if k not in ("measures", "bars", "melody", "barBoxes")}
    out["bars"] = [m.get("bar", "") for m in ms]
    melody = [m.get("melody") or "" for m in ms]
    if any(melody):
        out["melody"] = melody
    if all(m.get("box") for m in ms):
        out["barBoxes"] = [m["box"] for m in ms]
    return out, errs


def check(song):
    song, errs = flatten(song)
    for k in ("format", "title", "key", "tempo", "transpose", "sections", "bars", "order"):
        if k not in song:
            errs.append(f"필드 없음: {k}")
    if errs:
        return errs
    bars = song["bars"]
    n = len(bars)
    for i, bar in enumerate(bars, 1):
        cells = bar.split()
        if not cells:
            errs.append(f"{i}마디: 비어 있음")
            continue
        if cells[0] == ".":
            errs.append(f"{i}마디: 첫 칸은 코드여야 함")
        for c in cells:
            if c != "." and not CHORD.match(c):
                errs.append(f"{i}마디: 코드 이름 이상 '{c}'")
    melody = song.get("melody")
    if melody is not None:
        if len(melody) != n:
            errs.append(f"멜로디 마디 수 {len(melody)} ≠ 코드 마디 수 {n}")
        for i, (line, bar) in enumerate(zip(melody, bars), 1):
            beats = [note_beats(t) for t in line.split()]
            if None in beats:
                bad = [t for t, b in zip(line.split(), beats) if b is None]
                errs.append(f"{i}마디 멜로디: 표기 이상 {bad}")
            elif sum(beats) != len(bar.split()):
                errs.append(f"{i}마디 멜로디: 길이 합 {sum(beats)}박 ≠ {len(bar.split())}박")
    boxes = song.get("barBoxes")
    if boxes is not None:
        if len(boxes) != n:
            errs.append(f"barBoxes 수 {len(boxes)} ≠ 마디 수 {n}")
        for i, bx in enumerate(boxes, 1):
            if len(bx) != 4 or not (0 <= bx[0] < bx[2] <= 1 and 0 <= bx[1] < bx[3] <= 1):
                errs.append(f"{i}마디 barBoxes 이상 {bx}")
    for c in song.get("cues") or []:
        bar = c.get("bar")
        if not isinstance(bar, int) or not 1 <= bar <= n:
            errs.append(f"cues: 마디 번호 이상 {c}")
            continue
        beat = c.get("beat")
        if beat is not None and not 1 <= beat <= len(bars[bar - 1].split()):
            errs.append(f"cues: {bar}마디는 {len(bars[bar - 1].split())}박인데 beat {beat}")
        if beat is None and not song.get("melody"):
            errs.append(f"cues: {bar}마디 — 멜로디가 없는 곡은 beat를 적어야 함(자동 위치를 못 찾음)")
    starts = [s["start"] for s in song["sections"]]
    if not starts or starts[0] != 1:
        errs.append("구간은 1마디부터 시작해야 함")
    if starts != sorted(set(starts)) or any(not 1 <= s <= n for s in starts):
        errs.append(f"구간 시작 마디가 순서대로가 아니거나 범위 밖: {starts}")
    ranges = list(song["order"]) + ([song["introBars"]] if "introBars" in song else [])
    for a, b in ranges:
        if not 1 <= a <= b <= n:
            errs.append(f"마디 범위 이상 [{a}, {b}] (전체 {n}마디)")
    if not 20 <= song["tempo"] <= 300:
        errs.append(f"템포 이상: {song['tempo']}")
    return errs


def selftest():
    good = {"format": 1, "title": "t", "key": "A", "tempo": 70, "transpose": 0,
            "sections": [{"name": "1절", "start": 1}], "bars": ["A . E/G# F#m7", "D ."],
            "order": [[1, 2]], "introBars": [1, 2]}
    assert check(good) == [], check(good)
    good["melody"] = ["r:2 r:8 A3:16 A3:16~ A3:16 C#4:8 C#4:16~", "F#4:8. F#4:16 F#4:16 E4:16 E4:8"]
    assert check(good) == [], check(good)
    assert note_beats("E4:8t") == Fraction(1, 3)
    assert len(check(dict(good, melody=["A3:4", "F#4:8. F#4:16 F#4:16 E4:16 E4:8"]))) == 1  # 1마디 길이 부족
    assert len(check(dict(good, melody=["H4:1", "F#4:4 r:4"]))) == 1      # 표기 이상
    assert check(dict(good, barBoxes=[[0, 0, 0.5, 0.2], [0.5, 0, 1, 0.2]])) == []
    assert len(check(dict(good, barBoxes=[[0, 0, 0.5, 0.2]]))) == 1      # 수 부족
    bad = dict(good, bars=[". A", "H"], order=[[1, 3]], melody=None)
    assert len(check(bad)) == 3, check(bad)
    import tempfile
    with tempfile.TemporaryDirectory() as d:
        def f(name): open(os.path.join(d, name), "w").close(); return os.path.join(d, name)
        f("곡(멜로디추정_순서추정).jpg")
        iss = [{"keyword": "순서추정", "detail": "D.S. 해석"}, {"keyword": "멜로디추정", "detail": "스캔"}]
        ok = dict(good, source="곡(멜로디추정_순서추정).jpg", issues=iss)
        assert check_file(os.path.join(d, "곡(멜로디추정_순서추정).json"), ok) == [], check_file(os.path.join(d, "곡(멜로디추정_순서추정).json"), ok)
        # 괄호 안 키워드 순서가 표와 다름
        f("곡(순서추정_멜로디추정).jpg")
        assert len(check_file(os.path.join(d, "곡(순서추정_멜로디추정).json"), dict(ok, source="곡(순서추정_멜로디추정).jpg"))) == 1
        # issues가 있는데 괄호 없음 + 악보 이름 불일치
        assert len(check_file(os.path.join(d, "곡.json"), ok)) == 2
        # 예전 !!_ 규칙
        f("!!_곡_멜로디추정_순서추정.jpg")
        assert len(check_file(os.path.join(d, "!!_곡_멜로디추정_순서추정.json"), dict(ok, source="!!_곡_멜로디추정_순서추정.jpg"))) == 1
        # 이슈 없는 곡은 괄호 없이
        f("곡.png")
        assert check_file(os.path.join(d, "곡.json"), dict(good, source="곡.png")) == []
        # 멜로디없음인데 melody 있음
        f("곡(멜로디없음).jpg")
        bad = dict(ok, issues=[{"keyword": "멜로디없음", "detail": "x"}], source="곡(멜로디없음).jpg")
        assert len(check_file(os.path.join(d, "곡(멜로디없음).json"), bad)) == 1
    assert check(dict(good, cues=[{"bar": 2, "beat": 2}])) == []
    assert len(check(dict(good, cues=[{"bar": 2, "beat": 3}]))) == 1   # 2마디는 2박
    assert len(check(dict(good, cues=[{"bar": 9}]))) == 1              # 없는 마디
    # 마디 묶음 형식
    grouped = {k: v for k, v in good.items() if k not in ("bars", "melody")}
    grouped["measures"] = [{"n": i + 1, "bar": b, "melody": m, "box": [0.5 * i, 0, 0.5 * i + 0.5, 0.2]}
                           for i, (b, m) in enumerate(zip(good["bars"], good["melody"]))]
    assert check(grouped) == [], check(grouped)
    assert len(check(dict(grouped, measures=[dict(grouped["measures"][0]), dict(grouped["measures"][1], n=3)]))) == 1  # 번호
    assert len(check(dict(grouped, measures=[dict(grouped["measures"][0], melody="A3:4"), grouped["measures"][1]]))) == 1  # 길이
    print("selftest ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--selftest"]:
        selftest()
        sys.exit()
    with open(sys.argv[1], encoding="utf-8") as f:
        song = json.load(f)
    errs = check(song) + check_file(sys.argv[1], flatten(song)[0])
    for e in errs:
        print("오류:", e)
    print(f"{song.get('title')}: {len(flatten(song)[0].get('bars', []))}마디, 오류 {len(errs)}개")
    sys.exit(1 if errs else 0)
