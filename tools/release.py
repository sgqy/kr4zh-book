#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = ["pypdf==7.4.2"]
# ///
# SPDX-License-Identifier: MIT
"""收齐发布用的 PDF，放进 build/release/。四本的两种版本和印刷参考页都编好以后再运行：

    uv run tools/release.py

先核对每一页：屏幕版是成品大小，印刷版四边都多出一样宽的出血，裁切框正好是成品。有一页不对就停下。
屏幕版照原样复制。印刷版去掉书签和链接，按 data/volumes.tsv 的“上本”分成能装订的几本。
"""
import csv
import os
import re
import shutil
import sys

from pypdf import PdfReader, PdfWriter

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "build", "release")
MM = 72 / 25.4
NAMES = {"1": "vol1", "2": "vol2", "3": "vol3", "0": "appendix"}

with open(os.path.join(ROOT, "tex", "krbook.cls"), encoding="utf-8") as f:
    cls = f.read()
W, H = map(float, re.search(r"paperwidth=([\d.]+)mm,paperheight=([\d.]+)mm", cls).groups())
BLEED = float(re.search(r"\\krbleed=([\d.]+)mm", cls)[1])


def check(name, boxes):
    """打开 build/ 里的一份 PDF，逐页核对框。boxes 是 {框: (左, 下, 右, 上)}，单位 mm"""
    path = os.path.join(ROOT, "build", name, name + ".pdf")
    if not os.path.exists(path):
        sys.exit(f"还没编：{path}")
    pdf = PdfReader(path)
    for i, page in enumerate(pdf.pages, 1):
        for box, want in boxes.items():
            got = [float(x) / MM for x in page.get(box, ())]
            if len(got) != 4 or any(abs(a - b) > 0.01 for a, b in zip(got, want)):
                sys.exit(f"{name} 第 {i} 页的 {box} 是 {got}，应为 {want}，单位 mm")
    return path, pdf


def cut(pdf, first, last, title, out):
    writer = PdfWriter()
    writer.append(pdf, pages=(first - 1, last), import_outline=False)
    for page in writer.pages:
        page.pop("/Annots", None)
    writer.add_metadata({**(pdf.metadata or {}), "/Title": title})
    writer.write(os.path.join(OUT, out))
    print(f"{out}：{last - first + 1} 页，{title}")


with open(os.path.join(ROOT, "data", "volumes.tsv"), encoding="utf-8", newline="") as f:
    volumes = list(csv.DictReader(f, delimiter="\t"))
full = (0, 0, W + 2 * BLEED, H + 2 * BLEED)
screens = {v["册"]: check(NAMES[v["册"]], {"/MediaBox": (0, 0, W, H)}) for v in volumes}
prints = {v["册"]: check(NAMES[v["册"]] + "-print", {"/MediaBox": full, "/BleedBox": full, "/TrimBox": (BLEED, BLEED, BLEED + W, BLEED + H)}) for v in volumes}
guide, _ = check("appendix-bleed", {"/MediaBox": (0, 0, 210, 297)})

os.makedirs(OUT, exist_ok=True)
for v in volumes:
    name, (path, pdf), (_, big) = NAMES[v["册"]], screens[v["册"]], prints[v["册"]]
    shutil.copyfile(path, os.path.join(OUT, f"kr4zh-{name}.pdf"))
    print(f"kr4zh-{name}.pdf：{len(pdf.pages)} 页")
    total, half = len(big.pages), int(v["上本"] or 0)
    if total % 2:
        sys.exit(f"{v['册名']}的印刷版有 {total} 页，胶装要偶数")
    if half:
        cut(big, 1, half, f"韩语DLC {v['册名']}上", f"kr4zh-print-{name}a.pdf")
        cut(big, half + 1, total, f"韩语DLC {v['册名']}下", f"kr4zh-print-{name}b.pdf")
    else:
        cut(big, 1, total, f"韩语DLC {v['册名']}", f"kr4zh-print-{name}.pdf")
shutil.copyfile(guide, os.path.join(OUT, "kr4zh-print-guide.pdf"))
print("kr4zh-print-guide.pdf")
