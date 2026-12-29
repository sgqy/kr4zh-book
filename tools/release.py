#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10"
# dependencies = ["pypdf==7.4.2"]
# ///
# SPDX-License-Identifier: MIT
"""把编好的 PDF 打成发布用的两个压缩包，放进 build/release/。四本的两种版本和 print/ 里的三份都编好以后再运行：

    uv run tools/release.py

kr4zh-screen-rgb.tar.zst    屏幕版，四本，照原样放进去
kr4zh-print-cmyk.tar.zst    印刷版，去掉书签和链接，按 data/volumes.tsv 的“上本”分成能装订的几本；
                            另有每本的封面，按两种厚度的纸各一套，都有 PDF 和 JPG；还有中文、日文的印刷参考页

先核对每一页：屏幕版是成品大小，印刷版和封面四边都多出一样宽的出血，裁切框正好是成品。有一页不对就停下。
压缩用 zstd 命令，转 JPG 用 Ghostscript，要先装好。
"""
import csv
import math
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
DPI = 350  # 封面 JPG 的分辨率，製本直送要求 300～350

with open(os.path.join(ROOT, "tex", "krbook.cls"), encoding="utf-8") as f:
    cls = f.read()
W, H = map(float, re.search(r"paperwidth=([\d.]+)mm,paperheight=([\d.]+)mm", cls).groups())
BLEED = float(re.search(r"\\krbleed=([\d.]+)mm", cls)[1])
VERSION = re.search(r"\\krversion\{([\d.]+)\}", cls)[1]
with open(os.path.join(ROOT, "tex", "krbook.lua"), encoding="utf-8") as f:
    PAPERS = re.findall(r"sheet = ([\d.]+), extra = ([\d.]+)", f.read())  # 内页的纸每张多厚，书脊再加多少


def frame(w, h):
    """印刷用的一页应有的框，w、h 是成品的宽和高，单位 mm"""
    full = (0, 0, w + 2 * BLEED, h + 2 * BLEED)
    return {"/MediaBox": full, "/BleedBox": full, "/TrimBox": (BLEED, BLEED, BLEED + w, BLEED + h)}


def check(name, boxes):
    """打开 build/ 里的一份 PDF，逐页核对框。boxes 是 {框: (左, 下, 右, 上)}，单位 mm；各页不一样时给一列，一页一个"""
    path = os.path.join(ROOT, "build", name, name + ".pdf")
    if not os.path.exists(path):
        sys.exit(f"还没编：{path}")
    pdf = PdfReader(path)
    if isinstance(boxes, dict):
        boxes = [boxes] * len(pdf.pages)
    if len(boxes) != len(pdf.pages):
        sys.exit(f"{name} 有 {len(pdf.pages)} 页，应为 {len(boxes)} 页")
    for i, (page, wants) in enumerate(zip(pdf.pages, boxes), 1):
        for box, want in wants.items():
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
    count = sum(len(files) for _, _, files in os.walk(path))
    print(f"{os.path.basename(archive)}：{count} 个文件，{os.path.getsize(archive) / 2**20:.1f} MB")


def cut(pdf, first, last, title, out):
    writer = PdfWriter()
    writer.append(pdf, pages=(first - 1, last), import_outline=False)
    for page in writer.pages:
        page.pop("/Annots", None)
    writer.add_metadata({**(pdf.metadata or {}), "/Title": title})
    writer.write(out)
    print(f"{os.path.basename(out)}：{last - first + 1} 页，{title}")


def jpeg(pdf, out, w, h):
    """封面另转一份 CMYK 的 JPG。w、h 是带出血的宽和高，单位 mm"""
    subprocess.run([GS, "-q", "-dNOPAUSE", "-dBATCH", "-dSAFER", "-sDEVICE=jpegcmyk", f"-r{DPI}", "-dJPEGQ=95",
                    "-dTextAlphaBits=4", "-dGraphicsAlphaBits=4", "-sOutputFile=" + out, pdf], check=True)
    with open(out, "rb") as f:
        data = f.read()
    # 开头是一段一段的说明，0xDA 以后才是图像。去掉 Ghostscript 写进去的色彩配置，免得别的软件照着它改颜色；
    # 再写上分辨率，打开时才是实际大小
    head, at, size = [b"\xff\xe0\0\x10JFIF\0\1\1\1" + DPI.to_bytes(2, "big") * 2 + b"\0\0"], 2, None
    while data[at + 1] != 0xDA:
        end = at + 2 + int.from_bytes(data[at + 2:at + 4], "big")
        if data[at + 1] == 0xC0:  # 高、宽、几个颜色
            size = [int.from_bytes(data[at + i:at + i + 2], "big") for i in (7, 5)] + [data[at + 9]]
        if data[at + 1] not in (0xE0, 0xE2):
            head.append(data[at:end])
        at = end
    want = [w / 25.4 * DPI, h / 25.4 * DPI, 4]
    if not size or any(abs(a - b) > 1 for a, b in zip(size, want)):
        sys.exit(f"{out} 的宽、高和颜色数是 {size}，应为 {want}")
    with open(out, "wb") as f:
        f.write(data[:2] + b"".join(head) + data[at:])


GS = shutil.which("gs") or shutil.which("gswin64c")
if not GS or not shutil.which("zstd"):
    sys.exit("要用 zstd 和 Ghostscript（gs）两个命令，装好再运行")

with open(os.path.join(ROOT, "data", "volumes.tsv"), encoding="utf-8", newline="") as f:
    volumes = list(csv.DictReader(f, delimiter="\t"))
screens = {v["册"]: check(NAMES[v["册"]], {"/MediaBox": (0, 0, W, H)}) for v in volumes}
prints = {v["册"]: check(NAMES[v["册"]] + "-print", frame(W, H)) for v in volumes}
guides = {lang: check(f"print-guide-{lang}", {"/MediaBox": (0, 0, 210, 297)})[0] for lang in ("zh", "ja")}

# 装成一本一本的书：文件名、书名、整册的 PDF、从第几页到第几页
books = []
for v in volumes:
    big, name, title = prints[v["册"]][1], NAMES[v["册"]], f"韩语DLC {v['册名']}"
    total, half = len(big.pages), int(v["上本"] or 0)
    if total % 2:
        sys.exit(f"{v['册名']}的印刷版有 {total} 页，胶装要偶数")
    if half % 2 or half >= total:
        sys.exit(f"{v['册名']}的上本是 {half} 页，应当是偶数，并且比总页数 {total} 少")
    if half:
        books += [(name + "a", title + "上", big, 1, half), (name + "b", title + "下", big, half + 1, total)]
    else:
        books.append((name, title, big, 1, total))

# 封面：每种纸六张，顺序和 books 一样。书脊的算法和 krbook.lua 的 M.books 相同
covers = [(sheet, name, title, math.floor(((last - first + 1) / 2 * float(sheet) + float(extra)) * 10 + 0.5) / 10)
          for sheet, extra in PAPERS for name, title, _, first, last in books]
_, cover = check("print-cover", [frame(2 * W + spine, H) for *_, spine in covers])

screen, press = folder("screen-rgb"), folder("print-cmyk")
for v in volumes:
    path, pdf = screens[v["册"]]
    out = f"kr4zh-{NAMES[v['册']]}.pdf"
    shutil.copyfile(path, os.path.join(screen, out))
    print(f"{out}：{len(pdf.pages)} 页")
for name, title, big, first, last in books:
    cut(big, first, last, title, os.path.join(press, f"kr4zh-print-{name}.pdf"))
for lang, path in guides.items():
    shutil.copyfile(path, os.path.join(press, f"kr4zh-print-guide-{lang}.pdf"))
    print(f"kr4zh-print-guide-{lang}.pdf")
for i, (sheet, name, title, spine) in enumerate(covers, 1):
    out = os.path.join(press, f"cover-{sheet}mm", f"kr4zh-cover-{name}-{sheet}mm")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    cut(cover, i, i, f"{title} 封面，内页的纸每张 {sheet} mm，书脊 {spine} mm", out + ".pdf")
    jpeg(out + ".pdf", out + ".jpg", 2 * (W + BLEED) + spine, H + 2 * BLEED)
pack(screen, "screen-rgb")
pack(press, "print-cmyk")
