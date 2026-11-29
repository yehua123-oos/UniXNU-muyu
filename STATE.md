# STATE.md — 30 行看懂现在在哪

**给 AI 和新人用：先读这一页，再决定读什么。最后更新 2026-11-29。**

## 当前

```
主线      27.0.1 (24A446)
主线      ✅ **17 线（iPadOS 17.7.11 / 21H461）** —— 2026-11-29 起为默认配置
         `board.toml` = 17 线；27 线的完整配置保留在 `board.27.toml`，`unixnu.lock` 已按 17 线钉 `d8b8029`
         理由：17 线是唯一进过 iOS 桌面的线；27 线停在 launchd 拉 job

构建阻塞  17 线补丁层不完整：`patches/xnu/` 里 5 个补丁在 XNU 10063（d8b8029）上打不上，
         已移入 `patches/xnu/wip/stale-2026-11-29/`（详见 docs/CONSISTENCY-2026-11-29.md §10）。
         移走后可编到 owner-root 断言处；真正的修法是重基这 5 个补丁。

卡点      ⚠️ 见 docs/CONSISTENCY-2026-11-29.md §1：本节原写「dyld 不提交 slide / 下一步 u83」
         是 2026-11-07 的状态，已被 11-17 的 u98 推进。据 11-19 记录，27 线 dyld
         slide/rebase 在 u98 已打通，真机停在 launchd 拉 job（failed to start!，疑 Data 卷挂载）
下一步    先读 docs/history/HANDOFF-17-lines-recovered.md 末尾那节（11-19 状态）再决定；u83 已作废
保底线    17.7.11 (21H461) 已达 iOS 桌面；确定性判据：连续 5 轮 ≥4 轮进桌面
设备      parked：2026-11-08 刷回原厂 boot/vendor_boot/recovery，之后未再刷
         userdata 里仍是 iPadOS 根 → 原厂安卓挂不上数据分区
```

## 可信产物（哈希）

| 用途 | 文件 | sha256 前缀 |
| --- | --- | --- |
| 17 线·进桌面 | `vendor_boot_nofs1.img` | `c7635cdb` |
| 17 线·按键 + 数据种子 | `vendor_boot_btn2.img` | `534125e3` |
| 17 线·保底 | `vendor_boot_lite.img` | `c58ad307` |
| iPadOS 根（唯一副本） | `userdata-root.sparse` | `4c90d7a7` |

27 线：`vendor_boot_27-u38.img` = `21578bcf`（内核 `8b9ce774`）。u39+ 未上机。

## 三条判据（别混）

| 现象 | 含义 |
| --- | --- |
| `MUYU DATA HB` 里 `n` 从 2 涨到 ~200 | 正常（t≈324 时 `procs=206`） |
| `n` 一直停在 2 | launchd 从未 exec → 查 trust cache / 种子 / 种子 UUID |
| `MUYU COLD X7` 是 `S0 … H1` | GMU 冷启动成功；`S3 … H0` = HFI 没握上 |

## 先看兄弟仓库（2026-11-29 核对）

`sheng`（SM8550/A740）与 `uke` 的官方仓库里有本仓缺的东西，其中两条是结构性的：
**显示驱动本仓 533 行 vs 框架 1,230 行**（缺 `dpu-scanout` / `fb-half` / `vsync-fixed`），
以及若干 sheng 在用的参数本仓没有。⚠️ 但其中 **`fb-bgra` 与 `timebase-hz` 对本仓是空转**
（前者要 AdrenoMetal，本仓不构建；后者是 macOS profile 的 XNU 补丁），**真正要做的是移植显示驱动**。
清单与"能借/不能抄"的边界见 `docs/SIBLINGS-2026-11-29.md`。

## GPU：基线已重置（2026-11-29）

GPU 侧现在只剩文字记录，**旧数值与旧判据一律不继承**。要先按
`docs/GPU-BASELINE-2026-11-29.md` 立新基线（三行统计 + 3 轮同镜像），再做 A/B。
在那之前，"停帧根因"的任何结论都只是假设。

## 首要观测手段

**自动读日志**（`tools/muyu-autoloop.sh`：刷 → 等自复位 → recovery `dd` 32 MiB → 解码 →
`muyu-round-report.py`），**不是拍屏**。面板只用来补文字抓不到的（`MUYU COLD` 8 行、panic 大字、
进度条 stage、UI 是否画出图标）。
口径与 2026-11-08「唯一输出通道 = 面板」的关系见 `docs/OBSERVABILITY.md` —— 被杀的是 USB CDC
与 Linux pstore 两条，recovery 窗口这条没被杀，而且成了主力。

## 阅读顺序（5 分钟版）

1. 本页
2. **`docs/OPERATIONS.md`** —— 路径/命令/顺序/硬约束的唯一权威（照着敲看这份）
3. `FAILURES.md` —— 遇到报错先 grep 这里；末尾有「已排除的假设」
4. `REPRODUCE.md` —— 四个必须自备的输入 + 构建上机命令
5. `STATUS.md` —— 分线现状与工作项台账
6. `docs/OBSERVABILITY.md` —— 首要观测手段为什么是自动读日志
7. `docs/AUTOLOOP.md` —— 无人值守跑一轮 + 自动收日志
8. `docs/HANDOFF-2026-11-07.md`（27 线）/ `docs/history/HANDOFF-2026-11-04.md`（17 线）

## 硬性禁令（违反会烧设备）

1. 上机只用 `tools/muyu-flash-mode.sh`，**不手敲 `fastboot flash boot/recovery` 或 `fastboot reboot`**
2. **不要锁回 bootloader**（`fastboot flashing lock`）
3. **不要动 `userdata`**（iPadOS 根是唯一副本）
4. `fastboot getvar` 千万不要接 `| head` / `| grep -m1`（SIGPIPE 会卡死设备端 fastboot）
5. 不要 `fastboot oem help`（会挂住 ABL）
6. vendor_boot **不要做小于 48 MiB**（可用镜像 ≈61.8 MiB）
7. 不要在设备 UI 里点「抹掉/还原」
8. 充电用墙充（电脑 USB 500 mA 会陷入「充电图标↔尝试启动」死循环）

## 已知未记录的一段

2026-11-11 → 11-22 有 **278 轮 GPU 调试**（fix10 → fix307），原文只在云端，未进仓库。
现在仓库里有两份重建稿，合起来覆盖原文的大部分：

- `docs/history/HANDOFF-17-GPU-AND-AUTOLOOP-recovered.md` —— **后期 73 段原文**
  （§2.13 → §2.110，fix221 → fix307，14.6 万字符，来自 `cat >>` heredoc）；
- `docs/history/HANDOFF-17-lines-recovered.md` —— **按行号拼回**，覆盖 1,795/3,254 行，
  含 §3 闭环与 §2.9–2.102，缺口 437 处已标注；
- **先看 `docs/GPU17-FINDINGS.md`** —— 这三份的一页纸索引（十条决定性结论 + 逐轮导航）。
前段（§1、§2.1–2.12）与 §3 闭环、§4、§5 仍只在云端：
<https://www.workbuddy.cn/space/d/HPwNKLiMZSchMce2dWSEiy>
