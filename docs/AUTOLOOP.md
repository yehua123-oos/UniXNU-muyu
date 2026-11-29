# AUTOLOOP.md — 无人值守跑一轮并自动收日志

**用途**：改完一个镜像，不需要人守着屏幕、不需要人按电源键，机器自己
刷 → 启动 → 等它自己复位 → 进 recovery 拉日志 → 解码 → 报告。

> 来源：`HANDOFF-17-GPU-AND-AUTOLOOP.md` §3（2026-11-13/17 的实测记录）。
>
> **2026-11-29 更新**：这些脚本的**原文已全部找回** —— 它们在 `~/.workbuddy/traces/` 的
> `Write` 调用里（954 次 Write，其中 8 次是这些脚本）。仓库 `tools/` 下的
> `muyu-autoloop.sh` / `muyu-collect.sh` / `muyu-round-report.py` / `muyu-say.sh` /
> `muyu-collect-diag.sh` / `build-gpu-fix.sh` / `*-27.sh` 现在**都是原文**，
> 重建版留档在 `tools/original/`（内容相同，仅作对照）。
>
> 注意原文里 `W=/Users/diannao/pad7pro-xnu` 是**写死的**（见 §4.6），换机器必须先改。

---

## 1. 一轮闭环做什么（`tools/muyu-autoloop.sh`）

```bash
tools/muyu-autoloop.sh fw/vendor_boot_gpu_fixNNN.img [timeout_s]   # 默认 420 s
```

| # | 动作 | 说明 |
| --- | --- | --- |
| 1 | `fastboot flash vendor_boot` + `fastboot boot` | 这是这块板**仅允许**的两个写操作 |
| 2 | 什么都不做，等 | 内核自己写 PMIC SDAM cell 并武装 Gunyah watchdog；watchdog 把平板复位回 fastboot |
| 3 | fastboot 再次出现后**恢复 stock vendor_boot** | payload ramdisk 下 recovery 起不来；这步同时恢复充电 |
| 4 | 进 recovery，`dd` 出 32 MiB 持久日志窗口并解码 | 见 §3 |
| 5 | 打印 `[reset]` 行 | 说明 cell 是否写入、走了哪条复位路径 |

**实测时序**：2026-11-13 的 fix9–fix14，复位在 `fastboot boot` 后 **145–246 s** 到达，6/6 次。
**当成"几分钟"而不是精确值** —— 它等于系统崩溃时序 + hypervisor watchdog 超时。

**语音兜底**：任何需要人手的分支（找不到 fastboot / 镜像没起来 / 超时没复位 / recovery 没起来）
都用 `say` 喊出来再退出，不用盯屏。

---

## 2. 挂死时用 `tools/muyu-collect.sh`

```bash
tools/muyu-collect.sh TAG [timeout_s] &    # 默认最多等 30 分钟
```

流程：等设备回 fastboot → 恢复 stock → 进 recovery → 拉日志 → 解码 → 语音提醒。
**用法是挂后台，然后人去按电源键**（这是唯一需要手的步骤）。

---

## 3. 拉日志的固定参数（换设备必须改）

```bash
adb reboot recovery
adb exec-out 'dd if=/dev/block/sda32 bs=4096 skip=58980347 count=8192' > window.bin
# 预期正好 33554432 字节（32 MiB）
```

- `sda32` = userdata；`skip=58980347` 是**日志窗口在 userdata 内的块偏移**，
  和 `board.toml` 的 `[userdata]` 几何一起推导，改了分区就全变；
- 大小不是 32 MiB ⇒ **userdata 布局变了**，先别分析，回头核对几何。

解码：

```bash
python3 <UniXNU-sheng>/scripts/read-sheng-log.py --decode window.bin --out logs/<TAG>-logs
# 产物：logs/<TAG>-logs/muyu-*/msgbuf.txt（按轮次拆分）
```

---

## 4. 血泪坑（照抄，不要重新发明）

1. **`fastboot` 绝对不能接 `| head` / `grep -m1`** —— SIGPIPE 会让设备端 fastboot 服务卡死，
   拔插 USB 都救不回。正确做法：`fastboot devices > /tmp/fb.txt 2>&1` 再 grep。
2. **`fastboot boot` 返回后设备仍然短暂枚举在 fastboot**。立刻查 fastboot 会把
   "启动前状态"误判成"已重启"。脚本必须**先等它消失**，再等它出现。
3. 设备可能停在**上一轮的 recovery** 而不是 fastboot → 先 `adb reboot bootloader`，这步不能跳。
4. **单轮不可靠**：同一镜像 fix224 五轮 = 481 / 176 / 175 / 175 / 175 s。
   任何 A/B 必须**同镜像重复 ≥2 次**。
5. 计数器口径会变：fix232 的 `swap=1024` 是口径变化，不是真帧数；
   `MUYU STALL` 里"某 tid 独占一核几十秒"多半是 idle 线程，不能当自旋证据。
6. 路径写死：老脚本里 `W=/Users/diannao/pad7pro-xnu` 是硬编码，换机器要改。
   本仓库的版本改成从脚本位置推导 `ROOT`。
7. 重编 addon 后必须整条链走完：plugin → `make-gpu-addon` → 取 CDHash →
   trust-append（zsh 不分词，hash 逐个写参数）→ payload → `patch-vendor-boot`。

---

## 5. 配套

| 脚本 | 用途 |
| --- | --- |
| `tools/muyu-flash-mode.sh xnu <img>` / `stock` | 刷 payload / 恢复 stock（闭环内部调用） |
| `tools/muyu-collect-diag.sh` | 诊断导出（需 `sheng-diag-export` boot arg），能拉 `frames.trace` 与 mesa log |
| `tools/muyu-round-report.py <msgbuf.txt>` | 单轮时间线报告：各探针首末时间/计数/40 s 分桶峰值 |
| `logs/ALL-ROUNDS-SUMMARY.tsv` | 248 轮核心指标的机器可读全表 |

**本仓库现已包含**：`muyu-autoloop.sh`、`muyu-collect.sh`、`muyu-lib.sh`（三者按本文档重建，
首次使用先 `tools/muyu-autoloop.sh --dry-run <img>` 验证路径）。

`muyu-round-report.py` 也已重建（`--selftest` 可离线自验）：

```bash
tools/muyu-round-report.py logs/<TAG>-logs/muyu-XXXX/msgbuf.txt
tools/muyu-round-report.py <msgbuf.txt> --bucket 40 --json
```

输出：每条探针的次数 / 首末时间 / 40 s 分桶峰值 / 单调计数器的首末值，并给一句判读
（`在推进` / `**停住**` / `单样本（不能判趋势）`）；`SWAPD` 与 `SWAPT` 单独拆开，避免把
wait/timeout 当成 offer/complete。

**仍缺**：`muyu-collect-diag.sh`、`muyu-say.sh`
（原文提到但脚本正文已随本地删除丢失；`muyu-lib.sh` 的 `muyu_say()` 会用系统 `say` 兜底）。

---

## 6. 为什么值得先修好这条链

17 线的 GPU 排查跑了 **278 轮**（fix10 → fix307）。每一轮都要：
刷镜像 → 等复位 → 拉 32 MiB → 解码 → 看几十个计数器。

**手动做一轮 ≈ 10 分钟且必须守着**；闭环做一轮 ≈ 4–5 分钟且**人可以做别的事**。
更重要的是：闭环会让"重复 ≥2 次"变成默认行为，而这正是这台机器上唯一可靠的判读方式
（单轮时间从 175 s 到 481 s 都出现过）。
