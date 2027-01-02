#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10,<3.14"
# dependencies = ["kiwipiepy==0.26.0", "numpy"]
# ///
# SPDX-License-Identifier: MIT
"""用 Azure 语音把稿子读出来，一行一个 WAV，存在 build/audio/raw/。

用法：uv run tools/audio_speak.py 1        看第一册还有多少没合成，要花多少钱
      uv run tools/audio_speak.py 1 -y     合成，要付费

密钥先用 tools/azure_key.py 存好，语音资源要建在 eastus，别的区域没有 MAI-Voice-2.1。
文件名由声音和读法算出，改了哪一行就只重新合成哪一行。每次合成的结果都不一样，同一行可以读几遍，末尾的数字是第几遍。
不加语气标记，也不调语速：HD 不支持，MAI-Voice-2.1 调不准。
"""
import hashlib
import http.client
import os
import sys
import time
import urllib.error
import urllib.request
import wave
from concurrent.futures import ThreadPoolExecutor
from xml.sax.saxutils import escape

import numpy as np

import audio_text
from azure_key import load

RAW = os.path.join(audio_text.ROOT, "build", "audio", "raw")
RATE = 24000             # 这些声音 12 kHz 以上没有内容，采样率再高也没用
PRICE = 22e-6            # 美元一个字符，两种声音一样
LONGEST_PAUSE = .7       # 秒。MAI-Voice-2.1 有时在句子之间停好几秒
HD = ("ko-KR-{}:DragonHDLatestNeural", " parameters='enhancePronunciation=true'")
MAI = ("ko-KR-{}:MAI-Voice-2.1", "")
VOICES = {"SunHi": HD, "Hyunsu": HD, "Haena": MAI, "Harper": MAI, "Junho": MAI, "Grant": MAI}


def stem(line, take=1):
    return f"{line['voice']}-{hashlib.sha1(line['spell'].encode()).hexdigest()[:12]}-{take}"


def path(line, take=1):
    return os.path.join(RAW, stem(line, take) + ".wav")


def post(url, body, headers, key):
    """发一次请求。太忙就等一会儿再发"""
    for wait in (1, 2, 4, 8, 16, None):
        q = urllib.request.Request(url, data=body, headers={**headers, "User-Agent": "tts-script"})
        q.add_unredirected_header("Ocp-Apim-Subscription-Key", key)
        try:
            with urllib.request.urlopen(q, timeout=90) as a:
                return a.read()
        except urllib.error.HTTPError as e:
            if e.code not in (429, 500, 502, 503) or wait is None:
                raise SystemExit(f"Azure 返回错误 {e.code}：{e.read()[:300].decode(errors='replace')}")
        except (urllib.error.URLError, http.client.HTTPException, ConnectionError, TimeoutError) as e:  # 连不上，或者传到一半断了
            if wait is None:
                raise SystemExit(f"连不上 Azure：{e}")
        time.sleep(wait)


def speak(jobs):
    """jobs 是 (行, 第几遍)。返回花了多少美元"""
    key, url = load("key1"), f"https://{load('region')}.tts.speech.microsoft.com/cognitiveservices/v1"
    os.makedirs(RAW, exist_ok=True)

    def one(job):
        line, take = job
        name, extra = VOICES[line["voice"]]
        ssml = ("<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='ko-KR'>"
                f"<voice name='{name.format(line['voice'])}'{extra}>{escape(line['spell'])}</voice></speak>")
        data = post(url, ssml.encode(), {"Content-Type": "application/ssml+xml", "X-Microsoft-OutputFormat": "riff-24khz-16bit-mono-pcm"}, key)
        if data[:4] != b"RIFF" or len(data) < 5000:
            raise SystemExit(f"{line['id']} 没有收到声音")
        with open(path(line, take), "wb") as f:
            f.write(data)

    with ThreadPoolExecutor(12) as pool:
        list(pool.map(one, jobs))
    return sum(len(line["spell"]) for line, _ in jobs) * PRICE


# ---------- 修剪 ----------
def read(name):
    with wave.open(name) as w:
        assert w.getframerate() == RATE and w.getnchannels() == 1, name
        return np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(np.float64) / 32768


def voiced(x):
    """有声音的段，[[开始, 结束], …]，单位是秒。隔得不到 0.12 秒的连成一段"""
    n = RATE // 200
    level = 10 * np.log10(np.mean(x[:len(x) // n * n].reshape(-1, n) ** 2, 1) + 1e-12)
    out = []
    for i in np.flatnonzero(level > level.max() - 42):
        if out and i * .005 - out[-1][1] <= .12:
            out[-1][1] = (i + 1) * .005
        else:
            out.append([i * .005, (i + 1) * .005])
    return [s for s in out if s[1] - s[0] > .03] or out


def tidy(x, longest=LONGEST_PAUSE):
    """去掉头尾的静音，过长的停顿剪短"""
    s = voiced(x)
    parts, at = [], max(0, int((s[0][0] - .05) * RATE))
    for (_, end), (start, _) in zip(s, s[1:]):
        if start - end > longest:
            half = int(longest / 2 * RATE)
            parts.append(x[at:int(end * RATE) + half])
            at = int(start * RATE) - half
    y = np.concatenate([*parts, x[at:int((s[-1][1] + .12) * RATE)]])
    f = RATE // 100
    y[:f] *= np.linspace(0, 1, f)
    y[-f:] *= np.linspace(1, 0, f)
    return y


if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in "123":
        sys.exit(__doc__)
    lines = {stem(r): r for r in audio_text.script(int(sys.argv[1]))}
    todo = [(r, 1) for r in lines.values() if not os.path.exists(path(r))]
    size = sum(len(r["spell"]) for r, _ in todo)
    print(f"第 {sys.argv[1]} 册要合成 {len(todo)} 行，{size:,} 字符，约 {size * PRICE:.2f} 美元")
    if todo and "-y" in sys.argv:
        t = time.time()
        speak(todo)
        print(f"合成完了，用时 {time.time() - t:.0f} 秒")
