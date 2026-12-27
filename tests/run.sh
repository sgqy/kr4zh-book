#!/bin/sh
# SPDX-License-Identifier: MIT
# 检查程序的自测：反例里的每种错都要报出来，正例在三种输出和可商用版里都不能误报。
set -u
cd "$(dirname "$0")/.."
mkdir -p build
fail=0

if command -v uv > /dev/null; then py='uv run'; else py='pipx run'; fi
$py tools/check_text.py tests/text-bad/vol1/l12.tex > build/test-text.txt 2>&1 &
./build.sh tests/layout-bad.tex > build/test-bad.txt 2>&1 &
./build.sh tests/layout-good.tex screen > build/test-screen.txt 2>&1 &
wait
./build.sh tests/layout-good.tex print > build/test-print.txt 2>&1 &
./build.sh tests/layout-good.tex mono > build/test-mono.txt 2>&1 &
./build.sh tests/layout-good.tex nonc > build/test-nonc.txt 2>&1 &
wait

got=$(grep '^KRCHECK' build/test-bad.txt | cut -f2,3 | sed 's/第 \(.*\) 页/\1/' | sort -t"$(printf '\t')" -k2n | tr '\t\n' '  ')
want='折行 1 留白 2 超宽 3 孤题 4 边栏 5 超高 6 颜色 7 协议 8 '
if [ "$got" = "$want" ]; then echo '版面反例：8 种错都报出来了'; else echo "版面反例不符"; echo "  应为 $want"; echo "  实为 $got"; fail=1; fi
got=$(grep -o '第 [0-9]* 行.*才教 -고 싶다\|第 [0-9]* 行.*没有这个词尾' build/test-text.txt | sed 's/第 \([0-9]*\) 行.*/\1/' | tr '\n' ' ')
if [ "$got" = '6 8 ' ]; then echo '课文反例：没教过的语法都报出来了'; else echo '课文反例不符'; cat build/test-text.txt; fail=1; fi
for m in screen print mono nonc; do
  if grep -q '^KRSUMMARY' "build/test-$m.txt" && ! grep -q '^KRCHECK\|Overfull\|Missing' "build/test-$m.txt"; then
    echo "版面正例 $m：没有误报"
  else
    echo "版面正例 $m：有问题"; cat "build/test-$m.txt"; fail=1
  fi
done
# 正例里有两篇别人的作品，一篇不许商用，可商用版要把它换成网址
got=$(grep -h '^KRREADINGS' build/test-screen.txt build/test-nonc.txt | cut -f2,3 | tr '\t\n' '  ')
want='收录 2 换成网址 0 收录 1 换成网址 1 '
if [ "$got" = "$want" ]; then echo '可商用版：不许商用的一篇换成了网址'; else echo "可商用版不符"; echo "  应为 $want"; echo "  实为 $got"; fail=1; fi
exit $fail
