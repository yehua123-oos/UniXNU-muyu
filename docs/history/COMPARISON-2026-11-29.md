# 恢复件 vs 仓库现有文件（2026-11-29 对比）

对比对象：`~/pad7pro-xnu/{history,source,gpu,cold-start}` 共 **114** 个文件
↔ 工作区里的 `unixnu-src/`（7 个仓库）+ `unixnu-muyu/`。

## 0. 一句话结论

**大部分被我"抢救"回来的源文件，仓库里本来就有一份、而且更完整。**
真正仓库没有的只有三类：**11 份早期交接（10-25 → 11-04）**、**`tools/` 下的脚本**、**我新写的重建文档**。

## 1. 总数

| 分类 | 数量 | 处理 |
| --- | --- | --- |
| 与仓库完全一致 | 13 | 冗余 |
| 仓库版本更大（= 更完整） | **41** | **已移入 `source/_superseded-by-repo/`** |
| 仓库版本更小（我方信息更多） | 9 | 保留在 `source/` |
| 仓库完全没有 | 51 | 保留（见 §2） |

> 原因很直接：我抓的是会话里**单次 `write` 的调用参数**（那是文件写成时的第一版），
> 仓库里的是**经过后续几十次 `edit` 的最终版**。

## 2. 仓库确实没有的（这才是本次恢复的真正价值）

### 2.1 早期交接 11 份（`history/`）

仓库 `docs/` 里只有 **11-06-EVENING / 11-07 / 11-08** 三份；以下 11 份**不在仓库里**：

| 文件 | 独有信息 |
| --- | --- |
| `HANDOFF-2026-10-25*.md`（4 份） | 触摸从"QUP 通但控制器不应答"到"`id=0e0004326503` NT36532E 应答"的全过程；两个自家 bug（`setSpiPins()` 没被调用、`row()` 满 24 行停机） |
| `HANDOFF-2026-10-26.md` | **`PREBOARD_SWIPE_FOR_UPGRADE` 在 `PreBoard.loctable` 里** —— 全仓库搜不到这个字符串，这条完全靠本恢复件 |
| `HANDOFF-2026-10-26-MIGRATION-REVIEW.md` | 对另一份交接的逐条纠错（5 处错，2 处会带偏） |
| `HANDOFF-2026-10-27.md` | **AKS 三道门**与"Aks 发布后 PreBoard 消失"的决定性读数 |
| `HANDOFF-2026-10-31.md` | `gpu_cc_gx_gdsc` 父轨 = RPMh ARC voter，`MuyuRpmhRsc` 的设计依据 |
| `HANDOFF-2026-11-01.md` + `ALIGNMENT-2026-11-01.md` | GPU §10–§24 十条假设全失败；上游落后 **444** 个提交的对齐记录 |
| `HANDOFF-2026-11-02.md` | 暂停 GPU、转热/电源安全的**决策理由** |
| `HANDOFF-2026-11-04.md` | **`vendor_boot_nofs1.img` 进 iOS 桌面** + 确定性判据（5 轮 ≥4） |
| `HANDOFF.md`、`PLAN.md`、`PR-DRAFT.md` | 10-23/24 的早期设备事实与官方优先原则 |

### 2.2 `tools/` 下的脚本（仓库里没有）

`muyu-flash-mode.sh`（9,734 B）、`muyu-boot-census.sh`（11,101 B）、`muyu-power-check.sh`、
`muyu-recovery-recon.sh` —— `AGENTS.md` §3 说"上机只用这个脚本"，但**它不在任何仓库里**。

### 2.3 已删除/只在 tree 里的源文件

`MuyuTouchProbe.c`(23 KB)、`MuyuUsbDebug.c`(24 KB)、`MuyuPayloadBlockIo.c`(15 KB)、
`extract-rom-partition.py`、`patch-prelinked-personality.py` 等 —— 前两个是
`ABANDONED-CHANNELS.md` 声明"已移除"的代码，留作资料即可。

### 2.4 我新写的（`gpu/`、`cold-start/`、本报告、任务书）

- `gpu/GPU-HANDOFF-reconstructed.md`（119 KB，278 轮）、`gpu/GPU-DEBUG-INDEX.md`（47 KB）
- `cold-start/COLD-START-RECONSTRUCTED.md`
- `history/NEXT-PROMPT-27.md`、`history/NEXT-PROMPT-17-ARCHIVE.md`、`SYNTHESIS-2026-11-29.md`

## 3. 仓库版本更好的（别用我的）

| 文件 | 我的恢复件 | 仓库版 | 结论 |
| --- | --- | --- | --- |
| `HANDOFF-2026-11-07.md` | 6,760 B | **71,872 B** | 用仓库版（我那份只有摘要） |
| `IPADOS27-MIGRATION.md` | 8,098 B | **153,154 B** | 用仓库版 |
| `MuyuGpuPowerProbe.cpp` | 6,789 B | **82,131 B** | 用仓库版 |
| `GPU-PROBE-RUNBOOK.md` | 7,400 B | **33,271 B** | 用仓库版 |
| `MuyuDataProbe.c` | 5,437 B | **16,669 B** | 用仓库版 |
| `muyu.dts` | 3,675 B | **1,529,461 B** | 用仓库版（我的是片段） |
| `setup.sh` | 1,989 B | 24,804 B | 用仓库版 |

## 4. 结论与建议

1. **`source/` 目录已瘦身**：41 份劣化副本移入 `source/_superseded-by-repo/`，只剩 51 个真正独有的。
2. **`history/` 里的 11 份早期交接是本次最有价值的产出** —— 它们是仓库里根本没有的、
   而且包含**PreBoard 文案定位**、**AKS 三道门**、**进桌面判据**这些无法从代码推出的结论。
3. **优先做一件事**：把这 11 份交接 + `tools/` 四个脚本 **提交进设备仓库的 `docs/history/` 与 `tools/`**，
   这样下次就不会再丢。
4. 27 线的权威文档以**仓库里的 `HANDOFF-2026-11-07.md`（71 KB）**为准，我那份 6.7 KB 只当索引。
