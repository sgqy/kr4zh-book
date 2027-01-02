#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10,<3.14"
# dependencies = ["kiwipiepy==0.26.0", "numpy"]
# ///
# SPDX-License-Identifier: MIT
"""把三册的录音和播放器打成一个压缩包，放进 build/release/。三册都用 audio_pack.py 拼好以后再运行：

    uv run tools/audio_release.py

包里有 vol1、vol2、vol3 三个文件夹的录音、播放器 index.html、录音许可 LICENSE.txt 和播放器代码的许可。
协议是 CC BY-SA 的文字，读出来也要按同一协议公开，和录音许可合不到一起，这几篇的录音不放进去，播放器里写明原因。

先核对录音，有一处不对就停下：文字要和书里现在的一样；每个文件都能解码，长度、响度和标签都对；
每一段都从记下的那一秒开始。拿不准的词写在 data/unsure.tsv，播放器会在那一段下面写出标准读音。
LICENSE-AUDIO.md 最后那张“录音里别人的文字”的单子也由这个脚本写。

打好以后，校验和写进 data/audio.sha256。发布新版的时候，release.yml 用它认上一版发布页上的录音包。
录音有变动，就把 VERSION 加一，改 DATE，再运行。LICENSE-AUDIO.md 和 data/audio.sha256 会跟着变，要一起提交。
"""
import calendar
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import time
from concurrent.futures import ThreadPoolExecutor

import numpy as np

import audio_text
from audio_pack import BOOK, LICENSE, LOUD
from audio_speak import RATE

VERSION, DATE = 2, "2027-01-02"
ROOT, AUDIO, OUT = audio_text.ROOT, os.path.join(audio_text.ROOT, "build", "audio"), os.path.join(audio_text.ROOT, "build", "release")
LIST = "## 录音里别人的文字\n"
NOT_HERE = ("这一篇没有录音。原文来自韩语维基百科，协议是 CC BY-SA 4.0，读出来的录音也要按同一协议公开，"
            "和我们的录音许可合不到一起。原文在书里。")


def read(*path):
    with open(os.path.join(ROOT, *path), encoding="utf-8") as f:
        return f.read()


def key(name):
    """vol3-04-2.opus 在稿子里的编号开头：3-4-2"""
    vol, unit, piece = re.fullmatch(r"vol(\d)-(\w+)-(\w+)\.opus", name).groups()
    return f"{vol}-{unit.lstrip('0')}-{piece}"


def check(m, text, credit):
    """一个文件哪里不对。m 是 index.json 里的一项，text 是书里现在的文字"""
    path, bad = os.path.join(AUDIO, m["file"].split("-")[0], m["file"]), []
    if "marks" not in m and [r["text"] for r in m["lines"]] != text:
        bad.append("文字和书里的不一样，要重新配音")
    if m.get("credit") != credit:
        bad.append("出处和书里的不一样，要重新运行 audio_pack.py")
    probe = subprocess.run(["ffprobe", "-v", "error", "-show_streams", "-of", "json", path], capture_output=True)
    tags = json.loads(probe.stdout or "{}").get("streams", [{}])[0].get("tags", {})
    if tags.get("title") != m["title"] or tags.get("license") != LICENSE or not tags.get("comment", "").startswith("合成语音"):
        bad.append("标签不对")
    run = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", path, "-af", "ebur128=peak=true", "-f", "s16le", "-ar", str(RATE), "-ac", "1", "-"], capture_output=True)
    x = np.frombuffer(run.stdout, "<i2") / 32768
    if run.returncode or abs(len(x) / RATE - m["seconds"]) > .05:
        return bad + ["解不了码，或者长度不对"]
    report = run.stderr.decode(errors="replace").rpartition("Summary")[2]
    loud, peak = (float(re.search(p, report)[1]) for p in (r"I:\s+(-?[\d.]+) LUFS", r"Peak:\s+(-?[\d.]+) dBFS"))
    if abs(loud - LOUD) > 2 or peak > -.5:             # 只有一两秒的题量不准，差一点不要紧
        bad.append(f"响度 {loud} LUFS，峰值 {peak} dBFS")
    n = RATE // 100
    level = 10 * np.log10(np.mean(x[:len(x) // n * n].reshape(-1, n) ** 2, 1) + 1e-12)
    for r in m["lines"]:
        k = int(r["at"] * 100)
        if level[max(0, k - 20):max(1, k - 3)].max() > -50 or level[k:k + 30].max() < -40:
            bad.append(f"{r['id']} 不是从第 {r['at']} 秒开始的")
    return bad


def others(made):
    """用了别人文字的篇，一篇一行。同一个作品分成几个文件的，写成一行"""
    rows = []
    for m in made:
        c, name = m.get("credit"), f"`{m['file'][:-5]}`"
        if not c or c["sharealike"]:
            continue
        if rows and rows[-1][1] == c:
            rows[-1][0].append(name)
        else:
            rows.append(([name], c))
    out = ""
    for n, c in rows:
        files = " 和 ".join(n) if len(n) < 3 else f"{n[0]} 到 {n[-1]}"
        terms = f"[{c['license']}]({c['link']})" if c["link"] else c["license"]
        out += f"- {files}：《{c['name']}》{c['how']}，{c['text']}。{terms}。" + (f"[网站的版权政策]({c['policy']})。" if "policy" in c else "") + f"<{c['url']}>\n"
    return out


def plain(text):
    """Markdown 改成纯文本，双击就能看"""
    text = re.sub(r"\[([^\]]+)\]\((https?:[^)]+)\)", r"\1（\2）", text)
    return re.sub(r"^#+ ", "", re.sub(r"<(https?:[^>]+)>", r"\1", text), flags=re.M).replace("`", "")


def main():
    books = {v: json.loads(read("build", "audio", f"vol{v}", "index.json")) for v in BOOK}
    text, topics, credits = {}, {(r["册"], r["课"]): r["标题"] for r in audio_text.table("units.tsv")}, {}
    for v in BOOK:
        for r in audio_text.script(v):
            text.setdefault(f"{v}-{r['unit']}-{r['piece']}", []).append(r["text"])
        credits.update({f"{v}-{u}-{p}": c for (u, p), c in audio_text.credits(v).items()})
    made = [m for v in BOOK for m in books[v]]
    if {key(m["file"]) for m in made if "marks" not in m} != set(text):
        sys.exit("书里的篇数和录音的篇数不一样，先补上录音")
    with ThreadPoolExecutor(12) as pool:
        bad = [(m["file"], b) for m, b in zip(made, pool.map(lambda m: check(m, text.get(key(m["file"])), credits.get(key(m["file"]))), made)) if b]
    if bad:
        sys.exit("\n".join(f"{name}：{'；'.join(b)}" for name, b in bad))

    unsure, lines = {}, {r["id"]: r["text"] for m in made for r in m["lines"]}
    for r in audio_text.table("unsure.tsv"):
        if r["词"] not in lines.get(r["行"], ""):
            sys.exit(f"data/unsure.tsv：{r['行']} 里没有 {r['词']}")
        unsure.setdefault(r["行"], []).append(f"{r['词']} [{r['标准音']}]" if r["词"] != r["标准音"] else f"{r['词']}，照字面读")

    pieces, keep = [], []
    for m in made:
        vol, unit = int(m["file"][3]), m["file"].split("-")[1]
        p = dict(id=m["file"][:-5], vol=vol, unit=m["head"], name=m["name"], seconds=m["seconds"])
        if unit[0] != "t":
            p["topic"] = topics[str(vol), str(int(unit))]
        if "credit" in m:
            p["credit"] = m["credit"]
        if m.get("credit", {}).get("sharealike"):
            p.update(missing=NOT_HERE, lines=[])
        else:
            keep.append(m)
            p["lines"] = [dict(at=r["at"], who=r["who"], text=r["text"], **({"note": "、".join(unsure[r["id"]])} if r["id"] in unsure else {})) for r in m["lines"]]
            if "marks" in m:
                p["marks"] = m["marks"]
        pieces.append(p)
    year, month, _ = map(int, DATE.split("-"))
    data = json.dumps(dict(version=VERSION, date=f"{year} 年 {month} 月", pieces=pieces), ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")
    page, n = re.subn(r'(<script type="application/json" id="data">).*?(</script>)', lambda m: m[1] + data + m[2], read("tools", "player.html"), flags=re.S)
    page, k = re.subn(r"<!-- 《韩语DLC》录音的播放器.*?-->", "<!-- 《韩语DLC》录音的播放器，https://github.com/sgqy/kr4zh-book 。代码按 MIT 许可公开，全文见 LICENSE-MIT.txt；课文另有协议，见 LICENSE.txt -->", page)
    if (n, k) != (1, 1):
        sys.exit("tools/player.html 里找不到填数据的地方")

    terms = read("LICENSE-AUDIO.md").partition(LIST)[0] + LIST + "\n没有列出的都是我们写的。文件名先写第几册，再写第几课或第几单元，最后写第几篇。\n\n" + others(made)
    with open(os.path.join(ROOT, "LICENSE-AUDIO.md"), "w", encoding="utf-8", newline="\n") as f:
        f.write(terms)

    folder = os.path.join(OUT, f"kr4zh-audio-{VERSION}")
    shutil.rmtree(folder, ignore_errors=True)
    for m in keep:
        vol = m["file"].split("-")[0]
        os.makedirs(os.path.join(folder, vol), exist_ok=True)
        shutil.copyfile(os.path.join(AUDIO, vol, m["file"]), os.path.join(folder, vol, m["file"]))
    for name, content, code in (("index.html", page, "utf-8"), ("LICENSE.txt", plain(terms), "utf-8-sig"), ("LICENSE-MIT.txt", read("LICENSE-MIT"), "utf-8")):
        with open(os.path.join(folder, name), "w", encoding=code, newline="\n") as f:
            f.write(content)

    def same(entry):                                          # 不带本机的用户名；时间写死，同样的录音每次打出来都一样
        entry.uid = entry.gid = 0
        entry.uname = entry.gname = ""
        entry.mode, entry.mtime = 0o755 if entry.isdir() else 0o644, calendar.timegm(time.strptime(DATE, "%Y-%m-%d"))
        return entry

    archive = os.path.join(OUT, "kr4zh-audio.tar.zst")
    with subprocess.Popen(["zstd", "-12", "-T0", "-q", "-f", "-o", archive], stdin=subprocess.PIPE) as zstd:
        with tarfile.open(fileobj=zstd.stdin, mode="w|") as tar:
            tar.add(folder, os.path.basename(folder), filter=same)
    if zstd.returncode or subprocess.run(["zstd", "-q", "-t", archive]).returncode:
        sys.exit(f"没压好：{archive}")
    with open(archive, "rb") as f:
        digest = hashlib.sha256(f.read()).hexdigest()
    with open(os.path.join(ROOT, "data", "audio.sha256"), "w", encoding="utf-8", newline="\n") as f:
        f.write(f"{digest}  {os.path.basename(archive)}\n")
    alone = [m for m in keep if "marks" not in m]
    print(f"{os.path.basename(archive)}：{len(keep)} 个录音，{os.path.getsize(archive) / 2**20:.1f} MB。课文和精读 {sum('-q' not in m['file'] for m in alone)} 段，听力 {sum('-q' in m['file'] for m in alone)} 段，"
          f"共 {sum(m['seconds'] for m in alone) / 60:.0f} 分钟；整场听力 {len(keep) - len(alone)} 场。没有放进去的：{'、'.join(p['id'] for p in pieces if 'missing' in p)}")


if __name__ == "__main__":
    main()
