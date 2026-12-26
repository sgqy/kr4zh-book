"""估三册的页数、书脊厚度和新词密度。改下面的参数就能重算。

页面密度来自早期样张（B5，正文区 145 × 212 mm）。等第一册写完五课，用实际页数替换。

    python tools/budget.py
"""

RUBY_PAGE = 180      # 上方注汉字的课文，每页词节数
VOCAB_ROWS = 40      # 要讲解的生词，每页词数
VOCAB_COMPACT = 100  # 看汉字就懂的词，每页词数
SPINE = 0.05         # 上質 70K 纸，每页厚度 mm

WORDS = {"一": 1835, "二": 3855, "三": 4945}
READING = {"一": 15000, "二": 42000, "三": 58800}


def volume1():
    letters = 5 * 10                      # 发音 5 课，每课 10 页
    fixed = 25 * (2 + 2 + 1.3 + 1 + 1)    # 语法 2、词汇 2、汉字和发音 1.3、练习 1、例题 1
    reading = (READING["一"] - 25 * 120) / 190
    return letters + fixed + reading + 6  # 6 页是书名页、目录等


def volume23(name, intensive, intensive_page, grammar, grammar_page, guessable, extensive, extensive_page):
    words = WORDS[name] / 14
    unit = (1 + intensive / intensive_page + grammar / 14 * grammar_page
            + words * guessable / VOCAB_COMPACT + words * (1 - guessable) / VOCAB_ROWS
            + extensive / extensive_page + 2 + 1)
    return unit * 14 + 6


pages = {
    "一": volume1(),
    "二": volume23("二", 600, RUBY_PAGE, 134, 0.55, 0.40, 2400, 240),
    "三": volume23("三", 900, 230, 112, 0.50, 0.45, 3300, 250),
}
for name, n in pages.items():
    print(f"第{name}册：{n:.0f} 页，书脊 {n * SPINE:.1f} mm，改 A5 要 {n * 145 * 212 / (118 * 172):.0f} 页")
print(f"合计：{sum(pages.values()):.0f} 页")
for name in WORDS:
    rate = 100 * WORDS[name] / READING[name]
    print(f"第{name}册：新词占阅读量 {rate:.1f}%，扣掉能猜的（一半是汉字词，其中七成能猜）剩 {rate * 0.65:.1f}%")
for name in "二三":
    print(f"第{name}册泛读里的新词：{100 * WORDS[name] * 0.25 / (READING[name] * 0.8):.1f}%（精读和词表先消化四分之三）")
