# 交接文档 · 2026-10-25 下午续场 2（16:30 → 17:30）· 触摸：第一次从控制器读到数据，但还没稳定

> 📌 **历史存档**：这是当时的交接原文，不是现状。现状见 `STATE.md`；与其他文档冲突时以 `docs/CONSISTENCY-2026-11-29.md` 的裁定为准。


> 自包含。上一场见 `HANDOFF-2026-10-25-TOUCH.md`（16:26 收尾），
> 板级常量与全部实测表见 `UniXNU-muyu/docs/TOUCH-PORT.md`（本场新增 **§16–§20**）。
>
> **一句话**：这一场把"主机侧"彻底钉死了（引脚控制器读写模型正确、GENI 的 mux/驱动/CS 命令
> **实测到达焊盘**），并且证明**控制器是上电的、在驱动自己的 MISO/IRQ**；24 种引脚角色组合里
> **只有一种回过非零数据**，但它只在三次里稳定一次，所以还差最后一步：把"谁在开关 MISO"定下来。

---

## 1. 这一场的结论（每条都有图，见 §6）

### 1.1 引脚控制器完全正常，§13 的"0x184 是 XBL 配的"作废

stage 22 在**同一只 boot** 里对 gpio0（不在 `tlmm-vm-gpio-list`）和 gpio16（MISO，在名单里）
做同样的"输出高/输出低/上拉/下拉"，每步都打 ctl **和** io 回读：

```
pad g0  ctl0=00000801 io0=00000000 ctl1(out1)=00000b80 io1=00000002
pad g16 ctl0=00000001 io0=00000000 ctl1(out1)=00000380 io1=00000003
```

- `oe`(bit9)/`pull`(1:0)/`drive`(8:6) **都写得进去**；`io1=00000003` 说明把脚拉高后 io bit0 真的读到 1
  ⇒ `in_bit=0 / out_bit=1 / oe_bit=9` 模型正确；
- `ctl0` 是 **0x00000001 / 0x00000801**，不是 0x184 ⇒ **上电时四根 SPI 脚根本没 mux**，
  以前看到的 0x184 是我们自己写进去再读出来的（§13 那句"XBL/ABL 早就配好了"删掉）。

### 1.2 GENI 的 CS 命令真的到焊盘（这是第一次证明）

四根 mux 成 `0x184`，发 `SPI_CS_ASSERT`/`DEASSERT`，同时读 gpio19 的 io bit0：

```
se cs rc=0/0 pad idle=1 lo=0 hi=1 geni=0
```

焊盘跟着命令走 ⇒ **mux、引擎、CS 命令、驱动能力全部实测通过**（不再是"内部回环旁证"）。

### 1.3 控制器是上电的，而且在驱动自己的 MISO / IRQ

把脚先拉低、再切成输入+上拉，在 0.1 / 1 / 10 / 100 ms 各采一次：

```
settle g16 0000     ← MISO 一直被拉低
settle g17 1111     ← MOSI 浮空
settle g18 1111     ← CLK 浮空
settle g19 1111     ← CS 浮空
settle g54 0000     ← IRQ 一直被拉低
```

MOSI/CLK/CS 在 0.1 ms 就已经是 1（纯浮空、无钳位），只有 MISO 和 IRQ 无论等多久都是 0
⇒ **有源器件在驱动这两根线**（上一场"上拉读 0 = 被钳住"的推断是采样太早造成的）
⇒ **控制器有电**，不是"没供电"。

### 1.4 24 种角色组合里只有一种回过数据

```
perm 0321 id=000000d94c838      ← MISO=16, MOSI=19, CLK=18, CS=17
perm tried=24 hits=1
```

下一只 boot 复验（每种读三次取 OR）：

```
pg best=5 bits=15                ← 还是只有 0321
pf pol=0/1 id=000000000000       ← 完整 nvt_identify 前导（engine reset + bootloader reset）反而全 0
```

也就是说：**DT 的 `mosi`/`cs` 命名与这个组合对调**，但那一次回答不可重复
（3 次里 1 次），更像"帧刚好凑巧选中了控制器"，还不能当通路用。

### 1.5 MISO 的电平是"被开关"，不是"被钳住"

stage 26（把 0321 组合的 CPHA/偏置/速率各试三次）与 stage 27（三根驱动线停在 8 种静态组合下读 MISO）：

```
r26 c0..c4 id=ffffffffffff/ffffffffffff/ffffffffffff     ← 慢时钟下稳定全 FF
r26 dt     id=000000000000/000000000000/000000000000     ← DT 四根稳定全 00
s27 up=00000000 dn=00000000                               ← 静态下 MISO 上/下拉都读 0
s27 idle=0 rel=0000000000000                              ← CS 拉低时逐根放高 13 根候选（含 54/26）都不动
```

- 0321 组合（gpio17 当 CS，**拉高**、gpio19 当 MOSI、时钟在 18 上跑）→ 稳定 0xFF；
- DT 组合 → 稳定 0x00；
- 静态摆电平不改变它 ⇒ 变化需要**时钟跑起来**（或 17 的驱动）。

---

## 2. 下一场从这里开始（按顺序，都便宜）

### 2.1 第一枪：把"17 → 16"这件事定性质（1 次 boot）

已知：把 gpio17 驱动拉高、gpio18 跑时钟之后，gpio16 稳定读到 1；静态下永远是 0。
三种解释：**17 是复位（低有效）** / **17 是 CS** / **16 与 17 之间有耦合**。一次 boot 就能分开：

1. 17 驱动高，保持 50 ms，期间每 1 ms 采 gpio16 —— 若**立刻**变 1 ⇒ 电平跟随（复位/CS）；
   若**要等时钟**才变 ⇒ 数据/耦合；
2. 再 17 驱动低，同样采 50 次；
3. 把 18 的时钟跑起来（bit-bang 0xFF×8）重复 1/2，看 gpio16 什么时候变；
4. 顺带把 gpio19 拉高/拉低各试一次（排除"19 才是 CS"）。

输出只要 3–4 行（"t=0/1/5/10/50 ms 的电平"），字能拍清楚。

### 2.2 第二枪：真正的 MISO 在哪根脚上

用**已经证明能驱动焊盘**的 SE 路径（DT 四根），发 0xFF×32；同时把 `tlmm-vm-gpio-list` 的
16 根脚（16,17,18,19,44,45,46,47,128,129,131,29,177,54,77,78）都配成"输入+下拉"，
**每发一个字节采一遍 16 根脚**，看哪根脚在这一帧里出现过 1。
真 MISO 应该在某些位上出现 1；其余脚要么全 0（被拉低）要么全 1（浮空）。

### 2.3 第三枪：PMIC（只在 2.1/2.2 都指向"没被正确选中/复位"时才做）

DT 里触摸**没有 regulator、也没有 reset-gpio**，而"有源器件在驱动 MISO"说明电是有的，
所以 PMIC 只在"需要复位/门控"时才值得做。工具已经有了：

- `UniXNU-sheng/package/BootResetCore.h`（82 行）是一份**已经在 sheng 上验证过**的
  SPMI PMIC-arbiter v7 实现（observer 读 + channel 写 + APID 按 PPID 查找）；
- cliffs 的 arbiter 地址和 SM8550 **完全一样**（本机 DT `spmi@c42d000`）：
  `core 0xc400000`、`chnls 0xc500000`、`obsrvr 0xc440000`、`cnfg 0xc42d000`、EE 0；
- 搬过来把 `BR_SDAM_PPID` 换成要查的外设 PPID 即可，不需要写新驱动。

### 2.4 已经可以确定不用再查的

- 引脚 mux / TLMM 读写模型（§16）；
- GENI 初始化、时钟、DMA、CS 命令、焊盘驱动（§18.2）；
- "控制器没供电"（§18.1 推翻了它）；
- FIFO 接口（`FIFO_IF_DISABLE=1`，走 SE DMA）；
- 12 种 mode/速率组合（上一场 stage 20）；
- ramoops 里没有 Android 触摸驱动的日志（stage 23，`pst hits=0`）。

---

## 3. 本场新增的工具（都在 `UniXNU-muyu/package/TouchProbeMuyu.cpp`）

| stage | 内容 | 结论 |
| --- | --- | --- |
| 22 | gpio0 vs gpio16 全回读 + CS 交给引脚控制器 + 四组图案 | §1.1 |
| 23 | 纯手工 bit-bang ID 读 + 11 根候选引脚 + ramoops 扫描 | 全 0，但证明了"手工也能敲" |
| 24 | 上拉建立时间 + 引擎 CS 到焊盘 + 24 种角色组合 | §1.2/§1.3/§1.4 |
| 25 | 24 种组合各读三次取签名 + 完整 identify 两种 CS 极性 | §1.4 |
| 26 | 0321 组合 × CPHA/偏置/速率 各三次 | §1.5 |
| 27 | 三根驱动线 8 种静态组合下的 MISO + 13 根候选释放 | §1.5 |

⚠️ 仍然成立的老坑：stage 分发是顺序 `if (stage >= N)`，新 stage 必须插在**最前面**。

---

## 4. 复现命令（和上一场一样，只是 stage 号变了）

```bash
W=/Users/diannao/pad7pro-xnu
P=/opt/homebrew/bin/python3.12
export PATH=/opt/homebrew/bin:/opt/homebrew/opt/llvm/bin:$PATH

cd $W/UniXNU && $P unixnu build kernel -D ../UniXNU-muyu \
   --kernelcache out/ipsw/21H461/kernelcache.decompressed          # 3–4 分钟
$P unixnu build payload -D ../UniXNU-muyu --kernel out/muyu/kernel/kernel.macho \
   --unique-chip-id 0000000000000001 --owner-trust-cache /tmp/muyu-static-system.bundle \
   --data-ramdisk ../fw/data-seed/muyu-data-200g.dbr              # 约 30 秒
$P ../UniXNU-muyu/scripts/patch-vendor-boot.py --base ../fw/stock/vendor_boot.img \
   --payload out/muyu/payload/payload.img --output ../fw/vendor_boot_patched.img

cd $W && fastboot flash vendor_boot fw/vendor_boot_patched.img
fastboot boot UniXNU/out/muyu/boot/boot.img                       # RAM 启动，零风险
```

**dump 时间**：这一场 60 s 的那次被 SpringBoard 的下一帧盖掉了（屏幕只剩小字），
`board.toml` 已改成 **`muyu-dump-at=120`**，之后 5 次都拍到了。
拍完照放到 `logs/`，方向常是 90°/180°（先 `ffmpeg -vf transpose=2`）。

---

## 5. 当前产物（2026-10-25 17:30）

| 产物 | 值 |
| --- | --- |
| `UniXNU/out/muyu/kernel/kernel.macho` | sha256 `85767295…`（stage 27）|
| `fw/vendor_boot_patched.img` | sha256 `8be0dc4e…`，`muyu-touch=27`、`muyu-dump-at=120` |
| `UniXNU/out/muyu/boot/boot.img` | sha256 `4030784b…`，**不含 UEFI 探针**（没变过）|

## 6. 证据图（`logs/`）

| 时间 | 文件 | 证明 |
| --- | --- | --- |
| 16:44 | `Screenshot_20261025-164421_图库.png` → `2026-10-25-touch/stage22-dump.png` | §1.1（ctl/io 全回读）|
| 16:52 | `Screenshot_20261025-165237_图库.png` | stage 23：bit-bang 全 0、ramoops 无触摸日志 |
| 17:06 | `2026-10-25-17-06-11-819.jpg` → `2026-10-25-touch/stage24-dump.jpg` | §1.2/§1.3/§1.4（settle / se cs / perm 0321）|
| 17:12 | `2026-10-25-17-12-21-994.jpg` | stage 25：pg 签名（只有 0321）|
| 17:17 | `2026-10-25-17-17-40-941.jpg` | stage 26：0xFF / 0x00 的稳定读数 |
| 17:22 | `2026-10-25-17-22-42-626.jpg` | stage 27：静态 8 组合 + 13 根候选 |

---

## 7. 官方（上游）进展：**这一场没有可用的东西**

- `UniXNU/UniXNU`：本地基线 `79d81c1`（2026-10-23）之后 20 个提交，**除了三个都是 docs**；
  三个代码提交里：`feat(userdata)` 是 Linux 端解 UDIF（macOS 用 hdiutil，与我们无关）、
  `fix: ignore local device template configuration` 是 .gitignore、
  `fix(devicetree): give arm-io a non-zero base and window-relative registers`（`scripts/unixnu/devicetree.py`）
  我们**已经等效实现**了 —— `UniXNU-muyu/scripts/make-muyu-adt.py` 本来就用
  `ARMIO_BASE` + 窗口相对 `reg`，不需要跟；
- `tattwamashi/UniXNU-braveark`（本 kit 的 origin）：HEAD 还是 `76873f1`（2026-10-22），**没有新提交**；
- 结论：触摸这块上游没有任何可复用的改动，继续自己推。
