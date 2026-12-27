#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""单词的统计：第一册第 1～5 课引用的词数、字数和发音规律都由这里算出。

读 ref/lex.db，要先按 tools/build_lexdb.py 开头的说明建好。
用法：python3 tools/word_stat.py
"""
import collections
import os
import sqlite3

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "ref")
INITIALS = "ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ"
VOWELS = "ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ"
FINALS = [""] + list("ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ")
TENSE = dict(zip("ㄱㄷㅂㅅㅈ", "ㄲㄸㅃㅆㅉ"))


def is_hangul(text):
    return all(0xAC00 <= ord(c) <= 0xD7A3 for c in text)


def is_hanja(text):
    return all(0x3400 <= ord(c) <= 0x9FFF or 0xF900 <= ord(c) <= 0xFAFF for c in text)


def split(syllable):
    n = ord(syllable) - 0xAC00
    return INITIALS[n // 588], VOWELS[n % 588 // 28], FINALS[n % 28]


def first(text):
    """词典里并列两种写法或读音时取第一种，去掉“读音特殊”的记号。"""
    return (text or "").split("/")[0].replace("▽", "").replace("▼", "").replace(" ", "")


def merge(readings):
    """只差词首变化（ㄹ、ㄴ、ㅇ 互换）的读音并成一种，合成词中间多写一个 ㅅ 的（數字 숫자）也并掉。"""
    groups = []
    for r in readings:
        head, vowel, final = split(r)
        for g in groups:
            h, v, f = split(g)
            if v == vowel and (f == final and {head, h} <= set("ㄹㄴㅇ") or head == h and {f, final} == {"", "ㅅ"}):
                break
        else:
            groups.append(r)
    return groups


def main():
    db = sqlite3.connect(os.path.join(ROOT, "lex.db"))
    graded = db.execute(
        "select g.word, e.origin, e.kind from grade g left join entry e on e.id = g.entry where g.level in ('초급', '중급')"
    ).fetchall()
    # 유쾌 这样的词根，词典只收 유쾌하다，词源照它算
    stems = {w[:-2]: (o, k) for w, o, k in db.execute("select word, origin, kind from entry where word like '%하다'")}
    graded = [(w, o, k) if k else (w, *stems.get(w, (o, k))) for w, o, k in graded]

    print(f"## 初级和中级词汇，{len(graded)} 个词")
    readings = collections.defaultdict(collections.Counter)
    for word, origin, kind in graded:
        o = first(origin)
        if kind in ("汉", "混") and len(o) == len(word):
            for a, b in zip(word, o):
                if is_hanja(b):
                    readings[b][a] += 1
    double = {c: merge([r for r, _ in v.most_common()]) for c, v in readings.items()}
    double = {c: v for c, v in double.items() if len(v) > 1}
    print(f"用到 {len(readings)} 个汉字，有两种读音的 {len(double)} 个：", " ".join(c + "".join(v) for c, v in double.items()))
    m = [c for c, v in readings.items() if split(v.most_common(1)[0][0])[2] == "ㅁ"]
    print(f"收音是 ㅁ 的汉字 {len(m)} 个：{''.join(m)}")
    print("有 ㅒ 的词：", " ".join(w for w, _, _ in graded if is_hangul(w) and any(split(c)[1] == "ㅒ" for c in w)))
    we = collections.defaultdict(lambda: collections.defaultdict(list))
    for word, _, kind in graded:
        if is_hangul(word):
            for v in sorted({split(c)[1] for c in word} & set("ㅙㅞㅚ")):
                we[kind][v].append(word)
    for kind, table in we.items():
        print(f"读 we 的词，词源{kind or '没查到'}：", "  ".join(f"{v} {len(w)}" + (f"（{' '.join(w)}）" if len(w) < 16 else "") for v, w in table.items()))

    entries = [(w, first(o), k, first(p) or w, pos) for w, o, k, p, pos in db.execute("select word, origin, kind, pron, pos from entry where unit in ('단어', '')") if w and is_hangul(w)]
    sino = {(w, o, p) for w, o, k, p, _ in entries if k == "汉" and len(w) == len(o) == len(p) and len(w) > 1 and is_hanja(o) and is_hangul(p)}
    print(f"\n## 《韩国语基础词典》，汉字和音节一一对应的汉字词 {len(sino)} 个")
    after_l = collections.defaultdict(lambda: ([], []))
    for w, o, p in sorted(sino):
        head = split(w[1])[0]
        if len(w) == 2 and split(w[0])[2] == "ㄹ" and head in TENSE:
            after_l["ㄷㅅㅈ" if head in "ㄷㅅㅈ" else "ㄱㅂ"][split(p[1])[0] != TENSE[head]].append(w + o)
    for heads, (yes, no) in after_l.items():
        print(f"两字词，ㄹ 后面是 {heads}：{len(yes) + len(no)} 个，变紧 {len(yes)} 个" + (f"（{' '.join(yes)}）" if len(yes) < 20 else ""))
    last = collections.defaultdict(lambda: ([], []))
    for w, o, p in sorted(sino):
        head = split(w[-1])[0]
        if head in TENSE and split(w[-2])[2] in ("", "ㄴ", "ㅁ", "ㅇ"):
            last[o[-1]][split(p[-1])[0] != TENSE[head]].append(w)
    print("放在词尾常变紧的字，前面是元音或 ㄴ、ㅁ、ㅇ：")
    for char, (yes, no) in sorted(last.items(), key=lambda x: -len(x[1][0])):
        if len(yes) >= 15:
            line = f"  {char} {len(yes)}／{len(yes) + len(no)}"
            if len(no) > 9:
                line += f"，三个字以上 {sum(len(w) > 2 for w in yes)}／{sum(len(w) > 2 for w in yes + no)}"
            print(line + "，不变的：" + (" ".join(no[:8]) or "没有"))
    for n in (2, 3):
        count = collections.Counter()
        for w, o, p in sino:
            if len(w) == n and split(w[-2])[2] == "ㄴ" and split(w[-1])[0] == "ㄹ":
                count[split(p[-2])[2] + split(p[-1])[0]] += 1
        print(f"{n} 个字的词，最后一个字的 ㄹ 前面是 ㄴ：", dict(count))
    inserted = ([], [])
    for w, o, p in sorted(sino):
        if len(w) == 2 and split(w[0])[2] and split(w[1])[0] == "ㅇ" and split(w[1])[1] in "ㅣㅑㅕㅛㅠㅖㅒ":
            moved = split(p[0])[2] == ""  # 收音搬到后面，是普通的连音
            inserted[moved or split(p[1])[0] not in "ㄴㄹ"].append(w + o)
    print(f"两字词，收音后面是 이、야、여、요、유 这类音节：{sum(map(len, inserted))} 个，多出 ㄴ 的 {len(inserted[0])} 个：{' '.join(inserted[0])}")
    initial_l = collections.defaultdict(list)
    for w, o, k, _, pos in entries:
        if split(w[0])[0] == "ㄹ" and pos not in ("접사", "조사", "어미"):
            initial_l[k].append(w)
    print(f"ㄹ 开头的词 {sum(map(len, initial_l.values()))} 个：", "  ".join(f"{k} {len(v)}" for k, v in initial_l.items()), "；不是外来语的：", " ".join(w for k, v in initial_l.items() if k in "汉固" for w in v))


if __name__ == "__main__":
    main()
