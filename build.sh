#!/bin/bash
# SM918B (SM8550 / dm3q) SUSFS 内核编译脚本
# 依据：SM8550-SUSFS 内核编译规格 §2-§9
# 只编 SUSFS，不编 KernelSU / SukiSU；root 由 SukiSU LKM 修补 init_boot 提供。
#
# 用法（两条路共用同一个脚本）：
#   GitHub Actions:  CI=true JOBS=$(nproc) ./build.sh
#   本地小机器：     WORKDIR=$PWD/work-local ALLOW_LOW_MEM=1 JOBS=2 ./build.sh
#                    本地先加 swap 再编，OOM 就停下记日志，不要硬扛。
# 本脚本不等人输入：内存不足时直接失败退出，不会卡在 read 等 yes。
#
# 已验证的关键值（见 VERIFIED_FACTS.md）：
#   内核 tag 5.15.189（分支 android13-5.15 的 HEAD 是 5.15.209，绝不能直接用分支）
#   DEFCONFIG=gki_defconfig，CLANG_VERSION=r450784e
#   SUSFS 在 GitLab：https://gitlab.com/simonpunk/susfs4ksu.git，分支 gki-android13-5.15
#   补丁：kernel_patches/50_add_susfs_in_gki-android13-5.15.patch
set -eu

ROOT="$(cd "$(dirname "$0")" && pwd)"
WORKDIR="${WORKDIR:-$ROOT/work}"
JOBS="${JOBS:-2}"
KERNEL_REPO="https://github.com/samsung-sm8550/kernel_samsung_sm8550-common"
KERNEL_TAG="5.15.189"
KERNEL_TAG_COMMIT="b1a4115e980ab9f47b2ad4290e8ffbc2ab4e95f7"
EXPECTED_DEFCONFIG="gki_defconfig"
EXPECTED_CLANG="r450784e"
SUSFS_REPO="https://gitlab.com/simonpunk/susfs4ksu.git"
SUSFS_BRANCH="gki-android13-5.15"
SUSFS_COMMIT="b6cd638ad7f6580bbd8772ce23c015137f4dc655"
SUSFS_PATCH="kernel_patches/50_add_susfs_in_gki-android13-5.15.patch"
DEFCONFIG="${DEFCONFIG:-$EXPECTED_DEFCONFIG}"

mkdir -p "$WORKDIR"
cd "$WORKDIR"

echo "== 环境 =="
nproc; free -h; df -h .
MEM_GB=$(free -g | awk '/^Mem:/{print $2}')
if [ "${CI:-}" != "true" ] && [ "$MEM_GB" -lt 16 ] && [ "${ALLOW_LOW_MEM:-}" != "1" ]; then
  echo "FAIL: 内存 ${MEM_GB}GiB，低于规格推荐的 16GiB。"
  echo "本地要继续请先加 swap，并用 ALLOW_LOW_MEM=1 JOBS=2 ./build.sh，且接受链接可能 OOM。"
  exit 1
fi
if [ "${CI:-}" = "true" ]; then
  echo "CI 模式：不做交互确认，直接跑。"
fi
echo "JOBS=$JOBS WORKDIR=$WORKDIR"

# ---------- 1. 拉源码：用 tag，不用分支 HEAD（规格 §2.2，见 VERIFIED_FACTS.md） ----------
if [ ! -d kernel_sm8550 ]; then
  git clone --depth 1 --branch "$KERNEL_TAG" "$KERNEL_REPO" kernel_sm8550
fi
cd kernel_sm8550
echo "== 基线校验：必须是 5.15.189 =="
grep -E '^(VERSION|PATCHLEVEL|SUBLEVEL|EXTRAVERSION)' Makefile
SUBLEVEL=$(grep '^SUBLEVEL' Makefile | awk '{print $3}')
[ "$SUBLEVEL" = "189" ] || { echo "FAIL: SUBLEVEL 不是 189（实际 $SUBLEVEL），停止"; exit 1; }
git rev-parse HEAD | tee "$WORKDIR/kernel_commit.txt"

echo "== 仓库结构确认（规格 §2.3） =="
ls build.config.gki build.config.common build.config.constants
ls "arch/arm64/configs/$DEFCONFIG" || { echo "FAIL: 找不到 defconfig $DEFCONFIG"; exit 1; }
# DEFCONFIG / CLANG_VERSION 以 tag 上的文件为准，与期望值不一致就停下
ACTUAL_DEFCONFIG=$(grep '^DEFCONFIG=' build.config.gki | cut -d= -f2)
[ "$ACTUAL_DEFCONFIG" = "$EXPECTED_DEFCONFIG" ] || { echo "FAIL: DEFCONFIG 变了：期望 $EXPECTED_DEFCONFIG，实际 $ACTUAL_DEFCONFIG"; exit 1; }
ACTUAL_CLANG=$(grep '^CLANG_VERSION=' build.config.constants | cut -d= -f2)
[ "$ACTUAL_CLANG" = "$EXPECTED_CLANG" ] || { echo "FAIL: CLANG_VERSION 变了：期望 $EXPECTED_CLANG，实际 $ACTUAL_CLANG"; exit 1; }
echo "DEFCONFIG=$ACTUAL_DEFCONFIG CLANG_VERSION=$ACTUAL_CLANG"

# ---------- 2. 拉 SUSFS 补丁并核对（规格 §2.4 / §3.1） ----------
cd "$WORKDIR"
if [ ! -d susfs4ksu ]; then
  git clone --depth 1 --branch "$SUSFS_BRANCH" "$SUSFS_REPO" susfs4ksu
fi
cd susfs4ksu
git log -1 --format='%H %cd %s' | tee "$WORKDIR/susfs_version.txt"
git rev-parse HEAD | grep -q "^$SUSFS_COMMIT" || echo "警告：SUSFS 提交与记录 $SUSFS_COMMIT 不一致，以上面 git log 为准，继续前请核对"
[ -f "$SUSFS_PATCH" ] || { echo "FAIL: 找不到补丁 $SUSFS_PATCH"; exit 1; }
wc -l "$SUSFS_PATCH"
grep -E '^(\+\+\+|---) ' "$SUSFS_PATCH" | sed 's/^[+-]\{3\} //' | sort -u | tee "$WORKDIR/susfs_patch_files.txt"
cd "$WORKDIR/kernel_sm8550"

# ---------- 3. 工具链（规格 §2.5） ----------
# clang 由 workflow 负责拉好并把 CLANG_BIN 指到 clang-r450784e/bin；
# 本地跑时请先把同一版本 clang 放到 $CLANG_BIN 或 PATH 里。
export ARCH=arm64
export SUBARCH=arm64
export LLVM=1
export LLVM_IAS=1
if [ -n "${CLANG_BIN:-}" ]; then
  export PATH="$CLANG_BIN:$PATH"
fi
clang --version | head -1
ld.lld --version | head -1
command -v llvm-objcopy llvm-nm aarch64-linux-gnu-gcc || echo "警告：llvm-objcopy/llvm-nm/aarch64-linux-gnu-gcc 有缺失，继续前请补齐"

# ---------- 4. 打补丁（规格 §3.2），每版干净树重打（规格 §5.4） ----------
apply_patch() {
  git apply --check -v "$WORKDIR/susfs4ksu/$SUSFS_PATCH"
  git apply --stat "$WORKDIR/susfs4ksu/$SUSFS_PATCH" | tee "$WORKDIR/susfs_apply_stat.txt"
  git apply -v "$WORKDIR/susfs4ksu/$SUSFS_PATCH"
  REJ=$(find . -name '*.rej' -o -name '*.orig' | wc -l)
  [ "$REJ" = "0" ] || { echo "FAIL: 有 $REJ 个 .rej/.orig 残留"; exit 1; }
  echo "== SUSFS Kconfig 符号（打完补丁后，以 fs/Kconfig 为准） =="
  grep -n "config KSU_SUSFS" fs/Kconfig | tee "$WORKDIR/susfs_kconfig.txt" || echo "警告：fs/Kconfig 里没找到 config KSU_SUSFS，请核对补丁结构"
  grep -c "CONFIG_KSU_SUSFS" fs/Kconfig || true
}
reset_tree() {
  git clean -xdf
  git reset --hard HEAD
  git checkout -- arch/arm64/configs/"$DEFCONFIG" 2>/dev/null || true
  apply_patch
}
# 初始：把干净源码提交一次，方便每版 reset
git init -q 2>/dev/null || true
git add -A 2>/dev/null || true
git commit -qm "baseline 5.15.189" 2>/dev/null || true
apply_patch

# ---------- 5. 配置（规格 §3.4 / §4.1 / §7） ----------
CFG="arch/arm64/configs/$DEFCONFIG"
enable_susfs_base() {
  for s in KSU_SUSFS KSU_SUSFS_SUS_PATH KSU_SUSFS_SUS_MOUNT KSU_SUSFS_SUS_KSTAT \
           KSU_SUSFS_SUS_MAPS KSU_SUSFS_SUS_OVERLAYFS KSU_SUSFS_OPEN_REDIRECT \
           KSU_SUSFS_SUS_SU KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
           KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG KSU_SUSFS_SPOOF_UNAME; do
    ./scripts/config --file "$CFG" --enable "$s" || echo "跳过符号 $s（补丁里没有，以 fs/Kconfig 为准）"
  done
  ./scripts/config --file "$CFG" --disable KSU_SUSFS_ENABLE_LOG || true
}
enable_susfs_auto_mount() {
  for s in KSU_SUSFS_AUTO_ADD_SUS_KSU_DEFAULT_MOUNT KSU_SUSFS_AUTO_ADD_SUS_BIND_MOUNT KSU_SUSFS_AUTO_ADD_TRY_UMOUNT_FOR_BIND_MOUNT; do
    ./scripts/config --file "$CFG" --enable "$s" || echo "跳过符号 $s"
  done
}
apply_tuning_k2() {
  # 规格 §7 T0/T1：只改建议项，不改 HZ/抢占/BTI/SELinux/三星 SEC_*/KNOX_*，不改调度器不限频
  ./scripts/config --file "$CFG" --disable SLUB_DEBUG || true
  ./scripts/config --file "$CFG" --disable SCHED_DEBUG || true
  ./scripts/config --file "$CFG" --disable DEBUG_KERNEL || true
  ./scripts/config --file "$CFG" --enable IKCONFIG || true
  ./scripts/config --file "$CFG" --enable IKCONFIG_PROC || true
  ./scripts/config --file "$CFG" --disable MODULE_SIG_FORCE || true
  enable_susfs_auto_mount
}
set_version_string() {
  ./scripts/config --file "$CFG" --set-str LOCALVERSION "-android13"
  ./scripts/config --file "$CFG" --disable LOCALVERSION_AUTO
}
export KBUILD_BUILD_VERSION=1
export KBUILD_BUILD_TIMESTAMP="Mon Jan 5 06:08:27 UTC 2026"

build_one() {
  local tag="$1"
  echo "===== 编 $tag ====="
  make ARCH=arm64 O="out-$tag" "$DEFCONFIG" -j"$JOBS"
  echo "== $tag .config 检查 =="
  grep "CONFIG_KSU_SUSFS" "out-$tag/.config" || true
  grep -q "CONFIG_KSU=y" "out-$tag/.config" && { echo "FAIL: $tag 里出现了 CONFIG_KSU，违反只编 SUSFS 的约束"; exit 1; }
  make ARCH=arm64 O="out-$tag" -j"$JOBS" 2>&1 | tee "$WORKDIR/build-$tag.log"
  cp "out-$tag/.config" "$WORKDIR/config-$tag.txt"
  cp "out-$tag/arch/arm64/boot/Image" "$WORKDIR/Image-$tag"
  echo "== $tag 自检（规格 §9） =="
  file "$WORKDIR/Image-$tag"
  strings "$WORKDIR/Image-$tag" | grep -m3 -E '5\.15\.189'
  nm "out-$tag/vmlinux" | grep -i susfs | head -20
  if nm "out-$tag/vmlinux" | grep -qi ' ksu_handle_\| kernelsu_'; then echo "FAIL: $tag 编进了 KSU"; exit 1; fi
  nm "out-$tag/vmlinux" | grep -q 'susfs' || { echo "FAIL: $tag 无 SUSFS"; exit 1; }
  strings "$WORKDIR/Image-$tag" | grep -q '5.15.189-android13' || { echo "FAIL: $tag 版本串不对"; exit 1; }
  echo "OK: $tag 自检通过"
}

# K1：原包 + SUSFS
enable_susfs_base
set_version_string
build_one k1

# K2：干净树重打，再做调优
reset_tree
enable_susfs_base
set_version_string
apply_tuning_k2
build_one k2

# K3：干净树重打，与 K2 同配置，差异在打包时加 service.d 脚本
reset_tree
enable_susfs_base
set_version_string
apply_tuning_k2
build_one k3

# ---------- 6. 打包（规格 §8） ----------
cd "$WORKDIR"
if [ ! -d anykernel3 ]; then
  git clone --depth=1 https://github.com/osm0sis/AnyKernel3.git anykernel3
  (cd anykernel3 && rm -rf .git .github README.md)
fi
cp "$ROOT/anykernel.sh" anykernel3/anykernel.sh
# pack.sh 在仓库根目录，期望当前目录有 anykernel3/；用绝对路径调用
for tag in k1 k2 k3; do
  (cd "$WORKDIR" && ROOT="$ROOT" sh "$ROOT/pack.sh" "Image-$tag" "SM918B-SUSFS-K${tag#k}-5.15.189-android13.zip")
  if [ "$tag" = "k3" ]; then
    # K3 额外把开机脚本放进 zip 根目录，方便刷完取用（规格 §6）
    (cd "$WORKDIR" && zip -j "SM918B-SUSFS-K3-5.15.189-android13.zip" "$ROOT/service.d/susfs_uname_fixed.sh")
  fi
done

echo "== config 差异检查（规格 §1.3 第4条） =="
diff -u config-k1.txt config-k2.txt || true
diff -u config-k2.txt config-k3.txt || true
(cd "$WORKDIR" && sha256sum SM918B-SUSFS-K*.zip Image-k1 Image-k2 Image-k3 > SHA256SUMS)
echo "全部完成。产物在 $WORKDIR"
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*.txt "$WORKDIR"/build-*.log "$WORKDIR"/SHA256SUMS
