### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers

### AnyKernel setup
# global properties
properties() { '
kernel.string=SM-S918B 5.15.178-android13-8-31998796-abS918BXXS8EZA1 + SukiSU builtin + SUSFS
do.devicecheck=1
do.modules=0
do.systemless=1
do.cleanup=1
do.verbose=1
do.cleanuponabort=0
device.name1=dm3q
device.name2=SM-S918B
device.name3=
device.name4=
device.name5=
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; } # end properties


### AnyKernel install
## boot files attributes
boot_attributes() {
set_perm_recursive 0 0 755 644 $RAMDISK/*;
set_perm_recursive 0 0 750 750 $RAMDISK/init* $RAMDISK/sbin;
} # end attributes

# boot shell variables
BLOCK=boot;
IS_SLOT_DEVICE=auto;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh;

# boot install
# S23 Ultra 的 boot 分区里没有 ramdisk（boot.img 的 RAMDISK_SZ=0，ramdisk 在 init_boot 分区里），
# 所以不能用 dump_boot/write_boot（它们会去解包/重打包一个不存在的 ramdisk，报 "No ramdisk found to unpack" 中止）。
# 改用官方模板注释里写的那对：split_boot 只拆 boot 镜像不解 ramdisk，flash_boot 只重建刷入不重打包 ramdisk。
split_boot;

flash_boot;
## end boot install


## init_boot files attributes
#init_boot_attributes() {
#set_perm_recursive 0 0 755 644 $RAMDISK/*;
#set_perm_recursive 0 0 750 750 $RAMDISK/init* $RAMDISK/sbin;
#} # end attributes

# init_boot shell variables
#BLOCK=init_boot;
#IS_SLOT_DEVICE=1;
#RAMDISK_COMPRESSION=auto;
#PATCH_VBMETA_FLAG=auto;

# reset for init_boot patching
#reset_ak;

# init_boot install
#dump_boot; # unpack ramdisk since it is the new first stage init ramdisk where overlay.d must go

#write_boot;
## end init_boot install


## vendor_kernel_boot shell variables
#BLOCK=vendor_kernel_boot;
#IS_SLOT_DEVICE=1;
#RAMDISK_COMPRESSION=auto;
#PATCH_VBMETA_FLAG=auto;

# reset for vendor_kernel_boot patching
#reset_ak;

# vendor_kernel_boot install
#split_boot; # skip unpack/repack ramdisk, e.g. for dtb on devices with hdr v4 and vendor_kernel_boot

#flash_boot;
## end vendor_kernel_boot install


## vendor_boot files attributes
#vendor_boot_attributes() {
#set_perm_recursive 0 0 755 644 $RAMDISK/*;
#set_perm_recursive 0 0 750 750 $RAMDISK/init* $RAMDISK/sbin;
#} # end attributes

# vendor_boot shell variables
#BLOCK=vendor_boot;
#IS_SLOT_DEVICE=1;
#RAMDISK_COMPRESSION=auto;
#PATCH_VBMETA_FLAG=auto;

# reset for vendor_boot patching
#reset_ak;

# vendor_boot install
#dump_boot; # use split_boot to skip ramdisk unpack, e.g. for dtb on devices with hdr v4 but no vendor_kernel_boot

#write_boot; # use flash_boot to skip ramdisk repack, e.g. for dtb on devices with hdr v4 but no vendor_kernel_boot
## end vendor_boot install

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
