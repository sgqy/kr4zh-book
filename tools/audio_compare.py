#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10,<3.14"
# dependencies = ["kiwipiepy==0.26.0", "numpy"]
# ///
# SPDX-License-Identifier: MIT
"""拿对的读音和错的读音当样本，看录音里的一个词更像哪一种。

用法：uv run tools/audio_compare.py 名单.tsv       看要合成多少，花多少钱
      uv run tools/audio_compare.py 名单.tsv -y    合成样本，再比较。要付费

audio_check.py 靠语音识别，有的词读错了，识别器照样写成对的。拿不准的词用这个查。

名单一行查一处，用制表符隔开：行的编号，对的读音，错的读音。两种读音都带上前后的字，写成实际发音。
想试试换个拼法读得对不对，再加两列：原来的拼法，换成的拼法。

    2-10-1-14	복도에 돋짜리를	복도에 도자리를
    2-10-1-14	복도에 돋짜리를	복도에 도자리를	돗자리를	돋짜리를

同一个声音把两种读音各读几遍，当作样本，再到录音里找和样本最像的一段，看它离哪种更近。
换了拼法的行也读几遍，一起比。好用的拼法写进 data/respell.tsv，再运行 audio_speak.py。
样本都和录音放在一起，合成过的不再付费。
"""
import csv
import os
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np

import audio_speak
import audio_text
from audio_check import TAKES
from audio_speak import PRICE, RATE, path, read, tidy

SAMPLES = 4              # 每种读音读几遍。只读一遍，碰巧读偏了就看不准
TRIES = 2                # 换了拼法的行读几遍
SURE = 3                 # 百分之几。离两种读音的距离只差这么一点，算分不清


def mel(x):
    """对数梅尔谱，40 个频带，10 毫秒一帧"""
    size = RATE // 40
    power = np.abs(np.fft.rfft(np.lib.stride_tricks.sliding_window_view(x, size)[::RATE // 100] * np.hanning(size), 1024)) ** 2
    edge, at = np.linspace(*(2595 * np.log10(1 + np.array([80, 8000]) / 700)), 42), 2595 * np.log10(1 + np.fft.rfftfreq(1024, 1 / RATE) / 700)
    band = np.minimum((at - edge[:-2, None]) / (edge[1:-1] - edge[:-2])[:, None], (edge[2:, None] - at) / (edge[2:] - edge[1:-1])[:, None])
    s = np.log(power @ np.maximum(0, band).T + 1e-7)
    s = np.maximum(s - s.max(), -12)
    return s - s.mean(0) / 2


def nearest(job):
    """样本在录音里最像的一段：(距离, 从第几帧, 到第几帧)。快慢可以不一样，每拉长或者缩短一帧加 0.1"""
    sample, x = job
    far = np.sqrt(((sample[:, None] - x[None]) ** 2).mean(-1))
    cost, start = np.zeros(len(x) + 1), np.arange(len(x) + 1)      # 从哪一帧开始都行
    for d in far:
        same, slow = cost[:-1], cost[1:] + .1
        step, begin = np.minimum(same, slow) + d, np.where(same <= slow, start[:-1], start[1:])
        cost, start = np.full(len(x) + 1, 1e9), np.zeros(len(x) + 1, int)
        for j in range(len(x)):
            fast = cost[j] + .1 + d[j]
            cost[j + 1], start[j + 1] = (step[j], begin[j]) if step[j] <= fast else (fast, start[j])
    end = int(np.argmin(cost[1:])) + 1
    return cost[end] / len(sample), start[end], end


if __name__ == "__main__":
    names = [a for a in sys.argv[1:] if a != "-y"]
    if len(names) != 1:
        sys.exit(__doc__)
    with open(names[0], encoding="utf-8") as f:
        rows = [r for r in csv.reader(f, delimiter="\t") if r and not r[0].startswith("#")]
    script = {r["id"]: r for vol in sorted({int(r[0][0]) for r in rows}) for r in audio_text.script(vol)}

    samples, tries = {}, []                                    # {(第几处, 是不是对的): [(行, 第几遍)]}，[(第几处, 说明, 行, 第几遍)]
    for n, (name, right, wrong, *change) in enumerate(rows):
        line = script[name]
        for good, text in ((True, right), (False, wrong)):
            samples[n, good] = [({**line, "spell": text + ("" if text[-1] in ".?,!" else ".")}, k) for k in range(1, SAMPLES + 1)]
        tries += [(n, "现在的拼法", line, k) for k in range(1, TAKES + 1) if os.path.exists(path(line, k))]
        if change:
            old, new = change
            if old not in line["spell"]:
                sys.exit(f"{name} 里没有 {old}：{line['spell']}")
            tries += [(n, f"{old} 拼成 {new}", {**line, "spell": line["spell"].replace(old, new)}, k) for k in range(1, TRIES + 1)]

    todo = {path(*job): job for job in [j for jobs in samples.values() for j in jobs] + [t[2:] for t in tries] if not os.path.exists(path(*job))}
    size = sum(len(line["spell"]) for line, _ in todo.values())
    print(f"查 {len(rows)} 处，要合成 {len(todo)} 段，{size:,} 字符，约 {size * PRICE:.3f} 美元")
    if todo and "-y" not in sys.argv:
        sys.exit()
    if todo:
        audio_speak.speak(todo.values())

    shape = {path(*job): mel(tidy(read(path(*job)), .35)) for job in [j for jobs in samples.values() for j in jobs] + [t[2:] for t in tries]}
    jobs = [(shape[path(*s)], shape[path(line, k)]) for n, _, line, k in tries for good in (True, False) for s in samples[n, good]]
    with ProcessPoolExecutor() as pool:
        found = iter(list(pool.map(nearest, jobs, chunksize=4)))
    for n, how, line, k in tries:
        right, wrong = ([next(found) for _ in range(SAMPLES)] for _ in range(2))
        right, wrong = ([f for f in s if f[0] > 0] for s in (right, wrong))                      # 距离是 0，说明样本就是这段录音
        a, b = (float(np.mean([f[0] for f in s])) for s in (right, wrong))
        gap, (_, start, end) = (b - a) / (a + b) * 200, min(right + wrong)
        word = "像对的" if gap > SURE else "像错的" if gap < -SURE else "分不清"
        print(f"{line['id']} {line['voice']}｜对 {rows[n][1]}｜错 {rows[n][2]}｜{how}，第 {k} 遍：{word}（{gap:+.0f}%），在 {start / 100:.1f}～{end / 100:.1f} 秒")
