# HANDOFF-17 —— Edit 片段补遗（重建稿里没有的 25 段）

> 📌 **历史存档**：这是当时的交接原文，不是现状。现状见 `STATE.md`；与其他文档冲突时以 `docs/CONSISTENCY-2026-11-29.md` 的裁定为准。


> 来源：`~/.workbuddy/traces/` 中对 `HANDOFF-17-GPU-AND-AUTOLOOP.md` 的 `Edit` 调用，
> 只保留 `old_string`/`new_string` 中**在 `HANDOFF-17-lines-recovered.md` 里搜不到**的片段（长度 ≥200 字符）。
> 这些是行号重建时缺的口子里的原文，按调用时间排列；**没有行号，无法精确定位**，只作补充阅读。

---

<!-- 片段 1/25 · 2026-11-17T05:44:20.898Z -->
卡点在闭源 CA 内部，现有全部手段（USTEXT、log.bin、frames.trace、内核探针）都看不到。要继续只能上**新的用户态观测维度**或实机交互：dyld interpose / fishhook 挂 CA 的 commit 决策点、os_log 重定向到可取出位置、或搞清前 3 帧由谁触发（PosterBoard/壁纸）及下一个触发源为何没来。**这不是加 GPU/显示探针能解决的。**

### 2.6 2026-11-17 新增：frame trace 落盘修复（新观测维度，已编译验证）

联网对比 UniXNU 官方主线（组织号 `github.com/UniXNU/UniXNU`，11-17 活跃），移植了两个**诊断**修复到 17 线真正被编译的驱动树
（`UniXNU/out/muyu/tree/drivers/AdrenoMetal` → symlink 到 `UniXNU/drivers/AdrenoMetal`，HEAD 854f99a）：

1. **`NativeBridgeMetalFrontend.mm` trace writer 加 `fsync`**（对应官方 `beeab71 fix(diag): keep the frame trace through a reset`）：
   原来 `write()` 后不 fsync；测试启动以 watchdog reset 结束（非正常关机），page cache 里的 `frames.trace` **全部丢失**。
   这就是 §2.5 说"frames.trace 看不到东西"的真相——不是没写，是没落盘。修复：每 8 轮 writer（~2 s）`fsync(fd)`。
2. **`NativeAdrenoMetalPlugin.mm` 加 Turnip 日志落文件**（对应官方 `83b66782 feat(diag): send Turnip's log to the system log and a file`）：
   `MESA_LOG=file,syslog` + `MESA_LOG_FILE=/private/var/tmp/NativeAdrenoMetal.trace/mesa-<prog>-<pid>.log`，
   无条件设置（muyu-17 cmdline 1011/1016 B 已满，不能靠 bootarg；`setenv(...,0)` 不覆盖外部显式值）。

**重要判断——官方 11-11 的 ring-switch 修复（`172f53f6`，改 `NativeAdrenoSubmit.cpp::hangCheck`）不对症 17 线，没有移植**：
它治的是"GPU job 卡在 ring0 被漏判为 hang、上层空等"；而 17 线 GPU 健康（fence 全追平、无 hang、3 帧真执行），
卡点是 **CA 自己不发第 4 帧 commit**（`-commit` 调用根本没产生）。硬套它会是又一次误判。

- 干净 patch：`UniXNU-muyu-17/device-fixes/17-diag-frame-trace-fsync.patch`（34 行，仅这两处，`git apply --check` 通过）。
- 编译验证：`python3 UniXNU/scripts/build-adreno-metal-plugin.py --target ios --no-replay` EXIT=0，
  新 bundle CDHash `038d76f6...`（旧 `5f5acc66...`），修复确实进了产物。
- **下一步（需刷机）**：用 `tools/build-gpu-fix.sh` 打一个新 tag 的镜像 → `muyu-autoloop.sh` 跑一轮 → watchdog reset 后
  从 recovery 拉 `/private/var/mobile/Library/Caches/com.apple.backboardd/m2v/frames.trace` 和
  `/private/var/tmp/NativeAdrenoMetal.trace/mesa-*.log` → 看第 4 帧为何没提交（CA 侧还是 Turnip 侧拒绝）。
  **尚未刷机**（设备在 recovery，等用户决定）。备份原件在 `/tmp/17-diag-backup/`。

---

<!-- 片段 2/25 · 2026-11-17T05:44:20.898Z -->
卡点在闭源 CA 内部，现有全部手段（USTEXT、log.bin、frames.trace、内核探针）都看不到。要继续只能上**新的用户态观测维度**或实机交互：dyld interpose / fishhook 挂 CA 的 commit 决策点、os_log 重定向到可取出位置、或搞清前 3 帧由谁触发（PosterBoard/壁纸）及下一个触发源为何没来。**这不是加 GPU/显示探针能解决的。**

---

<!-- 片段 3/25 · 2026-11-17T05:51:42.396Z -->
- 编译验证：`python3 UniXNU/scripts/build-adreno-metal-plugin.py --target ios --no-replay` EXIT=0，
  修复确实进了产物（bundle 内 `NativeAdrenoMetal` 含 4 处 MESA_LOG/trace 字符串、`libvulkan_freedreno.dylib` 含 5 处）。
  CDHash 每次签名有非确定性（translator hash 恒为 `624bab3918de`；trust bundle 随当次 CDHash 重签，链条自洽）——
  单测曾得 `038d76f6...`，最终 fix246 构建为 `0f98d2bc...`，都含修复。
- **新镜像已构建（2026-11-17 13:50，离线，未刷机）**：`tools/build-gpu-fix.sh fix246` EXIT=0。
  - `fw/vendor_boot_gpu_fix246.img` — 77,393,920 B，sha256 `3005413d9643cc954d4e7085e37f9d5c593eb9431d70cbbf29e79411d5163e8f`
  - `fw/gpuaddon-fix246.bin` — sha256 `d40c113679b5...`（= payload.json 的 gpu_addon_sha256，一致）
  - `fw/trust-21H461/owner-trust-17-fix246.bundle` — sha256 `0a5ce8bb5d95...`（= payload.json trust_cache_sha256，一致）
  - 基线沿用 fix245 的 `fw/vendor_boot_gpu_fix213-novn.img` + `sheng-tum=swCD`（实测 carrier=sw 裸 sw，与 fix245 一致）；
    唯一变化是 plugin 的这两个诊断修复。旧 fix245 addon 无这些字符串，fix246 有——已二进制核对。
- **下一步（需刷机，等用户决定）**：`tools/muyu-autoloop.sh fw/vendor_boot_gpu_fix246.img` 跑一轮 → watchdog reset 后
  从 recovery 拉 `/private/var/mobile/Library/Caches/com.apple.backboardd/m2v/frames.trace` 和
  `/private/var/tmp/NativeAdrenoMetal.trace/mesa-*.log` → 看第 4 帧为何没提交（CA 侧还是 Turnip 侧拒绝）。
  **尚未刷机**（设备在 recovery）。备份原件在 `/tmp/17-diag-backup/`。构建日志 `/tmp/build-fix246.log`。

<!-- 片段 4/25 · 2026-11-17T05:51:42.396Z -->
- 编译验证：`python3 UniXNU/scripts/build-adreno-metal-plugin.py --target ios --no-replay` EXIT=0，
  新 bundle CDHash `038d76f6...`（旧 `5f5acc66...`），修复确实进了产物。
- **下一步（需刷机）**：用 `tools/build-gpu-fix.sh` 打一个新 tag 的镜像 → `muyu-autoloop.sh` 跑一轮 → watchdog reset 后
  从 recovery 拉 `/private/var/mobile/Library/Caches/com.apple.backboardd/m2v/frames.trace` 和
  `/private/var/tmp/NativeAdrenoMetal.trace/mesa-*.log` → 看第 4 帧为何没提交（CA 侧还是 Turnip 侧拒绝）。
  **尚未刷机**（设备在 recovery，等用户决定）。备份原件在 `/tmp/17-diag-backup/`。

<!-- 片段 5/25 · 2026-11-17T06:13:09.445Z -->
  **尚未刷机**（设备在 recovery）。备份原件在 `/tmp/17-diag-backup/`。构建日志 `/tmp/build-fix246.log`。

### 2.7 2026-11-17 14:05 fix246 上机结果——定性重大修正（接手人必读）

fix246 已刷机上机（`muyu-autoloop.sh`，slot a，镜像 sha256 核对一致）。这次看门狗**没有**在 420 s 内复位；
设备 XNU 下 adb/fastboot 全无响应，看着像死机，物理长按电源键后用 `tools/muyu-collect-diag.sh fix246-diag` 收回 msgbuf
（`logs/fix246-diag-logs/muyu-673afbeb/`，解码成功，314919 B）。**msgbuf 推翻了此前"GPU hang / 看门狗咬死"的整套叙事**：

1. **内核活着、GPU 完全健康**：msgbuf 完整打到 175 s；`MUYU HC tick=240 hangs=0 restarts=0`；CP fence
   `MUYU FW ... live=1/11/11`（lastSubmitted==retired==0x11，ring 空）；硬件 `MUYU ERR ist=0 ... gpu=0` 全零；
   无 HANGJ / HC hang / recovery。**之前"420 s 没复位=死机"是误判**：XNU 下 adb 本就不可用，内核一直在跑，只是 UI 停帧。
2. **真正的卡点精确到 display 合成链路停 offer**：`PF 1/0 ... w501089 e3126 c27 g263118` 从 137 s 到 175 s
   `frames` 恒=1、`failures`=0，`waitUs≈500000` 正好等于 `GpuScanoutClient::serveOne(500)` 里
   `NGP_METHOD_WAIT_SWAP` 的 500 ms 超时——scanout client 只成功服务**第 1 帧**，之后再没拿到一帧 offer。
   `MUYU FBW pending=0 transferred=0 gpu=0 held=0 want=0 armed=0` 佐证：没有挂起 swap，也没有 vsync client。
3. **触发点 133–135 s**：backboardd(58) 反复 `iokit-open-user-client AGXDeviceUserClient` 被沙盒 deny
   （`res=e00002e2`）、`MUYU CLOSE backboardd live=4`、`GFXFAIL m=6 st=e00002d6`（WaitFence 超时）26 次，
   随后 compositor 停止提交。注意 deny 在历史每轮都有 6–10 条，非本轮特有，不宜单独归因。
4. **`native-metal: no device answer` 是我们自己的**：`NativeBridgeMetalFrontend.mm:4719` `installAnswers` 里
   `nmb_device_answer` 某个 selector 查询失败，仅 133.4 s 出现一次，非致命，不要当成硬件无响应。
5. **两个诊断 fsync/MESA_LOG 修复本轮没拿到数据**：trace 写进 APFS userdata（`sda32`），Android recovery 挂不上
   （`mount -t apfs` 也失败），frames.trace / mesa-*.log 都没拉回。裸块 diag 导出通道看似可替代，但
   **17 线 `BootLogStubs.c` 里 `boot_diag_scan/stream` 是空 stub（返回 0）**，真正实现只在 sheng 线
   `BootDiagExport.c` + `CacheExport.h`，且需 `sheng-diag-export` boot arg + `native_ufs_export_write`；
   本轮 `diag_bytes=0` 是 stub 返回 0（status=-8），不是 boot arg 没开。

**方向建议（未定，任何一轮都要物理按电源键复位）**：
- A. 移植 sheng 的裸块 diag 导出 + 把 trace/mesa 走这条（能 recovery `dd` 读，绕开 APFS）——改动量是一整套子系统，成本高。
- B. 直接攻"backboardd 为何在 ~134 s 停 offer / 重开 client 被拒"，这是此刻离"进桌面"最近的卡点。
- 27 线仍暂停（任务 #30 现场 `/tmp/27-4fix-tree`）。

---

<!-- 片段 6/25 · 2026-11-17T07:02:45.149Z -->
- 27 线仍暂停（任务 #30 现场 `/tmp/27-4fix-tree`）。

### 2.8 2026-11-17 15:0x fix247：裸块 diag 导出（方向 A，已构建，未刷机）

用户选方向 A：让 frames.trace / mesa log 绕开 APFS，recovery 下裸块 dd 取回。核心发现——17 线 `BootLog.c`
已有完整的 diag export 框架（`diag_thread` + `sheng-diag-export` boot arg + 256MiB 裸块导出区 + header 的
`diag_first/diag_bytes`），只差一个 strong 的 `boot_diag_scan/boot_diag_stream` 去覆盖
`BootLogStubs.c` 里的 weak stub。**不用改内核主体、不用碰 iOS 版本门**（sheng 的
`build-sheng-source-storage.py` 那个 ≥26 的门不适用，17 线走独立的 `build-boot-log.py`）。

**改动清单（4 个文件）**：
1. 新增 `UniXNU-muyu-17/package/MuyuFrameDiagExport.c`：strong 实现，扫描两个 `frames.trace` 路径 +
   `/private/var/tmp/NativeAdrenoMetal.trace/`（递归抓 `mesa-*.log`），按 M2VCACH1 格式打包（去掉截图）。
   基于 sheng `BootDiagExport.c`，BSD record 编译（和 `MuyuCrashLog.c` 同），符号 strong 覆盖 stub。
2. `UniXNU-muyu-17/scripts/build-boot-log.py`：**权威源**（`out/muyu/tree/scripts/` 会被构建同步覆盖，
   改 out 里那份无效）——把新 .c 编成 .o 并加进 `libBravearkLastLog.a`。
3. `tools/muyu-collect-diag.sh`：header 的 `diag_bytes>0` 时，按 `skip=58914811+diag_first`
   裸块 dd 出 blob，内联解包 M2VCACH1 到 `logs/<TAG>-diag/exported/`。
4. payload 加 `--kernel-arg sheng-diag-export=70`（writer uptime 70s ≈ kernel 160s，停帧后、断电前；
   导出线程独立，writer 85s 停了也能完成）。

**构建产物**：
- 新 kernel sha256 `04f30eae193bba51467bbb7773286f04cedfe9b4fa59128add40936023437459`
  （含导出路径字符串，`boot_diag_scan/stream` 为 external 强符号）。基线备份 `/tmp/kernel-fix246-baseline.macho`。
- `fw/vendor_boot_gpu_fix247.img` — 77,393,920 B，sha256 `c14adfe409f6eea5d3848d9eae7f0bae507a275769b9ff12bfe5b91bad8eba16`
- 复用 fix246 的 gpu addon（诊断 fsync/MESA_LOG，sha256 `d40c1136...`）+ owner trust。
- 内核构建日志 `/tmp/build-kernel-fix247b.log`，payload `/tmp/payload-fix247.log`。

**上机步骤**：
1. `tools/muyu-autoloop.sh fw/vendor_boot_gpu_fix247.img` 刷一轮，XNU 接管后等看门狗/人工断电。
2. 长按电源键进 fastboot → `tools/muyu-collect-diag.sh fix247-diag 1800`（后台挂，等人按键）。
   收集器会拉 msgbuf + 裸块 diag blob + 尝试 APFS 路径。
3. 看 `logs/fix247-diag-logs/muyu-*/header.txt` 的 `diag_bytes`：>0 且 `logs/fix247-diag-diag/exported/`
   下有 `frames.trace` / `mesa-*.log` 即成功。

**若 diag_bytes 仍=0 的排查**：① boot arg 没进（核对 payload.json kernel_args）；
② `boot_diag_scan` 返回 0（两个 trace 路径在 kernel 160s 时都没读到——查 Data 卷挂载/`wanted()` 过滤）；
③ 导出线程 `kernel_thread_start` 失败（看 msgbuf 里 `[diag] status=` 行）；
④ header 写入竞态（diag_thread 完成晚于最后一次 header 写，多等一轮或改 diag_at 更早）。

**价值边界**：本轮数据已证 frames.trace 想看的"第4帧"不存在（GPU 健康、卡在停 offer）。
fix247 的实际价值是抓 Turnip 日志确认渲染端无拒绝，让下一步攻合成端（方向 B）更聚焦。

---

<!-- 片段 7/25 · 2026-11-17T07:11:09.861Z -->
fix247 的实际价值是抓 Turnip 日志确认渲染端无拒绝，让下一步攻合成端（方向 B）更聚焦。

### 2.9 2026-11-17 15:09 fix247 上机结果——方向 A 成功 + 渲染端定性（接手人必读）

**裸块导出成功**（17 线首次拿到 frames.trace 和 mesa 日志）：
- 用户 15:04 刷机，15:09:18 长按电源键复位，收集器 46s 自动跑完。
- `header.txt`：`diag_bytes=68439 diag_first=0`、`kernel=277s writer=183s rounds=92`。
- `logs/fix247-diag-diag/exported/` 解出 3 个文件：`frames.trace` 59,760 B（830 条 TraceRec）、
  `mesa-mediaserverd-29.log` 231 B、`diag-skipped.txt`（记一条 lookup 失败 `/private/var/root/.../frames.trace`
  = ENOENT，无害）。blob `SHEXR001` 69632 B，收集器内联 M2VCACH1 解包。**方向 A 的 4 处改动全部验证有效**，
  这套机制以后可直接复用抓任意 userdata 文件（改 `wanted()`）。

**frames.trace 二进制解析**（`TraceRec` 72B 定长，`struct <IIQQQQIIIIIIII`，定义见
`NativeBridgeMetalFrontend.mm:239`；type5=帧 offered/copied/completed，type7=scanout，type8=Turnip ring submit，
type1=command buffer）：
- 记录从 **137.95s**（Turnip submit #1）到 **142.09s**（submit #11、scanout #12、frame#1
  `offered=141684598 copied=142091805 completed=142091829`）。
- **渲染链路在 137–142s 完全正常**：command buffer #1–#4 连续 created/committed/scheduled、scanout 12 次
  present、Turnip ring 11 次 submit。**根本不存在"第4帧卡住"**——trace 正常结束于 142s，之后不再有新帧 offer。
- GPU 侧、Turnip 侧、bridge 渲染侧**全部健康**，与 §2.7 的 `hangs=0`/fence 追平一致；帧停在第 1 个
  completed 之后，是 **compositor/backboardd 不再 offer 新帧**。

**mesa 日志 = 决定性新证据（要正确归因）**：
```
TU: error: tu_knl_darwin.cc:198: IOServiceOpen(IOAcceleratorES, 0x4147) failed: 0xe00002e2 (VK_ERROR_INITIALIZATION_FAILED)
TU: error: NativeAdreno: could not open the kernel client (-3)
```
- 这份 log 是 **mediaserverd(pid=29)** 写的，不是 backboardd(pid=58)。msgbuf 印证：
  `135.05s Sandbox: mediaserverd(29) deny(1) iokit-open-user-client AGXDeviceUserClient`、
  `IOUC AGXDeviceUserClient failed MACF in process pid 29`、`mediaserverd CLOSE seq=0 n=0`。
- NSG gpu 白名单（`134.96s ... proc=mediaserverd ... verdict=0 text=backboardd,iconservicesagent,
  WidgetRenderer_Default,PosterBoard`）**不含 mediaserverd** → mediaserverd 被拒是**预期沙盒策略**，与本 bug 无关
  （backboardd 在白名单里，它的 OPEN 成功）。mesa 错误是**渲染端被沙盒挡死的旁支进程**，不是停帧主因。

**对 §2.7 的修正（重要）**：§2.7 把 backboardd 的 `AGXDeviceUserClient deny` 当触发点——本轮看它
**每轮都有、历史普遍存在**（fix246 也 6–10 条），**不是停帧原因**。真实时间线：
- `137.5s` backboardd OPEN deny（历史常见、非致命）→ 但 backboardd **继续**提交（trace/probe 证明在跑）。
- `140.5–142.1s` 4 次 `GFXFAIL m=6 st=e00002d6`：WAIT_FENCE 超时（`GpuPowerProbe.cpp:1595`），
  `sub=8/10/12/14 ret=7/9/11/13 known=1 d=N,0,2`——submission N 交出去，ret 停在 N-1，**差 1 个 fence
  没 retire**。是 backboardd 自己 WaitFence 超时后重试，非 GPU hang。
- `142.09s` 后 trace 停止增长、PF 行 `frames=1` 恒定、`w≈500000`（500ms WAIT_SWAP 超时）直到 277s；
  USHB `calls=389 hist=443` 冻结、`rows=0`（scanout client 无新 offer）；FW `live=1/f/f` fence 追平（CP ring 空）。
- **内核 GPU 完全健康，停帧在合成端**。

**结论 & 方向 B 的精确靶子**：
- 不是 GPU hang、不是渲染端拒绝、不是 fence 死锁，而是 **backboardd compositor 在 ~142s 完成第 1 帧后
  停止 offer 新帧**；根因在 Apple 闭源 CA/backboardd 侧，可能是它等待的某个 XPC/条件永不满足。
- 开源侧仅剩两个窄抓手：① 让 scanout client 在 `WAIT_SWAP` 超时后主动 re-offer 一帧打破僵局
  （`GpuScanoutClient.h:75-140` 的 `serveOne(500)`）；② 查 backboardd 142s 后卡在等什么（需 dyld/interpose，
  闭源侧难）。
- 27 线仍暂停；本报告只动 17 线。

---

## 三、无人值守闭环脚本（tools/）

<!-- 片段 8/25 · 2026-11-17T07:18:21.562Z -->
### 2.10 2026-11-17 15:2x 方向 B 深挖——serveOne 方案被推翻，真凶锁定 GMU 冷启动阶段 3–5

**先说结论：不要改 `GpuScanoutClient.h::serveOne()`。** 我一开始想让它在 `WAIT_SWAP` 超时后主动 re-offer 一帧，
顺链路深挖后确认这条路无效——帧源不在 userspace。完整帧源链：

```
IOMFB/compositor 渲染 → NativeLegacyDisplay::kickOnce()/transfer()  [GopFramebuffer]
  → native_legacy_gpu_offer() [LegacyDisplayProbe.cpp] → native_gop_gpu_offer() [NativeGOPPresenter.cpp:262]
  → offer(): 仅当 online && gpuClient && !swap.offered 时 accepted，置 swap.offered 并唤醒 [NativeGOPPresenter.cpp:131]
  → GPU client serveOne() 的 WAIT_SWAP 被唤醒 → present() 复制 → COMPLETE_SWAP → completeSwap() 清空 swap={}
```

`serveOne(500)` 超时（`kIOReturnTimeout`）的真实含义是 `NativeGOPPresenter::waitSwap()` 里
`while(online && (!swap.offered || swap.delivered))` 等不到——**队列里根本没有帧**，是 offer 方没送，
不是 client 处理慢。userspace 无帧可 re-offer，改它无意义。

**fix247 的决定性日志（igvH4s/IfSdGt 上机）**：
- `MUYU TENB carrier=swCD` → boot arg 生效、`offerFrame=true`（每帧应 offer）。
- `MUYU OFFER n=1 acc=0 / n=2 acc=0 / n=3 acc=1`——**只有 3 次 offer**，第 3 次 acc=1 进 GPU。
- `MUYU SWAPD offer n=3 acc=1`（141.69s）→ `MUYU SWAPD done n=1 status=0`（142.09s，GPU 复制成功、
  completeSwap 正常、swap 队列清空）→ **之后再无 offer、无 transfer**（`MUYU 10BIT S1` 仅 3 次）。
- 之后 135s 里 `SWAPT` 超时 42 次（节流，实际每 500ms 一次），`offered=0` 恒定。
- 对照历史所有轮次：`10BIT S1` 恒为 2–4 次、offer 2–3 次、frames 最多 1。这是 17 线**从始至终**的老问题，
  一旦走 10-bit `b3a8` surface + GPU hand-off，display driver 就只喂 2–4 帧。不是 fix247 回归。

**真凶锁定（来自 `docs/GPU-HANDOFF.md §69.159/160` 前人实验 + 我复核日志）**：
- 苹果 logo 能上屏 ⇒ 显示通路（framebuffer + 扫描输出）是好的；GMU 冷启动 `S0 ph7` 完全成功；系统活 9 分钟不冻结。
- §69.160.3：合成员（WindowServer/backboardd）在 ~200s（本轮 142s）后**自己停止产帧**，
  `IconState`/`desktop` 全 0 ⇒ 从未进入图标/桌面构建。与 GPU hang、电源、冻结均无关（这几点已被排除）。
- **关键复核 `logs/fix175-cold2-logs`（`sheng-gpu-coldstop=2`，GMU 冷启动切断在阶段 2）**：

| 判据 | fix175（coldstop=2, `COLD S3 ph2`） | fix247（完整冷启动, `COLD S0 ph7`） |
| --- | --- | --- |
| `MUYU OFFER` 最后一次 | **n=192**（tc=197） | n=3（tc=2） |

  ⇒ **把 GMU 冷启动切在阶段 2，compositor 就持续产帧到 353s；完整冷启动则 3 帧就停。**
  凶手 = 冷启动**阶段 3–5**（固件块装入 ITCM/DTCM / CM3 释放执行 FW_INIT / HFI_CTRL_INIT 会话），
  不是阶段 2 的 RSC/PDC + AO 掩码。
- 但 fix175 也**没进桌面**：offer 全 `acc=0 pres=0`（GPU client 没在等）、`SWAPD done=0`、`PF=0`。
  它证明的是"compositor 持续产帧"而非"能显示"——**帧流恢复 ≠ UI 恢复**，两者要分开看。

**下一步（若继续 17 线）**：用现成的 `sheng-gpu-coldstop=<n>` 开关二分阶段 3/4/5，定位究竟是哪一段写
（固件装载 / CM3 执行 / HFI 会话）掐死了 compositor 产帧。`sheng-gpu-coldstop` 与 `sheng-gpu-power`
正交、只在 power≥7 有意义；阶段定义见 `ShengGmu.c:coldstop_reached()` 与 `GPU-HANDOFF.md §69.160.5`。
这是目前唯一被实验证据支持的开源侧抓手，比改 serveOne/渲染探针价值高得多。27 线仍暂停。

---

## 三、无人值守闭环脚本（tools/）

<!-- 片段 9/25 · 2026-11-17T07:21:20.534Z -->
  ⇒ **把 GMU 冷启动切在阶段 2，compositor 就持续产帧到 353s；完整冷启动则 3 帧就停。**
  凶手 = 冷启动**阶段 3–5**（固件块装入 ITCM/DTCM / CM3 释放执行 FW_INIT / HFI_CTRL_INIT 会话），
  不是阶段 2 的 RSC/PDC + AO 掩码。
- 但 fix175 也**没进桌面**：offer 全 `acc=0 pres=0`（GPU client 没在等）、`SWAPD done=0`、`PF=0`。
  它证明的是"compositor 持续产帧"而非"能显示"——**帧流恢复 ≠ UI 恢复**，两者要分开看。

**下一步（若继续 17 线）**：用现成的 `sheng-gpu-coldstop=<n>` 开关二分阶段 3/4/5，定位究竟是哪一段写
（固件装载 / CM3 执行 / HFI 会话）掐死了 compositor 产帧。`sheng-gpu-coldstop` 与 `sheng-gpu-power`
正交、只在 power≥7 有意义；阶段定义见 `ShengGmu.c:coldstop_reached()` 与 `GPU-HANDOFF.md §69.160.5`。
这是目前唯一被实验证据支持的开源侧抓手，比改 serveOne/渲染探针价值高得多。27 线仍暂停。

<!-- 片段 10/25 · 2026-11-17T07:21:20.534Z -->
  ⇒ **把 GMU 冷启动切在阶段 2，transfer/CPU 路径持续到 353s；完整冷启动则 3 帧就停。**

**⚠️ 2026-11-17 复核纠正（推翻上一段的"凶手=阶段 3–5"推论 + 别再重复二分实验）**：
1. **`coldstop=3/4/5` 前人早已做完并上机，日志就在盘上，不要重建镜像重复二分**：
   - `fix175-cold2`（`S3 ph2`）、`fix177-cold3`（`S3 ph3`，`logs/vendor_boot_gpu_fix177-cold3-logs/`）、
     `fix178-cold5` + `fix206-cold5`（`S3 ph5`）、`fix211-colddelay300`（`sheng-gpu-colddelay=300`）。
     镜像在 `fw/vendor_boot_gpu_fix17{5,6,7,8}-cold*.img`，构建脚本 `logs/build-coldstop-4-3.sh`、`logs/build-colddelay-300.sh`。
   - 但这些结果**从未写进任何文档**（`GPU-HANDOFF.md` / `HANDOFF-COLD-START.md` 均无 fix177/178/206 结论）——又一批"做了没分析"的实验。
2. **`acc/pres` 字段语义（`LegacyDisplayProbe.cpp:76`）**：`acc` = `native_gop_gpu_offer()` 是否接受（GPU 真接管）；
   `pres` = `gpuHandoffPresenter` 是否已注册。逐轮实测：

| 轮次 | COLD | OFFER 最后 | acc | pres | 解读 |
| --- | --- | --- | --- | --- | --- |
| fix175 cold2 | `S3 ph2` | n=192 | **0** | **0** | presenter 没注册→offer 全拒→GPU 从未接管；tc=197 是 **CPU 路径**在跑，不是健康帧流 |
| fix177 cold3 | `S3 ph3` | n=3 | 0 | 0 | 同 cold2：presenter 没注册 |
| fix178/206 cold5 | `S3 ph5` | n=3 | 0 | 0 | 同 cold2 |
| fix211 delay300 | 无 COLD 行 | 无 offer | — | — | 冷启动延后 300 轮，未走到 offer |
| **fix247 完整** | `S0 ph7` | n=3 | **1**（第3帧） | **1** | presenter 注册、GPU 真接管 1 帧，然后停 |

   ⇒ **纠正**：fix175 的 n=192 **不是**"compositor 持续产帧"的证据（上一版误解），它只是 CPU 路径 transfer 计数。
   真正让 `pres=1`、`acc=1` 的只有**完整冷启动**（fix247）。所有 coldstop 变体都因 `S3` 失败路径导致
   presenter 从未注册，GPU hand-off 根本没建立——这正是它们全都没进桌面的原因，与"阶段 3–5 掐死产帧"无关。

**真正的下一步（唯一被证据支持）**：完整冷启动下 `acc=1` 只成功 1 帧就停 offer。要在 GPU 已接管（pres=1）的
前提下查 compositor 为何只产 1 帧——即回 §2.9 的方向 B 靶子（scanout client / compositor），
**而不是**再做 coldstop 二分（已证伪）或改 serveOne（无帧可 offer）。27 线仍暂停。

<!-- 片段 11/25 · 2026-11-17T09:05:28.539Z -->
**建议执行序列（按依赖，不并行）：**
1. 先做路线 1 轻量版：真机内核侧 offer 记录 + 裸块导出，锁定停 offer 精确时间窗/fence 状态。
2. 拿到锚点后攻路线 2：dyld interpose 挂 `CA::Transaction::commit` / `CA::WindowServer` offer 决策点，os_log 重定向到可取出位置。
3. 路线 3 仅在路线 2 彻底失败需要健康对照兜底时才上。

<!-- 片段 12/25 · 2026-11-17T09:05:28.539Z -->
**建议执行序列（按依赖，不并行）：**
1. 先做路线 1 轻量版：真机内核侧 offer 记录 + 裸块导出，锁定停 offer 精确时间窗/fence 状态。
2. 拿到锚点后攻路线 2：dyld interpose 挂 `CA::Transaction::commit` / `CA::WindowServer` offer 决策点，os_log 重定向到可取出位置。
3. 路线 3 仅在路线 2 彻底失败需要健康对照兜底时才上。

---

### 2.20 2026-11-17 16:4x-17:0x 「你可以决定任何事情」→ 深挖历史日志，重大突破：fix219 vs fix247 对照 + e00002bc 语义 + iconservicesagent 忙等线索（修正 §2.19）

**用户全权授权。本轮纯分析（读历史日志/源码），未改代码/未上机。核心是推翻了 §2.19「病因=闭源 CA 停 offer」的单一结论，找到两个独立问题 + 一个可回退的退化点。**

**一、决定性对照：fix219（无诊断改动）能跑 18 帧断续，fix246/247（有 fsync/MESA_LOG）退化到 1-3 帧**
- 关键数据源 `logs/vendor_boot_gpu_fix219-clkp-logs/muyu-675b2e5d/msgbuf.txt`：fix219 与 fix247 的 kernel args **逐字相同**（`sheng-gpu-power=9 sheng-tum=swCD sheng-lite=1 ...`），唯一差异是 fix247 多 `sheng-diag-export=70`（这是停帧后才执行的导出，非因果）。
- fix219 的 `SWAPD done` 序列：**n=1..18 全 `status=0`（成功）**，但间隔 2.5→13→31s 递增（断续、越跑越慢）；**n=19/20/21 在 293.5-294.0s 全 `status=e00002bc`（失败）**；之后 offer `acc=0 busy=1 seq=22 f=3` 卡死。
- fix247（§2.9）：done n=1（1 帧成功）后 compositor 停，GPU 健康（fence 追平）。
- **退化点 = fix246 的 fsync/MESA_LOG 诊断改动**（§2.6 那两个 patch），不是 GPU hand-off 本身。fsync 只影响落盘、应无害；**MESA_LOG=file,syslog 是头号嫌疑**（msgbuf 仅 1MB，Turnip 日志可能淹没关键内核日志 + 改变时序）。此推断需上机验证（见"下一步"）。

**二、e00002bc 语义澄清（源码级，`GpuScanoutClient.h:126`）**
- `done = {seq, r == kOk ? 0 : 0xe00002bc}` —— **e00002bc = `present()` 返回非 kOk**（kBadFrame/kBadScanout/kNoResource/kGpuFailed 任一）。
- `GpuScanoutPresenter.h`：`present()` 里 `dead_`（GPU 队列 wedged）置位后所有帧立即 kGpuFailed；`completed()` 6s 超时累积 3 次（`kFatalTimeouts`）→ `dead_=true`。
- fix220 注释原文：「294s the GPU's CP stopped after an SMMU fault」——**fix219 停帧根因 = GPU CP 在 ~294s 因 SMMU fault 死**，不是闭源 CA。

**三、两个独立问题（此前被混为一谈）**
| 问题 | 症状 | 时间 | 证据 |
| --- | --- | --- | --- |
| A. 断续产帧 | 2.5→13→31s 间隔，非 60fps | 136s 起 | fix219 offer 间隔递增；137-150s 内核无任何事件（compositor 用户态空等） |
| B. GPU CP SMMU fault | present() 死 → e00002bc | ~294s | fix220 注释 + done n=19/20/21 失败 |

**四、关键新线索：iconservicesagent 忙等是 SMMU fault 前兆**
- fix219 的 `caught waking` 序列（XNU wakeups monitor，闭源 `osfmk/kern/task.c:8070`）：
  - 130.9s SpringBoard（启动正常）、252.8s backboardd（serveOne 超时循环，正常）
  - **283.6s iconservicesagent[271]（1332 wakes/s）** ← 关键
  - 300.8s backboardd[288]（**12647 wakes/s**，GPU 死后的连锁）、324.9s SpringBoard[291]
- **官方进桌面正是靠让 iconservicesagent 拿 GPU 画图标**（摘要 §2.15：commit 625daad 扩 grant、ico4 boot、board.toml FORCE_SOFTWARE_RENDERER=0）。iconservicesagent 在 283.6s 忙等（可能在等 GPU 资源画图标），10s 后 GPU CP SMMU fault。**iconservicesagent 的 GPU 操作很可能是 SMMU fault 的触发者，这是 17 线 GPU 问题最接近「官方进桌面关键步骤」的落点。**（时间先后相关，因果待证）

**五、对 §2.19 的修正**
- §2.19 说「病因在闭源 CA 停 offer，唯一出路用户态注入」——**被修正**：fix219 证明 GPU hand-off 能跑 18 帧，停帧是 GPU CP SMMU fault（问题 B），且断续产帧（问题 A）才是进不了桌面的直接障碍。用户态注入仍是观测手段，但「iconservicesagent 的 GPU 使用」是更具体的靶子。

**六、下一步（按性价比）**
1. **回退 fsync/MESA_LOG 诊断改动，构建 fix248，上机验证是否恢复 18 帧断续**（消除「诊断改动导致退化」的不确定性；若恢复，后续分析有更长观测窗）。
2. **深挖 iconservicesagent 的 GPU 使用 vs 官方**：对比官方 board.toml/commit 625daad 如何让 iconservicesagent 画图标，查 17 线 iconservicesagent 的 GPU grant/渲染管线差异（这是 SMMU fault 的可能触发点，也最接近「进桌面」）。
3. 断续产帧（问题 A）的 137-150s 内核零事件，仍需用户态观测（§2.19 路线 2）才能看 compositor 在等什么。

<!-- 片段 13/25 · 2026-11-17T09:14:49.747Z -->
**六、下一步（按性价比）**
1. **SMMU fault 是核心靶子**（问题 B 的根因），但它是 **A735 特有**的 GPU 硬件/驱动问题，官方 sheng 跑 A740 无此问题、无现成修复可抄。已排查：`sourceFor` 的 MTLBuffer 管理在 ARC 下安全（自动 release），排除简单泄漏；`present()` 的 use-after-free 需 confirm（fix219 用 `waitUntilCompleted` 无超时，memory 不会提前 release，故不是主因）。**最可能是 Turnip/Adreno 的 SMMU 页表/IOVA 管理缺陷，或 iconservicesagent 的某个 Metal 操作触发了未映射访问**。需要：① 在 Adreno 驱动加 SMMU fault 现场诊断（fault IOVA + 上下文 + 触发操作）；② 移植官方 `6416a76e`（icon service Metal 诊断）到 17 线，上机看 iconservicesagent 的 Metal 工作是否触发 fault。
2. **移植官方 ico4 lock fix + icon service Metal 诊断**（commit 4897398 的 pin，AdrenoMetal 854f99a → 6416a76e）：纯诊断，但能揭示 iconservicesagent 的 Metal 工作与 fault 的时序关系。注意：官方跑 A740，诊断可抄、修复未必适用。
3. 断续产帧（问题 A）的 137-150s 内核零事件，仍需用户态观测（§2.19 路线 2）才能看 compositor 在等什么。

**七、本轮净结论（修正 §2.19）**
- §2.19「病因=闭源 CA 停 offer，唯一出路用户态注入」被**修正**：停帧是两个独立问题——**A. 断续产帧（2.5-13s 间隔）+ B. GPU CP SMMU fault（~294s）**，都不是纯「闭源 CA 停 offer」。
- fix219 证明 GPU hand-off 能跑 18 帧，故「GPU hand-off 固有停帧」不成立。
- **e00002bc = present() 非 kOk**（源码级确定），是 SMMU fault 的**结果**不是原因。
- 最接近「进桌面」的落点是 **iconservicesagent 用 GPU 画图标**（官方进桌面关键步骤，17 线此处忙等 283.6s → 294s fault）。

<!-- 片段 14/25 · 2026-11-17T09:14:49.747Z -->
**六、下一步（按性价比）**
1. **回退 fsync/MESA_LOG 诊断改动，构建 fix248，上机验证是否恢复 18 帧断续**（消除「诊断改动导致退化」的不确定性；若恢复，后续分析有更长观测窗）。
2. **深挖 iconservicesagent 的 GPU 使用 vs 官方**：对比官方 board.toml/commit 625daad 如何让 iconservicesagent 画图标，查 17 线 iconservicesagent 的 GPU grant/渲染管线差异（这是 SMMU fault 的可能触发点，也最接近「进桌面」）。
3. 断续产帧（问题 A）的 137-150s 内核零事件，仍需用户态观测（§2.19 路线 2）才能看 compositor 在等什么。

<!-- 片段 15/25 · 2026-11-17T09:43:57.462Z -->
**一句话给接手人**：别再做 GPU/显示探针、别再做 coldstop 二分、别在 QEMU 等 bug 复现——病因在闭源 backboardd 完成第 1 帧后不再发起 offer，唯一能触及病因的是用户态注入（路线 2），用真机内核侧 offer 锚点（路线 1 轻量版）先锁时间窗再上注入。27 线仍暂停。

### 2.21 2026-11-17 17:1x-17:3x 用户「本板驱动是 a735」→ 重新全面采集真机硬件数据（已落地，未上机）

**用户纠正 + 方向调整**：用户指出「本板的驱动是 a735」，并提议「重新全面采集一回真机硬件数据」——与其继续从 freedreno 抄参数推断，不如用真机读回值终结 A735/A740 配置争议。

**本轮关键发现（源码级，已闭合）**：
- 本板 A735（SM8635 "cliffs"，gen7-11-0，1.5 MiB GMEM），但内核 `gpuHwInit()`（`GpuPowerProbe.cpp`，hw_init 抽取自 gpuStart step3）**全部用 A740 宏/值**：
  - `UCHE_CMDQ_CONFIG = (6u<<16)|(6u<<12)|...` → **num_ccu=6**（A740；A735/FD735 是 3）
  - `UCHE_GMEM_RANGE_MAX = 0x1000000 + 0x300000 - 1` → **3 MiB 窗口**（A735 硬件 GMEM 是 1.5 MiB）
  - `UCHE_CACHE_WAYS = BIT23`（A740；FD735 是 0，已结案非根因）
- **fix219/fix247 日志读回确认**：`cmdq=0006690e`（= num_ccu 6，内核 A740 值**一直在生效**，client 未覆盖）；`gmax=00000000012ff000`（= 3 MiB 窗口越界 A735 的 1.5 MiB）。
- **HWCG 表历史澄清**：`MuyuA735Hwcg`（53 项）是 gen-muyu-a735-hwinit.py 从 a730_hwcg 生成的 **GEN1 表**，本板是 **GEN2 家族**（board.toml `family=ADRENO_7XX_GEN2`），正确表是 `a740_hwcg`（54 项 GEN2）——fix4 已改对，**HWCG 表不再动**。真正的未验证争议是 num_ccu 和 GMEM 窗口。

**落地改动（`GpuPowerProbe.cpp`，编译验证通过）**：
- 新增 `muyuHardwareFingerprint()`：CP 证明 live（C10）后、任何 client submit 覆盖前，一次性读回 5 块硬件指纹，`MUYU HWFP` 前缀 IOLog 打印（msgbuf 可经 `sheng-diag-export` 裸块导出）：
  1. `chip=` CP_CHIP_ID(0x0909) 硬件真实识别
  2. `gmem min/max/span` GMEM 窗口（判 3 MiB vs 1.5 MiB）
  3. `uche mode/trap/thru/ways/pf/gx/cmdq/u[0e10/0e11/0e12]` UCHE 全量（判 num_ccu=6 vs 3、0x0e11=0 vs 0x80）
  4. `hwcg clk/sp0c2/sp0hyst/tp0c3/uchec2/uchehyst/uchedelay/vfd/tse/vfddelay/cp` HWCG 9 差异寄存器（从未系统读回）
  5. `ccu/rbbuf/rbclear` RB_CCU_CNTL 并发 resolve + RB_BUFFER_CNTL RT0_SYSMEM（GMEM→sysmem resolve 路径）
- 调用点：`gpuStart()` 的 C10 分支 `native_gpu_cp_live=true` 之后（fix194 安全门内）。
- 只读不写，无行为变量改动；`UniXNU-muyu-17/package/` 与 `out/muyu/tree/kits/muyu/` 是硬链接，改动已同步构建树。

**判读标准（上机后照屏/msgbuf 比对）**：
- `cmdq=0006690e` → num_ccu=6 在生效（A735 应为 3）；`cmdq=0003390e` → 已是 3。
- `gmem span=2ff000`（≈3 MiB）→ 窗口越界；`span=17f000`（≈1.5 MiB）→ 正确。
- `u[1]`（0x0e11）= 0 还是 0x80（fix133 争议）。
- `hwcg` 各值 vs A740/A735 表差异，确认驱动实际写入的是哪套。

**下一步**：上机采集一轮（沿用现有 vendor_boot 构建 + RAM boot + 屏照/裸块导出），拿到 `MUYU HWFP` 四行后，用真实读回值决定 num_ccu（6→3）和 GMEM 窗口（3 MiB→1.5 MiB）是否要改、怎么改。这是从「推断」转「实测」的确定性一步，替换 §2.20 的「SMMU fault 现场诊断」作为更优先的采集动作。

<!-- 片段 16/25 · 2026-11-17T10:16:34.899Z -->
**下一步**：构建 fix249 上机，看 num_ccu=3 后 GPU 是否更健康（C10 能否照常、submit/scanout 帧数、gf=1 fault 是否减少/消失）。若 GPU 起不来（连 C10 都不到）则 num_ccu 字段语义需重估；若帧数改善则锁定 num_ccu 为停帧根因之一。

### 2.23 2026-11-17 18:1x fix249 上机：num_ccu=3 让设备 hang（负结果，堵死「参数错位」第二条路）

**结果**：fix249（num_ccu 6→3）上机后，**420s watchdog 不咬，设备 hang，脚本超时退出，无日志取回**。对比 fix248（num_ccu=6）173s 正常复位、fix219（num_ccu=6）232s 正常复位。

**判读（关键负结果）**：
- num_ccu=3 比 num_ccu=6 更糟——GPU 连「跑到停帧」都做不到，直接在更早阶段 hang（连 watchdog 复位机制都没触发，说明 hang 点很可能在 C10/CP-live 之前，或破坏了 watchdog 所依赖的路径）。
- 至此「从 A740 克隆时遗漏的静态参数错位」这个方向的**两条路全部堵死**：
  | 参数 | A740 值（当前） | A735 权威值 | 改后结果 |
  |---|---|---|---|
  | GMEM 窗口 | 3 MiB | 1.5 MiB | fix6 已证 calls=0（显示栈起不来） |
  | num_ccu | 6 | 3 | fix249 已证设备 hang（更早死） |
- **反向印证**：这些「看起来错」的 A740 值，在 A735 上恰恰是「能跑到 1-3 帧」的经验性最优解，**不是停帧根因**。停帧根因回到 fix219 揭示的两个运行时动态问题：A. 断续产帧、B. GPU CP SMMU fault（~294s）。

**处置**：
1. **回退 num_ccu 改动**（6→3 恢复为 6），否则后续所有构建都会带上 num_ccu=3 导致设备 hang。
2. 设备已恢复 stock vendor_boot（`fastboot flash vendor_boot fw/stock/vendor_boot.img`），可正常开机。

**下一步**：硬件参数方向已彻底证伪，回到 §2.20 的原始下一步——**在 Adreno 驱动加 SMMU fault 现场诊断**（fault IOVA + 上下文 + 触发操作），这是定位「断续产帧 + CP 死」根因的确定性路径，且是本板 A735 特有、官方 A740 无此问题、无现成修复可抄的真正难点。

<!-- 片段 17/25 · 2026-11-17T10:24:48.979Z -->
### 2.23 2026-11-17 18:1x fix249 上机：num_ccu=3 让 submit 永不退休 → GPU wedge（负结果，堵死「参数错位」第二条路）

**结果**：fix249（num_ccu 6→3）上机后，**420s watchdog 不咬，设备 hang，脚本超时退出**。事后手动拉回日志（`logs/vendor_boot_gpu_fix249-logs/muyu-674e614c`，kernel=175s，msgbuf=289038B）。对比 fix248（num_ccu=6）173s 复位、fix219 232s 复位。

**精确因果链（日志坐实，推翻「hang 在 C10 之前」的初始推测）**：
1. **51.63s**：`CPROW C10ok` → C10 达到、CP live，`MUYU HWFP cmdq=0003390e` 坐实 num_ccu=3 已生效。**GPU 在 num_ccu=3 下正常起、正常探测**（hangs=0 一路到 175s）。
2. **134.10s**：backboardd open AGXDeviceUserClient（`attach=1 foreign=1`）。
3. **135.5s 起**：backboardd 提交的第 **8** 个 submit 永不退休——`GFXFAIL m=6 st=e00002d6 pid=58 sub=8 ret=7`（sub-ret 恒定=1），`sub=10 ret=9`、`sub=12 ret=11` 逐帧累积，WaitFence（m=6）每次超时。
4. **135.5/135.9/136.0s**：swap `offer n=1/2/3 acc=0 client=0`（client 从不 ready，**无 SWAPD done**）。
5. **146.98s**：`MUYU FWEDGE sub=c done=b wait=28 to=4` → GPU wedged（CP 停在 done=11，sub=12 永不完成）。
6. 之后 SpringBoard 每 2s 等一次超时（`MUYU ABI ... s2/e00002d6` 循环），**175s 日志停止（纯 hang）**，420s watchdog 不咬。

**判读（关键负结果，比「设备 hang」精确得多）**：
- num_ccu=3 不破坏 GPU 起机（C10 照常），但**破坏了 fence 提交/退休机制**：backboardd 第 8 个 submit 的 fence 永不推进（CP 不写回 fence 值），导致 WaitFence 超时 → 146s wedge。num_ccu=6 下同一位置 submit 正常退休（swap done n=1）。
- 至此「从 A740 克隆时遗漏的静态参数错位」方向**两条路全部堵死**：
  | 参数 | A740 值（当前） | A735 权威值 | 改后结果 |
  |---|---|---|---|
  | GMEM 窗口 | 3 MiB | 1.5 MiB | fix6 已证 calls=0（显示栈起不来） |
  | num_ccu | 6 | 3 | fix249 已证 submit 不退休→wedge（更早死） |
- **反向印证（重要）**：这些「看起来错」的 A740 值，是 UniXNU 这条 Adreno 驱动栈**正确运行的必要条件**（num_ccu=6 是 fence 提交/退休路径的硬性假设，GMEM 3MiB 是显示栈起来的必要条件），不是「移植遗漏的 bug」。改 A735 权威值反而破坏驱动栈 → 本板芯片虽标 A735，但驱动栈按 A740 语义工作。
- 停帧根因回到 fix219 揭示的两个**运行时动态问题**：A. 断续产帧（2.5-13s 间隔，先于 fault）、B. GPU CP SMMU fault = use-after-unmap（translation fault 0x80000402 / permission fault 0x80000408，7 次 ACK 持续）。

**处置**：
1. **回退 num_ccu 改动**（6→3 恢复为 6），否则后续所有构建都会带上 num_ccu=3 导致 submit 不退休→wedge。
2. 设备已恢复 stock vendor_boot，可正常开机。

**下一步**：硬件参数方向已彻底证伪。SMMU fault 本质已澄清 = **use-after-unmap**（turnip 只在 fence retired 后 BoFree，见 GPU-HANDOFF L5220，但 fault 仍发生 → 嫌疑指向「import（IOSurface）buffer 由 CA/backboardd 管理生命周期」或「fence 判定过早」）。真正缺口 = fault 现场缺「进程身份 + imported 标记 + unmap 时 fence 状态」，下一步在 fault/ACK 记录里补这三个字段定位 use-after-unmap 的根因。

<!-- 片段 18/25 · 2026-11-17T10:24:48.979Z -->
### 2.23 2026-11-17 18:1x fix249 上机：num_ccu=3 让设备 hang（负结果，堵死「参数错位」第二条路）

**结果**：fix249（num_ccu 6→3）上机后，**420s watchdog 不咬，设备 hang，脚本超时退出，无日志取回**。对比 fix248（num_ccu=6）173s 正常复位、fix219（num_ccu=6）232s 正常复位。

**判读（关键负结果）**：
- num_ccu=3 比 num_ccu=6 更糟——GPU 连「跑到停帧」都做不到，直接在更早阶段 hang（连 watchdog 复位机制都没触发，说明 hang 点很可能在 C10/CP-live 之前，或破坏了 watchdog 所依赖的路径）。
- 至此「从 A740 克隆时遗漏的静态参数错位」这个方向的**两条路全部堵死**：
  | 参数 | A740 值（当前） | A735 权威值 | 改后结果 |
  |---|---|---|---|
  | GMEM 窗口 | 3 MiB | 1.5 MiB | fix6 已证 calls=0（显示栈起不来） |
  | num_ccu | 6 | 3 | fix249 已证设备 hang（更早死） |
- **反向印证**：这些「看起来错」的 A740 值，在 A735 上恰恰是「能跑到 1-3 帧」的经验性最优解，**不是停帧根因**。停帧根因回到 fix219 揭示的两个运行时动态问题：A. 断续产帧、B. GPU CP SMMU fault（~294s）。

**处置**：
1. **回退 num_ccu 改动**（6→3 恢复为 6），否则后续所有构建都会带上 num_ccu=3 导致设备 hang。
2. 设备已恢复 stock vendor_boot（`fastboot flash vendor_boot fw/stock/vendor_boot.img`），可正常开机。

**下一步**：硬件参数方向已彻底证伪，回到 §2.20 的原始下一步——**在 Adreno 驱动加 SMMU fault 现场诊断**（fault IOVA + 上下文 + 触发操作），这是定位「断续产帧 + CP 死」根因的确定性路径，且是本板 A735 特有、官方 A740 无此问题、无现成修复可抄的真正难点。

<!-- 片段 19/25 · 2026-11-17T10:34:42.404Z -->
**判读（关键负结果，比「设备 hang」精确得多）**：
- num_ccu=3 不破坏 GPU 起机（C10 照常），但**破坏了 fence 提交/退休机制**：backboardd 第 8 个 submit 的 fence 永不推进（CP 不写回 fence 值），导致 WaitFence 超时 → 146s wedge。num_ccu=6 下同一位置 submit 正常退休（swap done n=1）。

**⚠️ 判读已推翻（2026-11-17 18:2x 用户质疑「A735 为什么要用 A740 参数」后查证）**：
- **fix249 改的根本不是 num_ccu**。`UCHE_CMDQ_CONFIG`（0x0e3c）是 bare register：msm `a6xx_gpu.c:1123` 只在 A660 写 `0x66906`，注释是 *"Set dualQ + disable afull for A660 GPU"*（是 dualQ/afull 配置，A7xx 根本不写它）；freedreno 的 `a6xx.xml` 里它也无任何 bitfield 定义。
- **num_ccu 是 mesa 的纯软件概念**（`freedreno_dev_info.py:155`：`num_sp_cores = num_ccu`），用于 GMEM cache 大小计算（`fd6_gmem_cache.h`）、性能计数器、shader 编译——**从不写进任何硬件寄存器**。num_ccu 唯一的作用是让 turnip 用户态正确划分 GMEM cache，而 gDeviceInfo 已把 chip_id=0x43030b00 + gmem=0x180000 正确传给用户态。
- 所以 fix249 把 `(6<<16)|(6<<12)` 改成 `(3<<16)|(3<<12)` 改的是 **dualQ/afull 等语义不明的位**，负结果**不能**证明「num_ccu 必须=6」，更**不能**推出「A740 值是驱动栈的必要条件」。之前「反向印证 A740 值是必要条件」的结论是**错误推断**，作废。
- 真正还没定论的是 **GMEM 窗口**（fix6 证 1.5MiB→calls=0 的机制仍未查清，需单独排查，见 §2.24）。
- 停帧根因回到 fix219 揭示的两个**运行时动态问题**：A. 断续产帧（2.5-13s 间隔，先于 fault）、B. GPU CP SMMU fault = use-after-unmap（translation fault 0x80000402 / permission fault 0x80000408，7 次 ACK 持续）。

**处置**：
1. **回退 num_ccu 改动**（6→3 恢复为 6）——但理由是「改的是 dualQ/afull 无关位」，不是「num_ccu 必须=6」。已同步修正 GpuPowerProbe.cpp 内注释。
2. 设备已恢复 stock vendor_boot，可正常开机。

<!-- 片段 20/25 · 2026-11-17T10:34:42.404Z -->
**判读（关键负结果，比「设备 hang」精确得多）**：
- num_ccu=3 不破坏 GPU 起机（C10 照常），但**破坏了 fence 提交/退休机制**：backboardd 第 8 个 submit 的 fence 永不推进（CP 不写回 fence 值），导致 WaitFence 超时 → 146s wedge。num_ccu=6 下同一位置 submit 正常退休（swap done n=1）。
- 至此「从 A740 克隆时遗漏的静态参数错位」方向**两条路全部堵死**：
  | 参数 | A740 值（当前） | A735 权威值 | 改后结果 |
  |---|---|---|---|
  | GMEM 窗口 | 3 MiB | 1.5 MiB | fix6 已证 calls=0（显示栈起不来） |
  | num_ccu | 6 | 3 | fix249 已证 submit 不退休→wedge（更早死） |
- **反向印证（重要）**：这些「看起来错」的 A740 值，是 UniXNU 这条 Adreno 驱动栈**正确运行的必要条件**（num_ccu=6 是 fence 提交/退休路径的硬性假设，GMEM 3MiB 是显示栈起来的必要条件），不是「移植遗漏的 bug」。改 A735 权威值反而破坏驱动栈 → 本板芯片虽标 A735，但驱动栈按 A740 语义工作。
- 停帧根因回到 fix219 揭示的两个**运行时动态问题**：A. 断续产帧（2.5-13s 间隔，先于 fault）、B. GPU CP SMMU fault = use-after-unmap（translation fault 0x80000402 / permission fault 0x80000408，7 次 ACK 持续）。

**处置**：
1. **回退 num_ccu 改动**（6→3 恢复为 6），否则后续所有构建都会带上 num_ccu=3 导致 submit 不退休→wedge。
2. 设备已恢复 stock vendor_boot，可正常开机。

<!-- 片段 21/25 · 2026-11-17T10:40:04.556Z -->
**下一步**：先闭环 GMEM 窗口（见 §2.24），再回到 SMMU fault 的 use-after-unmap 根因（fault 现场缺「进程身份 + imported 标记 + unmap 时 fence 状态」三个字段）。

### 2.24 2026-11-17 18:3x GMEM 窗口 3MiB vs 1.5MiB —— 首次干净的单变量验证（fix250）

**为什么现在才做**：fix6 的「1.5MiB→calls=0」归因已被 §69.41 证伪（那是 `native_legacy_swap_hold=1` 永久丢帧 + 10ms OOB budget 两个脏变量），所以 GMEM 窗口 3MiB vs 1.5MiB **从未被干净地单变量验证过**。§2.23 末尾「硬件参数方向已彻底证伪」的说法不准确，特此纠正。

**核心不一致（用户质疑的落点）**：本板是 A735（chip_id `0x43030b00`，物理 GMEM 1.5 MiB），用户态三处**全部一致是 1.5 MiB**：
| 位置 | 值 |
|---|---|
| `gDeviceInfo.gmem_bytes`（GpuPowerProbe.cpp:1622） | `0x180000`（1.5 MiB） |
| `board.toml gmem_bytes`（:133） | `0x180000` |
| `NativeAdrenoProfile` kA732(实为 A735) gmem（:33） | `0x180000` |

唯独内核 `gpuHwInit()` 写 **3 MiB**（`A740_UCHE_GMEM_RANGE_MAX = 0x1000000 + 0x300000 - 1`），是「用户态说 1.5 MiB / 内核告诉 CP 3 MiB」的唯一不一致点。

**fix250 改动（单变量）**：`gpuHwInit()` 的 GMEM_RANGE_MAX 从 `0x12fffff`（3 MiB）改为 `0x117ffff`（1.5 MiB）。base `0x1000000` 不变，ways/hwcg/cmdq/num_ccu 全部不动。同时恢复上轮 fix249 误改的 num_ccu=6（源码已恢复）。

**预注册判读标准（上机前固定，避免事后合理化）**：
1. **GPU 起机**：C10 是否照常达到（`CPROW C10ok`）。若 C10 都到不了 → 1.5MiB 窗口让 GPU 起不来（但历史 fix2/4/5 的 calls=0 是脏变量，本轮才见真章）。
2. **采集坐实**：`MUYU HWFP gmem span` 应从 `0x2ff000`（3 MiB）变为 `0x17ffff`（1.5 MiB），证明写入生效。
3. **显示栈不退化**：`calls` 是否 >= 1（对比 fix248 基线 calls=2/1）。若 calls=0 → 1.5MiB 窗口真让显示栈起不来（推翻用户直觉）；若 calls>=1 → 说明 1.5MiB 完全可用。
4. **帧数/故障**：SWAPD done 帧数 vs fix248 的 1-3 帧；MUYU ACK（use-after-unmap）次数 vs fix219 的 7 次。若 1.5MiB 下 fault 消失/减少 → GMEM 窗口错位正是 use-after-unmap 的触发源之一。

**预期**（基于用户直觉 + 物理事实）：1.5MiB 是正确值，理应 calls 正常、fault 不恶化。若真如此，则「内核写 A740 的 3MiB 窗口」是停帧/断续产帧的一个真实根因，修复方向成立。

<!-- 片段 22/25 · 2026-11-17T10:49:29.532Z -->
**预期**（基于用户直觉 + 物理事实）：1.5MiB 是正确值，理应 calls 正常、fault 不恶化。若真如此，则「内核写 A740 的 3MiB 窗口」是停帧/断续产帧的一个真实根因，修复方向成立。

### 2.25 2026-11-17 18:4x fix250 上机：GMEM=1.5MiB 坐实为正确值（use-after-unmap 消除、帧 1→3），但非全部根因

**结果**（日志 `logs/vendor_boot_gpu_fix250-logs/muyu-6748836c`，kernel=175s，233s 正常 watchdog 复位，无 hang）：

| 预注册判读项 | 结果 | 判定 |
|---|---|---|
| C10 照常 | `CPROW C10ok` @51.6s | ✅ GPU 正常起 |
| HWFP gmem span | `span=17f000`（1.5MiB，硬件 4KB 粒度掩码）| ✅ 写入生效（fix248 是 0x2ff000） |
| 帧数 | **done n=1/2/3** @137.26/137.70/137.78s | ✅ 1→3 帧（fix248 仅 1 帧） |
| use-after-unmap fault | **MUYU ACK=0 POISON=0 FACK=0** | ✅ 消除（fix219 是 7 次 ACK） |

**关键判读**：
1. **用户直觉完全正确**：内核 `gpuHwInit()` 写 A740 的 3MiB GMEM 窗口，与本板 A735（1.5MiB）错位，正是 use-after-unmap fault 的触发源。改回 1.5MiB 后 fault 归零、帧数 1→3。这是本轮排查的第一个**真实正向修复**，GMEM=1.5MiB 应**保留**（不回退）。
2. `MUYU SMMUFAULT fsr=400 far=0 gfsr=0` 共 6 条，是**历史已排除的非 latched fault**（§69.59.1/§10465：gfsr=0 = SMMU 全局故障寄存器为 0，poll 读到 0 的良性打印），非真实 fault。fix219 的真实 fault 签名是 `MUYU ACK`（translation `80000402`/permission `80000408`），fix250 里为 0。
3. **但 GMEM 不是全部根因**：done n=3 后 compositor **彻底停 offer**（`SWAPT offered=0 delivered=0 o=3 c=3 w=27 to=24`），GPU 在 149.73s 仍 `FWEDGE sub=14 done=13 wait=46 to=9`。帧数仍远低于 fix219 的 18 帧（fix219 带 7 次 fault 仍能跑 18 帧，说明 fault 不是帧数上限）。

**剩余根因**：compositor 完成第 3 帧后停止 offer + GPU 第 14 个 submit 永不完成（wedge）。这是**独立于 GMEM 窗口**的问题（fix250 已无 fault 仍 wedge）。两条线：
- A. GPU wedge：sub=14 done=13，第 14 个 submit 的 GPU 工作挂死（非 SMMU fault，可能是某条命令/着色器让 CP 无法完成）。
- B. compositor 停 offer：done n=3 后 offer 归零，但仍在等待（w=27 to=24），嫌疑是闭源 backboardd/CoreAnimation 的渲染循环在等某个 fence/lock。

**下一步候选**：
1. 保留 GMEM=1.5MiB 作为新基线。
2. GPU wedge 是新的可定位靶点（无 fault 却 wedge，比 use-after-unmap 更具体）：在 FWEDGE 触发点加「sub=14 那条 IB 的具体命令上下文 + ring 指针 + CP 状态」，定位哪条 GPU 命令挂死。
3. 对照 fix219 与 fix250 的 submit 序列差异（fix219 18 帧 vs fix250 3 帧，中间隔了 fix220-246 一批 present() 改动），排查那批改动是否引入了 wedge。

<!-- 片段 23/25 · 2026-11-17T11:17:55.653Z -->
3. 对照 fix219 与 fix250 的 submit 序列差异（fix219 18 帧 vs fix250 3 帧，中间隔了 fix220-246 一批 present() 改动），排查那批改动是否引入了 wedge。

### 2.26 2026-11-17 19:0x fix251：FWEDGE/CP 冻结现场的 IB 命令上下文捕获（离线改动，待上机）

**动机**：§2.25 下一步候选第 2 条。fix250 已无 SMMU fault 仍 wedge（FWEDGE sub=14 done=13），需定位「第 14 个 submit 卡在哪条 GPU 命令」。

**先做日志取证（fix250 日志 `logs/vendor_boot_gpu_fix250-logs/muyu-6748836c` 已有，未上机）**：
1. 136.189s 的 `MUYU RB/IB/RL` dump（fence=10 sub=10 的 fence-wait 超时触发）显示 CP 卡在 **ring 0x6c**（rptr=0x6c wptr=0x82），该处命令 `70bf8003` = **CP_INDIRECT_BUFFER（Type7 opcode 0x3f，count=3）**，payload 指向 GPU VA **0x110c00000**、大小 **0xfffe dword（256KB 渲染大 IB）**。
2. 而 `native_adreno_ib_log` 只记 16KB prologue IB（`iova=0x100044000`）——**CP 卡在的那个 256KB 渲染 IB 内容从未被 dump**，这是盲区。
3. `FWEDGE sub=14 done=13` 用的是 `native_adreno_fence_wait[4]/[5]`（stale 快照，只在 fence-wait 超时刷新）；live `fenceProgress`（139.7s `live=1/15/15 fw=15/0`）显示 CP 实际已退休到 fence 15。即「第 14 个 submit 永不完成」是 stale 假象，真实形态是「CP 间歇 stall（136s 卡 ring 0x6c）+ 最终停」。
4. 现有捕获链缺陷：`cp_state` 每 boot 只 dump 一次（`static unsigned dumped`），且只在 driver fence-wait 超时 + GFXFAIL 时被调；最终 wedge 时 compositor 已停 offer、driver 不再 wait fence → `cp_state` 不再被调 → 最终现场丢失。

**fix251 改动（三处，全在 `UniXNU-muyu-17/package/GpuPowerProbe.cpp`）**：
1. **新增 `dumpCpIb()` helper**：读 `CP_IB1_BASE`（0x0928/0x0929）+ size 字段（0x092a）、`CP_IB2_BASE`（0x092b/0x092c）+ size（0x092d），`gpuWalk` 翻译 GPU VA→物理，`dramRead32` 读 IB 开头 16 dword，`MUYU CPIB` 前缀 IOLog 进 msgbuf，用开头 opcode 判断卡在哪种命令流（draw state/load state/blit/indirect）。
2. **`cp_state` 的 dumped 门 1→3 次**：fix250 里 CP 会从 fence10 推进到 15，后续 dump 不是重复而是新卡点。
3. **`heartbeat()` 加独立 CP 冻结检测**：每 2s 读 ring/IB 寄存器，连续 3 tick（6s）不变且 CP 有工作（ring 未排空或 IB1 base 非 0）时 dump 一次 CP IB 现场到 msgbuf（`MUYU WEDGE` 行 + `dumpCpIb()`），最多 3 次，补齐「最终 wedge 时 driver 不再调 cp_state」的盲区。

**预注册判读标准（上机前固定）**：
1. `MUYU CPIB ib1=...`：CP 当前执行的 IB1 地址。若 = 0x110c00000（256KB 渲染 IB）且开头 opcode 是 draw/load-state 类 → 卡在渲染命令；若 walk=0 → IB 未映射（又回到 use-after-unmap 方向）。
2. `MUYU WEDGE n=1/2/3 t=... r=.../... ib1=...`：应覆盖不同阶段卡点（对照 fix250 的 136s 与 139s+）。
3. `MUYU CPIB ib1 0: 70100001 ...`：IB 开头 16 dword 的 opcode 序列，定位卡在哪种命令流。

**注意（上轮纠正，影响判读）**：本板 A735 的 family 是 **ADRENO_7XX_GEN2**（board.toml:118），与 A740 同族。故「a740_hwcg 表 / 16M GMEM base / a730_protect」都是 A735 的正确值，**不是 A740 残留**。唯一 A735 专属差异是 GMEM 1.5MiB（fix250 已改对）。此前「还有 3 处 A740 残留需全切 A735」是误判，已撤销。硬件参数方向已闭环，fix251 只做「wedge 现场观测」，不改任何寄存器写入值。

<!-- 片段 24/25 · 2026-11-17T14:37:20.051Z -->
**backboardd（p58）/ SpringBoard（p26）全部阻塞线程 PC 符号化**（离线用 `tools/stack-symbolicate.py` 全缓存符号化，slide=0x6f5c000；`+0x8` = syscall trap 桩 `svc` 之后的下一条指令 = 返回地址）：
| 符号化结果 | 含义 |
|---|---|
| `___workq_kernreturn + 0x8` | GCD workqueue 空闲（最多，55+ 采样） |
| `_mach_msg2_trap + 0x8` | mach_msg IPC 等消息 |
| `_semaphore_wait_trap + 0x8` | 信号量等待 |
| `_semaphore_timedwait_trap + 0x8` | 限时信号量等待 |
| `__kernelrpc_mach_vm_deallocate_trap + 0x8` | mach_vm_deallocate RPC |
| `___psynch_mutexwait + 0x8` | pthread 互斥锁等待 |
| `___psynch_cvwait + 0x8` | pthread 条件变量等待 |
| `___semwait_signal + 0x8` | semaphore wait + signal |
| `___ulock_wait + 0x8` | ulock 用户态锁等待（st=41 线程） |
| `_CFRetain + 0x2c`（CoreFoundation） | 对象引用计数 retain |
| `_NSStringFromBKSHIDServicesUserEventTimerMode`（BackBoardServices） | HID 事件计时器枚举转字符串 |
| libobjc / dyld 内部 `<redacted>` | 运行期 / 加载器内部 |

> ⚠️ **§2.39 初版勘误（22:2x 纠正）**：初版把 `0x7bdc` 判成 `_thread_policy_set + 0x48`、`0x7b8c` 判成 `_mach_vm_region_recurse + 0x210`，是**手算 slide 减法出错**（把 `0x1cb786bdc` 误当 `0x1cb781bdc`）导致的误判。正确为 `___ulock_wait + 0x8` 与 `___psynch_mutexwait + 0x8`。上表是脚本精确计算的最终结果。

**内核 continuation 反查**（`nm -n UniXNU/out/muyu/kernel/kernel.macho`，地址即运行时值，无需换算）：
- `C=fffffff00772a004` = `_workq_unpark_continue`（43×）→ GCD workqueue 空闲
- `C=fffffff0072d2274` = `_ipc_mqueue_receive_continue`（26×）→ mach_msg IPC 接收
- `C=fffffff0077aaea4` = `_ulock_wait_continue`（9×）→ 用户态 ulock（互斥锁）
- `C=fffffff007335fbc` = `_semaphore_wait_continue`（4×）→ 信号量
- `C=fffffff007a7188c` = `_psynch_mtxcontinue`（1×）→ pthread 互斥锁

**st=41 ulock 线程的精确判读**（backboardd tid=600/964、SpringBoard tid=1300/1346，136.9s 起出现，与 submit 停 sub=5 @136.5s 时间吻合）：
- 状态 `st=41` + continuation `_ulock_wait_continue` + saved PC=`___ulock_wait + 0x8` —— **三者完全自洽**：线程阻塞在 `__ulock_wait2` 系统调用（用户态锁等待），PC 是 trap 桩里 `svc` 的下一条指令（返回地址）。
- 与其余 trap 桩（workq_kernreturn / mach_msg2 / semaphore_wait / psynch_* 等 `+0x8`）**同构**，全部是「阻塞在正常 syscall」的标准形态，无任何 GPU/渲染等待。

<!-- 片段 25/25 · 2026-11-18T00:30:31.238Z -->
**根因精确定位到本项目自加 patch `zzzzzzzzzzzzzzzzzzzzzz-native-adreno-sandbox-grant.patch`**（`iokit/Kernel/IOUserClient.cpp`）：
- 该 patch 的 `native_sandbox_grant(service)` 读 `service->getProperty("NativeSandboxGrantProcess")`，白名单是 `backboardd,iconservicesagent,WidgetRenderer_Default,PosterBoard`，命中即跳过 `mac_iokit_check_open_service`/`mac_iokit_check_open`。
- 日志 `NSG gpu svc=AGXAccelerator class=AGXAccelerator proc=mediaserverd ... list=1 verdict=0` 连打 11 次——**全是 mediaserverd（不在白名单，verdict=0），一次都没有 proc=backboardd**。
- 结论：`NativeSandboxGrantProcess` property 挂在 **AGXAccelerator** 上；backboardd 实际打开的是 **AGXDeviceUserClient**（provider 链上拿不到该 property），`native_sandbox_grant` 返回 false → MACF 拒绝。这正好解开了 patch 注释里 11-14 留下的未解之谜「the open is still refused with the list present and the opener's name matching, and neither of this file's two printfs fires」——**grant 匹配不上 backboardd 的实际 open 路径**。

**这与用户的直觉完全吻合**：别人移植的 iOS「GPU 没修但大多数系统应用打得开」= 人家的 backboardd 能打开 GPU（或走软渲染降级）进桌面；本项目「连设置都打不开」= backboardd 打开 `AGXDeviceUserClient` 被本项目自己的 sandbox-grant patch 挡在门外，渲染栈根本起不来。

**下一步（fix267 候选，待用户拍板）**：修 `native_sandbox_grant` 的匹配路径——让它沿 `service` 的 provider 链向上找 `NativeSandboxGrantProcess`（或对 `AGXDeviceUserClient` 也直接放行 backboardd），使 backboardd 打开 GPU 客户端不再被 MACF 拒绝。这是比「按位二分找回最小禁用集」更优先的方向：先让 backboardd 拿到 GPU、渲染栈起来，再谈 XPC 环的最小禁用集。
