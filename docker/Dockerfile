# 《韩语DLC》的编译环境：TeX Live 2026 里用得到的宏包，加 4 个 Noto CJK 字体。
# 构建：docker build -t kr4zh-book docker
# 只支持 x86-64。换成 arm64 时，把下面的 x86_64-linux 改成 aarch64-linux。

FROM debian:13-slim AS build
# TeX Live 每天更新，锁定一天的快照，过几年重建也能得到同样的排版结果
ARG TL=https://texlive.info/tlnet-archive/2026/11/29/tlnet
ARG NOTO=https://raw.githubusercontent.com/notofonts/noto-cjk/f8d157532fbfaeda587e826d4cd5b21a49186f7c
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates perl wget
WORKDIR /x
COPY texlive.profile packages.txt fonts.txt ./

# 字体按 git blob 的 SHA-1 校验，值取自 GitHub 仓库
RUN set -eu; mkdir -p /out/share/fonts; \
    while read -r sha size path; do \
      f=/out/share/fonts/$(basename "$path"); \
      wget -nv -O "$f" "$NOTO/$path"; \
      got=$({ printf 'blob %s\0' "$size"; cat "$f"; } | sha1sum | cut -d' ' -f1); \
      [ "$got" = "$sha" ] || { echo "校验不符：$path"; exit 1; }; \
    done < fonts.txt

# --no-depends：依赖里有一套 39 MB 的日文字体，本书用不到。清单已经包含真正需要的包
RUN set -eu; T=/usr/local/texlive/2026; \
    wget -qO- "$TL/install-tl-unx.tar.gz" | tar xz --strip-components=1; \
    ./install-tl --repository "$TL" --profile texlive.profile; \
    $T/bin/x86_64-linux/tlmgr install --repository "$TL" --no-depends $(cat packages.txt); \
    mkdir -p /out/texlive/2026/bin/x86_64-linux; \
    cp -a $T/bin/x86_64-linux/luahbtex $T/bin/x86_64-linux/kpsewhich /out/texlive/2026/bin/x86_64-linux/; \
    ln -s luahbtex /out/texlive/2026/bin/x86_64-linux/lualatex; \
    cp -a $T/texmf-dist $T/texmf.cnf /out/texlive/2026/; \
    cd /out/texlive/2026/texmf-dist; \
    rm -rf doc source fonts/afm fonts/type1 fonts/vf fonts/enc fonts/map fonts/pk; \
    find fonts/tfm -mindepth 2 -maxdepth 2 ! -name cm ! -name latex-fonts -exec rm -rf {} +

FROM debian:13-slim
COPY --from=build /out/ /usr/local/
ENV PATH=/usr/local/texlive/2026/bin/x86_64-linux:/usr/local/bin:/usr/bin:/bin
# 镜像里没有 fontconfig，字体目录要直接告诉 TeX
ENV OSFONTDIR=/usr/local/share/fonts
# 语言表只留英文断词；文件索引直接生成；格式文件当场编出来。全程不需要 perl
RUN set -eu; T=/usr/local/texlive/2026; \
    index() { (cd "$1" && { echo '% ls-R -- filename database for kpathsea; do not change this line.'; ls -R .; } > ls-R); }; \
    mkdir -p $T/texmf-var/web2c/luahbtex $T/texmf-var/tex/generic/config; \
    printf 'english hyphen.tex\n=usenglish\n' > $T/texmf-var/tex/generic/config/language.dat; \
    printf 'return { ["english"] = { loader="hyphen.tex", lefthyphenmin=2, righthyphenmin=3, synonyms={"usenglish"}, patterns="", hyphenation="" } }\n' > $T/texmf-var/tex/generic/config/language.dat.lua; \
    index $T/texmf-dist; index $T/texmf-var; \
    cd /tmp; luahbtex -ini -interaction=nonstopmode -jobname=lualatex -progname=lualatex lualatex.ini > fmt.log 2>&1 || { tail -40 fmt.log; exit 1; }; \
    mv lualatex.fmt $T/texmf-var/web2c/luahbtex/; rm -f /tmp/*; \
    index $T/texmf-var
WORKDIR /w
