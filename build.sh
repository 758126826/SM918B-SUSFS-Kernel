#!/bin/bash
# SM918B (SM8550 / dm3q) SUSFS 内核编译脚本 — 方案 A（2026-12-07 改写）
# 依据：SM8550-SUSFS 内核编译规格 §2-§9，见 VERSION_COMPARE_2026-12-07.md 的决定
#
# 方案 A：内核里编进 SukiSU builtin 驱动 + SUSFS（不再是旧的“SUSFS-only、不编 KSU”）。
#   驱动：SukiSU-Nova builtin-new 分支，提交 5a3ec4145059ed2c4f22c70a16a28a616e104c33（2026-11-15，更名日）
#   为什么用 builtin-new 而不用旧的 builtin（4bec532）：旧 builtin 是 SukiSU Ultra 时代的驱动，
#   编出的驱动报 30007，与 SukiSU Nova v3.0.0-r1 管理器（35058）的 UAPI 不一致，管理器刷机后报红条警告；
#   builtin-new 是更名日（2026-11-15）为 Nova v3.0.0 准备的新 builtin 驱动（与 builtin 分叉，147 个文件重构，
#   新的 extension/downstream/UAPI 结构，Makefile 回退版本号从 13000 提到 41000），与 Nova v3.0.0 管理器同代。
#   builtin-new 已内置 PR #1072 的修复（sucompat.c 里已有 DEFINE_STATIC_KEY_TRUE），所以 build.sh 里 PR #1072
#   改为“驱动里已有就跳过，没有才打”，否则 git apply --check 会因上下文不匹配而失败。
#   为什么不用 main/HEAD：HEAD 的 kernel/Kconfig 里没有 CONFIG_KSU_SUSFS，10_enable 补丁打不上（10 个文件失败）；
#   builtin 分支自带完整的 KSU_SUSFS 菜单，符号与 susfs4ksu v2.4.0 完全一致，PR #1072 在它上面干净打上。
#   41100 没找到固定提交（见 VERSION_COMPARE 第 1 节），不要伪造。
#
# 用法（一次只编一个版本，workflow 用 matrix 分两个 job 跑）：
#   GitHub Actions:  CI=true JOBS=4 KERNEL_VERSION=209 ./build.sh
#   GitHub Actions:  CI=true JOBS=4 KERNEL_VERSION=189 ./build.sh
#   本地小机器：     WORKDIR=$PWD/work-local ALLOW_LOW_MEM=1 JOBS=2 KERNEL_VERSION=209 ./build.sh
# 本脚本不等人输入：内存不足时直接失败退出，不会卡在 read 等 yes。
#
# 已验证的关键值（见 VERIFIED_FACTS.md）：
#   189：tag 5.15.189，提交 b1a4115e980ab9f47b2ad4290e8ffbc2ab4e95f7；50_add 补丁用 189 适配版
#        patches/50_add_susfs_in_gki-android13-5.15-189.patch（M4 已修，见 work/RUN3_FIX_2026-12-07.md）
#   209：分支 android13-5.15 HEAD，提交 29d38a6a77fd7a938289204e4f106cd372dbc7ea；50_add 补丁原版通过；
#        另打 patches/fix-change_curseg-209.patch（Run #3 的 f2fs 编译错误，三星 209 树自身的合并错误）
#   DEFCONFIG=gki_defconfig，CLANG_VERSION（内核树声明）=r450784e；实际工具链可用 clang-r547379（clang 20.0.0）
#   SUSFS 在 GitLab：https://gitlab.com/simonpunk/susfs4ksu.git，分支 gki-android13-5.15，提交 b6cd638
#   补丁：kernel_patches/50_add_susfs_in_gki-android13-5.15.patch；PR #1072 在 patches/1072-sucompat-static-key.patch
set -eu

ROOT="$(cd "$(dirname "$0")" && pwd)"
WORKDIR="${WORKDIR:-$ROOT/work}"
JOBS="${JOBS:-2}"
KERNEL_VERSION="${KERNEL_VERSION:-209}"
KERNEL_REPO="https://github.com/samsung-sm8550/kernel_samsung_sm8550-common"
EXPECTED_DEFCONFIG="gki_defconfig"
EXPECTED_CLANG="r450784e"
SUSFS_REPO="https://gitlab.com/simonpunk/susfs4ksu.git"
SUSFS_BRANCH="gki-android13-5.15"
SUSFS_COMMIT="b6cd638ad7f6580bbd8772ce23c015137f4dc655"
SUSFS_PATCH="kernel_patches/50_add_susfs_in_gki-android13-5.15.patch"
SUKISU_REPO="https://github.com/SukiSU-Nova/SukiSU-Nova.git"
SUKISU_BRANCH="builtin-new"
SUKISU_COMMIT="5a3ec4145059ed2c4f22c70a16a28a616e104c33"
# KernelPatch（K2P 用，2026-12-07）：SukiSU 专用 KP 分支，只用 main HEAD（ABI v2，和 builtin-new
# 驱动的桥对得上）。0.14.0 tag 是 ABI v1，对不上驱动，用了管理器仍显示不支持，所以不用 tag；
# 也不要用 0.14.0 的 patch_linux 资产（它嵌 1 字节 kpimg、永远 exit 0，是假成功）。
# 下面 KP_COMMIT 是 2026-12-07 查到的 main HEAD（1c5b608），写在这里备查；实际构建时克隆
# main HEAD（--depth 1），并核对 supercall.h 里 SUKISU_KPM_ABI_VERSION 必须是 2，
# 如果上游以后改了 ABI，构建会明确失败，而不是悄悄打出一个对不上的 kpimg。
KP_REPO="https://github.com/SukiSU-Nova/SukiSU_KernelPatch_patch.git"
KP_COMMIT="1c5b608916357ac86a94cc736e235db1fac4a29d"
PR1072_PATCH="$ROOT/patches/1072-sucompat-static-key.patch"
# Run #3 修复（见 work/RUN3_FIX_2026-12-07.md）：
#   189 适配补丁：原版 50_add 补丁的 8 个 hunk 按 189 树的三星上下文改过，其余 127 个 hunk 与原版完全一致
SUSFS_PATCH_189="$ROOT/patches/50_add_susfs_in_gki-android13-5.15-189.patch"
#   209 修复补丁：只改 fs/f2fs/segment.c 两行（去掉三星 SEC 函数里多余的第三个参数 true），只对 209 生效
FIX209_PATCH="$ROOT/patches/fix-change_curseg-209.patch"
# Run #5/#6 修复（2026-12-07）：209 的 drivers/hid/hid-multitouch.c:457 有个从来没用过的变量
#   struct hid_report_enum *rep_enum，-Werror 下报未使用变量而失败。删掉这行声明即可，
#   那个变量在 mt_get_feature 里一次都没用过，删了功能不变；上游新版本也是删掉的。
FIX209_HID_PATCH="$ROOT/patches/fix-hid-multitouch-rep_enum-209.patch"
# Run #4 修复（见 work/RUN4_FIX_2026-12-07.md）：
#   SUSFS 日志宏缺失补丁：susfs4ksu v2.4.0 的 fs/susfs.c 里，#else 分支（CONFIG_KSU_SUSFS_ENABLE_LOG 关时）
#   只把 SUSFS_LOGI / SUSFS_LOGE 定义成空操作，漏了 SUSFS_LOGI_RL / SUSFS_LOGE_RL；
#   但第 82、153 行调用了 SUSFS_LOGI_RL，-Werror 下编译报未声明而失败。补丁把这两个宏也补成空操作。
#   189/209/227 都用同一个 susfs.c，所以同一个补丁三条线通用。
FIX_SUSFS_LOG_PATCH="$ROOT/patches/fix-susfs-logi-rl.patch"
DEFCONFIG="${DEFCONFIG:-$EXPECTED_DEFCONFIG}"

case "$KERNEL_VERSION" in
  189) EXPECTED_SUBLEVEL=189; KERNEL_REF="5.15.189"; KERNEL_REF_COMMIT="b1a4115e980ab9f47b2ad4290e8ffbc2ab4e95f7" ;;
  209) EXPECTED_SUBLEVEL=209; KERNEL_REF="android13-5.15"; KERNEL_REF_COMMIT="29d38a6a77fd7a938289204e4f106cd372dbc7ea" ;;
  *) echo "FAIL: KERNEL_VERSION 只能是 189 或 209（实际 $KERNEL_VERSION）"; exit 1 ;;
esac
VER_TAG="5.15.$KERNEL_VERSION"
SRC_DIR="kernel_sm8550-$KERNEL_VERSION"

mkdir -p "$WORKDIR"
cd "$WORKDIR"

echo "== 环境：编 5.15.$KERNEL_VERSION，方案 A（builtin-new 5a3ec41 + SUSFS v2.4.0） =="
nproc; free -h; df -h .
MEM_GB=$(free -g | awk '/^Mem:/{print $2}')
if [ "${CI:-}" != "true" ] && [ "$MEM_GB" -lt 16 ] && [ "${ALLOW_LOW_MEM:-}" != "1" ]; then
  echo "FAIL: 内存 ${MEM_GB}GiB，低于规格推荐的 16GiB。"
  echo "本地要继续请先加 swap，并用 ALLOW_LOW_MEM=1 JOBS=2 ./build.sh，且接受链接可能 OOM。"
  exit 1
fi
echo "JOBS=$JOBS WORKDIR=$WORKDIR KERNEL_VERSION=$KERNEL_VERSION"

# ---------- 1. 拉源码：189 用 tag，209 用分支 HEAD 提交（规格 §2.2） ----------
if [ ! -d "$SRC_DIR" ]; then
  git clone --depth 1 --branch "$KERNEL_REF" "$KERNEL_REPO" "$SRC_DIR"
fi
cd "$SRC_DIR"
echo "== 基线校验：必须是 5.15.$KERNEL_VERSION =="
grep -E '^(VERSION|PATCHLEVEL|SUBLEVEL|EXTRAVERSION)' Makefile
SUBLEVEL=$(grep '^SUBLEVEL' Makefile | awk '{print $3}')
[ "$SUBLEVEL" = "$EXPECTED_SUBLEVEL" ] || { echo "FAIL: SUBLEVEL 不是 $EXPECTED_SUBLEVEL（实际 $SUBLEVEL），停止"; exit 1; }
git rev-parse HEAD | tee "$WORKDIR/kernel_commit-$KERNEL_VERSION.txt"
git rev-parse HEAD | grep -q "^${KERNEL_REF_COMMIT:0:8}" || echo "警告：内核提交与记录 $KERNEL_REF_COMMIT 不一致，以上面 git log 为准"

echo "== 仓库结构确认（规格 §2.3） =="
ls build.config.gki build.config.common build.config.constants
ls "arch/arm64/configs/$DEFCONFIG" || { echo "FAIL: 找不到 defconfig $DEFCONFIG"; exit 1; }
ACTUAL_DEFCONFIG=$(grep '^DEFCONFIG=' build.config.gki | cut -d= -f2)
[ "$ACTUAL_DEFCONFIG" = "$EXPECTED_DEFCONFIG" ] || { echo "FAIL: DEFCONFIG 变了：期望 $EXPECTED_DEFCONFIG，实际 $ACTUAL_DEFCONFIG"; exit 1; }
ACTUAL_CLANG=$(grep '^CLANG_VERSION=' build.config.constants | cut -d= -f2)
[ "$ACTUAL_CLANG" = "$EXPECTED_CLANG" ] || { echo "FAIL: CLANG_VERSION 变了：期望 $EXPECTED_CLANG，实际 $ACTUAL_CLANG"; exit 1; }
echo "DEFCONFIG=$ACTUAL_DEFCONFIG CLANG_VERSION（内核树声明）=$ACTUAL_CLANG"

# ---------- 2. 拉 SukiSU builtin 驱动（方案 A，不跑 setup.sh：它要去已死的 zako 镜像拉代码） ----------
cd "$WORKDIR"
if [ ! -d sukisu-nova ]; then
  git clone --depth 1 --branch "$SUKISU_BRANCH" "$SUKISU_REPO" sukisu-nova
fi
cd sukisu-nova
git rev-parse HEAD | tee "$WORKDIR/sukisu_commit.txt"
git rev-parse HEAD | grep -q "^${SUKISU_COMMIT:0:8}" || { echo "FAIL: SukiSU builtin 提交不是 $SUKISU_COMMIT"; exit 1; }
grep -q "config KSU_SUSFS" kernel/Kconfig || { echo "FAIL: builtin 驱动的 kernel/Kconfig 里没有 KSU_SUSFS，驱动不对，停止"; exit 1; }
grep -q "config KSU_SUSFS_SUS_MAP$" kernel/Kconfig || { echo "FAIL: 驱动里没有 SUS_MAP 符号（应为 SUS_MAP，不是 SUS_MAPS），停止"; exit 1; }
echo "SukiSU builtin 驱动核对通过：有 KSU_SUSFS 菜单"

# ---------- 3. 拉 SUSFS 补丁并核对（规格 §2.4 / §3.1） ----------
cd "$WORKDIR"
if [ ! -d susfs4ksu ]; then
  git clone --depth 1 --branch "$SUSFS_BRANCH" "$SUSFS_REPO" susfs4ksu
fi
cd susfs4ksu
git log -1 --format='%H %cd %s' | tee "$WORKDIR/susfs_version.txt"
git rev-parse HEAD | grep -q "^$SUSFS_COMMIT" || echo "警告：SUSFS 提交与记录 $SUSFS_COMMIT 不一致，以上面 git log 为准，继续前请核对"
[ -f "$SUSFS_PATCH" ] || { echo "FAIL: 找不到补丁 $SUSFS_PATCH"; exit 1; }
[ -f kernel_patches/fs/susfs.c ] && [ -f kernel_patches/include/linux/susfs.h ] && [ -f kernel_patches/include/linux/susfs_def.h ] \
  || { echo "FAIL: susfs.c / susfs.h / susfs_def.h 有缺失"; exit 1; }
grep -q 'SUSFS_VERSION "v2.4.0"' kernel_patches/include/linux/susfs.h || echo "警告：SUSFS 版本不是 v2.4.0，以 susfs.h 为准"
wc -l "$SUSFS_PATCH"
grep -E '^(\+\+\+|---) ' "$SUSFS_PATCH" | sed 's/^[+-]\{3\} //' | sort -u | tee "$WORKDIR/susfs_patch_files.txt"
[ -f "$PR1072_PATCH" ] || { echo "FAIL: 找不到 PR #1072 补丁 $PR1072_PATCH"; exit 1; }

# ---------- 4. 工具链（规格 §2.5） ----------
# clang 由 workflow 负责拉好并把 CLANG_BIN 指到 clang bin 目录；
# 本地跑时请先把 clang-r547379（clang 20.0.0）放到 $CLANG_BIN 或 PATH 里。
# 注意：AOSP HEAD 已没有 clang-r450784e，内核树声明的 r450784e 只作核对用，实际用 r547379。
export ARCH=arm64
export SUBARCH=arm64
export LLVM=1
export LLVM_IAS=1
if [ -n "${CLANG_BIN:-}" ]; then
  export PATH="$CLANG_BIN:$PATH"
fi
clang --version | head -1 | tee "$WORKDIR/clang_version.txt"
ld.lld --version | head -1
command -v llvm-objcopy llvm-nm aarch64-linux-gnu-gcc || echo "警告：llvm-objcopy/llvm-nm/aarch64-linux-gnu-gcc 有缺失，继续前请补齐"

cd "$WORKDIR/$SRC_DIR"

# ---------- 5. 集成驱动 + 打补丁（顺序不能乱，见 VERSION_COMPARE 第 5 节） ----------
integrate_sukisu() {
  echo "== 集成 SukiSU builtin 驱动 =="
  [ -d drivers ] || { echo "FAIL: 内核树里没有 drivers/ 目录，集成方式不对，停止"; exit 1; }
  [ -f drivers/Makefile ] && [ -f drivers/Kconfig ] || { echo "FAIL: drivers/Makefile 或 drivers/Kconfig 缺失，停止"; exit 1; }
  rm -rf drivers/kernelsu
  cp -a "$WORKDIR/sukisu-nova/kernel" drivers/kernelsu
  grep -q "kernelsu" drivers/Makefile || printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> drivers/Makefile
  grep -q "drivers/kernelsu/Kconfig" drivers/Kconfig || sed -i '/endmenu/i\source "drivers/kernelsu/Kconfig"' drivers/Kconfig
  grep -q "source \"drivers/kernelsu/Kconfig\"" drivers/Kconfig || { echo "FAIL: drivers/Kconfig 没接上 kernelsu/Kconfig"; exit 1; }
  echo "驱动已集成到 drivers/kernelsu"
}
copy_susfs_files() {
  echo "== 复制 susfs.c / susfs.h / susfs_def.h 进内核树 =="
  cp "$WORKDIR/susfs4ksu/kernel_patches/fs/susfs.c" fs/susfs.c
  cp "$WORKDIR/susfs4ksu/kernel_patches/include/linux/susfs.h" include/linux/susfs.h
  cp "$WORKDIR/susfs4ksu/kernel_patches/include/linux/susfs_def.h" include/linux/susfs_def.h
  [ -f fs/susfs.c ] && [ -f include/linux/susfs.h ] && [ -f include/linux/susfs_def.h ] || { echo "FAIL: 复制 susfs 文件失败"; exit 1; }
}
apply_patch() {
  # 选补丁：189 用 189 适配版（M4 已修），209 用原版（见 work/RUN3_FIX_2026-12-07.md）
  local susfs_patch
  if [ "$KERNEL_VERSION" = "189" ]; then
    susfs_patch="$SUSFS_PATCH_189"
    [ -f "$susfs_patch" ] || { echo "FAIL: 找不到 189 适配补丁 $susfs_patch"; exit 1; }
  else
    susfs_patch="$WORKDIR/susfs4ksu/$SUSFS_PATCH"
  fi
  echo "== 打 50_add SUSFS 补丁（$KERNEL_VERSION 用 $susfs_patch） =="
  git apply --check -v "$susfs_patch" || { echo "FAIL: 50_add 补丁 git apply --check 没过，停止"; exit 1; }
  git apply --stat "$susfs_patch" | tee "$WORKDIR/susfs_apply_stat-$KERNEL_VERSION.txt"
  git apply -v "$susfs_patch"
  if [ "$KERNEL_VERSION" = "209" ]; then
    echo "== 打 209 change_curseg 修复补丁（Run #3 的 f2fs 编译错误） =="
    [ -f "$FIX209_PATCH" ] || { echo "FAIL: 找不到 209 修复补丁 $FIX209_PATCH"; exit 1; }
    git apply --check -v "$FIX209_PATCH" || { echo "FAIL: change_curseg 修复补丁打不上，停止"; exit 1; }
    git apply -v "$FIX209_PATCH"
    echo "== 打 209 hid-multitouch 修复补丁（Run #5/#6：rep_enum 未使用变量，-Werror） =="
    [ -f "$FIX209_HID_PATCH" ] || { echo "FAIL: 找不到 209 hid 修复补丁 $FIX209_HID_PATCH"; exit 1; }
    git apply --check -v "$FIX209_HID_PATCH" || { echo "FAIL: hid-multitouch 修复补丁打不上，停止"; exit 1; }
    git apply -v "$FIX209_HID_PATCH"
    # 自检修法（Run #7 教训）：原来 grep 整文件，文件里 1577 行还有另一个同名声明，
    # 那个是正常在用的（1584-1585 行用它），所以整文件 grep 永远会找到、误判失败。
    # 只查 mt_get_feature 这个函数体（454-457 行那处），里面不该再有 rep_enum。
    sed -n '/^static void mt_get_feature/,/^}/p' drivers/hid/hid-multitouch.c | grep -q "rep_enum" && { echo "FAIL: hid 修复补丁打完后 mt_get_feature 里 rep_enum 还在"; exit 1; }
  fi
  echo "== 打 SUSFS 日志宏补丁（Run #4：SUSFS_LOGI_RL 未声明） =="
  [ -f "$FIX_SUSFS_LOG_PATCH" ] || { echo "FAIL: 找不到 SUSFS 日志补丁 $FIX_SUSFS_LOG_PATCH"; exit 1; }
  git apply --check -v "$FIX_SUSFS_LOG_PATCH" || { echo "FAIL: SUSFS 日志补丁打不上，停止"; exit 1; }
  git apply -v "$FIX_SUSFS_LOG_PATCH"
  grep -q "#define SUSFS_LOGI_RL(fmt, ...)" fs/susfs.c || { echo "FAIL: SUSFS 日志补丁打完后 fs/susfs.c 里没有 SUSFS_LOGI_RL 定义"; exit 1; }
  grep -q "#define SUSFS_LOGE_RL(fmt, ...)" fs/susfs.c || { echo "FAIL: SUSFS 日志补丁打完后 fs/susfs.c 里没有 SUSFS_LOGE_RL 定义"; exit 1; }
  echo "== 打 PR #1072 补丁（su_compat 静态键，修复 #1071） =="
  # 2026-12-07 K2：builtin-new 已内置此修复（sucompat.c 里 #ifdef CONFIG_KSU_SUSFS 下已有
  # DEFINE_STATIC_KEY_TRUE(ksu_su_compat_enabled)，且 sucompat.h 里根本没有 extern 声明——
  # SUSFS 补丁后的 fs 文件里自己声明），直接打补丁会因上下文不匹配而失败（已在本地 git apply --check 验证过，
  # sucompat.c 和 sucompat.h 两处都 patch does not apply）。所以先检测：驱动里已有就跳过，没有才打；
  # 跳过时只断言 .c 里有静态键定义，不再断言 .h 里的 extern（新驱动的 .h 里没有它）。
  # 打完必须 grep 断言，不能只信退出码。
  if grep -q "DEFINE_STATIC_KEY_TRUE(ksu_su_compat_enabled)" drivers/kernelsu/feature/sucompat.c; then
    echo "驱动已内置 PR #1072 修复（builtin-new），跳过补丁"
  else
    # Run #4 的教训：旧写法在 drivers/kernelsu 子目录里跑 git apply，补丁路径是 a/kernel/feature/...，
    # 子目录里根本没有 kernel/ 这一层，git apply 只报 "Skipped patch"、退出码还是 0，--check 会误判为通过。
    # 新写法从内核树根跑：-p2 把 a/kernel/ 两层都去掉（剩 feature/sucompat.c），
    # --directory=drivers/kernelsu 再把它接到 drivers/kernelsu/ 下面，路径正好对上。
    git apply --check -v --directory=drivers/kernelsu -p2 "$PR1072_PATCH" || { echo "FAIL: PR #1072 补丁在 builtin 驱动上打不上，停止"; exit 1; }
    git apply -v --directory=drivers/kernelsu -p2 "$PR1072_PATCH"
    grep -q "DEFINE_STATIC_KEY_TRUE(ksu_su_compat_enabled)" drivers/kernelsu/feature/sucompat.c || { echo "FAIL: PR #1072 打完后 sucompat.c 里没有 DEFINE_STATIC_KEY_TRUE(ksu_su_compat_enabled)，补丁被跳过了，停止"; exit 1; }
    grep -q "extern struct static_key_true ksu_su_compat_enabled;" drivers/kernelsu/feature/sucompat.h || { echo "FAIL: PR #1072 打完后 sucompat.h 里没有 static_key_true 声明，补丁被跳过了，停止"; exit 1; }
  fi
  REJ=$(find . -name '*.rej' -o -name '*.orig' | wc -l)
  [ "$REJ" = "0" ] || { echo "FAIL: 有 $REJ 个 .rej/.orig 残留"; exit 1; }
  echo "== 内嵌配置修复（2026-12-07 验过：三星 kernel/Makefile 把 config_data 写死成树里旧的 gki_defconfig-stock，/proc/config.gz 永远是 5.15.153/clang 14.0.7、没有 KSU；改回上游做法，用真实 .config） =="
  grep -qF '$(obj)/config_data: arch/arm64/configs/gki_defconfig-stock FORCE' kernel/Makefile || { echo "FAIL: kernel/Makefile 里没找到要改的 config_data 规则"; exit 1; }
  sed -i 's|arch/arm64/configs/gki_defconfig-stock|$(KCONFIG_CONFIG)|' kernel/Makefile
  grep -qF '$(obj)/config_data: $(KCONFIG_CONFIG) FORCE' kernel/Makefile || { echo "FAIL: config_data 规则没改回 KCONFIG_CONFIG"; exit 1; }
  echo "config_data 已改回真实 .config"
  echo "== SUSFS Kconfig 符号（以驱动 kernel/Kconfig 为准） =="
  grep -n "config KSU_SUSFS" drivers/kernelsu/Kconfig | tee "$WORKDIR/susfs_kconfig-$KERNEL_VERSION.txt"
}
reset_tree() {
  git clean -xdf
  git reset --hard HEAD
  git checkout -- "arch/arm64/configs/$DEFCONFIG" 2>/dev/null || true
  integrate_sukisu
  copy_susfs_files
  apply_patch
}
# 初始：把干净源码提交一次，方便每版 reset
git init -q 2>/dev/null || true
git add -A 2>/dev/null || true
git commit -qm "baseline $VER_TAG" 2>/dev/null || true
integrate_sukisu
copy_susfs_files
apply_patch

# ---------- 6. 配置（规格 §3.4 / §4.1 / §7，符号表以 builtin + susfs4ksu v2.4.0 为准，M2） ----------
CFG="arch/arm64/configs/$DEFCONFIG"
enable_susfs_base() {
  # 真实符号（11 个）：SUS_MAP 不是 SUS_MAPS；没有 SUS_OVERLAYFS / SUS_SU / AUTO_ADD_*（M2）
  ./scripts/config --file "$CFG" --enable KSU || { echo "FAIL: 开不了 CONFIG_KSU"; exit 1; }
  for s in KSU_SUSFS KSU_SUSFS_SUS_PATH KSU_SUSFS_SUS_MOUNT KSU_SUSFS_SUS_KSTAT \
           KSU_SUSFS_SPOOF_UNAME KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
           KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG KSU_SUSFS_OPEN_REDIRECT \
           KSU_SUSFS_SUS_MAP KSU_SUSFS_PRIORITY_UID_FILTER; do
    ./scripts/config --file "$CFG" --enable "$s" || { echo "FAIL: 开不了符号 $s（驱动/补丁里没有），停止"; exit 1; }
  done
  ./scripts/config --file "$CFG" --disable KSU_SUSFS_ENABLE_LOG || true
  # M5：K1 也关 MODULE_SIG_FORCE，否则 SukiSU LKM 加载失败、root 起不来
  ./scripts/config --file "$CFG" --disable MODULE_SIG_FORCE || true
}
apply_tuning_k2() {
  # 规格 §7 + 用户 2026-12-07 00:36 要求：省电只做白名单里的项。
  # 关调试日志/调试开销，空闲少唤醒；不动 HZ、抢占、BTI、SELinux、governor、限频；PSI 留着。
  # 不动三星：CONFIG_SEC_* / CONFIG_SAMSUNG_* / CONFIG_KNOX_* 一个都不碰（由 guard_samsung_config 机器验）。
  # 不动三星应用依赖的唤醒、验证、同步通道，不制造重试循环；常用功能（电话/短信/微信/相机/指纹/支付/定位/通知）优先于省电。
  ./scripts/config --file "$CFG" --disable SLUB_DEBUG || true
  ./scripts/config --file "$CFG" --disable SCHED_DEBUG || true
  ./scripts/config --file "$CFG" --disable DEBUG_KERNEL || true
  ./scripts/config --file "$CFG" --enable IKCONFIG || true
  ./scripts/config --file "$CFG" --enable IKCONFIG_PROC || true
  ./scripts/config --file "$CFG" --enable NO_HZ_IDLE || true
  ./scripts/config --file "$CFG" --enable WQ_POWER_EFFICIENT_DEFAULT || true
  # 用户 2026-12-07 16:22 要求：加 KPM 支持（Kalama 有 SUKI-SUSFS-KPM 版）。
  # CONFIG_KPM 依赖 KSU && 64BIT，select KALLSYMS/KALLSYMS_ALL（基线里这两项本来就是 y）。
  # 注意：只开 KPM 功能开关，不等于自带隐藏效果；要藏 SELinux 检测还得另外有对应的 KPM 模块。
  ./scripts/config --file "$CFG" --enable KPM || { echo "FAIL: 开不了 CONFIG_KPM"; exit 1; }
}
apply_tuning_k2d() {
  # K2D（驱动版，2026-12-07）：只开 KPM，不做任何省电改动。
  # Run #30 教训：K2 关 SLUB_DEBUG/SCHED_DEBUG 改了 slab 与调度函数的 ABI，
  # 导致 418 处 CRC 不符 / 176 个原厂模块加载不了；DEBUG_KERNEL 也没关掉。
  # 所以 K2D 不动 SLUB_DEBUG、SCHED_DEBUG、DEBUG_KERNEL、WQ_POWER_EFFICIENT_DEFAULT
  # 或任何其他省电项，只换新驱动 + KPM。
  # CONFIG_KPM 依赖 KSU && 64BIT，select KALLSYMS/KALLSYMS_ALL（基线里这两项本来就是 y）。
  # 注意：只开 KPM 功能开关，不等于自带隐藏效果；要藏 SELinux 检测还得另外有对应的 KPM 模块。
  ./scripts/config --file "$CFG" --enable KPM || { echo "FAIL: 开不了 CONFIG_KPM"; exit 1; }
}
apply_tuning_k2k() {
  # K2K（去 Knox 版，2026-12-07）：K2D + 删 Knox，不做其他改动。
  # 先调 apply_tuning_k2d()（只开 KPM），再关 Knox 清单项。
  # Knox 清单研究结果（2026-12-07，实测）：SM8550 5.15 内核里没有任何 Knox Kconfig 项。
  #   - 基线 configs/k1-209-baseline.config（6896 行）里 "knox" 出现 0 次（大小写不敏感）。
  #   - 内核树里没有任何 Kconfig 文件提到 knox，没有任何文件以 knox 命名，
  #     没有任何 CONFIG_KNOX_* 符号被定义（全树 grep Kconfig* 证实）。
  #   - Kalama 旧内核里的 KNOX_NCM=y 在本树里不存在（KNOX_NCM 的 Kconfig 和驱动都不在 5.15.209 树里）。
  #   - TIMA/RKP/DEFEX 也没有 Kconfig 项——它们在 TrustZone/TEE（安全世界）里实现，不在 Linux 内核配置里。
  #   结论：Knox 在本内核里不是 Kconfig 功能。用户已 root、eFuse 已熔断，Knox 在 TrustZone 层面已失效，
  #   内核配置里没有可删的 Knox 项。下面 KNOX_DISABLE_LIST 为空是故意的——
  #   不是漏了，是实测证明没有。K2K 因此与 K2D 配置完全相同（只多 KPM + 驱动换代符号），
  #   守卫仍会校验这一点。
  #   注意：基线里仅有的三星项 SEC_MM、BINDER_MONITOR、FREECESS 不是 Knox（分别是内存管理诊断、
  #   Binder 事务监控、冻结进程唤醒），不在“删 Knox”范围内，一律不动（KALAMA_CHECK 教训：
  #   动三星配置可能导致应用反复重试验证、反复唤醒，反而更耗电）。
  apply_tuning_k2d
  KNOX_DISABLE_LIST=""
  for k in $KNOX_DISABLE_LIST; do
    ./scripts/config --file "$CFG" --disable "$k" || { echo "FAIL: 关不了 $k"; exit 1; }
  done
  [ -z "$KNOX_DISABLE_LIST" ] && echo "K2K：内核里无 Knox Kconfig 项可删（已实测），Knox 已由 eFuse 在 TrustZone 层面禁用"
}
apply_tuning_k2e() {
  # K2E（省电版，2026-12-07）：K2D + A 档省电两项，只加已验证安全的两项，不做其他改动。
  # 先调 apply_tuning_k2d()（只开 KPM），再做两件事：
  #   (1) 开 CONFIG_WQ_POWER_EFFICIENT_DEFAULT：基线未设置。Kconfig 原文“measurably lower power usage”；
  #       K2（Run #30）里开过，418 处 CRC 不符全部来自 SLUB/SCHED_DEBUG，与它无关；不改 struct、不改导出符号。
  #       出处：mslezak S23 内核 Beta v1.2、Kirisakura、StormBreaker 功能列表。
  #   (2) 关 CONFIG_EDAC：基线为 y。出处：Kirisakura（“disable edac (following google on the pixel kernels)”）。
  #       实测原厂 366 个 .ko 里没有任何一个引用 edac_ 符号，关了不会坏模块加载。
  #       诚实说明：手机 SoC 无 ECC 内存，EDAC 基本闲置，省电几乎可忽略，列入只因安全。
  # 不动 SLUB_DEBUG、SCHED_DEBUG、DEBUG_KERNEL 或任何其他省电项；不动三星配置。
  # Run #30 教训：关 SLUB_DEBUG/SCHED_DEBUG 改了 ABI，418 处 CRC 不符 / 176 个模块加载不了。
  apply_tuning_k2d
  ./scripts/config --file "$CFG" --enable WQ_POWER_EFFICIENT_DEFAULT || { echo "FAIL: 开不了 CONFIG_WQ_POWER_EFFICIENT_DEFAULT"; exit 1; }
  ./scripts/config --file "$CFG" --disable EDAC || { echo "FAIL: 关不了 CONFIG_EDAC"; exit 1; }
}
apply_tuning_k2s() {
  # K2S（隐藏版，2026-12-07）：K2D + SELinux seqno 隐藏修复，只改一处，不做其他改动。
  # 先调 apply_tuning_k2d()（只开 KPM），再在 SUSFS 补丁打好的 security/selinux/selinuxfs.c 里，
  # susfs_sel_write_access() 函数内、susfs_security_compute_av_user(...) 之后、scnprintf 之前，
  # 加一行 avd.seqno = 1;（伪造 seqno）。
  # 根本原因（研究报告 SELINUX_HIDE_FIX_2026-12-07.md）：
  #   - SUSFS 的 susfs_sel_write_access 算出 access 决策后，直接把真实的 avd.seqno 写进回答；
  #     SukiSU 加规则后真实的 latest_granting = 2，而干净机只加载一次策略是 1，春秋靠这个发现。
  #   - SukiSU 驱动里改成 1 的代码（selinux_hide.c 第 171 行 avd_seqno = 1），
  #     在 CONFIG_KSU_SUSFS=y 时根本没跑（驱动走 #ifdef CONFIG_KSU_SUSFS 分支，不装 fops 劫持）。
  # 为什么是 1 不是 0：干净机开机加载一次策略，latest_granting = 1（services.c 第 2265 行）；
  #   0 是 avd_init 里 policy == NULL 时的默认值，代表“无策略”，填 0 反而可疑。
  #   SukiSU 驱动自己的改写也是 1，和这里一致。
  # 时序：SUSFS 补丁在第 5 节（apply_patch）就打好了，apply_tuning_k2s 在 case 分支里跑，
  #   此时 security/selinux/selinuxfs.c 里已有 susfs_sel_write_access；sed 在编译（build_one）之前执行。
  # 不动 SLUB_DEBUG、SCHED_DEBUG、DEBUG_KERNEL 或任何省电项；不动三星配置；不动其他 SELinux 代码。
  # 只改一个写入用户态缓冲区的 u32 值，不改 struct 布局、不删导出符号，CRC 对照应保持 0 不符（编后实跑验证）。
  apply_tuning_k2d
  local selinuxfs="security/selinux/selinuxfs.c"
  [ -f "$selinuxfs" ] || { echo "FAIL: 找不到 $selinuxfs（SUSFS 补丁没打好？），停止"; exit 1; }
  # 锚点必须唯一（susfs_security_compute_av_user 调用只在 susfs_sel_write_access 里出现一次），
  # 否则 sed 会在多处插入，停止。
  anchor_count=$(grep -P -c '^\tsusfs_security_compute_av_user\(state, ssid, tsid, tclass, &avd\);$' "$selinuxfs" || true)
  [ "$anchor_count" = "1" ] || { echo "FAIL: $selinuxfs 里锚点出现 $anchor_count 次（期望 1 次），停止"; exit 1; }
  # 幂等检查：还没打过才打（树是每次新打补丁的，正常不会重复，但防万一）。
  grep -q 'avd\.seqno = 1; /\* K2S' "$selinuxfs" && { echo "FAIL: $selinuxfs 里已有 K2S seqno 修复，重复打补丁，停止"; exit 1; }
  sed -i '/^\tsusfs_security_compute_av_user(state, ssid, tsid, tclass, &avd);$/a\
\tavd.seqno = 1; /* K2S: spoof seqno to 1 (clean boot latest_granting=1; SukiSU rules make it 2) */' "$selinuxfs" || { echo "FAIL: sed 插入 avd.seqno = 1 失败，停止"; exit 1; }
  grep -q 'avd\.seqno = 1; /\* K2S' "$selinuxfs" || { echo "FAIL: sed 打完后 $selinuxfs 里找不到 K2S seqno 修复行，停止"; exit 1; }
  echo "K2S：已在 $selinuxfs 的 susfs_sel_write_access 里加 avd.seqno = 1（伪造 seqno 隐藏）"
}
apply_tuning_k2es() {
  # K2ES（省电隐藏版，2026-12-07）：K2E + SELinux seqno 隐藏修复 = K2D + 省电两项 + seqno 修复。
  # 先调 apply_tuning_k2e()（开 KPM + 开 WQ_POWER_EFFICIENT_DEFAULT + 关 EDAC），
  # 再做 K2S 的 sed（在 selinuxfs.c 的 susfs_sel_write_access 里加 avd.seqno = 1，含 K2S 的四道检查）。
  # 两部分都已单独验证过（K2E：Run #33 在编；K2S：Run #34 在编），这里只是合起来，不做其他改动。
  # 不动 SLUB_DEBUG、SCHED_DEBUG、DEBUG_KERNEL 或任何其他项；不动三星配置。
  apply_tuning_k2e
  local selinuxfs="security/selinux/selinuxfs.c"
  [ -f "$selinuxfs" ] || { echo "FAIL: 找不到 $selinuxfs（SUSFS 补丁没打好？），停止"; exit 1; }
  # 锚点必须唯一（susfs_security_compute_av_user 调用只在 susfs_sel_write_access 里出现一次），
  # 否则 sed 会在多处插入，停止。
  anchor_count=$(grep -P -c '^\tsusfs_security_compute_av_user\(state, ssid, tsid, tclass, &avd\);$' "$selinuxfs" || true)
  [ "$anchor_count" = "1" ] || { echo "FAIL: $selinuxfs 里锚点出现 $anchor_count 次（期望 1 次），停止"; exit 1; }
  # 幂等检查：还没打过才打（树是每次新打补丁的，正常不会重复，但防万一）。
  grep -q 'avd\.seqno = 1; /\* K2S' "$selinuxfs" && { echo "FAIL: $selinuxfs 里已有 K2S seqno 修复，重复打补丁，停止"; exit 1; }
  sed -i '/^\tsusfs_security_compute_av_user(state, ssid, tsid, tclass, &avd);$/a\
\tavd.seqno = 1; /* K2S: spoof seqno to 1 (clean boot latest_granting=1; SukiSU rules make it 2) */' "$selinuxfs" || { echo "FAIL: sed 插入 avd.seqno = 1 失败，停止"; exit 1; }
  grep -q 'avd\.seqno = 1; /\* K2S' "$selinuxfs" || { echo "FAIL: sed 打完后 $selinuxfs 里找不到 K2S seqno 修复行，停止"; exit 1; }
  echo "K2ES：省电两项 + seqno 修复都已加上（WQ_POWER_EFFICIENT_DEFAULT=y、EDAC 已关、avd.seqno = 1）"
}
apply_tuning_k2esp() {
  # K2ESP（三合一版，2026-12-07）：K2ES + KernelPatch = K2D + 省电两项 + seqno 修复 + KP 打包。
  # 先调 apply_tuning_k2es()（开 KPM + 开 WQ_POWER_EFFICIENT_DEFAULT + 关 EDAC + sed 加 avd.seqno = 1），
  # KP 是编完后用 patch_kp() 打进 Image 的二进制补丁（见 k2esp 分支），不在调优里做。
  # 三部分都已单独验证过（K2E/K2S/K2ES/K2P），这里只是合起来，不做其他改动。
  # 不动 SLUB_DEBUG、SCHED_DEBUG、DEBUG_KERNEL 或任何其他项；不动三星配置。
  apply_tuning_k2es
  echo "K2ESP：省电两项 + seqno 修复都已加上（WQ_POWER_EFFICIENT_DEFAULT=y、EDAC 已关、avd.seqno = 1）；KP 在编完后打（见 patch_kp）"
}
apply_tuning_k2es_knox() {
  # K2ES-Knox（去三星安全版，2026-12-08，用户要求）：K2ES + 关掉三个三星安全相关配置。
  # 先调 apply_tuning_k2es()（开 KPM + 开 WQ_POWER_EFFICIENT_DEFAULT + 关 EDAC + sed 加 avd.seqno = 1），
  # 再关 SEC_MM、SAMSUNG_BINDER_MONITOR、SAMSUNG_FREECESS 三项，每项失败都 exit 1。
  # 背景：用户坚持要删 Knox，指出 XDA 上 Edgars 的 189 内核删了 Knox/安全软件冗余组件，
  # 要求把这个做法用到 209 上。5.15 内核里没有 CONFIG_KNOX_* 项可删（K2K 已实测），
  # 这三项是基线里仅有的三星安全相关配置：
  #   - SEC_MM：三星内存管理诊断模块（mm/sec_mm，三态，依赖 DMA_SHARED_BUFFER）
  #   - SAMSUNG_BINDER_MONITOR：Binder 事务监控（drivers/staging/android）
  #   - SAMSUNG_FREECESS：冻结进程收到信号时解冻（drivers/staging/android）
  # 风险提示（之前把它们标“不动”就是因为这个）：关掉可能改 struct/删导出符号，
  # 导致原厂 .ko 的 CRC 对不上、模块加载不了。必须走完整验证（特别是 CRC 0 不符）；
  # 如果 CRC 失败，包不能发，要如实汇报。Kconfig 实测：三项均无子选项，
  # 也没有任何其他符号 select/depends on 它们，关掉只应改这三行配置本身。
  apply_tuning_k2es
  for k in SEC_MM SAMSUNG_BINDER_MONITOR SAMSUNG_FREECESS; do
    ./scripts/config --file "$CFG" --disable "$k" || { echo "FAIL: 关不了 CONFIG_$k"; exit 1; }
  done
  # Young 明确：不关 AUDIT（CONFIG_AUDITSYSCALL 保持 y，省电微乎其微，丢 SELinux 日志不值）。
  # 2026-12-08 之前版本这里关过 AUDIT，已按最终方案删掉；守卫里也要求 AUDITSYSCALL=y。
  # TEO 空闲调度器已删（2026-12-08 晚）：K2ES-Knox 第一版关掉 MENU 只留 TEO，结果手机
  # 三星 logo 后闪一下重启（无限重启），NoBoeffla 测试包排除 Boeffla 后仍重启，
  # 排除法锁定 TEO 为最大嫌疑。修复版恢复 MENU 为默认（TEO 仍编进内核但不用），
  # 其余 9 项（三星三项、MMC、Boeffla、Fsync）全部保留。
  # 驱动级省电工作队列（第 8 项）：只改 drivers/mmc/core/core.c 第 73 行一处，
  # system_freezable_wq → system_freezable_power_efficient_wq（mmc detect/rescan 周期性 work）。
  # 其他 21 个文件不动（Young 逐个查过：要么已用省电队列、要么无 workqueue、要么换了也没用）。
  apply_mmc_pwq
  # Boeffla 唤醒锁屏蔽（第 9 项，保守版）+ Fsync 开关（第 10 项，默认开），见下面两个 helper。
  apply_boeffla_wl_blocker
  apply_fsync_switch
  echo "K2ES-Knox：K2ES 全部内容 + 已关 SEC_MM、SAMSUNG_BINDER_MONITOR、SAMSUNG_FREECESS（去三星安全版）+ mmc 省电队列 + Boeffla（保守名单）+ Fsync 开关（默认开）；MENU 恢复默认（TEO 已删，2026-12-08 晚无限重启修复）；AUDIT 保持开"
}
# mmc 省电队列（第 8 项）：只改 drivers/mmc/core/core.c 里 mmc_schedule_delayed_work 一处。
apply_mmc_pwq() {
  local f="drivers/mmc/core/core.c"
  grep -q "return queue_delayed_work(system_freezable_wq, work, delay);" "$f" || { echo "FAIL: $f 里找不到 system_freezable_wq 那一行（209 树变了？），停止"; exit 1; }
  grep -q "system_freezable_power_efficient_wq" "$f" && { echo "FAIL: $f 里已有省电队列改动，重复打补丁，停止"; exit 1; }
  sed -i 's/return queue_delayed_work(system_freezable_wq, work, delay);/return queue_delayed_work(system_freezable_power_efficient_wq, work, delay); \/* K2ES-Knox: mmc detect\/rescan use power-efficient wq *\//' "$f" || { echo "FAIL: mmc core.c 换省电队列失败，停止"; exit 1; }
  grep -q "system_freezable_power_efficient_wq" "$f" || { echo "FAIL: mmc core.c 换完后找不到省电队列，停止"; exit 1; }
  echo "mmc 省电队列：drivers/mmc/core/core.c 已换成 system_freezable_power_efficient_wq"
}
# Boeffla 唤醒锁屏蔽（第 9 项，保守版，clean-room 实现，按公开的 Boeffla 行为写，不照抄任何仓库文件）：
# 新建 drivers/base/power/boeffla_wl_blocker.{c,h}，wakeup.c 里在 wakeup_source_report_event() 开头拦截，
# Makefile + kernel/power/Kconfig 加 CONFIG_BOEFFLA_WL_BLOCKER，配置里打开。
# 默认名单保守：v2（2026-12-09）起加 qcom_rx_wakelock，放最前面；
# 只留 qcom_rx_wakelock、wlan_pno_wl、grip_wake_lock、898000.qcom,qup_uart；
# 不屏蔽 wlan（屏蔽了收不到消息、WiFi 断连）。qcom_rx_wakelock 是高通 WiFi 接收唤醒锁，
# 多个内核称其为“最常见且安全”的屏蔽项；若 WiFi Calling 异常，可在运行时改回名单，不用重刷。
# 名单存在模块参数 wl_blocker_list 里，运行时可改（/sys/module/boeffla_wl_blocker/parameters/wl_blocker_list）。
apply_boeffla_wl_blocker() {
  local d="drivers/base/power"
  [ -f "$d/boeffla_wl_blocker.c" ] && { echo "FAIL: $d/boeffla_wl_blocker.c 已存在，重复打补丁，停止"; exit 1; }
  cat > "$d/boeffla_wl_blocker.h" <<'EOF_BOEFFLA_H'
/* SPDX-License-Identifier: GPL-2.0 */
#ifndef _BOEFFLA_WL_BLOCKER_H
#define _BOEFFLA_WL_BLOCKER_H

#ifdef CONFIG_BOEFFLA_WL_BLOCKER
bool boeffla_wl_blocker_should_block(const char *name);
#else
static inline bool boeffla_wl_blocker_should_block(const char *name)
{
	return false;
}
#endif

#endif /* _BOEFFLA_WL_BLOCKER_H */
EOF_BOEFFLA_H
  cat > "$d/boeffla_wl_blocker.c" <<'EOF_BOEFFLA_C'
// SPDX-License-Identifier: GPL-2.0
/*
 * Boeffla-style Wakelock Blocker (conservative port for SM-S918B 5.15.209).
 * Blocks wakelocks named in the blocklist from waking the CPU, so the
 * system can stay in deep sleep longer on standby.
 * Default list is conservative: qcom_rx_wakelock, wlan_pno_wl, grip_wake_lock
 * and 898000.qcom,qup_uart (v2 adds qcom_rx_wakelock at the front). It does
 * NOT block wlan (blocking it delays notifications and breaks WiFi).
 * The list is a module parameter and can be changed at runtime via
 * /sys/module/boeffla_wl_blocker/parameters/wl_blocker_list
 * (semicolon-separated names).
 */
#include <linux/module.h>
#include <linux/string.h>
#include "boeffla_wl_blocker.h"

static char *wl_blocker_list = "qcom_rx_wakelock;wlan_pno_wl;grip_wake_lock;898000.qcom,qup_uart";
module_param(wl_blocker_list, charp, 0644);
MODULE_PARM_DESC(wl_blocker_list, "Semicolon-separated wakelock names to block");

bool boeffla_wl_blocker_should_block(const char *name)
{
	const char *p;
	size_t namelen;

	if (!name || !wl_blocker_list || !*wl_blocker_list)
		return false;

	namelen = strlen(name);
	/* 空名字直接返回：否则 namelen=0 时 p += 0 不前进，strstr 每次返回同一位置，死循环（2026-12-08 晚修）。 */
	if (namelen == 0)
		return false;

	p = wl_blocker_list;
	while ((p = strstr(p, name)) != NULL) {
		if ((p == wl_blocker_list || p[-1] == ';') &&
		    (p[namelen] == ';' || p[namelen] == '\0'))
			return true;
		p += namelen;
	}
	return false;
}
EXPORT_SYMBOL_GPL(boeffla_wl_blocker_should_block);

MODULE_LICENSE("GPL v2");
MODULE_DESCRIPTION("Boeffla-style Wakelock Blocker (conservative list)");
MODULE_AUTHOR("Boeffla (andip71), ported for SM-S918B");
EOF_BOEFFLA_C
  # wakeup.c：在 wakeup_source_report_event() 开头拦截（所有 __pm_stay_awake /
  # pm_wakeup_ws_event 都走这里，是统一关口）。
  grep -q "boeffla_wl_blocker.h" "$d/wakeup.c" && { echo "FAIL: wakeup.c 里已有 Boeffla 引用，重复打补丁，停止"; exit 1; }
  sed -i '/#include "power.h"/a #include "boeffla_wl_blocker.h"' "$d/wakeup.c" || { echo "FAIL: wakeup.c 加 Boeffla 头文件失败，停止"; exit 1; }
  grep -q '#include "boeffla_wl_blocker.h"' "$d/wakeup.c" || { echo "FAIL: wakeup.c 加完后找不到 Boeffla 头文件引用，停止"; exit 1; }
  # 在 static void wakeup_source_report_event(struct wakeup_source *ws, bool hard) 的开括号后插入拦截。
  python3 - "$d/wakeup.c" <<'EOF_BOEFFLA_PY'
import sys
p = sys.argv[1]
s = open(p).read()
anchor = "static void wakeup_source_report_event(struct wakeup_source *ws, bool hard)\n{\n"
assert anchor in s, "wakeup_source_report_event anchor not found"
assert "boeffla_wl_blocker_should_block" not in s, "already patched"
inject = anchor + "\t/* K2ES-Knox Boeffla: drop events from blocked wakelocks. */\n#ifdef CONFIG_BOEFFLA_WL_BLOCKER\n\tif (boeffla_wl_blocker_should_block(ws->name))\n\t\treturn;\n#endif\n"
open(p, "w").write(s.replace(anchor, inject, 1))
print("wakeup.c Boeffla intercept added")
EOF_BOEFFLA_PY
  grep -q "boeffla_wl_blocker_should_block(ws->name)" "$d/wakeup.c" || { echo "FAIL: wakeup.c 里找不到 Boeffla 拦截，停止"; exit 1; }
  # Makefile：编进内核。
  grep -q "boeffla_wl_blocker" "$d/Makefile" && { echo "FAIL: Makefile 里已有 Boeffla 行，重复打补丁，停止"; exit 1; }
  printf '%s\n' 'obj-$(CONFIG_BOEFFLA_WL_BLOCKER)	+= boeffla_wl_blocker.o' >> "$d/Makefile" || { echo "FAIL: Makefile 加 Boeffla 行失败，停止"; exit 1; }
  # Kconfig：加 CONFIG_BOEFFLA_WL_BLOCKER（放在 PM_WAKELOCKS_GC 之后）。
  grep -q "BOEFFLA_WL_BLOCKER" kernel/power/Kconfig && { echo "FAIL: kernel/power/Kconfig 里已有 BOEFFLA_WL_BLOCKER，重复打补丁，停止"; exit 1; }
  python3 - kernel/power/Kconfig <<'EOF_BOEFFLA_KCFG'
import sys
p = sys.argv[1]
s = open(p).read()
anchor = "config PM_WAKELOCKS_GC\n"
assert anchor in s, "PM_WAKELOCKS_GC anchor not found"
# 在 PM_WAKELOCKS_GC 块结束处（下一个 config 之前）插入新项：找到该块后第一个 "\nconfig " 的位置
i = s.index(anchor)
j = s.index("\nconfig ", i + len(anchor))
block = '''config BOEFFLA_WL_BLOCKER
\tbool "Boeffla-style Wakelock Blocker"
\tdepends on PM_SLEEP
\tdefault n
\thelp
\t  Block wakelocks named in the blocklist from waking the system,
\t  so the CPU can stay in deep sleep longer on standby.
\t  The list is set via the wl_blocker_list module parameter.
\t  Default list is conservative (wlan_pno_wl, grip_wake_lock,
\t  898000.qcom,qup_uart); wlan and qcom_rx_wakelock are NOT
\t  blocked by default because that delays notifications.

'''
open(p, "w").write(s[:j+1] + block + s[j+1:])
print("Kconfig BOEFFLA_WL_BLOCKER added")
EOF_BOEFFLA_KCFG
  grep -q "config BOEFFLA_WL_BLOCKER" kernel/power/Kconfig || { echo "FAIL: Kconfig 里找不到 BOEFFLA_WL_BLOCKER，停止"; exit 1; }
  ./scripts/config --file "$CFG" --enable BOEFFLA_WL_BLOCKER || { echo "FAIL: 开不了 CONFIG_BOEFFLA_WL_BLOCKER"; exit 1; }
  echo "Boeffla 唤醒锁屏蔽：驱动已移植，默认名单 wlan_pno_wl;grip_wake_lock;898000.qcom,qup_uart（不含 wlan、qcom_rx_wakelock）"
}
# Fsync 开关（第 10 项，franciscofranco 式开关，默认开）：
# fs/sync.c 里加 fsync_enabled 模块参数（默认 true），关掉时 fsync/fdatasync/syncfs/
# sync_file_range 直接返回 0（写盘不用等闪存，快约 2 倍，但断电可能丢数据）。
# 默认必须是开的（安全），想提速的用户自己关。
apply_fsync_switch() {
  local f="fs/sync.c"
  grep -q "fsync_enabled" "$f" && { echo "FAIL: $f 里已有 fsync_enabled，重复打补丁，停止"; exit 1; }
  # 1) 加 #include <linux/module.h>（module_param 需要）。
  sed -i '/#include <linux\/linkage.h>/a #include <linux/module.h>' "$f" || { echo "FAIL: sync.c 加 module.h 失败，停止"; exit 1; }
  # 2) 在 VALID_FLAGS 定义后加开关。
  python3 - "$f" <<'EOF_FSYNC_PY'
import sys
p = sys.argv[1]
s = open(p).read()
anchor = "#define VALID_FLAGS (SYNC_FILE_RANGE_WAIT_BEFORE|SYNC_FILE_RANGE_WRITE| \\\n\t\t\tSYNC_FILE_RANGE_WAIT_AFTER)\n"
assert anchor in s, "VALID_FLAGS anchor not found"
inject = anchor + """
/* K2ES-Knox Fsync switch (default ON = safe, normal writeback).
 * When off, fsync/fdatasync/syncfs/sync_file_range return 0 at once
 * (writes ~2x faster, but data in memory can be lost on power loss).
 * Toggle at runtime: /sys/module/sync/parameters/fsync_enabled (bool).
 * fsync code itself is built-in, the parameter lives under /sys/module/kernel/parameters
 * if the file is built-in; the value is what matters, not the path. */
static bool fsync_enabled = true;
module_param(fsync_enabled, bool, 0644);
MODULE_PARM_DESC(fsync_enabled, "If false, fsync calls return 0 without writing to storage");
"""
open(p, "w").write(s.replace(anchor, inject, 1))
# 3) do_fsync() 开头：关了就直接返回 0。
# 注意：内核用 -Wdeclaration-after-statement，所有声明必须在语句之前。
# do_fsync 有两个声明（struct fd f 和 int ret），都要移到 if 检查之前。
anchor2 = "static int do_fsync(unsigned int fd, int datasync)\n{\n\tstruct fd f = fdget(fd);\n\tint ret = -EBADF;"
assert anchor2 in s, "do_fsync anchor not found"
inject2 = "static int do_fsync(unsigned int fd, int datasync)\n{\n\tstruct fd f;\n\tint ret = -EBADF;\n\n\tif (!fsync_enabled)\n\t\treturn 0;\n\tf = fdget(fd);"
s = open(p).read()
open(p, "w").write(s.replace(anchor2, inject2, 1))
# 4) syncfs syscall 开头：关了就直接返回 0。
# syncfs 有三个声明（struct fd f、struct super_block *sb、int ret, ret2），
# 都要移到 if 检查之前。
s = open(p).read()
anchor3 = "SYSCALL_DEFINE1(syncfs, int, fd)\n{\n\tstruct fd f = fdget(fd);\n\tstruct super_block *sb;\n\tint ret, ret2;"
assert anchor3 in s, "syncfs anchor not found"
inject3 = "SYSCALL_DEFINE1(syncfs, int, fd)\n{\n\tstruct fd f;\n\tstruct super_block *sb;\n\tint ret, ret2;\n\n\tif (!fsync_enabled)\n\t\treturn 0;\n\tf = fdget(fd);"
open(p, "w").write(s.replace(anchor3, inject3, 1))
# 5) sync_file_range() 开头：关了就直接返回 0。
# 注意：声明（int ret; struct address_space *mapping; loff_t endbyte; umode_t i_mode;）
# 必须都在语句之前，所以把检查放在 ret = -EINVAL; 之前、所有声明之后。
s = open(p).read()
anchor4 = "\tumode_t i_mode;\n\n\tret = -EINVAL;"
assert anchor4 in s, "sync_file_range anchor not found"
inject4 = "\tumode_t i_mode;\n\n\tif (!fsync_enabled)\n\t\treturn 0;\n\tret = -EINVAL;"
open(p, "w").write(s.replace(anchor4, inject4, 1))
print("fsync switch added")
EOF_FSYNC_PY
  grep -q "fsync_enabled" "$f" || { echo "FAIL: sync.c 里找不到 fsync_enabled，停止"; exit 1; }
  grep -q "static bool fsync_enabled = true;" "$f" || { echo "FAIL: fsync 开关默认值不是 true，停止"; exit 1; }
  echo "Fsync 开关：fs/sync.c 已加 fsync_enabled（默认 true=开，安全）"
}
# SEC_MM sysrq 守卫（K2ES-Knox-189 专用，2026-12-09，Run #53 链接失败修复）：
# mm_debug_dump_tasks() 只定义在 mm/sec_mm/dump_tasks.c 里（CONFIG_SEC_MM 的一部分），
# 但三星改过的 drivers/tty/sysrq.c 无条件调用它（extern 声明 + 2 处调用：showstate_blocked、
# showmem）。关掉 CONFIG_SEC_MM（三项 Knox 之一）后定义没了，链接报 undefined symbol。
# 修法：把声明和两处调用都用 #ifdef CONFIG_SEC_MM 包住。SEC_MM 关掉时 sysrq 的 showstate/showmem
# 照常工作（show_state/show_mem 还在），只是少了 SEC_MM 那份额外的任务 dump。
# 209 不触发这个问题（它的 sysrq.c 不同），所以这个守卫只在 189 分支调用，不动能正常工作的 209 路径。
apply_secmm_sysrq_guard_189() {
  local f="drivers/tty/sysrq.c"
  grep -q "mm_debug_dump_tasks" "$f" || { echo "sysrq.c 里没有 mm_debug_dump_tasks，无需打补丁，跳过"; return 0; }
  grep -q "CONFIG_SEC_MM" "$f" && { echo "FAIL: $f 里已有 CONFIG_SEC_MM，重复打补丁，停止"; exit 1; }
  python3 - "$f" <<'EOF_SECMM_SYSRQ_PY'
import sys
p = sys.argv[1]
s = open(p).read()
# 三个锚点先一起计数（都必须恰好 1 次），再依次替换，避免替换后新文本干扰后边的计数。
# showmem 用 if (__ratelimit...) 作上下文，showstate_blocked 用 show_mem 作上下文，两处才唯一。
# 注意：showmem 的调用是 if (__ratelimit(...)) 的无大括号体，#ifdef 必须把 if 这一行也包进去，
# 否则 SEC_MM 关掉时只剩一个光秃秃的 if，后边没语句，编译报 expected statement（Run #54 就是这么死的）。
# 还要注意：showmem_rs 这个变量只在 if 里用，if 被包进去以后变量就没人用了，-Werror 会把它当错误
# （Run #55 就是这么死的），所以定义那行也要一起包进去。
a1 = "extern void mm_debug_dump_tasks(void);\n"
a4 = "\tstatic DEFINE_RATELIMIT_STATE(showmem_rs, DEFAULT_RATELIMIT_INTERVAL, 1);\n"
a3 = "\tif (__ratelimit(&showmem_rs))\n\t\tmm_debug_dump_tasks();\n"
a2 = "\tshow_mem(0, NULL);\n\tmm_debug_dump_tasks();\n"
assert s.count(a1) == 1, "sysrq extern anchor not unique"
assert s.count(a4) == 1, "sysrq showmem_rs anchor not unique"
assert s.count(a3) == 1, "sysrq showmem anchor not unique"
assert s.count(a2) == 1, "sysrq showstate_blocked anchor not unique"
s = s.replace(a1, "#ifdef CONFIG_SEC_MM\n" + a1 + "#endif /* CONFIG_SEC_MM */\n", 1)
s = s.replace(a4, "#ifdef CONFIG_SEC_MM\n" + a4 + "#endif /* CONFIG_SEC_MM */\n", 1)
s = s.replace(a3, "#ifdef CONFIG_SEC_MM\n\tif (__ratelimit(&showmem_rs))\n\t\tmm_debug_dump_tasks();\n#endif /* CONFIG_SEC_MM */\n", 1)
s = s.replace(a2, "\tshow_mem(0, NULL);\n#ifdef CONFIG_SEC_MM\n\tmm_debug_dump_tasks();\n#endif /* CONFIG_SEC_MM */\n", 1)
open(p, "w").write(s)
print("sysrq.c SEC_MM guard added")
EOF_SECMM_SYSRQ_PY
  grep -q "CONFIG_SEC_MM" "$f" || { echo "FAIL: sysrq.c 打完后找不到 CONFIG_SEC_MM，停止"; exit 1; }
  echo "SEC_MM sysrq 守卫：drivers/tty/sysrq.c 里的 mm_debug_dump_tasks 已用 #ifdef CONFIG_SEC_MM 包住（SEC_MM 关掉时不再链接它）"
}
# PEWQ 省电工作队列补丁（v2，2026-12-09）：把三组 mslezak 补丁合进来——
# freak07 treewide b337d71（4 文件 7 行）+ freak07 vmstat 19a5ac1（1 文件 2 行）+
# HolyAngel Pantah a7806dd 修正版（16 文件 26 行，mmc 跳过、pci 修正），共 21 文件 35 行。
# 做法：把 schedule_delayed_work(...) 改成 queue_delayed_work(system_power_efficient_wq, ...)，
# 把 queue_delayed_work/queue_work(system_freezable_wq, ...) 改成 system_freezable_power_efficient_wq。
# 与已有的 CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y 互补：那个配置只影响新建队列，
# 这里逐个改掉代码里显式调用的延迟工作，让它们跑在省电 CPU 上，少唤醒大核。
# 两处修正（原补丁照抄编不过，2026-12-09 核对实测）：
#   (1) mmc：原补丁写成 4 参数 queue_delayed_work(..., system_freezable_wq, work, delay)，函数只收 3 个，
#       而且这一行 apply_mmc_pwq() 已经改过了，直接跳过，不碰。
#   (2) pci 两处：原补丁同样 4 参数错误，修正成 3 参数（只把 system_freezable_wq 换成
#       system_freezable_power_efficient_wq，其余不动）。
#   (3) drm_probe_helper 第 2 处：三星 189/209 两树里都不是 schedule_delayed_work，而是
#       mod_delayed_work(system_wq, &dev->mode_config.output_poll_work, 0);（分三行写）。
#       改法：system_wq → system_power_efficient_wq，意图与原补丁一致（输出轮询工作移到省电队列）；
#       这一行在文件里只出现 1 次，锚点唯一。
# 每个锚点先计数（必须等于期望次数）再替换，次数不对就停止；打完检查新串确实在文件里。
# 189/209 两树锚点已逐个核对：除 fs-writeback 两处缩进不同（189 是 1 个 tab，209 是 2 个 tab）外完全一致，
# 这里按“去行首空白后整行相等”匹配，所以两树通用。
apply_pewq_v2() {
  python3 - <<'EOF_PEWQ_PY'
sites = [
  # (文件, 旧行去空白后, 新行去空白后, 期望次数)
  # --- b337d71 treewide ---
  ("fs/fs-writeback.c", "schedule_delayed_work(&dirtytime_work, dirtytime_expire_interval * HZ);", "queue_delayed_work(system_power_efficient_wq, &dirtytime_work, dirtytime_expire_interval * HZ);", 2),
  ("fs/incfs/data_mgmt.c", "schedule_delayed_work(&log->ml_wakeup_work, msecs_to_jiffies(16));", "queue_delayed_work(system_power_efficient_wq, &log->ml_wakeup_work, msecs_to_jiffies(16));", 1),
  ("kernel/sched/psi.c", "schedule_delayed_work(dwork, nsecs_to_jiffies(", "queue_delayed_work(system_power_efficient_wq, dwork, nsecs_to_jiffies(", 1),
  ("kernel/sched/psi.c", "schedule_delayed_work(&group->avgs_work, PSI_FREQ);", "queue_delayed_work(system_power_efficient_wq, &group->avgs_work, PSI_FREQ);", 1),
  ("mm/page_reporting.c", "schedule_delayed_work(&prdev->work, PAGE_REPORTING_DELAY);", "queue_delayed_work(system_power_efficient_wq, &prdev->work, PAGE_REPORTING_DELAY);", 2),
  # --- 19a5ac1 vmstat ---
  ("mm/vmstat.c", "schedule_delayed_work(&shepherd,", "queue_delayed_work(system_power_efficient_wq, &shepherd,", 2),
  # --- a7806dd Pantah (修正版) ---
  ("drivers/base/dd.c", "schedule_delayed_work(&deferred_probe_timeout_work,", "queue_delayed_work(system_power_efficient_wq, &deferred_probe_timeout_work,", 1),
  ("drivers/base/devcoredump.c", "schedule_delayed_work(&devcd->del_wk, DEVCD_TIMEOUT);", "queue_delayed_work(system_power_efficient_wq, &devcd->del_wk, DEVCD_TIMEOUT);", 1),
  ("drivers/gpu/drm/drm_dp_cec.c", "schedule_delayed_work(&aux->cec.unregister_work,", "queue_delayed_work(system_power_efficient_wq, &aux->cec.unregister_work,", 1),
  ("drivers/gpu/drm/drm_probe_helper.c", "schedule_delayed_work(&dev->mode_config.output_poll_work, delay);", "queue_delayed_work(system_power_efficient_wq, &dev->mode_config.output_poll_work, delay);", 1),
  ("drivers/gpu/drm/drm_probe_helper.c", "schedule_delayed_work(delayed_work, DRM_OUTPUT_POLL_PERIOD);", "queue_delayed_work(system_power_efficient_wq, delayed_work, DRM_OUTPUT_POLL_PERIOD);", 1),
  ("drivers/gpu/drm/drm_probe_helper.c", "mod_delayed_work(system_wq,", "mod_delayed_work(system_power_efficient_wq,", 1),
  ("drivers/input/input-poller.c", "queue_delayed_work(system_freezable_wq, &poller->work, delay);", "queue_delayed_work(system_freezable_power_efficient_wq, &poller->work, delay);", 1),
  ("drivers/leds/trigger/ledtrig-netdev.c", "schedule_delayed_work(&trigger_data->work, 0);", "queue_delayed_work(system_power_efficient_wq, &trigger_data->work, 0);", 1),
  ("drivers/leds/trigger/ledtrig-netdev.c", "schedule_delayed_work(&trigger_data->work,", "queue_delayed_work(system_power_efficient_wq, &trigger_data->work,", 1),
  ("drivers/media/cec/core/cec-adap.c", "schedule_delayed_work(&data->work,", "queue_delayed_work(system_power_efficient_wq, &data->work,", 1),
  ("drivers/pci/pci.c", "queue_delayed_work(system_freezable_wq, &pci_pme_work,", "queue_delayed_work(system_freezable_power_efficient_wq, &pci_pme_work,", 1),
  ("drivers/pci/pci.c", "queue_delayed_work(system_freezable_wq,", "queue_delayed_work(system_freezable_power_efficient_wq,", 1),
  ("drivers/remoteproc/remoteproc_core.c", "queue_work(system_freezable_wq, &rproc->crash_handler);", "queue_work(system_freezable_power_efficient_wq, &rproc->crash_handler);", 1),
  ("drivers/scsi/ufs/ufs-debugfs.c", "queue_delayed_work(system_freezable_wq, &hba->debugfs_ee_work, delay);", "queue_delayed_work(system_freezable_power_efficient_wq, &hba->debugfs_ee_work, delay);", 1),
  ("drivers/scsi/ufs/ufshpb.c", "schedule_delayed_work(&hpb->ufshpb_read_to_work,", "queue_delayed_work(system_power_efficient_wq, &hpb->ufshpb_read_to_work,", 3),
  ("drivers/usb/dwc3/core.c", "queue_work(system_freezable_wq, &dwc->drd_work);", "queue_work(system_freezable_power_efficient_wq, &dwc->drd_work);", 1),
  ("drivers/usb/storage/usb.c", "queue_delayed_work(system_freezable_wq, &us->scan_dwork,", "queue_delayed_work(system_freezable_power_efficient_wq, &us->scan_dwork,", 1),
  ("fs/fuse/virtio_fs.c", "schedule_delayed_work(&fsvq->dispatch_work,", "queue_delayed_work(system_power_efficient_wq, &fsvq->dispatch_work,", 3),
  ("fs/fuse/virtio_fs.c", "schedule_delayed_work(&fsvq->dispatch_work, 0);", "queue_delayed_work(system_power_efficient_wq, &fsvq->dispatch_work, 0);", 1),
  ("fs/namespace.c", "schedule_delayed_work(&delayed_mntput_work, 1);", "queue_delayed_work(system_power_efficient_wq, &delayed_mntput_work, 1);", 1),
  ("fs/nfs/namespace.c", "schedule_delayed_work(&nfs_automount_task, timeout);", "queue_delayed_work(system_power_efficient_wq, &nfs_automount_task, timeout);", 2),
]
import os, sys
total = 0
for f, old, new, exp in sites:
    assert os.path.exists(f), f"PEWQ: 找不到 {f}"
    lines = open(f).read().split("\n")
    # 幂等检查：新串已存在说明重复打补丁，停止。
    n_new = sum(1 for ln in lines if ln.strip() == new)
    assert n_new == 0, f"PEWQ: {f} 里已有新串 {new!r}（重复打补丁？）"
    n_old = sum(1 for ln in lines if ln.strip() == old)
    assert n_old == exp, f"PEWQ: {f} 里锚点 {old!r} 出现 {n_old} 次（期望 {exp} 次），树变了，停止"
    out = []
    for ln in lines:
        if ln.strip() == old:
            indent = ln[:len(ln) - len(ln.lstrip())]
            out.append(indent + new)
            total += 1
        else:
            out.append(ln)
    open(f, "w").write("\n".join(out))
print(f"PEWQ v2: 35 处已改到省电队列（21 个文件）")
assert total == 35, f"PEWQ: 一共改了 {total} 处（期望 35 处），停止"
EOF_PEWQ_PY
  # 打完复核：每组至少一处新串在树里。
  grep -q "queue_delayed_work(system_power_efficient_wq, &dirtytime_work" fs/fs-writeback.c || { echo "FAIL: PEWQ 打完后 fs-writeback.c 里找不到新串，停止"; exit 1; }
  grep -q "queue_delayed_work(system_power_efficient_wq, &shepherd," mm/vmstat.c || { echo "FAIL: PEWQ 打完后 mm/vmstat.c 里找不到新串，停止"; exit 1; }
  grep -q "queue_delayed_work(system_freezable_power_efficient_wq, &hba->debugfs_ee_work" drivers/scsi/ufs/ufs-debugfs.c || { echo "FAIL: PEWQ 打完后 ufs-debugfs.c 里找不到新串，停止"; exit 1; }
  echo "PEWQ v2：三组补丁已打（b337d71 + 19a5ac1 + a7806dd 修正版，21 文件 35 行）"
}
# v2 通用配置（189v2 与 209v2 都做）：BBRv1 网络拥塞控制。
# 189/209 基线都没有 BBR（只有 CUBIC），TCP_CONG_ADVANCED 也没开；NET_SCH_FQ=y 两边都有，不动。
# BBR 必须是 y（编进内核）不能是 m：Kconfig 里 DEFAULT_BBR 选项要求 TCP_CONG_BBR=y，
# BBR=m 时默认拥塞控制根本选不了 bbr；而且 DEFAULT_TCP_CONG 是从 DEFAULT_* 选项推导出来的字符串，
# 直接 --set-str 写 "bbr" 会被 make defconfig/olddefconfig 改回 cubic（Run #60 已证实）。
# 所以正确做法是选 DEFAULT_BBR=y（同时关掉 DEFAULT_CUBIC，保证选项唯一），
# DEFAULT_TCP_CONG 就会自动变成 bbr。运行时可用 sysctl 换回 cubic，不用重刷。
apply_v2_config_common() {
  ./scripts/config --file "$CFG" --enable TCP_CONG_ADVANCED || { echo "FAIL: 开不了 CONFIG_TCP_CONG_ADVANCED"; exit 1; }
  ./scripts/config --file "$CFG" --enable TCP_CONG_BBR || { echo "FAIL: 加不了 CONFIG_TCP_CONG_BBR=y"; exit 1; }
  ./scripts/config --file "$CFG" --enable DEFAULT_BBR || { echo "FAIL: 默认拥塞控制选不了 BBR"; exit 1; }
  ./scripts/config --file "$CFG" --disable DEFAULT_CUBIC || { echo "FAIL: 默认拥塞控制关不掉 CUBIC"; exit 1; }
  echo "v2 通用配置：TCP_CONG_ADVANCED=y、TCP_CONG_BBR=y、DEFAULT_BBR=y（DEFAULT_TCP_CONG 自动变成 bbr）"
}
# v2 189 专属配置（209 已有这三项，不用重复做）：TMPFS_XATTR 开、PM_DEBUG 关、命令行 kasan 改 off。
# PM_SLEEP_DEBUG 是 def_bool y 且 depends on PM_DEBUG，PM_DEBUG 关掉后它自动消失；这里显式再关一次，求稳。
apply_v2_config_189() {
  apply_v2_config_common
  ./scripts/config --file "$CFG" --enable TMPFS_XATTR || { echo "FAIL: 开不了 CONFIG_TMPFS_XATTR"; exit 1; }
  ./scripts/config --file "$CFG" --disable PM_DEBUG || { echo "FAIL: 关不了 CONFIG_PM_DEBUG"; exit 1; }
  ./scripts/config --file "$CFG" --disable PM_SLEEP_DEBUG || { echo "FAIL: 关不了 CONFIG_PM_SLEEP_DEBUG"; exit 1; }
  ./scripts/config --file "$CFG" --set-str CMDLINE "stack_depot_disable=on kasan=off kvm-arm.mode=protected cgroup_disable=pressure" || { echo "FAIL: CMDLINE 改不成 kasan=off"; exit 1; }
  echo "v2 189 专属配置：TMPFS_XATTR=y、PM_DEBUG 关、PM_SLEEP_DEBUG 关、CMDLINE kasan=off"
}
# v2 守卫附加检查（在共享的 guard_k2es_knox_config 通过之后再查，只查 v2 新加的项；
# 不放进共享守卫里，因为旧 scope（k2es-knox、k2es-knox-189）没有这些项，放进去会误报）。
# $1 = 生成的 .config 路径，$2 = "189" 或 "209"。
guard_v2_extra() {
  local cfg="$1" ver="$2"
  grep -q "^CONFIG_TCP_CONG_ADVANCED=y" "$cfg" || { echo "FAIL: v2 里没有 CONFIG_TCP_CONG_ADVANCED=y"; exit 1; }
  grep -q "^CONFIG_TCP_CONG_BBR=y" "$cfg" || { echo "FAIL: v2 里没有 CONFIG_TCP_CONG_BBR=y"; exit 1; }
  grep -q "^CONFIG_DEFAULT_BBR=y" "$cfg" || { echo "FAIL: v2 里没有 CONFIG_DEFAULT_BBR=y"; exit 1; }
  grep -q '^CONFIG_DEFAULT_TCP_CONG="bbr"' "$cfg" || { echo "FAIL: v2 里 DEFAULT_TCP_CONG 不是 bbr"; exit 1; }
  if [ "$ver" = "189" ]; then
    grep -q "^CONFIG_TMPFS_XATTR=y" "$cfg" || { echo "FAIL: v2-189 里没有 CONFIG_TMPFS_XATTR=y"; exit 1; }
    grep -q "^# CONFIG_PM_DEBUG is not set" "$cfg" || { echo "FAIL: v2-189 里 CONFIG_PM_DEBUG 没关掉"; exit 1; }
    grep -q '^CONFIG_CMDLINE="stack_depot_disable=on kasan=off kvm-arm.mode=protected cgroup_disable=pressure"' "$cfg" || { echo "FAIL: v2-189 里 CMDLINE 不是 kasan=off"; exit 1; }
  fi
  echo "v2 附加守卫通过：BBR 已加（+ 189 专属三项已加）"
}
apply_tuning_k2esp_knox() {
  # K2ESP-Knox（去三星安全三合一版，2026-12-08，用户要求）：K2ESP + 关掉三个三星安全相关配置。
  # 先调 apply_tuning_k2esp()（开 KPM + 开 WQ_POWER_EFFICIENT_DEFAULT + 关 EDAC + sed 加 avd.seqno = 1），
  # 再关 SEC_MM、SAMSUNG_BINDER_MONITOR、SAMSUNG_FREECESS 三项，每项失败都 exit 1。
  # KP 是编完后用 patch_kp() 打进 Image 的二进制补丁（见 k2esp-knox 分支），不在调优里做。
  # 其余说明与 apply_tuning_k2es_knox 相同：三项是基线里仅有的三星安全相关配置，
  # 关掉可能改 struct/删导出符号，必须走完整验证（特别是 CRC 0 不符）；CRC 失败包不能发。
  apply_tuning_k2esp
  for k in SEC_MM SAMSUNG_BINDER_MONITOR SAMSUNG_FREECESS; do
    ./scripts/config --file "$CFG" --disable "$k" || { echo "FAIL: 关不了 CONFIG_$k"; exit 1; }
  done
  # Young 明确：不关 AUDIT（CONFIG_AUDITSYSCALL 保持 y）。2026-12-08 之前版本这里关过 AUDIT，已删掉。
  # TEO 已删（2026-12-08 晚）：与 k2es-knox 相同原因，MENU 恢复默认，TEO 不用。
  apply_mmc_pwq
  apply_boeffla_wl_blocker
  apply_fsync_switch
  echo "K2ESP-Knox：K2ESP 全部内容 + 已关 SEC_MM、SAMSUNG_BINDER_MONITOR、SAMSUNG_FREECESS（去三星安全版）+ mmc 省电队列 + Boeffla（保守名单）+ Fsync 开关（默认开）；MENU 恢复默认（TEO 已删，2026-12-08 晚无限重启修复）；AUDIT 保持开；KP 在编完后打（见 patch_kp）"
}
apply_tuning_k2p() {
  # K2P（内核补丁版，2026-12-07）：K2D + KernelPatch，只开 KPM，不做其他改动。
  # 调优和 K2D 完全一样（只开 KPM）；KP 是编完后用 kptools 打进 Image 的二进制补丁（见 patch_kp），
  # 不改任何 Kconfig，所以 K2P 配置与 K2D 完全相同；守卫仍按 K2P 校验（差异只能是 CONFIG_KPM）。
  # 不动 SLUB_DEBUG、SCHED_DEBUG、DEBUG_KERNEL 或任何省电项；不动三星配置。
  apply_tuning_k2d
}
patch_kp() {
  # K2P：把 KernelPatch 打进已编好的 Image（编后二进制补丁，不动内核源码、不动 Kconfig）。
  # 流程（研究报告 KP_RESEARCH_2026-12-07.md 第 2、5 节；参考 GKI_KernelSU_SUSFS 的 kpm-patch action）：
  #   (1) 克隆 SukiSU KP 分支 main HEAD（必须是 ABI v2，和 builtin-new 驱动的桥对得上；
  #       0.14.0 tag 是 ABI v1，对不上驱动，用了管理器仍显示不支持，所以不用 tag，只用 main HEAD，
  #       并核对 kernel/patch/sukisu/supercall.h 里 SUKISU_KPM_ABI_VERSION 必须是 2，
  #       上游以后改了 ABI 会明确失败，不会悄悄打出一个对不上的 kpimg）。
  #   (2) 现编 kptools-linux（宿主 gcc + cmake，tools/ 里编）和 kpimg-linux
  #       （ARM64 交叉工具链 gcc-aarch64-linux-gnu，kernel/ 里 TARGET_COMPILE=aarch64-linux-gnu- 编；
  #       不用仓库自带 build.sh 里的 Android/NDK 部分，那个要 NDK，CI 里没有）。
  #   (3) ./kptools-linux -p -i Image -k kpimg -o oImage 打补丁（SukiSU KP 不用 --skey）。
  #   (4) 校验：kptools -l -i oImage 必须输出 patched=true；strings 必须找到 KernelPatch；
  #       再重查 vermagic（kptools 不应改版本串，但必须实测），带 + 就失败。
  #   (5) 用打过补丁的 oImage 替换原 Image，后面打包用的就是它。
  # 注意：不要用 0.14.0 的 patch_linux 资产（它嵌 1 字节 kpimg、永远 exit 0，是假成功）。
  # 开机风险：ABI v2 SukiSU KP 在 Pixel 6 Pro 上实测 0/4 能开机（0xcbea APC Watchdog Early），
  # 三星结果未知；用户已知情并确认编（备份已确认）。
  # 时序：build_one 编完、打包之前执行；此时 $WORKDIR/Image-k2p-$KERNEL_VERSION 已存在。
  local tag="$1"
  local img="$WORKDIR/Image-$tag-$KERNEL_VERSION"
  local kpdir="$WORKDIR/sukisu-kp"
  [ -f "$img" ] || { echo "FAIL: 找不到 $img（内核还没编好？），停止"; exit 1; }
  echo "== K2P：克隆 SukiSU KernelPatch（main HEAD，ABI v2） =="
  if [ ! -d "$kpdir" ]; then
    git clone --depth 1 "$KP_REPO" "$kpdir" || { echo "FAIL: 克隆 SukiSU KP 仓库失败，停止"; exit 1; }
  fi
  (cd "$kpdir" && git rev-parse HEAD | tee "$WORKDIR/kp_commit.txt")
  KP_HEAD=$(cat "$WORKDIR/kp_commit.txt")
  echo "SukiSU KP commit：$KP_HEAD"
  grep -q "#define SUKISU_KPM_ABI_VERSION 2" "$kpdir/kernel/patch/sukisu/supercall.h" || { echo "FAIL: SukiSU KP 的 supercall.h 里 SUKISU_KPM_ABI_VERSION 不是 2（main HEAD 变了？），停止"; exit 1; }
  # 2026-12-07 Run #38 失败原因：kernel/include/ctype.h 里 12 个函数用的是 plain `inline`
  # （不是 static inline），gnu11 下每个引用它的 .c 都会生成一份外部可见定义，链接时报
  # multiple definition。修法：把 `inline int` 改成 `static inline int`（只改链接属性，不改逻辑）。
  sed -i 's/^inline int/static inline int/' "$kpdir/kernel/include/ctype.h"
  grep -q "^static inline int isupper" "$kpdir/kernel/include/ctype.h" || { echo "FAIL: ctype.h 的 inline 改 static inline 失败，停止"; exit 1; }
  echo "== K2P：编 kptools-linux（宿主 gcc + cmake） =="
  mkdir -p "$kpdir/tools/build"
  (cd "$kpdir/tools/build" && cmake .. && make -j"$JOBS") || { echo "FAIL: kptools-linux 编译失败，停止"; exit 1; }
  [ -x "$kpdir/tools/build/kptools" ] || { echo "FAIL: 编完找不到 $kpdir/tools/build/kptools，停止"; exit 1; }
  cp "$kpdir/tools/build/kptools" "$WORKDIR/kptools-linux"
  echo "== K2P：编 kpimg-linux（ARM64 裸机工具链） =="
  # 2026-12-07 Run #40/#41 失败原因：Ubuntu 的 aarch64-linux-gnu-gcc 是 Linux 工具链，
  # 默认生成 PIE 代码（全局变量和函数调用走 GOT 相对寻址），kpimg 是裸机 payload，
  # 链接脚本 kpimg.lds 明确断言 .got/.got.plt/.plt 必须为空，所以链接报错
  # "Unexpected GOT/PLT entries detected!"。
  # 修法：用上游 KernelPatch 官方 CI 同款裸机工具链 arm-gnu-toolchain 12.2.rel1
  # （aarch64-none-elf-gcc），它默认生成非 PIC 绝对寻址代码，不产生 GOT/PLT。
  # 上游 build.yml 用的就是这个工具链。
  local tc_dir="$WORKDIR/arm-gnu-toolchain-12.2.rel1-x86_64-aarch64-none-elf"
  if [ ! -x "$tc_dir/bin/aarch64-none-elf-gcc" ]; then
    echo "== K2P：下载 ARM 裸机工具链 12.2.rel1 =="
    (cd "$WORKDIR" && curl -sL -o arm-gnu-toolchain.tar.xz "https://armkeil.blob.core.windows.net/developer/Files/downloads/gnu/12.2.rel1/binrel/arm-gnu-toolchain-12.2.rel1-x86_64-aarch64-none-elf.tar.xz" && tar -Jxf arm-gnu-toolchain.tar.xz) || { echo "FAIL: 下载/解压 ARM 裸机工具链失败，停止"; exit 1; }
  fi
  [ -x "$tc_dir/bin/aarch64-none-elf-gcc" ] || { echo "FAIL: 找不到 $tc_dir/bin/aarch64-none-elf-gcc，停止"; exit 1; }
  # 注意：裸机工具链默认不开栈保护，不用再传 -fno-stack-protector；CFLAGS 只传 -O2。
  # 2026-12-07 Run #42 失败原因：裸机工具链编 symbol.c 时，GCC -O2 把 local_strlen
  # 的循环认成 strlen 模式，生成了对 libc strlen 的调用，但 kpimg 是裸机程序不链接 libc，
  # 链接报 undefined reference to `strlen`。修法：CFLAGS 加 -ffreestanding（告诉 GCC
  # 这是无 libc 的独立环境，别把循环优化成 libc 调用）。
  (cd "$kpdir/kernel" && make TARGET_COMPILE="$tc_dir/bin/aarch64-none-elf-" CFLAGS="-O2 -ffreestanding" -j"$JOBS") || { echo "FAIL: kpimg-linux 编译失败，停止"; exit 1; }
  [ -f "$kpdir/kernel/kpimg" ] || { echo "FAIL: 编完找不到 $kpdir/kernel/kpimg，停止"; exit 1; }
  cp "$kpdir/kernel/kpimg" "$WORKDIR/kpimg-linux"
  "$WORKDIR/kptools-linux" -v -k "$WORKDIR/kpimg-linux" || { echo "FAIL: kptools 读 kpimg 版本失败，停止"; exit 1; }
  echo "== K2P：打补丁 ./kptools-linux -p -i Image -k kpimg -o oImage =="
  "$WORKDIR/kptools-linux" -p -i "$img" -k "$WORKDIR/kpimg-linux" -o "$img.patched" || { echo "FAIL: kptools 打补丁失败，停止"; exit 1; }
  echo "== K2P：校验打过补丁的 Image =="
  "$WORKDIR/kptools-linux" -l -i "$img.patched" | tee "$WORKDIR/kp_patch_check.txt"
  grep -q "patched=true" "$WORKDIR/kp_patch_check.txt" || { echo "FAIL: kptools -l 没看到 patched=true，补丁没打进去，停止"; exit 1; }
  strings "$img.patched" | grep -qi "KernelPatch" || { echo "FAIL: 打过补丁的 Image 里找不到 KernelPatch 字串，停止"; exit 1; }
  strings "$img.patched" | grep -qF "5.15.178-android13-8-31998796-abS918BXXS8EZA1 SMP preempt mod_unload modversions aarch64" || { echo "FAIL: 打过补丁的 Image vermagic 变了，停止"; exit 1; }
  strings "$img.patched" | grep -q "5\.15\.178-android13-8-31998796-abS918BXXS8EZA1+" && { echo "FAIL: 打过补丁的 Image vermagic 末尾带 +，停止"; exit 1; }
  mv "$img.patched" "$img"
  echo "K2P：KernelPatch 已打进 $img（commit $KP_HEAD，ABI v2），kptools -l 显示 patched=true"
}
set_version_string() {
  # 用户 2026-12-07 07:21 要求：所有内核的版本信息都改成系统原始内核的信息。
  #   REL='5.15.178-android13-8-31998796-abS918BXXS8EZA1'
  #   VER='#1 SMP PREEMPT Mon Jan 5 06:08:27 UTC 2026'
  # 做法（先核对真实 SUBLEVEL 再改，见 §1 的基线校验；reset_tree 会把 Makefile 还原，
  # 所以每次编之前都要重新改一遍）：
  #   Makefile SUBLEVEL 189/209/227 -> 178；LOCALVERSION -> "-android13-8-31998796-abS918BXXS8EZA1"
  #   KBUILD_BUILD_VERSION=1（下面已导出）对应 VER 里的 #1；
  #   KBUILD_BUILD_TIMESTAMP="Mon Jan 5 06:08:27 UTC 2026"（下面已导出）对应 VER 的时间戳。
  # 风险评估：只改版本号字符串本身，5.15.x 内 API 稳定，GKI 代码极少按 SUBLEVEL 分支，
  # 内核开机不靠自检版本号；反而原厂厂商模块是按 178 的 vermagic 编的，改成 178 更容易加载。
  # 但不能保证 100% 没影响（例如某处 #if LINUX_VERSION_CODE >= 5.15.200 会被关掉），
  # 所以必须先刷 K1 验开机，验过再刷 K2/K3。zip 文件名仍带真实底版（189/209），不要搞混。
  ./scripts/config --file "$CFG" --set-str LOCALVERSION "-android13-8-31998796-abS918BXXS8EZA1"
  ./scripts/config --file "$CFG" --disable LOCALVERSION_AUTO
  sed -i 's/^SUBLEVEL.*/SUBLEVEL = 178/' Makefile
  grep -E '^SUBLEVEL' Makefile
  [ "$(grep '^SUBLEVEL' Makefile | awk '{print $3}')" = "178" ] || { echo "FAIL: SUBLEVEL 没改成 178，停止"; exit 1; }
}
# K2 守卫：三星配置和受保护配置在 K1→K2 间必须 0 改动，改了就停（用户 00:36 要求）
# 守卫分两块（VERSION_COMPARE §7）：三星配置（SEC/SAMSUNG/KNOX 前缀）+ 受保护配置。
# 受保护配置 = HZ、抢占模型（PREEMPT/PREEMPT_VOLUNTARY）、ARM64_BTI_KERNEL、SELinux、governor
# （CPU_FREQ_GOV_SCHEDUTIL 及默认 governor）、限频框架（CPU_FREQ）、PSI、清理工具
# （KASAN/KCSAN/KMSAN/UBSAN）。2026-12-07 核对 K1-209 实际配置：KASAN 是 y（三星 GKI 默认就开着，
# 不是关着——§7“确认关着”只对 KCSAN/KMSAN/UBSAN 成立），所以守卫只要求 K1→K2 零改动，不强行关 KASAN；
# 关 KASAN 会改内核镜像、且不在 §7 白名单里，不做。限频本身没有 Kconfig 符号（是运行时/DT 的事），
# 守卫用 CPU_FREQ 框架 + governor 符号作代理：框架和 governor 不动，限频能力就不动。
guard_k2_config() {
  local base="$1" new="$2"
  echo "== K2 守卫：三星配置 + 受保护配置必须 0 改动 =="
  for p in CONFIG_SEC_ CONFIG_SAMSUNG_ CONFIG_KNOX_; do
    if ! diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) >/dev/null; then
      echo "FAIL: $p 在 K1→K2 间变了（三星配置不许动），停止"; diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) | head -20; exit 1
    fi
  done
  for s in CONFIG_HZ CONFIG_PREEMPT CONFIG_PREEMPT_VOLUNTARY CONFIG_ARM64_BTI_KERNEL CONFIG_SECURITY_SELINUX CONFIG_PSI CONFIG_CPU_FREQ CONFIG_CPU_FREQ_GOV_SCHEDUTIL CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL CONFIG_KASAN CONFIG_KCSAN CONFIG_KMSAN CONFIG_UBSAN; do
    a=$(grep "^$s=" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: 受保护符号 $s 变了（$a → $b），停止"; exit 1; }
  done
  echo "K2 守卫通过：三星配置、HZ/抢占/BTI/SELinux/PSI/限频框架/governor/清理工具都没动"
}
# K2D 守卫：三星配置和受保护配置在 K1→K2D 间必须 0 改动，且除驱动换代的 KSU 符号外，
# 整个配置差异只能是 CONFIG_KPM（Run #30 教训：关 SLUB_DEBUG/SCHED_DEBUG 改 ABI 导致 418 处 CRC 不符）。
# 注意：K1 基线用旧 builtin 驱动（4bec532），K2D 用新 builtin-new 驱动（5a3ec41），
# 驱动换代会在配置里新增 8 行 CONFIG_KSU_* 符号（LSM_SECURITY_HOOKS、HEURISTIC_IN_TREE_BUILD、
# SUSFS_INLINE_HOOK 等，见 Run #30 的 K2 配置与 K1 基线的 diff），这些不触发守卫——
# 与 guard_k2_config 的处理一致（驱动换代的 KSU 符号不触发守卫）。
# KPM 依赖的 KALLSYMS/KALLSYMS_ALL 基线里本来就是 y，所以不应有其他变化。
guard_k2d_config() {
  local base="$1" new="$2"
  echo "== K2D 守卫：三星配置 + 受保护配置必须 0 改动，差异只能是 CONFIG_KPM（+ 驱动换代的 KSU 符号） =="
  for p in CONFIG_SEC_ CONFIG_SAMSUNG_ CONFIG_KNOX_; do
    if ! diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) >/dev/null; then
      echo "FAIL: $p 在 K1→K2D 间变了（三星配置不许动），停止"; diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) | head -20; exit 1
    fi
  done
  for s in CONFIG_HZ CONFIG_PREEMPT CONFIG_PREEMPT_VOLUNTARY CONFIG_ARM64_BTI_KERNEL CONFIG_SECURITY_SELINUX CONFIG_PSI CONFIG_CPU_FREQ CONFIG_CPU_FREQ_GOV_SCHEDUTIL CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL CONFIG_KASAN CONFIG_KCSAN CONFIG_KMSAN CONFIG_UBSAN; do
    a=$(grep "^$s=" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: 受保护符号 $s 变了（$a → $b），停止"; exit 1; }
  done
  # 严格差异检查：去掉驱动换代的 CONFIG_KSU_* 行之后，剩下的差异只能是 CONFIG_KPM。
  extra=$(diff "$base" "$new" | grep -E '^[<>]' | grep -v 'CONFIG_KSU' | grep -v '^[<>] # CONFIG_KPM is not set' | grep -v '^[<>] CONFIG_KPM=' || true)
  [ -z "$extra" ] || { echo "FAIL: K1→K2D 间除了 CONFIG_KPM（和驱动换代的 KSU 符号）还有其他变化，停止"; echo "$extra" | head -20; exit 1; }
  grep -q "^CONFIG_KPM=y" "$new" || { echo "FAIL: K2D 里没有 CONFIG_KPM=y"; exit 1; }
  echo "K2D 守卫通过：三星配置、HZ/抢占/BTI/SELinux/PSI/限频框架/governor/清理工具都没动，差异只有 CONFIG_KPM"
}
# K2K 守卫：与 guard_k2d_config 完全相同（K2K = K2D + 删 Knox，而实测内核里无 Knox Kconfig 项可删，
# 所以 K2K 与 K2D 的配置差异应为零；Knox 清单为空，见 apply_tuning_k2k 注释）。
# 三星配置（SEC/SAMSUNG/KNOX 前缀）零改动、受保护配置零改动、差异只能是 CONFIG_KPM（+ 驱动换代的 KSU 符号）。
guard_k2k_config() {
  local base="$1" new="$2"
  echo "== K2K 守卫：三星配置 + 受保护配置必须 0 改动，差异只能是 CONFIG_KPM（+ 驱动换代的 KSU 符号） =="
  for p in CONFIG_SEC_ CONFIG_SAMSUNG_ CONFIG_KNOX_; do
    if ! diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) >/dev/null; then
      echo "FAIL: $p 在 K1→K2K 间变了（三星配置不许动），停止"; diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) | head -20; exit 1
    fi
  done
  for s in CONFIG_HZ CONFIG_PREEMPT CONFIG_PREEMPT_VOLUNTARY CONFIG_ARM64_BTI_KERNEL CONFIG_SECURITY_SELINUX CONFIG_PSI CONFIG_CPU_FREQ CONFIG_CPU_FREQ_GOV_SCHEDUTIL CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL CONFIG_KASAN CONFIG_KCSAN CONFIG_KMSAN CONFIG_UBSAN; do
    a=$(grep "^$s=" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: 受保护符号 $s 变了（$a → $b），停止"; exit 1; }
  done
  # 严格差异检查：去掉驱动换代的 CONFIG_KSU_* 行之后，剩下的差异只能是 CONFIG_KPM。
  extra=$(diff "$base" "$new" | grep -E '^[<>]' | grep -v 'CONFIG_KSU' | grep -v '^[<>] # CONFIG_KPM is not set' | grep -v '^[<>] CONFIG_KPM=' || true)
  [ -z "$extra" ] || { echo "FAIL: K1→K2K 间除了 CONFIG_KPM（和驱动换代的 KSU 符号）还有其他变化，停止"; echo "$extra" | head -20; exit 1; }
  grep -q "^CONFIG_KPM=y" "$new" || { echo "FAIL: K2K 里没有 CONFIG_KPM=y"; exit 1; }
  echo "K2K 守卫通过：三星配置、HZ/抢占/BTI/SELinux/PSI/限频框架/governor/清理工具都没动，差异只有 CONFIG_KPM"
}
# K2E 守卫：三星配置和受保护配置在 K1→K2E 间必须 0 改动，SLUB_DEBUG/SCHED_DEBUG/DEBUG_KERNEL 与基线一致
# （不改动——Run #30 教训：关 SLUB_DEBUG/SCHED_DEBUG 改 ABI 导致 418 处 CRC 不符），
# 且除驱动换代的 KSU 符号外，整个配置差异只能是 CONFIG_KPM + CONFIG_WQ_POWER_EFFICIENT_DEFAULT + CONFIG_EDAC。
# 注意：K1 基线用旧 builtin 驱动（4bec532），K2E 用新 builtin-new 驱动（5a3ec41），
# 驱动换代会在配置里新增 8 行 CONFIG_KSU_* 符号，这些不触发守卫（与 guard_k2d_config 的处理一致）。
# WQ_POWER_EFFICIENT_DEFAULT 基线未设置 → K2E 为 y；EDAC 基线为 y → K2E 为 not set。
guard_k2e_config() {
  local base="$1" new="$2"
  echo "== K2E 守卫：三星配置 + 受保护配置必须 0 改动，SLUB/SCHED/DEBUG_KERNEL 不动，差异只能是 KPM + WQ_POWER_EFFICIENT_DEFAULT + EDAC（+ 驱动换代的 KSU 符号） =="
  for p in CONFIG_SEC_ CONFIG_SAMSUNG_ CONFIG_KNOX_; do
    if ! diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) >/dev/null; then
      echo "FAIL: $p 在 K1→K2E 间变了（三星配置不许动），停止"; diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) | head -20; exit 1
    fi
  done
  for s in CONFIG_HZ CONFIG_PREEMPT CONFIG_PREEMPT_VOLUNTARY CONFIG_ARM64_BTI_KERNEL CONFIG_SECURITY_SELINUX CONFIG_PSI CONFIG_CPU_FREQ CONFIG_CPU_FREQ_GOV_SCHEDUTIL CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL CONFIG_KASAN CONFIG_KCSAN CONFIG_KMSAN CONFIG_UBSAN; do
    a=$(grep "^$s=" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: 受保护符号 $s 变了（$a → $b），停止"; exit 1; }
  done
  # SLUB_DEBUG/SCHED_DEBUG/DEBUG_KERNEL 必须与基线一致（K2E 不动它们）。
  for s in CONFIG_SLUB_DEBUG CONFIG_SCHED_DEBUG CONFIG_DEBUG_KERNEL; do
    a=$(grep "^$s=" "$base" || grep "^# $s is not set" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || grep "^# $s is not set" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: $s 变了（$a → $b），K2E 不许动 SLUB/SCHED/DEBUG_KERNEL，停止"; exit 1; }
  done
  # 严格差异检查：去掉驱动换代的 CONFIG_KSU_* 行之后，剩下的差异只能是 KPM、WQ_POWER_EFFICIENT_DEFAULT、EDAC（含 EDAC 的子选项，如 LEGACY_SYSFS/DEBUG/THUNDERX/XGENE/DMC520，关 EDAC 时它们会跟着变）。
  extra=$(diff "$base" "$new" | grep -E '^[<>]' | grep -v 'CONFIG_KSU' | grep -v '^[<>] # CONFIG_KPM is not set' | grep -v '^[<>] CONFIG_KPM=' | grep -v '^[<>] # CONFIG_WQ_POWER_EFFICIENT_DEFAULT is not set' | grep -v '^[<>] CONFIG_WQ_POWER_EFFICIENT_DEFAULT=' | grep -v '^[<>] CONFIG_EDAC=' | grep -v '^[<>] # CONFIG_EDAC is not set' | grep -v 'CONFIG_EDAC_' || true)
  [ -z "$extra" ] || { echo "FAIL: K1→K2E 间除了 KPM/WQ_POWER_EFFICIENT_DEFAULT/EDAC（和驱动换代的 KSU 符号）还有其他变化，停止"; echo "$extra" | head -20; exit 1; }
  grep -q "^CONFIG_KPM=y" "$new" || { echo "FAIL: K2E 里没有 CONFIG_KPM=y"; exit 1; }
  grep -q "^CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y" "$new" || { echo "FAIL: K2E 里没有 CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y"; exit 1; }
  grep -q "^# CONFIG_EDAC is not set" "$new" || { echo "FAIL: K2E 里 CONFIG_EDAC 没关掉"; exit 1; }
  echo "K2E 守卫通过：三星配置、HZ/抢占/BTI/SELinux/PSI/限频框架/governor/清理工具都没动，SLUB/SCHED/DEBUG_KERNEL 没动，差异只有 KPM + WQ_POWER_EFFICIENT_DEFAULT + EDAC"
}
# K2S 守卫：与 guard_k2d_config 完全相同（K2S = K2D + SELinux seqno 隐藏修复，而 seqno 修复是改
# security/selinux/selinuxfs.c 里的 C 代码（加一行 avd.seqno = 1），不改任何 Kconfig，
# 所以 K2S 与 K2D 的配置差异应为零；三星配置零改动、受保护配置零改动、差异只能是 CONFIG_KPM
# （+ 驱动换代的 KSU 符号）。
guard_k2s_config() {
  local base="$1" new="$2"
  echo "== K2S 守卫：三星配置 + 受保护配置必须 0 改动，差异只能是 CONFIG_KPM（+ 驱动换代的 KSU 符号） =="
  for p in CONFIG_SEC_ CONFIG_SAMSUNG_ CONFIG_KNOX_; do
    if ! diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) >/dev/null; then
      echo "FAIL: $p 在 K1→K2S 间变了（三星配置不许动），停止"; diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) | head -20; exit 1
    fi
  done
  for s in CONFIG_HZ CONFIG_PREEMPT CONFIG_PREEMPT_VOLUNTARY CONFIG_ARM64_BTI_KERNEL CONFIG_SECURITY_SELINUX CONFIG_PSI CONFIG_CPU_FREQ CONFIG_CPU_FREQ_GOV_SCHEDUTIL CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL CONFIG_KASAN CONFIG_KCSAN CONFIG_KMSAN CONFIG_UBSAN; do
    a=$(grep "^$s=" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: 受保护符号 $s 变了（$a → $b），停止"; exit 1; }
  done
  # 严格差异检查：去掉驱动换代的 CONFIG_KSU_* 行之后，剩下的差异只能是 CONFIG_KPM。
  extra=$(diff "$base" "$new" | grep -E '^[<>]' | grep -v 'CONFIG_KSU' | grep -v '^[<>] # CONFIG_KPM is not set' | grep -v '^[<>] CONFIG_KPM=' || true)
  [ -z "$extra" ] || { echo "FAIL: K1→K2S 间除了 CONFIG_KPM（和驱动换代的 KSU 符号）还有其他变化，停止"; echo "$extra" | head -20; exit 1; }
  grep -q "^CONFIG_KPM=y" "$new" || { echo "FAIL: K2S 里没有 CONFIG_KPM=y"; exit 1; }
  echo "K2S 守卫通过：三星配置、HZ/抢占/BTI/SELinux/PSI/限频框架/governor/清理工具都没动，差异只有 CONFIG_KPM"
}
# K2ES 守卫：与 guard_k2e_config 完全相同（K2ES = K2E + SELinux seqno 隐藏修复，而 seqno 修复是改
# security/selinux/selinuxfs.c 里的 C 代码（加一行 avd.seqno = 1），不改任何 Kconfig，
# 所以 K2ES 与 K2E 的配置差异应为零；三星配置零改动、受保护配置零改动、SLUB/SCHED/DEBUG_KERNEL 不动、
# 差异只能是 CONFIG_KPM + CONFIG_WQ_POWER_EFFICIENT_DEFAULT + CONFIG_EDAC（含 EDAC 子选项，
# 如 LEGACY_SYSFS/DEBUG/THUNDERX/XGENE/DMC520，关 EDAC 时它们会跟着变）。
guard_k2es_config() {
  local base="$1" new="$2"
  echo "== K2ES 守卫：三星配置 + 受保护配置必须 0 改动，SLUB/SCHED/DEBUG_KERNEL 不动，差异只能是 KPM + WQ_POWER_EFFICIENT_DEFAULT + EDAC（+ 驱动换代的 KSU 符号） =="
  for p in CONFIG_SEC_ CONFIG_SAMSUNG_ CONFIG_KNOX_; do
    if ! diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) >/dev/null; then
      echo "FAIL: $p 在 K1→K2ES 间变了（三星配置不许动），停止"; diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) | head -20; exit 1
    fi
  done
  for s in CONFIG_HZ CONFIG_PREEMPT CONFIG_PREEMPT_VOLUNTARY CONFIG_ARM64_BTI_KERNEL CONFIG_SECURITY_SELINUX CONFIG_PSI CONFIG_CPU_FREQ CONFIG_CPU_FREQ_GOV_SCHEDUTIL CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL CONFIG_KASAN CONFIG_KCSAN CONFIG_KMSAN CONFIG_UBSAN; do
    a=$(grep "^$s=" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: 受保护符号 $s 变了（$a → $b），停止"; exit 1; }
  done
  # SLUB_DEBUG/SCHED_DEBUG/DEBUG_KERNEL 必须与基线一致（K2ES 不动它们）。
  for s in CONFIG_SLUB_DEBUG CONFIG_SCHED_DEBUG CONFIG_DEBUG_KERNEL; do
    a=$(grep "^$s=" "$base" || grep "^# $s is not set" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || grep "^# $s is not set" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: $s 变了（$a → $b），K2ES 不许动 SLUB/SCHED/DEBUG_KERNEL，停止"; exit 1; }
  done
  # 严格差异检查：去掉驱动换代的 CONFIG_KSU_* 行之后，剩下的差异只能是 KPM、WQ_POWER_EFFICIENT_DEFAULT、EDAC（含 EDAC 的子选项，如 LEGACY_SYSFS/DEBUG/THUNDERX/XGENE/DMC520，关 EDAC 时它们会跟着变）。
  extra=$(diff "$base" "$new" | grep -E '^[<>]' | grep -v 'CONFIG_KSU' | grep -v '^[<>] # CONFIG_KPM is not set' | grep -v '^[<>] CONFIG_KPM=' | grep -v '^[<>] # CONFIG_WQ_POWER_EFFICIENT_DEFAULT is not set' | grep -v '^[<>] CONFIG_WQ_POWER_EFFICIENT_DEFAULT=' | grep -v '^[<>] CONFIG_EDAC=' | grep -v '^[<>] # CONFIG_EDAC is not set' | grep -v 'CONFIG_EDAC_' || true)
  [ -z "$extra" ] || { echo "FAIL: K1→K2ES 间除了 KPM/WQ_POWER_EFFICIENT_DEFAULT/EDAC（和驱动换代的 KSU 符号）还有其他变化，停止"; echo "$extra" | head -20; exit 1; }
  grep -q "^CONFIG_KPM=y" "$new" || { echo "FAIL: K2ES 里没有 CONFIG_KPM=y"; exit 1; }
  grep -q "^CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y" "$new" || { echo "FAIL: K2ES 里没有 CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y"; exit 1; }
  grep -q "^# CONFIG_EDAC is not set" "$new" || { echo "FAIL: K2ES 里 CONFIG_EDAC 没关掉"; exit 1; }
  echo "K2ES 守卫通过：三星配置、HZ/抢占/BTI/SELinux/PSI/限频框架/governor/清理工具都没动，SLUB/SCHED/DEBUG_KERNEL 没动，差异只有 KPM + WQ_POWER_EFFICIENT_DEFAULT + EDAC"
}
# K2ESP 守卫：与 guard_k2es_config 完全相同（K2ESP = K2ES + KernelPatch，而 KP 是编完后用 kptools
# 打进 Image 的二进制补丁，不改任何 Kconfig，所以 K2ESP 与 K2ES 的配置差异应为零；三星配置零改动、
# 受保护配置零改动、SLUB/SCHED/DEBUG_KERNEL 不动、差异只能是 CONFIG_KPM + CONFIG_WQ_POWER_EFFICIENT_DEFAULT
# + CONFIG_EDAC（含 EDAC 子选项，如 LEGACY_SYSFS/DEBUG/THUNDERX/XGENE/DMC520，关 EDAC 时它们会跟着变）。
guard_k2esp_config() {
  local base="$1" new="$2"
  echo "== K2ESP 守卫：三星配置 + 受保护配置必须 0 改动，SLUB/SCHED/DEBUG_KERNEL 不动，差异只能是 KPM + WQ_POWER_EFFICIENT_DEFAULT + EDAC（+ 驱动换代的 KSU 符号） =="
  for p in CONFIG_SEC_ CONFIG_SAMSUNG_ CONFIG_KNOX_; do
    if ! diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) >/dev/null; then
      echo "FAIL: $p 在 K1→K2ESP 间变了（三星配置不许动），停止"; diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) | head -20; exit 1
    fi
  done
  for s in CONFIG_HZ CONFIG_PREEMPT CONFIG_PREEMPT_VOLUNTARY CONFIG_ARM64_BTI_KERNEL CONFIG_SECURITY_SELINUX CONFIG_PSI CONFIG_CPU_FREQ CONFIG_CPU_FREQ_GOV_SCHEDUTIL CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL CONFIG_KASAN CONFIG_KCSAN CONFIG_KMSAN CONFIG_UBSAN; do
    a=$(grep "^$s=" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: 受保护符号 $s 变了（$a → $b），停止"; exit 1; }
  done
  # SLUB_DEBUG/SCHED_DEBUG/DEBUG_KERNEL 必须与基线一致（K2ESP 不动它们）。
  for s in CONFIG_SLUB_DEBUG CONFIG_SCHED_DEBUG CONFIG_DEBUG_KERNEL; do
    a=$(grep "^$s=" "$base" || grep "^# $s is not set" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || grep "^# $s is not set" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: $s 变了（$a → $b），K2ESP 不许动 SLUB/SCHED/DEBUG_KERNEL，停止"; exit 1; }
  done
  # 严格差异检查：去掉驱动换代的 CONFIG_KSU_* 行之后，剩下的差异只能是 KPM、WQ_POWER_EFFICIENT_DEFAULT、EDAC（含 EDAC 的子选项，如 LEGACY_SYSFS/DEBUG/THUNDERX/XGENE/DMC520，关 EDAC 时它们会跟着变）。
  extra=$(diff "$base" "$new" | grep -E '^[<>]' | grep -v 'CONFIG_KSU' | grep -v '^[<>] # CONFIG_KPM is not set' | grep -v '^[<>] CONFIG_KPM=' | grep -v '^[<>] # CONFIG_WQ_POWER_EFFICIENT_DEFAULT is not set' | grep -v '^[<>] CONFIG_WQ_POWER_EFFICIENT_DEFAULT=' | grep -v '^[<>] CONFIG_EDAC=' | grep -v '^[<>] # CONFIG_EDAC is not set' | grep -v 'CONFIG_EDAC_' || true)
  [ -z "$extra" ] || { echo "FAIL: K1→K2ESP 间除了 KPM/WQ_POWER_EFFICIENT_DEFAULT/EDAC（和驱动换代的 KSU 符号）还有其他变化，停止"; echo "$extra" | head -20; exit 1; }
  grep -q "^CONFIG_KPM=y" "$new" || { echo "FAIL: K2ESP 里没有 CONFIG_KPM=y"; exit 1; }
  grep -q "^CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y" "$new" || { echo "FAIL: K2ESP 里没有 CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y"; exit 1; }
  grep -q "^# CONFIG_EDAC is not set" "$new" || { echo "FAIL: K2ESP 里 CONFIG_EDAC 没关掉"; exit 1; }
  echo "K2ESP 守卫通过：三星配置、HZ/抢占/BTI/SELinux/PSI/限频框架/governor/清理工具都没动，SLUB/SCHED/DEBUG_KERNEL 没动，差异只有 KPM + WQ_POWER_EFFICIENT_DEFAULT + EDAC"
}
# K2ES-Knox 守卫：与 guard_k2es_config 相同，但另外允许关掉 SEC_MM、SAMSUNG_BINDER_MONITOR、
# SAMSUNG_FREECESS 三项（用户要求去三星安全组件）。三星前缀检查里先把这三项滤掉再比对；
# 严格差异检查里也放行这三项的两种形态（=y 行消失、# ... is not set 行出现）。
# 其余不变：其他三星配置 0 改动、受保护配置 0 改动、SLUB/SCHED/DEBUG_KERNEL 不动、
# 差异只能是 KPM + WQ_POWER_EFFICIENT_DEFAULT + EDAC + 上面三项（+ 驱动换代的 KSU 符号）。
guard_k2es_knox_config() {
  local base="$1" new="$2"
  echo "== K2ES-Knox 守卫：除 SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS 外三星配置 0 改动，SLUB/SCHED/DEBUG_KERNEL 不动，AUDIT 不动（AUDITSYSCALL 保持 y），差异只能是 KPM + WQ_POWER_EFFICIENT_DEFAULT + EDAC + 上面三项 + CPU_IDLE_GOV_MENU/TEO + BOEFFLA_WL_BLOCKER + v2 项（TMPFS_XATTR/PM_DEBUG/PM_SLEEP_DEBUG/CMDLINE/TCP_CONG_*/DEFAULT_TCP_CONG/DEFAULT_CUBIC/DEFAULT_RENO/DEFAULT_BBR/PM_ADVANCED_DEBUG/PM_TEST_SUSPEND/DPM_WATCHDOG）（+ 驱动换代的 KSU 符号） =="
  for p in CONFIG_SEC_ CONFIG_SAMSUNG_ CONFIG_KNOX_; do
    if ! diff <(grep "^$p" "$base" | grep -v -e '^CONFIG_SEC_MM=' -e '^CONFIG_SAMSUNG_BINDER_MONITOR=' -e '^CONFIG_SAMSUNG_FREECESS=' | sort) <(grep "^$p" "$new" | grep -v -e '^CONFIG_SEC_MM=' -e '^CONFIG_SAMSUNG_BINDER_MONITOR=' -e '^CONFIG_SAMSUNG_FREECESS=' | sort) >/dev/null; then
      echo "FAIL: $p 在 K1→K2ES-Knox 间变了（除 SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS 外三星配置不许动），停止"; diff <(grep "^$p" "$base" | grep -v -e '^CONFIG_SEC_MM=' -e '^CONFIG_SAMSUNG_BINDER_MONITOR=' -e '^CONFIG_SAMSUNG_FREECESS=' | sort) <(grep "^$p" "$new" | grep -v -e '^CONFIG_SEC_MM=' -e '^CONFIG_SAMSUNG_BINDER_MONITOR=' -e '^CONFIG_SAMSUNG_FREECESS=' | sort) | head -20; exit 1
    fi
  done
  for s in CONFIG_HZ CONFIG_PREEMPT CONFIG_PREEMPT_VOLUNTARY CONFIG_ARM64_BTI_KERNEL CONFIG_SECURITY_SELINUX CONFIG_PSI CONFIG_CPU_FREQ CONFIG_CPU_FREQ_GOV_SCHEDUTIL CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL CONFIG_KASAN CONFIG_KCSAN CONFIG_KMSAN CONFIG_UBSAN; do
    a=$(grep "^$s=" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: 受保护符号 $s 变了（$a → $b），停止"; exit 1; }
  done
  # SLUB_DEBUG/SCHED_DEBUG/DEBUG_KERNEL 必须与基线一致（K2ES-Knox 不动它们）。
  for s in CONFIG_SLUB_DEBUG CONFIG_SCHED_DEBUG CONFIG_DEBUG_KERNEL; do
    a=$(grep "^$s=" "$base" || grep "^# $s is not set" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || grep "^# $s is not set" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: $s 变了（$a → $b），K2ES-Knox 不许动 SLUB/SCHED/DEBUG_KERNEL，停止"; exit 1; }
  done
  # 严格差异检查：去掉驱动换代的 CONFIG_KSU_* 行之后，剩下的差异只能是 KPM、WQ_POWER_EFFICIENT_DEFAULT、EDAC（含 EDAC 的子选项）+ SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS 三项 + CPU_IDLE_GOV_MENU/TEO + BOEFFLA_WL_BLOCKER + v2 项（TMPFS_XATTR、PM_DEBUG、PM_SLEEP_DEBUG、CMDLINE、TCP_CONG_* 全部、DEFAULT_TCP_CONG、DEFAULT_CUBIC、DEFAULT_RENO、DEFAULT_BBR、PM_DEBUG 依赖项 PM_ADVANCED_DEBUG/PM_TEST_SUSPEND/DPM_WATCHDOG，2026-12-09 v2 加；开 TCP_CONG_ADVANCED 后 olddefconfig 会自动把 BIC/WESTWOOD/HTCP 等其他拥塞算法开成模块、并改 DEFAULT_CUBIC/DEFAULT_RENO，都是同一处改动的连带结果；关 PM_DEBUG 后其依赖项 PM_ADVANCED_DEBUG/PM_TEST_SUSPEND/DPM_WATCHDOG 会从 .config 里消失，也是同一处改动的连带结果；BBR 编进内核（y）后 DEFAULT_BBR=y 是新增行，Run #57/#58/#60 证明必须放行）。
  extra=$(diff "$base" "$new" | grep -E '^[<>]' | grep -v 'CONFIG_KSU' | grep -v '^[<>] # CONFIG_KPM is not set' | grep -v '^[<>] CONFIG_KPM=' | grep -v '^[<>] # CONFIG_WQ_POWER_EFFICIENT_DEFAULT is not set' | grep -v '^[<>] CONFIG_WQ_POWER_EFFICIENT_DEFAULT=' | grep -v '^[<>] CONFIG_EDAC=' | grep -v '^[<>] # CONFIG_EDAC is not set' | grep -v 'CONFIG_EDAC_' | grep -v '^[<>] CONFIG_SEC_MM=' | grep -v '^[<>] # CONFIG_SEC_MM is not set' | grep -v '^[<>] CONFIG_SAMSUNG_BINDER_MONITOR=' | grep -v '^[<>] # CONFIG_SAMSUNG_BINDER_MONITOR is not set' | grep -v '^[<>] CONFIG_SAMSUNG_FREECESS=' | grep -v '^[<>] # CONFIG_SAMSUNG_FREECESS is not set' | grep -v '^[<>] CONFIG_CPU_IDLE_GOV_MENU=' | grep -v '^[<>] # CONFIG_CPU_IDLE_GOV_MENU is not set' | grep -v '^[<>] CONFIG_CPU_IDLE_GOV_TEO=' | grep -v '^[<>] # CONFIG_CPU_IDLE_GOV_TEO is not set' | grep -v '^[<>] CONFIG_BOEFFLA_WL_BLOCKER=' | grep -v '^[<>] # CONFIG_BOEFFLA_WL_BLOCKER is not set' | grep -v '^[<>] CONFIG_TMPFS_XATTR=' | grep -v '^[<>] # CONFIG_TMPFS_XATTR is not set' | grep -v '^[<>] CONFIG_PM_DEBUG=' | grep -v '^[<>] # CONFIG_PM_DEBUG is not set' | grep -v '^[<>] CONFIG_PM_SLEEP_DEBUG=' | grep -v '^[<>] # CONFIG_PM_SLEEP_DEBUG is not set' | grep -v '^[<>] CONFIG_CMDLINE=' | grep -v 'CONFIG_TCP_CONG_' | grep -v '^[<>] CONFIG_DEFAULT_TCP_CONG=' | grep -v '^[<>] CONFIG_DEFAULT_CUBIC=' | grep -v '^[<>] # CONFIG_DEFAULT_CUBIC is not set' | grep -v '^[<>] CONFIG_DEFAULT_RENO=' | grep -v '^[<>] # CONFIG_DEFAULT_RENO is not set' | grep -v '^[<>] CONFIG_DEFAULT_BBR=' | grep -v '^[<>] # CONFIG_DEFAULT_BBR is not set' | grep -v '^[<>] CONFIG_PM_ADVANCED_DEBUG=' | grep -v '^[<>] # CONFIG_PM_ADVANCED_DEBUG is not set' | grep -v '^[<>] CONFIG_PM_TEST_SUSPEND=' | grep -v '^[<>] # CONFIG_PM_TEST_SUSPEND is not set' | grep -v '^[<>] CONFIG_DPM_WATCHDOG=' | grep -v '^[<>] # CONFIG_DPM_WATCHDOG is not set' || true)
  [ -z "$extra" ] || { echo "FAIL: K1→K2ES-Knox 间除了 KPM/WQ_POWER_EFFICIENT_DEFAULT/EDAC/SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS/CPU_IDLE_GOV_MENU/TEO/BOEFFLA_WL_BLOCKER/TMPFS_XATTR/PM_DEBUG/PM_SLEEP_DEBUG/CMDLINE/TCP_CONG_*/DEFAULT_TCP_CONG/DEFAULT_CUBIC/DEFAULT_RENO/DEFAULT_BBR/PM_ADVANCED_DEBUG/PM_TEST_SUSPEND/DPM_WATCHDOG（和驱动换代的 KSU 符号）还有其他变化，停止"; echo "$extra" | head -20; exit 1; }
  grep -q "^CONFIG_KPM=y" "$new" || { echo "FAIL: K2ES-Knox 里没有 CONFIG_KPM=y"; exit 1; }
  grep -q "^CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y" "$new" || { echo "FAIL: K2ES-Knox 里没有 CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y"; exit 1; }
  grep -q "^# CONFIG_EDAC is not set" "$new" || { echo "FAIL: K2ES-Knox 里 CONFIG_EDAC 没关掉"; exit 1; }
  grep -q "^# CONFIG_SEC_MM is not set" "$new" || { echo "FAIL: K2ES-Knox 里 CONFIG_SEC_MM 没关掉"; exit 1; }
  grep -q "^# CONFIG_SAMSUNG_BINDER_MONITOR is not set" "$new" || { echo "FAIL: K2ES-Knox 里 CONFIG_SAMSUNG_BINDER_MONITOR 没关掉"; exit 1; }
  grep -q "^# CONFIG_SAMSUNG_FREECESS is not set" "$new" || { echo "FAIL: K2ES-Knox 里 CONFIG_SAMSUNG_FREECESS 没关掉"; exit 1; }
  grep -q "^CONFIG_AUDITSYSCALL=y" "$new" || { echo "FAIL: K2ES-Knox 里 CONFIG_AUDITSYSCALL 不是 y（Young 明确不关 AUDIT），停止"; exit 1; }
  grep -q "^CONFIG_CPU_IDLE_GOV_MENU=y" "$new" || { echo "FAIL: K2ES-Knox 里 CONFIG_CPU_IDLE_GOV_MENU 不是 y（2026-12-08 晚无限重启修复：MENU 必须恢复默认），停止"; exit 1; }
  grep -q "^CONFIG_CPU_IDLE_GOV_TEO=y" "$new" || { echo "FAIL: K2ES-Knox 里没有 CONFIG_CPU_IDLE_GOV_TEO=y，停止"; exit 1; }
  grep -q "^CONFIG_BOEFFLA_WL_BLOCKER=y" "$new" || { echo "FAIL: K2ES-Knox 里没有 CONFIG_BOEFFLA_WL_BLOCKER=y，停止"; exit 1; }
  echo "K2ES-Knox 守卫通过：除 SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS 外三星配置、HZ/抢占/BTI/SELinux/PSI/限频框架/governor/清理工具都没动，SLUB/SCHED/DEBUG_KERNEL 没动，AUDIT 没动，MENU 恢复默认，差异只有 KPM + WQ_POWER_EFFICIENT_DEFAULT + EDAC + 上面三项 + Boeffla"
}
# K2ESP-Knox 守卫：与 guard_k2es_knox_config 完全相同（K2ESP-Knox = K2ES-Knox + KernelPatch，
# 而 KP 是编完后用 kptools 打进 Image 的二进制补丁，不改任何 Kconfig，所以 K2ESP-Knox 与 K2ES-Knox
# 的配置差异应为零；其余校验与 K2ES-Knox 一致）。
guard_k2esp_knox_config() {
  local base="$1" new="$2"
  echo "== K2ESP-Knox 守卫：除 SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS 外三星配置 0 改动，SLUB/SCHED/DEBUG_KERNEL 不动，AUDIT 不动（AUDITSYSCALL 保持 y），差异只能是 KPM + WQ_POWER_EFFICIENT_DEFAULT + EDAC + 上面三项 + CPU_IDLE_GOV_MENU/TEO（+ 驱动换代的 KSU 符号） =="
  for p in CONFIG_SEC_ CONFIG_SAMSUNG_ CONFIG_KNOX_; do
    if ! diff <(grep "^$p" "$base" | grep -v -e '^CONFIG_SEC_MM=' -e '^CONFIG_SAMSUNG_BINDER_MONITOR=' -e '^CONFIG_SAMSUNG_FREECESS=' | sort) <(grep "^$p" "$new" | grep -v -e '^CONFIG_SEC_MM=' -e '^CONFIG_SAMSUNG_BINDER_MONITOR=' -e '^CONFIG_SAMSUNG_FREECESS=' | sort) >/dev/null; then
      echo "FAIL: $p 在 K1→K2ESP-Knox 间变了（除 SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS 外三星配置不许动），停止"; diff <(grep "^$p" "$base" | grep -v -e '^CONFIG_SEC_MM=' -e '^CONFIG_SAMSUNG_BINDER_MONITOR=' -e '^CONFIG_SAMSUNG_FREECESS=' | sort) <(grep "^$p" "$new" | grep -v -e '^CONFIG_SEC_MM=' -e '^CONFIG_SAMSUNG_BINDER_MONITOR=' -e '^CONFIG_SAMSUNG_FREECESS=' | sort) | head -20; exit 1
    fi
  done
  for s in CONFIG_HZ CONFIG_PREEMPT CONFIG_PREEMPT_VOLUNTARY CONFIG_ARM64_BTI_KERNEL CONFIG_SECURITY_SELINUX CONFIG_PSI CONFIG_CPU_FREQ CONFIG_CPU_FREQ_GOV_SCHEDUTIL CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL CONFIG_KASAN CONFIG_KCSAN CONFIG_KMSAN CONFIG_UBSAN; do
    a=$(grep "^$s=" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: 受保护符号 $s 变了（$a → $b），停止"; exit 1; }
  done
  # SLUB_DEBUG/SCHED_DEBUG/DEBUG_KERNEL 必须与基线一致（K2ESP-Knox 不动它们）。
  for s in CONFIG_SLUB_DEBUG CONFIG_SCHED_DEBUG CONFIG_DEBUG_KERNEL; do
    a=$(grep "^$s=" "$base" || grep "^# $s is not set" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || grep "^# $s is not set" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: $s 变了（$a → $b），K2ESP-Knox 不许动 SLUB/SCHED/DEBUG_KERNEL，停止"; exit 1; }
  done
  # 严格差异检查：去掉驱动换代的 CONFIG_KSU_* 行之后，剩下的差异只能是 KPM、WQ_POWER_EFFICIENT_DEFAULT、EDAC（含 EDAC 的子选项）+ SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS 三项 + CPU_IDLE_GOV_MENU/TEO。
  extra=$(diff "$base" "$new" | grep -E '^[<>]' | grep -v 'CONFIG_KSU' | grep -v '^[<>] # CONFIG_KPM is not set' | grep -v '^[<>] CONFIG_KPM=' | grep -v '^[<>] # CONFIG_WQ_POWER_EFFICIENT_DEFAULT is not set' | grep -v '^[<>] CONFIG_WQ_POWER_EFFICIENT_DEFAULT=' | grep -v '^[<>] CONFIG_EDAC=' | grep -v '^[<>] # CONFIG_EDAC is not set' | grep -v 'CONFIG_EDAC_' | grep -v '^[<>] CONFIG_SEC_MM=' | grep -v '^[<>] # CONFIG_SEC_MM is not set' | grep -v '^[<>] CONFIG_SAMSUNG_BINDER_MONITOR=' | grep -v '^[<>] # CONFIG_SAMSUNG_BINDER_MONITOR is not set' | grep -v '^[<>] CONFIG_SAMSUNG_FREECESS=' | grep -v '^[<>] # CONFIG_SAMSUNG_FREECESS is not set' | grep -v '^[<>] CONFIG_CPU_IDLE_GOV_MENU=' | grep -v '^[<>] # CONFIG_CPU_IDLE_GOV_MENU is not set' | grep -v '^[<>] CONFIG_CPU_IDLE_GOV_TEO=' | grep -v '^[<>] # CONFIG_CPU_IDLE_GOV_TEO is not set' | grep -v '^[<>] CONFIG_BOEFFLA_WL_BLOCKER=' | grep -v '^[<>] # CONFIG_BOEFFLA_WL_BLOCKER is not set' || true)
  [ -z "$extra" ] || { echo "FAIL: K1→K2ESP-Knox 间除了 KPM/WQ_POWER_EFFICIENT_DEFAULT/EDAC/SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS/CPU_IDLE_GOV_MENU/TEO/BOEFFLA_WL_BLOCKER（和驱动换代的 KSU 符号）还有其他变化，停止"; echo "$extra" | head -20; exit 1; }
  grep -q "^CONFIG_KPM=y" "$new" || { echo "FAIL: K2ESP-Knox 里没有 CONFIG_KPM=y"; exit 1; }
  grep -q "^CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y" "$new" || { echo "FAIL: K2ESP-Knox 里没有 CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y"; exit 1; }
  grep -q "^# CONFIG_EDAC is not set" "$new" || { echo "FAIL: K2ESP-Knox 里 CONFIG_EDAC 没关掉"; exit 1; }
  grep -q "^# CONFIG_SEC_MM is not set" "$new" || { echo "FAIL: K2ESP-Knox 里 CONFIG_SEC_MM 没关掉"; exit 1; }
  grep -q "^# CONFIG_SAMSUNG_BINDER_MONITOR is not set" "$new" || { echo "FAIL: K2ESP-Knox 里 CONFIG_SAMSUNG_BINDER_MONITOR 没关掉"; exit 1; }
  grep -q "^# CONFIG_SAMSUNG_FREECESS is not set" "$new" || { echo "FAIL: K2ESP-Knox 里 CONFIG_SAMSUNG_FREECESS 没关掉"; exit 1; }
  grep -q "^CONFIG_AUDITSYSCALL=y" "$new" || { echo "FAIL: K2ESP-Knox 里 CONFIG_AUDITSYSCALL 不是 y（Young 明确不关 AUDIT），停止"; exit 1; }
  grep -q "^CONFIG_CPU_IDLE_GOV_MENU=y" "$new" || { echo "FAIL: K2ESP-Knox 里 CONFIG_CPU_IDLE_GOV_MENU 不是 y（2026-12-08 晚无限重启修复：MENU 必须恢复默认），停止"; exit 1; }
  grep -q "^CONFIG_CPU_IDLE_GOV_TEO=y" "$new" || { echo "FAIL: K2ESP-Knox 里没有 CONFIG_CPU_IDLE_GOV_TEO=y，停止"; exit 1; }
  grep -q "^CONFIG_BOEFFLA_WL_BLOCKER=y" "$new" || { echo "FAIL: K2ESP-Knox 里没有 CONFIG_BOEFFLA_WL_BLOCKER=y，停止"; exit 1; }
  echo "K2ESP-Knox 守卫通过：除 SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS 外三星配置、HZ/抢占/BTI/SELinux/PSI/限频框架/governor/清理工具都没动，SLUB/SCHED/DEBUG_KERNEL 没动，AUDIT 没动，MENU 恢复默认，差异只有 KPM + WQ_POWER_EFFICIENT_DEFAULT + EDAC + 上面三项 + Boeffla"
}
# K2P 守卫：与 guard_k2d_config 完全相同（K2P = K2D + KernelPatch，而 KP 是编完后用 kptools
# 打进 Image 的二进制补丁，不改任何 Kconfig，所以 K2P 与 K2D 的配置差异应为零；
# 三星配置零改动、受保护配置零改动、差异只能是 CONFIG_KPM（+ 驱动换代的 KSU 符号）。
guard_k2p_config() {
  local base="$1" new="$2"
  echo "== K2P 守卫：三星配置 + 受保护配置必须 0 改动，差异只能是 CONFIG_KPM（+ 驱动换代的 KSU 符号） =="
  for p in CONFIG_SEC_ CONFIG_SAMSUNG_ CONFIG_KNOX_; do
    if ! diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) >/dev/null; then
      echo "FAIL: $p 在 K1→K2P 间变了（三星配置不许动），停止"; diff <(grep "^$p" "$base" | sort) <(grep "^$p" "$new" | sort) | head -20; exit 1
    fi
  done
  for s in CONFIG_HZ CONFIG_PREEMPT CONFIG_PREEMPT_VOLUNTARY CONFIG_ARM64_BTI_KERNEL CONFIG_SECURITY_SELINUX CONFIG_PSI CONFIG_CPU_FREQ CONFIG_CPU_FREQ_GOV_SCHEDUTIL CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL CONFIG_KASAN CONFIG_KCSAN CONFIG_KMSAN CONFIG_UBSAN; do
    a=$(grep "^$s=" "$base" || echo "$s=missing"); b=$(grep "^$s=" "$new" || echo "$s=missing")
    [ "$a" = "$b" ] || { echo "FAIL: 受保护符号 $s 变了（$a → $b），停止"; exit 1; }
  done
  # 严格差异检查：去掉驱动换代的 CONFIG_KSU_* 行之后，剩下的差异只能是 CONFIG_KPM。
  extra=$(diff "$base" "$new" | grep -E '^[<>]' | grep -v 'CONFIG_KSU' | grep -v '^[<>] # CONFIG_KPM is not set' | grep -v '^[<>] CONFIG_KPM=' || true)
  [ -z "$extra" ] || { echo "FAIL: K1→K2P 间除了 CONFIG_KPM（和驱动换代的 KSU 符号）还有其他变化，停止"; echo "$extra" | head -20; exit 1; }
  grep -q "^CONFIG_KPM=y" "$new" || { echo "FAIL: K2P 里没有 CONFIG_KPM=y"; exit 1; }
  echo "K2P 守卫通过：三星配置、HZ/抢占/BTI/SELinux/PSI/限频框架/governor/清理工具都没动，差异只有 CONFIG_KPM"
}
export KBUILD_BUILD_VERSION=1
export KBUILD_BUILD_TIMESTAMP="Mon Jan 5 06:08:27 UTC 2026"
# vermagic 修复（2026-12-07：末尾多一个 + 会导致 366 个原厂模块全加载失败）。
# 三星 scripts/setlocalversion 的 elif 分支里：CONFIG_LOCALVERSION_AUTO 关了也没用，
# 只要 LOCALVERSION 这个 make 变量没设、且树不在一个带 tag 的干净提交上，就会补一个 +。
# 我们的 CI 是 git init 之后单提交 baseline，没有任何 tag，所以每次都中招。
# 把 LOCALVERSION 设成空串也算“已设”，脚本就不补 + 了。
export LOCALVERSION=

build_one() {
  local tag="$1"
  echo "===== 编 $tag（5.15.$KERNEL_VERSION） ====="
  make ARCH=arm64 O="out-$tag" LOCALVERSION= "$DEFCONFIG" -j"$JOBS"
  echo "== $tag .config 检查（方案 A） =="
  grep "CONFIG_KSU_SUSFS" "out-$tag/.config" || true
  grep -q "CONFIG_KSU=y" "out-$tag/.config" || { echo "FAIL: $tag 里没有 CONFIG_KSU，方案 A 要求编进 KSU"; exit 1; }
  grep -q "CONFIG_KSU_SUSFS=y" "out-$tag/.config" || { echo "FAIL: $tag 里没有 CONFIG_KSU_SUSFS=y"; exit 1; }
  grep -q "CONFIG_MODULE_SIG_FORCE=y" "out-$tag/.config" && { echo "FAIL: $tag 里 MODULE_SIG_FORCE 还是 y（M5）"; exit 1; }
  make ARCH=arm64 O="out-$tag" LOCALVERSION= -j"$JOBS" 2>&1 | tee "$WORKDIR/build-$tag-$KERNEL_VERSION.log"
  cp "out-$tag/.config" "$WORKDIR/config-$tag-$KERNEL_VERSION.txt"
  cp "out-$tag/arch/arm64/boot/Image" "$WORKDIR/Image-$tag-$KERNEL_VERSION"
  # 符号 CRC 对照（2026-12-07：为刷前核对 vendor_dlkm 的 .ko 用；Module.symvers 是带 CRC 的符号表，System.map 只有地址没有 CRC）
  cp "out-$tag/Module.symvers" "$WORKDIR/Module.symvers-$tag-$KERNEL_VERSION" 2>/dev/null || echo "WARN: Module.symvers 不存在（本轮无法做 CRC 对照）"
  cp "out-$tag/System.map" "$WORKDIR/System.map-$tag-$KERNEL_VERSION" 2>/dev/null || echo "WARN: System.map 不存在"
  echo "== $tag 自检（规格 §9，方案 A 版） =="
  file "$WORKDIR/Image-$tag-$KERNEL_VERSION"
  # 自检 bug 修复（2026-12-07，qlenlen 报告 §4.3）：原来这里 grep "5.15.$KERNEL_VERSION"
  # （189/209），但编出来的 Image 版本号已改成原厂 178，grep 找不到会在 set -eu 下直接退出，
  # 即使编译本身成功了。这行只是打印信息，真正的断言是下面那行 178 全串检查，
  # 所以改成 grep 178 串并加 || true，找不到也不退出。
  strings "$WORKDIR/Image-$tag-$KERNEL_VERSION" | grep -m3 -E "5\.15\.178-android13-8-31998796-abS918BXXS8EZA1" || true
  nm "out-$tag/vmlinux" | grep -i susfs | head -20
  nm "out-$tag/vmlinux" | grep -q 'susfs' || { echo "FAIL: $tag 无 SUSFS 符号"; exit 1; }
  nm "out-$tag/vmlinux" | grep -qi ' ksu_' || { echo "FAIL: $tag 无 KSU 符号（方案 A 要求编进 KSU）"; exit 1; }
  strings "$WORKDIR/Image-$tag-$KERNEL_VERSION" | grep -q "5.15.178-android13-8-31998796-abS918BXXS8EZA1" || { echo "FAIL: $tag 版本串不对，应为 5.15.178-android13-8-31998796-abS918BXXS8EZA1"; exit 1; }
  # vermagic 硬检查（2026-12-07：末尾多一个 + 会导致 366 个原厂模块全加载失败；带 + 的直接失败，不许出包）
  strings "$WORKDIR/Image-$tag-$KERNEL_VERSION" | grep -qF "5.15.178-android13-8-31998796-abS918BXXS8EZA1 SMP preempt mod_unload modversions aarch64" || { echo "FAIL: $tag 的 vermagic 不是原厂串，停止"; exit 1; }
  strings "$WORKDIR/Image-$tag-$KERNEL_VERSION" | grep -q "5\.15\.178-android13-8-31998796-abS918BXXS8EZA1+" && { echo "FAIL: $tag 的 vermagic 末尾带 +，模块加载会失败，停止"; exit 1; }
  echo "OK: $tag 自检通过"
}

# BUILD_SCOPE：k1 只编 K1；k2 只编 K2（不编 K1/K3，省时间）；k2d 只编 K2D（只换驱动 + KPM，不做省电改动）；k2k 只编 K2K（K2D + 删 Knox，实测内核里无 Knox Kconfig 项可删，故与 K2D 配置相同）；k2e 只编 K2E（K2D + A 档省电两项：开 WQ_POWER_EFFICIENT_DEFAULT、关 EDAC，已验证安全）；k2s 只编 K2S（K2D + SELinux seqno 隐藏修复：在 susfs_sel_write_access 里加 avd.seqno = 1，不改配置）；k2es 只编 K2ES（K2E + SELinux seqno 隐藏修复：省电两项 + avd.seqno = 1）；k2p 只编 K2P（K2D + KernelPatch：编完后用 kptools 把 SukiSU KP main HEAD（ABI v2）的 kpimg 打进 Image，让管理器显示 KPM 支持）；k2esp 只编 K2ESP（K2ES + KernelPatch：省电两项 + avd.seqno = 1 + KP 打包，三合一）；k2es-knox-189 只编 K2ES-Knox-189（K2ES-Knox 9 项移植到 189 底版，守卫用 k1-189 基线）；all 编 K1/K2/K3（默认）。
# k2/k2d 单编时不编 K1，所以守卫的 K1 基线用仓库里存的 configs/k1-209-baseline.config
# （Run #27 K1-209 的 .config，与已发给 Young 并刷机成功的包 byte-identical 的那版），
# 而不是本轮现编的 config-k1。注意：K1 基线是旧 builtin 驱动（4bec532）下编出的，
# K2 用新 builtin-new 驱动；守卫只比 SEC/SAMSUNG/KNOX 前缀和受保护符号，驱动换代带来的
# CONFIG_KSU_* 新符号不触发守卫（也不该触发）。
case "${BUILD_SCOPE:-all}" in
  k1)
    # K1：原包 + builtin-new 驱动 + SUSFS（M5 已关 MODULE_SIG_FORCE）
    enable_susfs_base
    set_version_string
    build_one "k1"
    ;;
  k2)
    # K2：干净树（初始集成已做过，直接在上面调优），再做 §7 调优（白名单，见 apply_tuning_k2）
    enable_susfs_base
    set_version_string
    apply_tuning_k2
    build_one "k2"
    [ -f "$ROOT/configs/k1-209-baseline.config" ] || { echo "FAIL: 找不到 K1 基线配置 $ROOT/configs/k1-209-baseline.config"; exit 1; }
    guard_k2_config "$ROOT/configs/k1-209-baseline.config" "$WORKDIR/config-k2-$KERNEL_VERSION.txt"
    ;;
  k2d)
    # K2D：干净树（初始集成已做过，直接在上面调优），只开 KPM（见 apply_tuning_k2d），不做任何省电改动。
    # Run #30 教训：K2 关 SLUB_DEBUG/SCHED_DEBUG 改了 ABI，418 处 CRC 不符 / 176 个模块加载不了。
    enable_susfs_base
    set_version_string
    apply_tuning_k2d
    build_one "k2d"
    [ -f "$ROOT/configs/k1-209-baseline.config" ] || { echo "FAIL: 找不到 K1 基线配置 $ROOT/configs/k1-209-baseline.config"; exit 1; }
    guard_k2d_config "$ROOT/configs/k1-209-baseline.config" "$WORKDIR/config-k2d-$KERNEL_VERSION.txt"
    ;;
  k2k)
    # K2K：K2D + 删 Knox（见 apply_tuning_k2k）。实测内核里无 Knox Kconfig 项可删，
    # 所以 K2K 配置与 K2D 完全相同；守卫仍按 K2K 校验（差异只能是 CONFIG_KPM）。
    enable_susfs_base
    set_version_string
    apply_tuning_k2k
    build_one "k2k"
    [ -f "$ROOT/configs/k1-209-baseline.config" ] || { echo "FAIL: 找不到 K1 基线配置 $ROOT/configs/k1-209-baseline.config"; exit 1; }
    guard_k2k_config "$ROOT/configs/k1-209-baseline.config" "$WORKDIR/config-k2k-$KERNEL_VERSION.txt"
    ;;
  k2e)
    # K2E：K2D + A 档省电两项（见 apply_tuning_k2e）：开 WQ_POWER_EFFICIENT_DEFAULT、关 EDAC。
    # 两项都已验证安全（WQ 不改 struct/符号；EDAC 无原厂模块引用）；不动 SLUB/SCHED/DEBUG_KERNEL。
    enable_susfs_base
    set_version_string
    apply_tuning_k2e
    build_one "k2e"
    [ -f "$ROOT/configs/k1-209-baseline.config" ] || { echo "FAIL: 找不到 K1 基线配置 $ROOT/configs/k1-209-baseline.config"; exit 1; }
    guard_k2e_config "$ROOT/configs/k1-209-baseline.config" "$WORKDIR/config-k2e-$KERNEL_VERSION.txt"
    ;;
  k2s)
    # K2S：K2D + SELinux seqno 隐藏修复（见 apply_tuning_k2s）：在 susfs_sel_write_access 里加 avd.seqno = 1。
    # 只改一处 C 代码，不改任何 Kconfig，所以 K2S 配置与 K2D 完全相同；守卫仍按 K2S 校验（差异只能是 CONFIG_KPM）。
    enable_susfs_base
    set_version_string
    apply_tuning_k2s
    build_one "k2s"
    [ -f "$ROOT/configs/k1-209-baseline.config" ] || { echo "FAIL: 找不到 K1 基线配置 $ROOT/configs/k1-209-baseline.config"; exit 1; }
    guard_k2s_config "$ROOT/configs/k1-209-baseline.config" "$WORKDIR/config-k2s-$KERNEL_VERSION.txt"
    ;;
  k2es)
    # K2ES：K2E + SELinux seqno 隐藏修复（见 apply_tuning_k2es）：省电两项（开 WQ_POWER_EFFICIENT_DEFAULT、关 EDAC）
    # + 在 susfs_sel_write_access 里加 avd.seqno = 1。两部分都已单独验证过，这里只是合起来。
    # 配置与 K2E 完全相同（seqno 修复是改 C 代码，不改配置）；守卫仍按 K2ES 校验（差异只能是 KPM + WQ + EDAC）。
    enable_susfs_base
    set_version_string
    apply_tuning_k2es
    build_one "k2es"
    [ -f "$ROOT/configs/k1-209-baseline.config" ] || { echo "FAIL: 找不到 K1 基线配置 $ROOT/configs/k1-209-baseline.config"; exit 1; }
    guard_k2es_config "$ROOT/configs/k1-209-baseline.config" "$WORKDIR/config-k2es-$KERNEL_VERSION.txt"
    ;;
  k2es-knox)
    # K2ES-Knox：K2ES + 关掉 SEC_MM、SAMSUNG_BINDER_MONITOR、SAMSUNG_FREECESS 三项（见 apply_tuning_k2es_knox）。
    # 用户要求去三星安全组件（XDA 上 Edgars 的 189 内核删了 Knox/安全软件冗余组件）。
    # 风险：关掉三项可能改 struct/删导出符号，导致原厂 .ko 的 CRC 对不上；编后必须走完整验证（特别是 CRC 0 不符），
    # CRC 失败包不能发。守卫按 K2ES-Knox 校验（差异只能是 KPM + WQ + EDAC + 上面三项）。
    enable_susfs_base
    set_version_string
    apply_tuning_k2es_knox
    build_one "k2es-knox"
    [ -f "$ROOT/configs/k1-209-baseline.config" ] || { echo "FAIL: 找不到 K1 基线配置 $ROOT/configs/k1-209-baseline.config"; exit 1; }
    guard_k2es_knox_config "$ROOT/configs/k1-209-baseline.config" "$WORKDIR/config-k2es-knox-$KERNEL_VERSION.txt"
    ;;
  k2es-knox-189)
    # K2ES-Knox-189：K2ES-Knox 的 9 项全部移植到 189 底版（2026-12-09，用户要求：209 包感觉耗电，
    # 要 189+Knox 与 209+Knox 公平对比耗电）。调优函数与 k2es-knox 完全相同（apply_tuning_k2es_knox，
    # 9 项：SukiSU builtin-new + KPM + WQ 省电 + EDAC 关 + seqno 修复 + 三星三项关 + MMC 省电队列 +
    # Boeffla 保守名单 + Fsync 开关默认开；MENU 恢复默认，TEO 只编进内核不用）。
    # 唯一区别：守卫基线用 189 的 K1 基线（configs/k1-189-baseline.config，Run #27 K1-189 的生成 .config），
    # 不能用 209 基线（189/209 有 91 处配置差异，会误报）。KERNEL_VERSION=189 时跑本分支。
    enable_susfs_base
    set_version_string
    apply_tuning_k2es_knox
    apply_secmm_sysrq_guard_189
    build_one "k2es-knox-189"
    [ -f "$ROOT/configs/k1-189-baseline.config" ] || { echo "FAIL: 找不到 K1-189 基线配置 $ROOT/configs/k1-189-baseline.config"; exit 1; }
    guard_k2es_knox_config "$ROOT/configs/k1-189-baseline.config" "$WORKDIR/config-k2es-knox-189-$KERNEL_VERSION.txt"
    ;;
  k2es-knox-189v2)
    # K2ES-Knox-189v2：189 版 v2（2026-12-09，用户已过目清单）：k2es-knox-189 的 9 项 + v2 新增项——
    # PEWQ 三组补丁（b337d71 + 19a5ac1 + a7806dd 修正版，21 文件 35 行）+ Boeffla 名单加 qcom_rx_wakelock +
    # BBRv1（TCP_CONG_ADVANCED=y、TCP_CONG_BBR=y、DEFAULT_BBR=y、DEFAULT_TCP_CONG=bbr）+ TMPFS_XATTR=y +
    # PM_DEBUG/PM_SLEEP_DEBUG 关 + CMDLINE kasan 改 off。MENU 恢复默认，TEO 只编进内核不用。
    # 189 专属：sysrq SEC_MM 守卫（apply_secmm_sysrq_guard_189）仍要打；守卫基线用 k1-189。
    enable_susfs_base
    set_version_string
    apply_tuning_k2es_knox
    apply_secmm_sysrq_guard_189
    apply_pewq_v2
    apply_v2_config_189
    build_one "k2es-knox-189v2"
    [ -f "$ROOT/configs/k1-189-baseline.config" ] || { echo "FAIL: 找不到 K1-189 基线配置 $ROOT/configs/k1-189-baseline.config"; exit 1; }
    guard_k2es_knox_config "$ROOT/configs/k1-189-baseline.config" "$WORKDIR/config-k2es-knox-189v2-$KERNEL_VERSION.txt"
    guard_v2_extra "$WORKDIR/config-k2es-knox-189v2-$KERNEL_VERSION.txt" "189"
    ;;
  k2es-knox-209v2)
    # K2ES-Knox-209v2：209 版 v2（2026-12-09，用户已过目清单）：k2es-knox 的 9 项 + v2 新增项——
    # PEWQ 三组补丁 + Boeffla 名单加 qcom_rx_wakelock + BBRv1。
    # TMPFS_XATTR/PM_DEBUG 关/kasan=off 在 209 基线里已有，不用重复做。
    # 209 不用 sysrq SEC_MM 守卫（209 的 sysrq.c 不调用 mm_debug_dump_tasks）；守卫基线用 k1-209。
    enable_susfs_base
    set_version_string
    apply_tuning_k2es_knox
    apply_pewq_v2
    apply_v2_config_common
    build_one "k2es-knox-209v2"
    [ -f "$ROOT/configs/k1-209-baseline.config" ] || { echo "FAIL: 找不到 K1 基线配置 $ROOT/configs/k1-209-baseline.config"; exit 1; }
    guard_k2es_knox_config "$ROOT/configs/k1-209-baseline.config" "$WORKDIR/config-k2es-knox-209v2-$KERNEL_VERSION.txt"
    guard_v2_extra "$WORKDIR/config-k2es-knox-209v2-$KERNEL_VERSION.txt" "209"
    ;;
  k2p)
    # K2P：K2D + KernelPatch（见 patch_kp）：只开 KPM（见 apply_tuning_k2p），
    # 编完后用 kptools 把 SukiSU KP main HEAD（ABI v2）的 kpimg 打进 Image，再打包。
    # KP 是编后二进制补丁，不改配置，所以 K2P 配置与 K2D 完全相同；守卫仍按 K2P 校验（差异只能是 CONFIG_KPM）。
    # 开机风险：ABI v2 SukiSU KP 在 Pixel 6 Pro 上实测 0/4 能开机（0xcbea APC Watchdog Early），
    # 三星结果未知；用户已知情并确认编（备份已确认）。
    enable_susfs_base
    set_version_string
    apply_tuning_k2p
    build_one "k2p"
    patch_kp "k2p"
    [ -f "$ROOT/configs/k1-209-baseline.config" ] || { echo "FAIL: 找不到 K1 基线配置 $ROOT/configs/k1-209-baseline.config"; exit 1; }
    guard_k2p_config "$ROOT/configs/k1-209-baseline.config" "$WORKDIR/config-k2p-$KERNEL_VERSION.txt"
    ;;
  k2esp)
    # K2ESP：K2ES + KernelPatch（见 apply_tuning_k2esp 和 patch_kp）：省电两项（开 WQ_POWER_EFFICIENT_DEFAULT、关 EDAC）
    # + 在 susfs_sel_write_access 里加 avd.seqno = 1，编完后用 kptools 把 SukiSU KP main HEAD（ABI v2）的 kpimg 打进 Image，再打包。
    # KP 是编后二进制补丁，不改配置，所以 K2ESP 配置与 K2ES 完全相同；守卫仍按 K2ESP 校验（差异只能是 KPM + WQ + EDAC）。
    # 开机风险：ABI v2 SukiSU KP 在 Pixel 6 Pro 上实测 0/4 能开机（0xcbea APC Watchdog Early），
    # 三星结果未知；用户已知情并确认编（备份已确认）。
    enable_susfs_base
    set_version_string
    apply_tuning_k2esp
    build_one "k2esp"
    patch_kp "k2esp"
    [ -f "$ROOT/configs/k1-209-baseline.config" ] || { echo "FAIL: 找不到 K1 基线配置 $ROOT/configs/k1-209-baseline.config"; exit 1; }
    guard_k2esp_config "$ROOT/configs/k1-209-baseline.config" "$WORKDIR/config-k2esp-$KERNEL_VERSION.txt"
    ;;
  k2esp-knox)
    # K2ESP-Knox：K2ESP + 关掉 SEC_MM、SAMSUNG_BINDER_MONITOR、SAMSUNG_FREECESS 三项（见 apply_tuning_k2esp_knox），
    # 编完后用 kptools 把 SukiSU KP main HEAD（ABI v2）的 kpimg 打进 Image，再打包。
    # KP 是编后二进制补丁，不改配置，所以 K2ESP-Knox 配置与 K2ES-Knox 完全相同；守卫仍按 K2ESP-Knox 校验（差异只能是 KPM + WQ + EDAC + 上面三项）。
    # 开机风险：ABI v2 SukiSU KP 在 Pixel 6 Pro 上实测 0/4 能开机（0xcbea APC Watchdog Early），
    # 三星结果未知；用户已知情并确认编（备份已确认）。
    # 另有关掉三项的风险：可能改 struct/删导出符号，导致原厂 .ko 的 CRC 对不上；编后必须走完整验证（特别是 CRC 0 不符），CRC 失败包不能发。
    enable_susfs_base
    set_version_string
    apply_tuning_k2esp_knox
    build_one "k2esp-knox"
    patch_kp "k2esp-knox"
    [ -f "$ROOT/configs/k1-209-baseline.config" ] || { echo "FAIL: 找不到 K1 基线配置 $ROOT/configs/k1-209-baseline.config"; exit 1; }
    guard_k2esp_knox_config "$ROOT/configs/k1-209-baseline.config" "$WORKDIR/config-k2esp-knox-$KERNEL_VERSION.txt"
    ;;
  all)
    # K1：原包 + builtin-new 驱动 + SUSFS（M5 已关 MODULE_SIG_FORCE）
    enable_susfs_base
    set_version_string
    build_one "k1"
    # K2：干净树重打，再做 §7 调优（白名单，见 apply_tuning_k2）
    reset_tree
    enable_susfs_base
    set_version_string
    apply_tuning_k2
    build_one "k2"
    guard_k2_config "$WORKDIR/config-k1-$KERNEL_VERSION.txt" "$WORKDIR/config-k2-$KERNEL_VERSION.txt"
    # K3：干净树重打，与 K2 同配置，差异在打包时加 service.d 脚本
    reset_tree
    enable_susfs_base
    set_version_string
    apply_tuning_k2
    build_one "k3"
    guard_k2_config "$WORKDIR/config-k1-$KERNEL_VERSION.txt" "$WORKDIR/config-k3-$KERNEL_VERSION.txt"
    ;;
  *)
    echo "FAIL: BUILD_SCOPE 只能是 k1、k2、k2d、k2k、k2e、k2s、k2es、k2p、k2esp、k2es-knox、k2esp-knox、k2es-knox-189、k2es-knox-189v2、k2es-knox-209v2 或 all（实际 ${BUILD_SCOPE:-all}）"; exit 1 ;;
esac

# ---------- 7. 打包（规格 §8，M7/M8） ----------
cd "$WORKDIR"
if [ ! -d anykernel3 ]; then
  git clone --depth=1 https://github.com/osm0sis/AnyKernel3.git anykernel3
  (cd anykernel3 && rm -rf .git .github README.md)
fi
cp "$ROOT/anykernel.sh" anykernel3/anykernel.sh
if [ "${BUILD_SCOPE:-all}" = "k1" ]; then
  TAGS="k1"
elif [ "${BUILD_SCOPE:-all}" = "k2" ]; then
  TAGS="k2"
  # K2 包的 kernel.string 写明 K2 省电版（只改打包用的副本 anykernel3/anykernel.sh，
  # 不改仓库里的 anykernel.sh；K1/K3 的包仍用原串）。
  sed -i 's|^kernel.string=.*|kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS + K2 省电版|' anykernel3/anykernel.sh
  grep -q "K2 省电版" anykernel3/anykernel.sh || { echo "FAIL: anykernel.sh 的 kernel.string 没改成 K2 省电版"; exit 1; }
elif [ "${BUILD_SCOPE:-all}" = "k2d" ]; then
  TAGS="k2d"
  # K2D 包的 kernel.string 写明 K2 驱动版（只改打包用的副本 anykernel3/anykernel.sh，
  # 不改仓库里的 anykernel.sh；K1/K2/K3 的包仍用各自的串）。
  sed -i 's|^kernel.string=.*|kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS + K2 驱动版|' anykernel3/anykernel.sh
  grep -q "K2 驱动版" anykernel3/anykernel.sh || { echo "FAIL: anykernel.sh 的 kernel.string 没改成 K2 驱动版"; exit 1; }
elif [ "${BUILD_SCOPE:-all}" = "k2k" ]; then
  TAGS="k2k"
  # K2K 包的 kernel.string 写明 K2K 去 Knox 版（只改打包用的副本 anykernel3/anykernel.sh，
  # 不改仓库里的 anykernel.sh；K1/K2/K2D/K3 的包仍用各自的串）。
  sed -i 's|^kernel.string=.*|kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS + K2K 去 Knox 版|' anykernel3/anykernel.sh
  grep -q "K2K 去 Knox 版" anykernel3/anykernel.sh || { echo "FAIL: anykernel.sh 的 kernel.string 没改成 K2K 去 Knox 版"; exit 1; }
elif [ "${BUILD_SCOPE:-all}" = "k2e" ]; then
  TAGS="k2e"
  # K2E 包的 kernel.string 写明 K2E 省电版（只改打包用的副本 anykernel3/anykernel.sh，
  # 不改仓库里的 anykernel.sh；K1/K2/K2D/K2K/K3 的包仍用各自的串）。
  sed -i 's|^kernel.string=.*|kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS + K2E 省电版|' anykernel3/anykernel.sh
  grep -q "K2E 省电版" anykernel3/anykernel.sh || { echo "FAIL: anykernel.sh 的 kernel.string 没改成 K2E 省电版"; exit 1; }
elif [ "${BUILD_SCOPE:-all}" = "k2s" ]; then
  TAGS="k2s"
  # K2S 包的 kernel.string 写明 K2S 隐藏版（只改打包用的副本 anykernel3/anykernel.sh，
  # 不改仓库里的 anykernel.sh；K1/K2/K2D/K2K/K2E/K3 的包仍用各自的串）。
  sed -i 's|^kernel.string=.*|kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS + K2S 隐藏版|' anykernel3/anykernel.sh
  grep -q "K2S 隐藏版" anykernel3/anykernel.sh || { echo "FAIL: anykernel.sh 的 kernel.string 没改成 K2S 隐藏版"; exit 1; }
elif [ "${BUILD_SCOPE:-all}" = "k2es" ]; then
  TAGS="k2es"
  # K2ES 包的 kernel.string 写明 K2ES 省电隐藏版（只改打包用的副本 anykernel3/anykernel.sh，
  # 不改仓库里的 anykernel.sh；K1/K2/K2D/K2K/K2E/K2S/K3 的包仍用各自的串）。
  sed -i 's|^kernel.string=.*|kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS + K2ES 省电隐藏版|' anykernel3/anykernel.sh
  grep -q "K2ES 省电隐藏版" anykernel3/anykernel.sh || { echo "FAIL: anykernel.sh 的 kernel.string 没改成 K2ES 省电隐藏版"; exit 1; }
elif [ "${BUILD_SCOPE:-all}" = "k2p" ]; then
  TAGS="k2p"
  # K2P 包的 kernel.string 写明 K2P 内核补丁版（只改打包用的副本 anykernel3/anykernel.sh，
  # 不改仓库里的 anykernel.sh；K1/K2/K2D/K2K/K2E/K2S/K2ES/K3 的包仍用各自的串）。
  sed -i 's|^kernel.string=.*|kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS + K2P 内核补丁版|' anykernel3/anykernel.sh
  grep -q "K2P 内核补丁版" anykernel3/anykernel.sh || { echo "FAIL: anykernel.sh 的 kernel.string 没改成 K2P 内核补丁版"; exit 1; }
elif [ "${BUILD_SCOPE:-all}" = "k2esp" ]; then
  TAGS="k2esp"
  # K2ESP 包的 kernel.string 写明 K2ESP 三合一版（只改打包用的副本 anykernel3/anykernel.sh，
  # 不改仓库里的 anykernel.sh；K1/K2/K2D/K2K/K2E/K2S/K2ES/K2P/K3 的包仍用各自的串）。
  sed -i 's|^kernel.string=.*|kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS + K2ESP 三合一版|' anykernel3/anykernel.sh
  grep -q "K2ESP 三合一版" anykernel3/anykernel.sh || { echo "FAIL: anykernel.sh 的 kernel.string 没改成 K2ESP 三合一版"; exit 1; }
elif [ "${BUILD_SCOPE:-all}" = "k2es-knox" ]; then
  TAGS="k2es-knox"
  # K2ES-Knox 包的 kernel.string 写明 K2ES-Knox 去三星安全版（只改打包用的副本 anykernel3/anykernel.sh，
  # 不改仓库里的 anykernel.sh；其他包仍用各自的串）。
  sed -i 's|^kernel.string=.*|kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS + K2ES-Knox 去三星安全版|' anykernel3/anykernel.sh
  grep -q "K2ES-Knox 去三星安全版" anykernel3/anykernel.sh || { echo "FAIL: anykernel.sh 的 kernel.string 没改成 K2ES-Knox 去三星安全版"; exit 1; }
elif [ "${BUILD_SCOPE:-all}" = "k2esp-knox" ]; then
  TAGS="k2esp-knox"
  # K2ESP-Knox 包的 kernel.string 写明 K2ESP-Knox 去三星安全版（只改打包用的副本 anykernel3/anykernel.sh，
  # 不改仓库里的 anykernel.sh；其他包仍用各自的串）。
  sed -i 's|^kernel.string=.*|kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS + K2ESP-Knox 去三星安全版|' anykernel3/anykernel.sh
  grep -q "K2ESP-Knox 去三星安全版" anykernel3/anykernel.sh || { echo "FAIL: anykernel.sh 的 kernel.string 没改成 K2ESP-Knox 去三星安全版"; exit 1; }
elif [ "${BUILD_SCOPE:-all}" = "k2es-knox-189" ]; then
  TAGS="k2es-knox-189"
  # K2ES-Knox-189 包的 kernel.string 与 209 版相同（K2ES-Knox 去三星安全版），
  # 版本区分靠 zip 文件名里的 5.15.189。
  sed -i 's|^kernel.string=.*|kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS + K2ES-Knox 去三星安全版|' anykernel3/anykernel.sh
  grep -q "K2ES-Knox 去三星安全版" anykernel3/anykernel.sh || { echo "FAIL: anykernel.sh 的 kernel.string 没改成 K2ES-Knox 去三星安全版"; exit 1; }
elif [ "${BUILD_SCOPE:-all}" = "k2es-knox-189v2" ]; then
  TAGS="k2es-knox-189v2"
  # v2 包的 kernel.string 加 v2 标记（手机上能和 v1 区分开），版本区分仍靠 zip 文件名里的 5.15.189。
  sed -i 's|^kernel.string=.*|kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS + K2ES-Knox-v2 去三星安全版|' anykernel3/anykernel.sh
  grep -q "K2ES-Knox-v2 去三星安全版" anykernel3/anykernel.sh || { echo "FAIL: anykernel.sh 的 kernel.string 没改成 K2ES-Knox-v2 去三星安全版"; exit 1; }
elif [ "${BUILD_SCOPE:-all}" = "k2es-knox-209v2" ]; then
  TAGS="k2es-knox-209v2"
  # v2 包的 kernel.string 加 v2 标记（手机上能和 v1 区分开），版本区分仍靠 zip 文件名里的 5.15.209。
  sed -i 's|^kernel.string=.*|kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS + K2ES-Knox-v2 去三星安全版|' anykernel3/anykernel.sh
  grep -q "K2ES-Knox-v2 去三星安全版" anykernel3/anykernel.sh || { echo "FAIL: anykernel.sh 的 kernel.string 没改成 K2ES-Knox-v2 去三星安全版"; exit 1; }
else
  TAGS="k1 k2 k3"
fi
for tag in $TAGS; do
  # 包名：k2d 的 tag 去掉 k 后是 2d（小写），但要求是 K2D（大写），k2k 同理是 K2K（大写），k2e 同理是 K2E（大写），所以单独处理；
  # k1/k2/k3 仍用原来的 K${tag#k} 拼法，行为不变。
  if [ "$tag" = "k2d" ]; then
    OUT="SM918B-SUSFS-K2D-5.15.$KERNEL_VERSION-android13.zip"
  elif [ "$tag" = "k2k" ]; then
    OUT="SM918B-SUSFS-K2K-5.15.$KERNEL_VERSION-android13.zip"
  elif [ "$tag" = "k2e" ]; then
    OUT="SM918B-SUSFS-K2E-5.15.$KERNEL_VERSION-android13.zip"
  elif [ "$tag" = "k2s" ]; then
    OUT="SM918B-SUSFS-K2S-5.15.$KERNEL_VERSION-android13.zip"
  elif [ "$tag" = "k2es" ]; then
    OUT="SM918B-SUSFS-K2ES-5.15.$KERNEL_VERSION-android13.zip"
  elif [ "$tag" = "k2p" ]; then
    OUT="SM918B-SUSFS-K2P-5.15.$KERNEL_VERSION-android13.zip"
  elif [ "$tag" = "k2esp" ]; then
    OUT="SM918B-SUSFS-K2ESP-5.15.$KERNEL_VERSION-android13.zip"
  elif [ "$tag" = "k2es-knox" ]; then
    OUT="SM918B-SUSFS-K2ES-Knox-5.15.$KERNEL_VERSION-android13.zip"
  elif [ "$tag" = "k2esp-knox" ]; then
    OUT="SM918B-SUSFS-K2ESP-Knox-5.15.$KERNEL_VERSION-android13.zip"
  elif [ "$tag" = "k2es-knox-189" ]; then
    OUT="SM918B-SUSFS-K2ES-Knox-5.15.$KERNEL_VERSION-android13.zip"
  elif [ "$tag" = "k2es-knox-189v2" ]; then
    OUT="SM918B-SUSFS-K2ES-Knox-v2-5.15.$KERNEL_VERSION-android13.zip"
  elif [ "$tag" = "k2es-knox-209v2" ]; then
    OUT="SM918B-SUSFS-K2ES-Knox-v2-5.15.$KERNEL_VERSION-android13.zip"
  else
    OUT="SM918B-SUSFS-K${tag#k}-5.15.$KERNEL_VERSION-android13.zip"
  fi
  (cd "$WORKDIR" && ROOT="$ROOT" sh "$ROOT/pack.sh" "Image-$tag-$KERNEL_VERSION" "$OUT")
  if [ "$tag" = "k3" ]; then
    # K3：把开机脚本放进 zip 的 service.d/ 里，anykernel.sh 刷机时会装到 /data/adb/service.d/ 并设 0755（M7）
    (cd "$WORKDIR" && mkdir -p pkg-k3/service.d && cp "$ROOT/service.d/susfs_uname_fixed.sh" pkg-k3/service.d/ && cd pkg-k3 && zip -r "../SM918B-SUSFS-K3-5.15.$KERNEL_VERSION-android13.zip" service.d && cd .. && rm -rf pkg-k3)
    # M7 自检：K3 zip 里必须有 service.d 脚本，且 anykernel.sh 里必须有安装函数
    unzip -l "SM918B-SUSFS-K3-5.15.$KERNEL_VERSION-android13.zip" | grep -q "service.d/susfs_uname_fixed.sh" || { echo "FAIL: K3 zip 里没有 service.d/susfs_uname_fixed.sh"; exit 1; }
    grep -q "install_service_d" "$ROOT/anykernel.sh" || { echo "FAIL: anykernel.sh 里没有 install_service_d"; exit 1; }
  fi
done

echo "== config 差异检查（规格 §1.3 第4条：K1→K2 只能是 §7 符号） =="
if [ "${BUILD_SCOPE:-all}" = "all" ]; then
diff -u "config-k1-$KERNEL_VERSION.txt" "config-k2-$KERNEL_VERSION.txt" || true
diff -u "config-k2-$KERNEL_VERSION.txt" "config-k3-$KERNEL_VERSION.txt" || true
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K1-5.15.$KERNEL_VERSION-android13.zip" "SM918B-SUSFS-K2-5.15.$KERNEL_VERSION-android13.zip" "SM918B-SUSFS-K3-5.15.$KERNEL_VERSION-android13.zip" "Image-k1-$KERNEL_VERSION" "Image-k2-$KERNEL_VERSION" "Image-k3-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
elif [ "${BUILD_SCOPE:-all}" = "k2" ]; then
# k2 单编：把 K2 配置与仓库里的 K1 基线逐行打出来（人眼复核：只能是 §7 符号 + 驱动换代的 KSU 符号），
# 再对 K2 的 zip 和 Image 做 SHA256SUMS。
diff -u "$ROOT/configs/k1-209-baseline.config" "config-k2-$KERNEL_VERSION.txt" || true
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K2-5.15.$KERNEL_VERSION-android13.zip" "Image-k2-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
elif [ "${BUILD_SCOPE:-all}" = "k2d" ]; then
# k2d 单编：把 K2D 配置与仓库里的 K1 基线逐行打出来（人眼复核：只能是 CONFIG_KPM + 驱动换代的 KSU 符号），
# 再对 K2D 的 zip 和 Image 做 SHA256SUMS。
diff -u "$ROOT/configs/k1-209-baseline.config" "config-k2d-$KERNEL_VERSION.txt" || true
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K2D-5.15.$KERNEL_VERSION-android13.zip" "Image-k2d-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
elif [ "${BUILD_SCOPE:-all}" = "k2k" ]; then
# k2k 单编：把 K2K 配置与仓库里的 K1 基线逐行打出来（人眼复核：只能是 CONFIG_KPM + 驱动换代的 KSU 符号，
# 实测内核里无 Knox Kconfig 项可删，故 K2K 与 K2D 配置相同），再对 K2K 的 zip 和 Image 做 SHA256SUMS。
diff -u "$ROOT/configs/k1-209-baseline.config" "config-k2k-$KERNEL_VERSION.txt" || true
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K2K-5.15.$KERNEL_VERSION-android13.zip" "Image-k2k-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
elif [ "${BUILD_SCOPE:-all}" = "k2e" ]; then
# k2e 单编：把 K2E 配置与仓库里的 K1 基线逐行打出来（人眼复核：只能是 CONFIG_KPM + CONFIG_WQ_POWER_EFFICIENT_DEFAULT + CONFIG_EDAC + 驱动换代的 KSU 符号），
# 再对 K2E 的 zip 和 Image 做 SHA256SUMS。
diff -u "$ROOT/configs/k1-209-baseline.config" "config-k2e-$KERNEL_VERSION.txt" || true
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K2E-5.15.$KERNEL_VERSION-android13.zip" "Image-k2e-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
elif [ "${BUILD_SCOPE:-all}" = "k2s" ]; then
# k2s 单编：把 K2S 配置与仓库里的 K1 基线逐行打出来（人眼复核：只能是 CONFIG_KPM + 驱动换代的 KSU 符号，
# seqno 修复是改 C 代码不改配置，故 K2S 与 K2D 配置相同），再对 K2S 的 zip 和 Image 做 SHA256SUMS。
diff -u "$ROOT/configs/k1-209-baseline.config" "config-k2s-$KERNEL_VERSION.txt" || true
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K2S-5.15.$KERNEL_VERSION-android13.zip" "Image-k2s-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
elif [ "${BUILD_SCOPE:-all}" = "k2es" ]; then
# k2es 单编：把 K2ES 配置与仓库里的 K1 基线逐行打出来（人眼复核：只能是 CONFIG_KPM + CONFIG_WQ_POWER_EFFICIENT_DEFAULT + CONFIG_EDAC + 驱动换代的 KSU 符号，
# seqno 修复是改 C 代码不改配置，故 K2ES 与 K2E 配置相同），再对 K2ES 的 zip 和 Image 做 SHA256SUMS。
diff -u "$ROOT/configs/k1-209-baseline.config" "config-k2es-$KERNEL_VERSION.txt" || true
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K2ES-5.15.$KERNEL_VERSION-android13.zip" "Image-k2es-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
elif [ "${BUILD_SCOPE:-all}" = "k2p" ]; then
# k2p 单编：把 K2P 配置与仓库里的 K1 基线逐行打出来（人眼复核：只能是 CONFIG_KPM + 驱动换代的 KSU 符号，
# KP 是编后打进 Image 的二进制补丁，不改配置，故 K2P 与 K2D 配置相同），再对 K2P 的 zip 和 Image 做 SHA256SUMS。
# 注意：这里的 Image-k2p 是打过补丁的 oImage（patch_kp 已替换），SHA256SUMS 里记的就是打过补丁的 Image。
diff -u "$ROOT/configs/k1-209-baseline.config" "config-k2p-$KERNEL_VERSION.txt" || true
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K2P-5.15.$KERNEL_VERSION-android13.zip" "Image-k2p-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
elif [ "${BUILD_SCOPE:-all}" = "k2esp" ]; then
# k2esp 单编：把 K2ESP 配置与仓库里的 K1 基线逐行打出来（人眼复核：只能是 CONFIG_KPM + CONFIG_WQ_POWER_EFFICIENT_DEFAULT + CONFIG_EDAC + 驱动换代的 KSU 符号，
# seqno 修复是改 C 代码不改配置，故 K2ESP 与 K2E 配置相同），再对 K2ESP 的 zip 和 Image 做 SHA256SUMS。
# 注意：这里的 Image-k2esp 是打过补丁的 oImage（patch_kp 已替换），SHA256SUMS 里记的就是打过补丁的 Image。
diff -u "$ROOT/configs/k1-209-baseline.config" "config-k2esp-$KERNEL_VERSION.txt" || true
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K2ESP-5.15.$KERNEL_VERSION-android13.zip" "Image-k2esp-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
elif [ "${BUILD_SCOPE:-all}" = "k2es-knox" ]; then
# k2es-knox 单编：把 K2ES-Knox 配置与仓库里的 K1 基线逐行打出来（人眼复核：只能是 CONFIG_KPM + CONFIG_WQ_POWER_EFFICIENT_DEFAULT + CONFIG_EDAC + SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS + 驱动换代的 KSU 符号，
# seqno 修复是改 C 代码不改配置，故 K2ES-Knox 与 K2E 配置相比只多关掉的三项），再对 K2ES-Knox 的 zip 和 Image 做 SHA256SUMS。
diff -u "$ROOT/configs/k1-209-baseline.config" "config-k2es-knox-$KERNEL_VERSION.txt" || true
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K2ES-Knox-5.15.$KERNEL_VERSION-android13.zip" "Image-k2es-knox-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
elif [ "${BUILD_SCOPE:-all}" = "k2esp-knox" ]; then
# k2esp-knox 单编：把 K2ESP-Knox 配置与仓库里的 K1 基线逐行打出来（人眼复核：只能是 CONFIG_KPM + CONFIG_WQ_POWER_EFFICIENT_DEFAULT + CONFIG_EDAC + SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS + 驱动换代的 KSU 符号，
# seqno 修复是改 C 代码不改配置，故 K2ESP-Knox 与 K2E 配置相比只多关掉的三项），再对 K2ESP-Knox 的 zip 和 Image 做 SHA256SUMS。
# 注意：这里的 Image-k2esp-knox 是打过补丁的 oImage（patch_kp 已替换），SHA256SUMS 里记的就是打过补丁的 Image。
diff -u "$ROOT/configs/k1-209-baseline.config" "config-k2esp-knox-$KERNEL_VERSION.txt" || true
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K2ESP-Knox-5.15.$KERNEL_VERSION-android13.zip" "Image-k2esp-knox-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
elif [ "${BUILD_SCOPE:-all}" = "k2es-knox-189" ]; then
# k2es-knox-189 单编：把 K2ES-Knox-189 配置与 189 的 K1 基线逐行打出来（人眼复核：只能是 CONFIG_KPM + CONFIG_WQ_POWER_EFFICIENT_DEFAULT + CONFIG_EDAC + SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS + 驱动换代的 KSU 符号），
# 再对 K2ES-Knox-189 的 zip 和 Image 做 SHA256SUMS。注意：基线必须是 k1-189-baseline.config，不能用 209 基线。
diff -u "$ROOT/configs/k1-189-baseline.config" "config-k2es-knox-189-$KERNEL_VERSION.txt" || true
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K2ES-Knox-5.15.$KERNEL_VERSION-android13.zip" "Image-k2es-knox-189-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
elif [ "${BUILD_SCOPE:-all}" = "k2es-knox-189v2" ]; then
# k2es-knox-189v2 单编：把 189v2 配置与 189 的 K1 基线逐行打出来（人眼复核：只能是 CONFIG_KPM + CONFIG_WQ_POWER_EFFICIENT_DEFAULT + CONFIG_EDAC + SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS + v2 项 TMPFS_XATTR/PM_DEBUG/PM_SLEEP_DEBUG/CMDLINE/TCP_CONG_*/DEFAULT_TCP_CONG/DEFAULT_CUBIC/DEFAULT_RENO/DEFAULT_BBR + 驱动换代的 KSU 符号），
# 再对 189v2 的 zip 和 Image 做 SHA256SUMS。注意：基线必须是 k1-189-baseline.config，不能用 209 基线。
diff -u "$ROOT/configs/k1-189-baseline.config" "config-k2es-knox-189v2-$KERNEL_VERSION.txt" || true
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K2ES-Knox-v2-5.15.$KERNEL_VERSION-android13.zip" "Image-k2es-knox-189v2-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
elif [ "${BUILD_SCOPE:-all}" = "k2es-knox-209v2" ]; then
# k2es-knox-209v2 单编：把 209v2 配置与 209 的 K1 基线逐行打出来（人眼复核：只能是 CONFIG_KPM + CONFIG_WQ_POWER_EFFICIENT_DEFAULT + CONFIG_EDAC + SEC_MM/SAMSUNG_BINDER_MONITOR/SAMSUNG_FREECESS + v2 项 TCP_CONG_*/DEFAULT_TCP_CONG/DEFAULT_CUBIC/DEFAULT_RENO/DEFAULT_BBR + 驱动换代的 KSU 符号；TMPFS_XATTR/PM_DEBUG/CMDLINE 在 209 基线里已有，不算新增），
# 再对 209v2 的 zip 和 Image 做 SHA256SUMS。
diff -u "$ROOT/configs/k1-209-baseline.config" "config-k2es-knox-209v2-$KERNEL_VERSION.txt" || true
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K2ES-Knox-v2-5.15.$KERNEL_VERSION-android13.zip" "Image-k2es-knox-209v2-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
else
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K1-5.15.$KERNEL_VERSION-android13.zip" "Image-k1-$KERNEL_VERSION" > "SHA256SUMS-$KERNEL_VERSION")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-"$KERNEL_VERSION".txt "$WORKDIR"/build-*-"$KERNEL_VERSION".log "$WORKDIR"/SHA256SUMS-"$KERNEL_VERSION"
fi
echo "全部完成。产物在 $WORKDIR"
