#!/bin/sh
# 用法: ./pack.sh <Image 路径> <输出 zip 名>
# 依据：规格 §8.3；M8：打包后验包，失败即退出
set -eu
IMG=${1:?need Image}
OUT=${2:?need out.zip}
[ -f "$IMG" ] || { echo "missing $IMG"; exit 1; }

# M8-1：Image 必须是 ARM64 内核镜像，不是空文件、不是文本
file "$IMG" | grep -qi "ARM aarch64\|Linux kernel ARM64" || { echo "FAIL: $IMG 不是 ARM64 内核镜像：$(file "$IMG")"; exit 1; }
[ -s "$IMG" ] || { echo "FAIL: $IMG 是空文件"; exit 1; }

# M8-0：anykernel.sh 必须真正刷内核——必须调 dump_boot 和 write_boot。
# 2026-12-07 教训：缺了这两行，AK3 只打印 Done! 但不写 boot 分区，刷完重启还是旧内核；四项校验只验文件存在，查不出这个问题。
grep -q "dump_boot" anykernel.sh || { echo "FAIL: anykernel.sh 里没有 dump_boot，刷机不会写 boot 分区"; exit 1; }
grep -q "write_boot" anykernel.sh || { echo "FAIL: anykernel.sh 里没有 write_boot，刷机不会写 boot 分区"; exit 1; }

rm -rf build_pkg && mkdir -p build_pkg
cp -a anykernel3/. build_pkg/
cp "$IMG" build_pkg/Image
chmod 755 build_pkg/anykernel.sh

cd build_pkg
rm -f "../$OUT"
zip -r9 "../$OUT" . -x '*.git*' >/dev/null
cd ..
rm -rf build_pkg

# M8-2：验 zip 内容：必须有 anykernel.sh、META-INF/update-binary、Image
unzip -l "$OUT" | grep -q "anykernel.sh" || { echo "FAIL: $OUT 里没有 anykernel.sh"; exit 1; }
unzip -l "$OUT" | grep -q "META-INF/com/google/android/update-binary" || { echo "FAIL: $OUT 里没有 META-INF/com/google/android/update-binary"; exit 1; }
unzip -l "$OUT" | grep -q "Image" || { echo "FAIL: $OUT 里没有 Image"; exit 1; }
# M8-3：验 zip 完整性
unzip -t "$OUT" >/dev/null || { echo "FAIL: $OUT 损坏"; exit 1; }
echo "built $OUT"
sha256sum "$OUT"
