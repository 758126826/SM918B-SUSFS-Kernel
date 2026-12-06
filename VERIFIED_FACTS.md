# 已验证的事实（2026-12-06 23:37 更新，保存用，不要丢）

## 1. 三星内核仓库

- 网址：`https://github.com/samsung-sm8550/kernel_samsung_sm8550-common`
- `git ls-remote` 成功。
- 分支 `android13-5.15` HEAD = `29d38a6a77fd7a938289204e4f106cd372dbc7ea`
- Tag `5.15.189` = `b1a4115e980ab9f47b2ad4290e8ffbc2ab4e95f7`
- **关键纠正：分支 HEAD 不是 5.15.189。**
  稀疏拉取分支 HEAD 后读 `Makefile` 得到：
  `VERSION = 5`，`PATCHLEVEL = 15`，`SUBLEVEL = 209`，`EXTRAVERSION =`
  所以直接 clone 分支会编出 5.15.209，不符合规格基线。
  **必须 checkout tag `5.15.189`，不要用分支 HEAD。**
  本地全量 clone 曾跑到约 44 MB 后被手动停掉（约 7 分钟只下了 44 MB，太慢），
  `Makefile` 当时还没到；后来用 `--filter=blob:none --sparse` 只拉了
  `Makefile` + `build.config.*`，才拿到下面这些值。
- `build.config.gki`（分支 HEAD 上读到的）：`DEFCONFIG=gki_defconfig`
- `build.config.constants`（分支 HEAD 上读到的）：`BRANCH=android13-5.15`，`CLANG_VERSION=r450784e`
- `build.config.gki.aarch64`：`MAKE_GOALS` 含 `Image.lz4`、`Image.gz`，`FILES` 含
  `arch/arm64/boot/Image.lz4`、`arch/arm64/boot/Image.gz`，
  `ABI_DEFINITION=android/abi_gki_aarch64.xml`，`TRIM_NONLISTED_KMI=1`。
- `build.config.common`：`LLVM=1`，`CLANG_PREBUILT_BIN=prebuilts/clang/host/linux-x86/clang-${CLANG_VERSION}/bin`。
- **未验证**：tag 5.15.189 上的 `CLANG_VERSION` / `DEFCONFIG` 是否与分支 HEAD 相同。
  workflow / build.sh 里会先读 tag 上的这两个文件再比对，写死的期望值是
  `r450784e` / `gki_defconfig`，不一致就直接失败停下，不要硬编。
- 仓库根目录没有三星专用的 `build.config.samsung*`，也没有 `build/build.sh` 的
  迹象（GitHub 网页根目录列表里没有 `build` 目录），所以按规格 §5.3 走
  `make` 直编路线，不走 `build.sh` 路线。

## 2. SUSFS 补丁仓库

- 规格 §2.4 写的 GitHub 地址已死：
  `https://github.com/simonpunk/susfs4ksu.git`
  `git ls-remote` 报错 `fatal: could not read Username for 'https://github.com': No such device or address`，退出码 128。
  同一时间三星仓库和 AnyKernel3 都能通，说明是这个仓库本身不存在/私有。
- 正主在 GitLab，`git ls-remote` 成功：
  `https://gitlab.com/simonpunk/susfs4ksu.git`
  分支 `gki-android13-5.15` = `b6cd638ad7f6580bbd8772ce23c015137f4dc655`
  `HEAD` / `master` = `30e66dc3a5c65954de865afd8f44682866887544`
- 已克隆到本地 `work/susfs4ksu`，分支 `gki-android13-5.15`，最新提交：
  `b6cd638ad7f6580bbd8772ce23c015137f4dc655 Sat Dec 5 18:09:52 2026 +0800 kernel & KernelSU: Refactor KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS`
- 补丁文件：`kernel_patches/50_add_susfs_in_gki-android13-5.15.patch`，3990 行，120 KB。
  同目录还有 `KernelSU/10_enable_susfs_for_ksu.patch`（本方案不用）、
  `fs/susfs.c`（85 KB）、`include/linux/susfs.h`、`include/linux/susfs_def.h`。
- 纯文本读了补丁前 120 行和几段，确认它改了 `block/ioprio.c`、`drivers/input/input.c`、
  `fs/Makefile`（加 `obj-$(CONFIG_KSU_SUSFS) += susfs.o`）、`fs/exec.c`、`fs/namei.c`、
  `fs/namespace.c`、`fs/stat.c` 等，并引用了 `CONFIG_KSU_SUSFS`、
  `CONFIG_KSU_SUSFS_SUS_PATH`、`CONFIG_KSU_SUSFS_SUS_MOUNT`、`CONFIG_KSU_SUSFS_SUS_KSTAT`、
  `CONFIG_KSU_SUSFS_OPEN_REDIRECT`、`CONFIG_KSU_SUSFS_ENABLE_LOG`，
  以及一个规格 §3.4 表格里没有的符号 `CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER`。
  **fs/Kconfig 里的 `KSU_SUSFS_*` 符号全集还没逐条读完**（补丁 3990 行）。
  workflow / build.sh 里会在打完补丁后用 `grep "config KSU_SUSFS" fs/Kconfig` 动态核对，
  找不到就失败，不要凭规格表格硬猜。
- 规格 §3.4 的期望符号（以补丁实际为准）：
  `KSU_SUSFS`、`KSU_SUSFS_SUS_PATH`、`KSU_SUSFS_SUS_MOUNT`、`KSU_SUSFS_SUS_KSTAT`、
  `KSU_SUSFS_SUS_MAPS`、`KSU_SUSFS_SUS_OVERLAYFS`、`KSU_SUSFS_OPEN_REDIRECT`、
  `KSU_SUSFS_SUS_SU`、`KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS`、
  `KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG`、`KSU_SUSFS_SPOOF_UNAME`、
  `KSU_SUSFS_ENABLE_LOG`（关）、
  `KSU_SUSFS_AUTO_ADD_SUS_KSU_DEFAULT_MOUNT`、`KSU_SUSFS_AUTO_ADD_SUS_BIND_MOUNT`、
  `KSU_SUSFS_AUTO_ADD_TRY_UMOUNT_FOR_BIND_MOUNT`（K1 关，K2/K3 开）。

## 3. 成品包（用户之前发的，不是源码）

- `~/workspace/user/files/common-5.15.189_2_ql0v.zip`，24 MB，AnyKernel3 包。
- Image：`Linux version 5.15.189-gb1a4115e #1 SMP PREEMPT Tue Jul 22 19:22:51 CEST 2025`，
  clang 20.0.0，作者 edgarscirulis。
- `strings` 搜 `susfs` = 0 条，`kernelsu` / `sukisu` = 0 条。
  `-gb1a4115e` 说明 `LOCALVERSION_AUTO` 开着，规格要求改成 `5.15.189-android13` 且关掉它。
- pack.sh 占位测试已跑通（TEST-pack-only.zip，
  SHA256 `ff6bac495d8fcdc08a2db47ff4fc8c97433d068b7bf4a29e5e4b23ce09eed400`），
  测试包已删，绝不能把它当 K1。

## 4. 本机环境与本地编译状态

- 本机：4 核、7.7 GiB 内存、磁盘 149 GiB 空闲，检查时可用内存约 250–516 MiB。
  规格要求 16 GiB 以上，链接 `vmlinux` 峰值 6–8 GiB，很可能 OOM。
- **本地编译没有开始。没有跑 `make`，没有加 swap，没有打补丁。**
  原因：系统对这份外部源码/补丁发了执行风险提示——处理它可能运行代码，
  必须由用户明确批准才能继续。本地工作目录已预留
  `~/workspace/kernel-sm8550-susfs/work-local/`，里面只有说明文件，没有源码、没有 out/。
- 本地计划（批准后才执行）：先加 swap 顶一下，并行 `-j2`，不要用 `-j$(nproc)`，
  先编 K1，验过再说 K2/K3，OOM 就停下记日志，不硬扛。

## 5. GitHub Actions 准备状态

- 仓库文件夹：`~/workspace/kernel-sm8550-susfs/`，根目录有
  `build.sh`、`anykernel.sh`、`pack.sh`、`service.d/susfs_uname_fixed.sh`、
  `README.md`、`CHECK_REPORT.md`、`VERIFIED_FACTS.md`、
  `.github/workflows/build-kernel.yml`。
- workflow / build.sh 已按上面 §1–§2 的已验证值重写：
  内核用 tag `5.15.189`，defconfig `gki_defconfig`，clang `r450784e`，
  SUSFS 用 GitLab 分支 `gki-android13-5.15`，补丁名
  `50_add_susfs_in_gki-android13-5.15.patch`。
  内存检查改为非交互式：CI 上直接跑，不等人输入；本地内存不足且未设置
  `ALLOW_LOW_MEM=1` 时直接失败退出。
- **workflow 还没有在 GitHub 上跑过，没有编出任何内核，不要声称已经编出来了。**
  工具链获取（AOSP clang r450784e 的稀疏拉取）是 workflow 里最没把握的一步，
  第一次跑很可能要根据 CI 日志调整。
