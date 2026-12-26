#!/bin/sh
# 编一课或一册，并打印版面检查结果。
#   ./build.sh vol1/l12.tex            屏幕彩色版
#   ./build.sh vol1/l12.tex print      印刷彩色版（CMYK）
#   ./build.sh vol1/l12.tex mono       单色版
#   ./build.sh -w vol1/l12.tex         监视源文件，一存盘就重编、重查
# 用别的 TeX 镜像：KR_IMAGE=镜像名 ./build.sh ...
set -eu
cd "$(dirname "$0")"
watch=0
if [ "${1:-}" = "-w" ]; then watch=1; shift; fi
[ $# -ge 1 ] || { sed -n '2,8p' "$0"; exit 2; }
src=$1
out=${2:-screen}
image=${KR_IMAGE:-kr4zh-book}
name=$(basename "$src" .tex)
[ "$out" = screen ] || name="$name-$out"
root=$(pwd -W 2>/dev/null || pwd)
mkdir -p build/texmf-var "build/$name"

run() {
  rc=0
  MSYS_NO_PATHCONV=1 docker run --rm --network none -v "$root:/w" -w "/w/build/$name" \
    -e TEXINPUTS=/w/tex//:/w/data//: -e LUAINPUTS=/w/tex//: -e TEXMFVAR=/w/build/texmf-var -e TEXMFCACHE=/w/build/texmf-var \
    --entrypoint lualatex "$image" -interaction=nonstopmode -halt-on-error -jobname="$name" \
    "\\PassOptionsToClass{$out}{krbook}\\input{/w/$src}" > "build/$name/console.txt" 2>&1 || rc=$?
}

compile() {
  run
  # 几份文件同时编译时会抢同一个字体缓存目录，抢输的那份重跑一次就好
  if [ $rc -ne 0 ] && grep -q 'no writeable cache path' "build/$name/console.txt"; then sleep 2; run; fi
  log="build/$name/$name.log"
  bad=0
  if [ $rc -ne 0 ]; then
    if [ -f "$log" ]; then grep -a -A6 '^!' "$log" | head -30; else log="build/$name/console.txt"; tail -5 "$log"; fi
    echo "编译失败，见 $log"
    return 1
  fi
  if grep -a -n 'Missing character\|^Overfull' "$log"; then bad=1; fi
  if grep -a '^KRCHECK' "$log"; then bad=1; fi
  grep -a '^KRSUMMARY' "$log" || bad=1
  echo "$(grep -a -o 'Output written on.*' "$log" | tail -1)"
  return $bad
}

if [ $watch = 0 ]; then compile; exit $?; fi
# 和编译开始的时刻比，不和结束的时刻比，编译途中存的盘才不会漏掉
stamp="build/$name/started"
rm -f "$stamp"
while :; do
  if [ ! -e "$stamp" ] || [ -n "$(find "$src" tex data -type f -newer "$stamp" | head -1)" ]; then
    touch "$stamp"
    date +%H:%M:%S
    compile || true
  fi
  sleep 1
done
