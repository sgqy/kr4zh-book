#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""词库 data/lexicon.tsv 和《韩国语基础词典》逐词对照：汉字、读音、词性、词源。

先运行 tools/build_lexdb.py 建好 ref/lex.db。
用法：python tools/check_lexicon.py [册 课]，例如 1 12
同形词按汉字、词性、读音挑最像的一条来比。查不到的词算出错，要人工去查官方网站。
"""
import csv
import os
import re
import sqlite3
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
POS = {"名": {"명사", "의존 명사"}, "代": {"대명사"}, "数": {"수사"}, "动": {"동사", "보조 동사"}, "形": {"형용사", "보조 형용사"},
       "副": {"부사"}, "冠": {"관형사"}, "叹": {"감탄사"}, "助": {"조사"}, "尾": {"어미"}, "缀": {"접사"}}
LEVELS = {"초급": 1, "중급": 2, "고급": 3}

def readings(s):
    return {x for x in re.sub(r"[ː\s]", "", s).split("/") if x}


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
    bad, missing, above = 0, [], []
    for w in words:
        ours = readings(w["发音"]) or {w["谚文"]}
        best = None
        for e in db.execute("select * from entry where word=?", (w["谚文"],)):
            theirs = readings(e["pron"]) or {e["word"]}
            diff = {}
            hanja = e["origin"].replace(" ", "") if e["kind"] == "汉" else ""
            if hanja != w["汉字"]:
                diff["汉字"] = hanja or "（无）"
            if e["pos"] not in POS.get(w["词性"], set()):
                diff["词性"] = e["pos"]
            if theirs != ours:
                diff["发音"] = "/".join(sorted(theirs))
            if e["kind"] != w["词源"]:
                diff["词源"] = e["kind"]
            rank = (sum({"汉字": 8, "词性": 4, "发音": 2, "词源": 1}[k] for k in diff), LEVELS.get(e["level"], 4))
            if best is None or rank < best[0]:
                best = (rank, e, diff)
        if best is None:
            missing.append(w["谚文"])
            bad += 1
            continue
        _, e, diff = best
        for k, v in diff.items():
            bad += 1
            print(f"{w['册']}-{w['课']} {w['谚文']} {k}：本书 {w[k] or '（空）'}，词典 {v}")
        g = db.execute("select level from grade where entry=? order by id limit 1", (e["id"],)).fetchone()
        level = g["level"] if g else e["level"]
        if level != "초급":
            above.append(f"{w['谚文']}（{level or '无等级'}）")
    print(f"查了 {len(words)} 个词，不一致 {bad} 处")
    if missing:
        print("词典里没有：" + "、".join(missing))
    if above:
        print("不在初级词表里：" + "、".join(above))
    return bad


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
