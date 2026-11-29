# `sheng-lite-mask` 二分表（2026-10-27，来自 Qoder 会话记忆）

> **来源**：`~/.qoder-cn/projects/-Users-diannao-Documents-Qoder-2026-10-27-9ba7726c/memory/muyu-bisect-sheng-lite.md`
> （Qoder 客户端的项目记忆文件，原文 34 行，逐字保留在下方）。
> 仓库里原本**没有**这张表 —— `FAILURES.md` 只写了 `sheng-lite=1` 禁 21 项、单项用 `sheng-lite-mask`。

## 一句话

`sheng-lite` 挡住启动的**不是一个 job，而是好几路网络守护进程**。二分到 10-27 晚仍未收敛，
但已确定「最小充分集」至少含三类各取一个。

## 二分表

掩码：`bit i` = `lite_jobs` 表里第 i 项，**bit 0 = `com.apple.identityservicesd`**

| mask | 禁掉的 job | 结果 |
| --- | --- | --- |
| `0x1fffff` | 全部 21 项 | **进桌面**（基线，内核重建后已验证） |
| `0x7f0` | photo/media 7 项 | ❌ 只到 Apple logo，无进度条 |
| `0x1180f` | 网络/身份 7 项（identityservicesd, locationd, CommCenter, bluetoothd, softwareupdateservicesd, ndoagent, adid） | **进桌面** |
| `0xf` | identityservicesd, locationd, CommCenter, bluetoothd | ❌ logo |
| `0x11800` | softwareupdateservicesd, ndoagent, adid | ❌ logo |
| `0x801` | identityservicesd + softwareupdateservicesd | ❌ logo |
| `0x11803` | B2 全部 + identityservicesd + locationd | ❌ logo |
| `0x1180c` | B2 全部 + CommCenter + bluetoothd | ❌ logo |
| `0x180f` | B 组去掉 adid | ❌ logo（⇒ adid 必需） |
| `0x1080f` | B 组去掉 ndoagent | 已构建，**测试待做** |

## 关键结论（原文）

> The block is not one job. At minimum the minimal sufficient set contains one of
> {identityservicesd, locationd}, one of {CommCenter, bluetoothd}, and one of
> {softwareupdateservicesd, ndoagent, adid}; `adid` is confirmed necessary within the full set.
> Every proper subset of the 7 network jobs tested so far fails, so the likely outcome is that
> all 7 must stay disabled (still a real reduction from 21, restoring photo/media and misc daemons).

**失败模式一致**：失败配置停在 Apple logo（2–2.5 分钟，无进度条）；
成功配置 ~2 分钟内到桌面/锁屏。

## 机制

`sheng-lite-mask` 加在 `UniXNU-muyu/package/BootWatchdogPolicy.c`（一次内核构建，sha `59d2d8ed…`），
写的是和 `sheng-lite` 同一个 `disabled.plist`。上游 `UniXNU-sheng` 仍用同一张 21 项表，没有更细的指引。

## 每轮怎么跑（原文）

```bash
unixnu build payload ... --kernel-arg sheng-lite-mask=<mask>   # ≈1 分钟，不重编内核
patch-vendor-boot.py ... && fastboot flash vendor_boot ... && fastboot boot ...
```
`--kernel-arg` 会**覆盖** `board.toml` 里的同名参数，所以每轮不用改文件。
内核 cmdline 被 `UniXNU/scripts/unixnu/payload.py` 硬限 **1000 B**，当时总量 951 B。

设备侧：**每轮都要人手动断电重进 fastboot**（长按电源 10–15 s → 音量下+电源）。
电量可在 fastboot 用 `fastboot getvar battery-voltage` 读（本次 ≈3950–3970 mV）；fastboot 不充电，关机才充。

## 与后来的关系

11-19 的 GPU 记录里给出的答案是 **`sheng-lite-mask=3`**（bit0 identityservicesd + bit1 locationd），
理由是 §2.55 判读 `contextstored` 的 fan-out 串行初始化卡在 identityservicesd / locationd 两个 monitor，
并**保持 chronod 在**（禁 chronod 会让 SpringBoard 连锁屏都出不来，见 `docs/GPU17-FINDINGS.md` 第 10 条）。

而本表证明「只禁这 7 项能进桌面」（`0x1180f`），**且这 7 项的每一个真子集都失败**。
`mask=3` = bit0 + bit1，是 `0x1180f` 的**真子集** ⇒ 按本表应是**失败**，与 11-19 的推测相反。

> **订正（2026-11-29）**：本文件早先写「两者相容」，**过宽**。11-19 提出 `mask=3` 时手里没有这张表；
> 两者并看，`mask=3` 更可能落在失败那一类。真要试，先按本表的失败模式准备判据
> （失败 = 只到 Apple logo、无进度条）。
