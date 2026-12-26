#!/bin/sh
# 版面检查自测：反例里的每种错都要报出来，正例在三种输出下都不能误报。
set -u
cd "$(dirname "$0")/.."
mkdir -p build
fail=0

./build.sh tests/layout-bad.tex > build/test-bad.txt 2>&1 &
./build.sh tests/layout-good.tex screen > build/test-screen.txt 2>&1 &
wait
./build.sh tests/layout-good.tex print > build/test-print.txt 2>&1 &
./build.sh tests/layout-good.tex mono > build/test-mono.txt 2>&1 &
wait

got=$(grep '^KRCHECK' build/test-bad.txt | cut -f2,3 | sed 's/第 \(.*\) 页/\1/' | sort -t"$(printf '\t')" -k2n | tr '\t\n' '  ')
want='折行 1 留白 2 超宽 3 孤题 4 边栏 5 超高 6 颜色 7 '
if [ "$got" = "$want" ]; then echo '反例：7 种错都报出来了'; else echo "反例不符"; echo "  应为 $want"; echo "  实为 $got"; fail=1; fi
for m in screen print mono; do
  if grep -q '^KRSUMMARY' "build/test-$m.txt" && ! grep -q '^KRCHECK\|Overfull\|Missing' "build/test-$m.txt"; then
    echo "正例 $m：没有误报"
  else
    echo "正例 $m：有问题"; cat "build/test-$m.txt"; fail=1
  fi
done
exit $fail
