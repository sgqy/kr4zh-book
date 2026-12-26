#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""核对大纲：
1. data/units.tsv 里提到的篇目，都能在材料台账里找到；收进书里的协议要允许，只给链接的要标“外链”。
2. data/grammar.tsv 的语法，覆盖官方语法等级表的每一项，等级也对得上。
   等级表不进仓库，要自己下载到 ref/grades/，网址见 docs/03-材料来源.md。没有就跳过这一项。
用法：python tools/check_outline.py
"""
import csv
import glob
import os
import re
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
IN_BOOK = {"可用", "已用"}
# 教得比官方等级早或晚，但有理由的
EXPLAINED = {165: "TOPIK 定为中级", 172: "TOPIK 定为中级", 173: "TOPIK 定为中级"}


def tsv(name):
    with open(os.path.join(ROOT, "data", name), encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE))


def squeeze(s):
    return re.sub(r"[\s·,.:：?!'‘’\"“”()（）]", "", s)


def readings():
    bad = 0
    ledger = [(squeeze(r["篇名"]), r) for r in tsv("sources.tsv")]
    for u in tsv("units.tsv"):
        for col, want in (("精读", IN_BOOK), ("阅读", IN_BOOK), ("延伸", {"外链"})):
            for title in re.findall(r"《([^》]+)》", u[col]):
                key = squeeze(title)
                hits = [r for t, r in ledger if key in t or t in key and len(t) > 3]
                if not hits:
                    bad += 1
                    print(f"台账里没有：第 {u['册']} 册 {u['课']} {col}《{title}》")
                elif not any(r["状态"] in want for r in hits):
                    bad += 1
                    print(f"协议不对：第 {u['册']} 册 {u['课']} {col}《{title}》，台账状态 {'、'.join(sorted({r['状态'] for r in hits}))}")
    return bad


def grammar():
    files = sorted(glob.glob(os.path.join(ROOT, "ref", "grades", "grammar-*.csv")))
    rows = tsv("grammar.tsv")
    if not files:
        print("没有官方语法等级表，跳过")
        return 0
    with open(files[-1], encoding="cp949", newline="") as f:
        official = {int(r["번호"]): r for r in csv.DictReader(f)}
    taught, bad = {}, 0
    for r in rows:
        for n in r["官方编号"].split():
            taught.setdefault(int(n), []).append(r)
    for n, o in official.items():
        name, level, topik = o["문법 표현"], o["국제 표준모형"], o["토픽"]
        if n not in taught:
            bad += 1
            print(f"没有教：{n} {name}（{level}）")
            continue
        vol = min(int(r["册"]) for r in taught[n])
        if level == "초급" and vol > 1 and n not in EXPLAINED or level == "중급" and vol > 2:
            bad += 1
            print(f"教得晚：{n} {name}（{level}，TOPIK {topik}），第 {vol} 册")
    early = sum(1 for n, o in official.items() if o["국제 표준모형"] == "중급" and n in taught and min(int(r["册"]) for r in taught[n]) == 1)
    extra = {v: sum(1 for r in rows if r["册"] == v and not r["官方编号"]) for v in "123"}
    print(f"官方 {len(official)} 项，已排 {len(set(taught) & set(official))} 项；中级里有 {early} 项提前到第一册；表外另排 {extra}")
    wrong = set(taught) - set(official)
    if wrong:
        bad += len(wrong)
        print("编号超出官方表：", sorted(wrong))
    return bad


if __name__ == "__main__":
    n = readings() + grammar()
    print("大纲核对：没有问题" if n == 0 else f"大纲核对：{n} 处")
    sys.exit(1 if n else 0)
