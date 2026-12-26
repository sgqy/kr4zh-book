#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""把官方分级词表和《韩国语基础词典》合成一个本地数据库 ref/lex.db，供检查脚本查询。

原始数据不进仓库，要自己下载，网址见 docs/03-材料来源.md 的“词表和词典数据”：
  ref/krdict/raw/*.xml           词典全库
  ref/grades/vocab-*.csv         分级词表
  ref/grades/grammar-*.csv       语法等级表（check_outline.py 用）
用法：python tools/build_lexdb.py
"""
import csv
import glob
import html
import os
import re
import sqlite3
import sys
from collections import Counter

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "ref")
FEAT = re.compile(r'<feat att="([A-Za-z_]+)" val="(.*)" />')
OPEN = re.compile(r"<(LexicalEntry|Lemma|WordForm|Sense|SenseExample|SenseRelation|RelatedForm|Equivalent|Multimedia|FormRepresentation)\b")
LANG = {"일본어": "ja", "중국어": "zh"}


HAN = re.compile(r"[\u3400-\u9fff\uf900-\ufaff]")


def kind(origin):
    """词源：汉（含后面加 하다 等的）、外、混（汉字加外来语）、固。"""
    han, latin = bool(HAN.search(origin)), bool(re.search(r"[A-Za-z]", origin))
    return "混" if han and latin else "汉" if han else "外" if latin else "固"


def link(db):
    """给分级词找到词典里的那一条。同形词先看编号和等级都合的，再看等级，最后看编号，仍然分不清就空着。"""
    by_word, how = {}, Counter()
    for i, word, homonym, level in db.execute("select id, word, homonym, level from entry"):
        by_word.setdefault(word, []).append((i, homonym, level))
    for g, word, homonym, level in db.execute("select id, word, homonym, level from grade").fetchall():
        c = by_word.get(word, [])
        same_no = [e for e in c if homonym and e[1] == int(homonym)]
        same_lv = [e for e in c if e[2] == level]
        both = [e for e in same_no if e in same_lv]
        for name, hit in (("只有一条", c), ("编号和等级都合", both), ("等级合", same_lv), ("编号合", same_no)):
            if len(hit) == 1:
                db.execute("update grade set entry=? where id=?", (hit[0][0], g))
                break
        else:
            name = "分不清" if c else "词典没有"
        how[name] += 1
    return how


def entries(path):
    """逐条读词典。导出文件里有控制字符，标准 XML 解析器会报错，所以按行读。"""
    e, stack = None, []
    for line in open(path, encoding="utf-8", errors="replace"):
        s = line.strip()
        m = OPEN.match(s)
        if m:
            tag = m.group(1)
            if tag == "LexicalEntry":
                e = {"id": int(re.search(r'val="(\d+)"', s).group(1)), "pron": [], "forms": [], "ja": [], "zh": []}
            stack.append((tag, {}))
            continue
        if s.startswith("</"):
            if not stack:
                continue
            tag, d = stack.pop()
            if tag == "LexicalEntry":
                e.update(d)
                yield e
            elif tag == "Lemma":
                # 有的词条后面还有一个只放异写的 Lemma，没有 writtenForm，不能让它盖掉词形
                if d.get("writtenForm"):
                    e["word"] = d["writtenForm"]
            elif tag == "WordForm":
                if d.get("type") == "발음" and d.get("pronunciation"):
                    e["pron"].append(d["pronunciation"])
                elif d.get("type") == "활용" and d.get("writtenForm"):
                    e["forms"].append((d["writtenForm"], d.get("pronunciation", "")))
            elif tag == "Equivalent" and d.get("language") in LANG and d.get("lemma"):
                e[LANG[d["language"]]].append(d["lemma"])
            continue
        m = FEAT.match(s)
        if m and stack:
            stack[-1][1][m.group(1)] = html.unescape(m.group(2)).strip()


def main():
    raw = sorted(glob.glob(os.path.join(ROOT, "krdict", "raw", "*.xml")))
    vocab = sorted(glob.glob(os.path.join(ROOT, "grades", "vocab-*.csv")))
    if not raw or not vocab:
        sys.exit("缺原始数据，下载办法见 docs/03-材料来源.md")
    path = os.path.join(ROOT, "lex.db")
    if os.path.exists(path):
        os.remove(path)
    db = sqlite3.connect(path)
    db.executescript("""
        create table entry(id integer primary key, word, homonym integer, unit, pos, level, origin, kind, pron, cat, ja, zh);
        create table form(entry integer, form, pron);
        create table idiom(entry integer, unit, text);
        create table grade(id integer primary key, word, homonym, level, freq2002 integer, freq2009 integer, cat, entry integer);
    """)
    for p in raw:
        for e in entries(p):
            # 惯用语和俗语单独成条，编号和所属的词相同，分开存
            if e.get("lexicalUnit", "관용구") in ("관용구", "속담"):
                db.execute("insert into idiom values(?,?,?)", (e["id"], e.get("lexicalUnit", "관용구"), e["word"]))
                continue
            db.execute("insert into entry values(?,?,?,?,?,?,?,?,?,?,?,?)", (
                e["id"], e["word"], int(e.get("homonym_number") or 0), e.get("lexicalUnit", ""), e.get("partOfSpeech", ""),
                e.get("vocabularyLevel", ""), e.get("origin", ""), kind(e.get("origin", "")), "/".join(e["pron"]).replace("ː", ""), e.get("semanticCategory", ""),
                " | ".join(e["ja"]), " | ".join(e["zh"])))
            db.executemany("insert into form values(?,?,?)", [(e["id"], f, p2.replace("ː", "")) for f, p2 in e["forms"]])
    for r in csv.DictReader(open(vocab[-1], encoding="cp949", newline="")):
        # “그래서01”里的数字是同形词编号；“그때그때00/그때그때”取最后一个写法，“서른02·서른”取第一个
        shown = r["표출 어휘"].split("/")[-1].split("·")[0].strip()
        m = re.match(r"^(.*?)(\d*)$", shown)
        db.execute("insert into grade values(?,?,?,?,?,?,?,null)", (
            int(r["일련번호"]), m.group(1), m.group(2), r["수준"], int(r["현대 국어 사용 빈도 조사_2002"] or 0),
            int(r["한국어 사용 빈도_2009"] or 0), " > ".join(x for x in (r["큰 의미 범주"], r["작은 의미 범주"]) if x)))
    db.executescript("create index e_word on entry(word); create index f_form on form(form); create index g_word on grade(word);")
    how = link(db)
    db.commit()
    for name, table in [("词典条目", "entry"), ("活用形", "form"), ("惯用语和俗语", "idiom"), ("分级词", "grade")]:
        print(name, db.execute(f"select count(*) from {table}").fetchone()[0])
    print("分级词对到词典：" + "，".join(f"{k} {v}" for k, v in how.most_common()))
    for lv in ("초급", "중급", "고급"):
        n = dict(db.execute("select e.kind, count(*) from grade g left join entry e on e.id=g.entry where g.level=? group by e.kind", (lv,)))
        total = sum(n.values())
        known = total - n.get(None, 0)
        print(f"{lv} {total} 词，对到词典的 {known} 词里：" + "，".join(f"{k} {100 * n.get(k, 0) / known:.1f}%" for k in "汉固外混"))
    lost = [w for w, in db.execute("select word from grade where entry is null")]
    print(f"没对上的 {len(lost)} 词：" + "、".join(sorted(set(lost))))


if __name__ == "__main__":
    main()
