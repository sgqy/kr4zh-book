# /// script
# requires-python = ">=3.10,<3.14"
# dependencies = ["kiwipiepy==0.26.0", "numpy"]
# ///
# SPDX-License-Identifier: MIT
"""推算每天学多少分钟，要多少天到哪一级。前言“要学多久”和附册“学习天数”里的数字都由这里算出。

用法：uv run tools/study_time.py [每天的分钟数 ...]    不写就算前言表里的那几档

读 ref/lex.db，要先按 tools/build_lexdb.py 开头的说明建好。全部算完不到一分钟。

第一步，数学习量：从三册的源文件里数每一课有多少词节、多少题、多少字的讲解，哪些词在哪一课出现过。
第二步，逐日模拟：每天先复习到期的词，剩下的时间往下学，直到这一级的课学完，词也记牢。
遗忘用 FSRS-6 的公式和默认参数：https://github.com/open-spaced-repetition/awesome-fsrs/wiki/The-Algorithm
背一个词、复习一次要几秒，取自它的源代码：
https://github.com/open-spaced-repetition/fsrs-optimizer/blob/main/src/fsrs_optimizer/fsrs_simulator.py
注释里写着“假设”的数是我们定的，没有实测。改了它们，就能按别的情况重算。
"""
import collections
import functools
import glob
import math
import multiprocessing
import os
import re
import sqlite3
import sys

import numpy as np

import check_text as text

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
LEXDB = os.path.join(ROOT, "ref", "lex.db")
MINUTES = (15, 30, 60, 90, 120, 180, 240)
# 每一级学到哪里。最后两个数是册和课，.5 是接在那一课后面的测试
LEVELS = {1: ("1 级", "A1", "第一册第 13 课", 1, 13.5), 2: ("2 级", "A2", "第一册学完", 1, 30), 3: ("3 级", "B1", "第二册第 7 单元", 2, 7.5),
          4: ("4 级", "B2", "第二册学完", 2, 14.5), 5: ("5 级", "C1", "第三册第 7 单元", 3, 7.5), 6: ("6 级", "C2", "第三册学完", 3, 14.5)}
MOCKS = {(1, 30), (2, 14.5), (3, 14.5)}  # 模拟考试


# ---------- 第一步：数学习量 ----------
HANGUL = re.compile("[가-힣]")
CHINESE = re.compile("[\u4e00-\u9fff]")
# 这些命令连参数一起跳过：旁注、出处、音标、只给讲解用的韩语和日语
SKIP = {"g", "gphrase", "gform", "ja", "krhan", "vspace", "hspace", "krcredit", "krurl", "sidenote", "label", "ipa", "ipaof", "mpcolor", "pitch",
        "color", "krcite", "ref", "note", "side", "krmore", "phantom", "kryomi"}
SECT = re.compile(r"\\sect(?:\[[^\]]*\])?\{(.*)")
BLOCK = re.compile(r"\\begin\{(krtext|krboard|krhanmun)\}(\[[^\]]*\])?(.*?)\\end\{\1\}", re.S)


def braces(s, i):
    """s[i] 是 {，返回配对的 } 后面的位置"""
    depth = 0
    while i < len(s):
        if s[i] == "\\":
            i += 2
            continue
        depth += {"{": 1, "}": -1}.get(s[i], 0)
        i += 1
        if depth == 0:
            break
    return i


def plain(s, skip=SKIP):
    """去掉标记，只留印出来的字。{谚文|汉字} 只留谚文"""
    out, i = [], 0
    while i < len(s):
        c = s[i]
        if c == "\\":
            m = re.compile(r"\\([a-zA-Z]+\*?|.)", re.S).match(s, i)
            if not m:
                break
            name, i = m[1], m.end()
            if name in ("\\", " ", ",", "par", "quad", "hfill", "blank") or name in skip:
                out.append(" ")
            if s[i:i + 1] == "[" and name != "\\":
                i = max(s.find("]", i), i) + 1
            while name in skip and s[i:i + 1] == "{":
                i = braces(s, i)
        elif c == "{":
            j = braces(s, i)
            ruby = re.fullmatch(r"([^{}|\\]*)\|[^{}|]*", s[i + 1:j - 1])
            out.append(ruby[1] if ruby else "")
            i = j if ruby else i + 1
        else:
            out.append("" if c in "}<>" else " " if c in "&~" else c)
            i += 1
    return "".join(out)


def count(s):
    """词节数：两个空格之间算一个"""
    return sum(1 for w in s.split() if HANGUL.search(w))


def command(s, name, n):
    """列出每个 \\name{..}{..} 的参数"""
    for m in re.finditer(r"\\" + name + r"(?![a-zA-Z])", s):
        i, args = m.end(), []
        if s[i:i + 1] == "[":
            i = s.find("]", i) + 1
        while len(args) < n and s[i:i + 1] == "{":
            j = braces(s, i)
            args.append(s[i + 1:j - 1])
            i = j
        yield args


def vocabulary(s, lexicon):
    """词库里的词各出现几次"""
    seen = collections.Counter()
    for sentence in re.split(r"(?<=[.?!])\s+|\n", s):
        if not HANGUL.search(sentence):
            continue
        morphemes = text.analyze(sentence)
        for m in re.finditer(r"\S+", sentence):
            part = [x for x in morphemes if x[1] in "VNM" and m.start() <= x[3] < m.end() and x[2] not in ("NNP", "SN", "IC")]
            if not part:
                continue
            whole = "".join(x[0] for x in part) + ("다" if part[-1][1] == "V" else "")
            for w in [whole] if whole in lexicon else [x[0] + ("다" if x[1] == "V" else "") for x in part]:
                forms = (w, re.sub("(하|되|받|시키|당하)다$", "", w), re.sub("([떻렇])게$", r"\1다", w), re.sub("(?<=..)님$", "", w), *text.parts_of(w))
                hit = next((f for f in forms if f in lexicon), None)
                if hit:
                    seen[hit] += 1
    return seen


def measure(path):
    """一课或一次测试的学习量"""
    vol, kind, no = re.search(r"vol(\d)[\\/]([lut])(\d+)", path).groups()
    at = float(no)
    if kind == "t":
        at = next(int(r["接在"]) for r in text.tsv("tests.tsv") if (r["册"], r["编号"]) == (vol, no)) + .5
    lexicon = {r["谚文"] for r in text.tsv("lexicon.tsv")}
    with open(path, encoding="utf-8") as f:
        s = re.sub(r"(?<!\\)%.*", "", f.read())
    d = collections.Counter()
    korean = []

    def take(part, key):
        part = plain(part)
        d[key] += count(part)
        korean.append(part)

    def cut(pattern):
        """取出一种环境，并从课文里删掉"""
        nonlocal s
        found = re.findall(pattern, s, re.S)
        s = re.sub(pattern, " ", s, flags=re.S)
        return found

    for part in cut(r"\\begin\{krscript\}(.*?)\\end\{krscript\}"):
        take(part, "听力原文")
    cut(r"\\begin\{(krorigin|mplibcode)\}.*?\\end\{\1\}")
    d["答案"] = len(CHINESE.findall(plain("".join(x[1] for x in cut(r"\\begin\{(kranswers|krtestkey)\}(.*?)\\end\{\1\}")))))
    d["写作"] = sum(t.startswith("写作") for t in SECT.findall(s))
    for m in BLOCK.finditer(s):
        title = SECT.findall(s[:m.start()])
        title = plain("{" + title[-1], set()).strip() if title else ""
        main = "save=a" in (m[2] or "") or "save=b" in (m[2] or "") or title.startswith(("精读", "课文"))
        take(m[3], "精读" if main else "例题短文" if re.match("例题|练习|听力|写作", title) else "泛读")
    s = BLOCK.sub(" ", s)
    for name in ("ex", "exok", "exno"):
        for args in command(s, name, 2):
            d["例句"] += 1
            korean.append(plain(args[0]))
    for name in ("question", "questionkeep"):
        for args in command(s, name, 1):
            d["题"] += 1
            take(args[0], "题目")
    for args in command(s, "choices", 4):
        take("\n".join(plain(a) for a in args), "题目")
    d["表"] = len(re.findall(r"\\begin\{krtab\}", s))
    d["讲解"] = len(CHINESE.findall(plain(re.sub(r"\\(ex|exok|exno)(?![a-zA-Z])", r"\\g", s), SKIP | {"ko", "kohead"})))
    return (int(vol), at), d, vocabulary("\n".join(korean), lexicon)


# ---------- 第二步：逐日模拟 ----------
# FSRS-6 的默认参数
W = (.212, 1.2931, 2.3065, 8.2956, 6.4133, .8334, 3.0194, .001, 1.8722, .1666, .796, 1.4835, .0614, .2629, 1.6483, .6014, 1.8729, .5425, .0912,
     .0658, .1542)
DECAY = W[20]
FACTOR = .9 ** (-1 / DECAY) - 1
# 复习时记得的，勉强、记得、很容易各占多少
RATING = np.array([.224, .631, .145])


def longer():
    """源代码里后来换上的一组秒数，每看一次记一次。加上当天再看的几次，合成和短的那组一样的两行"""
    learn, review, again = (19.58, 18.79, 13.78, 10.71), (19.38, 17.59, 12.38, 8.94), (16.44, 15.25, 12.32, 8.03)
    learning = ((.3687, .0628, .5108, .0577), (.0441, .4553, .4457, .0549), (.0518, .047, .8462, .055))
    relearning = ((.2157, .0643, .6595, .0605), (.05, .4638, .4475, .0387), (.1056, .1434, .7266, .0244))

    def more(seconds, chance, need, grade, passed=0, times=5):
        """当天还要再看几秒：连着记得 need 次，或者很容易，就不看了；最多再看 5 次"""
        if grade == 3 or passed == need or not times:
            return 0
        return sum(p * (seconds[g] + more(seconds, chance, need, g, passed + (g > 1) if g else 0, times - 1)) for g, p in enumerate(chance[grade]))
    return [learn[g] + more(learn, learning, 2, g, int(g == 2)) for g in range(4)], [review[0] + more(again, relearning, 1, 0), *review[1:]]


# 头一次背、以后每次复习各用几秒，按结果分四种：忘了、勉强、记得、很容易。当天再看的也算在里面。
# 书里背的只是单词，认得就行，所以用短的一组。用哪一组是假设，换成长的结果也会印出来，可以比一比
SECONDS = {"短": ((33.79, 24.3, 13.68, 6.5), (23.0, 11.68, 7.33, 5.6)), "长": longer()}
# 头一次背完，四种结果各占多少。全体用户平均是 .24 .094 .495 .171，这里按好不好猜分开，是假设。
# 第一个字母是词库的分组；汉字词后面的 k 表示每个字的读音前面都学过，n 表示还有没学过的。G 是要讲解的语法，能照搬日语的算 An
FIRST = {"Ak": (.05, .08, .45, .42), "An": (.15, .12, .50, .23), "Bk": (.12, .12, .50, .26), "Bn": (.20, .12, .50, .18),
         "Fk": (.18, .12, .50, .20), "Fn": (.25, .12, .48, .15), "Ck": (.25, .12, .48, .15), "Cn": (.30, .12, .46, .12),
         "D": (.38, .14, .42, .06), "E": (.06, .08, .46, .40), "G": (.25, .15, .50, .10)}
# 下面都是假设
TARGET = .85      # 记得的机会掉到这么多，就该复习
NEW = 100         # 一天最多学几个新词
REVIEW_MAX = .7   # 复习最多占掉一天的多少
START = 2         # 每天开头耽搁几分钟
LIMIT = 20 * 365  # 最多算二十年，到时候还没学完就不算了
RUNS = 5          # 每种情况算几遍，取平均。记得还是忘了，是按机会随机抽的
TIRED = ((120, 1), (60, .9), (60, .8), (math.inf, .65))  # 头 120 分钟效率不减，再往后打折
# 几种读者：用时的倍数，头一次就忘的多几成，听力占几成，用哪一组秒数
READERS = {"一般": (1, 0, .2, "短"), "快": (.75, -.05, .15, "短"), "慢": (1.35, .1, .25, "短"), "一般，秒数用长的": (1, 0, .2, "长")}


def recall(days, s):
    """隔了几天，还记得的机会。s 是稳定度：过 s 天，机会掉到九成"""
    return (1 + FACTOR * days / s) ** -DECAY


def interval(s):
    """过几天该复习"""
    return np.maximum(1, np.round(s / FACTOR * (TARGET ** (-1 / DECAY) - 1))).astype(int)


def strengthen(s, d, grade, r):
    """复习以后的稳定度。grade 是上面四种结果的序号，d 是难度，r 是复习时记得的机会"""
    up = s * (1 + math.exp(W[8]) * (11 - d) * s ** -W[9] * (np.exp((1 - r) * W[10]) - 1)
              * np.where(grade == 1, W[15], 1) * np.where(grade == 3, W[16], 1))
    down = np.minimum(W[11] * d ** -W[12] * ((s + 1) ** W[13] - 1) * np.exp((1 - r) * W[14]), s / math.exp(W[17] * W[18]))
    return np.maximum(np.where(grade > 0, up, down), .01)


def difficulty(grade):
    return W[4] - np.exp(W[5] * grade) + 1


def lesson_minutes(vol, at, d):
    """一课里除了背词以外的时间，单位分钟。读速、做题、看讲解的用时都是假设"""
    p = min(at / (30 if vol == 1 else 14), 1)

    def speed(*ends):  # 每分钟读几个词节，从册初慢慢升到册末
        a, b = ends[vol - 1]
        return a + (b - a) * p
    slow, aloud, skim = speed((12, 18), (18, 24), (24, 30)), speed((35, 45), (45, 55), (55, 65)), speed((20, 30), (35, 50), (50, 70))
    m = d["精读"] / slow + 2 * d["精读"] / aloud                        # 细读一遍，再重读两遍
    m += (d["泛读"] + d["听力原文"]) * (1 / skim + .03 * 8 / 60)          # 有 3% 的词要查，一次 8 秒
    m += (d["例题短文"] + d["题目"]) / (.8 * skim)
    m += d["讲解"] / 200 + d["答案"] / 300 + 2 * d["表"] + .6 * d["例句"]
    m += (2, 1.6, 1.8)[vol - 1] * d["题"] + (0, 45, 60)[vol - 1] * d["写作"]
    if vol == 1 and at <= 5:
        m += 60                                                     # 听录音，跟读，写字母
    if at % 1 or (vol, at) in MOCKS:
        m += 120 if (vol, at) in MOCKS else 60                      # 考完订正，回去看错得多的课
    return m


def load_words(units):
    """要背的词和语法：[(词, 第几个单元, FIRST 里的类)]。类是 None 的看一眼就过，不背"""
    index = {u[0]: i for i, u in enumerate(units)}
    db = sqlite3.connect(LEXDB)
    graded = {w for (w,) in db.execute("select distinct word from grade")}
    words, spelled, readings = [], set(), set()
    share = collections.defaultdict(lambda: [0, 0, 0])  # 每册：背的词、汉字词、其中每个字的读音都学过的
    for r in text.tsv("lexicon.tsv"):
        w, group, vol = r["谚文"], r["分组"], int(r["册"])
        bare = w.lstrip("-")
        # 汉字一栏和谚文逐字对应，例如 대추차、대추茶。对不齐的只有 메뉴판、menu板 这样的十来个，不管
        pairs = {(h, k) for h, k in zip(r["汉字"], bare) if text.CJK.match(h)} if len(r["汉字"]) == len(bare) else set()
        known = bool(pairs) and pairs <= readings
        readings |= pairs
        if w in spelled:  # 拼写一样的只背一次
            continue
        spelled.add(w)
        if group == "N":  # 前后重列的词，按词源归类
            group = {"汉": "A", "外": "E"}.get(r["词源"], "D")
        kind = None if group == "L" or w not in graded else group if group in "DE" else group + ("k" if known else "n")
        words.append((w, index[vol, int(r["课"])], kind))
        if kind:
            share[vol][0] += 1
            share[vol][1] += bool(pairs)
            share[vol][2] += known
    for r in text.tsv("grammar.tsv"):
        words.append(("#" + r["形式"], index[int(r["册"]), int(r["课"])], "An" if r["讲法"] == "平移" else "G"))
    return words, share


def simulate(units, words, job):
    """返回 {到哪一级: 第几天}、{课学到哪一级: 第几天}、全书各项用了几小时、每一级平均每天复习几分钟"""
    minutes, reader, rest, run = job
    slow, forget, listen, seconds = READERS[reader]
    first_time, every_time = map(np.array, SECONDS[seconds])
    rng = np.random.default_rng(run)
    unit = np.array([w[1] for w in words])
    item = np.array([w[2] is not None for w in words])
    grammar = np.array([w[0][0] == "#" for w in words])
    chance = np.array([FIRST[w[2]] if w[2] else (0, 0, 0, 1) for w in words])
    move = np.sign(forget) * np.minimum(chance[:, 3 if forget > 0 else 0], abs(forget))
    chance[:, 0] += move
    chance[:, 3] -= move
    first = np.minimum((rng.random(len(words))[:, None] > chance.cumsum(1)).sum(1), 3)
    learn = np.where(item, first_time[first], 3) * ~grammar * slow  # 头一次背的秒数；语法的已经算在讲解里
    weight = np.where(grammar, 3, 1) * slow                    # 复习一条语法，顶三个词
    s, d = np.array(W[:4])[first], np.clip(difficulty(first), 1, 10)
    last, due, learned = np.full(len(words), -1), np.full(len(words), 10 ** 9), np.zeros(len(words), bool)

    at = {w[0]: i for i, w in enumerate(words)}
    met = []                                                   # 每个单元里出现的词，各几次
    for _, _, seen in units:
        pairs = [(at[w], n) for w, n in seen.items() if w in at]
        met.append((np.array([i for i, _ in pairs], int), np.array([n for _, n in pairs], float)))
    lesson = [lesson_minutes(*u, d_) * 60 * slow for u, d_, _ in units]
    glance = [learn[unit == i].sum() for i in range(len(units))]
    order = [rng.permutation(np.where((unit == i) & item)[0]) for i in range(len(units))]
    ends = {k: [u[0] for u in units].index(v[-2:]) for k, v in LEVELS.items()}

    useful, left = 0, minutes
    for span, rate in TIRED:
        useful, left = useful + min(left, span) * rate, left - min(left, span)
    useful = max(useful - START, useful / 2)
    budget = useful * (1 - listen) * 60
    day = now = 0
    done = 0.0                                                 # 这个单元学了几成
    finished, reached = {}, {}
    spent, daily = collections.Counter(), collections.defaultdict(list)

    def review(i, grade, r, soft=False):
        s[i] = strengthen(s[i], d[i], grade, r)
        if not soft:
            d[i] = np.clip(W[7] * difficulty(3) + (1 - W[7]) * (d[i] - W[6] * (grade - 2) * (10 - d[i]) / 9), 1, 10)
        last[i], due[i] = day, day + interval(s[i])

    def meet(i):
        """课文里又碰到：记得的算一次“勉强”的复习，忘了的查一下，8 秒。返回查词用的秒数"""
        r = recall(day - last[i], s[i])
        ok = rng.random(len(i)) < r
        review(i, np.where(ok, 1, 0), r, soft=True)
        return (~ok).sum() * 8 * slow

    while 6 not in reached and day < LIMIT:
        day += 1
        left = budget
        if day % 7 in (0, 3)[:rest]:
            continue
        spent["听力"] += useful * listen * 60
        # 先复习到期的词，越过期越先
        i = np.where(learned & (due <= day))[0]
        if len(i):
            i = i[np.argsort((day - last[i]) / s[i])[::-1]]
            r = recall(day - last[i], s[i])
            ok = rng.random(len(i)) < r
            grade = np.where(ok, 1 + np.minimum((rng.random(len(i))[:, None] > RATING.cumsum()).sum(1), 2), 0)
            cost = np.cumsum(every_time[grade] * weight[i])
            fit = cost <= budget * REVIEW_MAX
            review(i[fit], grade[fit], r[fit])
            left -= cost[fit][-1] if fit.any() else 0
        spent["复习"] += budget - left
        if now < len(units):
            daily[next(k for k, e in ends.items() if now <= e)].append((budget - left) / 60)
        # 剩下的时间学新的
        new = 0
        while left > 1 and now < len(units) and new < NEW:
            mine = order[now]
            total = lesson[now] + glance[now]
            step = min(1 - done, left / total)
            if len(mine):
                step = min(step, (NEW - new) / len(mine))
            end = len(mine) if done + step >= 1 - 1e-9 else int((done + step) * len(mine) + 1e-9)
            x = mine[int(done * len(mine) + 1e-9):end]
            learned[x], last[x], due[x] = True, day, day + interval(s[x])
            new += len(x)
            left -= step * total
            spent["课文、讲解和题"] += step * lesson[now]
            spent["头一次背词"] += step * glance[now]
            i, n = met[now]
            old = learned[i] & (last[i] < day)
            i, n = i[old], n[old]
            i = i[rng.random(len(i)) < 1 - np.exp(-n * step)]
            lookup = meet(i)
            left -= lookup
            spent["复习"] += lookup
            i = np.where(grammar & learned & (last < day))[0]  # 以前的语法，一课的课文里能碰到六成，忘了也不去查
            meet(i[rng.random(len(i)) < .6 * step])
            done += step
            if done >= 1 - 1e-9:
                finished |= {k: day for k, e in ends.items() if e == now}
                now, done = now + 1, 0.0
        # 到级：课学完了，学过的词平均有 88% 以上的机会记得，八成以上隔两周还有九成机会记得
        for k in set(finished) - set(reached):
            i = learned & item & ~grammar & (unit <= ends[k])
            if recall(day - last[i], s[i]).mean() >= .88 and (s[i] >= 14).mean() >= .8:
                reached[k] = day
    return ({k: reached.get(k, math.inf) for k in LEVELS}, {k: finished.get(k, math.inf) for k in LEVELS},
            {k: v / 3600 for k, v in spent.items()}, {k: sum(v) / len(v) for k, v in sorted(daily.items())})


def average(runs):
    """几遍的平均。有一遍没学完，就算没学完"""
    return {k: sum(r.get(k, math.inf) for r in runs) / len(runs) for k in runs[0]}


def tidy(n):
    """取整：200 以下到 5，1,000 以下到 10，再往上到 100"""
    if not n < math.inf:  # 学不完，或者两个学不完的相减
        return "—"
    unit = 5 if n < 200 else 10 if n < 1000 else 100
    return f"{math.floor(n / unit + .5) * unit:,}"


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    if not os.path.exists(LEXDB):
        sys.exit("没有 ref/lex.db，先运行 tools/build_lexdb.py")
    minutes = [int(x) for x in sys.argv[1:]] or MINUTES
    files = sorted(glob.glob(os.path.join(ROOT, "vol*", "[lut][0-9]*.tex")), key=os.path.getsize, reverse=True)
    jobs = [(m, r, 0) for r in READERS for m in minutes] + [(m, "一般", rest) for rest in (1, 2) for m in minutes]
    with multiprocessing.get_context("spawn").Pool(min(8, os.cpu_count() or 1)) as pool:
        units = sorted(pool.map(measure, files, chunksize=1), key=lambda u: u[0])
        words, share = load_words(units)
        runs = pool.map(functools.partial(simulate, units, words), [(*job, n) for job in jobs for n in range(RUNS)], chunksize=1)
    out = {job: [average(x) for x in zip(*runs[i * RUNS:(i + 1) * RUNS])] for i, job in enumerate(jobs)}

    at = [u[0] for u in units]
    for title, pick in (("词", lambda w: w[2] and w[0][0] != "#"), ("语法", lambda w: w[0][0] == "#")):
        print(f"各级累计要学的{title}：", *(sum(bool(pick(w)) and at[w[1]] <= v[-2:] for w in words) for v in LEVELS.values()))
    for vol, (n, hanja, known) in share.items():
        print(f"  第 {vol} 册 {n} 个，汉字词 {hanja / n:.0%}，其中每个字的读音都学过的 {known / hanja:.0%}")
    print("\n前言的表，每天", "、".join(map(str, minutes)), "分钟")
    for k, (name, cefr, where, *_) in LEVELS.items():
        print(" & ".join([name, cefr, where] + [tidy(out[m, "一般", 0][0][k]) for m in minutes]) + r"\\")
    for name, vol, start, end in (("第一册，一课", 1, 0, 2), ("第二册，一个单元", 2, 2, 4), ("第三册，一个单元", 3, 4, 6)):
        n = sum(a[0] == vol and a[1] % 1 == 0 for a in at)
        each = [(f[end] - f.get(start, 0)) / n for f in (out[m, "一般", 0][1] for m in minutes)]
        print(name, *(f"{x:.1f}" if x < 10 else f"{x:.0f}" if x < 100 else tidy(x) for x in each), sep=" & ")
    print("三册合计，小时", *(tidy(out[m, "一般", 0][0][6] * m / 60) for m in minutes), sep=" & ")
    print("\n没有取整的天数，1～6 级")
    for job in jobs:
        m, reader, rest = job
        days = out[job][0]
        base = out[m, "一般", 0][0]
        known = [k for k in LEVELS if days[k] < math.inf]
        print(f"  {m:>3} 分，{reader}，每周歇 {rest} 天：", *(f"{days[k]:>5.0f}" for k in known), "  是表里的", *(f"{days[k] / base[k]:.2f}" for k in known))
    print("\n时间用在哪里，小时；每天复习几分钟，1～6 级")
    for m in minutes:
        _, _, spent, daily = out[m, "一般", 0]
        print(f"  {m:>3} 分：", "，".join(f"{k} {v:.0f}" for k, v in spent.items()), "；", *(f"{v:.0f}" for v in daily.values()))


if __name__ == "__main__":
    main()
