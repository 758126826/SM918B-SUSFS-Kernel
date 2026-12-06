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

## 5. 双版本与 209 核对（2026-12-06 23:47 后，用户要求 189 和 209 都编，分开存放、分开命名）

### 5.1 209 核对（三条都通过）

- 分支 `android13-5.15` HEAD 提交 `29d38a6a77fd7a938289204e4f106cd372dbc7ea`（2026-07-19），
  完整源码拉完 1.5 GB，Makefile：`VERSION=5 PATCHLEVEL=15 SUBLEVEL=209`，确认 5.15.209。
- 209 树上 `build.config.gki` 仍是 `DEFCONFIG=gki_defconfig`，
  `build.config.constants` 仍是 `CLANG_VERSION=r450784e`，与 189 一致。
- SUSFS 补丁在 209 树上 `git apply --check` 通过（返回码 0），28 个文件，2757 行新增、5 行删除，
  0 个 `.rej`（个别 hunk 有 5 行偏移，但干净打上）。

### 5.2 决定性发现：按规格“只编 SUSFS、不编 KSU”编不出来（源码实测，不是猜的）

上游 SUSFS 是 KernelSU 的插件，不是独立内核功能，证据如下：

1. **补丁不带 Kconfig**：`50_add_susfs_in_gki-android13-5.15.patch` 只改 28 个已有文件，
   不含 `fs/Kconfig`。`CONFIG_KSU_SUSFS*` 的定义在 KernelSU 仓库的 `kernel/Kconfig` 里
   （由 `10_enable_susfs_for_ksu.patch` 加进去），且 `config KSU_SUSFS` 写明 `depends on KSU`。
   规格 §2.4/§3.4 说“以补丁里新增的 fs/Kconfig 段为准”是错的，补丁里没有这段。
2. **补丁不带 susfs.c 和头文件**：`fs/susfs.c`、`include/linux/susfs.h`、`include/linux/susfs_def.h`
   是 `kernel_patches/` 下的独立文件，上游 README 要求手动 `cp` 进源码树（步骤 5、6）。
   现有 `build.sh` 从没复制过它们，只跑 `git apply`。
3. **三个符号只在 KSU 里有定义，内核树里没有**：`susfs.c` 里只有
   `extern bool susfs_is_current_ksu_domain(void);`、`extern struct cred *ksu_cred;`、
   `extern void setup_selinux(...);`，定义在 KernelSU 代码里。没有 KSU，编进内核会在链接时报
   undefined reference。`susfs_get_non_sus_mnt_id_from_mnt` 等两个函数倒是补丁自己定义的，不缺。
4. **没有独立的用户态入口**：`susfs_add_sus_path`、`susfs_set_uname` 这些配置函数
   （参数是 `void __user **user_info`）是由 KSU 驱动调的，susfs.c 里没有任何
   prctl/ioctl/syscall/设备节点。没有 KSU 驱动，`ksu_susfs set_uname` 等命令没东西可调，
   编进内核的 susfs 也是死的（规则表全空、uname 不伪装）；而且 susfs_* 函数没有
   `EXPORT_SYMBOL`，SukiSU LKM 也调不到它们。
5. **规格 §3.4 表格里的符号有一半不存在**：这个 SUSFS 版本（v2.4.0，提交 b6cd638）的真实符号是
   `KSU_SUSFS`、`SUS_PATH`、`SUS_MOUNT`、`SUS_KSTAT`、`SPOOF_UNAME`、`ENABLE_LOG`、
   `HIDE_KSU_SUSFS_SYMBOLS`、`SPOOF_CMDLINE_OR_BOOTCONFIG`、`OPEN_REDIRECT`、`SUS_MAP`
   （注意是 SUS_MAP，不是 SUS_MAPS）、`PRIORITY_UID_FILTER`。
   表格里的 `SUS_MAPS`、`SUS_OVERLAYFS`、`SUS_SU`、`AUTO_ADD_SUS_KSU_DEFAULT_MOUNT`、
   `AUTO_ADD_SUS_BIND_MOUNT`、`AUTO_ADD_TRY_UMOUNT_FOR_BIND_MOUNT` 在这个版本里都不存在。

结论：按现有 `build.sh` 跑，`scripts/config --enable KSU_SUSFS` 会因符号不存在而被静默丢弃，
编出来的内核里没有 SUSFS，自检 `nm vmlinux | grep susfs` 会失败；硬把符号打开则链接失败。
要建成能用的“只编 SUSFS”内核，需要另做设计（二选一，需用户定）：要么接受内核里编 KSU
（上游支持的做法）；要么自己补 Kconfig + 复制文件 + 给三个 KSU 符号写替代实现 + 加用户态入口
（新代码，语义和开机风险都要重新验）。不要硬凑、不要把一个版本的 Image 改名当另一个版本。

### 5.3 工具链偏差（已实测）

- AOSP clang 仓库 HEAD 里已没有 `clang-r450784e`（`ls-remote` 无相关分支/标签，
  `git fetch --deepen` 报 HTTP 500）；改用 HEAD 里有的 `clang-r547379`（clang 20.0.0），
  这正是用户现在用的 5.15.189 成品内核当初用的工具链（`based on r547379`）。
  内核树 `build.config.constants` 里声明的仍是 r450784e，那个值只作核对用，实际用的工具链是 r547379。
- 189 的 tag 克隆还在后台跑，跑完要单独对 189 树做一次 `git apply --check`。

### 5.4 省电调优（按用户 23:47 要求，K2 按规格 §7 做）

- 关：`KSU_SUSFS_ENABLE_LOG`、`SLUB_DEBUG`、`SCHED_DEBUG`、`DEBUG_KERNEL`；
  确认关着：`KASAN`/`KCSAN`/`KMSAN`/`UBSAN`。
- 开：`IKCONFIG`、`IKCONFIG_PROC`、`NO_HZ_IDLE`、`WQ_POWER_EFFICIENT_DEFAULT`。
- `MODULE_SIG_FORCE` 必须 n（否则 SukiSU 的 LKM 加载失败）。
- 绝不动：`HZ`、抢占模型、`ARM64_BTI_KERNEL`、SELinux、`SEC_*`/`SAMSUNG_*`/`KNOX_*`、
  governor、CPU/GPU 限频；`PSI` 必须留着（LMKD 依赖）。
- 注意：上面这些调优的前提是先解决 §5.2 的问题，否则 K1/K2 都编不出 SUSFS。

## 7. 方案 A 决定与三星调优要求（2026-12-07 新增，见 work/VERSION_COMPARE_2026-12-07.md）

### 7.1 41100 没找到
- SukiSU-Nova tags 只有 `v3.0.0` 和 `manager-ci`（都是 `c60f21b`），没有 `v4.3.0` tag；APK dex 里 `commit=` 为空；网页搜索无任何 41100 对应的提交号。41100 是 manager-ci 滚动 CI 构建号，不是固定提交，**不伪造**。
- v3.0.0 vs HEAD 比较：7 个提交差，问题基本一样多，按用户规则应选 HEAD——但第 7.2 节推翻了这个结论。

### 7.2 决定性发现：HEAD / v3.0.0 编不出 SUSFS，builtin 分支才是驱动
- HEAD 的 `kernel/Kconfig` 里没有任何 `CONFIG_KSU_SUSFS`（全仓 grep 0 条）；HEAD 的 SUSFS 只是 `kernel/extension/susfs_extension.c` 里的空壳 stub，管理器只探针 `ksud susfs status`。
- susfs4ksu 的 `10_enable_susfs_for_ksu.patch` 在 HEAD 上 `git apply --check` 失败 10 个文件（Kbuild、init.c、selinux_hide.c、setuid_hook.c、allowlist.c、app_profile.h、boot_event.c、ksud_integration.c、dispatch.c）。该补丁按原版 KernelSU（tiann）写，susfs4ksu README 也写明补丁基于原版 KSU。
- **SukiSU-Nova `builtin` 分支（`4bec532dd447e2852aa8932afa768255350c103a`，2026-11-16）才是内置 KernelSU + SUSFS 的驱动**：`kernel/Kconfig` 有完整 KSU_SUSFS 菜单，符号与 susfs4ksu v2.4.0 完全一致（`SUS_MAP` 不是 `SUS_MAPS`，无 `SUS_OVERLAYFS`/`SUS_SU`/`AUTO_ADD_*`）；`kernel/Makefile` 有 `CONFIG_KSU_SUSFS` 条件分支，从 `include/linux/susfs.h` 读 `SUSFS_VERSION`（v2.4.0）。
- `builtin-new`（`5a3ec41`，晚 1 分钟）是实验性重写（unity build、INLINE_HOOK、HACK_ARM64_BRANCH_LINK），不用。
- PR #1072（`ksu_su_compat_enabled` 改静态键，修 #1071，开机 `jump_label_init()` 写坏 1 字节 bool 后 8 字节的问题）在 builtin 上 `git apply --check` 干净通过，在 HEAD 上打不上。补丁已保存为 `patches/1072-sucompat-static-key.patch`（89 行，来源 https://github.com/SukiSU-Nova/SukiSU-Nova/pull/1072.patch，未合并 open PR）。
- **决定：用 builtin 4bec532。** 它偏离用户“差不多就用 HEAD”的字面规则，因为那条规则的前提（HEAD 能编）是错的；决定和理由已写进 VERSION_COMPARE，等用户醒后知悉。管理器版本匹配仍不保证：builtin 构建号公式约 41000，不等于管理器 41100，刷后实测才知道认不认。
- 集成方式：不跑 SukiSU 的 `setup.sh`（它要去已死的 zako 镜像拉代码），build.sh 改成手动把 `kernel/` 拷到 `drivers/kernelsu`，`drivers/Makefile` 加 `obj-$(CONFIG_KSU)`，`drivers/Kconfig` 加 source；**不打 10_enable 补丁**（builtin 已有 KSU_SUSFS 菜单）；复制 susfs.c/h/def.h，再打 50_add 补丁和 PR #1072。

### 7.3 M1–M8 修复（脚本已改，未编译）
- M1：build.sh 按 `KERNEL_VERSION`（189/209）分目录、out、zip、config、SHA256；workflow 用 matrix 分两个 job。
- M2：符号表改成真实 11 个（见 7.2）。
- M3：方案 A 编进 builtin 驱动 + SUSFS；自检改成必须有 susfs 符号**且**有 ksu 符号。
- M4：**未解决**。50_add 在 189 上 4 个文件失败，209 上通过；先编 209，189 再手工移植。
- M5：K1 也关 `MODULE_SIG_FORCE`，.config 检查断言。
- M6：workflow 去掉 `sha256sum -c ... || true`。
- M7：anykernel.sh 加 `install_service_d()` + `postinstall()` + source 时兜底，K3 zip 里带 service.d/；诚实说明：本地无 AnyKernel3 的 update-binary 可查，没法验证 AK3 是否调 `postinstall()`，CI 拉到后要 grep 验证，调不到就手动复制。
- M8：pack.sh 加验 Image 格式、验 zip 内容（anykernel.sh / META-INF/update-binary / Image）、验 zip 完整性；负向测试已过（文本文件当 Image 会被挡住，exit 1）。
- workflow 默认 `BUILD_SCOPE=k1`（先编 K1），工具链先试 r450784e、没有就用 r547379。

### 7.4 K2 三星唤醒/验证要求（用户 2026-12-07 00:36 睡前补充）
- `CONFIG_SEC_*` / `CONFIG_SAMSUNG_*` / `CONFIG_KNOX_*` 一律不动；build.sh 加 `guard_samsung_config`，K1→K2 的 .config diff 里这三个前缀有任何改动就失败停下。
- 不动三星应用依赖的唤醒、验证、同步通道（闹钟/唤醒锁/同步、网络、keystore、Samsung 账号同步），不制造“禁用后反复重试验证、反复唤醒”的循环。
- 省电只做 §7 白名单：关 `SLUB_DEBUG` / `SCHED_DEBUG` / `DEBUG_KERNEL` / `KSU_SUSFS_ENABLE_LOG`，开 `IKCONFIG` / `IKCONFIG_PROC` / `NO_HZ_IDLE` / `WQ_POWER_EFFICIENT_DEFAULT`；不动 HZ、抢占、BTI、SELinux、governor、限频，`PSI` 留着；`guard_protected_config` 机器验。
- 常用功能（电话、短信、微信、相机、指纹、支付、定位、通知）优先于省电：可能影响就宁可不做；刷后逐项验收，坏一项就回滚原厂 boot。

## 6. GitHub Actions 准备状态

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
