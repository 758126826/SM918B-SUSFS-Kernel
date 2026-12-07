### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers

### AnyKernel setup
properties() { '
kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS
do.devicecheck=1
do.modules=0
do.systemless=1
do.cleanup=1
do.verbose=1
device.name1=dm3q
device.name2=SM-S918B
device.name3=
device.name4=
device.name5=
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; }

### AnyKernel install
## boot files attributes
boot_attributes() {
set_perm_recursive 0 0 755 644 $RAMDISK/*;
set_perm_recursive 0 0 750 750 $RAMDISK/init* $RAMDISK/sbin;
}

## end properties

# boot partition
BLOCK=BOOT
IS_SLOT_DEVICE=1
RAMDISK_COMPRESSION=auto
PATCH_VBMETA_FLAG=auto

## boot installation — 关键：下面这三行是真正刷内核的动作，缺了任何一行，AK3 都只打印 Done! 但什么都不写。
## . tools/ak3-core.sh：先导入 AK3 核心函数库（DO NOT REMOVE）。dump_boot/write_boot/ui_print 等函数都定义在这里；
## 不先 source 它，dump_boot/write_boot 就报 "not found"（2026-12-07 15:25 的日志就是这个错，第一次修只加了调用、漏了这一行）。
## dump_boot：把手机当前 boot 镜像拷出来、解开（保留原厂 ramdisk/DTB，只换内核）。
## write_boot：把新内核打包进 boot 镜像、写回 boot 分区。K1 不改 ramdisk，所以两行连着写。
. tools/ak3-core.sh;

dump_boot;

write_boot;
## end boot installation

## K3：安装开机 uname 固化脚本（M7）
## K3 的 zip 里带 service.d/susfs_uname_fixed.sh；刷机时把它装到 /data/adb/service.d/ 并设 0755。
## 只在 K3 包里有这个文件时才装；K1/K2 没有，跳过。装不上要写日志，不静默跳过。
install_service_d() {
  local src=""
  for d in "$PWD" "${AKHOME:-}"; do
    [ -n "$d" ] && [ -f "$d/service.d/susfs_uname_fixed.sh" ] && src="$d/service.d/susfs_uname_fixed.sh" && break
  done
  [ -n "$src" ] || return 0
  ui_print "  Installing service.d/susfs_uname_fixed.sh ..."
  mkdir -p /data/adb/service.d 2>/dev/null || { ui_print "  WARN: /data/adb/service.d 建不起来，service.d 脚本没装上"; return 0; }
  cp "$src" /data/adb/service.d/susfs_uname_fixed.sh
  chmod 755 /data/adb/service.d/susfs_uname_fixed.sh
  [ -x /data/adb/service.d/susfs_uname_fixed.sh ] && ui_print "  service.d 脚本已装好（0755）" || ui_print "  WARN: service.d 脚本权限不对"
}
# AnyKernel3 在刷完 boot 后调 postinstall；这里用 install_service_d 挂在文件末尾由 AK3 的流程调用。
# 为兼容没有 postinstall 钩子的 AK3 版本，刷机脚本主流程结束后也会尝试一次（见下面）。
postinstall() {
  install_service_d
}
# 兜底：如果 AK3 的 update-binary 不调 postinstall，而刷机时 /data/adb 已可写，就在 anykernel.sh 被 source 时也试一次。
# /data 不可写时静默跳过，不报错、不影响刷机；最终以 zip 里 service.d 文件 + 手动复制为兜底。
if [ -w /data/adb/service.d ] 2>/dev/null; then
  install_service_d
fi
