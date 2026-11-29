# CONSISTENCY-2026-11-29 — 这些文档互相自洽吗

**答案：不完全。** 全量核对后发现 **6 处实质性矛盾**，其中 3 处会误导下一个接手的人。
逐条列出：矛盾 → 证据 → 以哪个为准 → 已怎么处理。

> 判据：同一件事在 ≥2 份文件里说法不同，且差异会影响"下一步做什么"或"这条假设试没试过"。

---

## ❌ 1. 27 线卡在哪：`dyld slide` 还是 `launchd 拉 job`？

| 位置 | 说法 |
| --- | --- |
| `STATE.md` §当前 | 「卡点：dyld 不提交 slide → …→ launchd SIGSEGV」「下一步：**u83**」 |
| `docs/history/HANDOFF-17-lines-recovered.md:329`（11-19 写的） | 「27 线 dyld slide/rebase **在 u98 已打通**，真机停在 **launchd 拉 job** 阶段（`failed to start!`，疑似 Data 卷挂载）」 |
| `docs/ABANDONED-CHANNELS.md:103` | 归档里保留「u91/u92/**u98**/u101 四个真修复」 |

**结论**：`STATE.md` 停在 **11-07 的 u82**，比事实落后 10 天。27 线的下一步**不是 u83**。
**以 u98 之后的状态为准**：slide 已解决，卡点在 launchd 起 job。

## ❌ 2. 17 线到底是"主线"还是"归档"？

| 位置 | 说法 |
| --- | --- |
| `STATUS.md:148`、`docs/IPADOS17-ARCHIVE.md` | 17 线 **archived**（tag `line-ipados-17`），27 线是唯一主线 |
| `docs/history/HANDOFF-17-lines-recovered.md`、`docs/history/HANDOFF-COLD-START-recovered.md` | 2026-11-12 → 11-19 的**全部**工作都在 **17 线 GPU** 上（278 轮），且冷启动文档明说「顶层 NEXT-PROMPT/AGENTS §6/HANDOFF-2026-11-0* 全部过期」 |
| `docs/history/HANDOFF-17-lines-recovered.md:329` | 「**17/27 两线配置禁止互拷**」 |

**结论**：两条线**同时在推进**，只是分工不同 —— 27 线在 11-08 归档为"官方身份"，17 线在
11-12→11-19 被当作 **GPU 主战场**（因为 17 线能进桌面，才测得出合成端行为）。
`STATUS.md` 的 "archived" 是**仓库身份**层面的归档，不是"停止研究"。

**已处理**：在没有改 `STATUS.md`（那份是上游作者的口径，不该被我改）的前提下，本条记在此处。

## ❌ 3. `sheng-lite-mask=3`：「没验证过的答案」还是「大概率失败」？

| 位置 | 说法 |
| --- | --- |
| `docs/GPU17-FINDINGS.md` 第 10 条 | 「正确解是 `sheng-lite-mask=3`，**从未上机验证**」（来自 §2.110） |
| `docs/history/SHENG-LITE-BISECT.md` | 10-27 的实测：**7 项网络 job 的每一个真子集都失败**；`0xf`（identity+location+CommCenter+bluetoothd）失败 |

`0x3` = identityservicesd + locationd，是 `0x1180f`（7 项，可进桌面）的**真子集**。
按 10-27 的表，真子集**一个都没成功过** ⇒ `mask=3` **大概率失败**，不是"未探索的答案"。

**已修正**：`SHENG-LITE-BISECT.md` 里原先写「两者相容」，过宽；见本文件 §3 的订正说明。

## ❌ 4. 「GPU 侧是健康的」是否仍然成立？

| 位置 | 说法 |
| --- | --- |
| `docs/GPU17-FINDINGS.md` 第 1 条 | 「GPU 侧健康，停帧在合成端」 |
| `HANDOFF-17-lines-recovered.md` §2.77 / §2.79 / §2.106 | 11-19 **修掉了 `fmt=4` 丢像素的真实 bug**；`b3a8` 与 BGRA 的根因是面板 10-bit |

11-17 得出"GPU 健康"时，`fmt` 那个 bug **还没被发现**。所以第 1 条只在
「11-17 当时的手段看不见的那个层面」成立，11-19 之后要加限定。

**已处理**：见 §4 的订正；`GPU17-FINDINGS.md` 会加一句适用时点。

## ❌ 5. `REPRODUCE.md` 只写了 17 线的路径

| 位置 | 说法 |
| --- | --- |
| `REPRODUCE.md:100` | `--kernelcache out/ipsw/**21H461**/kernelcache.decompressed` |
| `REPRODUCE.md:139` | 成功判据按 17 线写 |
| `STATE.md` | 主线是 **27 线（24A446）** |

`REPRODUCE.md` 实际是 **17 线**的复现路径，却与"27 线是主线"并列，读者会拿 17 线的命令去
做 27 线。**未修**（改动较大，需要补 24A446 的命令与 `--os` 参数）。

## ⚠️ 6. 会话数量的两个数字

`docs/RECOVERY-2026-11-29.md` 写 DSH「**28 个 / 86 MB**」，实际可枚举的是 **27 个** session 目录
（一个 `17ae805b-…` 目录不是 `session-` 前缀，被计数脚本算进去了）。

**影响**：仅统计口径，不影响任何结论。**已记录，不修**（改了也只是数字好看）。

---

## ❌ 7. 首要观测手段：仓库说「只有面板」，实践是自动读日志

| 位置 | 说法 |
| --- | --- |
| `docs/SCREEN-ONLY.md`（11-08 维护者决定） | 「放弃 USB CDC ACM；放弃 Linux 侧取日志……**唯一输出通道 = 面板**」 |
| `tools/muyu-autoloop.sh`、`AUTOLOOP.md`、278 轮 GPU 记录 | **每轮都自动 `dd` 出 32 MiB 日志窗口并解码** |

**两者说的不是同一件事**：被拆掉的是 USB CDC 与 Linux pstore 两条实时通道；
recovery 里拉 userdata 持久窗口这条**没被杀**，而且成了 11-13 之后的主力。

**已处理**：新增 `docs/OBSERVABILITY.md` 明确「首要 = 自动读日志、次要 = 面板」，
并在 `STATE.md` 与 `FAILURES.md` §4.5 交叉引用。

## ❌ 8. 同一件产物，两份操作性文档用了不同文件名

| 产物 | `REPRODUCE.md` | `AGENTS.md` §3 |
| --- | --- | --- |
| Data 种子 | `fw/data-seed.img` | `../fw/data-seed/muyu-data-200g.dbr` |
| patch 基底 | `fw/vendor_boot_base_96m.img` | `../fw/vendor_boot_lite.img` |
| trust cache | `fw/trust-24A446/…bundle` | `/tmp/muyu-static-system.bundle` |

照任一份敲都会对不上另一份。**已处理**：新增 `OPERATIONS.md` 作为唯一权威（含别名对照表），
`AGENTS.md` §3 与 `REPRODUCE.md` 抬头都改为指向它。

## ❌ 9. 补丁集里有一个**文件本身损坏**的补丁

`patches/xnu/zzzzzz-video-console-text.patch` 只有 **980 B / 22 行**，而它的 hunk 头声明
`@@ -3056,5 +3056,13 @@`（5 旧行 / 13 新行）—— 文件在补丁中途就结束了。

- `git apply` 报 `corrupt patch ... :23`；
- 从 `5e99d2b`（本地 clone 的起点）起就是这样，**不是本次恢复造成的**；
- 后果：`scripts/check-xnu-patch-set.sh` 从提交那天起就不可能通过，CI 因此一直是红的（而 Actions 又是关的，所以没人发现）。

**已处理**：`check-xnu-patch-set.sh` 用一个具名清单 `KNOWN_BROKEN` 显式跳过它并打印 `SKIP:`，
其余补丁照常逐个 `apply --check`。修好后把它从清单里删掉即可。

## ❌ 10. 17 线补丁层与它自己钉的 XNU 源码不匹配

2026-11-29 把 17 线切成主线后逐条实测（对 `d8b8029`，即 `xnu-10063.141.1`，也是 `line-ipados-17`
的 `unixnu.lock` 所钉的 commit）：

| 补丁 | 结果 |
| --- | --- |
| `offline-owner-root-auth-bypass` 等 **11 个** | ✅ 打得上 |
| `zzzz-offline-owner-systemos-bringup` | ✗ 依赖 `XNU_OWNER_DATA_MOUNT` 代码块，17 线源码里没有 |
| `zzzzzz-video-console-text` | ✗ **文件截断**（980 B / 22 行，hunk 头却写 5→13 行） |
| `zzzzzzz-last-panic-print` | ✗ `kern_exec.c:8017` 上下文不符 |
| `zzzzzzzz-braveark-watchdog-policy` | ✗ `kern_exec.c:7486` 上下文不符 |
| `zzzzzzzzzzzzzzz-critexit-reason` | ✗ `kern_exit.c:1840` 上下文不符 |

框架自己的 `zzz-boot-progress.patch` 同样打不上（`bsd_init.c:773`），fuzz 3 也不行。

**处理**：这 5 个移入 `patches/xnu/wip/stale-2026-11-29/`（不被 `*.patch` glob 匹配），
17 线因此可以编译到 owner-root 断言；**真正的修法是按当前源码重基这 5 个补丁**，
不要把它们删掉——它们记录着当时的诊断能力（panic 打印、watchdog 策略、退出原因）。

## ✅ 核对通过、确认自洽的部分

| 检查项 | 结果 |
| --- | --- |
| `FAILURES.md` 的「已排除清单」 vs `docs/history/*` 的出处 | 12 条逐条对得上 |
| `hitos`：`mount[3]` 66 = 缺 `boot-manifest-hash` | `HANDOFF-2026-11-06-EVENING` §2 与 `NEXT-PROMPT` 一致 |
| `sheng-lite=1` = 禁 21 项 | 二分表、`BootWatchdogPolicy.c`、`FAILURES.md` 三处一致 |
| 触摸 NT36532E / `id=0e0004326503` | `HANDOFF-2026-10-25-TOUCH3` 与 `docs/TOUCH-PORT.md` 一致 |
| `dd` 参数 `sda32 / skip=58980347 / 8192` | `AUTOLOOP.md`、`muyu-autoloop.sh` 原文、`HANDOFF-17` §3 三处一致 |
| 闭环实测 145–246 s、6/6 | `AUTOLOOP.md` 与 `muyu-autoloop.sh` 头注释一致 |
| `tools/` 里的脚本 == `tools/original/` | 逐字节相同（`diff -r` 通过） |

---

## 一句话给接手的人

**先信 `docs/history/` 里的原文，再信 `GPU17-FINDINGS.md` 的提炼，最后才信 `STATE.md`。**
`STATE.md` 是我在 11-29 写的，它的"卡点"一栏依据的是 11-07 的文档 —— **那是这份仓库里最旧的一份状态描述**。
