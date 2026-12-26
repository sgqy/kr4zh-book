# SPDX-License-Identifier: MIT
"""反查编译实际用到的 TeX Live 宏包，更新 docker/packages.txt 时用。

在装有全量 TeX Live 的容器里跑：
    python3 -I tools/tex_packages.py /tmp/*.fls > docker/packages.txt
.fls 由 lualatex -recorder 生成，里面是编译时打开过的每个文件。.fls 要写在容器自己的目录里，
写到从 Windows 挂进来的目录会丢换行。
"""
import re
import sys

ROOT = "/usr/local/texlive/2026"
# .fls 里看不到的：引擎本体、路径库、格式文件的原料、安装时必需的配置
ALWAYS = {"luahbtex", "kpathsea", "tex-ini-files", "latex", "latexconfig",
          "l3kernel", "unicode-data", "hyphen-base", "cm", "latex-fonts", "lm",
          "babel", "firstaid", "pdftex",  # 编 lualatex 格式文件要用
          "metapost", "charissil"}        # luamplib 和 luaotfload 自己找文件，不进 .fls

owner, cur, mode = {}, None, False
for line in open(ROOT + "/tlpkg/texlive.tlpdb", encoding="utf-8"):
    line = line.rstrip("\n")
    if line.startswith("name "):
        cur, mode = line[5:], False
    elif re.match(r"(run|bin)files ", line):
        mode = True
    elif mode and line.startswith(" "):
        owner[line.strip().split(" ")[0].replace("RELOC/", "texmf-dist/")] = cur
    else:
        mode = False

need, unknown = set(ALWAYS), set()
for name in sys.argv[1:]:
    for line in open(name, encoding="utf-8", errors="replace"):
        m = re.match(r"INPUT (%s/)?(texmf-dist/.*)" % ROOT, line.strip().replace("/./", "/"))
        if m:
            pkg = owner.get(m.group(2))
            (need if pkg else unknown).add(pkg or m.group(2))
# 最后两个由安装程序自己装，不用写进清单
need = {p.split(".x86_64")[0] for p in need} - {"luatex", "texlive.infra"}
print("\n".join(sorted(need)))
for u in sorted(unknown):
    print("找不到所属宏包：", u, file=sys.stderr)
