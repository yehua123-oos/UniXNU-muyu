# PROVENANCE — 每份恢复件的出处与证据等级

**等级**：① 设备实测（屏照/日志读数）　② 原文逐字（从客户端存储里捞回的原文）　③ 本会话提炼/推断（带章节号，可回查）

**校验**：`shasum -a 256 -c docs/PROVENANCE.sha256` 可逐字节验证下表。

| 文件 | 字节 | sha256（前16） | 数据源 | 提取方式 | 等级 |
| --- | --- | --- | --- | --- | --- |
| `docs/AUTOLOOP.md` | 6,085 | `31264778df106d7e` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/CONSISTENCY-2026-11-29.md` | 6,761 | `7b12cd4db3426033` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/GPU17-FINDINGS.md` | 37,997 | `8ce9203ee3a93380` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/OBSERVABILITY.md` | 4,343 | `5b6918ad494db92e` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/OPERATIONS.md` | 5,130 | `17a0123808a12d2f` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/RECOVERY-2026-11-29.md` | 9,125 | `612b8b8f5183aff4` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/history/ALIGNMENT-2026-11-01.md` | 5,353 | `3210eac32ad55f01` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/COMPARISON-2026-11-29.md` | 4,529 | `748872dece088a80` | 本会话 | 读遍幸存文档后重写 | ③ |
| `docs/history/HANDOFF-17-GPU-AND-AUTOLOOP-recovered.md` | 218,378 | `772ea80850f7e0d3` | ~/.workbuddy/traces | heredoc/Read/Edit 重组（见文件头） | ② |
| `docs/history/HANDOFF-17-edit-fragments.md` | 61,377 | `f4ddf9f639030270` | ~/.workbuddy/traces | heredoc/Read/Edit 重组（见文件头） | ② |
| `docs/history/HANDOFF-17-lines-recovered.md` | 274,132 | `b91099283a185992` | ~/.workbuddy/traces | heredoc/Read/Edit 重组（见文件头） | ② |
| `docs/history/HANDOFF-2026-10-25-TOUCH.md` | 14,229 | `6c43f4b8e070722d` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-10-25-TOUCH2.md` | 10,199 | `1c05ed844a3246f8` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-10-25-TOUCH3.md` | 13,466 | `5cc560e5fdf59692` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-10-25.md` | 16,817 | `4d2f3869b749cbc0` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-10-26-MIGRATION-REVIEW.md` | 9,374 | `b999a35691102752` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-10-26.md` | 13,287 | `53c99062d23f0c51` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-10-27.md` | 11,147 | `31581aaeb6dfe7d9` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-10-31.md` | 5,319 | `3f362b34c039b29a` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-11-01.md` | 9,314 | `be2473dd9cf19dba` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-11-02.md` | 12,473 | `6742fab088b20444` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-11-04.md` | 6,501 | `f69d0a60e8a50150` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-COLD-START-recovered.md` | 40,228 | `01e4cb7601981aa6` | ~/.codex/archived_sessions | custom_tool_call_output 里的 cat 输出 | ② |
| `docs/history/HANDOFF.md` | 14,960 | `7e35c03e6ae3aaa1` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/PLAN.md` | 6,019 | `210795867724234e` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/RECOVERY-EVIDENCE-MANIFEST.md` | 3,411 | `674b75ad0a09da42` | 本会话 | 读遍幸存文档后重写 | ③ |
| `docs/history/SHENG-LITE-BISECT.md` | 4,012 | `0fffd5fdbe741b04` | ~/.qoder-cn | 记忆文件 + 与 11-19 的对照分析 | ②+③ |
| `docs/history/SYNTHESIS-2026-11-29.md` | 11,878 | `c78fcf5cb5eedc28` | 本会话 | 读遍幸存文档后重写 | ③ |
| `tools/build-gpu-fix.sh` | 2,394 | `41fe6799cc96c4b0` | ~/.workbuddy/traces | Write 调用的 content，逐字 | ② |
| `tools/muyu-autoloop-27.sh` | 7,793 | `a773a6ac2b434b29` | ~/.workbuddy/traces | Write 调用的 content，逐字 | ② |
| `tools/muyu-autoloop.sh` | 3,418 | `c1c2a8dc6c28632f` | ~/.workbuddy/traces | Write 调用的 content，逐字 | ② |
| `tools/muyu-boot-census.sh` | 11,101 | `c04d78c75d056563` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `tools/muyu-collect-27.sh` | 3,057 | `4a63c4786e870e57` | ~/.workbuddy/traces | Write 调用的 content，逐字 | ② |
| `tools/muyu-collect-diag.sh` | 4,912 | `121045dfdd5fb894` | ~/.workbuddy/traces | Write 调用的 content，逐字 | ② |
| `tools/muyu-collect.sh` | 2,641 | `913983a70ef3e8c6` | ~/.workbuddy/traces | Write 调用的 content，逐字 | ② |
| `tools/muyu-flash-mode.sh` | 9,734 | `ab40f727443aa7d0` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `tools/muyu-power-check.sh` | 2,459 | `378ef17eae681135` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `tools/muyu-recovery-recon.sh` | 3,395 | `398d571ba319955b` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `tools/muyu-round-report.py` | 3,643 | `35ed9afb183e0ce2` | ~/.workbuddy/traces | Write 调用的 content，逐字 | ② |
| `tools/muyu-say.sh` | 1,270 | `aeef81b948a03e48` | ~/.workbuddy/traces | Write 调用的 content，逐字 | ② |
| `tools/original/build-gpu-fix.sh` | 2,394 | `41fe6799cc96c4b0` | ~/.workbuddy/traces | Write 原文副本 | ② |
| `tools/original/muyu-autoloop-27.sh` | 7,793 | `a773a6ac2b434b29` | ~/.workbuddy/traces | Write 原文副本 | ② |
| `tools/original/muyu-autoloop.sh` | 3,418 | `c1c2a8dc6c28632f` | ~/.workbuddy/traces | Write 原文副本 | ② |
| `tools/original/muyu-collect-27.sh` | 3,057 | `4a63c4786e870e57` | ~/.workbuddy/traces | Write 原文副本 | ② |
| `tools/original/muyu-collect-diag.sh` | 4,912 | `121045dfdd5fb894` | ~/.workbuddy/traces | Write 原文副本 | ② |
| `tools/original/muyu-collect.sh` | 2,641 | `913983a70ef3e8c6` | ~/.workbuddy/traces | Write 原文副本 | ② |
| `tools/original/muyu-round-report.py` | 3,643 | `35ed9afb183e0ce2` | ~/.workbuddy/traces | Write 原文副本 | ② |
| `tools/original/muyu-say.sh` | 1,270 | `aeef81b948a03e48` | ~/.workbuddy/traces | Write 原文副本 | ② |

## 说明

- ② 类**只保证“与客户端存储里的那一次写入逐字一致”**，不保证它是作者最终的版本；
  `docs/history/` 里同一文件可能存在多个历史版本，仓库只收了其中一个。
- ③ 类是本会话的提炼，**每条结论都带章节号**，可直接回到 `docs/history/` 查证。
- ① 类不在本表：那是设备读数，散在各交接文档的表格里。
