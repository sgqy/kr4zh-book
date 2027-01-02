#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10,<3.14"
# dependencies = ["kiwipiepy==0.26.0", "numpy"]
# ///
# SPDX-License-Identifier: MIT
"""从源文件取出要配音的课文和听力，排成一句一行的稿子。

用法：uv run tools/audio_text.py 1          列出第一册的稿子：编号、说话人、声音、送去合成的文字
      uv run tools/audio_text.py 1 -n       只列和印出来的字不同的行，合成之前看一遍

一个人说一次话算一行，没有说话人的段落算旁白，一段一行，太长的段落按句子分成几行。诗一节一行。
精读里有小标题的，一个小标题算一篇。谁用哪个声音，写在 data/voices.tsv，填得越细的行越优先。

读法和印出来的字有这些不同：数字和外文字母改写成谚文；引号去掉；感叹号读成句号，语气才平稳；括号里只有外文或汉字的不读。
按规则读不对的，写在 data/spoken.tsv，可以限定在哪一课哪一篇。汉字只认整个词，表里没有就报错。
数字后面跟着没见过的单位，或者还剩下谚文以外的字，也报错停下。

有些词，合成的声音按口语习惯读，和标准音不一样，例如把 부엌에 读成 [부어게]。这些词写在 data/respell.tsv，
送去合成的时候按标准音拼写。声音那一格空着就是对谁都改，要写几个声音就用空格隔开。
"""
import csv
import glob
import os
import re
import sys

import study_time as tex

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
HEAD = re.compile(r"\\(sect|subsect)(?:\[[^\]]*\])?(?=\{)")
TEXTS = ("课文", "精读")
NARRATOR = "旁白"
SKIP = (tex.SKIP | {"krpron"}) - {"ja", "krhan"}
TALK = re.compile(r"(진행자|기자|오|정)\) ")        # 访谈里标在前面的说话人
LONGEST = 140            # 字。段落比这长，就按句子分成几行
HANJA = "[\u4e00-\u9fff]"

# ---------- 数字怎么读 ----------
DIGIT = "영일이삼사오육칠팔구"
MONTH = {6: "유", 10: "시"}
ONES, TENS = ["", "한", "두", "세", "네", "다섯", "여섯", "일곱", "여덟", "아홉"], ["", "열", "스물", "서른", "마흔", "쉰", "예순", "일흔", "여든", "아흔"]
# 这些单位前面用汉字数词，连着写。“번”只管编号，不管次数
SINO = ("학년도", "학년", "년", "개월", "개소", "개 연도", "월", "일", "주", "분기", "분", "초", "세기", "세", "대", "호선", "호", "층", "번", "만", "억", "천", "백", "여 ",
        "퍼센트", "센티미터", "킬로미터", "킬로그램", "포인트", "인칭", "단계", "등", "면", "조", "차", "원", "배", "이고", "이라", "입니다", "라는")
# 这些单位前面，小的数用固有数词，隔开写；从这个数起用汉字数词
NATIVE = {"시간": 24, "시": 13, "명": 100, "개": 100, "장": 100, "잔": 100, "건": 10}
NUMBER = re.compile(r"(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d+))?( ?)(" + "|".join(sorted([*SINO, *NATIVE], key=len, reverse=True)) + ")")
LETTER = dict(zip("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "에이 비 시 디 이 에프 지 에이치 아이 제이 케이 엘 엠 엔 오 피 큐 아르 에스 티 유 브이 더블유 엑스 와이 제트".split()))


def sino(n):
    """汉字数词，到九千九百九十九万九千九百九十九"""
    if n > 9999:
        return ("" if n < 20000 else sino(n // 10000)) + "만" + (" " + sino(n % 10000) if n % 10000 else "")
    out = ""
    for power, unit in ((1000, "천"), (100, "백"), (10, "십"), (1, "")):
        d = n // power % 10
        if d:
            out += ("" if d == 1 and unit else DIGIT[d]) + unit
    return out or DIGIT[0]


def number(m):
    n, unit = int(m[1].replace(",", "")), m[4]
    if m[2]:
        return f"{sino(n)} 점 {''.join(DIGIT[int(c)] for c in m[2])}" + " " * (unit[0] not in "이입라") + unit
    if n < NATIVE.get(unit, 0):
        return ("스무" if n == 20 else TENS[n // 10] + ONES[n % 10]) + " " + unit
    if unit == "월":
        return MONTH.get(n, sino(n)) + unit
    return sino(n) + (" " if unit in ("주", "개 연도") else m[3] * (unit in NATIVE)) + unit


def clock(m):
    """时刻表上的 08:50、14:00"""
    h, minute = int(m[1]), int(m[2])
    return (number(NUMBER.match(f"{h}시")) if h < 13 else sino(h) + " 시") + (f" {sino(minute)} 분" if minute else "") + ","


def say(text, at=""):
    """印出来的字怎么读。at 是这一行的编号"""
    s = text
    for r in SPOKEN:
        if not re.fullmatch(HANJA + "+", r["印的"]) and at.startswith(r["哪里"]):
            s = s.replace(r["印的"], r["读成"])
    s = re.sub(HANJA + r"+〔([^〕]*)〕", r"\1", re.sub(r"[①-⑳] (?=" + HANJA + ")", "", s))
    s = re.sub(HANJA + "+", lambda m: next((r["读成"] for r in SPOKEN if r["印的"] == m[0] and at.startswith(r["哪里"])), m[0]), s)
    s = re.sub(r"ㅣ", "이", s)
    s = re.sub(r"\[([^=\]]+)=[^\]]+\]", r"\1", s)
    s = re.sub(r"([다냐])\n", r"\1. ", s)                              # 诗的行末
    s = re.sub(r"(?<![,.?!])\n", ", ", s)
    s = re.sub(r" ?\(([^()]*)\)( ?)", lambda m: ", " + m[1] + ", " * bool(m[2]) if re.search("[가-힣％]", m[1]) else m[2], s)
    s = re.sub(r"\[([^\]]+)\] |〈([^〉]+)〉 ", lambda m: f"{m[1] or m[2]}, ", s)
    s = re.sub(r"[《》〈〉]", "", s)
    s = re.sub(r"([①-⑳]) ?", lambda m: f"제{sino(ord(m[1]) - 0x245f)}항, ", s)
    s = re.sub(r"(\d{1,2}):(\d\d)", clock, s)
    s = re.sub(r"\d+(?:-\d+)+", lambda m: "에 ".join("".join(DIGIT[int(c)] if c != "0" else "공" for c in p) for p in m[0].split("-")), s)
    s = re.sub(r"^(\d)\. ", lambda m: f"{sino(int(m[1]))} 번, ", s)
    s = re.sub("％(?=포인트)", "퍼센트", s).replace("％", "퍼센트").replace("km", "킬로미터").replace("cm", "센티미터")
    s = NUMBER.sub(number, s)
    s = re.sub(r"[A-Z]+-?", lambda m: "".join(LETTER[c] for c in m[0].strip("-")) + " " * m[0].endswith("-"), s)
    s = re.sub(r" ?[—―▲] ?|[:·] ?", ", ", s).replace("/", " ")
    s = re.sub(r"[.!]([”’])(?=[가-힣])", r"\1", s)                      # “맑겠습니다.”라는：话没说完
    s = re.sub(r"[.!]([”’]) (?=하[고며면는]|했|라[고는며])", r"\1, ", s)  # “맑겠습니다.” 하면：引文后面话没说完
    s = re.sub(r"[“”‘’]", "", s)
    s = re.sub(r"^…+ ?|(?<=[.?!]) ?…+", "", s)                        # 开头和句子之间的省略号是停顿
    s = re.sub(r"…+(?=[.?!]|$)", "", s)
    s = re.sub(r"…+", ",", s).replace("!", ".")
    s = re.sub(r"\s+", " ", s)
    s = re.sub(r" ?,(?: ?,)+", ",", re.sub(r"([.?]),|, ?(?=[.?])", r"\1", re.sub(r" ,", ",", s))).strip(" ,")
    return s if s[-1] in ".?" else s + "."


# ---------- 取稿 ----------
def table(name):
    with open(os.path.join(ROOT, "data", name), encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f, delimiter="\t"))


SPOKEN = table("spoken.tsv")


def respell(text, who, rows):
    """送去合成的写法"""
    for r in rows:
        if not r["声音"] or who in r["声音"].split():
            text = text.replace(r["写法"], r["拼成"])
    return text


def voice(rows, **want):
    """want 是册、课、篇、谁。空着的格子什么都配得上，配上的格子最多的那一行算数"""
    fit = [r for r in rows if all(not r[k] or r[k] in v for k, v in want.items())]
    if not fit:
        sys.exit("data/voices.tsv 里没有给它选声音：" + str(want))
    return max(fit, key=lambda r: sum(bool(r[k]) for k in want))["声音"]


def paragraphs(body):
    """(谁, 印出来的字)。加了悬吐的汉文，字后面用〔〕写上音"""
    body = re.sub(r"\{([^{}|\\]*)\|([^{}|]*)\|[^{}|]*\}", r"{\1|\2}", body)
    body = re.sub(r"\\hm\{([^{}]*)\}\{([^{}]*)\}", r"\1〔\2〕", body).replace(r"\%", "％")
    if r"\krstanza" in body:
        for p in body.split(r"\krstanza"):
            yield NARRATOR, "\n".join(re.sub(r"\s+", " ", x).strip() for x in re.split(r"\n\s*\n", tex.plain(p, SKIP)) if x.strip())
        return
    for p in re.split(r"\n\s*\n|\\\\|\\par\b", re.sub(r"\\say\b", r"\n\n\\say", body)):
        who, at = NARRATOR, p.find(r"\say{")
        if at >= 0:
            end = tex.braces(p, at + 4)
            who, p = tex.plain(p[at + 4:end], set()).strip(), p[end:]
        text = re.sub(r"\s+", " ", tex.plain(p, SKIP)).strip()
        m = TALK.match(text)
        if m:
            who, text = m[1], text[m.end():]
        if re.search("[가-힣]|" + HANJA, text):
            yield who, text


def split(text):
    """太长的段落按句子分开，分出来的各段尽量一样长"""
    if len(text) <= LONGEST:
        return [text]
    parts = re.split(r"(?<=[.?!…][”’)]) (?!하[고며면는]|했|라[고는며])|(?<=[가-힣)][.?!…]) ", text)
    each, out = len(text) / -(-len(text) // LONGEST), [""]
    for p in parts:
        if out[-1] and len(out[-1]) + len(p) / 2 > each and re.search("[가-힣]|" + HANJA, p):
            out.append("")
        out[-1] = (out[-1] + " " + p).strip()
    return out


def place(path):
    """这个文件是第几课。测试记成 t1、t2，排在它接着的那一课后面"""
    vol, kind, no = re.search(r"vol(\d)[\\/]([lut])(\d+)", path).groups()
    if kind != "t":
        return int(no), str(int(no))
    return next(int(r["接在"]) for r in table("tests.tsv") if (r["册"], r["编号"]) == (vol, no)) + .5, "t" + no


def units(vol):
    """一册里的每个文件：(课, 内容)。注释去掉"""
    for path in sorted(glob.glob(os.path.join(ROOT, f"vol{vol}", "[lut][0-9]*.tex")), key=place):
        with open(path, encoding="utf-8") as f:
            yield place(path)[1], re.sub(r"(?<!\\)%.*", "", f.read())


def headings(x):
    """x 是一个文件的内容。返回一个函数：第几个字符在哪个大标题、小标题下面"""
    heads = [(m.start(), m[1], tex.plain(x[m.end():tex.braces(x, m.end())].replace(r"\%", "%"), set()).strip()) for m in HEAD.finditer(x)]

    def find(at):
        before = [(kind, name) for start, kind, name in heads if start < at]
        last = max((i for i, h in enumerate(before) if h[0] == "sect"), default=None)
        if last is None:
            return "", ""
        return before[last][1], before[-1][1] if before[last][1].startswith("精读") and last < len(before) - 1 else ""
    return find


def texts(x):
    """一个文件里的课文和精读：{(大标题, 小标题): [(谁, 印出来的字)]}"""
    find, found = headings(x), {}
    for m in tex.BLOCK.finditer(x):
        title, lines = find(m.start()), list(paragraphs(m[3]))
        if title[0].startswith(TEXTS) and not all(re.match(r"\(\d\) ", t) for _, t in lines):      # 一行一个编号的是练习
            found.setdefault(title, []).extend(lines)
    return found


def pieces(vol):
    """一册里的每一篇：(课, 篇, 题目, [(谁, 印出来的字)])。听力一题一篇，编号前面加 q"""
    for unit, x in units(vol):
        for i, (title, lines) in enumerate(texts(x).items(), 1):
            yield unit, str(i), "　".join(title).strip("　"), lines
        for m in re.finditer(r"\\begin\{krscript\}(.*?)\\end\{krscript\}", x, re.S):
            for no, body in tex.command(m[1], "krtrack", 2):
                lines = [(w.strip(), t) for w, b in tex.command(body, "krvoice", 2) for _, t in paragraphs(b)]
                yield unit, f"q{int(re.match(r'[0-9]+', no)[0]):02}", f"听力 第 {no} 题", lines


# ---------- 文字是谁的 ----------
LICENSES = (("公版", "公版"), ("不受保护", "法律条文，不受著作权法保护"), ("捐赠作品", "作者捐赠给公众自由利用"), ("著作权法第24条之2", "公共机构作品，韩国著作权法准许自由利用"))


def license(name):
    """台账里的协议怎么写给读者看：(名字, 全文的网址)。和 krbook.lua 的 license 一样"""
    m = re.match(r"CC-([A-Z-]+?)-(\d\.\d)$", name)
    if m:
        return f"CC {m[1]} {m[2]}", f"https://creativecommons.org/licenses/{m[1].lower()}/{m[2]}/"
    m = re.match(r"KOGL-(\d)", name)
    if m:
        return f"韩国公共开放许可（KOGL）第 {m[1]} 类型", "https://www.mcst.go.kr/kor/s_open/kogl/koglType.jsp"
    return next((text for start, text in LICENSES if name.startswith(start)), None) or sys.exit(f"不知道怎么写这个协议：{name}"), ""


def credits(vol):
    """用了别人文字的篇：{(课, 篇): 篇名、出处、协议}。没有列出的都是我们写的，或者我们从汉文译写的"""
    def squeeze(s):
        return re.sub(r"\W", "", s)

    readings, sources, out = table("readings.tsv"), table("sources.tsv"), {}
    for unit, x in units(vol):
        find, names = headings(x), list(texts(x))
        for m in re.finditer(r"\\krcredit(?=\{)", x):
            title = find(m.start())
            if title not in names:
                continue
            middle = tex.braces(x, m.end())
            name, who = x[m.end() + 1:middle - 1], tex.plain(x[middle:tex.braces(x, middle)], set()).strip()
            r = next(r for r in readings if (r["册"], r["课"], r["篇名"]) == (str(vol), unit, name))
            s = [s for s in sources if s["网址"] == r["网址"]]
            s = s[0] if len(s) == 1 else next(k for k in s if squeeze(name) in squeeze(k["篇名"]))
            text, link = license(s["协议"])
            if re.search("汉文|本书译", who):
                text, link = "原文是公版，译文按 CC BY-NC 4.0", license("CC-BY-NC-4.0")[1]
            if "//namu.wiki/" in s["网址"]:                         # 网页上别的文字另有协议
                who += "，只用了网页上引的汉文"
            one = dict(name=name, how=f"（{r['做法']}）" if r["做法"] in ("节选", "改写") else "", text=who, license=text, link=link, url=s["网址"], sharealike="SA" in s["限制"])
            if re.search(r"//[\w.]*\.korea\.kr/", s["网址"]):       # 政策新闻网要求，链接到它的文章时，同时链接它的版权政策
                one["policy"] = "https://www.korea.kr/guide/copyRight.do"
            whole = squeeze(title[0].split("：", 1)[1]) == squeeze(name)                        # 分成几段的一篇，出处只在最后写一次
            out.update({(unit, str(i)): one for i, t in enumerate(names, 1) if t == title or whole and t[0] == title[0]})
    return out


def script(vol):
    """一册的稿子，一行一个字典"""
    rows, spell, out = table("voices.tsv"), table("respell.tsv"), []
    for unit, piece, title, lines in pieces(vol):
        kinds = [piece] + ([("听力双号", "听力单号")[int(piece[1:]) % 2]] if piece[0] == "q" else [])
        lines = [(who, t, n) for n, (who, text) in enumerate(lines, 1) for t in split(text)]
        for i, (who, text, paragraph) in enumerate(lines, 1):
            at = f"{vol}-{unit}-{piece}-{i:02}"
            line = dict(id=at, unit=unit, piece=piece, title=title, who=who, paragraph=paragraph, say=say(text, at),
                        text=re.sub(r"\[([^=\]]+)=[^\]]+\]", r"\1", text).replace("〔", "(").replace("〕", ")").replace("％", "%"),
                        voice=voice(rows, 册=[str(vol)], 课=[unit], 篇=kinds, 谁=[who]))
            if not re.fullmatch("[가-힣 ,.?]+", line["say"]):
                sys.exit(f"{line['id']} 里有不知道怎么读的字：{line['say']}")
            line["spell"] = respell(line["say"], line["voice"], spell)
            out.append(line)
    return out


def check():
    for text, want in (("502호입니다.", "오백이호입니다."), ("10월 6일", "시월 육일."), ("6월 16일", "유월 십육일."), ("1938년에 태어났어요!", "천구백삼십팔년에 태어났어요."),
                       ("930만 명쯤", "구백삼십만 명쯤."), ("02-000-1234번", "공이에 공공공에 일이삼사번."), ("2호선은", "이호선은."), ("중학교 1학년", "중학교 일학년."),
                       ("4층이요. …… 아, 우리 집은 5층이에요!", "사층이요. 아, 우리 집은 오층이에요."), ("천천히, 천천히……. 자요?", "천천히, 천천히. 자요?"), ("케…… 케이크요?", "케, 케이크요?"),
                       ("제가 “내일은 맑겠습니다.” 하면 비가 왔습니다.", "제가 내일은 맑겠습니다, 하면 비가 왔습니다."),
                       ("“정말 잘됐어요, 할머니!” 하지만 저는", "정말 잘됐어요, 할머니. 하지만 저는."), ("…… 물이요.", "물이요."), ("[유학생=유학쌩]입니다.", "유학생입니다."),
                       ("3.19％보다 0.35％포인트 낮은", "삼 점 일구 퍼센트보다 영 점 삼오 퍼센트포인트 낮은."), ("29,246명 중 2,723명", "이만 구천이백사십육명 중 이천칠백이십삼명."),
                       ("52억 4000만 달러", "오십이억 사천만 달러."), ("08:50 도착, 화장실 (5분)", "여덟 시 오십 분, 도착, 화장실, 오분."), ("14:00 바다", "십사 시, 바다."),
                       ("8시간 4분", "여덟 시간 사분."), ("12시나 새벽 1시", "열두 시나 새벽 한 시."), ("2건 19건 200개나", "두 건 십구건 이백개나."), ("0.2라는 말", "영 점 이라는 말."), ("딱 172.5입니다", "딱 백칠십이 점 오입니다."), ("9월(2.9％)보다", "구월, 이 점 구 퍼센트보다."), ("2주 전", "이 주 전."),
                       ("팬섭(fansub)이라", "팬섭이라."), ("개똥이(세 살먹이)에게", "개똥이, 세 살먹이에게."), ("청년층(20대) 취업자", "청년층, 이십대, 취업자."),
                       ("學而〔학이〕면 좋다", "학이면 좋다."), ("제1조 ① 대한민국은", "제일조 제일항, 대한민국은."), ("내 방이—집이 아니다. 집은 없다.—마음에", "내 방이, 집이 아니다. 집은 없다. 마음에."),
                       ("“연심이—” 하고…… 오래간만에", "연심이, 하고, 오래간만에."), ("인공지능(AI) 산업과 AI", "인공지능 산업과 에이아이."), ("간다\n젊은 나이를\n보낼 거냐", "간다. 젊은 나이를, 보낼 거냐.")):
        assert say(text) == want, (text, say(text), want)


if __name__ == "__main__":
    check()
    if len(sys.argv) < 2 or sys.argv[1] not in "123":
        sys.exit(__doc__)
    lines = script(int(sys.argv[1]))
    for r in lines:
        plain = re.sub(r"[“”‘’]", "", r["text"]).replace("!", ".")
        if "-n" not in sys.argv or r["spell"] not in (plain, plain + "."):
            print(r["id"], r["who"], r["voice"], r["spell"], sep="\t")
    print(f"第 {sys.argv[1]} 册 {len({(r['unit'], r['piece']) for r in lines})} 篇，{len(lines)} 行，{sum(len(r['spell']) for r in lines):,} 字符", file=sys.stderr)
