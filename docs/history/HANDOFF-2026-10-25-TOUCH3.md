# 交接文档 · 2026-10-25 晚场收尾（16:30 → 19:00）· **触摸应答了**

> 📌 **历史存档**：这是当时的交接原文，不是现状。现状见 `STATE.md`；与其他文档冲突时以 `docs/CONSISTENCY-2026-11-29.md` 的裁定为准。


> **一句话**：`MUYU TOUCH s33 m0 400k rc=0 id=0e0004326503` —— `nvt_identify` 成功，
> 芯片是 **NT36532E**。热重启和**彻底断电冷启动**都一样。
> **之前一整天"控制器不应答"的结论全部作废**，根因是我们自己两个 bug（见 §2）。
> 主机链路（GCC 投票 / RCG / GENI init / 时钟 / SE DMA / apps-SMMU / CS 命令 / **引脚 mux**）全部已验证正确。
>
> 上一份（16:26）见 `HANDOFF-2026-10-25-TOUCH.md`；本文之后**只需要读这一份**。
> 全部原始读数与推导见 `UniXNU-muyu/docs/TOUCH-PORT.md`（今天新增 **§16–§26**）。

---

## 1. 今晚的决定性结果

```
# 冷启动（长按电源 10–15 s 彻底断电）后，`muyu-touch=33`：
[169.142016] MUYU TOUCH TLMM pins set 00000184, now ctl 00000184 00000184 00000184 00000184
[169.163442] MUYU TOUCH s33 init rc=0 fifo_dis=1
[169.198776] MUYU TOUCH s33 m0 400k rc=0 id=0e0004326503
```

| 事实 | 证据 |
| --- | --- |
| `nvt_identify` **rc=0**，`id[3..5]=32 65 03` = 它要求的签名，`id[0]=0x0e` ⇒ **NT36532E** | 上图 |
| 冷启动 / 热重启**结果相同** ⇒ 芯片上电即活，**不依赖 Android 先初始化** | `stage33-success.jpg`（热）、`stage33-coldboot-success.jpg`（冷）|
| 触摸在 Android 下完全正常 | `/proc/interrupts`：`msgpio 54 Edge xiaomi_tp` 计数 1826/1830/2191；输入设备 `NVTCapacitiveTouchScreen` + 两个笔设备 |
| 官方驱动模块是 **`nt36532_touch.ko`**（+ `xiaomi_touch.ko`）| `/vendor/lib/modules/` |

---

## 2. 根因：两个我们自己的 bug（这一整天的弯路都在这里）

### 2.1 `setSpiPins()` 从来没被调用（最贵的那个）

除了 `stage 16`，**所有走 GENI 的 stage（10/11/12/13/14/19/20）都没把 gpio16–19 mux 成 SPI**，
四根脚一直停在**上电态 `ctl=0x00000001`（GPIO 输入、下拉）**。也就是说：

- `stage 20` 那张"12 组 mode × 速率全 0"的矩阵，**测的是一条没接上的总线，结论无效**；
- `stage 19` 的内部回环只能证明引擎内部对，**不能证明信号上了焊盘**；
- `stage 16` 是唯一 mux 过的，但它只跑了一次 DMA+CS 识别，没形成结论。

**修法**：`stage 33` 一开始就 `setSpiPins(s)`（写 `0x184` = mux 1 + drive 6），第一次就拿到了 ID。

### 2.2 `row()` 满 24 行后连 `IOLog` 也不打

```c
// 旧代码：满了就直接 return，msgbuf 里也没有
if (rowAt >= 24) return;
```

`stage 33` 首跑因此丢了 9 行关键结果（只留下 m0 的 3 行）。**已修**：超限只跳过数组，
**永远 `IOLog`**；数组扩到 48 行。panic dump 读的是 msgbuf，不是那个数组。

> 教训：**这一整天最该早做的是"先证明信号上了焊盘"**（读 CS 焊盘跟着 `SPI_CS` 命令变、`settle` 测试），
> 而不是反复换 mode/速率。§3 里的 TX 侧已经全部排除。

---

## 3. 现在可以确定"不用再查"的（每条都有实测）

| 环节 | 状态 | 依据 |
| --- | --- | --- |
| TLMM 的 ctl/io 读写模型（`oe`=9, `pull`=1:0, `drive`=6, `in`=0, `out`=1）| ✅ | TOUCH-PORT §16 |
| 上电时四根 SPI 脚**没有** mux（`ctl=0x1`）| ✅ | §16（"0x184 是 bootloader 配的"作废）|
| GENI 的 CS 命令**真的到焊盘**（idle 1 → assert 0 → deassert 1）| ✅ | §18.2 |
| QUP 时钟投票 / RCG root / GENI init / SE DMA / apps-SMMU | ✅ | §14/§18 |
| 四根脚 mux 成 `0x184` 后 `nvt_identify` 通 | ✅ | §26 |
| SPI mode/速率（在 mux 正确的前提下，mode 0 / 400 kHz 即可）| ✅ | §26 |
| 芯片是否要 Android 先初始化 | ✅ **不要** | §26.4（冷启动同样成功）|
| 芯片型号 | ✅ **NT36532E** | `id=0e 00 04 32 65 03` |
| 触摸是否在 SE4 + gpio16–19 | ✅ 是 | DT + 实测 |
| `tlmm-vm-gpio-list` 里的 11 根非 SPI 脚是 reset/power | ❌ 不是 | §17（stage 23）|
| 未使能的 PMIC GPIO 是 reset/power | ❌ 不是 | §23（stage 31，只有 3 根可写，全试过）|
| `goodix-berlin@0` 是另一个触摸芯片 | ❌ 不是 | §24.2：它没有 compatible/reg，是死节点 |
| DT 里触摸有 reset-gpio / supply | ❌ 没有 | §24.2（从运行中的内核读的 `/proc/device-tree`）|

---

## 4. 下一步：**这是移植，不再是调试**

### 4.1 第一枪：`nvt_start_scanning`（stage 34）

`sheng` 的流程在 `nvt_identify` 之后是 **`nvt_download_firmware()` → `nvt_start_scanning()`** 才开始读触摸帧
（见 `UniXNU-sheng/package/TouchProbe.cpp` 第 4 级）。

所以 stage 34 按顺序做：

1. `setSpiPins` → GCC 投票 → RCG（`writeStages` 已经做了）→ `geni_spi_init/set_clock(400k)/setup(0)`；
2. `nvt_identify`（已验证）；
3. **`nvt_start_scanning(&chip, &info)`** 并打印 `fw_ver/pid/x_num/y_num`；
   - 成功 ⇒ 芯片自带固件，可以直接读帧，跳 4.2；
   - 返回 `NVT_ERR_FW` 之类 ⇒ 需要**下载固件**，见 4.3。

### 4.2 读帧 → HID

1. `nvt_peek_frame_header` / `nvt_read_frame` / `nvt_frame_matrix` / `nvt_touch_process`
   （`drivers/NativeNovatekTouch/NvtTouchCore.{c,h}` 里全有）；
2. 中断：**gpio54**（`msgpio 54 xiaomi_tp`），TLMM 共享 GIC SPI 208 → `armcpu_spi_attach(32 + 208, …)`；
   先用轮询（`nvt_peek_frame_header` 每 10 ms）也能跑；
3. 数据出口：`NativeHidInput` 的 digitizer 源。**sheng 的 `publish()`（`package/TouchProbe.cpp:334`
   起）就是范例**，注意它们的坐标约定：`X` 正确、`Y` 要镜像（`20320 - y`），面板 60×40 节点。

### 4.3 如果真要固件

- 大概率内嵌在 `nt36532_touch.ko`（`/vendor_dlkm/lib/modules/`）里，但 **SELinux 禁止 shell 读**
  （`adb pull` 报 `avc: denied { getattr } … vendor_file permissive=0`）；
- `/vendor/firmware_mnt/image`（vfat，可读）目前列出来是**空的**；
- 可走的途径：从原厂 ROM 的 `vendor_dlkm.img` 里解（本机没有这个镜像，需要下载或从设备上以 root 读）；
- 另一条：Android 在跑的时候，`/sys/class/touch/touch_dev/` 存在但文件对 shell 不可读。

---

## 5. 当前产物与设备状态（2026-10-25 19:00）

| 产物 | 值 |
| --- | --- |
| `UniXNU/out/muyu/kernel/kernel.macho` | sha256 `3d2310d5…`（stage 33 + `row()` 修复）|
| `fw/vendor_boot_patched.img` | sha256 `84c968fe…`，`muyu-touch=33`、`muyu-dump-at=120` |
| `UniXNU/out/muyu/boot/boot.img` | sha256 `4030784b…`（UEFI，未变）|
| `fw/userdata-backup/userdata-root.sparse` | **iPad 根镜像的完整备份（8.9 GB）**，已刷回设备 |
| `fw/stock/boot-normal.img` | 原厂 boot.img + cmdline 写了 `androidboot.force_normal_boot=1`（§6.3 用）|

设备现在停在 stage 33 的 panic dump 上；长按电源 → 音量下+电源 可回 fastboot。

---

## 6. 今天新学到的操作手段（下次直接用）

### 6.1 **stock recovery 里 adb 免授权可用**

刷原厂 `vendor_boot` + `fastboot boot fw/stock/boot.img` 会落进原厂 recovery，而它的 adbd **不用在屏幕上点授权**：

```bash
adb devices          # a20248f7 recovery product:muyu
adb shell dmesg | grep -iE 'novatek|nvt|nt36'
adb shell getprop | grep ro.boot
adb shell 'for r in /sys/class/regulator/regulator.*; do echo "$(cat $r/name)=$(cat $r/state)"; done'
```

可用：`dmesg`、`/proc/device-tree`、`/sys/class/regulator/*`、`getprop`；
**不可用**：`adb root`、`/dev/block/*`、`/sys/kernel/debug`、读 `/vendor_dlkm` 里的 .ko（SELinux）。

### 6.2 正常 Android 下 adb（用户已授权这台 Mac）

`a20248f7 device product:muyu` 可用；`getevent -pl`、`/proc/interrupts`、`logcat` 都能读；
但 `dmesg` 被 `dmesg_restrict` 挡住、`/proc/bus/input/devices` 被 SELinux 挡。

### 6.3 怎么让 Android **正常启动**（而不是 recovery）

`fastboot boot` / `fastboot reboot` 都会进 recovery（ABL 不给 `androidboot.force_normal_boot`）。
可行做法：把 `force_normal_boot=1` 写进**原厂 boot.img 的 cmdline**（header v4，偏移 44，原本是空的）：

```bash
# 生成 fw/stock/boot-normal.img（已生成过；脚本见 logs/…… 或按下面三行做）
python3 -c "import shutil;d=bytearray(open('fw/stock/boot.img','rb').read());n=b'androidboot.force_normal_boot=1';d[44:44+512]=n+b'\0'*(512-len(n));open('fw/stock/boot-normal.img','wb').write(d)"
fastboot flash vendor_boot fw/stock/vendor_boot.img
fastboot boot fw/stock/boot-normal.img          # ⇒ 正常 Android
```

⚠️ **代价**：正常 Android 启动会**格式化 userdata**（因为里面是 iPad 根镜像）。
所以流程是：先 `fastboot -w` → 启动 Android（它自己格式化并跑起来）→ 需要时再
`fastboot flash userdata fw/userdata-backup/userdata-root.sparse`（约 3.5 分钟）把 iPad 根镜像写回。
今天就是这么做的，XNU 随后正常启动。

---

## 7. 探针现状（`UniXNU-muyu/package/TouchProbeMuyu.cpp`，`muyu-touch=<n>`）

| stage | 内容 | 结论 |
| --- | --- | --- |
| 1–5 | 只读勘察 / 单条写测试 | 建立基线 |
| 6–9 | GCC 投票 → RCG（`CMD_UPDATE` 自清、`CMD_ROOT_EN`=BIT1 保留）→ SE4 `0x28`/`0x618` | ✅ |
| 10–14 | FIFO/DMA/SCM/DMA+CS 识别 | **无效**（引脚未 mux，见 §2.1）|
| 15–18 | TLMM 单地址读写 / 引脚表 / bit-bang / CS 电平 | ✅ 建立了 TLMM 模型 |
| 19 | 内部回环 | ✅ 引擎正常（但只证明内部）|
| 20 | mode×速率矩阵 | **无效**（引脚未 mux）|
| 21 | 焊盘上/下拉矩阵 | 采样太早，结论后被 §22 修正 |
| 22 | gpio0 vs gpio16 全回读 + CS 交给引脚控制器 | ✅ §16 |
| 23 | 纯 bit-bang ID + 11 根候选 + ramoops | 全 0（当时未 mux，但结论"候选不是 reset"仍成立：引脚是 bit-bang 配置的）|
| 24 | 上拉建立时间 + 引擎 CS 到焊盘 + 24 种角色组合 | ✅ §18 |
| 25/26/27 | 24 组合签名 / CPHA×偏置×速率 / 静态 8 组合 | 用来排除 |
| 28 | gpio17 电平 vs gpio16 + 16 根脚的数据活动扫描 | 排除"数据线在别处" |
| 29/30 | **SPMI 只读打通**（arbiter v7、896 APID、SDAM 验证）+ 40 个 PMIC GPIO 普查 | ✅ §22 |
| 31 | 未使能 PMIC GPIO 逐根拉高/复位脉冲 | 3 根可写，全无反应 |
| 32 | 五行快速探针（Android 之后用） | — |
| **33** | **先 `setSpiPins` 再扫 mode/速率** | ✅ **`rc=0 id=0e0004326503`** |

⚠️ 仍然成立的老坑：stage 分发是顺序 `if (stage >= N)`，**新 stage 必须插在最前面**。

---

## 8. 复现命令（照抄）

```bash
W=/Users/diannao/pad7pro-xnu
P=/opt/homebrew/bin/python3.12
export PATH=/opt/homebrew/bin:/opt/homebrew/opt/llvm/bin:$PATH

# 内核（改 probe 后，3–4 分钟）
cd $W/UniXNU && $P unixnu build kernel -D ../UniXNU-muyu \
   --kernelcache out/ipsw/21H461/kernelcache.decompressed

# payload + vendor_boot（约 30 秒）
$P unixnu build payload -D ../UniXNU-muyu --kernel out/muyu/kernel/kernel.macho \
   --unique-chip-id 0000000000000001 --owner-trust-cache /tmp/muyu-static-system.bundle \
   --data-ramdisk ../fw/data-seed/muyu-data-200g.dbr
$P ../UniXNU-muyu/scripts/patch-vendor-boot.py --base ../fw/stock/vendor_boot.img \
   --payload out/muyu/payload/payload.img --output ../fw/vendor_boot_patched.img

# 上机（RAM 启动，零风险）
cd $W && fastboot flash vendor_boot fw/vendor_boot_patched.img
fastboot boot UniXNU/out/muyu/boot/boot.img
# 约 120 秒后 panic dump 出现（muyu-dump-at=120），拍照 → logs/
# 照片方向常是 90°/180°：ffmpeg -i x.jpg -vf transpose=2 /tmp/y.png
```

---

## 9. 其他今天的坑与经验

1. **`muyu-dump-at=60` 会被 SpringBoard 的下一帧盖掉**（屏幕只剩小字）→ 已改 **120**；
2. **SPMI 写通道**：`chnls + 0x1000*apid`，窗口要映射 **0x400000**（DT 里 `chnls` 就是 4 MiB），
   而且**只能写属于本 EE 的 APID**（先读 `cnfg + 4*apid` 的 bits[2:0]），否则 bus error 直接丢 dump；
3. **`fastboot erase misc`** 会连 A/B 槽元数据一起清零，之后要 `fastboot set_active a` 修回来；
4. **`fastboot -w` 只擦不格式化**（`File system type raw not supported`），真正格式化要 Android 自己启动或 recovery 的 wipe；
5. `adb pull /vendor_dlkm/...` 一律被 SELinux 拒（`vendor_file`），不要浪费时间；
6. **`/proc/interrupts` 里 `msmgpio 54 Edge xiaomi_tp`** 是判断"芯片是否在跑"的最快指标；
7. 官方（上游）**没有**可用的进展：`UniXNU/UniXNU` 自 2026-10-23 只有 docs + 三个无关修复
   （`arm-io` 非零基址那条我们早就有等效实现）；`tattwamashi/UniXNU-braveark` HEAD 仍是 `76873f1`（10-22）。

---

## 10. 本场改过的文件

```
UniXNU-muyu/package/TouchProbeMuyu.cpp   stage 22–33 + row() 修复 + 数组 24→48
UniXNU-muyu/board.toml                   muyu-touch=33、muyu-dump-at=120
UniXNU-muyu/docs/TOUCH-PORT.md           新增 §16–§26（今天全部原始读数）
HANDOFF-2026-10-25-TOUCH2.md             本场过程记录（§8–§13，历史性）
HANDOFF-2026-10-25-TOUCH3.md             本文（**权威**）
NEXT-PROMPT.md                           顶部改成"触摸已应答 + 下一步是移植"
logs/2026-10-25-touch/                   证据图 + device-truth/ + vendor-modules/(空)
fw/userdata-backup/userdata-root.sparse  iPad 根镜像备份
fw/stock/boot-normal.img                 带 force_normal_boot=1 的原厂 boot.img
```
