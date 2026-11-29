<!-- 来源：~/.codex/archived_sessions/rollout-2026-11-12T17-59-18-*.jsonl 的 cat 输出；
     原文 437 行 / 30 KB，Codex 工具输出曾被截断（原文 token 数 12027/13595），
     本文件是截断后能取到的完整前台部分；末尾可能缺附录。 -->

# 交接文档 · GPU 上机工程冷启动

> 📌 **历史存档**：这是当时的交接原文，不是现状。现状见 `STATE.md`；与其他文档冲突时以 `docs/CONSISTENCY-2026-11-29.md` 的裁定为准。


**状态快照时间：2026-11-12 16:42 北京（08:42 UTC）｜工作区：`/Users/diannao/pad7pro-xnu`｜线：17 线 / 21H461 / Adreno740**

> **这份文档是什么**：给「接手者」（人或 AI）的**唯一入口**。读完这一份即可安全续做，不需要先啃完
> `GPU-HANDOFF.md` 的 3900 行逐轮日志。它只写**当前状态、硬规矩、已证伪清单、下一轮动作、判读格**。
> **它不是历史记录**：每一条结论的推导、屏照逐字转录、代码定位，都在 `GPU-HANDOFF.md` 对应章节，按索引去查。
>
> ⚠️ **顶层 `NEXT-PROMPT.md`、`AGENTS.md` §6、`HANDOFF-2026-11-0*.md` 全部过期**（停在 11-02～11-04 的
> 27 线迁移 spike）。`AGENTS.md` 的 §2 官方优先原则和 §5 硬性禁令**仍然有效**，但 §6「当前下一步」不要执行。
> 以本文档为当前状态基准。

---

## 0. 三十秒读完

| 项 | 现状 |
| --- | --- |
| 目标 | 让 17 线（iPadOS 17 / 21H461）上的 Adreno740 真正接管渲染，进桌面 |
| 已完成 | Tier-1 内核 GPU 开机进桌面**曾**验证过；GPU 内核 bring-up 七步、CP/ring/fence、SMMU 全部打通 |
| **当前 blocker** | **用户态图形栈整体没启动** —— 13:48 那次 boot 内核 GPU 全绿，却连一次 frame offer、一次 device open 都没有 |
| 设备 | `vendor_boot` = **原厂**，设备**不在 fastboot / adb**，正在 rec 充电（最后读数 3668 mV @ 16:24） |
| 账本 | 最后一条 `2026-11-12T08:24:56Z flash vendor_boot fw/stock/vendor_boot.img … rc=0`（UTC） |
| **下一个动作** | 设备回 fastboot → 刷 `fw/vendor_boot_gpu_upper1.img` → 等 ticker 刷 3–4 遍 → 拍**含最顶上 `MUYU LIVE` 行**的完整屏照 → 按 §6.2 判读 |
| 这一轮的目标 | **定位关卡 1，不是修好 GPU**。不要并行试多条假说 |

**不要给时间承诺。** 关卡 1 尚未定位，每轮之间设备要回 rec 充 1–2 h，实验窗口被供电硬约束；量级以天计。

---

## 1. 资料地图（按需要读，不要通读）

| 想干什么 | 读哪里 |
| --- | --- |
| 快速进入状态 | 本文档 §0–§6 |
| 某条结论怎么推出来的 | `GPU-HANDOFF.md` 对应章节（下表导航） |
| 刷机脚本能做什么、不能做什么 | `tools/muyu-flash-mode.sh` 文件头注释（权威） |
| 上机手册 / 判读表 / 仓库边界 | `docs/GPU-ONDEVICE.md` |
| 与 uke 27 线的差异 | `docs/GPU-UKE-ALIGNMENT.md` |
| 已拆除的日志通道（别重启） | `docs/ABANDONED-CHANNELS.md`、`docs/SCREEN-ONLY.md` |
| 27 线迁移 / 上游 sheng 方案 | `docs/IPADOS27-MIGRATION.md`、`GPU-HANDOFF.md` §34 / §42 |

`GPU-HANDOFF.md` 章节导航（前 32 节无 `§` 前缀）：

- **§0–§10**：Tier-1 交接、仓库红线、工具链、已知坑、上机闸门（**§1 红线、§7 闸门、§8 坑必读**）
- **§11–§23**：GMU 固件、SMMU attach、上下文到 Ready、`input_bits` 修正、首个 `-3` 出现
- **§24–§33**：换表 / CP ring / fence 整族实验，**结论是整族证伪**（§33 结案）
- **§34–§38**：uke 历史复盘、ABI 订正、WaitFence 链、CP 硬件诊断、reassert1 证伪 + 找到缺 restart hook
- **§39–§43**：restart1 刷入与证伪、离线/虚拟环境研究、上游盘点、restart2 构建
- **§44–§48**：restart2 屏照、原厂刷回、restart3 构建、restart1 对照、13:48 屏照**初判（已被 §49 推翻）**
- **§49**：⭐ **最重要**。用户补充观察后修正为「稳态卡滞」，字段精确解码、三 boot 对比、断点重定位
- **§50**：原厂刷回、充电交接
- **§51**：⭐ 关卡表 + `upper1` 镜像的字段定义与判读格

---

## 2. 硬规矩（每条都有事故或白跑的代价）

### 2.1 设备与刷机红线

1. **只用 `tools/muyu-flash-mode.sh`**，禁止手敲 `fastboot flash boot` / `fastboot flash recovery` / `fastboot reboot`。
   正常模式**只写 `vendor_boot`**；`boot` + `recovery` 只有 `restore-stock --yes` 会动。历史上两次误刷导致整机重刷。
2. **UEFI 是 `fastboot boot` 从 RAM 引导的，断电 / 重启即丢**。每次充电回来继续 UniXNU，**必须重新刷诊断镜像**。
3. **回 rec 充电前必须先刷原厂** `fw/stock/vendor_boot.img`（`bash tools/muyu-flash-mode.sh stock`）。
   该模式不引导 UEFI、不重启、不写 `boot`/`recovery`/`userdata`。fastboot 本身不充电；
   长按电源 10–15 s 关机 → 插**墙充 5V/2A+** 1–2 h（电脑 USB 500 mA 会进「充电图标↔尝试启动」死循环）。
4. **`fastboot getvar` 输出必须先落文件**，不要接 `head` / `grep -m1` —— SIGPIPE 会打死设备端 fastboot 服务。
5. 刷前只读预检：`fastboot devices` 非空、`adb devices` 空、`current-slot=a` / `slot-unbootable:a=no`、
   `battery-voltage`（< 3700 mV 脚本会告警）、镜像 sha 与账本一致。设备不在 fastboot 就**等用户**，不要轮询、不要自旋等待器。
6. **面板是唯一输出通道**（USB CDC ACM 与 Linux pstore 已拆，见 `ABANDONED-CHANNELS.md`；`PREVIOUS XNU LOG` 不跨复位）。
7. **27 / 17 线红线**：`UniXNU-muyu`（27 线）与 `UniXNU-muyu-17`（17 线）的 `board.toml` 禁止互拷；
   ad-hoc 显示 / GPU 改动只落 `UniXNU-muyu-17/package/`。`UniXNU-27` / `UniXNU-uke` / 框架仓 `payload.py` 勿动。
   17 线基线镜像是 `fw/vendor_boot_nofs1.img`（`c7635cdb`），不是 `vendor_boot_27-uNNN.img`。

### 2.2 与用户交互的约定（用词是缩略语，别按字面理解）

| 用户说 | 实际含义 | 该做什么 |
| --- | --- | --- |
| **「在线」/「设备在线」** | 设备已回到 **fastboot** | 先只读预检，再按既定镜像刷入 |
| **「发了」** | 屏照已放进 `logs/` | 找 `logs/` 里最新时间戳的 jpg，判方向 → 逐行转录 → 写章节 |
| **「刷原厂」** | 要去 rec 充电 | 立即 `stock`，不引导 UEFI、不续做实验 |
| **「继续 … 但我也要回 rec 充电」** | 设备让给充电 | 本轮**不刷 UniXNU 镜像**，只做离线准备 / 构建 |

### 2.3 单轮标准作业流程（不要跳步）

```
选一个且只选一个假说 → 写清「若 X 则假说不成立」的判读格 → 只加只读诊断行
→ 备份改动文件 + 记 sha → 三步构建 → 核对 sha / strings / 构建日志无 error
→ 等设备回 fastboot → 预检 → 刷 → 等 ticker 刷 3–4 遍 → 完整屏照
→ 逐行视觉转录（不采信 OCR 十六进制）→ 按事先写好的判读格下结论
→ 追加 GPU-HANDOFF.md 章节 + 今日工作日志 + 核对 ledger
```

**判读格必须在刷机前写好。** 事后找解释是这一个月最大的时间黑洞。

---

## 3. 当前精确状态（截至 16:42 北京）

| 项 | 值 |
| --- | --- |
| `vendor_boot` | **原厂** `fw/stock/vendor_boot.img` |
| 设备连接 | `fastboot devices` 空、`adb devices` 空（16:39 只读核查） |
| 电池 / 槽位 | 3668 mV @ 16:24；`slot=a unbootable=no retry=6` |
| ledger 末条 | `2026-11-12T08:24:56Z flash vendor_boot fw/stock/vendor_boot.img 69f1e38c…fd rc=0`（**无 `boot` 记录**） |
| 源码基线 | `BravearkLastLog.c` = `restart3` + `upper1` 一行只读诊断 + census 频率 `pass%12`→`pass%3`；改前备份 `/tmp/restart4-backup/BravearkLastLog.c`（sha 前缀 `221758ce`） |
| 未动 | `UniXNU-sheng` 工作树、主树、`Adreno740` 子模块、`fw/gpuaddon-17-full.bin`、owner trust、addon |

### 3.1 镜像清单（sha256 已复核，全部 77,393,920 B，原厂 100,663,296 B）

| 文件 | sha256 | 用途 / 何时用 |
| --- | --- | --- |
| `fw/stock/vendor_boot.img` | `69f1e38c6ab70050ef86e37a36319443c1eddc4355543ab5395b895d0bcb96fd` | 充电前必刷；当前已刷 |
| `fw/vendor_boot_gpu_restart1.img` | `29963d92794fa51db5927e0d96a1951c558b2af59bc48116fee2331946b99976` | 补 GPU restart hook；§40 已证伪「缺 hook 是断点」 |
| `fw/vendor_boot_gpu_restart2.img` | `bf0a1c33c5306dff516c15e8c96e8e4fc10ea4daf063767b7c684e2f5e23358f` | Q7/Q8 诊断；§45 判 `-3` 与 GPU hang 解耦 |
| `fw/vendor_boot_gpu_restart3.img` | `ca332a0bcbe58984fa9242dd074d7c8e4224e4981c1fbc0bd3da5dbba5312201` | 严格只读 Q7 + `RT2 n0` 哨兵；**§49 判定对当前卡滞路径无用**，待命即可 |
| **`fw/vendor_boot_gpu_upper1.img`** | **`26ef2fb0ce41ce7d31c8f59e2394497a89fe77d7517aa4712c4ebe92cd15fcce`** | ⭐ **下一轮刷这个**：上层里程碑 `MUYU UP` 行 |

UEFI：`fw/boot-17line-043f7120.img`（sha `043f7120…5bd3`），**每次 `xnu` 都要带 `MUYU_UEFI=` 指定 17 线副本**。

### 3.2 关键屏照（`logs/`）

| 文件 | 方向 | 内容 |
| --- | --- | --- |
| `2026-11-12-12-14-41-437.jpg` | **正立**（EXIF=1） | `restart1`：`RT n1`、`-3`、NVT frames → §40 |
| `2026-11-12-13-18-48-138.jpg` | **正立** | `restart2`：全零但 `-3` 仍在、`calls=7` → §45 |
| `2026-11-12-13-48-39-917.jpg` | **180° 倒置但 EXIF=1** | `restart1` 稳态卡滞：**缺最顶部 LIVE 行** → §49 |

---

## 4. 技术地图：断点到底在哪

### 4.1 剩余三道关卡（必须按顺序过）

| # | 关卡 | 状态 | 说明 |
| --- | --- | --- | --- |
| **1** | **用户态图形栈为何没启动** | **未定位，当前 blocker** | 内核 GPU 全绿，但 Metal bridge / display client / 用户态渲染栈整体没起；`upper1` 就是为定位它建的 |
| 2 | `VK_ERROR_INITIALIZATION_FAILED`（`-3`） | 代码链已定位，**未修** | §45.4：`NativeAdrenoMetalPlugin.mm:400 ← nmb_device_open ← Device::system_default_with`。候选① 17 线 addon 缺 `turnip-darwin-keep-device-after-restart.patch`（需重建 addon）；② 重建 owner-signed `NativeAdrenoMetal.bundle` 补失败上下文（会连带改 bundle 签名 / CDHash / trust / addon **四个输入**） |
| 3 | 提交 / fence / hangcheck / restart 层 | 未验证 | §40 的 `RT n1` + `H h1 r1` + `Z5 f32/4/0/0` 说明这条路径存在，但不是每次复现 |

### 4.2 三 boot 对比（§49.7，读懂这张表才不会走回头路）

| 观测 | §40 `restart1` / 3420 mV | §45 `restart2` / 3861 mV | **13:48 `restart1` / 3883 mV** |
| --- | --- | --- | --- |
| `PROBE st/cp/b` | — | `97 / 10 / 24` | **`97 / 10 / 24`** |
| `GPU calls/refused/tc/ts` | — | `7/7/7/00000000` | **`0/0/0/ffffffff`** |
| `B i` | — | `i48` | **`i40`** |
| `RT / H / Z5` | `n1` / `h1 r1` / `f32/4/0/0` | 全零 | 全零 |
| `X7` / `R` / `NATIVE-NVT` / Q | `68f2` / `-3` / 有 / 有 | `68f2` / `-3` / 5 行 / 有 | **`K0` / 无 / 无 / 无** |

**结论**：同一份 `restart1`、电量只差 22 mV，两次结果不同 ⇒ **非确定性启动分叉，不是电量**。
13:48 那条路径**连 `-3` 都没产生**，比 §45 的 device 创建失败**更靠前**。
⇒ §45 的强结论（「`-3` 与 GPU 空闲无关 → 转 Turnip 补丁」）**不能套用到本分叉**。

### 4.3 屏上关键行的字段解码（速查）

- **`PROBE st=97 cp=10 b=24`** = 内核 GPU bring-up **全绿**：
  `st` 是 `%x`，`0x97 = 0x90+7` → GPU context 七步走到 `Ready`；`cp=10` → C10，CP/ring/fence 全成功、
  publishMetal gate 已过；`b=0x24` 是 `ArmSmmu4KObserveStreams()` 的**只读 observe 正常终态**，
  **不是 attach 卡死**（成功 attach 写 `0x21`、失败写 `0x30`；barrier 只是 `dsb sy`）。
  ⚠️ 别被 11-11 的「attaching CPU never came back」（crumb `0x1b`）先例带偏，本 boot 不是那类 MMIO hang。
- **`GPU calls=0 refused=0 tc=0 ts=ffffffff`**：`ts` 是 transfer status 初值 `-1`，**从未被写过**；
  配合 `tc=0` ⇒ 显示 transfer / frame offer 路径**一次都没进过**，不是「跑了但失败」。
- **`hold=1 pres=1`**：`muyu-dump-at=20` 在 t≈20 s 拿走面板、系统继续 headless 启动，**本来就该是一屏文本**；
  §45 也是 `hold=1`。所以「没苹果 logo」本身不是新故障，但「以往这时候早到桌面」说明以往显示客户端能抢回面板。
- **`LIVE p=<pass> t=<uptime>`**：ticker 每 **5 s** 整批重绘所有 `MUYU` 行（`muyu_dump_later()` → `IOSleep(20s)` →
  `for(pass=1;;) IOSleep(5000)`）。用户说「刷了好几遍一样的内容」= **ticker 还活着**（内核没 panic / 没死锁），
  但所有计数器逐遍不动 ⇒ **稳态卡滞**。拍屏照**必须包含这一行**；`p`/`t` 直接给出卡了多久。
  `pass%3==0`（`upper1` 起，15 s）会带 `muyu_proc_census()` 进程普查，可看 launchd / SpringBoard / render server 起没起。
- **`i40` vs `i48`**：`muyu_gpu_bits[0]` = publish 交给 user connection 的 GPU client VA 窗口位数 `2^input_bits`。
  两个 boot 不同 ⇒ 非确定性，**但本 boot `B f0 s0 b0 n0`（`mount_fail` 全零）说明没有 client 尝试 open，
  窗口压根没被检验过** ⇒ 只能列为必测变量，**不能当因果证据**。

---

## 5. 已证伪清单 —— 不要重复投入

| 结论 / 假说 | 判定 | 出处 |
| --- | --- | --- |
| mode 0/1/2 换表、CPU 写 TTBR0、CP aperture 切换、客户端页表、提交时序 | **整族证伪**，别再在换表上投入 | §24–§33 |
| 「上游 `2949667` 判决 mode 2 冻 ring」 | 依据不成立，那只是 15 分钟就被证伪的假设 | §33 / §34 |
| `-3` = `VK_ERROR_DEVICE_LOST` | **订正**：`-3 = VK_ERROR_INITIALIZATION_FAILED`，`-4` 才是 DeviceLost | §33 |
| 「断点就是缺 GPU restart hook」 | 补上 hook 后 `RT n1` 成功但 `-3` 原样不动 → **证伪** | §38 / §40 |
| secure-mode 假说（`CP_SET_SECURE_MODE`） | 降级 | §41.4 / §42.4 |
| 上游「全局 GFSR latch 挂住 render server」 | 13:48 路径未命中（`Q8 g0`、无 R 行、无 `fail()`） | §42.3 / §49 |
| `restart2` 的诊断扰动导致全零 | 降级（13:48 跑的是 `restart1`，同样全零） | §49.7 |
| 电量决定启动分叉 | 排除（3861 vs 3883 mV，差 22 mV） | §49.7 |
| 13:48 是「拍得早 / 更早阶段瞬时快照」 | **撤销**，是稳态卡滞；「再拍一张稳定屏照」建议作废 | §48 → §49.1 |
| 「`R`/`X7` 消失 ⇒ 上层已解」 | 错，是整条链路未启动 | §49.6 |
| USB CDC ACM / Linux pstore 日志通道 | 已拆除，约 29 轮零结论，**别重启** | `ABANDONED-CHANNELS.md` |

**两处会话内判读更正（未单列章节，别再犯）**：`%.40s` 并没有截断内容；
`gpuWr(0x0908, 0)` 在 Q0–Q6 stall 分支里原本就有，**不是 restart2 新增**。

**一个诱人的假线索**：`bridge/priming_cache_loader.cpp` / `graphics_cache_loader.cpp` 里的
`VK_ERROR_INITIALIZATION_FAILED` 是 **"Offline only" 的 host 测试 shim**（文件头明示），不是运行时路径，
不要据此推断 shader cache 校验失败（§45）。

---

## 6. 下一轮：`upper1`（唯一动作）

### 6.1 执行

```bash
# 0) 等设备回 fastboot（用户说「在线」）；先只读预检
cd /Users/diannao/pad7pro-xnu
bash tools/muyu-flash-mode.sh status

# 1) 唯一刷机命令（只写 vendor_boot）
MUYU_UEFI=fw/boot-17line-043f7120.img \
  bash tools/muyu-flash-mode.sh xnu fw/vendor_boot_gpu_upper1.img

# 2) 等 ticker 刷 3–4 遍（约 15–20 s），拍完整屏照放进 logs/
#    必须拍到屏幕最顶部 "MUYU LIVE p=… t=…" 行 —— 13:48 那张就缺这行
```

`upper1` 基于 `restart3`，**纯只读、零行为改动**（唯一例外是 census 打印频率 60 s → 15 s）。

### 6.2 `MUYU UP` 行格式与判读决策树

```
MUYU UP lg=<stage>/<init>/<start>/<dt> s=<found>/<status> op=<opened>/<closed> mf=<code>/<count> i=<ias> r=<reason|'-'>
```

| 字段 | 来源 / 含义 |
| --- | --- |
| `lg` | `native_legacy_stage` / `init_result` / `start_result` / `dt_attached` → legacy display bring-up 走到哪步（1..10） |
| `s` | `native_legacy_surface_found` / `surface_status` → IOSurface 有没有找到 |
| `op` | `native_adreno_publish_stats()` 的 `opened` / `closed`（纯只读 getter）→ **有没有用户态客户端连过 GPU 服务** |
| `mf` | `native_adreno_mount_fail[0]/[3]` → 连接是否被拒、拒了几次 |
| `i` | `muyu_gpu_bits[0]`（§4.3 的 `i40/i48` 变量） |
| `r` | `muyu_gpu_reason[0]`，`-` = 没写 = 没走到 §45.4 的 `-3` 失败路径 |

所有符号 `weak_import` + 判空，缺链接打印哨兵（`0xffff` / `0xffffffff` / `-2`）而不改变行为。

| 观测 | 结论 | 下一步方向 |
| --- | --- | --- |
| `op=0` + `lg` 停在早期 + census 无用户态进程 | 关卡 1 = **用户态根本没起来** | launchd / root volume / 挂载时序 |
| `op=0` 但 `lg` 已到 10 | 服务发布了却没有 client | Metal bridge 加载 / bundle 签名 / trust cache |
| `op>0` 且 `mf≠0` | client 连了但被拒 | 对照 `mount_fail` 与 `i` 窗口大小 |
| `r≠'-'` | 回到 `-3` 链路 | 关卡 2 成为主战场 |

### 6.3 屏照处理规范（这里翻过好几次车）

1. **每轮先判方向**，不要沿用上一轮的结论。12:14 / 13:18 是**正立**；13:48 是 **180° 倒置但 EXIF `orientation=1`**
   （相机倒着拿、没写方向标记）。Vision OCR 会自动转正，但**像素是倒的**，裁切必须先 `hflip,vflip`。
2. 一律带 `ffmpeg -noautorotate`；不带会按 EXIF 自动转竖版导致 crop 越界。
   中间 PNG 若带旋转 metadata 也会越界 ⇒ **原图单条滤镜链一次完成**：
   `ffmpeg -noautorotate -i <jpg> -vf "hflip,vflip,crop=2600:540:0:0,scale=5200:1080" out.png`
3. **zsh 不做变量分词**，`crop` 参数写死，别用 shell 变量拼。
4. 无 PIL，EXIF / 尺寸用 `sips` / `exiftool`。
5. 流程：**Vision OCR 定位行序 → 窄条 3× 放大 → 逐行视觉转录**。
   **不采信 OCR 的十六进制**（`0` 常被读成 `O/D/8`）；关键行必须放大复核。
6. 右侧 `x=2600…3840` 也要单独裁切查一遍，别漏行。

---

## 7. 命令与资产速查

### 7.1 三步构建链（改 `package/*.c|cpp` 后重新出镜像）

```bash
cd /Users/diannao/pad7pro-xnu

python3 UniXNU/unixnu build kernel -D UniXNU-muyu-17 \
  --uefi /Users/diannao/pad7pro-xnu/Mu-Silicium \
  --edk2 /Users/diannao/pad7pro-xnu/Mu-Silicium/Mu_Basecore -j 8

python3 UniXNU/unixnu build payload -D UniXNU-muyu-17 -j 8 \
  --data-ramdisk fw/data-seed.img \
  --owner-trust-cache fw/trust-21H461/owner-trust-17-full.bundle \
  --gpu-addon fw/gpuaddon-17-full.bin \
  --unique-chip-id 0000000000000001 \
  --kernel-arg sheng-fb-gpu=1 --kernel-arg sheng-gpu-addon=1 --kernel-arg sheng-gpu-metal=1

python3 UniXNU-muyu-17/scripts/patch-vendor-boot.py \
  --base /tmp/base96.img --payload UniXNU/out/muyu/payload/payload.img \
  --output fw/<新镜像名>.img
```

- `/tmp/base96.img` = `fw/vendor_boot_nofs1.img` 复制后 `truncate -s 100663296` 零填充；
  **必须 96 MiB**，否则 72 MiB payload 过不了分区上限检查。
- `--gpu-addon` 要的是 `make-gpu-addon.py` 产出的 **blob**，不是 bundle 目录。
- `--trust-cache` 与 `--owner-trust-cache` **二选一**，后者替换前者、跳过白名单。
- `cmdline > 1000 B` 会被 `build payload` 硬闸拒绝；加参数前先删无消费者的旧参数。
- 构建后必核：`shasum -a 256`、`strings <img> | grep` 新诊断串、构建日志 `grep -i error\|warning`。

### 7.2 刷机脚本模式

| 命令 | 行为 |
| --- | --- |
| `status` | 只读：镜像、设备、槽位、电池 |
| `preflight` | 检查 / 修复启动槽位 |
| `xnu [IMG]` | 刷 UniXNU `vendor_boot` + `fastboot boot` UEFI（需 `MUYU_UEFI=`） |
| `write [IMG]` | 只刷不引导（重复启动普查用） |
| **`stock`** | 原厂 `vendor_boot`，充电用，**不引导 UEFI / 不重启** |
| `restore-stock --yes` | 写 `boot` + `vendor_boot` + `recovery`，仅在 rec 都进不去时用 |
| `ledger` | 打印 `logs/flash-ledger.tsv` |

### 7.3 离线能力（设备充电时可推进，不占真机窗口）

- `UniXNU-muyu-17/scripts/audit-gpu-restart-off…2027 tokens truncated…isk+TrustCache`。**用户确认进了桌面**，`MUYU GPU` 行出现几次但全部为 0（§15.1） |
./docs/GPU-ONDEVICE.md:313:| **Tier-1e2：增强诊断（已上机，06:57）** | ✅ **当前运行镜像** `fw/vendor_boot_gpu_tier1e2_probe.img`（`8a0f6ff0…`，64,811,008 B，内核 `b2846224…`，cmdline **996 B / 48 参**）：关 park（`offline-legacy-console-quiet=0`）、dump 60 s、强符号 `muyu_handoff_snapshot()` 一次读全计数、`MUYU OFFER`/`MUYU SWAP` 写 msgbuf。flash + boot 均 `rc=0`，用户读屏 **`calls>0 refused>0 o=0`** ⇒ **桥已通、presenter 已创建，但 `gpuClient=false`，仍 CPU copy**。设备坐实 §13.6 第 2 步（用户态 scanout client）是唯一剩余缺口（§15.7） |
./docs/GPU-ONDEVICE.md:522:### 11.5 下一步（设备需先长按电源回 fastboot）
./docs/GPU-ONDEVICE.md:645:  `NEXT-PROMPT.md:641`、`_archive/notes/handoffs/HANDOFF-2026-10-25.md:248`
./docs/GPU-ONDEVICE.md:733:`native_gop_presenter_create()` → `set_source(handoff,nub)` → `attach(home)` →
./docs/GPU-ONDEVICE.md:734:`start(home)` → `gpuHandoffPresenter=handoff`。muyu-17 的对应插入点是
./docs/GPU-ONDEVICE.md:768:| `UniXNU-muyu-17/package/LegacyDisplayProbe.cpp` | ① 头部加 `gpuHandoffPresenter`、`native_gop_gpu_offer`（**5 参数**）、`native_gop_presenter_set_source` 声明与 4 个计数变量；② 在 `extern "C" {` 之前加 `native_legacy_gpu_offer` / `native_legacy_gpu_fallback_observed` 的**显式 `extern "C"` 强定义**（替换 `LegacyDisplayStubs.c` 的 weak 空桩）；③ 在 `if(started && phase==4)` 里仿 `UniXNU-sheng:545-558` 创建 handoff presenter | +37 |
./docs/GPU-ONDEVICE.md:775:备份在 `/tmp/muyu-handoff-1794378882/`。
./docs/GPU-ONDEVICE.md:795:→ `set_source(handoff,nub)` → `attach(home)` → `start(home)` → `gpuHandoffPresenter=handoff`。
./docs/GPU-ONDEVICE.md:827:`BUILD_EXIT=0`（日志 `/tmp/muyu-handoff-build.log`）。打包前删除了
./docs/GPU-ONDEVICE.md:843:| 独立镜像 | `fw/vendor_boot_gpu_tier1e_handoff.img`（64,811,008 B，sha **`5dbfb604…`**），ramdisk 与 `payload.img` 逐字节一致（偏移 4096） |
./docs/GPU-ONDEVICE.md:851:| `MUYU GPU` 行 | 判读 | 下一步 |
./docs/GPU-ONDEVICE.md:863:  bash tools/muyu-flash-mode.sh xnu fw/vendor_boot_gpu_tier1e_handoff.img
./docs/GPU-ONDEVICE.md:881:| `flash vendor_boot fw/vendor_boot_gpu_tier1e_handoff.img`（`5dbfb604…`） | `rc=0` |
./docs/GPU-ONDEVICE.md:925:   - `LegacyDisplayProbe.cpp` 新增强符号 `extern "C" void muyu_handoff_snapshot(char*,unsigned)`，
./docs/GPU-ONDEVICE.md:943:| `_muyu_handoff_snapshot` / `_native_legacy_gpu_offer` | ✅ external（强符号） |
./docs/GPU-ONDEVICE.md:989:  14 版 weak 空桩已彻底消除；`muyu_handoff_snapshot()` 强符号绑定成功（没有 `nolink`）。
./docs/GPU-ONDEVICE.md:1000:`native_gop_handoff_call()`（`:240`）→ `handoffCall()`（`:211`）进入。
./docs/DISPLAY-RESOLUTION.md:64:| GPU 合成器走 Metal | 17 线未完成（uke 在做） |
./patches/xnu-27/muyu-console-clear.patch:8:+	/* muyu: DarwinBoot leaves its handoff text on the panel in a 2x font, and XNU's console draws a
./drivers/GopFramebuffer/NativeGOPPresenter.cpp:47:    static IOReturn handoffCall(uint32_t op,task_t task,const void *in,size_t inSize,void *out,size_t outSize);
./drivers/GopFramebuffer/NativeGOPPresenter.cpp:48:    static IOMemoryDescriptor *handoffMemory();
./drivers/GopFramebuffer/NativeGOPPresenter.cpp:211:IOReturn NativeGOPPresenter::handoffCall(uint32_t op,task_t task,const void *in,size_t inSize,void *out,size_t outSize) {
./drivers/GopFramebuffer/NativeGOPPresenter.cpp:233:IOMemoryDescriptor *NativeGOPPresenter::handoffMemory() {
./drivers/GopFramebuffer/NativeGOPPresenter.cpp:240:extern "C" IOReturn native_gop_handoff_call(uint32_t op,task_t task,const void *in,size_t inSize,void *out,size_t outSize) {
./drivers/GopFramebuffer/NativeGOPPresenter.cpp:241:    return NativeGOPPresenter::handoffCall(op,task,in,inSize,out,outSize);
./drivers/GopFramebuffer/NativeGOPPresenter.cpp:243:extern "C" IOMemoryDescriptor *native_gop_handoff_memory(void) {return NativeGOPPresenter::handoffMemory();}
./docs/TOUCH-PORT.md:121:所以下一步建议**另写一个很小的 muyu 专用探针**（PIO/FIFO、TCXO 19.2 MHz、无 SMMU），
./docs/TOUCH-PORT.md:157:### 7.2 因此下一步
./docs/TOUCH-PORT.md:188:SE 的 AHB 时钟（wrapper 的 m_ahb/s_ahb）在交接后是关的，写进去就是总线错误。下一步应当：
./docs/TOUCH-PORT.md:195:### 7.5 结论与下一步（2026-10-25 12:00）
./docs/TOUCH-PORT.md:291:### 8.3 因此的下一步
./docs/TOUCH-PORT.md:368:### 9.3 下一步（stage 11）
./docs/TOUCH-PORT.md:409:### 10.3 下一步：盲写引脚 mux
./docs/TOUCH-PORT.md:593:下一步用**引擎内部回环**（`SE_SPI_LOOPBACK=1`，不经引脚、不经控制器）判定：
./docs/TOUCH-PORT.md:960:### 22.3 下一步（很明确）：只对"当前没使能"的 PMIC GPIO 做驱动扫描
./docs/TOUCH-PORT.md:1116:### 25.2 下一步（设备已掉电，需要先充电/开机）
./docs/TOUCH-PORT.md:1153:### 26.2 还没分开的变量（下一步必须做）
./docs/TOUCH-PORT.md:1190:### 26.5 下一步（真正的移植工作，不是调试了）
./docs/TOUCH-PORT.md:1307:- 下一步只剩两件事：① `nvt_touch_process()` → 触点（stage 36）；② 触点 → `NativeHidInput`
./docs/TOUCH-PORT.md:1405:### 29.5 结论与下一步（触点 → HID）
./docs/HANDOFF-2026-11-07.md:3:接续 `HANDOFF-2026-11-06-EVENING.md`。本文件只写「今天这一段」：进度、结论、下一步。
./docs/HANDOFF-2026-11-07.md:34:## 4. 下一步（唯一任务，u83）
./docs/HANDOFF-2026-11-07.md:172:### 9.5 下一步（u85 正在测）
./docs/HANDOFF-2026-11-07.md:315:### 9.12 下一步（u88，具体化）
./docs/HANDOFF-2026-11-07.md:376:### 9.16 下一步（u89）
./docs/HANDOFF-2026-11-07.md:437:  最后一块，接下来只需把 part 改对；
./docs/HANDOFF-2026-11-07.md:473:### 9.23 下一步的两个方向（按性价比排序）
./docs/HANDOFF-2026-11-07.md:519:这把下一步钉死在「`.dylddata` 的页有没有被正确 slide」上，而不再需要猜是普通用户态指针。
./docs/HANDOFF-2026-11-07.md:603:### 9.31 下一步（u92 候选）
./docs/HANDOFF-2026-11-07.md:607:所以下一步看：
./docs/HANDOFF-2026-11-07.md:655:### 10.2 下一步（u93，两条一起上）
./docs/HANDOFF-2026-11-07.md:695:### 11.4 下一步（u93，按 §10.2）
./docs/HANDOFF-2026-11-07.md:869:  那就得让内核自己按 header 里的 `mapping_with_slide` 表把它们也映射进来（下一步更大）。
./docs/HANDOFF-2026-11-07.md:888:### 11.16 当前状态与下一步
./docs/HANDOFF-2026-11-07.md:892:- **下一步建议**（按性价比）：
./docs/HANDOFF-2026-11-07.md:921:⇒ 下一步优先级：
./docs/HANDOFF-2026-11-07.md:983:下一步：把 `muyu_exc_*` 的捕获点扩展到 `exception.c` 里所有 `EXC_*` 类型（记录 `type/code` 与
./docs/HANDOFF-2026-11-07.md:986:### 11.20 u99 计划（下一步，具体）
./docs/HANDOFF-2026-11-07.md:1003:接下来是「launchd 为什么退」这一层，已经不属于共享缓存问题了。
./docs/HANDOFF-2026-11-07.md:1068:### 11.24 下一步（u101 方向）
./docs/HANDOFF-2026-11-07.md:1095:是接下来所有工作的分叉点。
./docs/HANDOFF-2026-11-07.md:1115:⇒ 下一步（u102）：在 `os_reason_create()`/`proc_set_exit_reason()` 上给 pid 1 加记录
./docs/HANDOFF-2026-11-07.md:1148:   说明 `p_exit_reason` 是在别处创建的 → 下一步在 `os_reason_create()`/退出原因路径上给 pid 1 记来源；
./scripts/check-sheng-root-release.py:150:        require(memory_map.get('TrustCache') == bytes(16), 'Missing/stale TrustCache handoff')
./scripts/check-sheng-root-release.py:152:        require('TrustCache' not in memory_map, 'Unexpected TrustCache handoff')
./docs/GPU-HANDOFF.md:3:> 本文件是 **Tier-2 Metal 插件接管** 阶段的交接。Tier-1（GPU 内核开机进桌面）已闭环；当前唯一未完成的是
./docs/GPU-HANDOFF.md:5:> 阅读顺序：先看 §0 结论，再按 §6 的「下一步精确命令」直接续做。
./docs/GPU-HANDOFF.md:8:> 本文件的 **§0 结论、§6 下一步命令、§10 检查清单是 2026-11-11 快照，已过期**；
./docs/GPU-HANDOFF.md:120:## 6. 下一步精确命令（接手即跑）
./docs/GPU-HANDOFF.md:319:仍是 `o=0 / refused>0` = `gpuClient` 未置位，下一步查 Metal 插件进程是否被 launchd/AMFI 加载。
./docs/GPU-HANDOFF.md:431:→ `native_gop_handoff_call()` → `waitSwap()` 置位 `gpuClient`。需要确认的是
./docs/GPU-HANDOFF.md:446:**下一步选项**（都需再改镜像 + 上机，尚未执行）：① 加 `sheng-gpu-power` 启用现成
./docs/GPU-HANDOFF.md:493:   `AGXDeviceUserClient`**，`runTimed()` → `native_gop_handoff_call()` → `waitSwap()`
./docs/GPU-HANDOFF.md:1181:- `S0 ph7 … r11` → CM3 起来了、HFI 也握上手，接着 `gpuOn()`；下一步就轮到 GX rail 与 CP。
./docs/GPU-HANDOFF.md:1544:不再有早期那种"卡在用户态"的现象，屏幕还是文字控制台只是因为显示 handoff 没被接管（`MUYU GPU o=0`）。
./docs/GPU-HANDOFF.md:1678:- `MUYU T` 的 `d` 决定下一步方向：`d2` 说明 CP 内切换在用（那就要看 ring 里的切换包），
./docs/GPU-HANDOFF.md:1764:  **表切了但页表里那条映射的权限/层级不对**，下一步查 `NativeAdrenoPrepareSmmuMemory` 给客户端 arena 建的层级。
./docs/GPU-HANDOFF.md:2074:| `70108001`（NOP）且 **RPTR 仍 = 67** | `43/…` | 卡点不在 perfctr，而在它**前面**的 `CP_THREAD_CONTROL BR\|SYNC`（等 BR 线程），下一步清单线程控制 |
./docs/GPU-HANDOFF.md:2162:| `Z5` 第二个数 | 含义 | 下一步 |
./docs/GPU-HANDOFF.md:2164:| **`0`** | 第一次 reset 提交**从未完成** ⇒ 第二次的 `CP_WAIT_TIMESTAMP` 在等一个永不到来的 1 | 去掉 reset 段的 `CP_WAIT_TIMESTAMP`（换等长 NOP），或把等待目标改成 `seqno_-1` |
./docs/GPU-HANDOFF.md:2247:| `Z1 r` | 结论 | 下一步 |
./docs/GPU-HANDOFF.md:2306:### 28.4 结构性事实：reset 提交是唯一从未完成过的一类
./docs/GPU-HANDOFF.md:2345:| 读数 | 结论 | 下一步 |
./docs/GPU-HANDOFF.md:2437:| 读数 | 结论 | 下一步 |
./docs/GPU-HANDOFF.md:2624:| `Z5 fence_[1]` | 4 | **4** | ❌ 第 5 个提交仍未完成 |
./docs/GPU-HANDOFF.md:2798:### 33.5 下一步（不再改 ring）
./docs/GPU-HANDOFF.md:2851:3. uke 给的 next_action（`af004d4`）：先 `sheng-gpu-metal=0` 单变量隔离，再回已知良好驱动 baseline `c950906` + 当前 display/Metal；`docs/status/gpu-parity-handoff.md` 不在本仓，隔离结果不可查。
./docs/GPU-HANDOFF.md:2919:### 35.5 更新后的排除清单与下一步
./docs/GPU-HANDOFF.md:2957:- `d00:0/131` = `d<everSeen><alive>:<pid>/<procCount>`，daemon 从未出现。既然二进制/plist/trust/挂载点都齐，剩下只能是 launchd 加载时序（plist 在 launchd 扫目录之后才挂上）。**但这条线索在照片里查不下去**：`gicRow()` 的调用条件是 `if (!(gxOn() && RPTR != WPTR)) gicRow();`（`GpuPowerProbe.cpp:1576`），ring 一直不 drain ⇒ `L e<exec 授权>/<plist 读取> …` 行**永远不会被写**，row 2/3 又被后续阶段覆盖。§35 下一步第 1 条（查 `L` 行）作废。
./docs/GPU-HANDOFF.md:2981:- `Q2` 的 `C n c<u> u<v> v<w> d<x>`：`u=0` 而 `c/v` 是合法 PM4 头 ⇒ **缓存一致性问题坐实**，下一步在 `submitWords()` 写 WPTR 之前对 ring/IB 做一次 dcache clean-to-PoC；`u/v/d` 都是合法 PM4 头 ⇒ DRAM 有数据，转向 CP 取指使能/`CP_RB_CNTL`/doorbell。
./docs/GPU-HANDOFF.md:3213:⚠️ `MUYU GPU calls=7 refused=7 …` **不要误读成「Metal device 调用全被拒」**：它是 GOP/legacy display 的帧 offer 桥接计数（`LegacyDisplayProbe.cpp:69-98` 的 `muyu_handoff_snapshot`，`BravearkLastLog.c:649` 打印），`refused` 指 `native_gop_gpu_offer` 没被 presenter 接受，与 `vkCreateDevice` / `-3` 无关。
./docs/GPU-HANDOFF.md:3215:### 40.5 下一步方向（待验证，勿再改常量）
./docs/GPU-HANDOFF.md:3328:| `172f53f6` / `62be7bc542` | ring switch 未完成时不再 blame 任何 job，restart 重放全部 job，client 不丢 device | 17 线 `T d0`（mode 0，单 ring）暂不受益，但 `Z1 R2` 值得复核 |
./docs/GPU-HANDOFF.md:3341:推荐的下一步顺序：
./docs/GPU-HANDOFF.md:3397:   - 同时 `g≠0` 或 `Q8 n>0` ⇒ **§42.3 第一条（一次性 latch 的全局 GFSR / 地址空间被 poison）命中**，下一步单点移植 `notOurFault()` + `endFault()`（不改 ring/submit 主逻辑）。
./docs/GPU-HANDOFF.md:3412:⇒ 17 线 addon 用的是**未打该补丁的 Turnip**。这与 §40「`RT n1 s0 e0 b1` 重启成功、`-3` 原样」同名。补补丁需要重建 addon（会改变镜像内容），**本轮按「只加诊断」纪律未做**，列为 43.3 第 4 条命中后的下一步。
./docs/GPU-HANDOFF.md:3458:- `Q8 g≠0` 或 `n>0` ⇒ §42.3 全局 SMMU fault 命中，下一步单点移植 `notOurFault()`/`endFault()`。
./docs/GPU-HANDOFF.md:3529:### 45.5 下一步（一次只改一个变量）
./docs/GPU-HANDOFF.md:3683:| 观察 | 结论 | 下一步 |
./docs/GPU-HANDOFF.md:3743:### 48.5 下一步（先补一张有效屏照，零构建、零刷机）
./docs/GPU-HANDOFF.md:3802:- `muyu_handoff_snapshot()`（`LegacyDisplayProbe.cpp:87–98`）：`calls`=`native_legacy_gpu_offer_calls`、`tc`=`native_legacy_transfer_calls`、`ts`=`native_legacy_transfer_status`；后者在 `:122` **初值 `-1`**。
./docs/GPU-HANDOFF.md:3815:### 49.8 下一步（本轮零刷机、零构建，先补一个观测）
./docs/GPU-HANDOFF.md:3871:| # | 关卡 | 状态 | 已知候选 / 下一步 |
./scripts/audit-27-config.py:99:    Deliberately excludes patches/xnu/wip/ (an archive of unfinished tree state, never
./scripts/check-host-metal-sessions.py:12:p=argparse.ArgumentParser(description=__doc__);p.add_argument('--function-constants',action='store_true');p.add_argument('--queue-priority',action='store_true');p.add_argument('--disconnect-control',action='store_true');p.add_argument('--enqueue',action='store_true');p.add_argument('--rgba',action='store_true');p.add_argument('--private-texture',action='store_true');p.add_argument('--depth-stencil',action='store_true');p.add_argument('--combined-depth-stencil',action='store_true');p.add_argument('--unfinished-encoder-control',action='store_true');p.add_argument('--ended-encoder-control',action='store_true');a=p.parse_args()
./scripts/check-host-metal-sessions.py:14:if sum((a.function_constants,a.disconnect_control,a.unfinished_encoder_control,a.ended_encoder_control,a.queue_priority,a.enqueue,a.rgba,a.private_texture,a.depth_stencil))>1:p.error('Select one independent qualification')
./scripts/check-host-metal-sessions.py:15:ROOT=Path(__file__).resolve().parents[1];OUT=ROOT/('build/host-metal-function-constants' if a.function_constants else 'build/host-metal-ended-encoder' if a.ended_encoder_control else 'build/host-metal-unfinished-encoder' if a.unfinished_encoder_control else 'build/host-metal-depth-stencil-combined' if a.combined_depth_stencil else 'build/host-metal-depth-stencil' if a.depth_stencil else 'build/host-metal-private-texture' if a.private_texture else 'build/host-metal-rgba-sessions' if a.rgba else 'build/host-metal-enqueue' if a.enqueue else 'build/host-metal-queue-priority' if a.queue_priority else 'build/host-metal-disconnect' if a.disconnect_control else 'build/host-metal-sessions');OUT.mkdir(exist_ok=True)
./scripts/check-host-metal-sessions.py:53:                if a.disconnect_control or a.unfinished_encoder_control or a.ended_encoder_control:
./scripts/check-host-metal-sessions.py:55:                    if a.unfinished_encoder_control or a.ended_encoder_control:
./scripts/check-host-metal-sessions.py:60:                        if a.unfinished_encoder_control:
./scripts/check-host-metal-sessions.py:72:                        not d['closed_sessions'] and len(d['operations'])==(17 if a.ended_encoder_control else 9 if a.unfinished_encoder_control else 2) and not d['completed_commands'] and not d['texture_readbacks'],
./scripts/check-host-metal-sessions.py:74:                    if a.unfinished_encoder_control:
./scripts/check-host-metal-sessions.py:82:                    (OUT/('ended-encoder-checkpoint.json' if a.ended_encoder_control else 'unfinished-encoder-checkpoint.json' if a.unfinished_encoder_control else 'disconnect-checkpoint.json')).write_text(json.dumps(dict(process_sha256=sha(exe),report_sha256=sha(OUT/'host-report.json'),
./scripts/check-host-metal-sessions.py:83:                        incomplete_ledger_preserved=True,actual_failure_exit=2,aborted_encoder_without_submission=a.unfinished_encoder_control,ended_encoder_calls_refused=a.ended_encoder_control,original_desktop=False,adreno_execution=False),indent=2)+'\n')
./scripts/check-host-metal-sessions.py:84:                    print('PASS: five actual ended render/blit encoder calls refuse safely, with no implicit GPU submission' if a.ended_encoder_control else 'PASS: actual abandoned active encoder ends without submission; complete partial ledger retained and failure returned' if a.unfinished_encoder_control else 'PASS: real client disconnect retains its exact incomplete ledger and returns failure, without completed GPU commands')
./scripts/inspect-apfs-image.py:13:That is exactly the mistake §30 of the workspace handoff made (2026-11-03: "the role
./scripts/build-sheng-payload.py:233:    # The handoff's rootauth3 candidate predates these source-level probes.
./scripts/check-apfs-image.py:9:    xid 2) says role 0. The handoff's §30 ("the role was never written") is wrong because it
./scripts/check-offline-metal-api.py:43:require(sha(OUT/'offline-trust.bundle')==build['trust_bundle_sha256'],'Exact explicit own trust handoff')
./scripts/check-boot-pulse.py:2:"""Execute the production pulse loop, pixel writer and handoff on ARM64 host.
./scripts/check-boot-pulse.py:5:in the actual handoff is legal at EL0; no privileged register access executes.
./scripts/check-boot-pulse.py:17:handoff=source[source.index('int boot_progress_active('):source.index('\nvoid boot_progress_cancel_scanout(')]
./scripts/check-boot-pulse.py:90: puts("PASS: actual independent pulse loop survives recorder/render stalls; bounded real glyph stores, padded rows, contention refusal and permanent handoff closure");
./scripts/check-boot-pulse.py:93:c=out/'test.c';exe=out/'test';c.write_text(prefix+handoff+worker+main)
./scripts/check-boot-pulse.py:99:(out/'report.json').write_text(json.dumps({'passed':True,'handoff_sha256':hashlib.sha256(handoff.encode()).hexdigest(),
./scripts/make-braveark-adt.py:103:    parser.add_argument('--trust-cache', action='store_true', help='Zeroed TrustCache sidecar handoff placeholder')
./scripts/check-offline-gpu-transport.py:20:        'Exact explicitly signed own process and trust handoff')
./scripts/check-console-bind-observer.py:133:  assert(display.frame==scanout); // A completed explicit handoff blocks rebinding.
./scripts/check-console-bind-observer.py:134:  puts("PASS: actual bind redirects writes to a new valid base; depth 30 disables drawing; neither needs handoff");
./drivers/BravearkPreflight/BravearkPreflight.c:82:  Print (L"UKE-PREFLIGHT: complete; boot core only; no XNU handoff\r\n");
./drivers/ShengUfs/NativeUfs.cpp:1416:// The full verified-root envelope of `windowName` ("OS" -> the "OS.vroot" data object). The boot handoff
./drivers/ShengUfs/NativeUfs.cpp:1446:  // 0x47a0000 for the 9168 MiB OS window); the signed 544-byte header comes from the boot handoff. The
./drivers/ShengUfs/NativeUfs.cpp:1479:      panic ("NativeUfs: %s no signed header; handoff policies %llu bytes %llx", label,
./drivers/ShengUfs/NativeUfs.cpp:2117:  // block objects (never published). Absent on version 1, where the envelopes come from the boot handoff.
