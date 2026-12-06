# SM918B 内核检查报告（按规格文件核对）

检查时间：2026-12-06 23:24（Asia/Shanghai）
检查对象：你这次发来的 `common-5.15.189_2_ql0v.zip`（24 MB）

## 1. 先说结论（大白话）

你发来的这个文件，**不是内核源码，是已经编好的成品内核刷机包**。

打个比方：规格文件要的是“菜谱 + 生菜”，按菜谱重新炒一盘菜；
你发来的是“已经炒好的成品菜”，我没法拿着成品菜再按菜谱重炒一次，
只能先验验这盘成品菜是什么，再按规格把“重新炒菜”的完整做法准备好。

所以这次我没有、也不能假装给你一个“已编好 SUSFS 的新内核”。
下面是我实测查到的结果，和下一步真正能编出来的路。

## 2. 你发来的包，实测是什么

| 项目 | 实测结果 |
|---|---|
| 包的类型 | AnyKernel3 刷机包，共 22 个文件 |
| 内核文件 | `Image.gz` 21 MB，解开后 `Image` 44 MB，`file` 显示 Linux kernel ARM64 boot executable Image |
| 内核版本串 | `Linux version 5.15.189-gb1a4115e … #1 SMP PREEMPT Tue Jul 22 19:22:51 CEST 2025` |
| 编译者/工具链 | `edgars@arch`，Android clang 20.0.0，LLD 20.0.0，带 `+pgo +bolt +lto` |
| 原作者标注 | `anykernel.sh` 里写着 `A kernel for S23 QCOM Series by edgarscirulis @ xda-developers` |
| SUSFS 在里面吗 | **没有**。`strings Image` 搜 `susfs`，0 条 |
| KernelSU / SukiSU 编进去了吗 | **没有**。搜 `kernelsu` / `sukisu` 0 条；搜到的大写 `KSU` 只是 `checksum` 这类单词里的一段，不是 KSU 驱动 |
| 版本后缀问题 | 现在是 `5.15.189-gb1a4115e`，后面那串 `-gb1a4115e` 是 git 提交号。规格 §4.1 要求改成 `5.15.189-android13`，并且 `CONFIG_LOCALVERSION_AUTO` 必须关掉，否则每次编都会带上这种后缀 |
| `anykernel.sh` 现状 | `do.devicecheck=0`，`is_slot_device=0`。规格 §8.2 要求改成 `do.devicecheck=1`、`IS_SLOT_DEVICE=1`，只刷 `BOOT`，绝不刷 `INIT_BOOT` |
| SHA-256 | `Image.gz`：`62f588bff77f305dad8bd00fee4b0f6486bb8d0ee7937534a8d474654ff73f0a`；解开后 `Image`：`0f1de7659d098194cde95cbfc8393204e1911a01e14dc597147be99c7fd4d706` |

这几点正好对上规格的要求：

- 底子是干净的：没编 KSU，符合“内核里只编 SUSFS，不编 SukiSU”这条硬约束；
- 缺的是 SUSFS：要加 SUSFS，必须有源码、打补丁、重新编译，光改这个成品包做不到。

## 3. 为什么这台机器现在不能直接编

规格 §1.3、§2.1、§14 已经写明了，之前那次也是这个结论：

- 全量编译 5.15 内核，链接 `vmlinux` 那一步峰值内存要 6–8 GiB，开 LTO 更高，推荐 16 GiB 以上；
- 这台机器现在实测是 4 核、7.7 GiB 内存、磁盘 149 GiB 空闲，检查那一刻可用内存只有约 420 MiB；
- 源码本身约 5 GB，`out/` 约 30 GB，工具链约 5 GB；
- 上游核对（规格 §2.4）要联网拉 GitHub，这次我试着连 GitHub 也被拦住了，等系统放行后才能跑。

所以：**不要在这台机器上硬编**，编到链接那步很大概率被系统杀掉，白白浪费时间。
规格推荐的路是 GitHub Actions（`ubuntu-latest`，4 核 16 GiB，一次约 40–70 分钟），
或者一台 8 核 32 GiB 的电脑。

## 4. 这次我已经做好的部分（都能直接用）

都在 `~/workspace/kernel-sm8550-susfs/` 这个文件夹里：

| 文件 | 作用 |
|---|---|
| `CHECK_REPORT.md` | 就是这份报告 |
| `README.md` | 给你的简单说明和下一步操作 |
| `build.sh` | 按规格 §2–§9 写的完整编译脚本：拉源码 → 验 5.15.189 → 拉 SUSFS 补丁 → 打补丁 → 配 K1/K2/K3 → 编译 → 自检 → 打包。没跑过之前，它只是脚本，不是成品内核 |
| `anykernel.sh` | 按规格 §8.2 写的刷机脚本，已过 `sh -n` 语法检查 |
| `pack.sh` | 按规格 §8.3 写的打包脚本，已过 `sh -n` 语法检查 |
| `service.d/susfs_uname_fixed.sh` | K3 专用开机脚本，按规格 §6：开机固化原厂 uname 伪装 `5.15.178-android13-8-31998796-abS918BXXS8EZA1` |
| `.github/workflows/build-kernel.yml` | GitHub Actions 编译流程草稿（未实测，先按 §2.4/§2.5 把补丁名和 clang 版本核对填好再用） |

## 5. 三个包的定义（按规格 §1.1、§6）

- **K1**：原包 + SUSFS，其余一切保持上游默认。只加 SUSFS 补丁和 `KSU_SUSFS_*` 配置。
- **K2**：K1 + 省电/唤醒收敛调优，只改规格 §7 表格里“建议改”的项，每一项可单独回滚。
  不改调度器、不改限频、不改 `HZ`、不改抢占模型、不关 `CONFIG_ARM64_BTI_KERNEL`、
  不关 SELinux、不动三星 `SEC_*` / `SAMSUNG_*` / `KNOX_*`。
- **K3**：K2 + uname 伪装固化为默认。打开 `CONFIG_KSU_SUSFS_SPOOF_UNAME`，
  打包内置 `service.d` 开机脚本，刷完即生效。
  注意：SUSFS 的 uname 值本质由用户态写入，编译期不能直接烧死在 Image 里，
  K3 做到的是“编译期打开伪装能力 + 打包内置配置脚本”，不要理解成“值写死在 Image 里”。

## 6. 验收标准（按规格 §1.3、§9，编完必须逐条过）

1. `unzip -l` 能看到 `anykernel.sh`、`META-INF/com/google/android/update-binary`、`Image`（或 `Image.lz4`）。
2. `Image` 里 `strings` 能查到 `5.15.189`，且 `nm vmlinux | grep -c susfs` ≥ 1。
3. `nm vmlinux | grep -iE ' (ksu_|kernelsu_)'` 为空（证明没编 SukiSU）。
4. 三包 `config.txt` 的差异只出现在 §7 表格列出的符号上（`diff` 可证）。
5. 真机刷入后 `uname -r` 为 `5.15.189-android13`（K3 为伪装值），连续 5 次重启无 `BTI` panic。
6. 对比报告含 §10.4 的六项实测数据。

## 7. 关于 BTI panic（规格 §4.3，大白话）

你之前那个 panic 是 `__arm64_sys_newuname+0x14`，触发者是外挂 `susfs_guard_lkm` 模块。
它是在手机运行时去改内核的代码，改到函数中间（`+0x14`），CPU 找不到着陆点就报错重启。

自编译内核走的是编译期路径：补丁在编译时就写进 `kernel/sys.c`，
由编译器正常生成指令和着陆点，不存在运行时改代码这一步，
所以这条 panic 从道理上就不会再出现。这不是“概率变低”，是触发条件不存在。

但这句话成立的前提是：**真的按规格编出来、刷进去，并且把外挂的 `susfs_guard_lkm` 模块卸掉**。
只换个成品包、或者还留着外挂模块，都不算。

## 8. 下一步，你选哪条路

1. **推荐：走 GitHub Actions 编译**。把这个文件夹里的 `build.sh` 和 workflow 传到 GitHub 仓库跑，
   跑完下载三个 zip，再按规格 §10 在真机验证。跑之前先做 §2.4 的上游核对。
2. **或者：找一台 8 核 32 GiB 的电脑**，按 `README.md` 里的步骤跑 `build.sh`。
3. **不要做的事**：不要让我把你发来的这个成品 `Image.gz` 直接改个名、打个包就当成 K1 发你，
   那里面没有 SUSFS，刷了也达不到你要的效果，还会让你误以为已经编好了。

---

*本报告只对“我实际查到的东西”负责：上面表格里的版本串、SUSFS 0 条、KSU 0 条、SHA-256，
都是这次在你发来的文件上实测的。没编出来的东西，我不会说它编出来了。*
