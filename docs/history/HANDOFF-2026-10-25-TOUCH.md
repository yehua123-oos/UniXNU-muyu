# 交接文档 · 2026-10-25 下午续场（13:29 → 16:26）· 触摸：QUP 链路全部打通，卡在控制器不应答

> 📌 **历史存档**：这是当时的交接原文，不是现状。现状见 `STATE.md`；与其他文档冲突时以 `docs/CONSISTENCY-2026-11-29.md` 的裁定为准。


> 自包含。上一场（09:00–13:30）见 `HANDOFF-2026-10-25-PM.md`，
> 触摸常量推导与全部实测表见 `UniXNU-muyu/docs/TOUCH-PORT.md`（本场新增 **§8–§15**）。
>
> **一句话**：上一场"XNU 写 QUP 就复位整板"的结论**被推翻了**——只要先给 SE 投票并打开 RCG
> root，XNU 里写 QUP、走 DMA、发 CS 全部正常；连**引擎内部回环**都能把字节原样收回来。
> **主机侧已经没有任何未验证的环节**，剩下的唯一问题是：**触摸控制器在 12 种 SPI 配置下都不应答**。

---

## 1. 这一场的结论（按重要性）

### 1.1 XNU 里 QUP 是能写的（推翻 §7.5）

以前所有"写 QUP 必复位"的观测，都是**在分支时钟没开的情况下写的**：写一个时钟被门控的
QUP 寄存器会让 NoC 挂死 → 整板复位。把时钟打开之后：

| 操作 | 结果 |
| --- | --- |
| 写 GCC 投票 `0x52008 \|= BIT(26)` | ✅ `487c0200 → 4c7c0200`，不复位 |
| 写 GCC RCG `0x183c8`（`CMD_ROOT_EN`）| ✅ `80000000 → 00000002`，`ROOT_OFF(BIT31)` 清零 |
| 写 SE4 `0x28` / `0x618` / 整个 `geni_spi_init` | ✅ 全部 `rc=0`，不复位 |

**证据**：`logs/Screenshot_20261025-141837_图库.png`（stage 9 dump）。

### 1.2 RCG 位定义（来自 vendor 源码 `clk-rcg2.c`）

| 位 | 含义 |
| --- | --- |
| CMD `BIT(0)` | `CMD_UPDATE`（**自清零**，写完等它变 0 = 配置已生效）|
| CMD **`BIT(1)`** | `CMD_ROOT_EN`（root 使能）**← 我第一次写成了 BIT(0)，白丢一轮** |
| CMD `BIT(31)` | `CMD_ROOT_OFF`（状态）|
| CFG `[4:0]` / `[10:8]` / `[13:12]` | hid 分频 / 源（0 = TCXO）/ mode |
| CFG `BIT(20)` | `CFG_HW_CLK_CTRL`（保持 1）|

`gcc_qupv3_wrap0_s4_clk_src` 带 `HW_CLK_CTRL_MODE` + `enable_safe_config`，没有 `FORCE_ENABLE_RCG`；
vendor 的 `clk_rcg2_enable()` 最后会 `clear_force_enable`，但那是给"有硬件时钟控制器"的平台用的 ——
**我们必须把 `CMD_ROOT_EN` 留着不放**。

### 1.3 TLMM：之前所有"一碰就复位"都是我们算错了地址

```c
/* drivers/pinctrl/qcom/pinctrl-cliffs.c */
#define REG_BASE 0x100000
#define REG_SIZE 0x1000
	.ctl_reg = REG_BASE + REG_SIZE * id,     /* = 0xf000000 + 0x100000 + 0x1000*gpio */
```

| 引脚 | 之前踩的地址 | 真正地址 |
| --- | --- | --- |
| gpio16 (MISO) | `0xf010000` ❌ | **`0xf110000`** |
| gpio17 (MOSI) / 18 (CLK) / 19 (CS) | `0xf011000` … ❌ | `0xf111000` / `0xf112000` / `0xf113000` |
| gpio54 (IRQ) | `0xf036000` ❌ | **`0xf136000`** |

- `TouchBoardMuyu.h` 的 `TM_TLMM_BASE` 已改为 **`0x0f100000`**；改对之后读写引脚**完全正常、不复位**；
- **四根 SPI 引脚本来就是 SPI 功能**（`ctl = 0x184`：mux=1 `qup0_se4_lN`、drive 6）—— XBL/ABL 早就配好了；
- gpio54 = `0x00000000`（GPIO 输入），gpio26（LCD-ID） = `0x00000000`；
- **证据**：`Screenshot_20261025-152440`（gpio0 读成功）、`Screenshot_20261025-154454`（引脚 `0x184`）。

### 1.4 这个 SE 的 FIFO 接口是关的，必须走 DMA；DMA 链路已验证可用

```
SE4 if_disable=00000001 hwparam0=20102e04     ← GENI_IF_DISABLE_RO.BIT(0)=1
```

- FIFO/PIO 传输：超时（`-110`）；SE 自带 DMA：**能跑**；
- apps-SMMU pass-through（base `0x15000000`、SID `0xa3`，与 DT `qupv3_0_geni_se@ac0000` 的 `iommus` 一致）
  `smmu configure ok`（复用 sheng 的 `package/SmmuBypass.h`，只改常量）。

### 1.5 引擎内部回环通过 —— 主机侧彻底没问题

`muyu-touch=19`：打开 `SE_SPI_LOOPBACK`，发 8 字节已知图案（不经引脚、不经控制器）：

```
MUYU TOUCH loop setup rc=0
MUYU TOUCH loop rc=0 txin=8 rxin=8
MUYU TOUCH loop rx=a5 5a 01 23 45 67 89 fe     ← 原样收回
```

**证据**：`Screenshot_20261025-161138_图库.png`。

### 1.6 控制器不应答（主机侧能改的都改过了）

| 实验 | 结果 |
| --- | --- |
| `nvt_identify`（DMA、19.2 MHz、CS）| `rc=-19`、`id=00 00 00 00 00 00` |
| SPI mode 0–3 × 100 kHz/1 MHz/19.2 MHz，全部包 CS（stage 20）| **12 组全 0** |
| 五个焊盘切 GPIO 输入 + 上拉/下拉各读一次（stage 21）| **全部 `up=0 down=0`**（io 回读在这些脚上不可用，或 ctl 写被过滤）|

**证据**：`Screenshot_20261025-161903`（矩阵）、`Screenshot_20261025-162353`（焊盘）。

---

## 2. 下一场从这里开始（按顺序，全部低成本）

### 2.1 第一枪：gpio0 vs gpio16 对比（1 次启动，能定性质）

拿 **gpio0**（**不在** DT 的 `tlmm-vm-gpio-list` 里）做和 gpio16 完全相同的操作：

| 操作 | gpio0（名单外）| gpio16（名单内）|
| --- | --- | --- |
| 写 ctl 带 `oe`（`0x380`）后回读 | ? | `0x180`（bit9 丢了）|
| 设上拉后读 io | ? | `0`（stage 21）|
| 设输出高/低后读 io | ? | ? |

- gpio0 **全部正常** ⇒ 名单里的引脚（正是触摸那几根）被 "TLMM VM"（Gunyah）机制部分过滤 →
  只能走 Gunyah RM 让安全侧放开，属于 hypervisor 层工作；
- gpio0 **也一样** ⇒ 我们对 TLMM 的编程模型还有一处错，回去对照 `pinctrl-msm.c` 的
  `msm_config_set` / `msm_gpio_get`（oe/in 使能是否在别的寄存器）。

DT 里的名单（`tlmm-vm-gpio-list`，五个 DTB 都有）：

```
16, 17, 18, 19, 44, 45, 46, 47, 128, 129, 131, 29, 177, 54, 77, 78
        ↑ SPI 四根                                    ↑ 触摸 IRQ
```

驱动 `drivers/soc/qcom/gh_tlmm_vm_mem_access.c` 会把**这些 GPIO 的寄存器页**通过 Gunyah
（`ghd_rm_mem_share`，label 8）共享给 `GH_TRUSTED_VM`。

### 2.2 第二枪：控制器供电（PMIC / SPMI）

DT 里触摸节点**既没有 `reset-gpio` 也没有 regulator** ⇒ 供电是常开或与面板共用。
要确认只能在 XNU 里加一个**最小 SPMI 驱动**，读 `pmk8550`/`pm8550` 的 LDO 使能状态
（Android DT 的 `spmi_bus` 节点在 DTBO `fragment@4` 里有完整地址）。

### 2.3 第三枪：控制器型号/协议

DTBO 的 compatible 是 `novatek,NVT-ts-spi`，而我们沿用 sheng 的 **NT36532E** 序列
（`nvt_identify` 里有引擎复位 + `chip_ver_trim = 0x1FB104`）。muyu 可能是别的型号；
可以先用"只读 6 字节 ID、不做引擎复位"的最小序列试不同 trim 地址。

### 2.4 如果这些都过了

接 `NativeNovatekTouch` 时**不要用 gpio54 中断**（它的 TLMM 配置同样受 2.1 影响），
用**轮询 `SE_GENI_RX_FIFOn`** 的路径。

---

## 3. 这一场的工具（都已固化进仓库）

### 3.1 XNU 侧分级探针 `UniXNU-muyu/package/TouchProbeMuyu.cpp`

`muyu-touch=<n>`（`board.toml` 的 `kernel_args`），`muyu-dump-at=<秒>` 控制 dump 时机：

| stage | 内容 |
| --- | --- |
| 1–5 | 只读勘察（GCC 投票/RCG/CBCR、wrapper、SE4 身份）、单条写测试、SE 表 |
| 6–9 | 写 GCC 投票 → 写 RCG（`CMD_UPDATE` 自清 → `CMD_ROOT_EN` 保留）→ 写 SE4 `0x28`/`0x618` |
| 10 | GENI init/clock/setup + `nvt_identify`（FIFO）|
| 11 | 同上但每条传输包 `SPI_CS_ASSERT`/`DEASSERT`（FIFO 路径，会超时）|
| 12 | **DMA 路径**：`IOBufferMemoryDescriptor` 2×64 KiB + apps-SMMU pass-through |
| 13 | 12 之前先试 SCM/TZ 代读写 TLMM（两种约定；本机 `SMC_UNK`）|
| 14 | **DMA + CS**（每条传输前后发 CS 命令）+ 打印 `SE_DMA_*_LEN_IN` |
| 15 | 单个 TLMM 地址读写（`muyu-touch-rd` / `-wr` / `-rd2`）|
| 16 | 修好 TLMM 基址后：读引脚 ctl → 写 mux → DMA+CS 识别 |
| 17 | 位操作（bit-bang）四个引脚（注意：`oe` 位写不进，测试无效）|
| 18 | CS 引脚电平测试（注意：io 回读在这些脚上恒 0）|
| 19 | **引擎内部回环**（`SE_SPI_LOOPBACK`）← 本场决定性实验 |
| 20 | **SPI mode 0–3 × 三档速率矩阵**（包 CS）|
| 21 | 五个焊盘切 GPIO 输入 + 上拉/下拉读电平 |

⚠️ **stage 分发是按顺序 `if (stage >= N)`**，新加的 stage 必须插在**最前面**（我因为这个丢过一轮）。

### 3.2 UEFI 侧探针（`Mu-Silicium/.../muyuPkg/Drivers/MuyuTouchProbe/`）

- 入口只 `InstallProtocolInterface`，由 BDS 的 `PlatformBootManagerAfterConsole` 调 `Run()`；
- 自绘大字表格（`DiagFont.h`），进度写进 **NV 变量 `MuyuTouchTrace`**，某步复位下次自动跳过；
- 13 步：`gcc/wrap/se4/geni/gccw/rcg/geniw/clk/loop/nvt/snap/tlmmw/nvt2`。
- **当前状态：`BootManager.c` 里的调用被 `#if 0` 关掉**（它的盲写 TLMM 步骤会复位板子、挡在 XNU 前面）。
  要再用就把 `Silicon/Silicium/SiliciumPkg/Library/BootManagerLib/BootManager.c` 那段 `#if 0` 改成 `#if 1`，
  并**强制重建 BdsDxe**（见 §4 的 ⚠️）。

---

## 4. 复现命令

```bash
W=/Users/diannao/pad7pro-xnu
P=/opt/homebrew/bin/python3.12
export PATH=/opt/homebrew/bin:/opt/homebrew/opt/llvm/bin:$PATH

# 内核（改 TouchProbeMuyu.cpp / TouchBoardMuyu.h 后，约 3–4 分钟）
cd $W/UniXNU && $P unixnu build kernel -D ../UniXNU-muyu \
   --kernelcache out/ipsw/21H461/kernelcache.decompressed

# payload + vendor_boot（只改 board.toml 的 muyu-touch 时只走这两步，约 30 秒）
$P unixnu build payload -D ../UniXNU-muyu --kernel out/muyu/kernel/kernel.macho \
   --unique-chip-id 0000000000000001 --owner-trust-cache /tmp/muyu-static-system.bundle \
   --data-ramdisk ../fw/data-seed/muyu-data-200g.dbr
$P ../UniXNU-muyu/scripts/patch-vendor-boot.py --base ../fw/stock/vendor_boot.img \
   --payload out/muyu/payload/payload.img --output ../fw/vendor_boot_patched.img

# 固件（改 muyuPkg / BootManager.c 后）
cd $W/UniXNU && $P unixnu build firmware -D ../UniXNU-muyu --uefi ../Mu-Silicium
$P unixnu bootimg -D ../UniXNU-muyu --uefi ../Mu-Silicium --dtb ../fw/stock/dtb_3.dtb --ramdisk none

# 上机
cd $W && fastboot flash vendor_boot fw/vendor_boot_patched.img
fastboot boot UniXNU/out/muyu/boot/boot.img
```

> ⚠️ **EDK2 增量构建有时不重建 `BdsDxe`**（改了 `BootManager.c` 也不重编，FD 里还是旧的）。
> 改完先删 `Build/muyuPkg/DEBUG_CLANGPDB/AARCH64/MdeModulePkg/Universal/BdsDxe/BdsDxe` 和
> `Build/muyuPkg/DEBUG_CLANGPDB/FV/Ffs/6D33944A-*BdsDxe`，再用
> `python3 -c "print(open('.../BdsDxe.efi','rb').read().find('running the touch probe'.encode('utf-16-le')))"`
> 验证（`-1` = 已摘掉、有值 = 还编在里面）。

> ⚠️ **内核命令行上限 1000 字节**：现在 946 字节（`payload.json` 的 `kernel_args`）。
> 再加参数要先删几条（`offline-hid-auto-home*` 是最容易让位的）。

---

## 5. 当前产物（2026-10-25 16:26）

| 产物 | 值 |
| --- | --- |
| `UniXNU/out/muyu/kernel/kernel.macho` | sha256 `aa690e6c…`（stage 21）|
| `fw/vendor_boot_patched.img` | 16:20，sha256 `8915b120…`，`muyu-touch=21`、`muyu-dump-at=60` |
| `UniXNU/out/muyu/boot/boot.img` | 14:59，sha256 `4030784b…`，**不含 UEFI 探针**（BdsDxe 里 hook 已 `-1`）|

---

## 6. 这一场踩的坑（含我自己的 bug，省下重走的时间）

1. **`CMD_ROOT_EN` 是 BIT(1)**，BIT(0) 是 `CMD_UPDATE`（自清零）—— 写错了一轮，见 §1.2。
2. **TLMM 的 GPIO 寄存器在 `0xf100000 + 0x1000*gpio`**（`REG_BASE 0x100000`）—— 之前所有
   "碰 TLMM 就复位"都是地址错，见 §1.3。**这一场最大的教训：先读 vendor 驱动的寄存器宏定义。**
3. **stage 分发顺序**：`if (stage >= N)` 是顺序匹配，新 stage 必须排最前（§3.1 的 ⚠️）。
4. **内核 `vsnprintf` 不支持 `%-5a`**（`%a` 是 double），要用 `%s`。
5. **TLMM 的 io 回读在 mux≠0 的引脚上恒 0**；对这些引脚写 `oe`（bit9）也写不进去 ——
   所以"读焊盘电平"和"bit-bang"两种诊断都无效，别再重复。
6. **`M_IRQ_STATUS` 在失败路径里会被代码清掉**，别用 `snap_irq=0` 推断"没中断"。
7. **`SE_DMA_*_LEN_IN` 在成功路径上也读不到有效值**（stage 14 读到 0）；
   可信的判据是**内部回环**（stage 19）。
8. **EDK2 增量构建漏编 BdsDxe**（§4 的 ⚠️）；我曾因为它在"关掉探针"后又看到表格。
9. **SMC 调用（`smc #0`）是安全的**：不支持的服务返回 `0xffffffffffffffff`，不会挂（stage 13）。
10. **照片**落在 `logs/`，文件名是 `Screenshot_YYYYMMDD-HHMMSS_图库.png`；
    **方向不固定**（常见 90°/180°），读之前先确认（`ffmpeg -vf "hflip,vflip"` 或 `transpose`）。
11. 设备复位后会自己进 Android（**卡在开机画面，因为 userdata 是 iPad 根镜像**）；
    要上机得长按电源 10–15 s → 音量下 + 电源。`fastboot boot` 是 RAM 启动，零风险。

---

## 7. 本场改过的文件

```
UniXNU-muyu/package/TouchProbeMuyu.cpp        stage 6–21（本场主体）
UniXNU-muyu/package/TouchBoardMuyu.h          TM_TLMM_BASE → 0x0f100000；RCG 位定义修正
UniXNU-muyu/board.toml                        muyu-touch=21 / dump-at=60
UniXNU-muyu/docs/TOUCH-PORT.md                新增 §8–§15
Mu-Silicium/.../muyuPkg/Drivers/MuyuTouchProbe/   重写为 BDS 探针（协议 + 大字表 + NV 进度）
Mu-Silicium/.../muyuPkg/muyu.fdf              重新编入该驱动
Mu-Silicium/.../BootManagerLib/BootManager.c  BDS 调用（现已 #if 0）
```

---

## 8. 证据图（`logs/`，按时间）

| 时间 | 文件 | 证明 |
| --- | --- | --- |
| 13:45 | `Screenshot_20261025-134505` | UEFI 探针 v3 表格：FIFO 回环 `-110` |
| 14:18 | `…-141837` / `…-141901` | XNU stage 9：**QUP 写全部成功、不复位** |
| 14:44 | `…-144429` | stage 12：`if_disable=1`、DMA 能跑、id 全 0 |
| 15:03 | `…-150353` | stage 13：SCM 两种约定都是 `SMC_UNK` |
| 15:10 | `…-151016` | stage 14：`txin=0 rxin=0` |
| 15:24 | `…-152440` | stage 15：**gpio0 读成功** `01000001` |
| 15:44 | `…-154454` | stage 16：**引脚本来就是 `0x184`** |
| 15:55 | `…-155527` | stage 18：CS 电平读不出（io 恒 0）|
| 16:11 | `…-161138` | **stage 19：内部回环 `rx=a5 5a 01 23 45 67 89 fe`** |
| 16:19 | `…-161903` | stage 20：12 组 mode/速率全 0 |
| 16:23 | `…-162353` | stage 21：五个焊盘上/下拉都读 0 |
