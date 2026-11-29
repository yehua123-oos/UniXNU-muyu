# EVIDENCE-INDEX — 关键读数在哪份文档的哪一行

**用途**：想核某条结论，先在这里找那条读数出现在哪，再回原文件看上下文。
只索引**可 grep 的探针前缀**；屏照/照片不在本表（它们在各交接文档的表格里）。

| 读数 | 含义 | 出现次数 | 代表位置 |
| --- | --- | --- | --- |
| `MUYU COLD` | 冷启动 8 行读数 | 1 | `STATE.md:35` — / `MUYU COLD X7` 是 `S0 … H1` / GMU 冷启动成功；`S3 … H0` = HFI 没握上 / |
| `MUYU DATA HB` | 数据/心跳 | 4 | `FAILURES.md:36` — / 进程启动后**卡死**、屏上停在 `MUYU DATA HB t=… n=2 ld=-` / **launchd 从未 exec**。正常机器 t=94 时 `procs=2` |
| `MUYU BEAT` | 进程/提交心跳 | 13 | `docs/history/HANDOFF-17-GPU-AND-AUTOLOOP-recovered.md:1357` — ② `GpuPowerProbe` 的 DCVS 循环里每 2 s 打一行 `MUYU BEAT t=%us sub=%u off=%u acc=%u rej=%u`， |
| `MUYU FBW` | 显示 swap 状态 | 14 | `docs/history/HANDOFF-17-GPU-AND-AUTOLOOP-recovered.md:675` — - `NativeLegacyDisplay.cpp`：`MUYU FBW` 行追加 **`cp=次数/最近/均值/最大`（毫秒）**，数据来自一直存在但从没被打印过的 `nati |
| `MUYU FWEDGE` | GPU 提交 wedge | 5 | `docs/history/HANDOFF-17-GPU-AND-AUTOLOOP-recovered.md:239` — 145.772s MUYU FWEDGE sub=a done=9 wait=24 to=2 |
| `MUYU STUCK` | 线程卡住 | 5 | `docs/history/HANDOFF-17-GPU-AND-AUTOLOOP-recovered.md:264` — **改动**（`BootReset.c` stall_census）：新增 `last_thread[8]` 保存 spin 线程指针；STUCK 行从 thread→task→p |
| `MUYU TOUCH` | 触摸探针 | 64 | `docs/TOUCH-PORT.md:339` — MUYU TOUCH GCC vote=4c7c0200 extra=00000000 halt c2x=00004000 core=00004000 s4=00004000 |
| `MUYU HWFP` | 硬件指纹 | 7 | `docs/history/HANDOFF-17-edit-fragments.md:379` — - 新增 `muyuHardwareFingerprint()`：CP 证明 live（C10）后、任何 client submit 覆盖前，一次性读回 5 块硬件指纹，`MUYU |
| `MUYU STALL` | 停滞 | 7 | `docs/AUTOLOOP.md:82` — `MUYU STALL` 里"某 tid 独占一核几十秒"多半是 idle 线程，不能当自旋证据。 |
| `SWAPD` | swap 完成 | 22 | `docs/AUTOLOOP.md:110` — （`在推进` / `**停住**` / `单样本（不能判趋势）`）；`SWAPD` 与 `SWAPT` 单独拆开，避免把 |
| `SWAPT` | swap 传输 | 5 | `docs/AUTOLOOP.md:110` — （`在推进` / `**停住**` / `单样本（不能判趋势）`）；`SWAPD` 与 `SWAPT` 单独拆开，避免把 |
| `offline scratch Data mount failed` | Data 卷挂载失败 | 9 | `AGENTS.md:84` — #    load_init_program 立刻 panic("offline scratch Data mount failed: 2")，镜像永远到不了系统。 |
| `launchd SIGKILL` | launchd 被杀 | 1 | `docs/HANDOFF-2026-11-06-EVENING.md:44` — / u38 / 不再有 launchd SIGKILL；改为 `fileset: … unmapped kernel function from 0xfffffff00aa7bd7 |
| `unexpected SIGKILL` | 进程被杀 | 5 | `FAILURES.md:35` — / `unexpected SIGKILL of launchd with reason -- namespace 9 code 0x8` / **MAC 策略拒绝 exec**： |
| `EBADEXEC` | 缓存签名被拒 | 3 | `FAILURES.md:43` — / 共享缓存签名为 **EBADEXEC 85** / 缓存按 **16 KiB 页**签名，内核 4 KiB / `CONFIG_XNU_NATIVE_CS_HASH_CACHE |
| `unmapped kernel function` | prelink stub 陷阱 | 6 | `FAILURES.md:44` — / `fileset: original component called an unmapped kernel function from 0xfffffff00aa7bd74` |
| `failed to start` | initproc 起不来 | 16 | `STATE.md:11` — slide/rebase 在 u98 已打通，真机停在 launchd 拉 job（failed to start!，疑 Data 卷挂载） |
| `mount[3]` | mount 阶段 1 | 2 | `docs/CONSISTENCY-2026-11-29.md:84` — / `hitos`：`mount[3]` 66 = 缺 `boot-manifest-hash` / `HANDOFF-2026-11-06-EVENING` §2 与 `NEXT |
| `boot-manifest-hash` | 卷身份 | 8 | `FAILURES.md:18` — / `… owner SystemOS mount failed: 80` / **EAUTH**，来自 `native_owner_publish_boot_manifest() |
| `PREBOARD_` | PreBoard 文案 | 12 | `FAILURES.md:31` — / 屏上一句 **“Swipe up to upgrade”**，怎么点都没用 / 这句是 **PreBoard.app 的 `PREBOARD_SWIPE_FOR_UPGRADE |
| `nvt_identify` | 触摸芯片识别 | 37 | `FAILURES.md:68` — / `nvt_identify` 返回 -19（ID 不匹配） / 还没读到正确的 MISO / 控制器未被正确选中 / 见 `docs/TOUCH-PORT.md` §下一步 / |

## 按文件统计

| 文件 | 命中条数 |
| --- | --- |
| `docs/TOUCH-PORT.md` | 82 |
| `docs/history/HANDOFF-17-lines-recovered.md` | 33 |
| `docs/history/HANDOFF-17-GPU-AND-AUTOLOOP-recovered.md` | 29 |
| `docs/history/HANDOFF-17-edit-fragments.md` | 14 |
| `docs/HANDOFF-2026-11-07.md` | 13 |
| `FAILURES.md` | 10 |
| `docs/history/HANDOFF-2026-10-26.md` | 9 |
| `docs/history/HANDOFF-2026-10-25-TOUCH3.md` | 9 |
| `docs/IPADOS27-MIGRATION.md` | 8 |
| `docs/history/SYNTHESIS-2026-11-29.md` | 6 |
| `docs/history/HANDOFF-2026-10-25-TOUCH.md` | 6 |
| `docs/HANDOFF-2026-11-06-EVENING.md` | 5 |
| `REPRODUCE.md` | 4 |
| `docs/CONSISTENCY-2026-11-29.md` | 3 |
| `STATE.md` | 3 |
| `docs/AUTOLOOP.md` | 3 |
| `docs/history/HANDOFF-2026-10-25.md` | 2 |
| `docs/history/HANDOFF-2026-11-04.md` | 2 |
| `AGENTS.md` | 1 |
| `docs/GPU-PROBE-RUNBOOK.md` | 1 |
| `docs/history/COMPARISON-2026-11-29.md` | 1 |
| `docs/history/README.md` | 1 |
| `docs/history/HANDOFF-2026-10-25-TOUCH2.md` | 1 |

## 四、视觉证据（① 类里的图片/录像）—— 已全部丢失，只留引用索引

**这些文件在 2026-11-28 的全盘删除中丢失，且无法从任何客户端存储恢复**：
`Write`/`Read` 只记录文本，不记录二进制。下表只说明**它们曾在哪份文档里证明什么**，
用于判断哪些值得重拍。

| 引用路径 | 引用次数 | 首次出现 | 上下文（该行片段） |
| --- | --- | --- | --- |
| `logs/vendor_boot_gpu_fix219-clkp-logs/muyu-675b2e5d/msgbuf.txt` | 3 | `docs/history/HANDOFF-17-edit-fragments.md:314` | - 关键数据源 `logs/vendor_boot_gpu_fix219-clkp-logs/muyu-675b2e5d/msgbuf.txt`：fix219 与 fix247 的 kernel ar |
| `logs/vendor_boot_gpu_fix280-logs/muyu-67526437/msgbuf.txt` | 2 | `docs/history/HANDOFF-17-GPU-AND-AUTOLOOP-recovered.md:724` | `logs/vendor_boot_gpu_fix280-logs/muyu-67526437/msgbuf.txt` 的 `NATIVE-NVT` 全时间线： |
| `logs/2026-10-25-19-05-35-323.jpg` | 1 | `docs/TOUCH-PORT.md:1216` | 屏幕原图 `logs/2026-10-25-19-05-35-323.jpg`，转正/放大件 |
| `logs/2026-10-25-19-47-13-293.jpg` | 1 | `docs/TOUCH-PORT.md:1290` | （原图 `logs/2026-10-25-19-47-13-293.jpg`，转正件 `logs/2026-10-25-touch/stage35-crop.png`。） |
| `logs/2026-10-25-touch/device-truth/regulators-recovery.txt` | 1 | `docs/TOUCH-PORT.md:1067` | `logs/2026-10-25-touch/device-truth/regulators-recovery.txt`（recovery 状态下 name=state 全量）。 |
| `logs/2026-10-25-touch/device-truth/touch-nodes.txt` | 1 | `docs/TOUCH-PORT.md:1056` | 见 `logs/2026-10-25-touch/device-truth/touch-nodes.txt`。关键三条： |
| `logs/2026-10-25-touch/dump6-rows.png` | 1 | `docs/TOUCH-PORT.md:1437` | ### 30.3 上机结果（2026-10-25 21:05 截图，`logs/2026-10-25-touch/dump6-rows.png`） |
| `logs/2026-10-25-touch/stage34-rot.png` | 1 | `docs/TOUCH-PORT.md:1217` | `logs/2026-10-25-touch/stage34-rot.png`、`stage34-rows.png`。原始读数： |
| `logs/2026-10-25-touch/stage35-crop.png` | 1 | `docs/TOUCH-PORT.md:1290` | （原图 `logs/2026-10-25-19-47-13-293.jpg`，转正件 `logs/2026-10-25-touch/stage35-crop.png`。） |
| `logs/2026-10-29-20-30-54-132.jpg` | 1 | `docs/GPU-PROBE-RUNBOOK.md:131` | `muyu-gpu-power=3` 的 panic 屏（照片 `logs/2026-10-29-20-30-54-132.jpg`）读数，与清单预期对照： |
| `logs/2026-10-29-21-17-49-960.jpg` | 1 | `docs/GPU-PROBE-RUNBOOK.md:227` | `logs/2026-10-29-21-17-49-960.jpg`）： |
| `logs/2026-10-29-gpu/clk-summary-gpu.txt` | 1 | `docs/GPU-CLIFFS-MMIO.md:19` | / 运行中的 Android / `logs/2026-10-29-gpu/clk-summary-gpu.txt`、`logs/2026-10-29-gpu/dmesg.txt` / — / |
| `logs/2026-10-29-gpu/dmesg.txt` | 1 | `docs/GPU-CLIFFS-MMIO.md:19` | / 运行中的 Android / `logs/2026-10-29-gpu/clk-summary-gpu.txt`、`logs/2026-10-29-gpu/dmesg.txt` / — / |
| `logs/2026-10-30-18-39-31-476.jpg` | 1 | `docs/GPU-PROBE-RUNBOOK.md:431` | / 失败对照 / `logs/2026-10-30-18-39-31-476.jpg` / `cold=6 ph=5 fw=00000901` / |
| `logs/2026-10-30-18-46-34-306.jpg` | 1 | `docs/GPU-PROBE-RUNBOOK.md:430` | / 照片 / `logs/2026-10-30-18-46-34-306.jpg` / 成功摘要 / |
| `logs/2026-11-02-18-24-56-235.jpg` | 1 | `docs/THERMAL-PORT.md:12` | / first device run / `vendor_boot_thermal1.img`, photo `logs/2026-11-02-18-24-56-235.jpg` / |
| `logs/2026-11-08-14-36-26-878.jpg` | 1 | `docs/HANDOFF-2026-11-08.md:100` | ## 5. u155 面板读数（照片 `logs/2026-11-08-14-36-26-878.jpg` 转录） |
| `logs/2026-11-08-18-05-12-331.jpg` | 1 | `docs/BUILD-NAMING.md:47` | / 面板照片 / `logs/2026-11-08-18-05-12-331.jpg`（保持相机原名，台账里登记 tag） / |
| `logs/android-harvest-20261101-135328/dmesg.txt` | 1 | `docs/THERMAL-PORT.md:268` | / Android loads `qcom_tsens.ko` and the driver runs / `logs/android-harvest-20261101-135328/dmesg.tx |
| `logs/android-harvest-20261101-135328/interrupts.txt` | 1 | `docs/THERMAL-PORT.md:269` | / TSENS interrupts are live (30/32/34, low counts) / `logs/android-harvest-20261101-135328/interrupt |
| `logs/muyu-XXXX/msgbuf.txt` | 1 | `docs/AUTOLOOP.md:105` | tools/muyu-round-report.py logs/<TAG>-logs/muyu-XXXX/msgbuf.txt |
| `logs/u88-worktree-untracked.txt` | 1 | `docs/HANDOFF-2026-11-07.md:398` | 未跟踪文件清单 `logs/u88-worktree-untracked.txt`。这是 u73–u88 全部内核改动 + 诊断的离线快照， |

合计 **22** 条路径引用（另有 58 处“照片”、16 处“屏照”的散文式提及，没有文件名）。

### 必须重拍的（文字捕捉不到、只在屏上存在几秒）

| 要拍到的东西 | 什么时候出现 | 判读价值 |
| --- | --- | --- |
| **`MUYU COLD` 8 行**（`X7/X6/D0–D5`） | 内核 t+10 s，一闪而过 | 判 GMU 冷启动是 `S0…H1`（成功）还是 `S3…H0`（HFI 没握上） |
| **panic 大字**（3x 字形） | 崩溃时；若 UI 仍在刷帧会被盖掉 | 唯一能看到内核 panic 文本的通道 |
| **进度条上的 stage 文本** | 启动中持续打印 | 停住时那一行直接说明停在哪个 boot task |
| **锁屏是否 "Swipe up to upgrade"** | 用户态起来后 | 区分 PreBoard 升级页与正常锁屏 |
| **SpringBoard 是否画出图标** | 进桌面后 | 判 GPU 渲染是否真的落到 scanout |

> 拍照规范（踩过坑）：所有照片/视频可能被旋转 90°，先 `exif_transpose` 再判断；
> console 的 8x16 字拍不清，panic 屏是 3x 字形才可读。见 `docs/AUTOLOOP.md` §4 与各交接文档。
