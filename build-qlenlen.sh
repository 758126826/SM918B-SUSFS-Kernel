#!/bin/bash
# SM918B (SM8550 / dm3q) qlenlen-227 内核编译脚本 — 方案 B'
# 依据：work/BUILD_QLENLEN_227_2026-12-07.md，qlenlen 树已合并好（197→227），
#   SukiSU-Nova builtin 4bec532 + SUSFS v2.4.0 已装进树里，50_add 已手工移植，
#   PR #1072 已打上，SUSFS_LOGI_RL 已修，§7 省电已做，版本已改原厂 178。
# 做法（不要把 1.6 GB 的树整个推上去）：CI 只拉 qlenlen 公共仓库的基线提交
#   e464dfa090f262aef5a2911408cfdbe2578e7415（5.15.197），再打两张事先生成好的大补丁：
#   patches/qlenlen-227-lts.patch.xz（e464dfa→8a373fca6，197→227 合并结果）
#   patches/qlenlen-227-integration.patch.xz（8a373fca6→e68def91f，驱动+SUSFS+PR#1072+LOGI_RL+省电+版本178）
# 两张分开，CI 可以分步验（第一张后验 SUBLEVEL=227，第二张后验 178 和关键文件）。
# 用法：CI=true JOBS=4 ./build-qlenlen.sh（默认只编 K1，BUILD_SCOPE=k1；all 编 K1/K2/K3）
# 本脚本不等人输入：内存不足时直接失败退出，不会卡在 read 等 yes。
set -eu

ROOT="$(cd "$(dirname "$0")" && pwd)"
WORKDIR="${WORKDIR:-$ROOT/work}"
JOBS="${JOBS:-2}"
QLENLEN_REPO="https://github.com/qlenlen/android_kernel_samsung_sm8550"
QLENLEN_BASE="e464dfa090f262aef5a2911408cfdbe2578e7415"
QLENLEN_LTS="8a373fca6d02456a5477d603336ff06779094691"
QLENLEN_INTEGRATED="e68def91fdb7012ac057ed64afd02fdc4e283e7e"
LTS_PATCH="$ROOT/patches/qlenlen-227-lts.patch.xz"
INT_PATCH="$ROOT/patches/qlenlen-227-integration.patch.xz"
BPF_FIX_PATCH="$ROOT/patches/fix-bpf-cgroup-storage-qlenlen.patch"
# SHA-256：fix-bpf-cgroup-storage-qlenlen.patch ff833e1cef8cad3dbcdc49882526ed2e3b8dbca7214f92ec05e545d7b677f334
MERGE_MEMBERS_PATCH="$ROOT/patches/fix-qlenlen-merge-members.patch"
# SHA-256：fix-qlenlen-merge-members.patch 97834f953ffdf4dacb4ebefa0d8049b10cb823be2e8337343409a0fbacbeaa90
RMAP_FIX_PATCH="$ROOT/patches/fix-qlenlen-rmap-decl-after-stmt.patch"
# SHA-256：fix-qlenlen-rmap-decl-after-stmt.patch 568b0d12f8cfa086d55333556c5954722aafcc0ea4d50de3fb7573906323f420
DENTRY_FIX_PATCH="$ROOT/patches/fix-qlenlen-dentry-f2fs.patch"
# SHA-256：fix-qlenlen-dentry-f2fs.patch c1d7f27464bc6fed93b8ed5ff7d7229b20a135d8e87284c160764a83d8b8aadd
DATA_FIX_PATCH="$ROOT/patches/fix-qlenlen-f2fs-data-bio-list-lock.patch"
# SHA-256：fix-qlenlen-f2fs-data-bio-list-lock.patch 230af3b20500c8f0519911b7cbe9dacad8a8fbb02a36c0021fb643b006a81aa5
BLKCG_FIX_PATCH="$ROOT/patches/fix-qlenlen-blk-cgroup-online.patch"
# SHA-256：fix-qlenlen-blk-cgroup-online.patch 8b5e67f9609329c5b34a25fd82b92c782eb89bcad144afaefff69c4387e15b8a
SYSFS_FIX_PATCH="$ROOT/patches/fix-qlenlen-f2fs-sysfs.patch"
# SHA-256：fix-qlenlen-f2fs-sysfs.patch 34223fbd13abcab3f2aee9e1bebe0f9c867ee8172346bccabdd8944805f05064
ITS_FIX_PATCH="$ROOT/patches/fix-qlenlen-irq-gic-v3-its-l2addr.patch"
# SHA-256：fix-qlenlen-irq-gic-v3-its-l2addr.patch 161474b16db828ce997b8c349c5eb32ff63a8f912a1dc13dec0f0d187be4a54f
UFFD_FIX_PATCH="$ROOT/patches/fix-qlenlen-userfaultfd-any-mode-removed.patch"
# SHA-256：fix-qlenlen-userfaultfd-any-mode-removed.patch 95ad78054f4fe33b778c0a8d52cdc06f8285b0b67d38a2b857f9cbc955b81146
SCSI_FIX_PATCH="$ROOT/patches/fix-qlenlen-scsi-tagset-refcnt.patch"
# SHA-256：fix-qlenlen-scsi-tagset-refcnt.patch dec03f0c2e69a36834590514fc14626d1f4b520ef6048f63dd75c4ce30c40fc5
SPI_FIX_PATCH="$ROOT/patches/fix-qlenlen-spi-device-match-data-const.patch"
# SHA-256：fix-qlenlen-spi-device-match-data-const.patch 93a85dffd50d5665052d76e04d553b4ecb09bff1c37c63e63e414a4416968d30
SND_FIX_PATCH="$ROOT/patches/fix-qlenlen-snd-fasync-helper.patch"
# SHA-256：fix-qlenlen-snd-fasync-helper.patch b202ea66e00fe288123411c8b77fcb675ea6e5506220fde2ed9cf9ac4e302b8b
CTL_FIX_PATCH="$ROOT/patches/fix-qlenlen-snd-ctl-fasync.patch"
# SHA-256：fix-qlenlen-snd-ctl-fasync.patch 29e7d7ffcf5923d40b326a1f46eddd2f1c0f80b5704373c850ef8d8ef2d811d6
HID_FIX_PATCH="$ROOT/patches/fix-qlenlen-f-accessory-hid.patch"
# SHA-256：fix-qlenlen-f-accessory-hid.patch 1703281bebb2584e4943e5ef914a8e23d4d6f92429178f22448ffe167a8c36e4
I2C_FIX_PATCH="$ROOT/patches/fix-qlenlen-i2c-debugfs.patch"
# SHA-256：fix-qlenlen-i2c-debugfs.patch 04da171f5d2c99b9713e95213adceff8eb091caac0bdacbe97c84d42ad6a453a
DMVERITY_FIX_PATCH="$ROOT/patches/fix-qlenlen-dm-verity-debug-atomic.patch"
# SHA-256：fix-qlenlen-dm-verity-debug-atomic.patch 713bf20c6b449c09cf21659f671d2bbe886d9eb375968594534d162fb5fe6f22
RPMSG_FIX_PATCH="$ROOT/patches/fix-qlenlen-rpmsg-driver-override-const.patch"
# SHA-256：fix-qlenlen-rpmsg-driver-override-const.patch 2df7ffaaa89aa8c9f671100b6ba94435a70c53308ee060abd3682cb6d45aaf45
ROUTE_FIX_PATCH="$ROOT/patches/fix-qlenlen-route-unused-label.patch"
# SHA-256：fix-qlenlen-route-unused-label.patch 853a11db30def4cbe35a66d8b9afc99ae7e0bb2d23e799fdec60e5d4bfcd8d34
IP6TUNNEL_FIX_PATCH="$ROOT/patches/fix-qlenlen-ip6-tunnel-dev-stats.patch"
# SHA-256：fix-qlenlen-ip6-tunnel-dev-stats.patch 5196b4bb70172e72ef7cf201abb1f8c62d02a19245cd548fd5255cfb9fd7776c
SCTP_FIX_PATCH="$ROOT/patches/fix-qlenlen-sctp-init-member.patch"
# SHA-256：fix-qlenlen-sctp-init-member.patch 355b8b1513df088d385a8c30847a2d175f983898ea01535a2dee6ba850510885
SNDUSB_FIX_PATCH="$ROOT/patches/fix-qlenlen-snd-usb-clock-ref.patch"
# SHA-256：fix-qlenlen-snd-usb-clock-ref.patch a9c1da4e35f1b0dc823f694ba9d6923b06660a3ef763bb7a11f7114e2b5b19b1
SNDUSBDECL_FIX_PATCH="$ROOT/patches/fix-qlenlen-snd-usb-clock-ref-decl.patch"
# SHA-256：fix-qlenlen-snd-usb-clock-ref-decl.patch 958f3a10c61b0d61ed39dcfab1aae93b1b522646cbecee9077549fc7c5d3a817
SNDUSBUNUSED_FIX_PATCH="$ROOT/patches/fix-qlenlen-snd-usb-init-sample-rate-unused.patch"
# SHA-256：fix-qlenlen-snd-usb-init-sample-rate-unused.patch af6cb6b02b80b47ddda1685e3b6eb060178fb15c22f71a1db733604ffea6dc1c
SNDUSBINC_FIX_PATCH="$ROOT/patches/fix-qlenlen-snd-usb-implicit-pcm-include.patch"
# SHA-256：fix-qlenlen-snd-usb-implicit-pcm-include.patch c4558ed523beca12df86b57c815b757e435b0d84de6d6b220217b53aac4d1862
RPMSGRXDONE_FIX_PATCH="$ROOT/patches/fix-qlenlen-rpmsg-rx-done.patch"
# SHA-256：fix-qlenlen-rpmsg-rx-done.patch c263961f5351495f964a56abc21eab29204bf2a05698b830fe8965049f210501
# SHA-256（2026-12-07 生成时核对过）：
#   qlenlen-227-lts.patch.xz         6a4f2176e73301c892696c7f07e67b1c0f0029a922a02544b0194006987af6c4
#   qlenlen-227-integration.patch.xz ab838f0ffe7ce05eb4007e4d0f1ab88b6347219076ef919bcfb8da6ce6c33095
DEFCONFIG="gki_defconfig"
SRC_DIR="kernel_qlenlen-227"
STOCK_REL="5.15.178-android13-8-31998796-abS918BXXS8EZA1"

mkdir -p "$WORKDIR"
cd "$WORKDIR"

echo "== 环境：编 qlenlen-227，方案 B'（基线 197 + 两张大补丁） =="
nproc; free -h; df -h .
MEM_GB=$(free -g | awk '/^Mem:/{print $2}')
if [ "${CI:-}" != "true" ] && [ "$MEM_GB" -lt 16 ] && [ "${ALLOW_LOW_MEM:-}" != "1" ]; then
  echo "FAIL: 内存 ${MEM_GB}GiB，低于规格推荐的 16GiB。"
  exit 1
fi

[ -f "$LTS_PATCH" ] || { echo "FAIL: 找不到 $LTS_PATCH"; exit 1; }
[ -f "$INT_PATCH" ] || { echo "FAIL: 找不到 $INT_PATCH"; exit 1; }
echo "== 补丁 SHA-256 核对 =="
sha256sum "$LTS_PATCH" | grep -q "^6a4f2176e73301c892696c7f07e67b1c0f0029a922a02544b0194006987af6c4" || { echo "FAIL: lts 补丁 SHA-256 不对"; exit 1; }
sha256sum "$INT_PATCH" | grep -q "^ab838f0ffe7ce05eb4007e4d0f1ab88b6347219076ef919bcfb8da6ce6c33095" || { echo "FAIL: integration 补丁 SHA-256 不对"; exit 1; }
[ -f "$BPF_FIX_PATCH" ] || { echo "FAIL: 找不到 $BPF_FIX_PATCH"; exit 1; }
sha256sum "$BPF_FIX_PATCH" | grep -q "^ff833e1cef8cad3dbcdc49882526ed2e3b8dbca7214f92ec05e545d7b677f334" || { echo "FAIL: bpf 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$MERGE_MEMBERS_PATCH" ] || { echo "FAIL: 找不到 $MERGE_MEMBERS_PATCH"; exit 1; }
sha256sum "$MERGE_MEMBERS_PATCH" | grep -q "^97834f953ffdf4dacb4ebefa0d8049b10cb823be2e8337343409a0fbacbeaa90" || { echo "FAIL: 合并成员修复补丁 SHA-256 不对"; exit 1; }
[ -f "$RMAP_FIX_PATCH" ] || { echo "FAIL: 找不到 $RMAP_FIX_PATCH"; exit 1; }
sha256sum "$RMAP_FIX_PATCH" | grep -q "^568b0d12f8cfa086d55333556c5954722aafcc0ea4d50de3fb7573906323f420" || { echo "FAIL: rmap 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$DENTRY_FIX_PATCH" ] || { echo "FAIL: 找不到 $DENTRY_FIX_PATCH"; exit 1; }
sha256sum "$DENTRY_FIX_PATCH" | grep -q "^c1d7f27464bc6fed93b8ed5ff7d7229b20a135d8e87284c160764a83d8b8aadd" || { echo "FAIL: dentry/f2fs 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$DATA_FIX_PATCH" ] || { echo "FAIL: 找不到 $DATA_FIX_PATCH"; exit 1; }
sha256sum "$DATA_FIX_PATCH" | grep -q "^230af3b20500c8f0519911b7cbe9dacad8a8fbb02a36c0021fb643b006a81aa5" || { echo "FAIL: f2fs data 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$BLKCG_FIX_PATCH" ] || { echo "FAIL: 找不到 $BLKCG_FIX_PATCH"; exit 1; }
sha256sum "$BLKCG_FIX_PATCH" | grep -q "^8b5e67f9609329c5b34a25fd82b92c782eb89bcad144afaefff69c4387e15b8a" || { echo "FAIL: blk-cgroup 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$SYSFS_FIX_PATCH" ] || { echo "FAIL: 找不到 $SYSFS_FIX_PATCH"; exit 1; }
sha256sum "$SYSFS_FIX_PATCH" | grep -q "^34223fbd13abcab3f2aee9e1bebe0f9c867ee8172346bccabdd8944805f05064" || { echo "FAIL: f2fs sysfs 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$ITS_FIX_PATCH" ] || { echo "FAIL: 找不到 $ITS_FIX_PATCH"; exit 1; }
sha256sum "$ITS_FIX_PATCH" | grep -q "^161474b16db828ce997b8c349c5eb32ff63a8f912a1dc13dec0f0d187be4a54f" || { echo "FAIL: irq-gic-v3-its 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$UFFD_FIX_PATCH" ] || { echo "FAIL: 找不到 $UFFD_FIX_PATCH"; exit 1; }
sha256sum "$UFFD_FIX_PATCH" | grep -q "^95ad78054f4fe33b778c0a8d52cdc06f8285b0b67d38a2b857f9cbc955b81146" || { echo "FAIL: userfaultfd 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$SCSI_FIX_PATCH" ] || { echo "FAIL: 找不到 $SCSI_FIX_PATCH"; exit 1; }
sha256sum "$SCSI_FIX_PATCH" | grep -q "^dec03f0c2e69a36834590514fc14626d1f4b520ef6048f63dd75c4ce30c40fc5" || { echo "FAIL: scsi tagset 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$SPI_FIX_PATCH" ] || { echo "FAIL: 找不到 $SPI_FIX_PATCH"; exit 1; }
sha256sum "$SPI_FIX_PATCH" | grep -q "^93a85dffd50d5665052d76e04d553b4ecb09bff1c37c63e63e414a4416968d30" || { echo "FAIL: spi 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$SND_FIX_PATCH" ] || { echo "FAIL: 找不到 $SND_FIX_PATCH"; exit 1; }
sha256sum "$SND_FIX_PATCH" | grep -q "^b202ea66e00fe288123411c8b77fcb675ea6e5506220fde2ed9cf9ac4e302b8b" || { echo "FAIL: snd fasync 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$CTL_FIX_PATCH" ] || { echo "FAIL: 找不到 $CTL_FIX_PATCH"; exit 1; }
sha256sum "$CTL_FIX_PATCH" | grep -q "^29e7d7ffcf5923d40b326a1f46eddd2f1c0f80b5704373c850ef8d8ef2d811d6" || { echo "FAIL: snd control 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$HID_FIX_PATCH" ] || { echo "FAIL: 找不到 $HID_FIX_PATCH"; exit 1; }
sha256sum "$HID_FIX_PATCH" | grep -q "^1703281bebb2584e4943e5ef914a8e23d4d6f92429178f22448ffe167a8c36e4" || { echo "FAIL: f_accessory hid 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$I2C_FIX_PATCH" ] || { echo "FAIL: 找不到 $I2C_FIX_PATCH"; exit 1; }
sha256sum "$I2C_FIX_PATCH" | grep -q "^04da171f5d2c99b9713e95213adceff8eb091caac0bdacbe97c84d42ad6a453a" || { echo "FAIL: i2c debugfs 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$DMVERITY_FIX_PATCH" ] || { echo "FAIL: 找不到 $DMVERITY_FIX_PATCH"; exit 1; }
sha256sum "$DMVERITY_FIX_PATCH" | grep -q "^713bf20c6b449c09cf21659f671d2bbe886d9eb375968594534d162fb5fe6f22" || { echo "FAIL: dm-verity debug atomic 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$RPMSG_FIX_PATCH" ] || { echo "FAIL: 找不到 $RPMSG_FIX_PATCH"; exit 1; }
sha256sum "$RPMSG_FIX_PATCH" | grep -q "^2df7ffaaa89aa8c9f671100b6ba94435a70c53308ee060abd3682cb6d45aaf45" || { echo "FAIL: rpmsg 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$ROUTE_FIX_PATCH" ] || { echo "FAIL: 找不到 $ROUTE_FIX_PATCH"; exit 1; }
sha256sum "$ROUTE_FIX_PATCH" | grep -q "^853a11db30def4cbe35a66d8b9afc99ae7e0bb2d23e799fdec60e5d4bfcd8d34" || { echo "FAIL: route 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$IP6TUNNEL_FIX_PATCH" ] || { echo "FAIL: 找不到 $IP6TUNNEL_FIX_PATCH"; exit 1; }
sha256sum "$IP6TUNNEL_FIX_PATCH" | grep -q "^5196b4bb70172e72ef7cf201abb1f8c62d02a19245cd548fd5255cfb9fd7776c" || { echo "FAIL: ip6_tunnel 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$SCTP_FIX_PATCH" ] || { echo "FAIL: 找不到 $SCTP_FIX_PATCH"; exit 1; }
sha256sum "$SCTP_FIX_PATCH" | grep -q "^355b8b1513df088d385a8c30847a2d175f983898ea01535a2dee6ba850510885" || { echo "FAIL: sctp 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$SNDUSB_FIX_PATCH" ] || { echo "FAIL: 找不到 $SNDUSB_FIX_PATCH"; exit 1; }
sha256sum "$SNDUSB_FIX_PATCH" | grep -q "^a9c1da4e35f1b0dc823f694ba9d6923b06660a3ef763bb7a11f7114e2b5b19b1" || { echo "FAIL: snd-usb clock-ref 修复补丁 SHA-256 不对"; exit 1; }
[ -f "$SNDUSBDECL_FIX_PATCH" ] || { echo "FAIL: 找不到 $SNDUSBDECL_FIX_PATCH"; exit 1; }
sha256sum "$SNDUSBDECL_FIX_PATCH" | grep -q "^958f3a10c61b0d61ed39dcfab1aae93b1b522646cbecee9077549fc7c5d3a817" || { echo "FAIL: snd-usb clock-ref 前置声明补丁 SHA-256 不对"; exit 1; }
[ -f "$SNDUSBUNUSED_FIX_PATCH" ] || { echo "FAIL: 找不到 $SNDUSBUNUSED_FIX_PATCH"; exit 1; }
sha256sum "$SNDUSBUNUSED_FIX_PATCH" | grep -q "^af6cb6b02b80b47ddda1685e3b6eb060178fb15c22f71a1db733604ffea6dc1c" || { echo "FAIL: snd-usb init_sample_rate 删除补丁 SHA-256 不对"; exit 1; }
[ -f "$SNDUSBINC_FIX_PATCH" ] || { echo "FAIL: 找不到 $SNDUSBINC_FIX_PATCH"; exit 1; }
sha256sum "$SNDUSBINC_FIX_PATCH" | grep -q "^c4558ed523beca12df86b57c815b757e435b0d84de6d6b220217b53aac4d1862" || { echo "FAIL: snd-usb implicit pcm include 补丁 SHA-256 不对"; exit 1; }
[ -f "$RPMSGRXDONE_FIX_PATCH" ] || { echo "FAIL: 找不到 $RPMSGRXDONE_FIX_PATCH"; exit 1; }
sha256sum "$RPMSGRXDONE_FIX_PATCH" | grep -q "^c263961f5351495f964a56abc21eab29204bf2a05698b830fe8965049f210501" || { echo "FAIL: rpmsg rx_done 补丁 SHA-256 不对"; exit 1; }

# ---------- 1. 拉基线 197 ----------
if [ ! -d "$SRC_DIR" ]; then
  git clone "$QLENLEN_REPO" "$SRC_DIR"
fi
cd "$SRC_DIR"
git checkout "$QLENLEN_BASE" 2>/dev/null || git checkout -q "$QLENLEN_BASE"
echo "== 基线校验：必须是 5.15.197 =="
grep -E '^(VERSION|PATCHLEVEL|SUBLEVEL|EXTRAVERSION)' Makefile
[ "$(grep '^SUBLEVEL' Makefile | awk '{print $3}')" = "197" ] || { echo "FAIL: 基线 SUBLEVEL 不是 197"; exit 1; }
git rev-parse HEAD | tee "$WORKDIR/kernel_commit-qlenlen-227.txt"

# ---------- 2. 打两张大补丁，分步验 ----------
echo "== 打 LTS 补丁（197→227） =="
xz -dc "$LTS_PATCH" | git apply --check -v - || { echo "FAIL: LTS 补丁打不上，停止"; exit 1; }
xz -dc "$LTS_PATCH" | git apply -v -
[ "$(grep '^SUBLEVEL' Makefile | awk '{print $3}')" = "227" ] || { echo "FAIL: 打完 LTS 补丁 SUBLEVEL 不是 227"; exit 1; }
echo "LTS 补丁已打上，SUBLEVEL=227"

echo "== 打集成补丁（驱动+SUSFS+PR#1072+LOGI_RL+省电+版本178） =="
xz -dc "$INT_PATCH" | git apply --check -v - || { echo "FAIL: 集成补丁打不上，停止"; exit 1; }
xz -dc "$INT_PATCH" | git apply -v -
[ "$(grep '^SUBLEVEL' Makefile | awk '{print $3}')" = "178" ] || { echo "FAIL: 打完集成补丁 SUBLEVEL 不是 178"; exit 1; }
grep -q 'LOCALVERSION="-android13-8-31998796-abS918BXXS8EZA1"' "arch/arm64/configs/$DEFCONFIG" || grep -q 'CONFIG_LOCALVERSION="-android13-8-31998796-abS918BXXS8EZA1"' "arch/arm64/configs/$DEFCONFIG" || { echo "FAIL: LOCALVERSION 不是原厂串"; exit 1; }
echo "== 只验不重复打：驱动、SUSFS、PR#1072、LOGI_RL 都在，缺一项就 FAIL =="
[ -d drivers/kernelsu ] || { echo "FAIL: drivers/kernelsu 不在"; exit 1; }
[ -f fs/susfs.c ] && [ -f include/linux/susfs.h ] && [ -f include/linux/susfs_def.h ] || { echo "FAIL: susfs.c / susfs.h / susfs_def.h 有缺失"; exit 1; }
grep -q "DEFINE_STATIC_KEY_TRUE(ksu_su_compat_enabled)" drivers/kernelsu/feature/sucompat.c || { echo "FAIL: PR #1072 没落盘"; exit 1; }
grep -q "SUSFS_LOGI_RL" fs/susfs.c || { echo "FAIL: SUSFS_LOGI_RL 没修"; exit 1; }
grep -q "config KSU_SUSFS" drivers/kernelsu/Kconfig || { echo "FAIL: 驱动里没有 KSU_SUSFS 菜单"; exit 1; }
echo "== 打 bpf 修复补丁（Run #6：5.15.221 合并把 bpf_map_owner 加在 182 行，定义却留在 638 行） =="
git apply --check -v "$BPF_FIX_PATCH" || { echo "FAIL: bpf 修复补丁打不上，停止"; exit 1; }
git apply -v "$BPF_FIX_PATCH"
grep -n "enum bpf_cgroup_storage_type" include/linux/bpf.h | head -1
[ "$(grep -n 'enum bpf_cgroup_storage_type' include/linux/bpf.h | head -1 | cut -d: -f1)" -lt "$(grep -n 'struct bpf_map_owner' include/linux/bpf.h | head -1 | cut -d: -f1)" ] || { echo "FAIL: bpf 修复后定义还在使用后面"; exit 1; }
echo "bpf 修复补丁已打上，定义在结构前面了"
echo "== 打合并成员修复补丁（Run #7：LTS 合并漏了 request_sock.timeout 和 page.pt_share_count 两个成员） =="
git apply --check -v "$MERGE_MEMBERS_PATCH" || { echo "FAIL: 合并成员修复补丁打不上，停止"; exit 1; }
git apply -v "$MERGE_MEMBERS_PATCH"
grep -q "u32.*timeout;" include/net/request_sock.h || { echo "FAIL: request_sock.timeout 没补上"; exit 1; }
grep -q "atomic_t pt_share_count;" include/linux/mm_types.h || { echo "FAIL: page.pt_share_count 没补上"; exit 1; }
echo "合并成员修复补丁已打上"
echo "== 打 rmap 修复补丁（Run #8：mm/rmap.c:825 声明在语句后面，-Werror） =="
git apply --check -v "$RMAP_FIX_PATCH" || { echo "FAIL: rmap 修复补丁打不上，停止"; exit 1; }
git apply -v "$RMAP_FIX_PATCH"
echo "rmap 修复补丁已打上"
echo "== 打 dentry/f2fs 修复补丁（Run #11：dentry_init_security 参数多一个，f2fs 三处 init_rwsem 类型错） =="
git apply --check -v "$DENTRY_FIX_PATCH" || { echo "FAIL: dentry/f2fs 修复补丁打不上，停止"; exit 1; }
git apply -v "$DENTRY_FIX_PATCH"
grep -q "init_f2fs_rwsem(&sbi->cp_global_sem)" fs/f2fs/super.c || { echo "FAIL: f2fs cp_global_sem 没改成 init_f2fs_rwsem"; exit 1; }
! grep -q "xattr_name" include/linux/lsm_hook_defs.h || { echo "FAIL: lsm_hook_defs.h 里 xattr_name 还在"; exit 1; }
echo "dentry/f2fs 修复补丁已打上"
echo "== 打 f2fs data 修复补丁（Run #13：data.c 里 bio_list_lock 用错了锁函数） =="
git apply --check -v "$DATA_FIX_PATCH" || { echo "FAIL: f2fs data 修复补丁打不上，停止"; exit 1; }
git apply -v "$DATA_FIX_PATCH"
grep -q "f2fs_down_write(&io->bio_list_lock)" fs/f2fs/data.c || { echo "FAIL: data.c 里 bio_list_lock 没改成 f2fs_down_write"; exit 1; }
echo "f2fs data 修复补丁已打上"
echo "== 打 blk-cgroup 修复补丁（Run #13：blkg_policy_data 缺 online 成员） =="
git apply --check -v "$BLKCG_FIX_PATCH" || { echo "FAIL: blk-cgroup 修复补丁打不上，停止"; exit 1; }
git apply -v "$BLKCG_FIX_PATCH"
grep -qE "bool[[:space:]]+online;" include/linux/blk-cgroup.h || { echo "FAIL: blk-cgroup.h 里 online 成员没加上"; exit 1; }
echo "blk-cgroup 修复补丁已打上"
echo "== 打 f2fs sysfs 修复补丁（Run #14：F2FS_RW_ATTR_640 少传一个参数，gc_thread 当指针用） =="
git apply --check -v "$SYSFS_FIX_PATCH" || { echo "FAIL: f2fs sysfs 修复补丁打不上，停止"; exit 1; }
git apply -v "$SYSFS_FIX_PATCH"
grep -q "sbi->gc_thread.f2fs_gc_task" fs/f2fs/sysfs.c || { echo "FAIL: sysfs.c 里 gc_thread 没改成结构体访问"; exit 1; }
grep -q "sizeof_field(struct struct_name, elname))" fs/f2fs/sysfs.c || { echo "FAIL: sysfs.c 里 F2FS_RW_ATTR_640 没补上 sizeof_field"; exit 1; }
echo "f2fs sysfs 修复补丁已打上"
echo "== 打 irq-gic-v3-its 修复补丁（Run #16：l2addr 声明在合并时丢了） =="
git apply --check -v "$ITS_FIX_PATCH" || { echo "FAIL: irq-gic-v3-its 修复补丁打不上，停止"; exit 1; }
git apply -v "$ITS_FIX_PATCH"
grep -q "void \*l2addr;" drivers/irqchip/irq-gic-v3-its.c || { echo "FAIL: irq-gic-v3-its.c 里 l2addr 声明没加上"; exit 1; }
echo "irq-gic-v3-its 修复补丁已打上"
echo "== 打 userfaultfd 修复补丁（Run #17：any_mode_removed 声明在合并时丢了） =="
git apply --check -v "$UFFD_FIX_PATCH" || { echo "FAIL: userfaultfd 修复补丁打不上，停止"; exit 1; }
git apply -v "$UFFD_FIX_PATCH"
grep -q "const bool any_mode_removed" fs/userfaultfd.c || { echo "FAIL: userfaultfd.c 里 any_mode_removed 声明没加上"; exit 1; }
echo "userfaultfd 修复补丁已打上"
echo "== 打 scsi tagset 修复补丁（Run #19：tagset_refcnt 成员与 scsi_mq_free_tags 在合并时丢了） =="
git apply --check -v "$SCSI_FIX_PATCH" || { echo "FAIL: scsi tagset 修复补丁打不上，停止"; exit 1; }
git apply -v "$SCSI_FIX_PATCH"
grep -q "tagset_refcnt" include/scsi/scsi_host.h || { echo "FAIL: scsi_host.h 里 tagset_refcnt 成员没加上"; exit 1; }
grep -q "scsi_mq_free_tags" drivers/scsi/scsi_priv.h || { echo "FAIL: scsi_priv.h 里 scsi_mq_free_tags 声明没加上"; exit 1; }
grep -q "void scsi_mq_free_tags" drivers/scsi/scsi_lib.c || { echo "FAIL: scsi_lib.c 里 scsi_mq_free_tags 定义没加上"; exit 1; }
echo "scsi tagset 修复补丁已打上"
echo "== 打 spi 修复补丁（Run #19：device_get_match_data 参数没加 const，dev_fwnode 也是旧版） =="
git apply --check -v "$SPI_FIX_PATCH" || { echo "FAIL: spi 修复补丁打不上，停止"; exit 1; }
git apply -v "$SPI_FIX_PATCH"
grep -q "device_get_match_data(const struct device \*dev)" include/linux/property.h || { echo "FAIL: property.h 里 device_get_match_data 声明没改成 const"; exit 1; }
grep -q "__dev_fwnode_const" include/linux/property.h || { echo "FAIL: property.h 里 __dev_fwnode_const 没加上"; exit 1; }
grep -q "spi_get_device_match_data" include/linux/spi/spi.h || { echo "FAIL: spi.h 里 spi_get_device_match_data 声明没加上"; exit 1; }
echo "spi 修复补丁已打上"
echo "== 打 snd fasync 修复补丁（Run #20：pcm_native/control 还在调旧的 fasync_helper，类型对不上） =="
git apply --check -v "$SND_FIX_PATCH" || { echo "FAIL: snd fasync 修复补丁打不上，停止"; exit 1; }
git apply -v "$SND_FIX_PATCH"
grep -q "snd_fasync_helper(fd, file, on, &runtime->fasync)" sound/core/pcm_native.c || { echo "FAIL: pcm_native.c 里 snd_fasync_helper 没改上"; exit 1; }
grep -q "snd_fasync_helper(fd, file, on, &ctl->fasync)" sound/core/control.c || { echo "FAIL: control.c 里 snd_fasync_helper 没改上"; exit 1; }
echo "snd fasync 修复补丁已打上"
echo "== 打 snd control 修复补丁（Run #21：control.h 的 fasync 字段还是旧类型，control.c 两处 kill_fasync 没换新函数，release 里缺 snd_fasync_free） =="
git apply --check -v "$CTL_FIX_PATCH" || { echo "FAIL: snd control 修复补丁打不上，停止"; exit 1; }
git apply -v "$CTL_FIX_PATCH"
grep -q "struct snd_fasync \*fasync;" include/sound/control.h || { echo "FAIL: control.h 里 fasync 字段没改成 snd_fasync"; exit 1; }
grep -q "snd_kill_fasync(ctl->fasync, SIGIO, POLL_IN);" sound/core/control.c || { echo "FAIL: control.c 里 snd_kill_fasync(POLL_IN) 没改上"; exit 1; }
grep -q "snd_kill_fasync(ctl->fasync, SIGIO, POLL_ERR);" sound/core/control.c || { echo "FAIL: control.c 里 snd_kill_fasync(POLL_ERR) 没改上"; exit 1; }
grep -q "snd_fasync_free(ctl->fasync);" sound/core/control.c || { echo "FAIL: control.c 里 snd_fasync_free 没加上"; exit 1; }
echo "snd control 修复补丁已打上"
echo "== 打 f_accessory hid 修复补丁（Run #21：hid_report_raw_event 新版要 6 个参数，f_accessory 还在传 5 个，三星 209 树传的是 length, length, 1） =="
git apply --check -v "$HID_FIX_PATCH" || { echo "FAIL: f_accessory hid 修复补丁打不上，停止"; exit 1; }
git apply -v "$HID_FIX_PATCH"
grep -q "hid_report_raw_event(hid->hid, HID_INPUT_REPORT, req->buf, length, length, 1);" drivers/usb/gadget/function/f_accessory.c || { echo "FAIL: f_accessory.c 里 hid_report_raw_event 没改成 6 参数"; exit 1; }
echo "f_accessory hid 修复补丁已打上"
echo "== 打 i2c debugfs 修复补丁（Run #22 诊断：i2c_adapter 缺 debugfs 成员，缺 debugfs.h 引用和 i2c_debugfs_root） =="
git apply --check -v "$I2C_FIX_PATCH" || { echo "FAIL: i2c debugfs 修复补丁打不上，停止"; exit 1; }
git apply -v "$I2C_FIX_PATCH"
grep -q "struct dentry \*debugfs;" include/linux/i2c.h || { echo "FAIL: i2c.h 里 debugfs 成员没加上"; exit 1; }
grep -q 'i2c_debugfs_root = debugfs_create_dir("i2c", NULL);' drivers/i2c/i2c-core-base.c || { echo "FAIL: i2c-core-base.c 里 debugfs_create_dir 没加上"; exit 1; }
echo "i2c debugfs 修复补丁已打上"
echo "== 打 dm-verity debug atomic 修复补丁（Run #22 诊断：corrupted_errs 是 atomic_t，不能直接比较和自增） =="
git apply --check -v "$DMVERITY_FIX_PATCH" || { echo "FAIL: dm-verity debug atomic 修复补丁打不上，停止"; exit 1; }
git apply -v "$DMVERITY_FIX_PATCH"
grep -q "atomic_read(&v->corrupted_errs)" drivers/md/dm-verity-debug.c || { echo "FAIL: dm-verity-debug.c 里 atomic_read 没改上"; exit 1; }
grep -q "atomic_inc(&v->corrupted_errs);" drivers/md/dm-verity-debug.c || { echo "FAIL: dm-verity-debug.c 里 atomic_inc 没改上"; exit 1; }
echo "dm-verity debug atomic 修复补丁已打上"
echo "== 打 rpmsg const 修复补丁（Run #22 诊断：driver_override 应为 const char *，上游已改） =="
git apply --check -v "$RPMSG_FIX_PATCH" || { echo "FAIL: rpmsg 修复补丁打不上，停止"; exit 1; }
git apply -v "$RPMSG_FIX_PATCH"
grep -q "const char \*driver_override;" include/linux/rpmsg.h || { echo "FAIL: rpmsg.h 里 driver_override 没改成 const"; exit 1; }
echo "rpmsg const 修复补丁已打上"
echo "== 打 route unused-label 修复补丁（Run #22 诊断：CONFIG_IP_ROUTE_MULTIPATH 没开时 out: 标签没人用；只把标签包进条件编译，不改行为） =="
git apply --check -v "$ROUTE_FIX_PATCH" || { echo "FAIL: route 修复补丁打不上，停止"; exit 1; }
git apply -v "$ROUTE_FIX_PATCH"
sed -n '/update_or_create_fnhe(nhc, fl4->daddr, 0, mtu, lock,/,/rcu_read_unlock/p' net/ipv4/route.c | grep -q "#ifdef CONFIG_IP_ROUTE_MULTIPATH" || { echo "FAIL: route.c 里 out: 标签没包进条件编译"; exit 1; }
echo "route unused-label 修复补丁已打上"
echo "== 打 ip6_tunnel DEV_STATS 修复补丁（Run #22 诊断：netdevice.h 缺 NET_DEV_STAT/DEV_STATS 宏，ip6_tunnel.c 缺 nh 声明和赋值；照抄上游） =="
git apply --check -v "$IP6TUNNEL_FIX_PATCH" || { echo "FAIL: ip6_tunnel 修复补丁打不上，停止"; exit 1; }
git apply -v "$IP6TUNNEL_FIX_PATCH"
grep -q "NET_DEV_STAT(rx_packets);" include/linux/netdevice.h || { echo "FAIL: netdevice.h 里 NET_DEV_STAT 没改上"; exit 1; }
grep -q "#define DEV_STATS_INC" include/linux/netdevice.h || { echo "FAIL: netdevice.h 里 DEV_STATS_INC 没加上"; exit 1; }
grep -q "int nh, err;" net/ipv6/ip6_tunnel.c || { echo "FAIL: ip6_tunnel.c 里 int nh 声明没加上"; exit 1; }
grep -q "nh = skb_network_header(skb) - skb->head;" net/ipv6/ip6_tunnel.c || { echo "FAIL: ip6_tunnel.c 里 nh 赋值没加上"; exit 1; }
echo "ip6_tunnel DEV_STATS 修复补丁已打上"
echo "== 打 sctp init 成员修复补丁（Run #22 诊断：struct ip_ct_sctp 缺 init[IP_CT_DIR_MAX] 成员，上游有） =="
git apply --check -v "$SCTP_FIX_PATCH" || { echo "FAIL: sctp 修复补丁打不上，停止"; exit 1; }
git apply -v "$SCTP_FIX_PATCH"
grep -q "u8 init\[IP_CT_DIR_MAX\];" include/linux/netfilter/nf_conntrack_sctp.h || { echo "FAIL: nf_conntrack_sctp.h 里 init 成员没加上"; exit 1; }
echo "sctp init 成员修复补丁已打上"
echo "== 打 snd-usb clock-ref 修复补丁（Run #22 诊断：声卡 USB 时钟引用特性只剩调用、定义丢了；把上游的 clock_ref 机制整个移植回来） =="
git apply --check -v "$SNDUSB_FIX_PATCH" || { echo "FAIL: snd-usb clock-ref 修复补丁打不上，停止"; exit 1; }
git apply -v "$SNDUSB_FIX_PATCH"
grep -q "struct snd_usb_clock_ref \*clock_ref;" sound/usb/card.h || { echo "FAIL: card.h 里 clock_ref 成员没加上"; exit 1; }
grep -q "QUIRK_FLAG_FIXED_RATE" sound/usb/usbaudio.h || { echo "FAIL: usbaudio.h 里 QUIRK_FLAG_FIXED_RATE 没加上"; exit 1; }
grep -q "update_clock_ref_rate" sound/usb/endpoint.c || { echo "FAIL: endpoint.c 里 update_clock_ref_rate 没加上"; exit 1; }
grep -q "snd_usb_pcm_has_fixed_rate" sound/usb/pcm.c || { echo "FAIL: pcm.c 里 snd_usb_pcm_has_fixed_rate 没加上"; exit 1; }
echo "snd-usb clock-ref 修复补丁已打上"
echo "== 打 snd-usb clock-ref 前置声明补丁（Run #23：P7 把定义插在 init_sample_rate 之后，但 qlenlen 树里 set_params 在 init_sample_rate 前面，导致 1411/1428 两处调用跑到定义前面；补一行前置声明） =="
git apply --check -v "$SNDUSBDECL_FIX_PATCH" || { echo "FAIL: snd-usb clock-ref 前置声明补丁打不上，停止"; exit 1; }
git apply -v "$SNDUSBDECL_FIX_PATCH"
grep -q "struct snd_usb_endpoint \*ep);" sound/usb/endpoint.c || { echo "FAIL: endpoint.c 里 update_clock_ref_rate 前置声明没加上"; exit 1; }
echo "snd-usb clock-ref 前置声明补丁已打上"
echo "== 打 snd-usb init_sample_rate 删除补丁（Run #24：init_sample_rate 没人调用，-Werror 报 unused-function；qlenlen 树没有上游的 snd_usb_endpoint_prepare，它是唯一的调用者，端点配置走三星自己的 configure，set_params 已调 update_clock_ref_rate，所以这是合并带来的死代码，删掉） =="
git apply --check -v "$SNDUSBUNUSED_FIX_PATCH" || { echo "FAIL: snd-usb init_sample_rate 删除补丁打不上，停止"; exit 1; }
git apply -v "$SNDUSBUNUSED_FIX_PATCH"
grep -q "[^_]init_sample_rate" sound/usb/endpoint.c && { echo "FAIL: endpoint.c 里 init_sample_rate 还在"; exit 1; }
grep -q "snd_usb_init_sample_rate" sound/usb/endpoint.c || { echo "FAIL: endpoint.c 里 snd_usb_init_sample_rate 调用丢了"; exit 1; }
echo "snd-usb init_sample_rate 删除补丁已打上"
echo "== 打 snd-usb implicit pcm include 补丁（Run #25：P7 让 implicit.c 调 pcm.h 里声明的 snd_usb_pcm_has_fixed_rate，但 qlenlen 的 implicit.c 没引 pcm.h，合并时丢了；按上游顺序补上） =="
git apply --check -v "$SNDUSBINC_FIX_PATCH" || { echo "FAIL: snd-usb implicit pcm include 补丁打不上，停止"; exit 1; }
git apply -v "$SNDUSBINC_FIX_PATCH"
grep -q '#include "pcm.h"' sound/usb/implicit.c || { echo "FAIL: implicit.c 里 pcm.h 没引进来"; exit 1; }
echo "snd-usb implicit pcm include 补丁已打上"
echo "== 打 rpmsg rx_done 补丁（Run #26：qlenlen 的 rpmsg 是较新版本，rpmsg.h 有声明、rpmsg_char.c 有调用，但 rpmsg_core.c 里漏了 rpmsg_rx_done 定义，合并丢失；按上游实现补上。树里没有任何后端把 ept->rx_done 设为 true，所以这函数运行时不会被调到，只为消除链接错误） =="
git apply --check -v "$RPMSGRXDONE_FIX_PATCH" || { echo "FAIL: rpmsg rx_done 补丁打不上，停止"; exit 1; }
git apply -v "$RPMSGRXDONE_FIX_PATCH"
grep -q "int rpmsg_rx_done(struct rpmsg_endpoint" drivers/rpmsg/rpmsg_core.c || { echo "FAIL: rpmsg_core.c 里 rpmsg_rx_done 定义没加上"; exit 1; }
grep -q "EXPORT_SYMBOL(rpmsg_rx_done)" drivers/rpmsg/rpmsg_core.c || { echo "FAIL: rpmsg_rx_done 没导出符号"; exit 1; }
echo "rpmsg rx_done 补丁已打上"
# change_curseg：qlenlen 树声明和调用都是 3 参数，不用打 209 修复补丁；核对一致即可
grep -q "change_curseg" fs/f2fs/segment.c && echo "change_curseg 在，声明/调用一致性由编译验证"
REJ=$(find . -name '*.rej' -o -name '*.orig' | wc -l)
[ "$REJ" = "0" ] || { echo "FAIL: 有 $REJ 个 .rej/.orig 残留"; exit 1; }
# 内嵌配置修复（2026-12-07 验过：三星 kernel/Makefile 把 config_data 写死成树里旧的 gki_defconfig-stock，
#   导致 /proc/config.gz 永远是 5.15.153/clang 14.0.7、没有 KSU；改回上游做法，用真实 .config）
grep -qF '$(obj)/config_data: arch/arm64/configs/gki_defconfig-stock FORCE' kernel/Makefile || { echo "FAIL: kernel/Makefile 里没找到要改的 config_data 规则"; exit 1; }
sed -i 's|arch/arm64/configs/gki_defconfig-stock|$(KCONFIG_CONFIG)|' kernel/Makefile
grep -qF '$(obj)/config_data: $(KCONFIG_CONFIG) FORCE' kernel/Makefile || { echo "FAIL: config_data 规则没改回 KCONFIG_CONFIG"; exit 1; }
echo "config_data 已改回真实 .config"
echo "集成补丁已打上，SUBLEVEL=178，关键文件都在"

# 提交基线，K2/K3 的 reset 才不会清掉已打好的东西
git init -q 2>/dev/null || true
git add -A 2>/dev/null || true
git commit -qm "qlenlen-227 integrated" 2>/dev/null || true

# ---------- 3. 工具链 ----------
export ARCH=arm64
export SUBARCH=arm64
export LLVM=1
export LLVM_IAS=1
if [ -n "${CLANG_BIN:-}" ]; then
  export PATH="$CLANG_BIN:$PATH"
fi
clang --version | head -1 | tee "$WORKDIR/clang_version.txt"
ld.lld --version | head -1
export KBUILD_BUILD_VERSION=1
export KBUILD_BUILD_TIMESTAMP="Mon Jan 5 06:08:27 UTC 2026"
# vermagic 修复（2026-12-07：末尾多一个 + 会导致 366 个原厂模块全加载失败；
# 三星 scripts/setlocalversion 在 LOCALVERSION 这个 make 变量没设、且树不在带 tag 的干净提交上时会自动补 +；
# CI 是 git init 之后单提交 baseline，没有任何 tag，所以每次都中招；设成空串也算“已设”，脚本就不补 + 了）
export LOCALVERSION=

# ---------- 4. 配置（已在树里，照常跑一遍，幂等） ----------
CFG="arch/arm64/configs/$DEFCONFIG"
./scripts/config --file "$CFG" --enable KSU || { echo "FAIL: 开不了 CONFIG_KSU"; exit 1; }
for s in KSU_SUSFS KSU_SUSFS_SUS_PATH KSU_SUSFS_SUS_MOUNT KSU_SUSFS_SUS_KSTAT \
         KSU_SUSFS_SPOOF_UNAME KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
         KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG KSU_SUSFS_OPEN_REDIRECT \
         KSU_SUSFS_SUS_MAP KSU_SUSFS_PRIORITY_UID_FILTER; do
  ./scripts/config --file "$CFG" --enable "$s" || { echo "FAIL: 开不了符号 $s"; exit 1; }
done
./scripts/config --file "$CFG" --disable KSU_SUSFS_ENABLE_LOG || true
./scripts/config --file "$CFG" --disable MODULE_SIG_FORCE || true
./scripts/config --file "$CFG" --set-str LOCALVERSION "-android13-8-31998796-abS918BXXS8EZA1"
./scripts/config --file "$CFG" --disable LOCALVERSION_AUTO
# K2 省电（白名单，树里已有，照常跑一遍）
if [ "${BUILD_SCOPE:-k1}" != "k1" ]; then
  ./scripts/config --file "$CFG" --disable SLUB_DEBUG || true
  ./scripts/config --file "$CFG" --disable SCHED_DEBUG || true
  ./scripts/config --file "$CFG" --disable DEBUG_KERNEL || true
  ./scripts/config --file "$CFG" --enable IKCONFIG || true
  ./scripts/config --file "$CFG" --enable IKCONFIG_PROC || true
  ./scripts/config --file "$CFG" --enable NO_HZ_IDLE || true
  ./scripts/config --file "$CFG" --enable WQ_POWER_EFFICIENT_DEFAULT || true
fi

build_one() {
  local tag="$1"
  echo "===== 编 $tag（qlenlen-227） ====="
  make ARCH=arm64 O="out-$tag" LOCALVERSION= "$DEFCONFIG" -j"$JOBS"
  grep -q "CONFIG_KSU=y" "out-$tag/.config" || { echo "FAIL: $tag 里没有 CONFIG_KSU"; exit 1; }
  grep -q "CONFIG_KSU_SUSFS=y" "out-$tag/.config" || { echo "FAIL: $tag 里没有 CONFIG_KSU_SUSFS=y"; exit 1; }
  grep -q "CONFIG_MODULE_SIG_FORCE=y" "out-$tag/.config" && { echo "FAIL: $tag 里 MODULE_SIG_FORCE 还是 y"; exit 1; }
  if [ "${QLENLEN_DIAG:-false}" = "true" ]; then
    echo "===== 诊断模式：-k 编完所有能编的文件，一次收集全部报错 ====="
    set +e
    make ARCH=arm64 O="out-$tag" -k -j"$JOBS" 2>&1 | tee "$WORKDIR/build-$tag-qlenlen-227.log"
    diag_rc=${PIPESTATUS[0]}
    set -e
    echo "===== 诊断错误汇总（文件:行） ====="
    grep -E ": error: " "$WORKDIR/build-$tag-qlenlen-227.log" | sed -E 's/^([^:]+:[0-9]+:[0-9]+): error:.*/\1/' | sort -u | tee "$WORKDIR/diag-errors-$tag-qlenlen-227.txt" || true
    echo "诊断模式结束（make 退出码 $diag_rc），不打包、不出包。"
    exit 1
  fi
  make ARCH=arm64 O="out-$tag" LOCALVERSION= -j"$JOBS" 2>&1 | tee "$WORKDIR/build-$tag-qlenlen-227.log"
  cp "out-$tag/.config" "$WORKDIR/config-$tag-qlenlen-227.txt"
  cp "out-$tag/arch/arm64/boot/Image" "$WORKDIR/Image-$tag-qlenlen-227"
  # 符号 CRC 对照（2026-12-07：为刷前核对 vendor_dlkm 的 .ko 用；Module.symvers 是带 CRC 的符号表，System.map 只有地址没有 CRC）
  cp "out-$tag/Module.symvers" "$WORKDIR/Module.symvers-$tag-qlenlen-227" 2>/dev/null || echo "WARN: Module.symvers 不存在（本轮无法做 CRC 对照）"
  cp "out-$tag/System.map" "$WORKDIR/System.map-$tag-qlenlen-227" 2>/dev/null || echo "WARN: System.map 不存在"
  echo "== $tag 自检 =="
  file "$WORKDIR/Image-$tag-qlenlen-227"
  strings "$WORKDIR/Image-$tag-qlenlen-227" | grep -m3 -E "5\.15\.178-android13-8-31998796-abS918BXXS8EZA1" || true
  nm "out-$tag/vmlinux" | grep -i susfs | head -20
  nm "out-$tag/vmlinux" | grep -q 'susfs' || { echo "FAIL: $tag 无 SUSFS 符号"; exit 1; }
  nm "out-$tag/vmlinux" | grep -qi ' ksu_' || { echo "FAIL: $tag 无 KSU 符号"; exit 1; }
  strings "$WORKDIR/Image-$tag-qlenlen-227" | grep -q "$STOCK_REL" || { echo "FAIL: $tag 版本串不对，应为 $STOCK_REL"; exit 1; }
  # vermagic 硬检查（2026-12-07：末尾多一个 + 会导致 366 个原厂模块全加载失败；带 + 的直接失败，不许出包）
  strings "$WORKDIR/Image-$tag-qlenlen-227" | grep -qF "5.15.178-android13-8-31998796-abS918BXXS8EZA1 SMP preempt mod_unload modversions aarch64" || { echo "FAIL: $tag 的 vermagic 不是原厂串，停止"; exit 1; }
  strings "$WORKDIR/Image-$tag-qlenlen-227" | grep -q "5\.15\.178-android13-8-31998796-abS918BXXS8EZA1+" && { echo "FAIL: $tag 的 vermagic 末尾带 +，模块加载会失败，停止"; exit 1; }
  echo "OK: $tag 自检通过"
}

build_one "k1"

# ---------- 5. 打包 ----------
cd "$WORKDIR"
if [ ! -d anykernel3 ]; then
  git clone --depth=1 https://github.com/osm0sis/AnyKernel3.git anykernel3
  (cd anykernel3 && rm -rf .git .github README.md)
fi
cp "$ROOT/anykernel.sh" anykernel3/anykernel.sh
(ROOT="$ROOT" sh "$ROOT/pack.sh" "Image-k1-qlenlen-227" "SM918B-SUSFS-K1-5.15.227-qlenlen-android13.zip")
(cd "$WORKDIR" && sha256sum "SM918B-SUSFS-K1-5.15.227-qlenlen-android13.zip" "Image-k1-qlenlen-227" > "SHA256SUMS-qlenlen-227")
ls -lh "$WORKDIR"/*.zip "$WORKDIR"/config-*-qlenlen-227.txt "$WORKDIR"/build-*-qlenlen-227.log "$WORKDIR"/SHA256SUMS-qlenlen-227
echo "全部完成。产物在 $WORKDIR"
