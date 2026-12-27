# SPDX-License-Identifier: MIT
"""汉字音对应的统计，课文里引用的数字都由这里算出。

谚文和普通话读音来自 TeX Live 自带的两个宏包，不用另外下载：
  xetexko 的 hanja_hangul.tab       汉字 → 谚文读音，每字一个读音
  xpinyin 的 xpinyin-database.def   汉字 → 普通话读音，取第一个
日语音读在 data/onyomi.tsv，取自日本《常用漢字表》（平成 22 年内閣告示第 2 号），共 2,136 字。
在装了这两个包的 TeX Live 里运行：python3 tools/hanja_stat.py
"""
import collections
import os
import re
import sys
import unicodedata

ROOT = sys.argv[1] if len(sys.argv) > 1 else "/usr/local/texlive/2026/texmf-dist"
INITIALS = "ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ"
FINALS = ["无"] + list("ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ")
VOWELS = "ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ"
ASPIRATED = set("ㅊㅋㅌㅍ")


def load_korean():
    table = {}
    with open(f"{ROOT}/tex/xetex/xetexko/hanja_hangul.tab") as f:
        for i, line in enumerate(f):
            code = int(line)
            if 0xAC00 <= code <= 0xD7A3:
                table[chr(0x4E00 + i)] = chr(code)
    return table


def load_mandarin():
    with open(f"{ROOT}/tex/latex/xpinyin/xpinyin-database.def", encoding="utf-8") as f:
        text = f.read()
    table = {m[1]: m[2].split(",")[0].strip() for m in re.finditer(r"\\XPYU\{(.)\}\{\d+\}\{([^}]+)\}", text)}
    table.update({"了": "liǎo", "徵": "zhēng"})  # 多音字，xpinyin 先列的 le、zhǐ 和日语、韩语的读音对不上
    return table


def in_charset(char, encoding, low, high):
    try:
        b = char.encode(encoding)
    except UnicodeEncodeError:
        return False
    return len(b) == 2 and low <= b[0] <= high


def split_syllable(s):
    n = ord(s) - 0xAC00
    return INITIALS[n // 588], FINALS[n % 28]


def plain(pinyin):
    keep = (c for c in unicodedata.normalize("NFD", pinyin) if not unicodedata.combining(c) or c == "\u0308")
    return "".join(keep)


def mandarin_initial(pinyin):
    if pinyin[:2] in ("zh", "ch", "sh"):
        return pinyin[:2]
    return pinyin[0] if pinyin[0] in "bpmfdtnlgkhjqxrzcs" else "零"


def mandarin_ending(pinyin):
    return "-ng" if pinyin.endswith("ng") else "-n" if pinyin.endswith("n") else "元音"


def show(title, counter, limit=None):
    total = sum(counter.values())
    body = "  ".join(f"{k} {v}（{100 * v / total:.1f}%）" for k, v in counter.most_common(limit))
    print(f"{title}，共 {total}：{body}")


korean, mandarin = load_korean(), load_mandarin()
ks = [c for c in korean if in_charset(c, "euc_kr", 0xCA, 0xFD)]
common = [c for c in ks if c in mandarin and in_charset(c, "big5", 0xA4, 0xC6)]

print(f"## 韩国编码字集 KS X 1001 的 {len(ks)} 个汉字")
show("首字母", collections.Counter(split_syllable(korean[c])[0] for c in ks))
show("收音", collections.Counter(split_syllable(korean[c])[1] for c in ks))
for k in "ㄲㄸㅃㅆㅉㅋ":
    print(k, "".join(c + korean[c] + " " for c in ks if split_syllable(korean[c])[0] == k) or "没有")

print(f"\n## 同时属于 Big5 常用字的 {len(common)} 个字")
by_initial, by_ending = collections.defaultdict(collections.Counter), collections.defaultdict(collections.Counter)
aspirated = collections.Counter()
for c in common:
    first, last = split_syllable(korean[c])
    p = plain(mandarin[c])
    head = mandarin_initial(p)
    by_initial[head][first] += 1
    by_ending[mandarin_ending(p)][last] += 1
    if head in ("p", "t", "k", "q", "ch", "c"):
        aspirated["送气", first in ASPIRATED] += 1
    elif head in ("b", "d", "g", "j", "zh", "z"):
        aspirated["不送气", first in ASPIRATED] += 1
for name in ("送气", "不送气"):
    yes, no = aspirated[name, True], aspirated[name, False]
    print(f"普通话{name}声母 {yes + no} 字，韩语送气 {yes} 字（{100 * yes / (yes + no):.1f}%）")
for k in "b p m f d t n l g k h j q x zh ch sh r z c s 零".split():
    show(f"普通话 {k}", by_initial[k], 4)
for k, v in by_ending.items():
    show(f"普通话韵尾 {k}", v, 6)
homophones = collections.Counter(korean[c] for c in common)
print("同音字最多", homophones.most_common(10), "只有一个字的音节", sum(v == 1 for v in homophones.values()))
print("在整个编码字集里", collections.Counter(korean[c] for c in ks).most_common(5))

print("\n## 普通话韵母前面有 u 的常用字，韩语是不是 ㅘㅝㅙㅞㅚㅟ")
MEDIAL = ("ua", "uo", "uai", "uan", "uang")
GROUPS = (
    ("gua、guo、kuan、huang 等", lambda h, r: h in ("g", "k", "h") and r in MEDIAL),
    ("gui、kui、hui", lambda h, r: h in ("g", "k", "h") and r == "ui"),
    ("yuan、yue", lambda h, r: h == "y" and r in ("uan", "ue")),
    ("w 开头，wu 除外", lambda h, r: h == "w" and r != "u"),
    ("其他声母", lambda h, r: h in ("zh", "ch", "sh", "r", "z", "c", "s", "d", "t", "n", "l") and r in MEDIAL + ("ui",)),
)
parts = {c: re.match(r"(zh|ch|sh|[bpmfdtnlgkhjqxrzcsyw])?(.*)", plain(mandarin[c])).groups("") for c in common}
for name, belongs in GROUPS:
    chars = [c for c in common if belongs(*parts[c])]
    other = [c + korean[c] for c in chars if VOWELS[(ord(korean[c]) - 0xAC00) % 588 // 28] not in "ㅘㅝㅙㅞㅚㅟ"]
    print(f"{name} {len(chars)} 字，是的 {len(chars) - len(other)} 字，不是的：{' '.join(other[:12])}")
print("w 开头、韩语读 ㅁ 的（wu 除外）", " ".join(c + korean[c] for c in common if parts[c][0] == "w" and parts[c][1] != "u" and split_syllable(korean[c])[0] == "ㅁ"))

print("\n## 日本《常用漢字表》里有音读的字")
with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "data", "onyomi.tsv"), encoding="utf-8") as f:
    rows = [line.rstrip("\n").split("\t") for line in f][1:]
velar, labial = collections.defaultdict(lambda: collections.defaultdict(str)), collections.defaultdict(lambda: collections.defaultdict(str))
for char, old, readings in rows:
    c = old if old in korean and old in mandarin else char  # 韩语用旧字体
    if not readings or c not in korean or c not in mandarin:
        continue
    sound = "yuè" if c == "樂" and readings.startswith("ガク") else mandarin[c]  # 音读 ガク 对应音乐的 yuè，xpinyin 先列的是 lè
    head, first = plain(sound)[0], split_syllable(korean[c])[0]
    if readings[0] in "ガギグゲゴ":  # 只看第一个音读
        velar["g k j q" if head in "gkjq" else "h x" if head in "hx" else "y w 元音" if head in "ywaoe" else head][first] += c
    if head == "w":
        labial["バ行、マ行" if re.search("(^|、)[バビブベボマミムメモ]", readings) else "其他"][first] += c
for title, table in (("第一个音读以ガ行开头，按普通话声母分", velar), ("普通话以 w 开头，按音读分", labial)):
    print(f"{title}，共 {sum(len(v) for t in table.values() for v in t.values())} 字")
    for k, t in table.items():
        print(f"  {k} {sum(map(len, t.values()))}：" + "  ".join(f"{a} {len(v)}" + (f"（{v}）" if len(v) < 8 else "") for a, v in t.items()))

rows = [(c if old not in korean or old not in mandarin else old, r) for c, old, r in rows]
rows = [(c, r) for c, r in rows if r and c in korean and c in mandarin]
print("\n## 日本《常用漢字表》里普通话以 j、q、x 开头的字，按第一个音读分")
jqx = collections.defaultdict(lambda: collections.defaultdict(str))
for c, r in rows:
    head = plain(mandarin[c])[0]
    if head in "jqx":
        line = "カ行、ガ行" if r[0] in "カキクケコガギグゲゴ" else "サ行、ザ行" if r[0] in "サシスセソザジズゼゾ" else "其他"
        jqx[line][split_syllable(korean[c])[0]] += c
for k, t in jqx.items():
    print(f"  {k} {sum(map(len, t.values()))}：" + "  ".join(f"{a} {len(v)}" + (f"（{v}）" if len(v) < 12 else "") for a, v in sorted(t.items(), key=lambda x: -len(x[1]))))

print("\n## 日本《常用漢字表》里普通话 -n、韩语收音 ㅁ 的字")
m = collections.defaultdict(str)
for c, r in rows:
    if mandarin_ending(plain(mandarin[c])) == "-n" and split_syllable(korean[c])[1] == "ㅁ":
        m[korean[c]] += c
print(f"共 {sum(map(len, m.values()))} 字：" + "  ".join(f"{k} {v}" for k, v in sorted(m.items())))

print("\n## 日本《常用漢字表》里第一个音读以「オウ」类长音结尾的字，按普通话韵母分")
LONG_O = re.compile(r"(?:[オコソトノホモヨロゴゾドボポ]|.?ョ)ウ")
RHYMES = (
    ("ang、iang、uang", ("ang", "iang", "uang"), ("ㅏㅇ", "ㅑㅇ", "ㅘㅇ")),
    ("ao、iao", ("ao", "iao"), ("ㅗ", "ㅛ")),
    ("ong、iong", ("ong", "iong"), ("ㅗㅇ", "ㅛㅇ")),
    ("ou、iu", ("ou", "iu"), ("ㅜ", "ㅠ")),
    ("eng、ing", ("eng", "ing"), None),  # 只看收音是不是 ㅇ
    ("a、ia、ie、ye、e", ("a", "ia", "ie", "e"), None),  # 只看收音是不是 ㅂ
)
longs, table = [c for c, r in rows if LONG_O.fullmatch(r.split("、")[0])], collections.defaultdict(lambda: collections.defaultdict(str))
for c in longs:
    rhyme = re.match(r"(?:zh|ch|sh|[bpmfdtnlgkhjqxrzcsyw])?(.*)", plain(mandarin[c]))[1]
    name = next((name for name, group, _ in RHYMES if rhyme in group), "其他")
    n = ord(korean[c]) - 0xAC00
    table[name][VOWELS[n % 588 // 28] + ("" if n % 28 == 0 else FINALS[n % 28])] += c
print(f"共 {len(longs)} 字")
for name, _, good in (*RHYMES, ("其他", (), ())):
    t = table[name]
    good = {k for k in t if k in good} if good is not None else {k for k in t if k[1:] == ("ㅇ" if name[0] == "e" else "ㅂ")}
    odd = "".join(c + korean[c] + " " for k, v in t.items() if k not in good for c in v)
    print(f"  {name} {sum(map(len, t.values()))}，合规律的 {sum(len(t[k]) for k in good)}：" + "  ".join(f"{k} {len(v)}" for k, v in sorted(t.items(), key=lambda x: -len(x[1]))) + (f"；不合的 {odd}" if odd else ""))

print("\n## 日本《常用漢字表》里第一个音读以「エイ」类长音结尾的字，按普通话有没有 -ng 分")
LONG_E = re.compile(r"[エケセテネヘメレゲゼデベペ]イ|.[ェ]イ")
BACK = set("ケエゲヘメレネベ")  # 这几行韩语多为 ㅕㅇ，サ行、タ行多为 ㅓㅇ
ei, table = [(c, r) for c, r in rows if LONG_E.fullmatch(r.split("、")[0])], collections.defaultdict(lambda: collections.defaultdict(str))
for c, r in ei:
    ng = plain(mandarin[c]).endswith("ng")
    line = ("有 -ng，" + ("エケヘメレネ行" if r[0] in BACK else "サ行、タ行")) if ng else "没有 -ng"
    n = ord(korean[c]) - 0xAC00
    table[line][VOWELS[n % 588 // 28] + ("" if n % 28 == 0 else FINALS[n % 28])] += c
print(f"共 {len(ei)} 字")
for name, t in sorted(table.items(), reverse=True):
    print(f"  {name} {sum(map(len, t.values()))}：" + "  ".join(f"{k} {len(v)}" + (f"（{v}）" if len(v) < 16 else "") for k, v in sorted(t.items(), key=lambda x: -len(x[1]))))
