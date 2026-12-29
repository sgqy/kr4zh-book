# /// script
# requires-python = ">=3.10,<3.14"
# dependencies = ["kiwipiepy==0.26.0"]
# ///
# SPDX-License-Identifier: MIT
"""查课文里有没有没教过的语法和生词。

用法：uv run tools/check_text.py [vol1/l12.tex ...]    不写文件就查所有写好的课和阶段测试

语法：data/grammar.tsv 的“例”是每个形式的短例，去掉第一个词就是这个形式的样子。
      课文和短例用同一个分词器分析，再逐个比对。形式要在这一课或以前教过，否则要有旁注。
      “马上能用的话”一节教过的整句，例如 안녕하십니까，后面的课用到时不拆开查。
生词：每个词要在词库里、有旁注、有汉字注音，或者是专名。初级词可能是前面还没写的课要教的，
      只列出来；超出这一册等级的算错。等级查 ref/lex.db，没有就不分等级。
生词率：每篇课文里，这一课才出现、又没有汉字可猜的词占多少，按出现次数算。
漏注：第一册的课文和例句里，词库写着汉字的词都要注，“课末重读”除外。同形的词里有一个没有汉字，就不查。人名后面的 씨 不注。
不查的：练习里的填空句不完整；\\exno 是错句；感叹词。
"""
import contextlib
import csv
import glob
import io
import multiprocessing
import os
import re
import sqlite3
import sys

from kiwipiepy import Kiwi

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
LEVEL = {"초급": 1, "중급": 2, "고급": 3}
NAMES = {1: "初级", 2: "中级", 3: "高级", 4: "词表以外"}
PARTICLE_LIKE = {"들", "씩", "쯤"}  # 分词器当后缀，语法表当助词
NUMERAL = re.compile("[영일이삼사오육칠팔구십백천만억]{2,}")  # 汉字数词怎么拼第 1 册第 7 课教过，오천、이만 不单独查
NATIVE = re.compile("(열|스물|서른|마흔|쉰|예순|일흔|여든|아흔)(하나|한|둘|두|셋|세|넷|네|다섯|여섯|일곱|여덟|아홉)")  # 固有数词，第 10 课
kiwi = Kiwi()
for name in ("웨이", "나감사", "라니", "오스틴", "로베르토", "시엔", "미류", "헐리", "한빛식품", "이언 탄", "튼튼치과", "민서", "태섭", "아니타", "심베그위레", "마스터카드", "유니온페이", "햇빛아파트", "안미혜", "이정은", "탐보라산", "워드", "조니 온리", "마블코믹스", "미스터 김", "한빛구민회관", "조이립", "코스챠 추", "빅토르 초이", "율리 킴", "변존서", "왕린", "민재", "만돌이", "유피미아", "유피미아 앨런", "찹", "엌", "초·중등", "점순", "창남", "안창남", "한창남", "최현애", "한강현", "몽견초", "김 첨지", "대림", "영근", "필승", "시·도", "동이", "봉평", "진부", "제천", "충줏집", "강릉집", "옥희", "애경", "양수", "수연", "명효", "큰년", "조웅전", "숙향전", "실레", "최만리", "정창손", "김문", "설총", "강엘리자벳", "염상섭", "주시경", "홍윤표", "훔볼트", "고브", "앨리스", "문화체육관광부", "오바빈린", "아야바", "요루바어", "혼저 옵서예", "성천", "원효", "황희", "변구상", "포러", "테세우스", "싯다르타", "애크닌", "사이먼 프레이저", "사리자", "백범일지", "방탄소년단", "윤호중", "최휘영", "여운형", "이승만", "안창호", "더글러스", "프레드릭", "휴 올드", "소피아", "레이건", "새파이어", "암스트롱", "올드린", "게티즈버그", "벵갈루루", "신의진", "박문수", "오스트롬", "알라니아", "제임스 리즌", "리즌", "난니", "에아나시르", "페르메이르", "판메이헤런", "빙허각", "규합총서", "어린이대공원", "서울어린이대공원"):  # 分词器不认得的人名和公司名
    kiwi.add_user_word(name, "NNP")
kiwi.add_user_word("보고서", "NNG")  # 分词器有时拆成 보 + 고서
kiwi.add_user_word("고학력자", "NNG")
kiwi.add_user_word("너털거리", "VV")
kiwi.add_user_word("믿음직하", "VA")
kiwi.add_user_word("치어다보", "VV")
kiwi.add_user_word("표변", "NNG")
kiwi.add_user_word("굴자", "NNP")  # 第二册模拟考试里故意印错的 글자
for form, stem in (("계세요", "계시"), ("드세요", "드시")):  # 分词器常拆成 계세 + 요、드세다
    kiwi.add_pre_analyzed_word(form, [(stem, "VV"), ("어요", "EF")], 3)


def tsv(name):
    with open(os.path.join(ROOT, "data", name), encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE))


ADJECTIVES = {r["谚文"] for r in tsv("lexicon.tsv") if r["词性"] == "形"}


# ---------- 分词，并把同一个词尾的几种写法归成一种 ----------
def norm(form, cls):
    if cls == "E":
        form = re.sub("려는$", "려고", form)  # 가려는 是 가려고 하는 的缩写
        for a, b in (("습니", "ᆸ니"), ("는다", "ᆫ다"), ("은", "ᆫ"), ("을", "ᆯ"), ("음", "ᆷ"), ("읍", "ᆸ"), ("으", "")):
            if form.startswith(a) and form != "으":
                return b + form[len(a):]
    if cls == "J":
        one = {"은": "는", "이": "가", "을": "를", "과": "와", "아": "야", "ᆫ": "는", "ᆯ": "를"}  # 난、걸 里的 ㄴ、ㄹ 也是助词
        if form in one:
            return one[form]
        return re.sub(r"^(으(?=로)|이(?=나|랑|란|야말로)|은(?=커녕))", lambda m: "는" if m[0] == "은" else "", form)
    return "것" if form == "거" else form


def analyze(text):
    """返回 [词形, 类别, 标签, 起点, 终点]。类别：E 词尾 J 助词 C 이다 V 用言 N 体言 M 其他词 S 符号"""
    out = []
    for t in kiwi.tokenize(text):
        tag = t.tag.split("-")[0]
        near = out and out[-1][1] in "NM" and out[-1][4] == t.start
        if near and tag in ("XSV", "XSA"):  # 공부 + 하다
            out[-1] = [out[-1][0] + t.form, "V", "VV", out[-1][3], t.start + t.len]
            continue
        if near and tag == "XSN" and t.form not in PARTICLE_LIKE:  # 유학 + 생、대표 + 적
            out[-1] = [out[-1][0] + t.form, "N", out[-1][2], out[-1][3], t.start + t.len]
            continue
        cls = ("E" if tag[0] == "E" else "J" if tag[0] == "J" or tag == "XSN" else "C" if tag in ("VCP", "VCN")
               else "V" if tag[0] == "V" or tag in ("XSV", "XSA") else "N" if tag[0] == "N" or tag == "XR" else "M" if tag[0] in "MI" else "S")
        if t.form == "게" and out and re.fullmatch("[어이그저]떻|[이그저]렇", out[-1][0]):  # 어떻게、그렇게 是一个副词
            out[-1] = [out[-1][0] + "게", "M", "MAG", out[-1][3], t.start + t.len]
            continue
        if t.form == "데" and tag == "NNB" and out and out[-1][2] == "ETM" and out[-1][4] == t.start:
            out[-1] = [out[-1][0] + "데", "E", "EF", out[-1][3], t.start + t.len]  # 连着写的 없는데、좋은데 是词尾，不是“地方”
            continue
        out.append([norm(t.form, cls), cls, tag, t.start, t.start + t.len])
    return out


# ---------- 语法形式 ----------
def patterns():
    """[(样子, 形式, (册, 课))]，长的在前"""
    out = {}
    for r in tsv("grammar.tsv"):
        for e in filter(None, r["例"].split("、")):
            if e[0] == "=":  # 分词器在整句里拆法不同，直接写拆好的样子：=느냐는/E
                m = [tuple(x.split("/")) for x in e[1:].split("+")]
            else:
                m = [tuple(x[:2]) for x in analyze(e) if x[1] != "S"][1:]
            if len(m) > 1 and m[-1] == ("다", "E"):
                m.pop()
            if not m or m[0][1] not in "EJC":
                sys.exit(f"这个短例认不出来，换一个：{r['形式']} {e} {m}")
            out.setdefault(tuple(m), (r["形式"], (int(r["册"]), int(r["课"]))))
    return sorted(((k, *v) for k, v in out.items()), key=lambda x: -len(x[0]))


def taught_nouns(pats):
    """语法形式里带的名词，例如 -기 때문에 的 때문：{名词: (册, 课)}"""
    out = {}
    for keys, _, at in pats:
        for form, cls in keys:
            if cls == "N":
                out[form] = min(at, out.get(form, at))
    return out


def grammar(ms, pats):
    """找出一句里的形式：[(形式, 课, 起点, 终点)]，认不出的词尾形式是 None"""
    keys = [tuple(m[:2]) for m in ms]
    i = 0
    while i < len(ms):
        if ms[i][1] not in "EJC":
            i += 1
            continue
        hit = next((p for p in pats if keys[i:i + len(p[0])] == list(p[0])), None)
        n = len(hit[0]) if hit else 1
        if not hit:  # 去掉或添上 요，再不行就找以它开头的形式
            f, c = keys[i]
            alt = {(f + "요", c), (f[:-1] if f.endswith("요") else f, c)}
            hit = next((p for p in pats if len(p[0]) == 1 and p[0][0] in alt), None)
            hit = hit or min((p for p in pats if p[0][0] == (f, c)), key=lambda p: p[2], default=None)
        yield (hit[1] if hit else None, hit[2] if hit else None, ms[i][3], ms[i + n - 1][4])
        i += n


# ---------- 从课文源文件里取出韩文 ----------
def braces(s, i):
    """s[i] 是 {，返回配对的 } 后面的位置"""
    depth = 0
    for j in range(i, len(s)):
        depth += {"{": 1, "}": -1}.get(s[j], 0)
        if depth == 0:
            return j + 1
    raise ValueError("括号不配对：" + s[i:i + 30])


def command(s, name, n):
    """列出 \\name{..}{..} 的参数和位置"""
    for m in re.finditer(r"\\" + name + r"(?![a-zA-Z])", s):
        i, args = m.end(), []
        for _ in range(n):
            while s[i:i + 1].isspace():
                i += 1
            if s[i:i + 1] != "{":
                break
            j = braces(s, i)
            args.append(s[i + 1:j - 1])
            i = j
        if len(args) == n:
            yield args, m.start(), i


def variants(s):
    """-ㄴ/는다고 → ㄴ다고、는다고；-(으)면 → 면、으면"""
    s = re.sub(r"[-~\s?.·]", "", s)
    m = re.search(r"([^/()])/([^/()])|\((.*?)\)", s)
    if not m:
        return {s}
    parts = (m[1], m[2]) if m[1] else ("", m[3])
    return {v for p in parts for v in variants(s[:m.start()] + p + s[m.end():])}


COMPAT = str.maketrans("ㄴㄹㅁㅂ", "ᆫᆯᆷᆸ")


class Lesson:
    def __init__(self, path):
        with open(path, encoding="utf-8") as f:
            s = f.read()
        self.source = s
        self.wrong = [(s.count("\n", 0, m.start()) + 1, m[0]) for m in re.finditer(r"\{[가-힣]+\|[^{}\u4e00-\u9fff\uf900-\ufaff]+\}", s)]  # 注音里一个汉字也没有
        self.hanja = set(re.findall(r"\{([가-힣]+)\|", s)) | set(re.findall(r"\\krhan\{[^{}]*\}\s*\S?\s*\\ko\{([가-힣]+)\}", s))
        self.notes, self.forms = set(), set()     # 旁注里的词、旁注里的语法
        for args, _, _ in command(s, "gform", 2):
            self.forms |= {v.translate(COMPAT) for f in args[0].split("、") for v in variants(f)}
        self.notes |= set(re.findall(r"‘([가-힣]+)’\(", s))  # ‘굴묵’(아궁이)，括号里就是解释
        extra = []
        for name, n in (("gphrase", 3), ("g", 1), ("side", 1)):
            for args, _, _ in command(s, name, n):
                self.notes |= set(re.findall(r"[가-힣]+", args[0]))
                if name == "gphrase":  # 여쭤보다 的 여쭈다，拆开查时也算有旁注
                    self.notes |= {x[0] + ("다" if x[1] == "V" else "") for x in analyze(args[0]) if x[1] in "VN"}
                if name == "gphrase" and re.fullmatch("[가-힣]{3,}", args[0]) and args[0][-1] not in "다요":
                    extra.append(args[0])  # 임팔라 这样的词分词器不认得，会拆开
        for w in extra:  # 每加一次词，分词器下次分析前都要重建模型，所以放到最后一起加
            kiwi.add_user_word(w, "NNG")
        self.sentences = []                       # (行号, 句子, 种类)，种类是课文所在小节的标题、例句或题目
        for m in re.finditer(r"\\begin\{krtext\}(\[.*?\])?(.*?)\\end\{krtext\}", s, re.S):
            title = [a[-1] for a, i, _ in command(s, r"sect(?:\[\w+\])?", 1) if i < m.start()]
            self.add(s, m.start(2), m[2], re.sub(r"\\\w+|[{}]", "", title[-1]) if title else "课文")
        for name in ("ex", "exok"):
            for args, i, _ in command(s, name, 2):
                self.add(s, s.index(args[0], i), args[0], "例句")
        for args, i, _ in command(s, "krvoice", 2):
            self.add(s, s.index(args[1], i), args[1], "听力")
        for args, i, _ in command(s, "question", 1):
            for ko, _, _ in command(args[0], "ko", 1):
                self.add(s, s.index(ko[0], i), ko[0], "题目")
        for args, i, _ in command(s, "choices", 4):
            for a in args:
                self.add(s, s.index(a, i), a, "题目")
        self.sentences.sort(key=lambda x: x[0])

    def add(self, s, pos, text, kind):
        for name, n in (("say", 1), ("gform", 2), ("gphrase", 3), ("sidenote", 2), ("side", 1), ("g", 1)):
            for args, i, j in reversed(list(command(text, name, n))):
                text = text[:i] + " " * (j - i) + text[j:]
        for m in re.finditer(r"[^\n]*?[.?!](?=\s|$)|[^\n]+", text):
            clean = re.sub(r"\[([^\[\]=]*)=[^\[\]=]*\]", r"\1", m[0])
            clean = re.sub(r"\{([^{}|]+)\|[^{}]*\}", r"\1", clean)
            clean = re.sub(r"\s+", " ", re.sub(r"[<>]", "", clean)).strip()
            if re.search(r"[가-힣]", clean) and "\\" not in clean and (kind != "题目" or clean[-1] in ".?!"):
                start = pos + m.start() + len(m[0]) - len(m[0].lstrip())
                self.sentences.append((s.count("\n", 0, start) + 1, clean, kind))


# ---------- 漏注的汉字 ----------
CJK = re.compile("[\u4e00-\u9fff\uf900-\ufaff]")
BARE = {"씨", "수", "안녕", "도", "모", "본", "유"}  # 씨 太常见；안녕하세요 是整句学的；수 是 -(으)ㄹ 수 있다 的 수，不是数字；도 多半是助词，也有掷柶的 도；모 是掷柶的 모；본 是城市 Bonn；人名 유이 会拆出 유

# 这一课用表格讲的老词和方言，不用再加旁注
TABLED = {(2, 12): {"채"},
          (2, 14): {"유", "노", "당께", "똑", "느", "누", "대강이", "면두", "덩저리", "등어리", "바른손", "동리", "거지반", "거진", "고만", "인제", "떼루", "고놈", "고렇다", "요렇다", "고", "이담부텀", "바짝", "루", "디", "라구", "부텀", "니", "가쿠"},
          (3, 5): {"루", "구", "구요", "라두", "두", "다구", "다구요", "라구", "십쇼", "더면", "우", "려다", "얼로", "은제", "거진", "더웁다", "채미", "채민", "부대", "하두", "병원서", "그리구", "른다구", "본다구요", "짼대", "싶다"},
          (3, 6): {"케", "치", "뇨", "저", "히", "나니", "한지라", "나이다", "더이다", "오리다", "리다", "오리까", "으오리까", "외다", "소이다",
                   "는기오", "구마", "누마", "더마", "드마", "즈마", "꺼정", "암만", "이태", "둬", "동리", "궐녀", "대판", "구주", "시방",
                   "실작인", "동척", "동양척식회사", "큰집", "오누마", "남았즈마", "모친꺼정", "드", "마", "싶다", "갈퀴", "덜덜", "청", "복판",
                   "도꼬마데", "오이데", "데수까", "소오데수까", "니쌍나올취", "니씽섬마", "고부가리", "기진야도"},
          (3, 8): {"뇨", "녀", "뉴", "니", "할께요", "전화할께요", "웬지", "촛점", "차뎨", "례", "침채", "산행", "석류황", "중생", "라", "황", "홍", "래", "추", "감추다", "감출", "민", "빼어나다", "얼음보숭이",
                   "홀드하다", "얼라인하다", "디벨롭", "디벨롭하다", "삽", "아삽", "팔로업하다", "준말", "고사하고", "혼저", "옵서예", "옵서", "예", "앉읍서", "읍서", "속았수다", "수다", "좋수다", "댕구알", "나가네", "푸렁", "푸렁콩", "슈", "심더", "이소", "시라요", "슴둥", "우다"},
          (3, 9): {"진달래", "앉은뱅이", "라일락", "민들레", "찔레", "복사", "들장미", "해당화", "릴리", "창포", "튤립", "카네이션", "봉선화", "백일홍", "채송화", "달리아", "해바라기", "코스모스",
                   "반가사유상", "일월식보관", "일월식", "천의", "생로병사", "고졸하다", "고졸", "중공식", "중공", "미륵보살", "미륵", "미륵보살상", "천의자락", "반가좌", "금동불", "사유상",
                   "림", "이뤄지다", "홍동백서", "조율이시", "경신", "갱신", "횡폭", "횡포", "도량"},
          (3, 10): {"방화문", "유도등", "옥내", "소화전", "옥내소화전", "점등", "적치", "시정", "시정 명령", "탈락", "적발", "과태료",
                    "제위", "제씨", "정양", "정양하다", "향촌", "근로대중", "증산", "식량증산", "진력", "진력하다", "울분", "광희작약", "광희작약하다", "문란", "문란하다",
                    "병졸", "쟁투", "과언묵행", "과언", "묵행", "득죄", "득죄하다", "노농", "노농대중", "협심육력", "협심육력하다", "대업", "매진하다", "공수표", "올드", "심", "감시국", "임시감시국"},
          (3, 11): {"일권", "자태", "숙독", "숙독하다", "해득", "해득하다", "모어", "회화어", "문어", "유동", "유동하다", "체재", "깨트리다", "자옥", "헛제삿집", "대서특서로", "전람회장", "주의자"},
          (3, 12): {"관찰사", "군수", "관가", "섬", "벙거지", "대부", "문과", "진사", "한허리", "드렁칡", "진토", "가시다", "마", "조신", "료", "론",
                    "굽이굽이", "내로남불", "가도"},
          (3, 13): {"파아랗다", "하이얗다", "비인", "가벼웁", "나리다", "어데", "윗방이", "객", "전짜리", "벙어리", "도다", "철렁", "극한"},
          (3, 14): {"결", "우", "압", "뼉다구", "전짜리", "원짜리", "오라질", "육시", "난장", "젠장맞", "우장도", "곱", "추근하다", "누그러움", "구해", "치삼", "뻐", "쿨룩", "똥내", "오줌내", "버이", "먹고도", "싶다", "도다", "어치", "영업부", "추어탕", "너비아니", "석쇠", "제육", "콩팥", "빈대떡", "양푼", "곱빼기", "선술집", "눈결", "이대도록", "고만두", "바루", "바루어", "이러구", "보담", "귀치않", "하나이", "위선", "엑기", "압다", "어랍시", "이리우", "다고", "미꾸리", "모주", "솥뚜껑"},
          (3, 7.5): {"화륜거", "기관거"},  # 第三册阶段测试：题目考的就是这个词
          (3, 14.5): {"아웅", "꼬투리"},  # 第三册模拟考试：题目考的就是这两个说法
          (3, 7): {"겹다", "돋다", "파아랗다", "풀섶", "함추름", "성글다", "애시당초", "장판", "전", "축", "각다귀", "얼금뱅이", "드팀전", "생원", "선달", "장돌림", "나귀", "피마", "객줏집", "장도막", "등어리", "해깝다", "해깝",
                   "아둑시니", "거지반", "칩칩스럽다", "궁싯거리다", "렷다", "으렷다", "세나", "두", "구", "갈", "갈꾼", "꾼", "겨누리", "나달", "산비알", "치다",
                   "해두", "삐죽", "렷", "달랑", "칩", "칩스럽다", "각다귀에", "해깝고", "붉으락푸르락하다", "앵두꽃", "흐뭇", "훗훗", "메밀밭께"}}


def flatten(s, i, end, ruby=False):
    """去掉标记，逐字给出 (字, 在源文件里的位置, 上面有没有汉字)"""
    while i < end:
        c = s[i]
        if c == "\\":  # 命令连同参数一起跳过
            i = re.compile(r"\\([a-zA-Z]+|.)").match(s, i).end()
            while s[i:i + 1] == "{":
                i = braces(s, i)
        elif c == "{":
            j = braces(s, i)
            bar = s.find("|", i, j)
            yield from flatten(s, i + 1, bar if bar > 0 else j - 1, bar > 0)
            i = j
        elif c == "[" and "=" in s[i:s.find("]", i) + 1]:
            yield from flatten(s, i + 1, s.find("=", i), ruby)
            i = s.find("]", i) + 1
        else:
            if c not in "<>":
                yield c, i, ruby
            i += 1


def missing_hanja(s, spell):
    """课文和例句里漏注的词：[(位置, 词, 汉字)]"""
    again = (s.find("\\sect{课末重读") + len(s)) % len(s)  # 没有这一节就查到底
    parts = [m.span(2) for m in re.finditer(r"\\begin\{krtext\}(\[.*?\])?(.*?)\\end\{krtext\}", s, re.S) if m.start() < again]
    parts += [(s.index("{", i) + 1, s.index("{", i) + 1 + len(a[0])) for name in ("ex", "exok") for a, i, _ in command(s, name, 2)]
    for a, b in parts:
        chars = list(flatten(s, a, b))
        for line in re.finditer(r"[^\n]+", "".join(c[0] for c in chars)):
            for w, cls, tag, x, y in analyze(line[0]):
                w += "다" if cls == "V" else ""
                noun = re.fullmatch("(..+?)(하|되|시키|당하)다", w) if cls == "V" else None  # 공부하다 按 공부 查
                han = spell.get(w) or (noun and spell.get(noun[1]))
                if w == "만" and line[0][y:y + 1] == "에":
                    continue  # 사흘 만에 的 만 是固有词，不是 萬
                if cls in "VNM" and tag != "IC" and not {w, noun and noun[1]} & BARE and han:
                    at = [line.start() + x + k for k, h in enumerate(han) if CJK.match(h) and x + k < y]
                    if at and not any(chars[k][2] for k in at):
                        yield chars[at[0]][1], w, han


def spelling():
    """{谚文: 汉字}，同一个谚文只有一种写法的才算"""
    out = {}
    for r in tsv("lexicon.tsv"):
        out.setdefault(r["谚文"], set()).add(r["汉字"])
    return {w: next(iter(h)) for w, h in out.items() if len(h) == 1 and CJK.search(next(iter(h))) and len(w) == len(next(iter(h)))}


def level_of(db, word):
    levels = [LEVEL.get(r[0], 4) for r in db.execute(
        "select coalesce(nullif(g.level,''), e.level) from entry e left join grade g on g.entry=e.id where e.word=?"
        " union all select level from grade where word=? and entry is null", (word, word))]
    return min(levels, default=4)


def parts_of(w):
    """能拆开猜的词：커지다 → 크다，작아지다 → 작다，문제없다 → 문제。넘어지다 不是 넘다 加 -어지다，所以只拆形容词"""
    out = set()
    if w.endswith("지다") and len(w) > 2:
        x, last = w[:-2], ord(w[-3]) - 0xAC00
        vowel = last % 588 // 28
        if last % 28 == 0:
            if x[-1] == "해":
                out.add(x[:-1] + "하다")
            elif x[-1] in "아어" and len(x) > 1:
                out.add(x[:-1] + "다")
            elif vowel in (1, 3):  # 빨개지다 → 빨갛다，하얘지다 → 하얗다
                out.add(x[:-1] + chr(0xAC00 + last - 28 + 27) + "다")
            elif vowel in (0, 4):  # ㅏ、ㅓ 收尾，原来是 ㅡ
                out |= {x[:-1] + chr(0xAC00 + last - vowel * 28 + 18 * 28) + "다", x + "다"}
        out &= ADJECTIVES
    if w[-2:] in ("없다", "있다") and len(w) > 2:
        out.add(w[:-2])
    if w.endswith("별") and len(w) > 2:  # 기관별 → 기관
        out.add(w[:-1])
    return out


def split_known(w, known, hanja):
    """초가집：초가 注了汉字，집 学过。拆成两段，两段都认得，其中一段有汉字，就猜得出"""
    return any((a in hanja or b in hanja) and {a, b} <= known | hanja for a, b in ((w[:i], w[i:]) for i in range(1, len(w))))


def set_phrases():
    """“马上能用的话”一节里整句学的话：[(句子, (册, 课))]，长的在前"""
    out = []
    for path in glob.glob(os.path.join(ROOT, "vol*", "l[0-9]*.tex")):
        at = tuple(map(int, re.search(r"vol(\d)[\\/]l(\d+)", path).groups()))
        with open(path, encoding="utf-8") as f:
            part = re.search(r"\\sect\{马上能用的话\}(.*?)\\end\{krtab\}", f.read(), re.S)
        out += [(w.rstrip("?"), at) for w in re.findall(r"^\\ko\{([^{}]+)\}", part[1], re.M)] if part else []
    return sorted(out, key=lambda x: -len(x[0]))


def check(path, pats, lexicon, db, phrases, spell):
    m = re.search(r"vol(\d)/([lut])(\d+)\.tex$", path.replace("\\", "/"))
    if not m:
        sys.exit("文件名要像 vol1/l12.tex：" + path)
    rel, vol, num = m[0], int(m[1]), int(m[3])
    if m[2] == "t":  # 阶段测试接在某一课后面，那一课教的也算学过
        num = next(int(r["接在"]) for r in tsv("tests.tsv") if r["册"] == m[1] and r["编号"] == str(num)) + 0.5
    here, text = (vol, num), Lesson(path)
    known = {w for w, at in lexicon.items() if at < here}
    new = {w for w, at in lexicon.items() if at == here}
    bad, used, words, rate = [f"  第 {line} 行  {w}：汉字的位置上没有汉字" for line, w in text.wrong], {}, {}, {}
    if vol == 1 and m[2] == "l" and "\\begin{krtestkey}" not in text.source:  # 测试和模拟考试不注汉字
        bad += [f"  第 {text.source.count(chr(10), 0, i) + 1} 行  {w}：漏了汉字 {han}" for i, w, han in missing_hanja(text.source, spell)]
    for line, s, kind in text.sentences:
        for phrase, at in phrases:
            if at < here and len(phrase) > 1:
                s = re.sub(rf"(?<![가-힣]){phrase}(?![가-힣])", "", s)
        ms, inside = analyze(s), []
        for form, at, a, b in grammar(ms, pats):
            piece = s[a:b]
            inside.append((a, b))
            eojeol = s[s.rfind(" ", 0, a) + 1:(s + " ").find(" ", b)].strip(".,?!‘’“”")
            noted = piece in known | new or piece in TABLED.get(here, ()) or any(n in eojeol for n in text.notes if len(n) > 1) or any(  # 제 是 저 加 의，词库里单列一个词
                x[0] in v for x in ms if x[3] >= a and x[4] <= b and x[1] in "EJ" for v in text.forms)
            if form:
                used.setdefault(form, at)
            if (not form or at > here) and not noted:
                bad.append(f"  第 {line} 行  {piece or eojeol}（{eojeol}）：" + (f"第 {at[0]} 册第 {at[1]} 课才教 {form}" if form else "语法表里没有这个词尾") + f"  {s}")
        # 生词按空格分开的一段一段查，先看整段的词，再看拆开的词
        for m in re.finditer(r"\S+", s):
            part = [x for x in ms if x[1] in "VNM" and m.start() <= x[3] < m.end() and x[2] not in ("NNP", "SN", "IC")
                    and not any(a <= x[3] and x[4] <= b for a, b in inside)]
            if not part:
                continue
            whole = "".join(x[0] for x in part) + ("다" if part[-1][1] == "V" else "")
            for w in [whole] if whole in known | new | text.notes else [x[0] + ("다" if x[1] == "V" else "") for x in part]:
                if w in TABLED.get(here, ()) or NUMERAL.fullmatch(w) and here >= (1, 7) or NATIVE.fullmatch(w) and here >= (1, 10) or w in PARTICLE_LIKE:
                    continue
                forms = {w, re.sub("(하|되|받|시키|당하)다$", "", w), re.sub("([떻렇])게$", r"\1다", w), re.sub("(?<=..)님$", "", w)} | parts_of(w)
                count = rate.setdefault(kind, [0, 0])
                count[0] += 1
                if forms & known or any(f == h or len(f) > 1 and f in h for f in forms for h in text.hanja) or split_known(w, known | new, text.hanja):
                    continue
                stem = m[0].lstrip("‘“(")[:2]  # 여쭤봤어요 和旁注的 여쭤보다 开头相同
                if forms & new or any(f == n or len(f) > 1 and f in n for f in forms for n in text.notes) or (
                        w[-1] == "다" and any(len(n) > 2 and n[-1] == "다" and n[:2] == stem for n in text.notes)):
                    count[1] += 1
                    continue
                words.setdefault(w, (line, s, forms))
    print(f"{rel}：{len(text.sentences)} 句，用到 {len(used)} 个语法形式")
    print("  生词率：" + "，".join(f"{k} {100 * n / total:.0f}%" for k, (total, n) in rate.items() if k not in ("例句", "题目")))
    for b in bad:
        print(b)
    groups = {}
    for w, (line, s, forms) in words.items():
        lv = min((level_of(db, f) for f in forms), default=4) if db else None
        if lv is not None and lv > vol:
            bad.append(w)
            print(f"  第 {line} 行  {w}：{NAMES[lv]}词，词库和旁注里都没有  {s}")
        else:
            groups.setdefault(lv, []).append(w)
    for lv, ws in sorted(groups.items(), key=lambda x: x[0] or 0):
        print(f"  前面的课要教的{NAMES.get(lv, '')}词 {len(ws)} 个：" + " ".join(ws))
    return len(bad)


def run(file):
    """查一个文件，返回 (几处要改, 打印的内容)"""
    path = os.path.join(ROOT, "ref", "lex.db")
    db = sqlite3.connect(path) if os.path.exists(path) else None
    lexicon = {}
    for r in tsv("lexicon.tsv"):
        lexicon.setdefault(r["谚文"], (int(r["册"]), int(r["课"])))
    pats = patterns()
    for w, at in taught_nouns(pats).items():
        lexicon.setdefault(w, at)
    phrases, spell = set_phrases(), spelling()
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        bad = check(file, pats, lexicon, db, phrases, spell)
    return bad, out.getvalue()


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    files = [os.path.abspath(f) for f in sys.argv[1:]] or sorted(glob.glob(os.path.join(ROOT, "vol*", "[lut][0-9]*.tex")))
    if not os.path.exists(os.path.join(ROOT, "ref", "lex.db")):
        print("没有 ref/lex.db，不分等级。建库：python tools/build_lexdb.py")
    patterns()  # 先在主进程里查语法表的短例：子进程里 sys.exit，进程池会一直等下去
    bad = 0
    # 每个文件用一个新进程：旁注里的词会加进分词器，不能带到下一个文件。
    # 要用 spawn 从头启动：分词器带着线程，Linux 默认的 fork 复制不了线程，子进程会一直等
    with multiprocessing.get_context("spawn").Pool(min(4, len(files), os.cpu_count() or 1), maxtasksperchild=1) as pool:
        for n, text in pool.imap(run, files, chunksize=1):
            bad += n
            print(text, end="", flush=True)
    print(f"共 {bad} 处要改" if bad else "没有问题")
    return bad


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
