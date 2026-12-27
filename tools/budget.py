#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""估三册的页数、书脊厚度和生词密度。改下面的参数就能重算。

    python tools/budget.py

第一册的密度取自两课样章：第 2 课 7 页；第 12 课 8 页，含课文 137 词节、阅读 58 词节。
第二、三册还没有样章，按早期样张估。写完一个单元就换成实际页数。
"""
import csv
import os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SPINE = 0.05                                          # 上質 70K 纸，每页厚度 mm
WORDS = {1: 1836, 2: 3855, 3: 4943}                   # 官方分级词表：初、中、高级
SINO = {1: 0.429, 2: 0.583, 3: 0.722}                 # 其中的汉字词，tools/build_lexdb.py 算出
GUESS = 0.7                                           # 汉字词里能猜出来的，假设
READING = {1: 15000, 2: 42000, 3: 58800}              # 词节
FRONT = 8                                             # 扉页、前言、凡例、目录
INDEX_WORDS, INDEX_HANJA, INDEX_GRAMMAR = 130, 85, 85  # 每页放得下的条数
CHARS = {1: 550, 2: 1000, 3: 1300}                    # 汉字索引的字数，粗估


def table(name):
    with open(os.path.join(ROOT, "data", name), encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE))


def grammar(vol):
    return sum(r["册"] == str(vol) for r in table("grammar.tsv"))


def back(vol):
    """书末：测试答案、三种索引、网上延伸、参考文献、材料出处"""
    return 8 + WORDS[vol] / INDEX_WORDS + CHARS[vol] / INDEX_HANJA + grammar(vol) / INDEX_GRAMMAR


def volume1():
    lessons = 5 * 7 + 25 * 8 + (READING[1] - 25 * 195) / 190  # 超出样章的阅读量，每页 190 词节
    return FRONT + lessons + 4 * 3 + back(1)                  # 4 次阶段测试，每次 3 页


def volume23(vol, intensive, per_page, extensive, ext_page):
    words, new = WORDS[vol] / 14, SINO[vol] * GUESS
    unit = (1 + intensive / per_page + grammar(vol) / 14 * 0.6      # 课首、精读、语法每条 0.6 页
            + words * new / 100 + words * (1 - new) / 40            # 能猜的词每页 100 个，不能猜的 40 个
            + extensive / ext_page + 3)                             # 泛读，练习和例题
    return FRONT + 14 * unit + 2 * 10 + back(vol)                   # 2 次测试，每次 10 页


PAGES = {1: volume1(), 2: volume23(2, 600, 180, 2400, 240), 3: volume23(3, 900, 230, 3300, 250)}

for v, n in PAGES.items():
    # 换开本时边距不变，按版心面积折算
    area = n * 145 * 212
    print(f"第 {v} 册：{n:.0f} 页，书脊 {n * SPINE:.0f} mm；改 A5 约 {area / (118 * 172):.0f} 页，改 A4 约 {area / (173 * 252):.0f} 页")
print(f"合计：{sum(PAGES.values()):.0f} 页")
for v in WORDS:
    rate = WORDS[v] / READING[v]
    chosen = sum(int(r["词节"] or 0) for r in table("readings.tsv") if r["册"] == str(v) and r["栏"] != "网址")
    print(f"第 {v} 册：选好的材料 {chosen} 词节，占阅读量目标的 {100 * chosen / READING[v]:.0f}%")
    print(f"第 {v} 册：生词占阅读量 {100 * rate:.1f}%，扣掉能猜的汉字词剩 {100 * rate * (1 - SINO[v] * GUESS):.1f}%"
          + (f"；精读和词表先消化四分之三，泛读里剩 {100 * WORDS[v] * 0.25 / (READING[v] * 0.8):.1f}%" if v > 1 else ""))
