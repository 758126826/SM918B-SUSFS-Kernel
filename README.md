# SM918B（S23 Ultra）SUSFS 内核编译 — 给 Young 的简单说明

## 一句话结论

你发来的 `common-5.15.189_2_ql0v.zip` 是**已经编好的成品内核**，不是源码。
里面**没有 SUSFS**，所以没法直接在它上面“编译优化”出 SUSFS。
要做出 K1/K2/K3，必须拿源码重新编。

好消息：这个成品底子是干净的，没编进 KernelSU，符合规格“只编 SUSFS、不编 SukiSU”的要求。
而且可以只编 SUSFS、不编管理器和 root——这正是规格的硬约束：
内核里只有 SUSFS，root 和管理器继续由 SukiSU 的 LKM 模式（修补 `init_boot`）提供，
换任意版本 SukiSU 重修补 `init_boot` 都能用，不用重编内核。

## 先停一下：要你点头才能开编

这两条路都是在运行别人写的外部代码（三星内核源码 + SUSFS 补丁），
编出来的东西要刷进你手机，有一定风险（比如补丁有问题、编出来的内核开不了机）。
所以**现在还没开编，也没推仓库**，等你明确说“确定，继续”再动手。
你点头之后，两条路同时走，互不打架。

## 两条路（你点头后同时走）

### A 路：GitHub Actions 编（16 GiB，推荐）

- 把这个文件夹推到你自己的 GitHub 仓库（下面“推仓库要做的事”）
- 在仓库里点 Actions → `Build SM918B SUSFS Kernel` → Run workflow
- 一次约 40–70 分钟，跑完在 Artifacts 里下载三个 zip：K1、K2、K3，
  外加 `config.txt` 和 `build.log`
- 已填好的关键值（都实测过，见 `VERIFIED_FACTS.md`）：
  内核用 tag `5.15.189`（分支 HEAD 是 5.15.209，绝不能直接用分支），
  defconfig `gki_defconfig`，clang `r450784e`，
  SUSFS 用 GitLab 分支 `gki-android13-5.15`，补丁
  `50_add_susfs_in_gki-android13-5.15.patch`

### B 路：这台小机器本地慢慢编

- 本地工作目录是 `work-local/`，跟 Actions 准备的文件分开，不会互相打架
- 先加 swap 顶一下，并行只用 `-j2`，先编 K1，验过再说 K2/K3
- 链接那步仍可能 OOM，OOM 了就停下记日志，不硬扛几小时
- 本机现在是 4 核、7.7 GiB 内存，低于规格推荐的 16 GiB，所以这条路只是“慢慢试”，
  主力还是 A 路

## 推仓库要做的事（A 路，你点头后由主代理帮你做，我现在做不了）

1. 在 GitHub 上新建一个仓库（名字随便，比如 `sm918b-susfs-kernel`），不要勾选加 README
2. 把这个文件夹里的全部文件推上去：`build.sh`、`anykernel.sh`、`pack.sh`、
   `service.d/susfs_uname_fixed.sh`、`README.md`、`CHECK_REPORT.md`、
   `VERIFIED_FACTS.md`、`.github/workflows/build-kernel.yml`
   注意：`work/`、`work-local/` 里的东西不要推，那是本地的中间文件
3. 在 GitHub 网页上点 Actions → 找到 `Build SM918B SUSFS Kernel` → Run workflow
4. 跑完下载 Artifacts，第一次跑要看日志，工具链那步最可能要调

## 编完再刷，按规格 §10 验证

先刷 K1，验过再刷 K2、K3。每次刷之前，先备份好你现在的 `boot` 和 `init_boot`，
备份要留在电脑上，不要只放手机里。

刷完 15 分钟内检查：

```text
uname -a
# 应该是 5.15.189-android13（K3 是伪装后的 5.15.178-…）
dmesg | grep -iE "bti|panic|susfs"
# 应该没有 BTI、没有 panic
```

再按规格 §10.3 做 50 轮 `set_uname` + 5 次冷重启，确认没有 `BTI` panic，
才算这一版真正过关。

## 三个包是什么（不用背，刷的时候对照）

- **K1**：原样 + SUSFS。最稳，出问题时拿它对照。
- **K2**：K1 + 省电/少唤醒调优。不改调度器、不改限频。
- **K3**：K2 + 开机自动设好原厂 uname 伪装，不用你每次手动敲命令。

## 这个文件夹里有什么

| 文件 | 是什么 |
|---|---|
| `VERIFIED_FACTS.md` | 已验证的事实：版本、defconfig、clang、补丁名、失败原因，都写在这里 |
| `CHECK_REPORT.md` | 你发来的成品包里有什么、没有什么 |
| `build.sh` | 完整编译脚本（两条路共用，还没跑过） |
| `anykernel.sh` | 刷机包脚本（按规格 §8.2） |
| `pack.sh` | 打包脚本（按规格 §8.3） |
| `service.d/susfs_uname_fixed.sh` | K3 的开机脚本 |
| `.github/workflows/build-kernel.yml` | GitHub Actions 流程（已填好关键值，还没跑过） |
| `work/` | 之前本地核对的中间文件（稀疏拉取的源码片段、SUSFS 补丁），不要推 |
| `work-local/` | 本地慢慢编的工作目录，现在是空的，等你点头再用 |

## 一句实话

我不能保证编出来就一定三绿。Play Integrity 的三绿还要看 keybox 有没有被谷歌封，
那个 keybox 你之前那个 12 月 10 日就到期了，过期后还得等网上出新 keybox。
内核编好解决的是 SUSFS 进内核、BTI panic 不再出现这两件事，
三绿是另外一件事，刷完要单独测。

---

*规格文件原文在：`~/workspace/user/files/SM8550-SUSFS_______1_gbwt.md`*
*你发来的内核包在：`~/workspace/user/files/common-5.15.189_2_ql0v.zip`*
