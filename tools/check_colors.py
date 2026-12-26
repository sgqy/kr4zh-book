# /// script
# requires-python = ">=3.10"
# ///
# SPDX-License-Identifier: MIT
"""检查 data/colors.tsv：对比度、三类色盲下能否分清、印刷用墨、单色印刷能否看清。

用法：uv run tools/check_colors.py
色盲模拟用 Machado 等 2009 年的矩阵（严重度 1.0），色差用 CIEDE2000。
"""
import csv
import math
import sys
from itertools import combinations
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SIM = {
    "正常": ((1, 0, 0), (0, 1, 0), (0, 0, 1)),
    "红色盲": ((0.152286, 1.052583, -0.204868), (0.114503, 0.786281, 0.099216), (-0.003882, -0.048116, 1.051998)),
    "绿色盲": ((0.367322, 0.860646, -0.227968), (0.280085, 0.672501, 0.047413), (-0.011820, 0.042940, 0.968881)),
    "蓝色盲": ((1.255528, -0.076749, -0.178779), (-0.078411, 0.930809, 0.147602), (0.004733, 0.691367, 0.303900)),
}
MIN_TEXT = 4.5  # WCAG AA 正文
MIN_RUBY = 7.0  # 注音只有 6.7 pt，要求更高
MIN_DE = 11.0   # 任何两种字色在任何一种视觉下的最小色差


def linear(hexcolor):
    v = [int(hexcolor[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in v]


def luminance(rgb):
    return 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]


def contrast(a, b):
    x, y = sorted((luminance(a), luminance(b)), reverse=True)
    return (x + 0.05) / (y + 0.05)


def simulate(rgb, m):
    return [min(1, max(0, sum(m[i][j] * rgb[j] for j in range(3)))) for i in range(3)]


def lab(rgb):
    x = (0.4124564 * rgb[0] + 0.3575761 * rgb[1] + 0.1804375 * rgb[2]) / 0.95047
    y = 0.2126729 * rgb[0] + 0.7151522 * rgb[1] + 0.0721750 * rgb[2]
    z = (0.0193339 * rgb[0] + 0.1191920 * rgb[1] + 0.9503041 * rgb[2]) / 1.08883
    f = [t ** (1 / 3) if t > 216 / 24389 else (24389 / 27 * t + 16) / 116 for t in (x, y, z)]
    return 116 * f[1] - 16, 500 * (f[0] - f[1]), 200 * (f[1] - f[2])


def ciede2000(p, q):
    l1, a1, b1 = p
    l2, a2, b2 = q
    cm = (math.hypot(a1, b1) + math.hypot(a2, b2)) / 2
    g = 0.5 * (1 - math.sqrt(cm ** 7 / (cm ** 7 + 25 ** 7)))
    a1, a2 = a1 * (1 + g), a2 * (1 + g)
    c1, c2 = math.hypot(a1, b1), math.hypot(a2, b2)
    h1 = math.degrees(math.atan2(b1, a1)) % 360 if c1 else 0
    h2 = math.degrees(math.atan2(b2, a2)) % 360 if c2 else 0
    dl, dc = l2 - l1, c2 - c1
    dh = 0 if not c1 * c2 else (h2 - h1 + 180) % 360 - 180
    dH = 2 * math.sqrt(c1 * c2) * math.sin(math.radians(dh / 2))
    lm, cm = (l1 + l2) / 2, (c1 + c2) / 2
    if not c1 * c2:
        hm = h1 + h2
    elif abs(h1 - h2) <= 180:
        hm = (h1 + h2) / 2
    else:
        hm = ((h1 + h2 + 360) / 2) % 360
    t = (1 - 0.17 * math.cos(math.radians(hm - 30)) + 0.24 * math.cos(math.radians(2 * hm))
         + 0.32 * math.cos(math.radians(3 * hm + 6)) - 0.20 * math.cos(math.radians(4 * hm - 63)))
    sl = 1 + 0.015 * (lm - 50) ** 2 / math.sqrt(20 + (lm - 50) ** 2)
    sc, sh = 1 + 0.045 * cm, 1 + 0.015 * cm * t
    rt = (-math.sin(math.radians(60 * math.exp(-(((hm - 275) / 25) ** 2))))
          * 2 * math.sqrt(cm ** 7 / (cm ** 7 + 25 ** 7)))
    return math.sqrt((dl / sl) ** 2 + (dc / sc) ** 2 + (dH / sh) ** 2 + rt * dc / sc * dH / sh)


def main():
    assert abs(ciede2000((50, 2.6772, -79.7751), (50, 0, -82.7485)) - 2.0425) < 1e-3  # Sharma 2005 的第 1 组校验数据
    rows = list(csv.DictReader((ROOT / "data/colors.tsv").open(encoding="utf-8"), delimiter="\t"))
    bad = []
    text = {r["名称"]: linear(r["屏幕RGB"]) for r in rows if r["类别"] == "字"}
    tint = {r["名称"]: linear(r["屏幕RGB"]) for r in rows if r["类别"] == "底"}
    white = [1, 1, 1]

    print("对比度（白底 / 最深的底色）")
    for n, c in text.items():
        w, t = contrast(c, white), min(contrast(c, b) for b in tint.values())
        need = MIN_RUBY if n == "hanja" else MIN_TEXT
        ok = w >= need and t >= MIN_TEXT * 0.85
        print(f"  {n:7} {w:5.2f} / {t:4.2f}  {'合格' if ok else '不合格'}")
        if not ok:
            bad.append(f"{n} 对比度不够")
    for n, c in tint.items():
        k = contrast([0, 0, 0], c)
        if k < 14:
            bad.append(f"{n} 底色太深，黑字对比度只有 {k:.1f}")

    print("字色两两之间的最小色差（含黑色）")
    pool = {**text, "black": [0, 0, 0]}
    for view, m in SIM.items():
        de = {(a, b): ciede2000(lab(simulate(pool[a], m)), lab(simulate(pool[b], m))) for a, b in combinations(pool, 2)}
        # slate 只用在标题和线条，和正文黑色不需要区分
        de.pop(("slate", "black"), None)
        (a, b), v = min(de.items(), key=lambda kv: kv[1])
        ok = v >= MIN_DE
        print(f"  {view}  {v:5.1f}  {a}–{b}  {'合格' if ok else '不合格'}")
        if not ok:
            bad.append(f"{view}下 {a} 和 {b} 太接近")

    print("印刷用墨")
    for r in rows:
        inks = [float(x) for x in r["印刷CMYK"].split(",")]
        color_inks = sum(1 for x in inks[:3] if x)
        total = sum(inks)
        thin = [x for x in inks if 0 < x < 5]
        ok = color_inks <= 2 and total <= 240 and not thin
        print(f"  {r['名称']:8} C{inks[0]:g} M{inks[1]:g} Y{inks[2]:g} K{inks[3]:g}  总墨量 {total:g}%  {'合格' if ok else '不合格'}")
        if not ok:
            bad.append(f"{r['名称']} 彩墨超过两种、总墨量过高，或网点小于 5%")

    print("结论：" + ("全部合格" if not bad else "；".join(bad)))
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()
