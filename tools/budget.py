#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""估第三册和附册写完以后的页数、书脊厚度，还有三册的生词密度。改下面的参数就能重算。

    python tools/budget.py

第一、二册已经写完，页数和阅读量是实际的。第三册每页放多少，是从第二册的单元里量出来的。
"""
import csv
import os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SPINE = 0.05                                          # 上質 70K 纸，每页厚度 mm
WORDS = {1: 1836, 2: 3855, 3: 4943}                   # 官方分级词表：初、中、高级
SINO = {1: 0.429, 2: 0.583, 3: 0.722}                 # 其中的汉字词，tools/build_lexdb.py 算出
GUESS = 0.7                                           # 汉字词里能猜出来的，假设
DONE = {1: 308, 2: 560}                               # 写完的两册的页数
READING = {1: 11200, 2: 40700, 3: 58800}              # 词节。写完的两册包括课文、阅读、测试和听力原文
INTENSIVE = 900                                       # 第三册每单元精读的词节，其余是泛读
FRONT = 6                                             # 扉页、前言、凡例、目录
BACK = 49                                             # 附册里三册的听力原文、测试答案、网上延伸、材料出处和参考文献
INDEX_WORDS, INDEX_HANJA, INDEX_GRAMMAR = 135, 195, 64  # 索引每页放得下多少：词、带汉字的词（汉字索引）、语法
NOTES = 7                                             # 附册里的编写说明


def table(name):
    with open(os.path.join(ROOT, "data", name), encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE))


def grammar(vol):
    return sum(r["册"] == str(vol) for r in table("grammar.tsv"))


def chosen(vol):
    """选好的词节数和篇数，不算只给网址的"""
    rows = [r for r in table("readings.tsv") if r["册"] == str(vol) and r["栏"] != "网址"]
    return sum(int(r["词节"] or 0) for r in rows), len(rows)


def volume3():
    words, n = chosen(3)
    pieces = n * READING[3] / words                                  # 选满以后的篇数
    unit = (1.2 + INTENSIVE / 170                                    # 课首、精读和题目
            + 0.4 + grammar(3) / 14 * 0.33                           # 接法、语法
            + 1.2 + WORDS[3] / 14 / 57                               # 字族、推音、发音，词表
            + (READING[3] / 14 - INTENSIVE) / 290 + (pieces / 14 - 1) * 0.48  # 泛读
            + 0.8 + 1.5 + 0.9)                                       # 写作、例题、答案。第三册不注汉字，没有课末重读
    return FRONT + 14 * unit + 2 * 10                                # 2 次测试，每次 10 页


def lexicon():
    """三册写完以后有多少词条，其中多少带汉字。第三册没写的单元，照写完的平均算"""
    rows = table("lexicon.tsv")
    third = [r for r in rows if r["册"] == "3"]
    rest = 14 / len({r["课"] for r in third}) - 1
    return [len(rows) + len(third) * rest,
            sum(bool(r["汉字"]) for r in rows) + sum(bool(r["汉字"]) for r in third) * rest]


def appendix():
    """测试答案、材料出处、三册合用的索引，加上编写说明"""
    words, hanja = lexicon()
    return 4 + BACK + words / INDEX_WORDS + hanja / INDEX_HANJA + len(table("grammar.tsv")) / INDEX_GRAMMAR + NOTES


PAGES = {"第一册": DONE[1], "第二册": DONE[2], "第三册": volume3(), "附册": appendix()}

for v, n in PAGES.items():
    # 换开本时边距不变，按版心面积折算
    area = n * 145 * 212
    print(f"{v}：{n:.0f} 页，书脊 {n * SPINE:.0f} mm；改 A5 约 {area / (118 * 172):.0f} 页，改 A4 约 {area / (173 * 252):.0f} 页"
          + (f"。超过 500 页，分上下两本，每本约 {n / 2:.0f} 页，书脊 {n / 2 * SPINE:.0f} mm" if n > 500 else ""))
print(f"合计：{sum(PAGES.values()):.0f} 页")
for v in WORDS:
    rate = WORDS[v] / READING[v]
    if v not in DONE:
        words = chosen(v)[0]
        print(f"第 {v} 册：选好的材料 {words} 词节，占阅读量目标的 {100 * words / READING[v]:.0f}%")
    print(f"第 {v} 册：生词占阅读量 {100 * rate:.1f}%，扣掉能猜的汉字词剩 {100 * rate * (1 - SINO[v] * GUESS):.1f}%"
          + (f"；精读和词表先消化四分之三，泛读里剩 {100 * WORDS[v] * 0.25 / (READING[v] * 0.8):.1f}%" if v > 1 else ""))
