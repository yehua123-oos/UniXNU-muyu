# OPERATIONS —— 操作性资料的唯一权威

**规则：凡是"照着敲"的东西（路径、命令、顺序、判据），以本文件为准。**
其他文档（`STATE.md` / `FAILURES.md` / `REPRODUCE.md` / `docs/AUTOLOOP.md` / `AGENTS.md` §3）
在冲突时都指向这里，不各写一套。

> 之所以单独立这份：2026-11-29 核对时发现同一件产物在 `REPRODUCE.md` 与 `AGENTS.md` 里
> **有两个不同文件名**（种子、base、trust cache 各一处），照任一份敲都会对不上另一份。

---

## 1. 工作目录与产物路径（唯一命名）

```
$W = ~/pad7pro-xnu            # 或你 clone 出来的等价目录
$W/fw/data-seed.img           ← Data 种子（.dbr 与 .img 等价，二选一，不要两份混用）
$W/fw/vendor_boot_base_96m.img ← patch 的基底（96 MiB；header/DTB 为原厂；lite 镜像也合格）
$W/fw/trust-<osver>/*.bundle  ← owner trust cache，**裸 bundle**（如 fw/trust-24A446/*.bundle）
$W/fw/stock/vendor_boot.img   ← 原厂，仅用于恢复/充电
$W/fw/userdata-backup/userdata-root.sparse   ← iPadOS 根，唯一副本
$W/UniXNU/out/muyu/...        ← 构建产物
$W/logs/<TAG>-logs/muyu-*/msgbuf.txt         ← 解码后的单轮日志
```

**别名（历史文档里出现过，都指向同一物）**

| 历史写法 | 等同 |
| --- | --- |
| `fw/data-seed/muyu-data-200g.dbr` | `fw/data-seed.img` |
| `fw/owner-data-32.dbr` | 小种子，仅 17 线早期实验用 |
| `fw/vendor_boot_lite.img` | `fw/vendor_boot_base_96m.img` 的一种（验证可用） |
| `/tmp/muyu-static-system.bundle` | `fw/trust-21H461/*.bundle` 的临时副本 |

> `tools/muyu-preflight.sh` 同时接受上述别名，所以旧文档照敲不会直接失败；
> 但**新写法一律用左列**。

## 2. 三条不可省的参数

| 参数 | 省了会怎样 |
| --- | --- |
| `--data-ramdisk $W/fw/data-seed.img` | `offline scratch Data mount failed: 2`，到不了用户态 |
| `--owner-trust-cache $W/fw/trust-<ver>/*.bundle` | launchd 被 MAC 策略 SIGKILL（`namespace 9 code 0x8`） |
| `--unique-chip-id 0000000000000001` | ADT 的芯片身份与内核预期不一致 |

## 3. 命令（按线分）

> **2026-11-29 起，默认配置是 17 线（21H461）。** 27 线的配置保留在 `board.27.toml`，
> 用它时要显式 `cp board.27.toml board.toml` 并换回 27 线的 `unixnu.lock`。

### 3.1 内核

```bash
cd $W/UniXNU
# 17 线（21H461）
$P unixnu build kernel -D ../UniXNU-muyu \
   --kernelcache out/ipsw/21H461/kernelcache.decompressed
# 27 线（24A446）—— 见 ISSUE-1，命令尚未在本仓固化
```

`$P = /opt/homebrew/bin/python3.12`，`PATH` 需含 `/opt/homebrew/bin`。

### 3.2 payload + vendor_boot

```bash
$P unixnu build payload -D ../UniXNU-muyu \
   --kernel out/muyu/kernel/kernel.macho \
   --unique-chip-id 0000000000000001 \
   --owner-trust-cache $W/fw/trust-21H461/<你的>.bundle \
   --data-ramdisk $W/fw/data-seed.img

$P ../UniXNU-muyu/scripts/patch-vendor-boot.py \
   --base $W/fw/vendor_boot_base_96m.img \
   --payload out/muyu/payload/payload.img \
   --output $W/fw/vendor_boot_<用途>.img
```

### 3.3 上机（只用脚本）

```bash
$W/tools/muyu-preflight.sh                 # 四项自检，不过就别刷
$W/tools/muyu-flash-mode.sh status
$W/tools/muyu-flash-mode.sh xnu $W/fw/vendor_boot_<用途>.img
$W/tools/muyu-collect.sh <TAG> 1800 &      # 需要人按电源键时
```

### 3.4 观测（首要手段）

```bash
$W/tools/muyu-autoloop.sh $W/fw/vendor_boot_<用途>.img     # 刷→等自复位→恢复→拉 32 MiB→解码
$W/tools/muyu-round-report.py $W/logs/<TAG>-logs/muyu-*/msgbuf.txt
```

判据见 `docs/OBSERVABILITY.md`；**不要**用拍屏代替（拍屏只补 `MUYU COLD` 8 行、panic 大字等转瞬即逝项）。

## 4. 顺序（不要跳）

```
preflight → flash(base 已对) → boot → 观测(闭环) → 判读(round-report) → 记台账
```

`patch-vendor-boot.py` **只从 base 取** header / DTB / fragment 表 / bootconfig ——
真正的内核参数来自 payload 里的 ADT，所以改 boot-arg 只重建 payload（约 1 分钟）。

## 5. 硬约束

| 约束 | 值 | 违反后果 |
| --- | --- | --- |
| cmdline 上限 | **1000 B**（`scripts/unixnu/payload.py` 硬限） | 超出被截断，后面的参数静默丢失 |
| vendor_boot 大小 | **≥48 MiB**，可用镜像 ≈61.8 MiB | 失联，需全量线刷 |
| 日志窗口 | `dd if=/dev/block/sda32 bs=4096 skip=58980347 count=8192`，**必须 33,554,432 B** | 大小不符 = userdata 几何变了 |
| 种子卷 UUID | 必须等于 `CONFIG_XNU_OWNER_DATA_VOLUME_UUID` | `offline scratch Data mount failed: 2` |
| `[userdata]` LBA | 必须来自**本机** live GPT | 写到别人的块上 |

## 6. 未固化项（已知缺口，别假装有）

| # | 缺口 | 影响 |
| --- | --- | --- |
| ISSUE-1 | **17 线补丁层不完整**：5 个补丁在 XNU 10063 上打不上（4 个上下文过期 + 1 个文件截断），已移入 `patches/xnu/wip/stale-2026-11-29/` | 编到 owner-root 断言处就停；重基这 5 个补丁才能完整复现历史镜像 |
| ISSUE-1b | **27 线（24A446）的构建需要 OS/SystemOS 两个 dmg**，本仓无此输入（只有 trustcache），要么下载要么外带 | 27 线当前编不了 |
| ISSUE-1i | **`python3` 必须是 3.11+**：macOS 自带 `/usr/bin/python3` 是 3.9，归档脚本（如 `audit-mobile-graphics-legacy.py`）在 3.9 下静默失败（`raise SystemExit`） | `ln -s /opt/homebrew/bin/python3.12 /opt/homebrew/bin/python3` 即可；CI 用 `setup-python` 所以没暴露 |
| ISSUE-1j | 图形审计要一个**已被裁剪的检查点载体** `build/display-analysis/mobile-graphics-legacy-abi.json`，内容只有 `{"runtime_metadata_checkpoint_sha256": <脚本里的 RUNTIME_SHA>}`。缺失时报 `Recorded runtime observation hash` 并 exit 1 | 按脚本注释"只保留哈希"重建该文件即可 |
| ISSUE-1k | 显示组件编译链最后的失败**与显示无关**：`kits/muyu/MuyuGpuPowerProbe.cpp` 用了框架 `AdrenoHfiStartupConfig` 里不存在的字段（`perf_table_v2`、`gmu_dcvs_enable`、`gmu_dcvs_level`、`gmu_dcvs_repeat`） | `kits/muyu` 与当前 `kits/AdrenoFirmware` 版本不匹配；不影响 `NativeLegacyDisplay.cpp` 已编译成功 |
| ISSUE-1m | **半浮点嫁接在当前镜像里测不到**：`fw/vendor_boot_halffloat.img` 没有 GPU 路径（`CONFIG_XNU_NATIVE_ADRENO` 关、board 无 `gpu-*` 参数、无 `NativeAdrenoMetal.bundle`、payload 走 `offline-legacy-gop` 的 CPU 合成）。而 `RGhA` 半浮点帧只在**有 Metal 设备渲染时**才出现 | 要验证它必须同时具备：Adreno 驱动 + GPU 启动参数 + `make-gpu-addon.py` 打出的插件 + 框架显示驱动的剩余部分（`dpu-scanout`/`vsync-fixed`/fences）。参数语义见官方 `UniXNU/LLM-Docs` 的 `m2v/GPU_BOOT_ARGS_REFERENCE.md`；停帧的候选根因（C2 三帧卡死）见 `docs/DISPLAY-PORT-2026-11-29.md` 附六 |
| ISSUE-1h | **缺 Apple 私有 SDK 头**：`bsd/net/necp_client.c` 要 `<CodeSignature/Entitlements.h>`，本机全盘没有（不在 xnu 源码、不在 `EXTERNAL_HEADERS`、不在 `libsecurity_codesigning` 开源仓的 121 个文件里），原来由被删掉的 `out/`（kernel SDK）提供 | 串行跑 bootstrap 到 `necp_client.o` 即失败；这是**首建**的硬缺件 |
| ISSUE-1g | ~~首次构建存在循环依赖~~ **已更正**：环可以用官方 CI 的顺序打破 —— `unixnu defconfig bootstrap_defconfig`（无 archive）先编出 `kernel.macho`，把它复制成 `build/native-prelink/` 与 `build/xnu-prelink/` 下的 `native-owner-mobile-graphics-candidate.{macho,json}`，再编目标配置。见 `.github/workflows/build-kernel.yml` 的 *Bootstrap kernel and prelinked candidate* 一步 | 已验证可用 |
| ISSUE-1f | **把框架钉到 17 线同年代（`7da8bb9`，2026-11-08）也没解决**：那个版本的 `unixnu build kernel` 没有 `--kernel-sdk`，脚本用 `SDKROOT=iphoneos` 直接找 Xcode SDK 里的 `usr/local/include/kernel` 与 `Kernel.framework/PrivateHeaders`，于是 `genassym.o` / `caches.o` / `copyio.o` 全线报错 | 需要由驱动的 SDK 接线（现代版走 fakeroot + `--kernel-sdk`）；era 版靠环境变量没生效 |
| ISSUE-1d | **17 线从零构建会逐个缺中间产物**：当前框架的归档顺序与 17 线 `board.toml` 的 `archives` 列表不一致（例：`build-native-aes-bindings.py` 找 `build/software-aes/NativeAES.o`，而 `build-arm-driver.py SoftwareAES` 写到 `build/native-aes/SoftwareAES.o`；`build-ufs-original-bindings.py` 又要 `build/native-prelink/…macho`，那是 prelink 阶段的产物） | 从零构建在 archive-09 附近停；要么逐个修路径，要么把框架钉到 17 线同年代的 commit |
| ISSUE-1e | `configs/muyu-compile-check_defconfig` 存在只为**编译检查**：它关掉 `OWNER_CACHE_MOUNT/STARTUP/DATA_MOUNT/UNION_SYSTEMOS`，绕开核心脚本要求的真实 verified-root 策略 | 产物**不可刷机**，仅用于验证代码能否编译 |
| ISSUE-1c | `xnu-work` 里 `bsd/sys/make_symbol_aliasing.sh` 找不到 `availability.pl`（stock Xcode SDK 不带），须回退到 `XNU_AVAILABILITY_PL` | 已在本机打过补丁，但 `xnu-work` 重建后会丢 |
| ISSUE-2 | 27 线是否也用同一个 32 MiB 窗口，没有记录 | 27 线的观测可能要退回拍屏 |
| ISSUE-3 | `muyu-collect-diag.sh` 需要的 `sheng-diag-export` 启动参数未在 `board.toml` 里固化 | 诊断导出要手工加参数 |
