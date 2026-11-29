# FAILURES.md — 症状 → 根因 → 出处

**给别人（和别人的 AI）用：遇到一条报错，先在这里 grep 一遍再动手。**
每条都带出处；标 ✅ 的是设备实测过的，标 ⚠️ 的是推理但有多条旁证。

> 反着用也成立：动手改任何东西之前，先看这张表里有没有「已经排除」的假设。

---

## 0. 启动早期（内核还没到用户态）

| 症状（可 grep 的原文） | 根因 | 处理 | 出处 |
| --- | --- | --- | --- |
| `offline scratch Data mount failed: 2` | payload 里没有 `scratch-data.img`：**构建时漏了 `--data-ramdisk`**。🎯 **第三方复现最常栽在这里** | 重打包，必须带种子：`--data-ramdisk fw/data-seed.img` | ✅ `HANDOFF-2026-11-06-EVENING.md` §2 (u30/u33)；`docs/history/` 与 `AGENTS.md` §3 |
| `offline scratch Data mount failed: 2` 但种子**确实带了** | 种子卷的 **UUID 与 `CONFIG_XNU_OWNER_DATA_VOLUME_UUID` 不一致**（内核按 UUID 找卷） | `scripts/unpack-data-seed.py` 解开种子看 UUID；与 `configs/*_defconfig` 里的值对齐 | ✅ EVENING §2（`58B481F8-…` vs uke 的 `292E72B9-…`） |
| `offline scratch Data mount failed: 16` | **EBUSY**：同一个卷已经挂在别处 | 只在 bring-up 阶段容忍「已挂在别处」，后续再补 `/private/var` | ⚠️ `docs/IPADOS27-MIGRATION.md` §2362–2374 |
| `UFS ROOT FAILURE: root window preparation failed` / `published=0` | NativeUfs 是 `--unverified` 构建，但没传 `native-ufs-allow-unverified=1` | 加该启动参数 | ✅ `NEXT-PROMPT.md`（17 线归档）不重复试表 |
| `… owner SystemOS mount failed: 80` | **EAUTH**，来自 `native_owner_publish_boot_manifest()`：loader 的身份是**合成**的，与内核按窗口摘要推导出的永不相等 | 让 `/chosen` 的 boot-manifest-hash 与卷摘要一致（或走 `boot_manifest_hash` 配置项） | ✅ EVENING §2 (u25–u30) |
| 扫描 UEFI 内存映射找 payload 时**整机挂死/复位** | 映射里有假的 `EfiConventionalMemory`，一读就打挂 SPMI 总线 | **不要扫内存映射**；从 UFS 的 `vendor_boot` 分区按 `VNDRBOOT` 魔数读 | ✅ `NEXT-PROMPT.md`（17 线）§已打通表 |
| `PC=0 instruction abort` / 复位在 `DarwinMark(6)` 附近 | **`ExitBootServices` 之后又调了启动服务**（`gBS->LocateProtocol()`） | EBS 之后只允许 `DarwinEnter`（纯汇编）和 `CpuDeadLoop` | ✅ 同上 |
| BDS 总是去引导 Android 然后复位 | `MsBootOptionsLibRegisterDefaultBootOptions()` 在 BeforeConsole 把 Internal Storage/USB/PXE 插到了 BootOrder 前面 | BDS 里**直接** `EfiBootManagerBoot("UniXNU")` | ✅ 同上 |
| `pthread_shims.c:318` panic | 没开 pthread 支持 | `CONFIG_XNU_SOURCE_PTHREAD=y` + archives 加 `build-libpthread-kernel.py` | ✅ 同上 |
| `AMFI: No PMGR??` | 没有 PMGR 服务 | `CONFIG_XNU_SHENG_PMGR=y` + archives 加 `build-sheng-platform-power.py`，并把原始 kernelcache 放到 `tree/.cache/firmware/kernelcache.macho/…` | ✅ 同上 |
| UFS 读写出错 / SMMU 报错 | 固件 UFSDxe 留下的 SMMU mapping 冲突 | `native-ufs-smmu-takeover=1` | ✅ 同上 |
| `launchd` 起来后**自动重启**，屏上无 panic | 早期（10-26）未解；`braveark-hold-reboot=1` 拦不住 | 见 `docs/SCREEN-ONLY.md`（面板是唯一通道） | ✅ `NEXT-PROMPT.md`（17 线）§当前卡点 |

## 1. 用户态：launchd / keybag / PreBoard

| 症状 | 根因 | 处理 | 出处 |
| --- | --- | --- | --- |
| 屏上一句 **“Swipe up to upgrade”**，怎么点都没用 | 这句是 **PreBoard.app 的 `PREBOARD_SWIPE_FOR_UPGRADE`**（在 `PreBoard.loctable` 里），它在做 **data recovery / upgrade** | 先看下一条（AKS）；不是改偏好能解决的 | ✅ `docs/history/HANDOFF-2026-10-26.md` §3 |
| PreBoard 反复要密码、输什么都 shake | **内核没有发布 AppleKeyStore（AKS）**，`libaks` 只能当成"设备有密码" | `sheng-aks=1` + `sheng-aks-sls=3`，并放宽 `KeyStoreProbe.cpp` 的 `ephemeral-storage` 门 | ✅ `HANDOFF-2026-10-27.md` §1.1 |
| AKS 三道门 | ① `offline-key-events=1` ② `/chosen` 的 `ephemeral-storage == 1` ③ `sheng-aks=1` | 我们当时 ① 有、② 是 persistent 不满足、③ 从没传过 | ✅ 同上 |
| `MKB_INIT: No system keybag loaded.` 之后**没有** `FATAL KEYBAG ERROR` | 这是**期望**的行为：走的是 no-system-keybag 的 allow-list 路径 | 不用修；看到它有 allow-list 标志就是对的 | ✅ `UniXNU/scripts/probe-keybag-bypass.py` |
| `unexpected SIGKILL of launchd with reason -- namespace 9 code 0x8` | **MAC 策略拒绝 exec**：载荷没带 trust cache | `--owner-trust-cache` 传**裸 bundle**（IPSW 的 `.trustcache` 是 IM4P/DER，要用 `tools/unwrap-im4p-trustcache.py` 拆封） | ✅ EVENING §2 (u37) |
| 进程启动后**卡死**、屏上停在 `MUYU DATA HB t=… n=2 ld=-` | **launchd 从未 exec**。正常机器 t=94 时 `procs=2` 是正常的、t=324 到 `procs=206`；`n` 一直不涨才是问题 | 见上两条（trust cache / 种子 / UUID） | ✅ 实测读数（WorkBuddy 会话交叉验证） |
| SpringBoard ⇄ chronod 的 **AB-BA 互等**、`contextstored` fan-out | 用户态同步 XPC 成环 | `sheng-lite=1` 禁掉 21 个 job（见 `package/BootWatchdogPolicy.c`）；单项用 `sheng-lite-mask=` | ⚠️ `gpu/GPU-HANDOFF-reconstructed.md` fix265/266 |

## 2. 27 线（24A446）专有

| 症状 | 根因 | 处理 | 出处 |
| --- | --- | --- | --- |
| 共享缓存签名为 **EBADEXEC 85** | 缓存按 **16 KiB 页**签名，内核 4 KiB | `CONFIG_XNU_NATIVE_CS_HASH_CACHE=y` | ✅ `HANDOFF-2026-11-07.md` §2 |
| `fileset: original component called an unmapped kernel function from 0xfffffff00aa7bd74` | prelink 把某站点绑到了 panic stub：**原始 kext 调了本内核没有的函数** | 用 `stub_sites` 报告定位该站点，补实现或改绑 | ✅ EVENING §1 |
| `launchd` SIGSEGV，`esr=0x92000004`，`namespace 2 subcode 0xb` | **dyld 不提交 slide** → 缓存页 threaded pointer 未 rebase → 跳未映射区 | u83：在 `map_with_linking_np()` 与 `shared_region_map_and_slide_2_np()` 各加计数器 | ✅ `HANDOFF-2026-11-07.md` §3/§4 |
| SystemOS 二次挂载 `EBUSY`（`graft=16`） | APFS 不允许同卷二次挂载 | 用 Data + bindfs + mkdir + bind 造 `/System/Cryptexes/OS` | ✅ 11-07 §5 |
| 面板上**看不到** exec 路径的 `printf` | 面板会丢弃该路径输出 | 诊断塞进 panic 文本，或在 panic 前打印 | ✅ 11-07 §7 |

## 3. 显示 / GPU

| 症状 | 根因 | 处理 | 出处 |
| --- | --- | --- | --- |
| 整个 UI 按 **1 Hz** 走（`sw=60`/分钟） | 没设 `sheng-vsync`：swap 等待 1 s 超时 | `sheng-vsync=60` | ✅ `board.toml` 注释 |
| SpringBoard `45086 wakes / 37 s` 超限 | 无 Metal 客户端时 SpringBoard 走**软件光栅化** | 保留 `sheng-gpu-metal=1`，只把拷贝留在 CPU | ✅ `gpu/GPU-DEBUG-INDEX.md` fix15 |
| `CP_ALWAYS_ON_COUNTER` 始终 `d=0` | `0x1e`（`HFI_H2F_MSG_GX_BW_PERF_VOTE`）能让 `CFG_GDSCR.POWER_UP_COMPLETE` 置位，但 CP 仍不跑：**瓶颈在 `gen7_start` 的 42 条寄存器硬初始化** + 拿不到的 DT `multi_write` reglist | 见 `docs/GPU-GEN7-START-REGLIST.md`、`docs/GPU-PROBE-RUNBOOK.md` | ✅ `HANDOFF-2026-11-01.md` §1 |
| `gpu_cc_gx_gdsc` 打不开 | 它的父轨是 **RPMh ARC voter**（`gfx.lvl`→`mxc.lvl`），iOS 侧没有 CPU 投票路径 | `MuyuRpmhRsc`（CPU 直接向 ARC 写） | ✅ `HANDOFF-2026-10-31.md` §1 |
| 帧内容全 0 / canary 64/64 全活 | GPU 一个字节都没写；**SMMU 只路由了一条 StreamID** | 见 GPU 索引 fix102–fix157 | ⚠️ `gpu/GPU-DEBUG-INDEX.md` |
| 第 N 次提交**永久不 retire**、hangCheck 看不出来 | 提交环卡住但挂死检测是盲的 | 见 fix239 的 `MUYU FW wait/to/fence/obs/sub/done` 探针 | ⚠️ 同上 fix239 |

## 4. 触摸

| 症状 | 根因 | 处理 | 出处 |
| --- | --- | --- | --- |
| 探针全 0 / 控制器完全不应答 | `setSpiPins()` **从未被调用**（两个自家 bug 之一） | 修调用点 | ✅ `docs/history/HANDOFF-2026-10-25-TOUCH3.md` §2.1 |
| 打到第 24 行以后**什么都不打印** | `row()` 满 24 行后连 `IOLog` 也停了（第二个自家 bug） | 修打印循环 | ✅ 同上 §2.2 |
| GENI 写不进去 / 总线错误 | 这个 SE 的 **FIFO 接口是关的，必须走 DMA**；且 SE 的 AHB 时钟在交接后是关的 | 走 DMA 链路；先投票 qup AHB 时钟 | ✅ `docs/TOUCH-PORT.md`、`HANDOFF-2026-10-25-TOUCH.md` §1.4 |
| 开中断后**面板停止推进帧计数** | 中断路径有问题 | 保持轮询；`muyu-touch-irq=1` 不要开 | ✅ `board.toml` 注释 |
| `nvt_identify` 返回 -19（ID 不匹配） | 还没读到正确的 MISO / 控制器未被正确选中 | 见 `docs/TOUCH-PORT.md` §下一步 | ⚠️ `gpu/…`/TOUCH-PORT |

## 4.5 日志怎么拿（**首要观测手段**；拍屏只补转瞬即逝的东西，见 `docs/OBSERVABILITY.md`）

| 场景 | 做法 | 出处 |
| --- | --- | --- |
| 想知道内核崩在哪、又不想守屏 | `tools/muyu-autoloop.sh <img>` —— 刷→等自动复位→恢复 stock→recovery 拉 32 MiB→解码 | `docs/AUTOLOOP.md` §1 |
| 设备挂死、看门狗没咬 | `tools/muyu-collect.sh TAG 1800 &` 然后人去按电源键 | 同上 §2 |
| 拉回来的窗口大小不是 33554432 B | userdata 布局变了 → 核对 `[userdata]` 几何，别先分析 | 同上 §3 |
| 只有面板、没有别的通道 | `docs/SCREEN-ONLY.md`；USB CDC / DDR ramoops / UFS reader 三条已放弃 | `docs/ABANDONED-CHANNELS.md` |

## 5. 工具链 / 刷机

| 症状 | 根因 | 处理 | 出处 |
| --- | --- | --- | --- |
| `Sending sparse 'userdata' 1/1 (0 KB)`，等于没写 | 大镜像由 fastboot 自己 re-sparse，这条路在 muyu ABL 上是坏的 | 预转：`tools/img2simg.py` | ✅ `NEXT-PROMPT.md`（17 线） |
| `fastboot getvar` 之后所有 fastboot 命令挂起 | `getvar` 接了 `head`/`grep -m1` → **SIGPIPE 让设备端 fastboot 服务卡死** | 先 `> /tmp/fb.txt 2>&1` 再 grep | ✅ `docs/history/AGENTS.md` §5.1 |
| 把 vendor_boot 做小了（< 48 MiB）之后设备失联 | 缩小 vendor ramdisk 会直接拉不起来 | **保持 ≈61.8 MiB**；脚本会拦 | ✅ 同上 §5.10 |
| 刷了原厂安卓后 iPadOS 起不来，报 `Failed to mount root device @IOKitBSDInit.cpp:984` | `userdata` 被原厂格式化，iPadOS 根没了 | 先 `fastboot flash userdata userdata-root.sparse`（8.9 GB） | ✅ 同上 §5.11 |
| 设备在 UI 里点「抹掉」后卡死 | `com.apple.mobile.obliteration` 已被 `sheng-lite=1` 停掉 | 不要点；要干净重刷就直接刷 userdata | ✅ 同上 §5.2 |
| `fastboot oem help` 之后 ABL 卡死 | 这条命令会挂住 ABL | 不要用；只能长按电源重启 | ✅ 11-25 实测（`HANDOFF-2026-10-25.md`） |

---

## 6. 已经排除、不要再试的假设

| 假设 | 为什么排除 | 出处 |
| --- | --- | --- |
| 硬件看门狗导致复位 | `wdt=-1` 后仍复位；`braveark-hold-reboot` 从未生效 | `HANDOFF-2026-10-27.md` §1.4 |
| pram 日志跨复位 | `magic=0 bytes=0`，DRAM 不保留 | 同上 |
| 改偏好绕过 PreBoard | 5 轮（minmig/ephemeral/reset=1/reset=2/lite）全失败 | `HANDOFF-2026-10-26-MIGRATION-REVIEW.md` §2 |
| 搜字符串 "Swipe up to upgrade" 定位二进制 | 死路（文案在 loctable 里，行为由 keybag 状态驱动） | 同上 §2.4 |
| OS 窗口头部 64 B 全 0 ⇒ 不是 GPT+APFS | 误判，实际能正常挂载 | 同上 §2.2 |
| owned window 大小影响结果 | 1/2/3/4.75 GiB 都同样掉锁屏 | 见 `SYNTHESIS-2026-11-29.md` |
| 禁 `liveactivitiesd` / `LiveActivities` / 4 个 job 能救显示 | 全部无效 | 同上 |
| swap 校验器拒绝 surface | 一次拒绝都没有（`MUYU SWAP REJECT` 未触发） | 同上 |
| 27 线 userdata 没刷好 / union 没生效 | 哈希与 IPSW 一致；`cx=0,0,0,0` 四级全通 | `HANDOFF-2026-11-07.md` §5 |
| addrDiv 该用 16 KiB 页内偏移 | u78 改过导致认证失败，已回退 | 同上 |
| Windows 侧 USB CDC / DDR ramoops / UFS reader 取日志 | 三条都试到底，已放弃 | `docs/ABANDONED-CHANNELS.md` |
