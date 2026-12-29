#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = ["pypdf==7.4.2"]
# ///
# SPDX-License-Identifier: MIT
"""把编好的 PDF 打成发布用的两个压缩包，放进 build/release/。四本的两种版本和印刷参考页都编好以后再运行：

    uv run tools/release.py

kr4zh-screen-rgb.tar.zst    屏幕版，四本，照原样放进去
kr4zh-print-cmyk.tar.zst    印刷版，去掉书签和链接，按 data/volumes.tsv 的“上本”分成能装订的几本；另有印刷参考页

先核对每一页：屏幕版是成品大小，印刷版四边都多出一样宽的出血，裁切框正好是成品。有一页不对就停下。
压缩用 zstd 命令，要先装好。
"""
import csv
import os
import re
import shutil
import subprocess
import sys
import tarfile

from pypdf import PdfReader, PdfWriter

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "build", "release")
MM = 72 / 25.4
NAMES = {"1": "vol1", "2": "vol2", "3": "vol3", "0": "appendix"}

with open(os.path.join(ROOT, "tex", "krbook.cls"), encoding="utf-8") as f:
    cls = f.read()
W, H = map(float, re.search(r"paperwidth=([\d.]+)mm,paperheight=([\d.]+)mm", cls).groups())
BLEED = float(re.search(r"\\krbleed=([\d.]+)mm", cls)[1])
VERSION = re.search(r"\\krversion\{([\d.]+)\}", cls)[1]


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


def folder(kind):
    """一个压缩包里只有一个文件夹，名字里写版本号"""
    path = os.path.join(OUT, f"kr4zh-{VERSION}-{kind}")
    shutil.rmtree(path, ignore_errors=True)
    os.makedirs(path)
    return path


def pack(path, kind):
    """打成 .tar.zst。文件的主人和权限写成固定的，不带本机的用户名"""
    def plain(entry):
        entry.uid = entry.gid = 0
        entry.uname = entry.gname = ""
        entry.mode = 0o755 if entry.isdir() else 0o644
        entry.mtime = int(entry.mtime)
        return entry

    archive = os.path.join(OUT, f"kr4zh-{kind}.tar.zst")
    with subprocess.Popen(["zstd", "-19", "-T0", "-q", "-f", "-o", archive], stdin=subprocess.PIPE) as zstd:
        with tarfile.open(fileobj=zstd.stdin, mode="w|") as tar:
            tar.add(path, os.path.basename(path), filter=plain)
    if zstd.returncode or subprocess.run(["zstd", "-q", "-t", archive]).returncode:
        sys.exit(f"没压好：{archive}")
    print(f"{os.path.basename(archive)}：{len(os.listdir(path))} 个 PDF，{os.path.getsize(archive) / 2**20:.1f} MB")


def cut(pdf, first, last, title, out):
    writer = PdfWriter()
    writer.append(pdf, pages=(first - 1, last), import_outline=False)
    for page in writer.pages:
        page.pop("/Annots", None)
    writer.add_metadata({**(pdf.metadata or {}), "/Title": title})
    writer.write(out)
    print(f"{os.path.basename(out)}：{last - first + 1} 页，{title}")


with open(os.path.join(ROOT, "data", "volumes.tsv"), encoding="utf-8", newline="") as f:
    volumes = list(csv.DictReader(f, delimiter="\t"))
full = (0, 0, W + 2 * BLEED, H + 2 * BLEED)
screens = {v["册"]: check(NAMES[v["册"]], {"/MediaBox": (0, 0, W, H)}) for v in volumes}
prints = {v["册"]: check(NAMES[v["册"]] + "-print", {"/MediaBox": full, "/BleedBox": full, "/TrimBox": (BLEED, BLEED, BLEED + W, BLEED + H)}) for v in volumes}
guide, _ = check("appendix-bleed", {"/MediaBox": (0, 0, 210, 297)})

if not shutil.which("zstd"):
    sys.exit("没有 zstd 命令，装好再运行")

screen, press = folder("screen-rgb"), folder("print-cmyk")
for v in volumes:
    name, (path, pdf), (_, big) = NAMES[v["册"]], screens[v["册"]], prints[v["册"]]
    shutil.copyfile(path, os.path.join(screen, f"kr4zh-{name}.pdf"))
    print(f"kr4zh-{name}.pdf：{len(pdf.pages)} 页")
    total, half = len(big.pages), int(v["上本"] or 0)
    if total % 2:
        sys.exit(f"{v['册名']}的印刷版有 {total} 页，胶装要偶数")
    if half % 2 or half >= total:
        sys.exit(f"{v['册名']}的上本是 {half} 页，应当是偶数，并且比总页数 {total} 少")
    out = os.path.join(press, f"kr4zh-print-{name}")
    if half:
        cut(big, 1, half, f"韩语DLC {v['册名']}上", out + "a.pdf")
        cut(big, half + 1, total, f"韩语DLC {v['册名']}下", out + "b.pdf")
    else:
        cut(big, 1, total, f"韩语DLC {v['册名']}", out + ".pdf")
shutil.copyfile(guide, os.path.join(press, "kr4zh-print-guide.pdf"))
print("kr4zh-print-guide.pdf")
pack(screen, "screen-rgb")
pack(press, "print-cmyk")
