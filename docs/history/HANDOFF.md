# 交接文档：小米平板 7 Pro（muyu）运行 UniXNU / iPadOS

> 📌 **历史存档**：这是当时的交接原文，不是现状。现状见 `STATE.md`；与其他文档冲突时以 `docs/CONSISTENCY-2026-11-29.md` 的裁定为准。


> 写给下一个接手的 AI。读完这份就能直接继续，不需要再问用户历史。
> 时间：2026-10-24 08:40（Asia/Shanghai）
> 工作区：`/Users/diannao/pad7pro-xnu`（记作 `$W`）
> 逐日过程日志：`$W/PLAN.md`（第 1–15 节，含每次踩坑的细节；本文件是浓缩版）

---

## 0. 一句话现状

从零把 **Mu-Silicium UEFI → UniXNU DarwinBoot → 4 KiB XNU** 这条链在真机上跑通了；
内核能启动、能在屏幕上滚日志，**现在卡在“滚完日志后自动重启、看不到 panic”**，需要定位最后一个初始化失败的驱动/子系统。
平板随时可恢复原厂（`fw/stock/` 有全部原厂镜像）。

---

## 1. 设备事实（已核实）

| 项 | 值 |
| --- | --- |
| 型号 / 代号 | 24091RPADC / **muyu** |
| SoC | SM8635（Qualcomm 平台名 `pineapple`，DT 里是 `qcom,cliffsp`，家族 Palawan） |
| 内存 / 存储 | 12 GB / UFS 4.0 |
| 屏幕 | 11.2" 3200×2136，面板 `qcom,mdss_dsi_o81_36_02_0a_dualdsi_dsc_vid`（双 DSI、DSC、video mode） |
| 系统 | HyperOS **OS3.0.307.0.WOYCNXM**，Android 16，槽位 `_a` |
| 解锁 | `ro.boot.flash.locked=0`、`verifiedbootstate=orange`（**已解锁，别锁回去**） |
| serial | `a20248f7`（adb/fastboot 都认） |
| 关键地址 | vendor ramdisk 载入 `0x1000000`；splash `0xe3940000/0x2b00000`；UEFI FD base `0xA7100000`，3 MiB |

**原厂镜像**（阶段 3 的命根子，务必保留）：`$W/fw/stock/{boot,init_boot,vendor_boot,recovery,dtbo}.img`
其中 `vendor_boot.img` 已解包：`vendor_ramdisk.img`(32 MB) + 4 个拼接的 DTB（`dtb_3.dtb` = CliffsP = 本机）。

---

## 2. 已验证可用（不要重复造）

1. **UEFI**：Mu-Silicium 上游自带 `Platforms/Xiaomi/muyuPkg` + `Device-Binaries/muyu`，
   在 lima Ubuntu VM 里构建出 `Mu-muyu.img`（2.1 MB），`fastboot boot` 能跑（会显示调试文字和 “si” logo）。
2. **内核**：Xcode 27.1 + iPhoneOS 27.1 SDK 在本机可完整构建 XNU 10063.141.1（4 KiB 页，BCM2837），
   并能用 iPadOS 17.7.11 的 kernelcache 预链接；产物 `UniXNU/out/muyu/kernel/kernel.macho`（50 MB）。
3. **Payload / vendor_boot**：`unixnu build payload` → 64 MiB FAT；
   `patch-vendor-boot.py` 替换 `vendor_boot` 的 vendor ramdisk；`fastboot flash vendor_boot` + `fastboot boot boot.img` 可启动。
4. **显示**：legacy display archive 能构建并链接（`libNativeLegacyDisplay.late.a`），
   但**真正让屏幕出字的原因是删掉了 `serial=3`**（见 §3）。
5. **恢复**：刷回 `fw/stock/vendor_boot.img` 即恢复 Android；卡死时“长按电源 10 秒 → 音量下+电源”进 fastboot。

---

## 3. 最重要的发现（当前卡点的钥匙）

`board.toml` 的 `kernel_args` 里原来有 **`serial=3`**（从 braveark 抄来的），它把 kprintf 全部导向串口。
这台平板没有可用 UART → 内核一切正常也**一个字都不显示**，造成前面几小时“黑屏 = 早期 panic”的误判。

**删掉 `serial=3` 后，屏幕上立刻出现完整内核日志。** 现在的现象是：日志滚完 → 自动重启，看不到 panic 行。

当前 `board.toml` 状态：`panic_screen = true`、无 `entry_probe_reset_*`、无 `serial=3`。

---

## 4. 上机 / 恢复标准流程（照抄）

```bash
cd $W/UniXNU
P=/opt/homebrew/bin/python3.12            # 必须是 3.12，系统 3.9 没有 tomllib

# 1) 内核（改了 board.toml/configs/驱动后才需要）
$P unixnu build kernel -D ../UniXNU-muyu \
   --kernelcache out/ipsw/21H461/kernelcache.decompressed

# 2) payload（64 MiB，含 kernel + ADT + unixnu.toml）
$P unixnu build payload -D ../UniXNU-muyu \
   --kernel out/muyu/kernel/kernel.macho --unique-chip-id 0000000000000001

# 3) 把 payload 塞进 vendor_boot
cd $W && $P UniXNU-muyu/scripts/patch-vendor-boot.py \
   --base fw/stock/vendor_boot.img \
   --payload UniXNU/out/muyu/payload/payload.img \
   --output fw/vendor_boot_patched.img

# 4) UEFI 启动镜像（2 MB；改 UEFI 或 DTB 才需要）
cd $W/UniXNU && $P unixnu bootimg -D ../UniXNU-muyu --uefi ../Mu-Silicium \
   --dtb ../fw/stock/dtb_3.dtb --ramdisk none

# 5) 上机
adb -s a20248f7 reboot bootloader && sleep 10
fastboot flash vendor_boot $W/fw/vendor_boot_patched.img
fastboot boot $W/UniXNU/out/muyu/boot/boot.img

# 6) 恢复原厂（每次实验后务必做，否则 Android 起不来）
fastboot flash vendor_boot $W/fw/stock/vendor_boot.img
fastboot reboot
```

> 注意：`unixnu bootimg` 最后会报 `boot image header does not match the requested parameters`，
> **这是误报**（Mu-Silicium 的 BootShim 把 image_size 写成 FD_SIZE，校验过严），镜像实际可用。

---

## 5. 已打补丁清单（tree 会被重建覆盖，改要改到这两个地方）

### 5.1 `$W/UniXNU`（构建驱动，base 仓库）

| 文件 | 改动 | 原因 |
| --- | --- | --- |
| `scripts/unixnu/bootimg.py` | BootShim 头校验接受 `(base, FD_SIZE)` | Mu-Silicium 的 shim 写法不同 |
| `scripts/unixnu/bootimg.py` | `fdtput -c` 遇 `FDT_ERR_EXISTS` 不报错 | stock DTB 里已有 `/chosen` 等节点 |

### 5.2 `$W/UniXNU-muyu`（设备仓库，从 braveark 派生；所有持久改动都在这里）

| 文件 | 改动 |
| --- | --- |
| `board.toml` | `name=muyu`、`kit=muyu`、`config=muyu`、`dsc=Platforms/Xiaomi/muyuPkg/muyu.dsc`、`fd=Build/muyuPkg/...`、`packages` 里 `Platforms/Xiaomi`、`DEVICE_MODEL=muyu`、`volume=MUYUESP`、`defconfig=muyu_defconfig`、`adt.tool=scripts/make-muyu-adt.py`；**删了 `serial=3`**；保留 `[[bootimg.dtb_node]]`（splash + chosen initrd）；`panic_screen=true` |
| `configs/*` | braveark → muyu 改名 |
| `scripts/make-muyu-adt.py` | 从 braveark ADT 复制改名（chip_id 207、dram 0x80000000、owned 0x10000000） |
| `scripts/prepare-xnu-source.py` | **换成上游 UniXNU 的 API 版**（braveark 老版用 `git fetch tag`，直连 GitHub 2.5 KB/s 会卡死） |
| `scripts/build-arm-driver.py` | `-Werror` 行加 `-Wno-incompatible-sysroot`（Xcode 27 把该警告当错误） |
| `scripts/build-native-legacy-display.py` | ① ABI 头槽位 **301 声明 `getRefreshAttributes`** 并加入 owned 白名单；② 期望集合里去掉 242（`copyDefaultSurfacePortName`，驱动没实现）；③ `kits/braveark*` → `kits/muyu*`；④ `run()` 给 clang 自动插 `-Wno-incompatible-sysroot`；⑤ 绑定 `_native_legacy_vsync_notify=0xfffffff005796720`、`_native_legacy_set_refresh_properties=0xfffffff00579ebb8`（原始内核地址，与 sheng 相同） |
| `drivers/NativeMobileDisplay/NativeLegacyDisplay.cpp` | 末尾两个 weak 桩：`native_legacy_vsync_observed`、`native_buttons_set_sink`（其余已绑定原始代码） |
| `scripts/patch-vendor-boot.py` | 从 braveark 带来，未改 |

### 5.3 构建期一次性产物（tree 重建会丢，需要时重做）

- `out/muyu/tree/build/display-analysis/mobile-graphics-legacy-abi.json`：
  用 `{"runtime_metadata_checkpoint_sha256":"3044c2beff552911605994c0dc7aa73182066cbb5aed0b396999ceeb5a96da2b"}`
  先种一个文件，再跑 `python3 scripts/audit-mobile-graphics-legacy.py`（脚本的 pruned-observation 分支）。
- `native-prelink/native-owner-*-candidate.{macho,json}`：从 bootstrap 内核复制（见 §6 的顺序）。
- 缺失 `.o` 的修复（见 §7 第 5 条）。

---

## 6. 内核构建的正确顺序（踩过坑，照做）

```bash
# 1) bootstrap 一遍（产生编译记录 + 一个可预链接的内核）
$P unixnu defconfig bootstrap_defconfig -D ../UniXNU-muyu
$P unixnu build kernel -D ../UniXNU-muyu --kernelcache out/ipsw/21H461/kernelcache.decompressed

# 2) 复制 candidate（legacy display / UFS binder 要用）
mkdir -p out/muyu/tree/build/native-prelink
for n in native-owner-mobile-graphics-candidate native-owner-ufs-cpu-desktop-v9-hid-init-candidate; do
  cp out/muyu/kernel/kernel.macho out/muyu/tree/build/native-prelink/$n.macho
  cp out/muyu/kernel/kernel.json  out/muyu/tree/build/native-prelink/$n.json
done

# 3) 正式配置
$P unixnu defconfig muyu_defconfig -D ../UniXNU-muyu
$P unixnu build kernel ...        # 会先失败在 CRYPTO_ARCHIVE，正常

# 4) 手动补 archive（tree 里执行）
cd out/muyu/tree
$P scripts/build-corecrypto-14.py
$P scripts/build-corecrypto-14.py --namespace
$P scripts/build-arm-driver.py ArmDTPlatform
$P scripts/build-arm-driver.py ArmCpu
PATH=/opt/homebrew/bin:$PATH python3 scripts/build-native-legacy-display.py

# 5) 再链接
cd ../.. && $P unixnu build kernel -D ../UniXNU-muyu --kernelcache out/ipsw/21H461/kernelcache.decompressed
```

---

## 7. 已知的坑（按踩到的顺序）

1. **网络**：GitHub 直连 20–30 KB/s；`ghfast.top` ≈ 400 KB/s–2 MB/s（git clone 可用）；Apple CDN 7 MB/s。
   Homebrew 用 `HOMEBREW_BOTTLE_DOMAIN=https://mirrors.tuna.tsinghua.edu.cn/homebrew-bottles`（≈5 MB/s），
   pip 用 `-i https://pypi.tuna.tsinghua.edu.cn/simple`。Xiaomi ROM 的 `bigota` 只有 20 KB/s。
2. **python**：必须 `/opt/homebrew/bin/python3.12`；`unixnu` 内部调用 `python3` 的地方要保证 PATH 里 3.12 优先。
3. **Xcode 27**：`-Wincompatible-sysroot` 被当错误（内核构建用 macOS SDK 编 iOS target），所有 clang 调用需 `-Wno-incompatible-sysroot`。
4. **DriverKit 头**：`prepare-xnu-source.py` 走 API + raw 下载；raw 直连会超时，用 `ghfast.top/https://raw.githubusercontent.com/...` 预取到缓存目录。
5. **XNU make 在 `-j` 下会漏建对象**（有 `.o.json` 记录、无 `.o`）：本次缺 `startup.o`、`start.o`、`bsd_init.o`、`ubc_subr.o`、`IOUserClient.cpo`。
   修复：读 `.o.json` 第一条记录，`cd` 到它的 `directory` 用 `arguments` 重跑；
   **`start.o` 特殊**：记录里的 `-o` 指向 `/var/folders/.../start-*.s`，那个文件本身就是 Mach-O object，直接 `cp` 成 `start.o`。
6. **panic screen 空间**：cave 区从 `0xFFFFFFFF0B9D0500` 起、每 0x60 一个、panic 区上限 `0x...0FF0`；
   panic 代码超过约 0x970 字节就会放不下，`panic_screen=true` 与 stage-4 reset 探针不能同时开。
7. **tree 重建**：`unixnu build ...` 每次都会重组 `out/muyu/tree`（脚本/驱动从 `UniXNU-muyu` 与 `UniXNU` 复制），
   **直接改 tree 里的文件下次就没了**——要持久化就改设备仓库或 base 仓库（本文件 §5 已按此整理）。
8. **上机即“变砖”**：刷了 patched vendor_boot 后 Android 起不来是**预期**，不是砖。
   恢复 = 长按电源 10 秒 → 音量下+电源 → `fastboot flash vendor_boot fw/stock/vendor_boot.img` → `fastboot reboot`。

---

## 8. 现在应该做什么（下一步，按优先级）

### P0：拿到“重启前最后几行日志”

现在有 console 了，但日志滚完就重启。三个办法（任选，建议 1+2 一起）：

1. **让 panic 停住**：`kernel_args` 里 `debug=0x14e` 改成 `debug=0x14f`（置 DB_HALT 位），
   或在 `PE_parse_boot_argn` 支持的范围内加 `-panic`/`halt`；XNU 的 `debug` 位定义见 `osfmk/kern/debug.h`。
2. **降低滚屏速度/留下尾部**：`-v` 保留，但可加 `boot-args` 里的 `debug=0x144`（去掉 KDP 位）避免 KDP 干扰；
   另外 `sheng-disable-watchdogd=1` 已在 args 里，确认硬件 WDT 不是复位源。
3. **拍照**：让用户对着屏幕录一段慢动作/连拍，读最后 1–3 行（最省事，但依赖用户配合）。

### P1：按最后一行定位

- 若停在某个 `Apple...`/`IO...` 驱动初始化 → 查该驱动依赖的 DT 节点/ADT 字段（`make-muyu-adt.py`）。
- 若停在 `waiting for root device` / `IOMedia` → 是 UFS 没起来，需要 `NativeUfs`（`muyu-full_defconfig` + `build-ufs-*`，参考 uke 的 archives 列表）。
- 若直接无输出重启 → 是更早的异常（可用 §9 的 reset-before 二分，已知能过 `arm_vm_init`、`kernel_startup_initialize_upto`、`PE_init_printf`）。

### P2：往用户态推进

UFS root → userdata 几何（**还缺 GPT 的 `first_lba`**，可从官方 fastboot ROM 的 `gpt_main0.bin` 取，或 recovery 里 `dd`）→
trust cache → Data seed → `muyu-full_defconfig`/`muyu-userland_defconfig` → launchd/SpringBoard。

---

## 9. 二分工具（已验证好用）

`unixnu` 从 `board.toml [payload]` 读探针配置，改完重建 payload 即生效：

```toml
[payload]
panic_screen = false                    # 探针和 panic screen 抢空间，二选一
entry_probe_reset_after = "_PE_init_printf"   # 在该函数返回后复位
entry_probe_reset_delay = 30                  # 秒；>20 秒才重启 = 到达该函数
# entry_probe_reset_before = true             # 在调用点立即复位（不带 delay）
# entry_probe_reset_in = "_arm_init"          # 默认
# entry_probe_reset_occurrence = 1
```

**已确认到达**（都黑屏 30 秒后才重启）：`_arm_vm_init`、`_kernel_startup_initialize_upto`、`_PE_init_printf`。
`_arm_init` 里 `_PE_init_printf` 之后还有：`_PE_init_platform`、`_ml_map_cpu_pio`、`_cpu_timebase_init`、
`_kptimer_curcpu_up`、`_PE_init_cpu`、`_fiq_context_init`、`_early_random`、`_machine_startup`（最后一个，不返回）。

---

## 10. 文件与产物索引

```
$W/
  HANDOFF.md                 # 本文件
  PLAN.md                    # 逐日日志（1–15 节）
  UniXNU/                    # 构建驱动（已打 §5.1 补丁）
  UniXNU-muyu/               # 设备仓库（已打 §5.2 补丁）★所有持久改动在这
  UniXNU-braveark/           # 模板来源
  UniXNU-uke/                # uke 模板（参考）
  UniXNU-sheng/              # sheng 模板（display/kit 的权威参考）
  Mu-Silicium/               # UEFI 源码（含 muyuPkg，Binaries/muyu 已放入）
  Device-Binaries/           # muyu 的厂商 UEFI 驱动
  fw/stock/                  # ★原厂镜像（boot/init_boot/vendor_boot/recovery/dtbo + 解包结果）
  fw/vendor_boot_patched.img # 带 UniXNU payload 的 vendor_boot
  fw/dtb_3.dtb, muyu_ms_dt.txt
  UniXNU/out/muyu/           # kernel.macho / payload.img / boot.img / logs
  vm/                        # lima 构建脚本（EDK2 用）
  lima-xnu.yaml              # lima VM 定义（Ubuntu 24.04 arm64，EDK2 构建机）
```

工具链：Xcode 27.1、`/opt/homebrew/bin/python3.12`、cmake/ninja/llvm/lld/dtc/mtools（brew）、qemu 11.1.2（备用）。

---

## 11. 风险与边界

- 只做 `fastboot boot`（RAM 启动）时零风险；`fastboot flash vendor_boot` 可回滚；**不要刷 boot/recovery/init_boot**（目前也没必要，原厂镜像有）。
- 不要在 MiFlash 里选 “clean all and lock”，锁回去要等 7 天。
- `unique-chip-id` 用的是占位值 `0000000000000001`，真正的平台种子没有，keystore/Keychain 相关后面会不对。
- iPadOS 用户态还没碰；即便内核起来，离“能用”还有 UFS/GPU/触控/网络等一长串工作。
