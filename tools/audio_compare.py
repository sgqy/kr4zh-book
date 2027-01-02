#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10,<3.14"
# dependencies = ["kiwipiepy==0.26.0", "numpy"]
# ///
# SPDX-License-Identifier: MIT
"""拿对的读音和错的读音当样本，看录音里的一个词更像哪一种。

用法：uv run tools/audio_compare.py 名单.tsv       看要合成多少，花多少钱
      uv run tools/audio_compare.py 名单.tsv -y    合成样本，再比较。要付费

audio_check.py 靠语音识别，有的词读错了，识别器照样写成对的；它没见过的词，读对了也写不出来。拿不准的词用这个查。

名单一行查一处，用制表符隔开：行的编号，对的读音，错的读音。两种读音都带上前后的字，写成实际发音。错的读音可以写几种，用 / 隔开。
一行里有两处差不多的，就多带几个字，免得比到另一处去；结果的最后写着在第几秒，可以核对。
想试试换个拼法读得对不对，再加两列：原来的拼法，换成的拼法。

    2-10-1-14	복도에 돋짜리를	복도에 독짜리를/복도에 도자리를
    2-10-1-14	복도에 돋짜리를	복도에 독짜리를	돗자리를	돋짜리를

同一个声音把每种读音各读几遍，当作样本。先看样本自己分不分得开：有的声音把 [쌔] 和 [새] 读得一样，那就没法比。
再把样本和录音里最像的一段对齐，只看两种样本不一样的地方，算录音离哪种近。对的样本的平均算 1，错的样本的平均算 -1，
录音在 0.5 以上就是像对的，在 -0.5 以下就是像错的，中间的分不清。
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
SURE = .5                # 录音要偏到哪一边多少才算数
APART = 7 / 8            # 样本里有这么多认得出自己是哪种读音，才算分得开


def shape(x):
    """声音的样子，10 毫秒一帧：40 个频带的对数梅尔谱，换成 16 个倒谱系数，再加上它们变化的快慢"""
    size = RATE // 40
    power = np.abs(np.fft.rfft(np.lib.stride_tricks.sliding_window_view(x, size)[::RATE // 100] * np.hanning(size), 1024)) ** 2
    edge, at = np.linspace(*(2595 * np.log10(1 + np.array([80, 8000]) / 700)), 42), 2595 * np.log10(1 + np.fft.rfftfreq(1024, 1 / RATE) / 700)
    band = np.minimum((at - edge[:-2, None]) / (edge[1:-1] - edge[:-2])[:, None], (edge[2:, None] - at) / (edge[2:] - edge[1:-1])[:, None])
    s = np.log(power @ np.maximum(0, band).T + 1e-7)
    s = np.maximum(s - s.max(), -12)
    c = (s - s.mean(0) / 2) @ np.cos(np.pi * (np.arange(40)[:, None] + .5) * np.arange(16) / 40) * (2 / 40) ** .5
    d = np.zeros_like(c)
    d[2:-2] = (c[4:] - c[:-4]) / 2 + (c[3:-1] - c[1:-3]) / 4
    return np.hstack([c, d])


def line_up(job):
    """把样本和 x 里最像的一段对齐，whole 是要和整个 x 对齐。快慢可以不一样，每拉长或者缩短一帧加 0.1。
    返回 (从第几帧, 到第几帧, 样本在 x 的每一帧上是什么样子)，没有对上的帧是空的"""
    sample, x, whole = job
    far = np.sqrt(((sample[:, None, :16] - x[None, :, :16]) ** 2).mean(-1))
    cost, back = np.full((len(sample) + 1, len(x) + 1), 1e9), np.zeros((len(sample) + 1, len(x) + 1), int)
    cost[0, :1 if whole else None] = 0                          # 不要求对齐整个 x 的时候，从哪一帧开始都行
    for i, d in enumerate(far, 1):
        same, slow, run = cost[i - 1, :-1], cost[i - 1, 1:] + .1, np.cumsum(d + .1)
        step = np.minimum(same, slow) + d
        cost[i, 1:] = np.minimum.accumulate(step - run) + run   # 样本停在这一帧，x 往前走
        back[i, 1:] = np.where(cost[i, 1:] < step - 1e-6, 2, same > slow)
    i, j = len(sample), len(x) if whole else int(np.argmin(cost[-1, 1:])) + 1
    end, pairs = j, {}
    while i:
        start = j - 1
        pairs.setdefault(start, []).append(i - 1)
        i, j = i - (back[i, j] < 2), j - (back[i, j] != 1)
    y = np.full((len(x), sample.shape[1]), np.nan)
    for j, i in pairs.items():
        y[j] = sample[i].mean(0)
    return start, end, y


def middle(samples):
    """几个样本的平均，空的帧不算"""
    have = ~np.isnan(samples)
    return np.where(have, samples, 0).sum(0) / np.where(have.any(0), have.sum(0), np.nan)


def lean(x, right, wrong, spread):
    """x 的每一帧偏向哪种样本，正的是偏向 right。两种样本差不多的帧不算"""
    a, b, n, k = middle(right), middle(wrong), len(right), len(wrong)
    s = (((x - b) ** 2 / (1 + 1 / k) - (x - a) ** 2 / (1 + 1 / n)) / spread / 2).sum(1)
    differ = np.nan_to_num(((a - b) ** 2 / spread / (1 / n + 1 / k)).mean(1))
    return np.nan_to_num(s) * np.maximum(0, 1 - 1 / np.maximum(np.convolve(differ, np.ones(7) / 7, "same"), 1e-9))


def judge(spots):
    """spots 是 [(每种读音的样本文件，对的放第一, 录音文件)]。
    每一处返回 (样本认对了多少, 每段录音的结果)。认对多少和结果里的 where，都是一种错的读音一个数"""
    names = {p for groups, takes in spots for p in [*takes, *(p for g in groups for p in g)]}
    look = {p: shape(tidy(read(p), .35)) for p in names}
    todo = {}
    for groups, takes in spots:
        every = [p for g in groups for p in g]
        todo.update({(p, x, False): None for x in takes for p in every if p != x})     # 录音正好就是样本的，不和自己比
        todo.update({(p, x, True): None for x in every for p in every if p != x})
    with ProcessPoolExecutor() as pool:
        found = dict(zip(todo, pool.map(line_up, [(look[p], look[x], whole) for p, x, whole in todo], chunksize=16)))
    apart = [look[x] - found[p, x, True][2] for groups, _ in spots for g in groups for x in g for p in g if p != x]
    spread = np.nanmedian(np.concatenate(apart) ** 2, 0) / .455 / 2                    # 同一种读音，每一遍会差多少。用中位数估计方差，要除以 .455

    out = []
    for groups, takes in spots:
        def against(x, k, whole):
            """x 偏向对的，还是偏向第 k 种错的"""
            right, wrong = ([found[p, x, whole] for p in groups[g] if p != x] for g in (0, k))
            start, end = (int(np.median([f[e] for f in right + wrong])) for e in (0, 1))
            return lean(look[x], *(np.array([f[2] for f in s]) for s in (right, wrong)), spread)[start:end].sum(), start, end

        told, scale = [], []
        for k in range(1, len(groups)):
            own = [[against(x, k, True)[0] for x in groups[g]] for g in (0, k)]
            top, low = map(np.mean, own)
            told.append(float(np.mean([s > (top + low) / 2 for s in own[0]] + [s < (top + low) / 2 for s in own[1]])) if top > low else 0)
            scale.append(((top + low) / 2, max(top - low, 1e-9) / 2))
        result = []
        for x in takes:
            got = [against(x, k, False) for k in range(1, len(groups))]
            result.append(dict(where=[float((g[0] - mid) / half) for g, (mid, half) in zip(got, scale)], start=got[0][1], end=got[0][2]))
        out.append((told, result))
    return out


def verdict(told, where, wrong):
    """更像哪一种，写给人看。有几种错的读音，就看最像的那一种"""
    clear = [(w, name) for w, t, name in zip(where, told, wrong) if t >= APART]
    if not clear:
        return "样本分不开"
    w, name = min(clear)
    word = "像对的" if w > SURE else "像错的" if w < -SURE else "分不清"
    return f"{word}（{w:+.1f}）" + f"，最近的是 {name}" * (w <= SURE and len(wrong) > 1) + "".join(f"，和 {n} 的样本分不开" for n, t in zip(wrong, told) if t < APART)


if __name__ == "__main__":
    names = [a for a in sys.argv[1:] if a != "-y"]
    if len(names) != 1:
        sys.exit(__doc__)
    with open(names[0], encoding="utf-8") as f:
        rows = [r for r in csv.reader(f, delimiter="\t") if r and not r[0].startswith("#")]
    script = {r["id"]: r for vol in sorted({int(r[0][0]) for r in rows}) for r in audio_text.script(vol)}

    samples, tries = [], []                                    # [每种读音的 [(行, 第几遍)]]，[[(说明, 行, 第几遍)]]
    for name, right, wrong, *change in rows:
        line = script[name]
        samples.append([[({**line, "spell": text + ("" if text[-1] in ".?,!" else ".")}, k) for k in range(1, SAMPLES + 1)] for text in [right, *wrong.split("/")]])
        tries.append([("现在的拼法", line, k) for k in range(1, TAKES + 1) if os.path.exists(path(line, k))])
        if change:
            old, new = change
            if old not in line["spell"]:
                sys.exit(f"{name} 里没有 {old}：{line['spell']}")
            tries[-1] += [(f"{old} 拼成 {new}", {**line, "spell": line["spell"].replace(old, new)}, k) for k in range(1, TRIES + 1)]

    todo = {path(*job): job for job in [j for s in samples for g in s for j in g] + [t[1:] for s in tries for t in s] if not os.path.exists(path(*job))}
    size = sum(len(line["spell"]) for line, _ in todo.values())
    print(f"查 {len(rows)} 处，要合成 {len(todo)} 段，{size:,} 字符，约 {size * PRICE:.3f} 美元")
    if todo and "-y" not in sys.argv:
        sys.exit()
    if todo:
        audio_speak.speak(todo.values())

    found = judge([([[path(*j) for j in g] for g in s], [path(*t[1:]) for t in takes]) for s, takes in zip(samples, tries)])
    for (name, right, wrong, *_), takes, (told, result) in zip(rows, tries, found):
        for (how, line, k), r in zip(takes, result):
            print(f"{name} {line['voice']}｜对 {right}｜错 {wrong}｜{how}，第 {k} 遍：{verdict(told, r['where'], wrong.split('/'))}，在 {r['start'] / 100:.1f}～{r['end'] / 100:.1f} 秒")
