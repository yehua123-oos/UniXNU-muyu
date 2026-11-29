# 幸存文档研读报告（2026-11-29）

读了 `history/` 下 19 份文档 + `gpu/`、`cold-start/` 两份重建件，以及 `original-sessions/` 里的原始读数。
**结论按可靠性分级：✅ 有设备读数或文件哈希 = 事实；⚠️ 有推理链但未复测 = 判断；❌ 已知错误/已作废 = 别用。**

---

## 0. 一句话

**17 线（iPadOS 17.7.11）已经到过 iOS 桌面**（11-04，`vendor_boot_nofs1.img` `c7635cdb…`）；
**27 线（iPadOS 27.0.1 24A446）目前卡在 dyld 不提交 slide**（11-07，u82）；
中间的 GPU 278 轮（11-11→11-22，WorkBuddy 会话）在 17 线上把 GPU 链路做到"结案"又"回到渲染栈"。

---

## 1. 文档世代表（最重要，混用会出事）

| 文档 | 所属线 | 写作时间 | 状态是否仍然有效 |
| --- | --- | --- | --- |
| `PLAN.md` | 17 | 10-23 20:00 | 设备事实 ✅；官方优先原则 ✅；其余是历史 |
| `HANDOFF.md` | 17 | 10-24 08:40 | 部分作废（§0.2 声称列了作废项，但恢复件里**没有 §0.2 这一节**，见 §5.1） |
| `HANDOFF-2026-10-25*.md`（4 份） | 17 | 10-25 | 触摸调试史 ✅ |
| `HANDOFF-2026-10-26*.md`（2 份） | 17 | 10-26 | PreBoard 结论 ✅ |
| `HANDOFF-2026-10-27.md` | 17 | 10-27 | AKS 结论 ✅（**至今仍是最关键的一条**） |
| `AGENTS.md` | 17 | 10-28 后 | ⚠️ **已过时**：§0 写"能进 iOS 系统"、§1 说最新交接是 10-27 |
| `NEXT-PROMPT.md` | 17 | ~10-26 | ❌ **严重过时**：说"用户态起来后自动重启"，那是 10-26 的状态 |
| `HANDOFF-2026-10-31.md` | 17 | 10-31 | RPMh ARC voter ✅ |
| `HANDOFF-2026-11-01.md` + `ALIGNMENT-2026-11-01.md` | 17 | 11-01 | GPU 假设表 ✅；对齐 444 个提交 ✅ |
| `HANDOFF-2026-11-02.md` | 17 | 11-02 | 放弃 GPU 的决定 ✅ |
| `HANDOFF-2026-11-04.md` | 17 | 11-04 | **进桌面** ✅ |
| `HANDOFF-2026-11-06-EVENING.md` | **27** | 11-06 | 27 线起点 ✅ |
| `HANDOFF-2026-11-07.md` | **27** | 11-07 | 当前 27 线状态 ✅ |
| `gpu/GPU-*` | 17 | 11-11→11-22 | 278 轮 GPU 史 ⚠️（片段重建） |

> **危险点**：`AGENTS.md` 自己说"先读 `NEXT-PROMPT.md` 和 `HANDOFF-2026-10-27.md`"，
> 但那两份都是 17 线中期状态。**任何人照它做都会从 10 天前的位置开始。**

---

## 2. 真实时间线（只写有证据的）

| 日期 | 进展 | 证据 |
| --- | --- | --- |
| 10-25 | 触摸第一次应答：`MUYU TOUCH s33 m0 400k rc=0 id=0e0004326503`，芯片 **NT36532E** | TOUCH3 §1 |
| 10-25 | 根因是**我们自己的两个 bug**：`setSpiPins()` 从未被调用；`row()` 满 24 行后不再 `IOLog` | TOUCH3 §2 |
| 10-26 | 触摸在 iPadOS 里正常工作（`NativeNovatekTouch` 轮询读帧） | 10-26 §2 |
| 10-26 | 锁屏那句 **"Swipe up to upgrade" = `PreBoard.app` 的 `PREBOARD_SWIPE_FOR_UPGRADE`**，在 `PreBoard.loctable` 里 | 10-26 §3 |
| 10-27 | **PreBoard 要密码的根因 = 内核没发布 AppleKeyStore**；`KeyStoreProbe.cpp` 有三道门，我们全没过 | 10-27 §1.1 |
| 10-27 | 修法：`sheng-aks=1` + `sheng-aks-sls=3` + 放宽第 2 道门 → **PreBoard 消失，进进度条**；ephemeral 反而更差 | 10-27 §1.1 |
| 10-31 | `gpu_cc_gx_gdsc` 的父轨是 **RPMh ARC voter**（`gfx.lvl`→`mxc.lvl`），iOS 侧没有 CPU 投票路径 → 新写 `MuyuRpmhRsc` | 10-31 §1 |
| 11-01 | GPU 的 §10–§24 十条假设**全部失败**；原因是 GX 不是靠 OOB/投票打开的 | 11-01 §1.2 |
| 11-01 | 上游对齐：落后 **444** 个提交，修了 9 个问题，但**基类 ABI 不匹配未解决** | ALIGNMENT §1/§2 |
| 11-02 | **用户决定暂停 GPU**，主线转"热与电源安全"（本 port 无 thermal、无 DVFS、`wdt=-1`） | 11-02 §1 |
| 11-04 | **`vendor_boot_nofs1.img`（`c7635cdb…`）把启动推到 iOS 桌面**；判据：连续 5 轮 ≥4 轮进桌面 | 11-04 §0 |
| 11-06 | 切到 **iPadOS 27.0.1 24A446**；存储栈全通、根挂载成功、exec launchd | EVENING §2 |
| 11-06 | u37 `unexpected SIGKILL of launchd (namespace 9 code 0x8)` = **载荷没带 trust cache**；补上后进 u38 | EVENING §2 |
| 11-06 | u38 卡在 `fileset: original component called an unmapped kernel function` → prelink stub 陷阱 | EVENING §1 |
| 11-07 | 共享缓存整条链打通，**launchd 真能从缓存跑起来**；卡在 **dyld 不提交 slide** | 11-07 §1–§3 |
| 11-11→11-22 | GPU 278 轮（fix10–fix307）：fix157 §69.125「GPU 链路结案」→ fix239「第 14 次提交永久未 retire，hangCheck 是盲的」→ fix266「watchdog 咬合，卡点回到渲染栈」 | `gpu/GPU-*` |
| 11-21/22 | 设备事实收集 + TWRP 尝试；11-22 刷的是 **Magisk patched init_boot**，不是我们的 vendor_boot | WorkBuddy 11-22 会话 |

---

## 3. 事实清单（可直接用）

### 3.1 设备

- `muyu` / SM8635；`boot_a`、`vendor_boot_a` 各 **96 MiB**，`init_boot_a` 8 MiB，`userdata` **≈225 GiB**
- ABL 把 UniXNU payload 放进 **vendor_boot 的 ramdisk**，UEFI 用 `fastboot boot` 起 ✅
- payload 卷**从 UFS 的 vendor_boot 分区读**，不是扫内存映射（扫会挂 SPMI 总线）✅
- `userdata` 几何（我们这台）：`first_lba 0x2d3000 … last_lba 0x3b147fa`，**已扩容，硬编码必须重推** ✅

### 3.2 显示 / GPU

- muyu 面板是 **10-bit**（DT `qcom,sde-csc-type = "csc-10bit"`）；sheng 是 8-bit —— 两者 scanout 层无差异
- GX 不是 OOB/投票能打开的；`0x1e`（`HFI_H2F_MSG_GX_BW_PERF_VOTE`）能让 `CFG_GDSCR.POWER_UP_COMPLETE` 首次置位，但 `CP_ALWAYS_ON_COUNTER` 始终 `d=0` ✅
- 瓶颈是 `gen7_start` 的 42 条寄存器硬初始化 + 拿不到的 DT `multi_write` reglist ⚠️
- `sheng-vsync=60`：没有它整个 UI 按 1 Hz 走（swap 等待 1 s 超时）✅
- 禁用 Metal（`sheng-gpu-metal` 去掉）时 SpringBoard 是**软件光栅化**，会 45086 wakes/37 s 超限 ✅

### 3.3 触摸

- **NT36532E**，SPI `0xa90000`，GENI `qupv3_0_geni_se@ac0000`
- **这个 SE 的 FIFO 是关的，必须走 DMA**；DMA 链路已验证
- 轮询可用；**中断不能开**（开了面板停止推进帧计数）
- 固件：`novatek_nt36532_n81a_fw_csot.bin` 不在仓库里

### 3.4 用户态 / keybag

- **没有 SEP，也永远不会有真 keybag**。解法是官方 `AppleKeyStoreState`（`sheng-aks=1`）**诚实回答"无 keybag/无密码/未锁定"**，必要时 `sheng-aks-sls=3`（"无密码"）或 `=0`（"未锁定"）
- `KeyStoreProbe.cpp` 三道门：`offline-key-events=1`、`ephemeral-storage==1`、`sheng-aks=1`；persistent 下要放宽第 2 道
- 没有 AKS 时：`MKBEventsRegister()` 返回 NULL → `SessionSyncEngine.Keybag` 的 `cbz`+`brk #1` → **liveactivitiesd 初始化即死**

### 3.5 27 线

- 共享缓存按 **16 KiB 页**签名，必须 `CONFIG_XNU_NATIVE_CS_HASH_CACHE=y`（否则 EBADEXEC 85）
- 主缓存 + 79 个分片全部要打开（`n=80 fs=97/0`）
- JOP 键为 0 时认证指针不被签名 → 空 region id 也要 diversify
- **4 KiB 内核不走 `vm_shared_region_slide_part_v5()`**（`APPLE_ARM64_ARCH_FAMILY` 已定义），走标准 `slide_page_v5()`
- 面板**会丢弃 exec 路径上的 printf**，诊断必须塞进 panic 文本

---

## 4. 已排除（别再试）

| 假设 | 结论 | 出处 |
| --- | --- | --- |
| 硬件看门狗导致复位 | ❌ `wdt=-1` 后仍复位；`braveark-hold-reboot` 从未生效 | 10-27 §1.4 |
| pram 日志跨复位 | ❌ `magic=0 bytes=0` | 10-27 §1.4 |
| 改偏好绕过 PreBoard | ❌ 5 轮（minmig/ephemeral/reset=1/reset=2/lite）全失败 | 10-26-MIGRATION-REVIEW §2 |
| 搜 "Swipe up to upgrade" 定位二进制 | ❌ 死路 | 同上 §2.4 |
| OS 窗口头部 64B 全 0 = 不是 GPT+APFS | ❌ 误判，能正常挂载 | 同上 §2.2 |
| 启动窗口 1/2/3 GiB | ❌ 都会掉锁屏 | 10-25 |
| 禁 `liveactivitiesd` / `LiveActivities` / 4 个 job | ❌ 无效 | 10-25 |
| swap 校验器拒绝 surface | ❌ 一次都没拒绝 | 10-25 |
| 27 线 userdata 没刷好 | ❌ 哈希与 IPSW 一致 | 11-07 §5 |
| 27 线 union 没生效 | ❌ `cx=0,0,0,0` 四级全通 | 11-07 §5 |
| APFS 二次挂载 SystemOS | ❌ 必 EBUSY，改用 bindfs | 11-07 §5 |
| addrDiv 用 16 KiB 页内偏移 | ❌ u78 改过导致认证失败，已回退 | 11-07 §5 |

---

## 5. 文档本身的问题（必须修）

### 5.1 `HANDOFF.md` 缺 §0.2

`AGENTS.md` §1 说"`HANDOFF.md` §0.2 列了哪些历史结论已作废"，
但恢复出来的 `HANDOFF.md` 只有 §0–§11，**没有 §0.2**。
→ 要么恢复的是 10-24 早期快照，要么 §0.2 从来没写过。**这条引用现在是悬空的。**

### 5.2 `NEXT-PROMPT.md` 是 17 线旧版

它说"唯一未解卡点：用户态起来之后自动重启"——那是 **10-26** 的状态。
11-04 已经进桌面、11-07 已经是 27 线的 dyld 问题。**这份文件不能当任务书用。**

### 5.3 `AGENTS.md` 的时间点

§0 说"当前状态：能进 iOS 系统"（10-28），§1 让读 10-27 的交接。
但它自己又提到 27 线、format 2、`tools/muyu-flash-mode.sh`（10-28 才有的东西）——
说明它是**在 10-28 之后改过、但没有同步"最新交接是哪份"**。

### 5.4 17 / 27 两条线的产物混在一起

17 线保底：`vendor_boot_btn2.img` `534125e3…`、`vendor_boot_lite.img` `c58ad307…`、
`vendor_boot_nofs1.img` `c7635cdb…`（**进桌面**）、`userdata-root.sparse` `4c90d7a7…`
27 线：`vendor_boot_27-u38.img` `21578bcf…`、`vendor_boot_27-u83.img`（待做）

**这些镜像全都不在本地了**（`fw/` 里只剩 `vendor_boot_17*.img`）。

---

## 6. 当前真正的卡点（两条线分开说）

### 17 线：**没卡点，是"确定性"问题**

11-04 已经进桌面，只剩"每次都能吗"。判据已定：连续 5 轮 ≥4 轮进桌面。
之后 GPU 278 轮把渲染栈问题挖得很深（fix157 结案 → fix239/266 又回到渲染栈），
但**17 线的桌面是能进的**。

### 27 线：卡在 dyld slide

```
dyld → _shared_region_map_and_slide() 里 mappings_to_slide_cnt == 0
     → srp_slide_info == NULL → 缓存页原样拷贝
     → threaded pointer 保持原始 runtimeOffset（如 0x1a903070）
     → 用户态一用就跳未映射区 → EXC_BAD_ACCESS (esr=0x92000004) → launchd SIGSEGV
```

旁证：`0x180000000 + 0x1a903070 = 0x19a903070` 正落在 `dyld_shared_cache_arm64e.07` 区间内
⇒ 坏指针就是缓存内偏移，只差一个基址。

**下一步（11-07 §4 已定）**：在 `map_with_linking_np()` 和 `shared_region_map_and_slide_2_np()`
两个入口各加计数器，确定 pid 1 调的是哪一个（u83）。

---

## 7. 建议的下一步（按优先级）

1. **先修文档入口**：把 `AGENTS.md` §0/§1 的"当前状态"改成 11-07 的 27 线状态，
   把 `NEXT-PROMPT.md` 重写成 27 线任务书，或明确标注它是 17 线归档。
2. **27 线 u83**：按 11-07 §4 加两个计数器，判定 dyld 走的是哪条路径。
3. **作品范围整理**：把 11-07 §8 说的"worktree 改动还没进补丁"列成清单，
   决定哪些进 `patches/xnu-12377/*.patch`、哪些删掉（尤其是 JOP 键被写死成
   `0x1122334455667788` 这个实验值，**必须改回随机或进补丁时明确**）。
4. **17 线只在需要时用**：它已经能进桌面，是保底；不要拿它去验证 27 线的问题。

---

## 8. 这份报告的依据

- `history/` 19 份文档（逐份读了标题、一句话状态、关键小节）
- `gpu/GPU-HANDOFF-reconstructed.md`（278 轮，133 条有原文章节标题）
- `cold-start/COLD-START-RECONSTRUCTED.md`
- `original-sessions/`（822 个 WorkBuddy 输出，用于交叉验证 `MUYU DATA HB` / `procs` 读数）

**没读到的**：WorkBuddy 云端的 `GPU-HANDOFF.md` 原文（993 KB）与 `HANDOFF-17-GPU-AND-AUTOLOOP`——
需要登录 <https://www.workbuddy.cn> 才能下载。本报告里 GPU 部分凡标 ⚠️ 的，都以那份原文为准。
