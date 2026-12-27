#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""估三册和附册写完以后的页数、书脊厚度，还有生词密度。改下面的参数就能重算。

    python tools/budget.py

每页放多少，是从写好的课里量出来的：
第一册第 1～5 课一共 41 页，第 12 课 8 页（课文 137 词节，阅读 58 词节）；
第二册第 1 单元 29 页（精读 412 词节，泛读 15 篇 1,435 词节，词表 214 个词，语法 9 条）。
"""
import csv
import os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SPINE = 0.05                                          # 上質 70K 纸，每页厚度 mm
WORDS = {1: 1836, 2: 3855, 3: 4943}                   # 官方分级词表：初、中、高级
SINO = {1: 0.429, 2: 0.583, 3: 0.722}                 # 其中的汉字词，tools/build_lexdb.py 算出
GUESS = 0.7                                           # 汉字词里能猜出来的，假设
READING = {1: 15000, 2: 42000, 3: 58800}              # 词节
INTENSIVE = {2: 600, 3: 900}                          # 每单元精读的词节，其余是泛读
FRONT = 6                                             # 扉页、前言、凡例、目录
BACK = {1: 6, 2: 10, 3: 10}                           # 附册里各册的测试答案、网上延伸、材料出处和参考文献
HANJA_LINES = 4309                                    # 汉字索引写完以后的行数：词表里有 1,975 个字，照词典数据和栏宽算出
INDEX_WORDS, INDEX_HANJA, INDEX_GRAMMAR = 127, 138, 80  # 索引每页放得下多少：词、汉字索引的行、语法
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


def pieces(vol):
    """选满以后的篇数"""
    words, n = chosen(vol)
    return n * READING[vol] / words


def volume1():
    lessons = 41 + 25 * 8                                            # 发音课、语法课，后者已含一篇阅读
    more = (READING[1] - 25 * 195) / 215 + (pieces(1) - 25) * 0.48   # 其余的阅读：每页 215 词节，每篇的标题、出处和题目占半页
    return FRONT + lessons + more + 4 * 3                            # 4 次阶段测试，每次 3 页


def volume23(vol):
    n = INTENSIVE[vol]
    unit = (1.2 + n / 170                                            # 课首、精读和题目
            + 0.4 + grammar(vol) / 14 * 0.33                         # 接法、语法
            + 1.2 + WORDS[vol] / 14 / 57                             # 字族、推音、发音，词表
            + (READING[vol] / 14 - n) / 290 + (pieces(vol) / 14 - 1) * 0.48  # 泛读
            + 0.8 + 1.5 + 0.9)                                       # 写作、例题、答案
    if vol == 2:
        unit += n / 237                                              # 课末重读。第三册不注汉字，不用重读
    return FRONT + 14 * unit + 2 * 10                                # 2 次测试，每次 10 页


def appendix():
    """测试答案、材料出处、三册合用的索引，加上编写说明"""
    return 4 + sum(BACK.values()) + sum(WORDS.values()) / INDEX_WORDS + HANJA_LINES / INDEX_HANJA + len(table("grammar.tsv")) / INDEX_GRAMMAR + NOTES


PAGES = {"第一册": volume1(), "第二册": volume23(2), "第三册": volume23(3), "附册": appendix()}

for v, n in PAGES.items():
    # 换开本时边距不变，按版心面积折算
    area = n * 145 * 212
    print(f"{v}：{n:.0f} 页，书脊 {n * SPINE:.0f} mm；改 A5 约 {area / (118 * 172):.0f} 页，改 A4 约 {area / (173 * 252):.0f} 页"
          + (f"。超过 500 页，分上下两本，每本约 {n / 2:.0f} 页，书脊 {n / 2 * SPINE:.0f} mm" if n > 500 else ""))
print(f"合计：{sum(PAGES.values()):.0f} 页")
for v in WORDS:
    rate, words = WORDS[v] / READING[v], chosen(v)[0]
    print(f"第 {v} 册：选好的材料 {words} 词节，占阅读量目标的 {100 * words / READING[v]:.0f}%")
    print(f"第 {v} 册：生词占阅读量 {100 * rate:.1f}%，扣掉能猜的汉字词剩 {100 * rate * (1 - SINO[v] * GUESS):.1f}%"
          + (f"；精读和词表先消化四分之三，泛读里剩 {100 * WORDS[v] * 0.25 / (READING[v] * 0.8):.1f}%" if v > 1 else ""))
