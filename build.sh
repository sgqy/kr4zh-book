#!/bin/sh
# SPDX-License-Identifier: MIT
# 编一课或一册，并打印版面检查结果。
#   ./build.sh vol1/l12.tex            编一课，屏幕彩色版
#   ./build.sh vol1/l12.tex print      印刷彩色版（CMYK）
#   ./build.sh vol1/l12.tex mono       单色版
#   ./build.sh vol1 nonc               可商用版，协议不许商用的材料换成网址。可以和 print、mono 连用
#   ./build.sh vol1                    编整册，就是 vol1/book.tex
#   ./build.sh -w vol1/l12.tex         监视源文件，一存盘就重编、重查
# 产物在 build/ 里，目录名由路径决定：vol1/l12.tex 对应 build/vol1-l12/，vol1/book.tex 对应 build/vol1/。
# 用别的 TeX 镜像：KR_IMAGE=镜像名 ./build.sh ...
set -eu
cd "$(dirname "$0")"
watch=0
if [ "${1:-}" = "-w" ]; then watch=1; shift; fi
[ $# -ge 1 ] || { sed -n '3,12p' "$0"; exit 2; }
src=${1%/}
[ -d "$src" ] && src=$src/book.tex
[ -f "$src" ] || { echo "没有这个文件：$src"; exit 2; }
shift
out=screen
nonc=
for a in "$@"; do
  case $a in
    screen|print|mono) out=$a ;;
    nonc) nonc=1 ;;
    *) echo "不认识的参数：$a"; exit 2 ;;
  esac
done
image=${KR_IMAGE:-kr4zh-book}
name=$(printf %s "${src%.tex}" | sed 's|/book$||; s|/|-|g')
[ "$out" = screen ] || name="$name-$out"
[ -z "$nonc" ] || name="$name-nonc"
root=$(pwd -W 2>/dev/null || pwd)
mkdir -p build/texmf-var "build/$name"

# 课文文件只有正文，单独编时在外面套一层文档
if grep -q '\\documentclass' "$src"; then
  body="\\input{/w/$src}"
else
  vol=$(printf %s "$src" | sed -n 's|^vol\([0-9]\)/.*|\1|p')
  body="\\documentclass{krbook}\\krvolume{${vol:-0}}\\begin{document}\\input{/w/$src}\\end{document}"
fi

run() {
  rc=0
  MSYS_NO_PATHCONV=1 docker run --rm --network none -v "$root:/w" -w "/w/build/$name" -e KR_DATE="$(date +%Y-%m-%d)" \
    -e max_print_line=1000 -e TEXINPUTS=/w:/w/tex//:/w/data//: -e LUAINPUTS=/w/tex//: -e TEXMFVAR=/w/build/texmf-var -e TEXMFCACHE=/w/build/texmf-var \
    --entrypoint lualatex "$image" -interaction=nonstopmode -halt-on-error -jobname="$name" \
    "\\PassOptionsToClass{$out${nonc:+,nonc}}{krbook}$body" > "build/$name/console.txt" 2>&1 || rc=$?
}

toc() { cat "build/$name/$name.toc" 2>/dev/null || true; }

compile() {
  # 有目录的文件要编到页码不再变，最多四遍
  for pass in 1 2 3 4; do
    before=$(toc)
    run
    # 几份文件同时编译时会抢同一个字体缓存目录，抢输的那份重跑一次就好
    if [ $rc -ne 0 ] && grep -q 'no writeable cache path' "build/$name/console.txt"; then sleep 2; run; fi
    if [ $rc -ne 0 ] || [ "$before" = "$(toc)" ]; then break; fi
  done
  log="build/$name/$name.log"
  bad=0
  if [ $rc -ne 0 ]; then
    if [ -f "$log" ]; then grep -a -A6 '^!' "$log" | head -30; else log="build/$name/console.txt"; tail -5 "$log"; fi
    if [ $rc -eq 137 ]; then echo "编译进程被系统杀掉，多半是内存不够：编一份要 4～6 GB，少开几份再试"; fi
    echo "编译失败，见 $log"
    return 1
  fi
  if grep -a -n 'Missing character\|^Overfull' "$log"; then bad=1; fi
  if grep -a '^KRCHECK' "$log"; then bad=1; fi
  grep -a '^KRSUMMARY' "$log" || bad=1
  grep -a '^KRREADINGS' "$log" || true
  echo "$(grep -a -o 'Output written on.*' "$log" | tail -1)"
  return $bad
}

if [ $watch = 0 ]; then compile; exit $?; fi
# 和编译开始的时刻比，不和结束的时刻比，编译途中存的盘才不会漏掉
stamp="build/$name/started"
rm -f "$stamp"
while :; do
  if [ ! -e "$stamp" ] || [ -n "$(find "$(dirname "$src")" front tex data -type f -newer "$stamp" | head -1)" ]; then
    touch "$stamp"
    date +%H:%M:%S
    compile || true
  fi
  sleep 1
done
