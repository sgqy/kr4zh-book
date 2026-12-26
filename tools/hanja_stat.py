# SPDX-License-Identifier: MIT
"""汉字音对应的统计，课文里引用的数字都由这里算出。

数据来自 TeX Live 自带的两个宏包，不用另外下载：
  xetexko 的 hanja_hangul.tab       汉字 → 谚文读音，每字一个读音
  xpinyin 的 xpinyin-database.def   汉字 → 普通话读音，取第一个
在装了这两个包的 TeX Live 里运行：python3 tools/hanja_stat.py
"""
import collections
import re
import sys
import unicodedata

ROOT = sys.argv[1] if len(sys.argv) > 1 else "/usr/local/texlive/2026/texmf-dist"
INITIALS = "ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ"
FINALS = ["无"] + list("ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ")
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
    return {m[1]: m[2].split(",")[0].strip() for m in re.finditer(r"\\XPYU\{(.)\}\{\d+\}\{([^}]+)\}", text)}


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
