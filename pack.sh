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

# M8-0：anykernel.sh 必须真正刷内核——必须先 source AK3 核心库，再调 split_boot 和 flash_boot。
# 2026-12-07 教训：这个文件是手写出来的，先后漏了 dump_boot/write_boot，又漏了 source ak3-core.sh，Young 连刷三次都不生效。
# 从 2026-12-07 15:35 起，anykernel.sh 改为直接用官方模板（osm0sis/AnyKernel3 的 anykernel.sh）只改设备值：
# kernel.string、device.name1/2、BLOCK=boot、IS_SLOT_DEVICE=auto，删掉 maguro 示例改 ramdisk 段，末尾追加 K3 的 service.d 代码。
# 以后不要手改这个文件，要改就重新从官方模板生成。缺了下面三行任意一行就停。
# 2026-12-07 15:36 追加：BLOCK 必须是小写 boot（大写 BOOT 在 AK3 里走不到 boot 分区名列表，三星分区全是小写 boot_a/boot_b）；
# IS_SLOT_DEVICE 必须是 auto（=1 时认不出当前槽就直接报 "Unable to determine active slot" 中止；auto 认不出也不中止，改走 boot 名查找）。
# 2026-12-07 15:48 追加：S23 Ultra 的 boot 里没有 ramdisk（RAMDISK_SZ=0，ramdisk 在 init_boot），
# 必须用 split_boot/flash_boot（只拆/只刷，不解包不重打包 ramdisk）；用 dump_boot/write_boot 会报 "No ramdisk found to unpack" 中止。
grep -q "^BLOCK=boot;" anykernel.sh || { echo "FAIL: anykernel.sh 里 BLOCK 不是小写 boot，三星上找不到 BOOT 分区"; exit 1; }
grep -q "^IS_SLOT_DEVICE=auto;" anykernel.sh || { echo "FAIL: anykernel.sh 里 IS_SLOT_DEVICE 不是 auto，认不出槽就直接中止"; exit 1; }
grep -q "tools/ak3-core.sh" anykernel.sh || { echo "FAIL: anykernel.sh 里没有 source tools/ak3-core.sh，split_boot/flash_boot 会报 not found"; exit 1; }
grep -q "^split_boot;" anykernel.sh || { echo "FAIL: anykernel.sh 里没有 split_boot，boot 里没 ramdisk 时 dump_boot 会报 No ramdisk 中止"; exit 1; }
grep -q "^flash_boot;" anykernel.sh || { echo "FAIL: anykernel.sh 里没有 flash_boot，boot 里没 ramdisk 时 write_boot 会报 No ramdisk 中止"; exit 1; }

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
