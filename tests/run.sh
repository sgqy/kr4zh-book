#!/bin/sh
# SPDX-License-Identifier: MIT
# 检查程序的自测：反例里的每种错都要报出来，正例在两种输出里都不能误报。
set -u
cd "$(dirname "$0")/.."
mkdir -p build
fail=0

if command -v uv > /dev/null; then py='uv run'; else py='pipx run'; fi
$py tools/check_text.py tests/text-bad/vol1/l12.tex > build/test-text.txt 2>&1 &
./build.sh tests/layout-bad.tex print > build/test-bad.txt 2>&1 &
./build.sh tests/layout-good.tex screen > build/test-screen.txt 2>&1 &
./build.sh tests/layout-good.tex print > build/test-print.txt 2>&1 &
./build.sh tests/homograph.tex > build/test-homograph.txt 2>&1 &
wait

got=$(grep '^KRCHECK' build/test-bad.txt | cut -f2,3 | sed 's/第 \(.*\) 页/\1/' | sort -t"$(printf '\t')" -k2n | tr '\t\n' '  ')
want='折行 1 留白 2 超宽 3 孤题 4 边栏 5 超高 6 颜色 7 协议 8 重复 9 重复 10 颜色 11 '
if [ "$got" = "$want" ]; then echo '版面反例：9 种错都报出来了'; else echo "版面反例不符"; echo "  应为 $want"; echo "  实为 $got"; fail=1; fi
got=$(grep -o '第 [0-9]* 行.*才教 -고 싶다\|第 [0-9]* 行.*没有这个词尾' build/test-text.txt | sed 's/第 \([0-9]*\) 行.*/\1/' | tr '\n' ' ')
if [ "$got" = '6 8 ' ]; then echo '课文反例：没教过的语法都报出来了'; else echo '课文反例不符'; cat build/test-text.txt; fail=1; fi
if grep -q '有同形词，要写明汉字：양성' build/test-homograph.txt; then echo '同形词反例：没写明汉字，编译停下'; else echo '同形词反例不符'; cat build/test-homograph.txt; fail=1; fi
for m in screen print; do
  if grep -q '^KRSUMMARY' "build/test-$m.txt" && ! grep -q '^KRCHECK\|Overfull\|Missing\|krbook\.lua:' "build/test-$m.txt"; then
    echo "版面正例 $m：没有误报"
  else
    echo "版面正例 $m：有问题"; cat "build/test-$m.txt"; fail=1
  fi
done
exit $fail
