#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10,<3.14"
# dependencies = ["kiwipiepy==0.26.0", "numpy"]
# ///
# SPDX-License-Identifier: MIT
"""把选好的录音按篇拼起来，调到一样响，压成 Opus，放进 build/audio/vol1/、vol2/、vol3/。

用法：uv run tools/audio_pack.py 1

课文一篇一个文件，vol1-06-1.opus 是第一册第 6 课的课文一，vol3-04-2.opus 是第三册第 4 单元精读的第二篇。
听力一题一个文件，只读一遍，vol2-t1-q01.opus 是第二册第一场测试的第 1 题；另有一个整场的，报题号，每题读两遍，留出选答案的时间。
还会写一份 index.json，记着每篇的题目、长度、文字的出处，和每一行从第几秒开始。整场的记着每道题从第几秒开始。

第一次运行要联网，合成整场听力里报的题号，三册一共约 1 美分。别的录音都用已经合成好的。

Opus 的参数：单声道，24 kHz，可变码率 32 kbps，每帧 20 毫秒，audio 模式。RFC 7587 建议宽带语音用 16～20 kbps，
全频带语音用 28～40 kbps。我们的录音到 12 kHz 为止，在两者之间，32 kbps 够用。要换码率，改 BITRATE 再运行一次，不用重新合成。
"""
import json
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np

import audio_speak
import audio_text
from audio_check import Ear
from audio_speak import RATE, path, read, stem, tidy

BITRATE = "32k"
LICENSE = "https://github.com/sgqy/kr4zh-book/blob/main/LICENSE-AUDIO.md"
LOUD = -19               # LUFS，单声道语音的常用值
PEAK = .84               # 峰值留 1.5 dB，压成 Opus 以后会再高一点
TURN, PARAGRAPH = .5, .8  # 秒。换一个人说话，和同一个人另起一段
SENTENCE = .45           # 秒。同一段太长，分成了几次合成，接起来的地方
AGAIN, ANSWER = 3, 8     # 秒。整场听力里，第二遍之前，和每道题选答案
BOOK = {1: "第一册", 2: "第二册", 3: "第三册"}


def quiet(seconds):
    return np.zeros(int(seconds * RATE))


def loudness(x):
    """按 ITU-R BS.1770 加权，静音不算"""
    size = RATE * 2 // 5
    if len(x) < size:
        x = np.pad(x, (0, size - len(x)))
    f = np.lib.stride_tricks.sliding_window_view(x, size)[::size // 4]
    z = np.exp(-2j * np.pi * np.fft.rfftfreq(size, 1 / RATE) / 48000)
    shelf = (1.53512485958697 - 2.69169618940638 * z + 1.19839281085285 * z ** 2) / (1 - 1.69065929318241 * z + .73248077421585 * z ** 2)
    high = (1 - 2 * z + z ** 2) / (1 - 1.99004745483398 * z + .99007225036621 * z ** 2)
    power = 2 * np.sum(np.abs(np.fft.rfft(f) * shelf * high) ** 2, 1) / size ** 2
    for gate in (1e-7, .1):
        power = power[power > (gate if gate < 1e-3 else gate * power.mean())]
    return -.691 + 10 * np.log10(power.mean())


def even(x, usual):
    """调到 LOUD。太短的句子量不准，和这个声音平时的响度最多差 3 dB"""
    gain = 10 ** ((LOUD - np.clip(loudness(x), usual - 3, usual + 3)) / 20)
    return limit(x * gain)


def limit(x):
    """把超过 PEAK 的尖峰压下去。音量在前后 60 毫秒里慢慢变，听不出来"""
    n, w = RATE // 200, 6
    top = np.abs(np.pad(x, (0, -len(x) % n))).reshape(-1, n).max(1)
    need = np.pad(np.minimum(1, PEAK / np.maximum(top, 1e-9)), w, constant_values=1)
    low = np.lib.stride_tricks.sliding_window_view(need, 2 * w + 1).min(1)
    soft = np.convolve(np.pad(low, w - 1, mode="edge"), np.ones(2 * w - 1) / (2 * w - 1), "valid")
    return x * np.interp(np.arange(len(x)), (np.arange(len(top)) + .5) * n, soft)


def encode(name, x, **tags):
    """同样的声音，每次压出来的文件一样"""
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "1", "-i", "-", "-c:a", "libopus", "-b:a", BITRATE, "-vbr", "on",
                    "-compression_level", "10", "-application", "audio", "-frame_duration", "20", *(a for k, v in tags.items() for a in ("-metadata", f"{k}={v}")),
                    "-metadata:s:a", "language=kor", "-fflags", "+bitexact", "-flags:a", "+bitexact", name],
                   input=(x * 32767).round().astype("<i2").tobytes(), check=True)


def head(vol, unit):
    """第 6 课、第 4 单元，测试用它自己的标题"""
    if unit[0] == "t":
        return next(r["标题"] for r in audio_text.table("tests.tsv") if r["册"] == str(vol) and r["编号"] == unit[1:])
    return f"第 {unit} {'课' if vol == 1 else '单元'}"


def short(unit):
    return unit if unit[0] == "t" else f"{int(unit):02}"


def main(vol):
    lines, ear, credits = audio_text.script(vol), Ear(), audio_text.credits(vol)
    usual = ear.usual(lines)
    sound = {stem(r): tidy(read(path(r, ear.best(r, usual)[0]))) for r in lines}
    by = {}
    for r in {stem(r): r for r in lines}.values():
        if len(r["say"]) > 15:
            by.setdefault(r["voice"], []).append(loudness(sound[stem(r)]))
    level = {v: float(np.median(k)) for v, k in by.items()}
    sound = {stem(r): even(sound[stem(r)], level[r["voice"]]) for r in lines}

    pieces = {}
    for r in lines:
        pieces.setdefault((r["unit"], r["piece"]), []).append(r)
    numbers = {(u, p): dict(id=f"{vol}-{u}-{p}-00", voice="SunHi", spell="번, ".join(audio_text.sino(int(n)) for n in re.findall(r"\d+", group[0]["title"])) + "번.")
               for (u, p), group in pieces.items() if p[0] == "q"}
    audio_speak.speak([(r, 1) for r in numbers.values() if not os.path.exists(path(r))])

    out = os.path.join(audio_text.ROOT, "build", "audio", f"vol{vol}")
    os.makedirs(out, exist_ok=True)
    made, exams = [], {}
    for (unit, piece), group in pieces.items():
        parts, at, starts = [quiet(.3)], .3, []
        for r, after in zip(group, group[1:] + [None]):
            starts.append(round(at, 2))
            x = [sound[stem(r)], quiet(.5 if after is None else TURN if after["who"] != r["who"] else SENTENCE if after["paragraph"] == r["paragraph"] else PARAGRAPH)]
            parts += x
            at += sum(map(len, x)) / RATE
        x = np.concatenate(parts)
        made.append(dict(file=f"vol{vol}-{short(unit)}-{piece}.opus", title=f"{head(vol, unit)} {group[0]['title']}", sound=x, head=head(vol, unit), name=group[0]["title"],
                         lines=[dict(id=r["id"], at=s, who=r["who"], voice=r["voice"], text=r["text"]) for s, r in zip(starts, group)]))
        if (unit, piece) in credits:
            made[-1]["credit"] = credits[unit, piece]
        if piece[0] == "q":
            count = len(re.findall(r"\d+", group[0]["title"]))
            call = even(tidy(read(path(numbers[unit, piece]))), level["SunHi"])
            parts, marks = exams.setdefault(unit, ([], []))
            marks.append(dict(at=round(sum(map(len, parts)) / RATE + .4, 2), text=group[0]["title"].removeprefix("听力 ")))
            parts.extend([quiet(.5), call, quiet(.5), x, quiet(AGAIN), x, quiet(ANSWER * count)])
    for unit, (parts, marks) in exams.items():
        made.append(dict(file=f"vol{vol}-{short(unit)}-listening.opus", title=f"{head(vol, unit)} 听力 整场", sound=np.concatenate(parts), head=head(vol, unit), name="听力 整场", lines=[], marks=marks))
    order = {short(u): n for n, u in enumerate(dict.fromkeys(u for u, _ in pieces))}
    made.sort(key=lambda m: order[m["file"].split("-")[1]])   # 整场的排在那一场各题后面

    def save(job):
        track, m = job
        x, c = m.pop("sound"), m.get("credit")
        name = os.path.join(out, m["file"])
        encode(name, x, title=m["title"], artist="合成语音", album=f"韩语DLC {BOOK[vol]}", track=track, license=LICENSE,
               comment="合成语音，不是真人录音" + (f"。文字{c['how']}：{c['text']}。{c['license']}。{c['url']}" if c else ""))
        m.update(seconds=round(len(x) / RATE, 2), bytes=os.path.getsize(name))

    with ThreadPoolExecutor(8) as pool:
        list(pool.map(save, enumerate(made, 1)))
    with open(os.path.join(out, "index.json"), "w", encoding="utf-8") as f:
        json.dump(made, f, ensure_ascii=False, indent=1)
    seconds, size = sum(m["seconds"] for m in made), sum(m["bytes"] for m in made)
    print(f"{out}：{len(made)} 个文件，{seconds / 60:.0f} 分钟，{size / 1e6:.1f} MB，平均 {size * 8 / seconds / 1000:.0f} kbps")


if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in "123":
        sys.exit(__doc__)
    main(int(sys.argv[1]))
