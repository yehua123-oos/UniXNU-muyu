# 早期交接存档（2026-10-25 → 11-04）

这些文件在 2026-11-28 本地全盘删除后，从本机 AI 会话转录中恢复。
**仓库原本只有 11-06-EVENING / 11-07 / 11-08 三份交接**，以下 13 份是补回来的。

| 文件 | 独有信息（无法从代码推出） |
| --- | --- |
| `HANDOFF.md`、`PLAN.md` | 10-23/24 的设备事实与"官方优先"原则 |
| `HANDOFF-2026-10-25.md`、`HANDOFF-2026-10-25-TOUCH.md`、`HANDOFF-2026-10-25-TOUCH2.md`、`HANDOFF-2026-10-25-TOUCH3.md` | 触摸从"QUP 通但控制器不应答"到 `id=0e0004326503`（NT36532E）的全过程；两个自家 bug：`setSpiPins()` 从未被调用、`row()` 满 24 行后停机 |
| `HANDOFF-2026-10-26.md` | **`PREBOARD_SWIPE_FOR_UPGRADE` 定义在 `PreBoard.app/PreBoard.loctable`** —— 锁屏那句 "Swipe up to upgrade" 的出处 |
| `HANDOFF-2026-10-26-MIGRATION-REVIEW.md` | 对另一份交接的逐条纠错（5 处错，其中 2 处会把下一场带偏） |
| `HANDOFF-2026-10-27.md` | **AppleKeyStore 三道门**与"发布 AKS 后 PreBoard 消失"的决定性读数 |
| `HANDOFF-2026-10-31.md` | `gpu_cc_gx_gdsc` 的父轨是 RPMh ARC voter（`gfx.lvl`→`mxc.lvl`），iOS 侧没有 CPU 投票路径 |
| `HANDOFF-2026-11-01.md` + `ALIGNMENT-2026-11-01.md` | GPU §10–§24 十条假设全部失败；上游落后 **444** 个提交的对齐记录 |
| `HANDOFF-2026-11-02.md` | 暂停 GPU、转向热与电源安全的**决策理由** |
| `HANDOFF-2026-11-04.md` | **`vendor_boot_nofs1.img` 进 iOS 桌面** + 确定性判据（连续 5 轮 ≥4 轮） |
| `SYNTHESIS-2026-11-29.md` | 对全部幸存文档的世代表、时间线、事实清单、已排除项 |
| `COMPARISON-2026-11-29.md` | 恢复件与仓库现有文件的逐项对比 |
| `HANDOFF-17-lines-recovered.md` | 同一份文档的**行号重建稿**：从 `Read`/`grep` 输出按行号拼回，覆盖 **1,795 / 3,254 行**，缺口处标 `<!-- 缺 N 行 -->`（共 437 处）；含 §3「无人值守闭环」与 §1/§2.9–2.102 的大段 |
| `SHENG-LITE-BISECT.md` | **`sheng-lite-mask` 二分表**（2026-10-27，来自 Qoder 客户端记忆）：9 个掩码的结果，确定"挡启动的不是一个 job，而是几路网络守护进程"；`0x1180f`（7 项）可进桌面 |
| `HANDOFF-COLD-START-recovered.md` | **《交接文档 · GPU 上机工程冷启动》**（2026-11-12，437 行，来自 Codex 归档会话）：自称"唯一入口"，含资料地图、硬规矩、当轮状态、断点分析、**已证伪清单**、下一轮 `upper1` |
| `RECOVERY-EVIDENCE-MANIFEST.md` | 原始转录归档（85.6 MB）的清单：sha256、重建/解压命令、为什么没进 git、上传失败的两条路径与重试命令 |
| **`../GPU17-FINDINGS.md`** | 上述三份重建稿的**一页纸索引**：十条决定性结论（每条带章节号）+ 103 行逐轮导航。读 GPU 前先看这个 |
| `HANDOFF-17-edit-fragments.md` | 同一份文档的 **Edit 补遗**：25 段（3.9 万字符）在行号重建稿里搜不到的原文，**无行号、不能精确定位**，只作补充阅读；含 §2.6/2.7/2.8（frame trace 落盘修复、fix246 定性修正、fix247 裸块导出） |
| `HANDOFF-17-GPU-AND-AUTOLOOP-recovered.md` | **17 线 GPU 后期 73 段原文**（§2.13 → §2.110，fix221 → fix307，14.6 万字符），从 `~/.workbuddy/traces/` 的 `cat >>` heredoc 重建；前段与 §3/§4/§5 只在云端原文 |

## 注意

- 这些是**恢复件**，个别文档可能不是当时的最终版（抓取自会话里的写入快照）。
  凡与 `docs/` 下同名文件冲突，**以 `docs/` 里的为准**。
- `tools/` 下的四个脚本（`muyu-flash-mode.sh` 等）同样来自恢复件；
  `AGENTS.md` §3 说"上机只用 `tools/muyu-flash-mode.sh`"，但此前它不在任何仓库里。
