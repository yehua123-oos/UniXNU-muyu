# PROVENANCE — 每份恢复件的出处与证据等级

**等级**：① 设备实测（屏照/日志读数）　② 原文逐字（从客户端存储里捞回的原文）　③ 本会话提炼/推断（带章节号，可回查）

**校验**：`shasum -a 256 -c docs/PROVENANCE.sha256` 可逐字节验证下表。

| 文件 | 字节 | sha256（前16） | 数据源 | 提取方式 | 等级 |
| --- | --- | --- | --- | --- | --- |
| `docs/AUDIT-2026-11-29.md` | 6,990 | `cd00dcaeafb08e88` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/AUTOLOOP.md` | 6,085 | `31264778df106d7e` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/CONSISTENCY-2026-11-29.md` | 8,731 | `ebe972d4cbb1ab58` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/DISPLAY-PORT-2026-11-29.md` | 16,811 | `d70a9de9a10edc85` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/GPU17-FINDINGS.md` | 39,173 | `9aef4466fac65da5` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/OBSERVABILITY.md` | 4,478 | `2ebfb77b1464fe15` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/OPERATIONS.md` | 9,504 | `e54c794f84322406` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/RECOVERY-2026-11-29.md` | 10,141 | `7230f4fdcc6b4ce1` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/SIBLINGS-2026-11-29.md` | 7,596 | `f723a4d681d79612` | 本会话 | 依据原文提炼，逐条带章节号 | ③ |
| `docs/history/ALIGNMENT-2026-11-01.md` | 5,529 | `1fabd8dd2920ef0b` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/COMPARISON-2026-11-29.md` | 4,529 | `748872dece088a80` | 本会话 | 读遍幸存文档后重写 | ③ |
| `docs/history/HANDOFF-17-GPU-AND-AUTOLOOP-recovered.md` | 218,554 | `b2b51700f6de476a` | ~/.workbuddy/traces | heredoc/Read/Edit 重组（见文件头） | ② |
| `docs/history/HANDOFF-17-edit-fragments.md` | 61,553 | `49255a748e101ba2` | ~/.workbuddy/traces | heredoc/Read/Edit 重组（见文件头） | ② |
| `docs/history/HANDOFF-17-lines-recovered.md` | 274,308 | `71ab93443262cd59` | ~/.workbuddy/traces | heredoc/Read/Edit 重组（见文件头） | ② |
| `docs/history/HANDOFF-2026-10-25-TOUCH.md` | 14,405 | `8ddeae87491b60b3` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-10-25-TOUCH2.md` | 10,375 | `4be261cb7a877aca` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-10-25-TOUCH3.md` | 13,642 | `54c2e665ef17bf50` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-10-25.md` | 16,993 | `ea623f21bde011cf` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-10-26-MIGRATION-REVIEW.md` | 9,550 | `1cc408d8db4b66f0` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-10-26.md` | 13,463 | `f64b4310485221f4` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-10-27.md` | 11,323 | `3386e9dda9cfd336` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-10-31.md` | 5,495 | `827323c6cd258263` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-11-01.md` | 9,490 | `62a43c0b0793fd19` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-11-02.md` | 12,649 | `df812d4b27acacf8` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-2026-11-04.md` | 6,677 | `5b1e10b590eda843` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/HANDOFF-COLD-START-recovered.md` | 40,404 | `90a58d2666ccc6ee` | ~/.codex/archived_sessions | custom_tool_call_output 里的 cat 输出 | ② |
| `docs/history/HANDOFF.md` | 15,136 | `61bd1444bd681043` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
| `docs/history/PLAN.md` | 6,195 | `2e1bfbc1216e800b` | ~/.dsh/sessions | Write 调用的 content，逐字 | ② |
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
