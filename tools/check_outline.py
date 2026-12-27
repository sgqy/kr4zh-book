#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""核对大纲：
1. data/readings.tsv 选的每一篇，都能在材料台账 data/sources.tsv 里找到，协议允许这样用，题材够杂。
2. data/grammar.tsv 的语法，覆盖官方语法等级表的每一项，等级也对得上。
   等级表不进仓库，要自己下载到 ref/grades/，网址见 docs/03-材料来源.md。没有就跳过这一项。
用法：python tools/check_outline.py
"""
import collections
import csv
import glob
import os
import re
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
HAVE = {"可用", "已用", "外链"}  # 台账里能选的状态。“外链”只能放在“网址”一栏
KINDS, PIECES, WORDS = 12, 0.25, 0.30  # 一册至少几类题材；一类最多占几成篇数、几成词节
# 教得比官方等级早或晚，但有理由的
EXPLAINED = {165: "TOPIK 定为中级", 172: "TOPIK 定为中级", 173: "TOPIK 定为中级"}


def tsv(name):
    with open(os.path.join(ROOT, "data", name), encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE))


def squeeze(s):
    return re.sub(r"[\W_]", "", s)


def limits(text):
    """从协议的写法看出有哪些限制，和台账“限制”一栏对照"""
    found = [("SA", r"-SA|GFDL|须用同样许可"), ("NC", r"-NC|KOGL-[24]"), ("ND", r"-ND|KOGL-[34]|不得变形")]
    return " ".join(k for k, p in found if re.search(p, text))


def readings():
    problems, ledger, stat = [], collections.defaultdict(list), collections.defaultdict(list)
    topics = {r["类别"] for r in tsv("topics.tsv")}
    units = {(u["册"], u["课"]) for u in tsv("units.tsv")}
    left = collections.defaultdict(int)  # 去掉不许商用的，每课还剩几篇
    for r in tsv("sources.tsv"):
        ledger[r["网址"]].append(r)
        if r["状态"] in HAVE and limits(r["协议"]) != r["限制"]:
            problems.append(f"台账的“限制”和协议不一致：{r['篇名']}，{r['协议']}，写的是“{r['限制']}”")
    for r in tsv("readings.tsv"):
        def bad(why):
            problems.append(f"第 {r['册']} 册 {r['课']}《{r['篇名']}》：{why}")
        place, how = r["栏"], r["做法"]
        if (r["册"], r["课"]) not in units:
            bad("units.tsv 里没有这一课")
            continue
        if place not in {"精读", "阅读", "网址"} or how not in ({""} if place == "网址" else {"原文", "节选", "改写", "自编"}):
            bad(f"“栏”或“做法”不对：{place}、{how}")
        if r["类别"] not in topics:
            bad(f"topics.tsv 里没有这个类别：{r['类别']}")
        limit = ""
        if how != "自编":
            hits = ledger[r["网址"]]
            if len(hits) > 1:
                hits = [s for s in hits if squeeze(r["篇名"]) in squeeze(s["篇名"])]
            if not hits:
                bad("台账里没有")
                continue
            if len({(h["协议"], h["状态"]) for h in hits}) > 1:
                bad("这个网页上有几份协议不同的文本，篇名要写到能分清是哪一份")
            source, limit = hits[0], hits[0]["限制"]
            if source["状态"] not in HAVE - ({"外链"} if place != "网址" else set()):
                bad(f"台账状态是“{source['状态']}”，不能放在“{place}”")
            if "ND" in limit and place != "网址":
                bad("协议不许改动，只能给网址")
            if "NC" in limit and (place == "精读" or r["里程碑"]):
                bad("协议不许商用，不能当精读或里程碑，不然可商用版会缺一块")
            if "没写能不能改编" in source["协议"] and how == "改写":
                bad("协议没写能不能改编，只能照录或节选")
        if place != "网址":
            stat[r["册"]].append((r["类别"], int(r["词节"] or 0), how, limit))
            left[r["册"], r["课"]] += "NC" not in limit
    problems += [f"第 {v} 册 {n} 去掉不许商用的就没有阅读了" for (v, n), k in sorted(left.items()) if not k]
    for vol, rows in sorted(stat.items()):
        total, kinds = sum(w for _, w, _, _ in rows), collections.Counter(k for k, *_ in rows)
        nc = [w for _, w, _, limit in rows if "NC" in limit]
        print(f"第 {vol} 册选了 {len(rows)} 篇，{total} 词节，{len(kinds)} 类题材；其中不许商用的 {len(nc)} 篇，{sum(nc)} 词节")
        print("  " + "、".join(f"{k} {n}" for k, n in kinds.most_common()))
        if len(kinds) < KINDS:
            problems.append(f"第 {vol} 册只有 {len(kinds)} 类题材，至少要 {KINDS} 类")
        for k, n in kinds.items():
            words = sum(w for t, w, _, _ in rows if t == k)
            if n > PIECES * len(rows) or words > WORDS * total:
                problems.append(f"第 {vol} 册“{k}”太多：{n} 篇，{words} 词节")
    print("\n".join(problems), end="\n" if problems else "")
    return len(problems)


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
