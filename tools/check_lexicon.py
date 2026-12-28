#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""词库 data/lexicon.tsv 和《韩国语基础词典》逐词对照：汉字、读音、词性、词源。

先运行 tools/build_lexdb.py 建好 ref/lex.db。
用法：python tools/check_lexicon.py [册 课]，例如 1 12
同形词按汉字、词性、读音挑最像的一条来比。日语释义和这一条对不上、和另一条同形词对得上，也算错。查不到的词，“出处”写的是这部词典就算出错，写的是别的词典就只列出来。
词典给两种汉字写法的，本书取其中一种。外来词词典不标读音，按 7 个收音的规则推。
另外不看词典，单独查一遍每个读音，看有没有该变没变的地方，例如 입녁。
"""
import csv
import os
import re
import sqlite3
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
POS = {"名": {"명사", "의존 명사"}, "代": {"대명사"}, "数": {"수사"}, "动": {"동사", "보조 동사"}, "形": {"형용사", "보조 형용사"},
       "副": {"부사"}, "冠": {"관형사", "품사 없음"}, "叹": {"감탄사"}, "助": {"조사"}, "尾": {"어미"}, "缀": {"접사"}}
SOURCE = "韩国语基础词典"
LEVELS = {"초급": 1, "중급": 2, "고급": 3}
# 词典自己标错的读音。입력 词典标 입녁，活用形却标 입력이 [임녀기]；《标准发音法》第 19 条和《우리말샘》都是 임녁
FIXED = {"입력": "임녁", "할아버지": "하라버지"}  # 할아버지 没标出连音，《标准国语大辞典》是 하라버지
# 词典漏标的汉字，按《标准国语大辞典》
ORIGINS = {"동생": "同生", "남동생": "男同生", "여동생": "女同生", "동전": "銅錢", "세탁": "洗濯",
           "자세히": "仔細히", "기간": "期間", "사업": "事業"}  # 词典里 기간 记作 其間、사업 记作 社業，释义和日语对应的是 期間、事業
# 词典没有标出原词的外来词。빵 是日语「パン」传进来的，源头是葡萄牙语 pão
LOANS = {"빵"}
NATIVE = {"얼음"}  # 얼다 变来的固有词，词典误标了汉字
INITIALS = "ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ"
FINALS = [""] + list("ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ")
# 收音和后面的辅音碰在一起，读音里不该再出现的组合
CLASH = [("ㄱㄷㅂ", "ㄴㅁ", "鼻音化"), ("ㄱㄷㅂㅁㅇ", "ㄹ", "ㄹ 变 ㄴ"), ("ㄴ", "ㄹ", "流音化"), ("ㄹ", "ㄴ", "流音化"),
         ("ㄱㄷㅂ", "ㄱㄷㅂㅅㅈ", "紧音化"), ("ㄱㄷㅂ", "ㅎ", "送气音化"), ("ㄱㄴㄷㄹㅁㅂ", "ㅇ", "连音")]


def neutral(s):
    """词末和辅音前的收音按规则读：로봇 → 로볻"""
    out = []
    for i, c in enumerate(s):
        n = ord(c) - 0xAC00
        if 0 <= n < 11172 and (i + 1 == len(s) or (ord(s[i + 1]) - 0xAC00) // 588 != 11):
            c = chr(ord(c) - n % 28 + {2: 1, 24: 1, 19: 7, 20: 7, 22: 7, 23: 7, 25: 7, 26: 17}.get(n % 28, n % 28))
        out.append(c)
    return "".join(out)


def readings(s):
    return {x for x in re.sub(r"[ː:\s]", "", s).split("/") if x}


def leftover(reading):
    """读音里还能再变的地方：입녁 → [입녁 鼻音化]"""
    out, last = [], ""
    for i, c in enumerate(reading):
        n = ord(c) - 0xAC00
        first, end = INITIALS[n // 588], FINALS[n % 28]
        out += [f"{reading[i - 1:i + 1]} {what}" for a, b, what in CLASH if last and last in a and first in b]
        if end and end not in "ㄱㄴㄷㄹㅁㅂㅇ":
            out.append(f"{c} 收音没归到 7 个读音")
        last = end
    return out


def glosses(s):
    """释义里的日语词：仕事、こと → {仕事, こと}"""
    return {x for x in re.split(r"[、。|・【】（）()〜～\s/-]+", s) if x}


def main():
    path = os.path.join(ROOT, "ref", "lex.db")
    if not os.path.exists(path):
        sys.exit("没有 ref/lex.db，先运行 tools/build_lexdb.py")
    db = sqlite3.connect(path)
    db.row_factory = sqlite3.Row
    with open(os.path.join(ROOT, "data", "lexicon.tsv"), encoding="utf-8", newline="") as f:
        words = list(csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE))
    if len(sys.argv) > 2:
        words = [w for w in words if [w["册"], w["课"]] == sys.argv[1:3]]
    bad, missing, other, above = 0, [], [], []
    for w in words:
        ours = readings(w["发音"]) or {w["谚文"].strip("-")}  # 词缀写作 -론、맨-
        for r in ours if w["词源"] != "外" else ():
            for problem in leftover(r):
                bad += 1
                print(f"{w['册']}-{w['课']} {w['谚文']} 发音：{r} 里还有 {problem}")
        best, near = None, []
        for e in db.execute("select * from entry where word=?", (w["谚文"],)):
            same = bool((glosses(w["日语"]) | glosses(w["假名"])) & glosses(e["ja"]))
            if same:
                near.append(e)
            theirs = readings(FIXED.get(e["word"], e["pron"])) or {neutral(e["word"]) if e["kind"] == "外" else e["word"].strip("-")}
            diff = {}
            origin, kind = (ORIGINS[e["word"]], "汉") if e["word"] in ORIGINS else (e["origin"], e["kind"])
            if e["word"] in NATIVE:
                origin, kind = "", "固"
            hanja = re.sub("[ ▽]", "", origin) if kind == "汉" else ""  # ▽ 表示读音不是本音，例如 의논
            if kind == "混" and w["汉字"]:         # 汉字和外来词合成的词，例如 스키장，只比汉字
                ours_h, hanja = ("".join(re.findall("[\u3400-\u9fff]", x)) for x in (w["汉字"], origin))
            else:
                ours_h = w["汉字"]
            if ours_h not in hanja.split("/"):
                diff["汉字"] = hanja or "（无）"
            if e["pos"] not in POS.get(w["词性"], set()):
                diff["词性"] = e["pos"]
            if theirs != ours and (e["pron"] or e["kind"] != "混"):  # 汉字和外来词合成的词，词典多半不标读音
                diff["发音"] = "/".join(sorted(theirs))
            if kind != w["词源"] and w["谚文"] not in LOANS:
                diff["词源"] = kind
            rank = (sum({"汉字": 8, "词性": 4, "发音": 2, "词源": 1}[k] for k in diff), not same, LEVELS.get(e["level"], 4))
            if best is None or rank < best[0]:
                best = (rank, e, diff)
        if best is None and w["出处"] != SOURCE:
            other.append(w)
            continue
        if best is None:
            missing.append(w["谚文"])
            bad += 1
            continue
        _, e, diff = best
        for k, v in diff.items():
            bad += 1
            print(f"{w['册']}-{w['课']} {w['谚文']} {k}：本书 {w[k] or '（空）'}，词典 {v}")
        if near and e["ja"] and e["origin"] not in {x["origin"] for x in near}:
            bad += 1
            print(f"{w['册']}-{w['课']} {w['谚文']} 释义“{w['日语']}”像是另一个词：" + "、".join(sorted({x["origin"] or "固有词" for x in near})))
        g = db.execute("select level from grade where entry=? order by id limit 1", (e["id"],)).fetchone()
        level = g["level"] if g else e["level"]
        if level != "초급":
            above.append(f"{w['谚文']}（{level or '无等级'}）")
    print(f"查了 {len(words)} 个词，不一致 {bad} 处")
    if other:
        print("这部词典没收，按“出处”人工核对：" + "、".join(f"{w['谚文']}（{w['出处']}）" for w in other))
    if missing:
        print("词典里没有：" + "、".join(missing))
    if above:
        print("不在初级词表里：" + "、".join(above))
    return bad


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
