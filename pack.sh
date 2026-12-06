#!/bin/sh
# 用法: ./pack.sh <Image 路径> <输出 zip 名>
# 依据：规格 §8.3
set -eu
IMG=${1:?need Image}
OUT=${2:?need out.zip}
[ -f "$IMG" ] || { echo "missing $IMG"; exit 1; }

rm -rf build_pkg && mkdir -p build_pkg
cp -a anykernel3/. build_pkg/
cp "$IMG" build_pkg/Image
chmod 755 build_pkg/anykernel.sh

cd build_pkg
rm -f "../$OUT"
zip -r9 "../$OUT" . -x '*.git*' >/dev/null
cd ..
rm -rf build_pkg
echo "built $OUT"
sha256sum "$OUT"
