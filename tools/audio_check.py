#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10,<3.14"
# dependencies = ["kiwipiepy==0.26.0", "numpy"]
# ///
# SPDX-License-Identifier: MIT
"""让 Azure 的语音识别来听合成的录音，找出漏读、读错的行，重读几遍，留最好的一遍。

用法：uv run tools/audio_check.py 1          第一册听过的结果：哪几行可疑，为什么。不花钱
      uv run tools/audio_check.py 1 -y       没听过的都听一遍，可疑的重读、再听，最多读三遍。要付费
      uv run tools/audio_check.py 1 -y 1     只听第一遍，不重读

分两步听。第一步不给原文，让它自己写出听到的字；两边都按发音规则换成实际读音再比，写法不同、读音相同的不算错。
第二步把对不上的那几个词剪出来，连同原文给它打分，看是真的读错，还是识别写错了。
另外按声音算出平时的音高，比平时高出太多的行，多半读得激动，也重读。
结果存在 build/audio/heard.json，听过的不再付费。
机器挑得不对，可以把想用的录音文件名（不带 .wav）写进 build/audio/pick.txt，一行一个。
"""
import base64
import difflib
import io
import json
import os
import re
import sys
import time
import wave
from concurrent.futures import ThreadPoolExecutor

import numpy as np

import audio_speak
import audio_text
from audio_speak import RATE, path, post, read, stem, tidy, voiced
from azure_key import load

HEARD = os.path.join(audio_text.ROOT, "build", "audio", "heard.json")
PICK = os.path.join(audio_text.ROOT, "build", "audio", "pick.txt")
PRICE = 1 / 3600         # 美元一秒
TAKES = 3
LOW = 60                 # 听成了别的字，分数又低于这个数，算读错
WORST = 45               # 低于这个数，不管听成什么都算
HIGH = 4.5               # 半音。音高比这个声音平时高出这么多，算激动

# ---------- 谚文换成实际读音 ----------
ONSET, VOWEL = "ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ", "ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ"
CODA = ["", *"ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ"]
TENSE, ASPIRATED, NASAL = dict(zip("ㄱㄷㅂㅅㅈ", "ㄲㄸㅃㅆㅉ")), dict(zip("ㄱㄷㅂㅈ", "ㅋㅌㅍㅊ")), dict(zip("ㄱㄷㅂ", "ㅇㄴㅁ"))
LINK = {"ㄳ": "ㄱㅆ", "ㄵ": "ㄴㅈ", "ㄺ": "ㄹㄱ", "ㄻ": "ㄹㅁ", "ㄼ": "ㄹㅂ", "ㄽ": "ㄹㅆ", "ㄾ": "ㄹㅌ", "ㄿ": "ㄹㅍ", "ㅄ": "ㅂㅆ"}
CLOSED = {c: k for k, v in {"ㄱ": "ㄱㄲㅋㄳㄺ", "ㄷ": "ㄷㅅㅆㅈㅊㅌ", "ㅂ": "ㅂㅍㅄㄿ", "ㄴ": "ㄴㄵ", "ㄹ": "ㄹㄼㄽㄾ", "ㅁ": "ㅁㄻ", "ㅇ": "ㅇ"}.items() for c in v}
MERGED = str.maketrans({"ㅐ": "ㅔ", "ㅒ": "ㅔ", "ㅖ": "ㅔ", "ㅚ": "ㅞ", "ㅙ": "ㅞ"})


def sounds(text):
    """不分词，连着读。只用来比较两段文字读起来一不一样"""
    a = [[ONSET[(ord(c) - 0xAC00) // 588], VOWEL[(ord(c) - 0xAC00) % 588 // 28], CODA[(ord(c) - 0xAC00) % 28]] for c in text if "가" <= c <= "힣"]
    for x, y in zip(a, a[1:] + [None]):
        c = x[2]
        if y is None:
            x[2] = CLOSED.get({"ㅎ": "ㄷ", "ㄶ": "ㄴ", "ㅀ": "ㄹ"}.get(c, c), "")
            continue
        o = y[0]
        if c in ("ㅎ", "ㄶ", "ㅀ"):
            rest = {"ㅎ": "", "ㄶ": "ㄴ", "ㅀ": "ㄹ"}[c]
            if o == "ㅇ":
                x[2], y[0] = "", rest or "ㅇ"
                continue
            if o in ASPIRATED or o == "ㅅ":
                x[2], y[0] = rest, ASPIRATED.get(o, "ㅆ")
                continue
            c = rest or ("ㄴ" if o == "ㄴ" else "ㄷ")
        if o == "ㅇ" and c and c != "ㅇ":
            x[2], y[0] = LINK[c] if c in LINK else ("", c)
            if y[0] in "ㄷㅌ" and y[1] in "ㅣㅕ":
                y[0] = {"ㄷ": "ㅈ", "ㅌ": "ㅊ"}[y[0]]
            continue
        if not c:
            continue
        r = CLOSED[c]
        if c + o + y[1] == "ㄹㄱㅔ":              # 할게요 读成 할께요
            y[0] = "ㄲ"
        if o == "ㅎ" and r in "ㄱㄷㅂ":
            x[2], y[0] = "ㄹ" if c in "ㄺㄼ" else "", "ㅊ" if c == "ㅈ" else ASPIRATED[r]
            continue
        if c in "ㄵㄻㄼㄾ" and o in TENSE:
            y[0] = TENSE[o]
        if r in "ㄱㄷㅂ":
            if o in "ㄴㅁㄹ":
                r, y[0] = NASAL[r], "ㄴ" if o == "ㄹ" else o
            else:
                y[0] = TENSE.get(o, o)
        elif r + o in ("ㄴㄹ", "ㄹㄴ"):
            r = y[0] = "ㄹ"
        elif r in "ㅁㅇ" and o == "ㄹ":
            y[0] = "ㄴ"
        x[2] = r
    out = ""
    for o, v, c in a:
        v = v.translate(MERGED)
        if v == "ㅢ" and o != "ㅇ":
            v = "ㅣ"
        if o in "ㅈㅉㅊ":
            v = {"ㅑ": "ㅏ", "ㅕ": "ㅓ", "ㅛ": "ㅗ", "ㅠ": "ㅜ"}.get(v, v)
        out += chr(0xAC00 + ONSET.index(o) * 588 + VOWEL.index(v) * 28 + CODA.index(c))
    return out


def differ(want, got):
    """读音对不上的地方，[(从第几个音节, 到第几个音节, 说明)]。“의”读成“에”“이”是对的"""
    a, b = sounds(want), sounds(got)
    return [(i, j, f"{a[max(0, i - 2):i]}[{a[i:j]}]{a[j:j + 2]} 听成 {b[k:m] or '（没有）'}")
            for tag, i, j, k, m in difflib.SequenceMatcher(None, a, b, False).get_opcodes()
            if tag != "equal" and not (a[i:j] == "의" and b[k:m] in ("에", "이"))]


# ---------- 听 ----------
def chunks(x, longest=25):
    """接口一次只听 30 秒以内的，太长就在停顿处分开"""
    out, start, last = [], 0, None
    gaps = [(a[1] + b[0]) / 2 for a, b in zip(voiced(x), voiced(x)[1:]) if b[0] - a[1] > .25]
    for g in gaps + [len(x) / RATE]:
        if g - start > longest and last:
            out.append(x[int(start * RATE):int(last * RATE)])
            start = last
        last = g
    return out + [x[int(start * RATE):]]


def packed(x):
    """转成 16 kHz 的 WAV"""
    n = len(x) // 3 * 3
    f = np.fft.rfft(x[:n])
    y = np.fft.irfft(f[:n // 3 + 1], n // 3 * 2) * 2 / 3
    b = io.BytesIO()
    with wave.open(b, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(16000)
        w.writeframes((np.clip(y, -1, 1) * 32767).astype("<i2").tobytes())
    return b.getvalue()


def ask(x, reference, key, url):
    grading = dict(ReferenceText=reference, GradingSystem="HundredMark", Granularity="Word", Dimension="Comprehensive", EnableMiscue=str(bool(reference)))
    head = {"Content-Type": "audio/wav; codecs=audio/pcm; samplerate=16000", "Accept": "application/json",
            "Pronunciation-Assessment": base64.b64encode(json.dumps(grading, ensure_ascii=False).encode()).decode()}
    best = (json.loads(post(url, packed(x), head, key)).get("NBest") or [{}])[0]
    return [dict(word=w["Word"], score=round(w.get("AccuracyScore", 0)), error=w.get("ErrorType", "None"), start=w.get("Offset", 0) / 1e7,
                 end=(w.get("Offset", 0) + w.get("Duration", 0)) / 1e7) for w in best.get("Words", [])]


def spots(say, words):
    """听到的词和原文对不上的地方：[(从原文第几个词, 到第几个词, 对不上的是哪几个, 从录音第几秒, 到第几秒)]，前后各多带一个词"""
    a, b = sounds(say), sounds(" ".join(w["word"] for w in words))
    edge, n = [0], 0
    for w in say.split():
        n += len(re.findall("[가-힣]", w))
        edge.append(n)
    when = []                                                 # 听到的每个音节在第几秒
    for w in words:
        k = len(re.findall("[가-힣]", w["word"]))
        when += [(w["start"] + (w["end"] - w["start"]) * i / k, w["start"] + (w["end"] - w["start"]) * (i + 1) / k) for i in range(k)]
    same = [(i + d, j + d) for i, j, size in difflib.SequenceMatcher(None, a, b, False).get_matching_blocks() for d in range(size)]
    out = []
    for i, j, _ in differ(say, " ".join(w["word"] for w in words)):
        first = max((k for k, e in enumerate(edge) if e <= i), default=0)
        last = min((k for k, e in enumerate(edge) if e >= max(j, i + 1)), default=len(edge) - 1)
        bad = set(range(first, last))
        first, last = max(0, first - 1), min(len(edge) - 1, last + 1)
        if out and first <= out[-1][1]:
            out[-1][1:] = [max(last, out[-1][1]), out[-1][2] | bad]
        else:
            out.append([first, last, bad])
    return [(x, y, bad, max((when[j][1] for i, j in same if i < edge[x]), default=0), min((when[j][0] for i, j in same if i >= edge[y]), default=1e9)) for x, y, bad in out]


def pitch(x):
    """音高的中位数，单位是以 55 Hz 为零的半音"""
    size, n = int(.045 * RATE), 4096
    f = np.lib.stride_tricks.sliding_window_view(x, size)[::RATE // 50] * np.hanning(size)
    power = np.mean(f ** 2, 1)
    acf = np.fft.irfft(np.abs(np.fft.rfft(f, n)) ** 2)[:, :size]
    window = np.fft.irfft(np.abs(np.fft.rfft(np.hanning(size), n)) ** 2)[:size]
    acf = acf / (acf[:, :1] + 1e-12) / (window / window[0] + 1e-9)
    note = np.arange(0, 36, .25)
    q = acf[:, (RATE / (55 * 2 ** (note / 12))).astype(int)] + .0024 * note       # 稍微偏向高的，免得落到低八度
    good = (q.max(1) > .75) & (power > power.max() * .01)
    return float(np.median(note[q.argmax(1)[good]])) if good.sum() > 5 else None


class Ear:
    def __init__(self):
        self.heard = {}
        if os.path.exists(HEARD):
            with open(HEARD, encoding="utf-8") as f:
                self.heard = json.load(f)
        self.pick = set()
        if os.path.exists(PICK):
            with open(PICK, encoding="utf-8") as f:
                self.pick = set(f.read().split())
        self.spent = 0

    def listen(self, lines, take):
        """听第 take 遍。对不上的带着原文再听一次"""
        key, url = load("key1"), (f"https://{load('region')}.stt.speech.microsoft.com/speech/recognition/conversation/cognitiveservices/v1"
                                  "?language=ko-KR&format=detailed&profanity=raw")

        def one(line):
            x = tidy(read(path(line, take)), .35)             # 停顿再剪短一点，按秒收费
            seconds, words, at = len(x) / RATE, [], 0
            for p in chunks(x):
                words += [{**w, "start": w["start"] + at, "end": w["end"] + at} for w in ask(p, "", key, url)]
                at += len(p) / RATE
            r = dict(seconds=round(len(tidy(read(path(line, take)))) / RATE, 2), paid=seconds, text=" ".join(w["word"] for w in words), pitch=pitch(x))
            r["marks"] = []
            all_ = line["say"].split()
            for first, last, bad, start, end in spots(line["say"], words):
                part = x[int(max(0, start - .08) * RATE):int((end + .08) * RATE)]
                if not .3 * RATE < len(part) < 29 * RATE:
                    r["marks"].append([" ".join(all_[k] for k in sorted(bad)), 0, "None"])
                    continue
                got, k, left = ask(part, " ".join(all_[first:last]), key, url), first, 0
                r["paid"] += len(part) / RATE
                for n, w in enumerate(got):                   # 前后多带的词剪得不准，它们的分数不算
                    if w["error"] == "Insertion":
                        if (k > first or first == 0) and (last == len(all_) or any(q["error"] != "Insertion" for q in got[n:])):
                            r["marks"].append([w["word"], w["score"], w["error"]])
                        continue
                    if k in bad:
                        r["marks"].append([w["word"], w["score"], w["error"]])
                    left += len(re.findall("[가-힣]", w["word"]))
                    while k < last and left >= len(re.findall("[가-힣]", all_[k])):
                        left -= len(re.findall("[가-힣]", all_[k]))
                        k += 1
            return stem(line, take), r

        todo = [r for r in lines if stem(r, take) not in self.heard]
        with ThreadPoolExecutor(20) as pool:
            for n, (name, r) in enumerate(pool.map(one, todo), 1):
                self.spent += r.pop("paid") * PRICE
                self.heard[name] = r
                if n % 50 == 0 or n == len(todo):             # 听过的要花钱，随时存下来
                    with open(HEARD + ".new", "w", encoding="utf-8") as f:
                        json.dump(self.heard, f, ensure_ascii=False, indent=0)
                    os.replace(HEARD + ".new", HEARD)

    def usual(self, lines):
        """每个声音平时的音高，只按这一册算"""
        by = {}
        for name in dict.fromkeys(stem(r, 1) for r in lines):
            r = self.heard.get(name)
            if r and r["pitch"] is not None:
                by.setdefault(name.split("-")[0], []).append(r["pitch"])
        return {v: float(np.median(p)) for v, p in by.items()}

    def doubts(self, line, take, usual):
        """这一遍有哪些可疑的地方。[(扣几分, 说明)]"""
        r, out = self.heard[stem(line, take)], []
        if "marks" in r:
            for word, score, error in r["marks"]:
                if error == "Insertion":
                    out.append((50, f"多读 {word}"))
                elif error == "Omission":
                    out.append((200, f"漏读 {word}"))
                elif score < LOW:
                    out.append((100 - score, f"读错 {word} {score}"))
            gaps = []
        else:                                                 # 第一册是整行一起打分的
            gaps = differ(line["say"], r["text"])
        if gaps and "words" in r:
            at = 0
            for word, score, error in r["words"]:
                if error == "Insertion":
                    out.append((50, f"多读 {word}"))
                    continue
                start, at = at, at + len(re.findall("[가-힣]", word))
                if error == "Omission":
                    out.append((200, f"漏读 {word}"))
                elif score < WORST or score < LOW and any(i < at and j > start for i, j, _ in gaps):
                    out.append((100 - score, f"读错 {word} {score}"))
        elif gaps:
            out.append((50 * len(gaps), "对不上 " + "；".join(g[2] for g in gaps)))
        if r["pitch"] is not None and len(line["say"]) > 8 and r["pitch"] - usual[line["voice"]] > HIGH:
            out.append((20, f"音高比平时高 {r['pitch'] - usual[line['voice']]:.0f} 个半音"))
        return out

    def best(self, line, usual):
        """听过的几遍里扣分最少的一遍：(第几遍, 可疑的地方)。pick.txt 里指定了的，就用指定的"""
        takes = [t for t in range(1, TAKES + 1) if stem(line, t) in self.heard]
        takes = [t for t in takes if stem(line, t) in self.pick] or takes
        return min(((t, self.doubts(line, t, usual)) for t in takes), key=lambda k: sum(d[0] for d in k[1]))


if __name__ == "__main__":
    for a, b in (("했어", "헤써"), ("학생증", "학쎙증"), ("많이", "마니"), ("읽어요", "일거요"), ("없어요", "업써요"), ("같이", "가치"), ("몇 층", "멷층"), ("못해요", "모테요"), ("괜찮아요", "궨차나요"),
                 ("연락", "열락"), ("심리", "심니"), ("국립", "궁닙"), ("희다", "히다"), ("축하", "추카"), ("잃어버렸다고", "이러버렫따고"), ("넓고", "널꼬"), ("앉아", "안자"), ("할게요", "할께요")):
        assert sounds(a) == b, (a, sounds(a), b)
    if len(sys.argv) < 2 or sys.argv[1] not in "123":
        sys.exit(__doc__)
    lines = list({stem(r): r for r in audio_text.script(int(sys.argv[1]))}.values())
    ear, t = Ear(), time.time()
    if "-y" in sys.argv:
        for take in range(1, (int(sys.argv[3]) if len(sys.argv) > 3 else TAKES) + 1):
            if take > 1:
                usual = ear.usual(lines)
                lines_ = [r for r in lines if ear.best(r, usual)[1]]
                ear.spent += audio_speak.speak([(r, take) for r in lines_ if not os.path.exists(path(r, take))])
            else:
                lines_ = lines
            before = sum(stem(r, take) in ear.heard for r in lines_)
            ear.listen(lines_, take)
            print(f"第 {take} 遍：听了 {len(lines_) - before} 行，到现在花了 {ear.spent:.2f} 美元，用时 {time.time() - t:.0f} 秒", flush=True)
    lines = [r for r in lines if stem(r) in ear.heard]
    usual, left = ear.usual(lines), 0
    for r in lines:
        take, why = ear.best(r, usual)
        if why:
            left += 1
            print(f"{r['id']} {r['who']} {r['voice']} 第 {take} 遍｜{r['say']}｜听到 {ear.heard[stem(r, take)]['text']}｜" + "；".join(w for _, w in why))
    print(f"听过 {len(lines)} 行，还可疑的 {left} 行；录音共 {sum(ear.heard[stem(r, ear.best(r, usual)[0])]['seconds'] for r in lines) / 60:.1f} 分钟；平时的音高 "
          + "，".join(f"{v} {55 * 2 ** (p / 12):.0f} Hz" for v, p in usual.items()))
