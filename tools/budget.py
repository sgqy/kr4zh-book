#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""算三册和附册的书脊厚度、换开本以后的页数，还有三册的生词密度。改下面的参数就能重算。

    python tools/budget.py
"""
SPINE = 0.05                                          # 上質 70K 纸，每页厚度 mm
PAGES = {"第一册": 308, "第二册": 560, "第三册": 583, "附册": 207}  # JIS B5 的页数
WORDS = {1: 1836, 2: 3855, 3: 4943}                   # 官方分级词表：初、中、高级
SINO = {1: 0.429, 2: 0.583, 3: 0.722}                 # 其中的汉字词，tools/build_lexdb.py 算出
GUESS = 0.7                                           # 汉字词里能猜出来的，假设
READING = {1: 11200, 2: 40700, 3: 49400}              # 词节，包括课文、阅读、测试和听力原文

for v, n in PAGES.items():
    # 换开本时边距不变，按版心面积折算
    area = n * 145 * 212
    print(f"{v}：{n} 页，书脊 {n * SPINE:.0f} mm；改 A5 约 {area / (118 * 172):.0f} 页，改 A4 约 {area / (173 * 252):.0f} 页"
          + (f"。超过 500 页，分上下两本，每本约 {n / 2:.0f} 页，书脊 {n / 2 * SPINE:.0f} mm" if n > 500 else ""))
print(f"合计：{sum(PAGES.values())} 页")
for v in WORDS:
    rate = WORDS[v] / READING[v]
    print(f"第 {v} 册：生词占阅读量 {100 * rate:.1f}%，扣掉能猜的汉字词剩 {100 * rate * (1 - SINO[v] * GUESS):.1f}%"
          + (f"；精读和词表先消化四分之三，泛读里剩 {100 * WORDS[v] * 0.25 / (READING[v] * 0.8):.1f}%" if v > 1 else ""))
