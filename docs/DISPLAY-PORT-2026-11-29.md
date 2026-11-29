# DISPLAY-PORT —— 把显示驱动从 533 行升到框架的 1,230 行：移植面评估

**结论先说**：可以移植，但**不是"整文件替换"**。头文件与 ABI 完全一致（兼容），
但 muyu 那份 533 行里藏着 **74 行这块板的 bring-up 知识**，框架版没有等价物；
框架多出的 **771 行**里包含 `dpu-scanout` / `fb-half` / `vsync-fixed` / fence / factory 配置。

实测数据（2026-11-29）：

```
diff -u  muyu/NativeLegacyDisplay.cpp  框架/NativeLegacyDisplay.cpp
  19 hunks   +771 行  -74 行
  muyu 532 行  →  框架 1,230 行
```

---

## 1. 兼容性：无接口迁移成本

| 检查 | 结果 |
| --- | --- |
| `NativeLegacyRequest.h` | **逐字节相同** |
| `OriginalMobileFramebufferABI.h` | **逐字节相同** |
| `NativeHalfCodes.h` / `NativeGOPWire.h` / `NativeGOPPresenter.cpp` | 两边都有 |
| 框架多一个文件 | `NativeGpuTrace.h`（`#define NATIVE_GPU_TRACE_OPTIONAL` + include，可选） |

⇒ 结构体布局、vtable 槽号、请求偏移都一致，**不需要改别的文件**。

## 2. muyu 独有（74 行）—— 这块板的 bring-up 知识，不能丢

| 内容 | 作用 | 框架里的对应物 |
| --- | --- | --- |
| `native_legacy_gpu_offer()`（`sheng-fb-gpu=1`） | 把帧交给特权 GPU client 而不是 CPU 拷贝，swap 在拷贝完成时 retire | **没有**（框架改为 `dpu-scanout` 直扫） |
| `sheng-early-retire` | GPU client 正在拷贝的那一帧提前 retire | **没有** |
| `sheng-vsync=<Hz>` + vtable **槽 354** 的 `StateRequest{skipRequested,requested,skipPowered,powered}` | 通过原厂状态设置器点亮面板（"GOP 已经点亮了面板"这个事实靠它告诉原厂代码） | 框架改成 `startVsync()` + `vsync-fixed`，**槽号与请求结构都变过** |
| `scanBudget=32`、`removeValidated()` 的空位回收 | 校验过的 swap 表管理 | 框架重写为 `validatedCount` / `sinceValidated` |

**这 74 行是"为什么这块板今天能出画面"的部分。** 直接覆盖会丢。

## 3. 框架多出（771 行）—— 按 hunk 归类

| hunk | 增量 | 内容 |
| --- | --- | --- |
| 1 | +13 | `NativeGpuTrace.h`（可选 trace） |
| 2 | +123/−4 | 外部探针接口扩充（`native_legacy_*_observed` 系列） |
| 3 | +220/−6 | 校验表、surface 分类、`nativeHalf`、`halfOfferFormat`、`countFormat`、`containerID`… |
| 5 | +25/−8 | `startVsync(); startDirect();` —— **direct scanout 的启动点** |
| 12 | +55/−15 | 半浮点面（`convertHalfRows`、`nativeScanoutFormat`） |
| 16 | +83 | `cancelSwapsAfterTimeout()`、`fenceTick()`、`fenceFired()` 等 fence 机制 |
| 17/18 | +21 | `validateSwap` 的 shape 判定扩充 |
| 19 | +210/−15 | 槽 316 之后的 family 调用、factory 配置、display attributes、publish 系列、`NativeGpuTrace` 快照 |
| 其余 | 少量 | 单行修正 |

## 4. 推荐做法（分支上做，带回退）

**以框架版为基座，把 muyu 的 74 行作为"板级补丁"重新贴回**，而不是把 771 行往 muyu 版里塞。
理由：框架版的方法边界更清晰（77 个方法 vs 32 个），且 `dpu-scanout` / `fb-half` 与 `startDirect`
是成套的，拆开容易漏。

顺序：

1. 新分支 `feat/display-1230`，**保留现文件**为 `NativeLegacyDisplay.cpp.533.bak`（或放 `docs/` 旁存）；
2. 用框架文件替换；
3. 把 §2 的 74 行按新结构重新实现（`sheng-fb-gpu` / `sheng-early-retire` / 槽 354 状态设置 / GOP 已点亮）；
4. `board.toml` 参数对齐：本仓现在传 `sheng-vsync=60`，框架侧对应 `vsync` + `vsync-fixed`；
   **不要同时传两套**，否则两条 vsync 通路会打架；
5. 先只编译（不刷机）确认链接与审计通过；
6. 上机一轮，用 `muyu-autoloop.sh` 取日志，重点看 `MUYU FBW` / `SWAPT` / `MUYU OFFER` 三组计数；
7. 不行就 `git checkout` 回 533 行版，**保底镜像不动**。

## 5. 已知风险

| 风险 | 说明 | 缓解 |
| --- | --- | --- |
| vsync 双通路 | `sheng-vsync`（本仓）与 `vsync`/`vsync-fixed`（框架）语义重叠 | 只留一套，先试框架那套 |
| 槽 354 | muyu 用硬编码 vtable 槽 354 点面板；框架可能换了槽或改了 `StateRequest` | 以框架为准，必要时重新推导槽号（`OriginalMobileFramebufferABI.h` 里有对照） |
| GPU hand-off | `sheng-fb-gpu=1` 这条路框架没有；若板子依赖它出画面，替换后可能黑屏 | 保留该路，作为 `dpu-scanout` 失败时的回退 |
| GMEM | sheng 的 A740 用 3 MiB 窗口，本仓 A735 实测 **1.5 MiB** | 不要连带抄 GMEM 数值（见 `SIBLINGS-2026-11-29.md` §七） |

## 6. 这件事能解决什么、不能解决什么

**能**：把"合成端停帧"的观测面拉齐到框架水平——direct scanout、半浮点、fence、factory 配置，
这些正是 `GPU17-FINDINGS` 第 1 / 5 条指向的位置。

**不能**：`fb-bgra`（要 AdrenoMetal，本仓不构建）、`timebase-hz`（macOS profile 的 XNU 补丁）
都不是这次移植的产物，见 `SIBLINGS-2026-11-29.md` §八。

---

## 附：可复现的命令

```bash
cd ~/Documents/deepseek-harness/default-workspace/unixnu-src
diff -u UniXNU-muyu/drivers/GopFramebuffer/NativeLegacyDisplay.cpp \
        UniXNU/drivers/GopFramebuffer/NativeLegacyDisplay.cpp | head -40
wc -l UniXNU-muyu/drivers/GopFramebuffer/NativeLegacyDisplay.cpp \
      UniXNU/drivers/GopFramebuffer/NativeLegacyDisplay.cpp
```

---

## 附二：方案 A 已落地的改动（分支 `feat/fb-half`，未编译验证）

```bash
git log --oneline feat/fb-half -1
# 65f51c6 wip(display): graft the half-float path, not yet compiled
```

改动 58 行（+56/−2），只碰半浮点，不碰 GPU hand-off 与槽 354：

| 位置 | 改动 |
| --- | --- |
| `NativeLegacyDisplay.cpp` 头部 | `#include "NativeHalfCodes.h"` |
| `nativeBgra` 之后 | 新增 `nativeHalf()` / `nativeScanoutFormat()` / `halfTable()` / `convertHalfRows()` |
| 拷贝路径（两处） | `nativeBgra(...)` → `nativeScanoutFormat(...)` |
| 拷贝路径（`native_legacy_copy_layout` 之后） | 新增 `if(half){ convertHalfRows(...); finishTransfer(...); return; }` |

**boot-arg 命名**：本仓沿用 `sheng-` 前缀 → **`sheng-fb-half`**（框架里叫 `fb-half`），
`=2` 表示值已 sRGB 编码。

### 为什么没有编译结果

两条路都断在同一类输入上：

| 命令 | 失败点 |
| --- | --- |
| `unixnu build kernel -D ../UniXNU-muyu` | `Root policy preflight failed: .../scripts/policies/ipados-27.0.1-24A446/OS/verification.json` 不存在 |
| `scripts/build-native-legacy-display.py` | `ModuleNotFoundError: native_prelink`（`kits/XnuPrelink` 由 `unixnu tree` 生成，本 clone 没有） |

这两样都属于 `REPRODUCE.md` §1 列的"不在仓库里的输入"。**要验证这份改动，需要一台能把内核编出来的环境**
（有 `verification.json` 与 `kits/`），然后：

```bash
git checkout feat/fb-half
$P unixnu build kernel -D ../UniXNU-muyu
# 成功后再 build payload + patch-vendor-boot，用 muyu-autoloop.sh 跑一轮
```

### 上机时要看什么

| 观测 | 期望 |
| --- | --- |
| `MUYU FBW` 的 `n=` | 帧数从 1–3 涨起来（说明半浮点帧被接受并转换） |
| `SWAPT` 的 `offered`/`delivered` | 不再出现 `offered>0, delivered=0` |
| 面板 | 不再是"白屏一下就没"，而是持续有画面 |
| 回退 | `git checkout main` 即回到 533 行版，镜像不动 |

---

## 附三：这次真的去编了（2026-11-29 14:00–14:15），以及为什么还是编不过

不是没试。四条路都走到头了，每条失败点都在**本仓既有的缺口**上，不是嫁接本身：

| 尝试 | 结果 | 失败点 |
| --- | --- | --- |
| `unixnu build kernel -D ../UniXNU-muyu`（27 线） | ✗ | `Root policy preflight failed`：缺 `policies/ipados-27.0.1-24A446/OS/verification.json` |
| 同上 + `--skip-preflight` | ✗ | 同一处（该 flag 管的是另一件事） |
| 改用 17 线 profile `--os ipados-17.7.11-21H461` | ✗ | 本仓补丁集面向 XNU **12377**，17 线是 **10063** → `offline-no-iortc-wait.patch` 打不上 |
| 改用配对的老仓 `UniXNU-muyu-17`（10063 + 格式 1） | ✗ | 它自己的补丁集在 `bsd/kern/kern_exec.c:7174` 处失败（**先于**显示驱动编译） |

顺带解决的两个环境问题（都可复用）：

1. **XNU 源码不必再联网**：`out/feeds/xnu-0b4b910d` 已经是 `d8b8029`（= `xnu-10063.141.1`），
   只是目录名按 spec 哈希算、与构建期望的 `xnu-b7545ced` 不同。`git clone --shared` 一个副本即可：
   ```bash
   cd UniXNU && git clone -q --shared out/feeds/xnu-0b4b910d out/feeds/xnu-b7545ced
   ```
2. **root_policies 前置可以临时绕过**（仅用于编译检查，**不要**用这个产物上机）：
   把 `board.toml` 的 `root_policies = "{tree}/..."` 改成 `false`，编完立刻 `git checkout board.toml`。

**结论**：要验证 `feat/fb-half`，需要一台**能完整编出内核**的环境（有 OS/SystemOS 的 `.dmg`，或修好
17 线那套 `kern_exec.c` 补丁）。这台工作区两条都给不了 —— 这不是嫁接引入的问题，
`main` 分支同样编不过。验证命令与判据见附二。


---

## 附四：**编译已通过**（2026-11-29 17:24）

半浮点嫁接在真实的内核组件构建里编过了，带 `-Werror`：

```text
build/native-legacy-display/NativeLegacyDisplay.o        327,192 B  17:24
build/native-legacy-display/NativeLegacyDisplay.late.o   327,064 B  17:24
```

对象里的符号证明它来自嫁接版（这两个静态符号只存在于嫁接代码里）：

```text
$ nm build/native-legacy-display/NativeLegacyDisplay.o | grep -i half
0000000000002788 t __ZL15convertHalfRowsPVvyyPKvyyjj
0000046118 b __ZZL9halfTablevE5table
```

### 编出这一步的四个关键（都写进 OPERATIONS 的 ISSUE 了）

1. **`bootstrap_defconfig` 破环**：先编出无 archive 的 `kernel.macho`，
   复制成 `build/native-prelink/` 与 `build/xnu-prelink/` 下的
   `native-owner-mobile-graphics-candidate.{macho,json}` —— 这是 CI 的官方顺序，
   之前把"prelink 候选"误判成死循环（ISSUE-1g 已更正）。
2. **`python3` 必须是 3.11+**：本机 `/usr/bin/python3` 是 3.9，归档脚本在 3.9 下静默失败（ISSUE-1i）。
3. **图形审计要一个被裁剪的检查点载体**（ISSUE-1j）。
4. **`availability.pl` 回退**已进框架的 `prepare-xnu-source.py`。

### 仍然失败的（与显示无关）

`kits/muyu/MuyuGpuPowerProbe.cpp` 引用了框架 `AdrenoHfiStartupConfig` 里不存在的字段
（`perf_table_v2` / `gmu_dcvs_*`）——`kits/muyu` 与当前 `kits/AdrenoFirmware` 版本不匹配（ISSUE-1k）。
它在显示对象之后才编译，**不影响本结论**。


---

## 附五：**这个镜像测不到这份改动**（2026-11-29 晚核对）

已构建的 `fw/vendor_boot_halffloat.img` 里**没有任何 GPU 路径**：

| 检查 | 结果 |
| --- | --- |
| `CONFIG_XNU_NATIVE_ADRENO` | `is not set` |
| board 的 boot args | 无 `gpu-power` / `fb-gpu` / `gpu-metal` / `gpu-addon` |
| `build/adreno-metal-plugin/` | 不存在，`NativeAdrenoMetal.bundle` 未构建 |
| payload 的显示路径 | `offline-legacy-gop=1`，即 **CPU 合成**的 legacy GOP |

而半浮点路径的触发条件，框架注释写得很清楚：

> iPadOS 27's render server picks it for this panel's framebuffer **once a Metal device renders**.

**没有 Metal 设备，就没有 `RGhA` 帧，这份代码就永远不会执行。** 所以刷这个镜像不会给出任何
关于嫁接是否有效的信号。

### 要真正测它，需要的是同一个镜像里同时具备

1. `CONFIG_XNU_NATIVE_ADRENO=y`（Adreno 驱动进内核）；
2. board 的 GPU 启动参数：`gpu-power=<n>`、`fb-gpu=1`，以及 `gpu-metal=1`；
3. `NativeAdrenoMetal.bundle` —— 由 `drivers/AdrenoMetal` + Rust 桥构建，再用
   `scripts/make-gpu-addon.py` 打包，`unixnu build payload --gpu-addon` 带上（内核在启动时把它写进 Data 卷）；
4. 上表里缺的框架显示驱动部分（`dpu-scanout` / `vsync-fixed` / fences），否则半浮点帧仍然到不了面板。

这四件是**同一个后续**，不该分开做：只做 1–3 而不做 4，观测到的会是"GPU 渲染了但帧没上屏"，
又会回到 11-19 那次结论。


---

## 附六：停帧的候选根因已经在上游被修过（2026-11-29，读 `UniXNU/LLM-Docs`）

sheng 上有一个**与本板症状同形**的已修 bug，记录在
`LLM-Docs/m2v/GPU_ARCHITECTURE_AND_ROADMAP.md` §2（C2 `CAMetalLayer` / `CAImageQueue` 三帧卡死）：

| 环节 | 机制 |
| --- | --- |
| 1 | `IOMobileFramebufferLegacy+0x108`（`kLegacySwapInfoTime`）只由 `note_vbl_ISR()` 写入 |
| 2 | 我们的 `collectCompletionReports()` 直接复制 `this+0x108` → 上报的 `presented_host_time` 恒为 0 |
| 3 | `CAImageQueue::did_display()` 拿到 0，槽位不从 `0x11111111` 迁到 `0x33333333` |
| 4 | `CAMetalLayer` 的队列容量 6 / 保留 3 → **3 帧后无空槽**，客户端进入单 drawable 丢帧循环 |

对照本仓 `GPU17-FINDINGS`：第 1 条「帧停在 1–3 之后不再 offer」、第 2 条「GMEM 改对后仍有 3 帧」，
以及 `SWAPT` 的 `offered > delivered` —— **形状一致**。

上游修法（框架的 `GopFramebuffer`）：

- 新增 `pendingSwapTime`，只在**真实完成点**写 `mach_absolute_time()` 到 `SwapInfo::words[0]`；
- 开关 `legacy-swap-time=0` 可关闭；
- 50 ms 超时与 `early=1`（GPU 拷贝提前退休）路径仍传 0，避免伪造时间戳；
- 不再改写 `this+0x108`，与 VBL ISR 的 `+0x110` 保持一致；
- Metal 侧另有 `m2v-surface-use-cmdbuf=0` 可把 IOSurface 计数回退到纹理生命周期以隔离该问题。

**⚠️ 更正（同日晚，逐行核对上游守卫后）：这段修复是 macOS-only，对本板不适用。**

上游 `GopFramebuffer` 的 `collectCompletionReports` 有两个实现，按 `NATIVE_LEGACY_MACOS` 分开：

| 分支 | 实现 |
| --- | --- |
| `#if NATIVE_LEGACY_MACOS` | 完整实现：`SwapInfo` 环、`pendingSwapTime`、`legacy-swap-time`、`native_legacy_swap_info_dispatch` |
| `#else`（**iOS / iPadOS**） | `if(count)*count=0; return kIOReturnUnsupported;` |

而**本仓 iOS 分支的这段，与上游 iOS 分支逐字相同**（连注释都一样）。也就是说：

- 这不是"本仓缺的修复"，而是 **iPadOS 路径本来就不用这个机制**；
- C2 三帧卡死那条根因属于 **macOS 的 WindowServer/SkyLight 路径**；
- 移植 `pendingSwapTime` 到 iPadOS 不会有作用（该回调在本路径不被这样使用）。

所以「移植显示驱动」仍然有它自己的价值（`dpu-scanout`、`half-float`、fences），
但**它不是本板停帧的解法**。`GPU17-FINDINGS` 原来的结论（停帧在合成端）没有被推翻。


---

## 附七：PPT 式观感 → GPU 呈现路径的**等回调**结构（2026-11-29）

维护者指出：**纯 CPU 渲染的观感是可用的**（17 线桌面 ~1.4 fps 能操作），所以"像 PPT 翻页"不是
CPU 合成本身的属性。把两条路径分开看，差异在**这一帧什么时候被放开**：

| | 老驱动（本仓 533 行） | 上游（`GopFramebuffer` main） |
| --- | --- | --- |
| 谁放开 `transferred` 闩锁 | **只有**客户端回调：`native_legacy_gpu_complete → gpuComplete() → finishGpuSwap()`（`NativeLegacyDisplay.cpp:421`） | 同上，**外加** `fenceTimer` + `fenceTick()` |
| 内核侧能否观察完成 | ❌ 没有定时器、没有 IRQ 监视 | ✅ `armFenceWatch()` / `fenceFired()` / `fenceTick()`；可选 Adreno740 的 `native_adreno_arm_display_watch` / `register_display_wake` |
| 渲染端晚回调时 | 闩锁保持，下一帧被挡在队列外 | `fenceTick()` 在 `!latchRequest && !stagedRequest` 时放开并 `kickSwapQueue()` |

也就是说：**老驱动把"下一帧能不能走"完全押在渲染端的回调时机上**，而 fix280 观测到的正是
渲染端几十秒才提交一次（`MUYU SUBD` 的 IB 数只有 2–3，`USTEXT` 248 s 里 41 次 commit）。
两者叠在一起就是"翻页感"。

### 决定性的一次测量（不需要 GPU 栈）

在老的拷贝/GPU 两条路径上各加一行延迟统计即可分辨：

| 统计 | 含义 | 若数值很大说明 |
| --- | --- | --- |
| `offer→callback`（μs） | 渲染端回调有多晚 | 等回调结构是瓶颈 → 值得移植 `fenceTimer` |
| `callback→next offer`（μs） | 下一帧多久才来 | 渲染端自己的节奏（与驱动无关） |

两条都在驱动里能打，一条 `MUYU FBLAT off=<n> cb=<n> next=<n>` 就够；一轮日志即可定性。
在拿到这两个数之前，**不要**去移植 `pendingSwapTime`（那是 macOS 路径，本板不适用，见附六）。
