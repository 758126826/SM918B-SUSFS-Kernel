#!/system/bin/sh
# susfs_uname_fixed.sh — K3 专用：开机固化原厂 uname 伪装
# 放置：/data/adb/service.d/susfs_uname_fixed.sh  权限 0755
# 依据：规格 §6
MODDIR=${0%/*}
LOG=/data/adb/setuname.log
KSU=/data/adb/ksu/bin/ksu_susfs

[ -x "$KSU" ] || { echo "$(date) ksu_susfs missing" >> "$LOG"; exit 0; }

# 等 KSU 驱动就绪，最多 60 秒
i=0
while [ $i -lt 60 ]; do
  "$KSU" show version >/dev/null 2>&1 && break
  i=$((i+1)); sleep 1
done

"$KSU" set_uname "5.15.178-android13-8-31998796-abS918BXXS8EZA1" \
                  "#1 SMP PREEMPT Mon Jan 5 06:08:27 UTC 2026" >> "$LOG" 2>&1
echo "$(date) set_uname rc=$?" >> "$LOG"
