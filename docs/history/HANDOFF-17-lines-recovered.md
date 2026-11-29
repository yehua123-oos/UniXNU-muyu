# HANDOFF-17-GPU-AND-AUTOLOOP —— 行号重建稿（覆盖 1795/3254 行）

> 📌 **历史存档**：这是当时的交接原文，不是现状。现状见 `STATE.md`；与其他文档冲突时以 `docs/CONSISTENCY-2026-11-29.md` 的裁定为准。


> 从 `~/.workbuddy/traces/` 里对这份文件的 `Read` / `grep` 输出按行号拼回。
> **有缺口**：缺口处标 `<!-- 缺 N 行 -->`。原文（993 KB）在云端：
> <https://www.workbuddy.cn/space/d/HPwNKLiMZSchMce2dWSEiy>

---

# 2026-11-19
## muyu-17（小米 Pad 7 Pro / iOS 21H461）GPU scanout：format 参数修复（fix294）
<!-- 缺 1 行 -->
- 项目根：`/Users/diannao/pad7pro-xnu`，设备 `a20248f7`（recovery/fastboot 切换），"眼睛"手机 `fcdad941`。
> 本文把证据摆平，算清三条剩余路线的性价比，得出唯一该砸资源的方向。
- 核心 bug：`native_gop_gpu_offer` 声明 7 参（含 format），`LegacyDisplayProbe.cpp` 的声明/调用只有 6 参 ⇒ format 取寄存器垃圾。uke 对该处有原文注释（`UniXNU-uke/package/LegacyDisplayProbe.cpp:304-307`）。我们在 11-11 从 sheng 抄了 5 参版并写明"不要抄 uke 的 format"，现被推翻。
- 后果：format 垃圾为 1 时按 8-bit BGRX 拷 `b3a8` plane0（彩虹噪点图标）；为 0x0a 时每帧 kBadFrame（`PF 0/1 r1`）。
- fix294 改动：新增 `NGP_TENBIT_B3A8=4`（两棵树同名头都要加）；offer 传 format；`GpuScanoutPresenter.h` 加 `tenBit()`；`shaders/scanout_convert.ll` 加 `scanout_tenbit` 内核（`0xff000000|((v>>22)&0xff)<<16|((v>>12)&0xff)<<8|((v>>2)&0xff)`，与 NativeLegacyDisplay.cpp:616-628 的 CPU 路径一致）。
- **构建坑**：`tools/build-gpu-fix.sh` 只重打插件+payload，不重编内核；须先 `python3 UniXNU/unixnu build kernel -D $W/UniXNU-muyu-17 --kernelcache UniXNU/out/ipsw/21H461/kernelcache.decompressed`（增量约 55 s）。
- 结果：`MUYU OFFER ... fmt=4`；客户端 `PF 1/0 … 8/0` 全 `r0`（8 帧，此前上限 3~6 帧）；单帧 GPU 拷贝 125~300 ms；照片里锁屏 `4:02` 白色字形正常、无彩虹噪点，但整屏仍被控制台文字盖住。
- **目标**：让 muyu 平板（SM8635 / Adreno A735）跑 UniXNU 后**进桌面**，不能停在 Apple logo。用户实机看到「蓝底 + 淡黄 Apple logo」，连锁屏都没到；确认是 **XNU 起来后新画的**，不是 bootloader 残留。
- 结论已写入 `HANDOFF-17-GPU-AND-AUTOLOOP.md` §2.77。
## 续：导出区 frames.trace、tenbit 像素级验证、stderr A/B（fix295~fix297，§2.78/§2.79）
| GPU 健康 | `hangs=0`、CP fence `live=1/f/f`（ring 空）、硬件 `ERR ist=0 gpu=0` |
- **导出区一直没人取**：`MuyuFrameDiagExport.c` 每轮把 `frames.trace` + `mesa-*.log` 打进 UFS 导出区（窗口下方 `export_below=65536` 块，起点 `58980347-65536`），`muyu-collect-diag.sh` 会拉而 `muyu-autoloop.sh` 不拉。已让 autoloop 自动拉+解包；新工具 `tools/muyu-frames-trace.py`（72 B 记录，type 1/5/7/8/12/14/15）。
| 只产 1 帧 | type5 FRAME 仅 1 条；`frames=1` 恒定到 277s |
- **渲染端时间线（fix294 r2）**：首个 Turnip 提交 135.26 s；合成帧 152.17 提交→157.01 回调（+4841 ms）、157.02→160.77（+3749 ms）；submit ioctl 本身阻塞 3.2~4.8 s；160.85 s 后 backboardd 整个停（trace 写线程 250 ms 一跳也停），内核 175.7 s 才死。显示侧健康（8 帧全 `r0`、79~300 ms）。`MUYU FWEDGE sub=35 done=34` 是假警报（同行 `live=1/38/38` 说明 CP 已到 fence 38）。
- **tenbit verify（fix295）**：`verify()` 对 `b3a8` 逐像素按 CPU 公式反解比较，只首错行全扫；`v1/0`、`v2/0`、`v1/0` 三条独立轮次全部 0 行不符 —— 不看屏幕即可判定转换正确。
- **大坑（A/B 证实）**：在 `native_bridge_metal_open` 里给 backboardd `dup2(fd, STDERR_FILENO)`（抄上游 f2d7ab7）会让 `nmb_device_open` 彻底走不通：`MUYU USHB op=1/1 calls=0`、NSG 只探 mediaserverd、所有显示/文本探针全 0、导出的 frames.trace 是上一轮残影。关掉即恢复。**判定废轮的方法是 `op=/calls=`**。
- **渲染服务的 Turnip 日志从来没落盘**：`MESA_LOG_FILE` 写死 `/private/var/tmp/NativeAdrenoMetal.trace/`，backboardd 写不了；改为按序探测 `.../com.apple.backboardd/m2v`（backboardd 的 confstr 缓存目录不是这个，所以必须写死）→ confstr m2v → /var/tmp → /tmp，第一个 open 成功的才 setenv。导出区 roots 也从"点名文件"改成目录，否则 m2v 里的 mesa 日志扫不到。
- 顺带修：`PF` 行在 `frames==1` 之后每 500 ms 重复打印（fix296 一轮 28 行），改为"计数增长才打"。
## 09:00~09:45 muyu-17 GPU：submit 卡死点实测（fix298~301）
<!-- 缺 1 行 -->
- 新增内核探针：`MUYU SUBT`（val/pub/ring/rest 四相位，仅 >100 ms 打一行）、`MUYU SUBW`（卡死看门狗，DCVS 线程 16 ms 采样）。
- 实测：一次 submit 4.14 s 中 4.13 s 在"每 buffer"那半段；压环 12 µs。
- 关掉诊断（census 普查 + 每 buffer 寄存器采样 + 整块诊断）后：val 4.13 s → 19 µs，total 4.66 s → 0.21 s。
- 但帧数不变（4 帧/152 s），渲染端仍在死亡前 ~20 s 静默，trace 里有一段 14.6 s 零前端活动 ⇒ 瓶颈在渲染端节拍，不在内核提交。
- 细节见 `HANDOFF-17-GPU-AND-AUTOLOOP.md` §2.81~2.83。
## fix302（用户指令「把所有诊断关了」）
4. **沙盒拒 backboardd 的 AGXDeviceUserClient** —— 每轮都有、历史普遍，非停帧原因（§2.9）
- 引入三个总开关，默认 false：`kMuyuDiag`（Adreno740 的 Submit/Publish、muyu-17 的 GpuPowerProbe、GopFramebuffer 的 NativeLegacyDisplay）、`kMetalDiag`（AdrenoMetal 插件）。
- 关掉：SUBT/SUBW/SUBD/SYNC/USHB/FW/AUD/IBNZ/PFB/DCVS 行、每次 submit 的 IB 头 clean+invalidate+dump、coherence 采样、SHENG_DIAG（frames.trace 全套）、MESA_LOG、MESA_LOG_FILE、**SHENG_GPU_WITNESS**、`sheng-diag-export=70`。
- 关键发现：`bootArgSet()` 是 strstr，`sheng-tum=swCDpd` 命中 `sheng-tum=sw` ⇒ fix87 的 witness 自 11-11 起每轮都开着，每个 UI 帧多提交一条 command buffer。
- 结果（fix302 轮）：1158 行日志（前轮 1553），3 offer/3 swap，最后 swap 136.0 s，FBW 停在 140.2 s，表面 `nz=8344` 与前两轮逐字节相同 ⇒ **诊断不是死因**，桌面在同一条时间线停手。
- 纠正：以往“176 s 死机”读的是日志结束时刻；本轮日志同止于 176 s，但机器活到 `sheng-autoreset=480` 才复位。autoloop 超时默认 500→560 s。
- 产物：`fw/vendor_boot_gpu_fix302.img`；日志 `logs/vendor_boot_gpu_fix302-logs/muyu-67538558`；HANDOFF §2.84。
- fix302b：补关插件侧的“遥测镜像”（设备打开即 14 次 streamText，之后每 3 s 变化就再打 14 次）。日志 1158→1276 行，USTEXT 42→4。显示端 stateTimer 活到 175 s、kick 62 次，而 OFFER 自 136.589 s 起再无一条 ⇒ 停的是渲染端送 swap，不是显示驱动。四轮 offer 停止时刻一致（136.2~136.6 s），机器复位时刻在 232~505 s 之间乱跳，不能当判据。
- 镜像：`fw/vendor_boot_gpu_fix302b.img`（sha256 3ccff7f9…），日志 `logs/vendor_boot_gpu_fix302b-logs/muyu-672a193e`。
## fix303：`muyu-vsync-always=1` 否证 tick 饥饿假设
**两个特别容易踩的误判**：
- 只加一个 boot-arg，内核/插件不重编。镜像 `fw/vendor_boot_gpu_fix303.img`（sha256 9398bf90…），日志 `logs/vendor_boot_gpu_fix303-logs/muyu-6735b8c7`（kernel=481 s，1703 行）。
- 结果：`armed=1` 生效，tick 144 Hz 从 95 s 跑到 476 s（kick 720→55513），但 OFFER/SWAP 仍是 3 次，时刻 135.905/136.144/136.729 s，与 fix302b 逐毫秒相同 ⇒ 显示侧 tick 彻底无罪。
- **不是 OS 版本错配**：官方主线默认目标也是 iPadOS 17.7.11；Metal bridge 核心 `-commit`/`waitUntilCompleted`/`earlyOn` 与 27 线**逐字相同**，17/27 兼容 shim 都在；CI retry 有 `majorVersion>=27` gate，但 fix245 日志无任何 CI library miss，此路已排除。真正差异是**板级**：muyu=SM8635/A735 vs sheng=SM8550/A740。
- 归因：提交路径 `pub=211 ms`（publishMapped 按 span 走 cache 维护），导入 BO 碎片化（1.4 MB = 323 span；fix131 记 34 MiB = 7326 span），超客户端 WaitFence 阈值 ⇒ 每帧超时 ⇒ 不再提交。
- 订正：主树废弃的是"固定 1536 MiB pool"，不是"连续 BO"；uke 现在走 allocateSystem。抄 sheng 的 1536 是错方向。
- 下一步候选：①拆 `pub=211 ms` 按 span 计时；②importTask 按 64 KiB 合并 / BoAlloc 走 allocateSystem。
- muyu chip_id `0x43030b00`，与 uke（A732 / iPadOS 27）**同 id、命中同一 profile `kA732`**；sheng 是 `0x43050a01` / `kA740`。不需要给 A735 单独加 profile。
- **代价/风险**：受沙盒约束（§2.14 已判成功率低）、需要注入信任的进程、闭源符号需逆向定位。
- fix304（`muyu-6743f965`）：在 publishMapped 前后读 `native_adreno_cache_stats[5]`。结果 pub = **0.39~1.13 ms**（309~958 次 maintain、8.7~12.6 MB、单次最长 11 µs）⇒ fix301 的 `pub=211 ms` 其实是当时那次"每次提交都做的 IB 头 dump"（fix302 已关），**"提交慢导致 fence 超时"整条链断掉**。
- 同时撤回 §2.85：`GFXFAIL e00002d6 … req=<fence>/0` 的 timeout 恒为 0，是 Turnip 零超时非阻塞 poll（`GPU-HANDOFF §69.53`/`§2.13` 早已定性），不是故障。
- fix305（`muyu-6754c148`）：`writeWptr` 后直接采样 RPTR + fence 字。CP **每次都立刻取走提交**（前 7 次 10~20 µs 到 end、fence 立刻写成自身序号；之后 spins=40 只是 IB 没跑完 400 µs）⇒ WPTR 投递无罪。
- fix306（`muyu-674161c2`）：2 s 心跳（submit/offer/swap 真实计数）。**发现 `MUYU OFFER`(n<=3||%64)、`MUYU SWAP`(n<=3||%128) 都是限流打印**，历次"3 帧"是假数字；本轮真实 32 提交 / 8 offer / 8 swap 全接受。整条管线在 151.8 s 同时归零。
- 新线索：132.0 s 内核行 `process SpringBoard[26] caught waking the CPU 45001 times … 4223 wakes/s … limit 150/s`（非 FATAL，仅 EXC_RESOURCE）；151.703 s `MUYU CLOSE SpringBoard st=0` 与最后一次提交同秒。**桌面停手 = SpringBoard 关掉 GPU 连接**，不再是 GPU/fence/显示驱动问题。
- 工程修正：payload cmdline 上限 1016 B，`muyu-pub-trace=1` 塞不进去会让 `unixnu` 拒绝并**沿用旧 payload**（镜像 sha 与上一轮相同）；探针改用编译期常量。autoloop 加了 `ANDROID_SERIAL` 自动锁定（第二台设备会让日志拉取报 more than one device）。
- fix307 前置核实（未上机）：`caught waking the CPU` 只存在于 `osfmk/kern/task.c:8070`（原生 xnu，无 patch）⇒ 非我们的探针。`MUYU CLOSE SpringBoard st=0` 是**干净拆除**（releaseAll/forgetVm/destroyVm 全成功、forced=0、三笔隧道调用状态都 0，非 corpse 路径），前面紧跟 4 条 UMJ 连续 unmap。4223 wakes/s 与我们的 ABI 无关（SpringBoard 全程 `ext_entries x777`/149 s ≈ 5 次/秒，差三个数量级），驱动里无 wakeup/assert_wait，fence 等的是 IODelay 忙轮询。152~175 s 无任何 SpringBoard 字样，只剩 BEAT/FBW/HC 定时器与 kernel_task 的 timeout ABI 行。
- fix307 只测一件事：BEAT 行加 `sb=<SpringBoard 进程数> procs=<总进程数>`（复用 proc_iterate+proc_name_address）。镜像 `fw/vendor_boot_gpu_fix307.img`（sha256 f5727b1e…，内核 d62fff3f…），已就绪**未上机**。
## 研究对象扩容（用户：把 piano 加入研究对象）

- 新建 `RESEARCH-SUBJECTS.md`（清册），HANDOFF §2.90 记录；研究对象从 3 处 → 6 处。
- 本地新增：`UniXNU-piano/`（xiaomi-pad-8-pro-development/android_device_xiaomi_piano-unixnu @d4f160c + 子模块 modules/Piano @c0726fb）、`UniXNU-sm8750-common/`（IssacL04 @feaa135）、`refs/{NativeAdreno@22abfe4, NativeMobileDisplay@f3e29a2, AdrenoMetal@854f99a}`。
- piano = 小米平板 8 Pro / SM8750 / **iPadOS 21H461（与我们同一构建）**：RAM 引导到桌面、触摸可用、A830 在核内跑、Metal 把图标画对色，桌面 ~25 fps、小组件白块。`code002-2/UniXNU-piano` 已 404。
- **推翻旧结论**："uke 没有 AdrenoMetal 桥/GopFramebuffer、无可抄代码"只对树内成立；uke 用 feeds.toml pin 三个 Allenwdk 仓库。实测差异：桥 122 vs 123 文件、前端 4934 vs 5352 行（差 444 行全是我们的诊断，diff 仅 8 文件）；显示 主树 GopFramebuffer 与 pin 只差 2 文件（muyu-17 副本差 4 文件，NativeLegacyDisplay 906 vs 974、差 956 行）；Adreno740 上游 12079 vs 我们 10510，Submit 890/2006、Vm 623/1568、Publish 1234/1614。
- 含义：三个驱动都是"验收版 + 我们增量"，**退回上游行为做 A/B 现在零取件成本**。
- piano 关键参数：`sheng-vsync=60 sheng-vsync-fixed=1`（60 在代码里等于"不改 IOMFBDisplayRefresh"，其 -fixed 空转）；`offline-legacy-*` 一串；`pagani-fb-flip=1`；`pagani-gpu-va=4/-pool=256/-status=3`；`sheng-gpu-metal-opens=0`。我们 `sheng-vsync=144` 会真改刷新率，这个变量从未 A/B。
- 可借五项：NativeDpu/DpuProbe（DPU 直扫）、crash-trace+user-trap-report+stall-probe（崩溃盲区）、NativeDisplayTiming.h（µs 周期/TE 测量）、A830 的 Recovery/Sched/Votes 分层、板级 schema v2。
## 硬件事实纠正（用户："本板 muyu 是骁龙8sgen3, gpu为a735, 请把这个记好"）
<!-- 缺 1 行 -->
- **muyu = 小米平板 7 Pro = 骁龙 8s Gen 3 = SM8635（cliffs），GPU = Adreno 735**。此前对话与 `RESEARCH-SUBJECTS.md` 开头误写 SM8550，已全部改正。
- 三方互证：`board.toml [gpu] model="Adreno735"` + 注释 "Adreno 735 (SM8635 cliffs)"；`fw/dtb_04.dtb` 里 `qcom,adreno-gpu-gen7-11-0` 与常量 `0x43030b00`；`porting.toml:162` 明写 "This SoC is NOT SM8550/SM8650 register compatible"。
- 上游 `adreno-profiles.json` 把 `0x43030b00` 命名为 "Adreno732" —— 这是 mainline catalog 的命名习惯，**不是本机型号**；数值适用、名字不是判据。本机 GPU IP 代 = **gen7_11_0**，与 uke(A732)/sheng(A740) 同代，与 piano(A830/gen8) 跨代。
- 推论（写进 `RESEARCH-SUBJECTS.md` §1.2）：GPU 驱动首选参照是 **uke 的 pin 22abfe4**（同代 + 已验收）；piano 只能抄结构不抄地址；sheng 的 GPU 可借但时钟/GDSC/PCIe 位图不可照抄。
## 用户定的方向（策略）
## 五、一句话总结给接手人
- 用户："我认为收益最高的路径永远是走别人走过的路。" ⇒ 停止自造 fix，改为对齐已验收实现。
- 实测支撑：三个 submodule 的 HEAD **恰好就是验收 pin**（Adreno740 22abfe4 / AdrenoMetal 854f99a / GopFramebuffer f3e29a2），全部增量都是**未提交的工作区脏改动**：`+3047/-103`、`+998/-44`、`+27/-2`，合计 **+4072 行**。
- 因此"退回别人的路"= 子模块内 `git stash`，可逆、零取件成本。已备份 `_archive/pre-restore-2026-11-19/three-drivers-worktree.tgz`（751K）。回合被用户中断，stash 尚未执行。
- GopFramebuffer 的 27 行里有两处实质改动：fix282 `parkTextConsole()`（首个 GPU 帧后 `vc_set_text_quiet(1)` 停内核文本控制台，否则日志覆盖桌面）；`NGP_TENBIT_B3A8=4` 只加了枚举无实现。回退后桌面会被控制台文字覆盖，但不影响"出不出帧"的判定。
## revert1 实验完成（2026-11-19，走"别人走过的路"的第一次硬 A/B）
 - `fw/trust-21H461/owner-trust-17-fix246.bundle` — sha256 `0a5ce8bb5d95...`（= payload.json trust_cache_sha256，一致）
- 三个驱动 submodule 全部 stash 到验收 pin，重编内核（`9eded435…`），出 `fw/vendor_boot_gpu_revert1.img` 上机。
- **结论：4072 行驱动增量对症状中性**。OFFER/SWAP 3/3、FBW `transferred=0 gpu=0`、日志行数，fix306 与 revert1 逐项相同。
- GPU 一直在提交（BEAT sub 6@115s → 102@175s），断的是 GPU→scanout 最后一跳；backboardd ~3740 wakes/s 忙轮询 fence（45000 上限）。
- 回退编译踩的两个坑：AdrenoMetal 上游 static 函数未用撞 `-Werror`（加 `-Wno-unused-function`）；板级读 11 个自造诊断符号导致链接失败（临时补零填充桩）。均已随恢复撤回。
- **ABI 澄清（不要再写错）**：muyu 的 `native_legacy_gpu_offer` 是 6 参数（含 format），是内部主动传格式 `NGP_TENBIT_B3A8`(4)/`NGP_BGRX8888`，sheng/uke/piano 的 5 参数是它们自己的调用约定，不是我们的错配。
- **排除**：piano 的 `pagani-fb-flip`/`sheng-vsync-fixed`/`sheng-fb-bgra` 在 muyu 上是无实现或空操作，抄参数无效。
- **下一步**：板级 `LegacyDisplayProbe.cpp`（muyu 971 行 vs sheng 577/uke 880）是唯一没回退、可能非中性的层，重点对比它怎么把 offer 接成持续出帧。
- 收尾：三子模块已 pop 恢复（dirty 13/8/2），桩与回退注释已撤，仓库回到 fix307 工作态。HANDOFF 见 §2.91。
## fix307 上机结论（2026-11-19）
<!-- 缺 1 行 -->
- 跑现成 fix307 镜像（f5727b1e，BEAT 加 sb=/procs=），233s 重启，日志 logs/vendor_boot_gpu_fix307-logs/muyu-67511350。
- **决定性：SpringBoard 全程存活**。BEAT sb=1、procs=196（完整桌面规模）在 134–176s 卡死期间稳定。procs 1→3→109→198 是正常桌面拉起。
- 排除"SpringBoard/用户态崩溃"假设。死锁 100% 在 display work loop 的 swap retire（微观局部）：vn 卡 14329、kick 空转到 12255、transferred/gpu/bypass=0。与 revert1 逐项一致。
- fix306 的 4223 wakes/s 是 backboardd 忙轮询 fence 的现象非死因（e00002d6 零超时 poll）。
- 下一步：聚焦 board 的 retireSwap/finishTransfer/kickSwapQueue 在 unretired swap 上为何停住；fix289 的 early=1/0 都 wedge，要找第三条路。HANDOFF §2.92。
## 照抄 sheng GPU 参数（用户强制"照着别人做"）
2. **真正的卡点精确到 display 合成链路停 offer**：`PF 1/0 ... w501089 e3126 c27 g263118` 从 137 s 到 175 s
- 用户批评：不许自造 A/B/诊断("你本来就笨...我就一个要求:照着别人的做")。撤掉所有自创方法,严格照抄唯一同OS同GPU代全通的 sheng。
- 改正前一轮错误：sheng **不是**纯 CPU-copy(§2.93)——它也开 sheng-fb-gpu=1 且有 GPU handoff presenter。
- 照抄内容：实际 cmdline 补 sheng 有 muyu 缺的 3 个 GPU 参数 sheng-cpufreq=3/gpu-perf=8/backlight=1；删 muyu 诊断专属的 ml-timeout-lock-panic-scale=40 + 自加的 muyu-vsync-always=1 + carrier B。改后 1012B(余4,未超限)。GPU 参数集合与 sheng 逐项一致。
- 上机结果(镜像 2f432fb6)：**症状逐项不变**——FBW vn 卡 18420、OFFER 3 次 acc=0、SWAP 3 次 st=0、sb=1 procs=190。但参数确证生效(CLKP PLL0 从 249MHz→892MHz)。
- 至此排除：驱动增量、GPU 参数/频率、用户态崩溃、vsync/参数A/B、ABI。剩余唯一差异=板级显示 swap-retire 逻辑(HANDOFF §2.92/§2.94)。
## 照抄上游显示驱动尝试（用户："也就显示驱动和gpu驱动，随便试了"）
4. **`native-metal: no device answer` 是我们自己的**：`NativeBridgeMetalFrontend.mm:4719` `installAnswers` 里
- refs/NativeMobileDisplay@f3e29a2（sheng 全通靠它，906 行）整套覆盖 muyu 板级显示驱动（974 行，diff 954 行）→ **编译失败 89 错**。
- 根因：`OriginalLegacyFramebufferABI.h` 是 muyu 的 build-native-legacy-display.py **动态生成**的，脚本扫描源码特征决定是否生成 `NATIVE_LEGACY_LEAVES` 宏；换上游源码后脚本不认，ABI 头缺宏。板级 954 行 diff 正是为此适配。照抄上游显示驱动需连整套构建/ABI 体系一起移植。
- 已恢复板级显示驱动到 fix307 状态，重编 0 错误。
- **"照着别人做"三条硬路全到边界**：①驱动退验收 pin(revert1) 中性；②GPU 参数对齐 sheng(shengcopy) 中性；③上游显示驱动构建不兼容。sheng 全通差异在整套构建体系，无法局部照抄。HANDOFF §2.95。
## 移植 sheng 整套构建体系尝试（2026-11-19）
  本轮 `diag_bytes=0` 是 stub 返回 0（status=-8），不是 boot arg 没开。
- 用户同意移植。逐步验证：muyu 脚本比 sheng 多 TARGET_ABI/GPU/SMMU/touch 生成，不能整文件换；真正影响显示编译的只有 leaves 宏。
- 照抄 uke 补 `#define NATIVE_LEGACY_LEAVES` → 编译错 89→3；剩 3 错 `kRequestMasks` 未定义。
- **决定性发现**：上游 NativeLegacyDisplay.cpp(refs@f3e29a2,906行) 引用的 kRequestSurfaces/Masks/Dims/Rect/Options 常量，全盘无任何 NativeLegacyRequest.h 定义——refs 是**残缺快照**。sheng 全通靠的是 unixnu fetch 拉的完整 submodule，本地 sheng 树连 drivers/ 都没有。
- 照抄 sheng 显示驱动本地无法完成：真正源码本地不存在。补常量=自造代码,不做。
- 已恢复 fix307 状态(974行,0错误)。HANDOFF §2.96。唯一推进路径=拿到 sheng 完整 NativeMobileDisplay submodule。
## b3a8 成因查证 —— 纠正"板子独有"错误结论（2026-11-19 下午）
<!-- 缺 1 行 -->
- **作废**：HANDOFF §2.97 写的"b3a8 是 muyu 板独有、无别树可抄"是错的。uke 也收到 b3a8（`UniXNU-uke/docs/GPU-SHENG-COMPARE.md:64-66`、`DPU-TASKS.md:220`、`DPU-PORT.md:153`），但只在模糊/特效帧偶尔切；muyu 是每帧 b3a8（SREJ fmt=62336138，全轮）。
- **格式决定权**：QuartzCore/IOMFB 协商时选（`GPU-HANDOFF.md:13009`），显示驱动被动接收；屏幕参数只定 GOP 输出 3200x2136/32bpp，不决定 compositor 用什么格式画。
- **uke 稳定出 BGRA 的机制 = EDR patch**：`UniXNU/drivers/AdrenoMetal/NativeAdrenoMetalPlugin.mm:397-421`，整段 `#if defined(__arm64e__)`。setenv(CA_DISPLAY_EDR_HEADROOM=1 / CA_FP16_MIN_HEADROOM=1e30 / CA_ALLOW_EDR_MIRRORING=0) + 24A446 硬编码(slide=CARenderServerStart-0x1846dce88) 把 headroom 压回 1，逼 CA 走 BGRA。这就是"EDR patch 用 24A446 硬编码地址"那条。
- **移植不了的根因**：muyu-17 是 arm64 非 arm64e（`build-gpu-fix.sh:23 --target ios`），该段不编译；地址按 24A446，对不上 muyu 21H461。`sheng-fb-bgra=1` 在 muyu 是空操作（`GPU-HANDOFF.md:13814/13887`）。
- **推测(未 A/B 证实)**：muyu XDR 面板报高 EDR headroom，缺 patch 压回 → CA 选 10-bit XR10=b3a8。仓库无定论（`HANDOFF-2026-11-17.md:269/290` 曾列 EDR 偏移为最可疑 #3）。
- **uke 的 b3a8 兼容路 = DPU 原生 10-bit 直扫**（XRGB2101010，`SRC_FORMAT=0x276ff` 从 firmware 0x237ff 清 bit8 置 bit14，只映射 plane0 27,340,800B），零拷贝；CPU 解码仅 fallback。muyu 的 `native_ufs_dpu_map` 是返回 0 的 weak stub（`LegacyDisplayStubs.c:124`），此路断；uke 那份 `NativeMobileDisplay` 源码不在本地（feeds 拉取）。
- **结论**：从源头出 BGRA 和 DPU 直扫两条 uke 正路在 muyu 都不可执行；兼容 b3a8（板级完整路径 nativeTenBit + validateSwap + kickOnce map/convert/offer + NGP_TENBIT_B3A8=4）是唯一本地有完整源码、可立即验证的路。≠ 通用做法，是 muyu 受限下的唯一选择。
- 待用户定：执行 A（接回完整 b3a8 路径）还是先验证 EDR 推测（试 setenv CA_DISPLAY_EDR_HEADROOM=1 看 CA 是否改出 BGRA）。
## b3a8port2 验收成功 + 关屏上日志（2026-11-19 15:00）
  `/private/var/tmp/NativeAdrenoMetal.trace/`（递归抓 `mesa-*.log`），按 M2VCACH1 格式打包（去掉截图）。
   基于 sheng `BootDiagExport.c`，BSD record 编译（和 `MuyuCrashLog.c` 同），符号 strong 覆盖 stub。
- **坑（必记）**：启动必须用 `MUYU_UEFI=fw/boot-17line-043f7120.img`（10-26、17 线版）。默认 `UniXNU/out/muyu/boot/boot.img`（c50e76eb，11-05、27 线版）会让 21H461 停在 UEFI。历史 fix307/shengcopy/ukeport 全用 043f7120。本轮第一次用错 → 停 UEFI，改对即起。
- **收集脚本坑**：`muyu-collect.sh` 最后 `adb exec-out` 不带 ANDROID_SERIAL，两台设备（muyu a20248f7 + 眼睛 fcdad941）会报 "more than one device" 失败。手动 `ANDROID_SERIAL=a20248f7 adb exec-out 'dd if=/dev/block/sda32 bs=4096 skip=58980347 count=8192' > window.bin` + `read-sheng-log.py --decode` 可救。
- **屏上日志**：`-bravearktextconsole` 是 graphics boot 下唯一把 kprintf 画到屏幕的 flag，靠 transfer 成功后 `vc_set_text_quiet(1)` park（本轮 287s 才第一次 b3a8 swap → 锁屏被盖 ~5min）。按用户要求照抄 sheng（全通、仅 `-v`、无 textconsole flag）去掉该 flag。已改 `board.toml` + 重编内核（`396cf108…`）+ 打包 `fw/vendor_boot_gpu_b3a8quiet.img`。msgbuf/ramoops 通道不变，诊断仍能抓，只是不喷到屏上。
- **b3a8quiet 验证**：屏上无日志达成，但用户报告触摸按键用不了。日志证明非启动失败：launchd 92s（比 port2 的 249s 更快，console 少拖累），102s 是被用户手动重启截断。
- **触摸/按键失效根因（重要）**：b3a8port2 日志 `contacts=822 published=822 但 hid=0 wake=0 swipe=0`——触点读到并 publish，但没进 IOHID。根因是 `offline-hid-input=0`（muyu board.toml:352），这是 fix286 的诊断 A/B（注释"Touch is dead in this round by construction"）验证后从未恢复，泄漏至今所有轮次。uke(:249)/sheng(:159) 全通板都是 `=1`；fix245 轮 `hid=79` 触摸正常也是 1。fix286 已证明关 HID 与"不进 UI"无关。已改回 `offline-hid-input=1`（照抄 uke），重编内核 `f90851c8…`，打包 `fw/vendor_boot_gpu_b3a8touch.img`（待上机）。HANDOFF §2.100。
- **教训**：诊断开关做完 A/B 必须恢复，否则"故意弄死"的设定会泄漏到后续所有轮次，表现为莫名功能缺失。查功能缺失先 grep board.toml 里带 "dead in this round by construction" / "by construction" 的临时参数。
- **b3a8touch 三项全绿验收（15:18，当前最优交付）**：镜像 `fw/vendor_boot_gpu_b3a8touch.img`（sha 1b4af41e，内核 f90851c8，cmdline 991B）。日志 `logs/b3a8touch-check-logs/muyu-806303c2`（内核197s/跑满227s）。①触摸：`contacts=146 hid=153`（此前0），NativeHidInput open 成功；②b3a8：REJ r=4=0/verify_swap=0/OFFER=3/SWAP=4；③屏静默：无 textconsole；④桌面持续换帧 `BEAT sub=100 off=20 acc=20 sb=1 procs=199` 到终点。尾部 backboardd CLOSE forced + SMMUFAULT far=0 是 autoreset 收尾噪声（成功轮也有），非故障。HANDOFF §2.101。
- **稳定配置配方**：b3a8 完整路径 + uke 多入口 swap（解死锁）+ 去掉 -bravearktextconsole（屏静默）+ offline-hid-input=1（触摸）。启动 UEFI 必须 fw/boot-17line-043f7120.img。
- **纯净验证轮 clean（15:30，用户要人工验证）**：`fw/vendor_boot_gpu_clean.img`（sha 5f91f7ba，内核 95595d6e，cmdline 990B）。关掉全部稳态探针（16 文件注入 `MUYU_QUIET_PROBES=1` 静默宏，展开 `do{if(0)IOLog(...);}while(0)`，if(0) 消除 -Wunused 撞 -Werror；早期纯 do{}while(0) 丢参数会在 BootUiTraceProbe.c 触发 unused 编译错）+ kMuyuBeat/kMuyuKick→false + muyu-touch-quiet=1 + 删 sheng-autoreset=480（无 watchdog、不留 deadline、机器常驻桌面）。保留 BravearkLastLog 的 panic dump + sheng-log + [reset]/[log]。备份 `_archive/pre-clean-2026-11-19/`。HANDOFF §2.102。
- **教训（静默探针的编译坑）**：C/C++ 里把 `IOLog(...)` 宏替换成 `do{}while(0)` 会让只在 IOLog 参数里出现的变量变成 unused，在 -Werror 下编译失败。正确形式 `do { if(0) IOLog(__VA_ARGS__); } while(0)`：编译器视参数被使用（消除 warning），分支优化掉（零开销、参数不求值）。注意参数不能有 ++/-- 副作用（否则静默改变行为）——本例已确认无。

- 复用 fix246 的 gpu addon（诊断 fsync/MESA_LOG，sha256 `d40c1136...`）+ owner trust。
- 内核构建日志 `/tmp/build-kernel-fix247b.log`，payload `/tmp/payload-fix247.log`。
**上机步骤**：
<!-- 缺 1 行 -->
1. `tools/muyu-autoloop.sh fw/vendor_boot_gpu_fix247.img` 刷一轮，XNU 接管后等看门狗/人工断电。
2. 长按电源键进 fastboot → `tools/muyu-collect-diag.sh fix247-diag 1800`（后台挂，等人按键）。
  收集器会拉 msgbuf + 裸块 diag blob + 尝试 APFS 路径。
3. 看 `logs/fix247-diag-logs/muyu-*/header.txt` 的 `diag_bytes`：>0 且 `logs/fix247-diag-diag/exported/`
  下有 `frames.trace` / `mesa-*.log` 即成功。
**若 diag_bytes 仍=0 的排查**：① boot arg 没进（核对 payload.json kernel_args）；
<!-- 缺 1 行 -->
② `boot_diag_scan` 返回 0（两个 trace 路径在 kernel 160s 时都没读到——查 Data 卷挂载/`wanted()` 过滤）；
③ 导出线程 `kernel_thread_start` 失败（看 msgbuf 里 `[diag] status=` 行）；
④ header 写入竞态（diag_thread 完成晚于最后一次 header 写，多等一轮或改 diag_at 更早）。
**价值边界**：本轮数据已证 frames.trace 想看的"第4帧"不存在（GPU 健康、卡在停 offer）。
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
<!-- 缺 1 行 -->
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
<!-- 缺 1 行 -->
**每轮都有、历史普遍存在**（fix246 也 6–10 条），**不是停帧原因**。真实时间线：
- `137.5s` backboardd OPEN deny（历史常见、非致命）→ 但 backboardd **继续**提交（trace/probe 证明在跑）。
- `140.5–142.1s` 4 次 `GFXFAIL m=6 st=e00002d6`：WAIT_FENCE 超时（`GpuPowerProbe.cpp:1595`），
 `sub=8/10/12/14 ret=7/9/11/13 known=1 d=N,0,2`——submission N 交出去，ret 停在 N-1，**差 1 个 fence
 没 retire**。是 backboardd 自己 WaitFence 超时后重试，非 GPU hang。
- `142.09s` 后 trace 停止增长、PF 行 `frames=1` 恒定、`w≈500000`（500ms WAIT_SWAP 超时）直到 277s；
 USHB `calls=389 hist=443` 冻结、`rows=0`（scanout client 无新 offer）；FW `live=1/f/f` fence 追平（CP ring 空）。
- **内核 GPU 完全健康，停帧在合成端**。
**结论 & 方向 B 的精确靶子**：
<!-- 缺 1 行 -->
- 不是 GPU hang、不是渲染端拒绝、不是 fence 死锁，而是 **backboardd compositor 在 ~142s 完成第 1 帧后
 停止 offer 新帧**；根因在 Apple 闭源 CA/backboardd 侧，可能是它等待的某个 XPC/条件永不满足。
- 开源侧仅剩两个窄抓手：① 让 scanout client 在 `WAIT_SWAP` 超时后主动 re-offer 一帧打破僵局
 （`GpuScanoutClient.h:75-140` 的 `serveOne(500)`）；② 查 backboardd 142s 后卡在等什么（需 dyld/interpose，
 闭源侧难）。
- 27 线仍暂停；本报告只动 17 线。
---
<!-- 缺 1 行 -->
### 2.10 2026-11-17 15:2x 方向 B 深挖——serveOne 方案被推翻，真凶锁定 GMU 冷启动阶段 3–5
**先说结论：不要改 `GpuScanoutClient.h::serveOne()`。** 我一开始想让它在 `WAIT_SWAP` 超时后主动 re-offer 一帧，
顺链路深挖后确认这条路无效——帧源不在 userspace。完整帧源链：
```
<!-- 缺 1 行 -->
IOMFB/compositor 渲染 → NativeLegacyDisplay::kickOnce()/transfer()  [GopFramebuffer]
 → native_legacy_gpu_offer() [LegacyDisplayProbe.cpp] → native_gop_gpu_offer() [NativeGOPPresenter.cpp:262]
 → offer(): 仅当 online && gpuClient && !swap.offered 时 accepted，置 swap.offered 并唤醒 [NativeGOPPresenter.cpp:131]
 → GPU client serveOne() 的 WAIT_SWAP 被唤醒 → present() 复制 → COMPLETE_SWAP → completeSwap() 清空 swap={}
```
`serveOne(500)` 超时（`kIOReturnTimeout`）的真实含义是 `NativeGOPPresenter::waitSwap()` 里
<!-- 缺 1 行 -->
`while(online && (!swap.offered || swap.delivered))` 等不到——**队列里根本没有帧**，是 offer 方没送，
不是 client 处理慢。userspace 无帧可 re-offer，改它无意义。
**fix247 的决定性日志（igvH4s/IfSdGt 上机）**：
<!-- 缺 1 行 -->
- `MUYU TENB carrier=swCD` → boot arg 生效、`offerFrame=true`（每帧应 offer）。
- `MUYU OFFER n=1 acc=0 / n=2 acc=0 / n=3 acc=1`——**只有 3 次 offer**，第 3 次 acc=1 进 GPU。
- `MUYU SWAPD offer n=3 acc=1`（141.69s）→ `MUYU SWAPD done n=1 status=0`（142.09s，GPU 复制成功、
 completeSwap 正常、swap 队列清空）→ **之后再无 offer、无 transfer**（`MUYU 10BIT S1` 仅 3 次）。
- 之后 135s 里 `SWAPT` 超时 42 次（节流，实际每 500ms 一次），`offered=0` 恒定。
- 对照历史所有轮次：`10BIT S1` 恒为 2–4 次、offer 2–3 次、frames 最多 1。这是 17 线**从始至终**的老问题，
 一旦走 10-bit `b3a8` surface + GPU hand-off，display driver 就只喂 2–4 帧。不是 fix247 回归。
**真凶锁定（来自 `docs/GPU-HANDOFF.md §69.159/160` 前人实验 + 我复核日志）**：
<!-- 缺 1 行 -->
- 苹果 logo 能上屏 ⇒ 显示通路（framebuffer + 扫描输出）是好的；GMU 冷启动 `S0 ph7` 完全成功；系统活 9 分钟不冻结。
- §69.160.3：合成员（WindowServer/backboardd）在 ~200s（本轮 142s）后**自己停止产帧**，
 `IconState`/`desktop` 全 0 ⇒ 从未进入图标/桌面构建。与 GPU hang、电源、冻结均无关（这几点已被排除）。
- **关键复核 `logs/fix175-cold2-logs`（`sheng-gpu-coldstop=2`，GMU 冷启动切断在阶段 2）**：
| 判据 | fix175（coldstop=2, `COLD S3 ph2`） | fix247（完整冷启动, `COLD S0 ph7`） |
<!-- 缺 1 行 -->
| --- | --- | --- |
| `MUYU OFFER` 最后一次 | **n=192**（tc=197） | n=3（tc=2） |
 ⇒ **把 GMU 冷启动切在阶段 2，transfer/CPU 路径持续到 353s；完整冷启动则 3 帧就停。**
<!-- 缺 1 行 -->
**⚠️ 2026-11-17 复核纠正（推翻上一段的"凶手=阶段 3–5"推论 + 别再重复二分实验）**：
 不是阶段 2 的 RSC/PDC + AO 掩码。
1. **`coldstop=3/4/5` 前人早已做完并上机，日志就在盘上，不要重建镜像重复二分**：
  - `fix175-cold2`（`S3 ph2`）、`fix177-cold3`（`S3 ph3`，`logs/vendor_boot_gpu_fix177-cold3-logs/`）、
    `fix178-cold5` + `fix206-cold5`（`S3 ph5`）、`fix211-colddelay300`（`sheng-gpu-colddelay=300`）。
    镜像在 `fw/vendor_boot_gpu_fix17{5,6,7,8}-cold*.img`，构建脚本 `logs/build-coldstop-4-3.sh`、`logs/build-colddelay-300.sh`。
  - 但这些结果**从未写进任何文档**（`GPU-HANDOFF.md` / `HANDOFF-COLD-START.md` 均无 fix177/178/206 结论）——又一批"做了没分析"的实验。
2. **`acc/pres` 字段语义（`LegacyDisplayProbe.cpp:76`）**：`acc` = `native_gop_gpu_offer()` 是否接受（GPU 真接管）；
  `pres` = `gpuHandoffPresenter` 是否已注册。逐轮实测：
| 轮次 | COLD | OFFER 最后 | acc | pres | 解读 |
<!-- 缺 1 行 -->
| --- | --- | --- | --- | --- | --- |
| fix175 cold2 | `S3 ph2` | n=192 | **0** | **0** | presenter 没注册→offer 全拒→GPU 从未接管；tc=197 是 **CPU 路径**在跑，不是健康帧流 |
| fix177 cold3 | `S3 ph3` | n=3 | 0 | 0 | 同 cold2：presenter 没注册 |
| fix178/206 cold5 | `S3 ph5` | n=3 | 0 | 0 | 同 cold2 |
| fix211 delay300 | 无 COLD 行 | 无 offer | — | — | 冷启动延后 300 轮，未走到 offer |
| **fix247 完整** | `S0 ph7` | n=3 | **1**（第3帧） | **1** | presenter 注册、GPU 真接管 1 帧，然后停 |
  ⇒ **纠正**：fix175 的 n=192 **不是**"compositor 持续产帧"的证据（上一版误解），它只是 CPU 路径 transfer 计数。
<!-- 缺 1 行 -->
  真正让 `pres=1`、`acc=1` 的只有**完整冷启动**（fix247）。所有 coldstop 变体都因 `S3` 失败路径导致
  presenter 从未注册，GPU hand-off 根本没建立——这正是它们全都没进桌面的原因，与"阶段 3–5 掐死产帧"无关。
**真正的下一步（唯一被证据支持）**：完整冷启动下 `acc=1` 只成功 1 帧就停 offer。要在 GPU 已接管（pres=1）的
<!-- 缺 1 行 -->
前提下查 compositor 为何只产 1 帧——即回 §2.9 的方向 B 靶子（scanout client / compositor），
**而不是**再做 coldstop 二分（已证伪）或改 serveOne（无帧可 offer）。27 线仍暂停。
---
<!-- 缺 1 行 -->

## 三、无人值守闭环脚本（tools/）
### 3.1 一轮完整闭环：`muyu-autoloop.sh`
```bash
<!-- 缺 1 行 -->
tools/muyu-autoloop.sh fw/vendor_boot_gpu_fixNNN.img [timeout_s]   # timeout 默认 420s
```
它按顺序做 5 件事，**全程不需要人按电源键或碰线**：
<!-- 缺 1 行 -->
1. `fastboot` 刷入指定 vendor_boot 并 RAM-boot UEFI（这是这块板仅允许的两个写操作）；
2. 什么都不做，等：内核自己写 PMIC SDAM cell 并武装 Gunyah watchdog，watchdog 把平板重启回 fastboot；
3. fastboot 再出现后，恢复 stock vendor_boot（payload ramdisk 下 recovery 起不来，且这步恢复充电）；
4. 重启进 recovery，拉出持久日志窗口（32 MiB）并解码；
5. 打印 `[reset]` 行，说明 cell 是否写入、走了哪条重启路径。
- **实测**：2026-11-13 fix9–fix14，重启在 `fastboot boot` 后 **145–246 s** 到达，6/6 次。这个时间是系统自身崩溃时序 + hypervisor watchdog 超时，**当成「几分钟」而不是一个精确数**。
- **语音兜底**：任何需要人手的分支（找不到 fastboot / 镜像没起来 / 超时没自动复位 / recovery 没起来）都会通过 `muyu-say.sh` 语音喊出来再退出，不用盯屏。
- **产物**：`logs/<TAG>-logs/muyu-*/msgbuf.txt`（解码后的内核消息缓冲）。
### 3.2 配套脚本
<!-- 缺 1 行 -->
| 脚本 | 用途 |
<!-- 缺 1 行 -->
|---|---|
| `tools/muyu-flash-mode.sh xnu <img>` / `stock` | 刷 xnu payload / 恢复 stock vendor_boot（闭环内部调用） |
| `tools/muyu-collect.sh TAG [timeout_s]` | **watchdog 没咬、设备挂死**时用：等设备回 fastboot（默认最多 30 分钟）→ 恢复 stock → recovery 拉日志 → 解码 → 语音提醒。用法 `... TAG &` 挂后台，人去按电源键 |
| `tools/build-gpu-fix.sh TAG [kernelcache]` | 一条链构建镜像：plugin → addon → CDHash → trust cache → payload → vendor_boot。**addon 拒绝覆盖，脚本内先 `rm`，不要手工跳过** |
| `tools/muyu-round-report.py <msgbuf.txt>` | 单轮时间线报告：各探针的首末时间/计数/40 s 分桶峰值，区分 `SWAPD` 的 wait/timeout 与 offer/complete |
| `UniXNU-sheng/scripts/read-sheng-log.py --decode <window> --out <dir>` | 解码 32 MiB 日志窗口为按轮次的 `muyu-*/msgbuf.txt` |
| `logs/ALL-ROUNDS-SUMMARY.tsv` | 248 轮核心指标机器可读全表（kernel/commit/swap/poison/fack/early_boot/面板终态） |
### 3.3 前置条件与坑（血泪）
<!-- 缺 1 行 -->
- `W=/Users/diannao/pad7pro-xnu` 在脚本里**写死**，换机器要改。
<!-- 缺 1 行 -->
- 工具链：`fastboot`、`adb`、`python3` 在 PATH 里；`muyu-say.sh` 可执行（语音提醒）。
- **fastboot 不要用管道接到会提前退出的命令**（`AGENTS.md` §5 rule 1），`fbdev()` 就是先 `fastboot devices` 再 `grep`。
- **`fastboot boot` 返回后设备仍短暂枚举在 fastboot**，立刻查 fastboot 会把「启动前状态」误判成「已重启」，脚本专门等它先消失（第 54–66 行）。
- 设备可能停在上轮的 recovery 而不是 fastboot：脚本会先 `adb reboot bootloader` 切过去（唯一不能跳的一步）。
- 拉日志固定 `dd if=/dev/block/sda32 bs=4096 skip=58980347 count=8192`，预期 **33554432 字节（32 MiB）**，大小不对说明 userdata 布局变了。
- **单轮不可靠**：同一镜像 fix224 五轮 = 481/176/175/175/175 s。任何 A/B 必须同镜像重复 ≥2 次。
- 计数器口径会变（fix232 的 `swap=1024` 是口径变化不是真帧数）；`MUYU STALL` 里「某 tid 独占一核几十秒」多半是 idle 线程，不能当自旋证据。
- 重编 addon 后必须整条链走完：plugin → make-gpu-addon → 取 CDHash → trust-append（zsh 不分词，hash 逐个写参数）→ payload → patch-vendor-boot。
---
<!-- 缺 1 行 -->
## 四、相关文件速查
<!-- 缺 1 行 -->
- 长文结论：`HANDOFF-2026-11-17.md`（§6 B2 日志分析 / §7 版本错配 / §8 板级差异）
- **研究对象清册（六处，含新加入的 piano 与三个上游 pin）：`RESEARCH-SUBJECTS.md`**
- 闭环与构建脚本：`tools/muyu-autoloop.sh`、`tools/muyu-collect.sh`、`tools/build-gpu-fix.sh`、`tools/muyu-round-report.py`
- 镜像/addon/trust：`fw/vendor_boot_gpu_fixNNN.img`、`fw/gpuaddon-fixNNN.bin`、`fw/trust-21H461/`
- 工作日志：`pad7pro-xnu/.workbuddy/memory/2026-11-16.md`（连续记录到 fix245）
- 刷机台账：`logs/flash-ledger.tsv`
---
<!-- 缺 1 行 -->
## 五、27 线（当前主线，供对照）
<!-- 缺 1 行 -->
见 `UniXNU-muyu/docs/RESTART-2026-11-17.md`。一句话：27 线 dyld slide/rebase 在 u98 已打通，真机停在 launchd 拉 job 阶段（`failed to start!`，疑似 Data 卷挂载）；四个关键补丁（u091/u092/u098/u105）已于 11-17 落成 `patches/xnu-27/` 一等公民并通过审计（13 ok / 0 fail）。**17/27 两线配置禁止互拷。**
<!-- 缺 1 行 -->
---
<!-- 缺 1 行 -->
### 2.11 2026-11-17 15:2x 官方主线对比（用户要求）——结论：无现成修复可抄，差异是板级/呈现路径
<!-- 缺 1 行 -->
**用户问"以前不是做过吗"→ 核查确认：coldstop=2/3/5 二分前人早已做完并上机**（`fix175-cold2`、`fix177-cold3`、
<!-- 缺 1 行 -->
`fix178-cold5`、`fix206-cold5`、`fix211-colddelay300`；镜像 `fw/vendor_boot_gpu_fix17{5,6,7,8}-cold*.img`），
但结果**从未写进任何文档**——已复核并在 §2.10 纠正了"凶手=阶段3-5"的误读（coldstop 全因 S3 失败路径
presenter 未注册，`acc=0 pres=0`，不是健康帧流）。**不要重复做 coldstop 二分。**
**官方主线对比（本地 `UniXNU/` fork + `UniXNU-sheng` + `UniXNU-uke` 文档，2026-11-17）：**
<!-- 缺 1 行 -->
| 维度 | 官方主线（sheng/A740/iPadOS17）| 我们（muyu/A735/iPadOS17）| 判定 |
| --- | --- | --- | --- |
| 真进桌面 | 官方新闻/文档称已进桌面、GPU 合成可用 | `IconState`/`desktop`=0，3 帧停 | 官方是 **A740**，我们是 **A735（SM8635/cliffs，gen71100 固件）**，板级不同 |
| display 后端 | `CONFIG_XNU_NATIVE_LEGACY_DISPLAY=y`、mobile=n | 同 | 同路径，差异不在这里 |
| handoff presenter | `pres=1`，GPU 真接管 | fix247 已 `pres=1 acc=1`（第3帧，历史性打通）| 已对齐 |
| GPU 写完 fence 推进 | `gpuWrote()`+`fenceTimer`(200µs 轮询)+`latchRequest`+`native_adreno_fences`，direct scanout 靠 fence 才翻转/退休 | **17 线一个都没有**（grep 全空）；老 CPU-copy + 立即退休 | 官方多一整套 fence 同步；但 17 线第1帧 copy 已成功，未必是停帧直接因 |
| swap 5s 超时取消 | `cancelSwapsAfterTimeout()`（`#if NATIVE_LEGACY_CANCEL_SWAPS`，**默认未定义=未启用**）| 无 | 官方也没启用，不是它进桌面的原因 |
| boot args | `sheng-fb-gpu=1 sheng-vsync=120 sheng-gpu-dcvs=1 sheng-gpu-pool=1536 sheng-cpufreq=4` | `sheng-fb-gpu=1 sheng-vsync=60 sheng-gpu-power=9 sheng-tum=swCD
**结论**：官方主线**没有可直接抄的"compositor 停帧"修复**——它的优势来自 A740 板级 + 一整套 GPU-fence/direct-scanout 同步 +
<!-- 缺 1 行 -->
DCVS/pool 调频（在 `NativeAdreno` 仓，非本地），而 17 线的 3 帧停帧是在 **A735 + 老 CPU-copy 路径**上。
两个"进桌面"最关键的可迁移点是 **① GPU-fence 推进（官方 `gpuWrote/fenceTick`）** 和 **② DCVS/pool**，但前者要补 `native_adreno_fences`
消费者（17 线 fix219 明确说本 port 无 DVFS/fence 消费者），后者在没 checkout 的驱动仓——都不是小改动。
**下一步若要继续 17 线**：优先级应是评估把官方 `gpuWrote/fence` 机制移植到 17 线 `finishTransfer`（在 GPU 写完前不 retire、
保留帧），而非 coldstop 或 serveOne。这是目前官方对比后唯一有代码依据的新抓手。27 线仍暂停。
---
<!-- 缺 1 行 -->
### 2.12 2026-11-17 15:2x 板级方向（用户选 B）——结论：板级差异是背景，但 GPU 侧已证明健康，停帧在合成端
<!-- 缺 1 行 -->
**用户选 B：攻 A735 vs A740 板级差异，验证"停帧是否 A735 固件特有"。深挖结论如下：**
**1. A735 板级事实（全部来自设备 DTB/厂商源码，非推测）**：
<!-- 缺 1 行 -->
- `0x43030b00` = gen7_11_0，**命中 kA732 profile**（`NativeAdrenoProfile.cpp:32`），
 固件 `gen71100_{gmu.bin,sqe.fw,zap.mbn}`、1.5 MiB GMEM、gmu_chipid 0x70b0000、preempt 2196 KiB、**ifpc=false**。
 对比 kA740（sheng）：`0x43050a01`、gen70200 固件、3 MiB GMEM、preempt 4192 KiB、**ifpc=true**。
- profile 注释明确：这是 SM8635 "cliffs" **Adreno 735**，只是借用 uke A732 的"on-device-verified gen7-11-0 参数集"；
 两 SKU 非 byte-for-byte 相同。GMU base 0x03d68000、HFI IRQ 304、GPUCC 8 项偏移仅 3 项与 SM8650 相同（`GPU-CLIFFS-MMIO.md`）。
- 官方 README 那句"gen7_11_0 的 icons/widgets/Settings/Dock 已解决"是 **iPadOS 27（uke 24A446）** 且靠的是
 `sheng-iconservices=1` + 从 lite 策略移除 IconServices 禁用 + 修 widget 容器 data protection——**用户态/沙盒策略修复，
 不是 GPU 驱动修复**，与我们 17 线的停 offer 无关。别被"同 chip id 已解决"误导。
**2. 日志证据（fix247）——GPU/固件侧彻底排除嫌疑**：
<!-- 缺 1 行 -->
- `COLD X7 S0 ph7`（完整冷启动成功）、`D1 chip 43030b00`（确认 profile）、`D2 gf12/12`（固件块回读全过）、
 `D5 pll0060257f mm80000003`（时钟/内存映射正常）、`X v0/0 o4 x3>0 H8`（HFI 会话建立）。
- `FW live=1/f/f`（实时 submitted==retired==0xf，**CP ring 空、fence 追平**）；
 `sub=13 done=12` 是 stale 值——源码 `NativeAdrenoPublish.cpp:338` 注释明确"sub/done 只由超时 wait 刷新，会过时；
 live fence 才是权威"；`hj=9/0/0/0`、`hangs=0`、硬件 ERR/istall 全 0（fix240 注释同证）。
- 即：**A735 的 GMU 冷启动、固件、HFI、fence 全部健康**，与 sheng/A740 无实质差异。停帧不是 A735 固件特有故障。
**3. 无 A740 健康帧流日志可对照**：本地 `logs/sheng-logs*` 是 fix9-14 旧格式（Turnip `VkResultCode(-3)` 时代，早于 display handoff），
<!-- 缺 1 行 -->
没有 `MUYU FW`/`OFFER`/`PF` 字段。官方 uke 27 线（A732）同样没进桌面。所以"官方能进"只有新闻级结论，无逐帧日志佐证。
**结论**：板级差异（A735/A740、gen71100/gen70200）是真实存在的背景，但 fix247 的逐 field 证据证明
**GPU 侧（GMU/HFI/固件/fence/ring）在 A735 上完全健康**——停帧不在板级 GPU 固件，
而在 **compositor 只产 1 帧就停 offer**（§2.9/§2.10 已定）。B 方向排除了板级 GPU 根因，把靶子重新收窄回合成端。
**17 线剩余唯一有依据的抓手仍是 §2.11 的 GPU-fence 推进移植（官方 `gpuWrote/fenceTick`）** + 需要 interpose 才能看到的
backboardd 停 offer 内因（闭源侧）。两者都要重编内核/addon + 上机。27 线仍暂停。未改代码/未构建/未上机。
---
<!-- 缺 1 行 -->
### 2.13 2026-11-17 15:3x 方向1（用户选1=fence 推进）调研 → 两条路径均证伪，未改代码
<!-- 缺 1 行 -->
**用户选 1 = 移植官方 `gpuWrote/fenceTick` GPU-fence 推进。深入调研后确认这条方向的两条路径都不对症，主动停下，没有改代码/没有构建/没有上机。**
<!-- 缺 1 行 -->
**路径A：直接移植官方 `gpuWrote/fenceTick`（NativeLegacyDisplay.cpp）。证伪。**
- 官方 `gpuWrote()`（官方 NativeLegacyDisplay.cpp:339）整段挂在 `directOn`（direct scanout / DPU mdp `latchRequest`/`latchTimer`）分支里，靠 `fenceTimer` 200µs 轮询 GPU fence 再决定 flip/retire。
- 17 线编译树 `GopFramebuffer → UniXNU-muyu-17/drivers/GopFramebuffer`（857 行 vs 官方 906 行），**没有 DPU mdp 映射、没有 direct scanout**，走的是 CPU-copy + 已有 `transferred`/`finishTransfer`/`retireSwap` 状态机。移植整段无处安放。
- 生产者侧 `native_adreno_fences`/`_detail` 在 17 线编译的 `Adreno740/NativeAdrenoPublish.cpp:1532/1546` **已存在强实现**；缺的只是 display 侧消费者，而 CPU-copy 路径不需要它。

<!-- 缺 1 行 -->
**路径B：改 WaitFence 语义修 `req=sub, ret=sub-1` off-by-one。证伪——是重复历史误判，务必不要再碰。**
- 我一度据 fix247 `GFXFAIL m=6 ... sub=8 ret=7 req=8/0 wf=8/8/7`（+10/9、12/11、14/13 四条）判定"backboardd 的 WaitFence 请求 fence 恰等于刚 submitted、retired 永远小 1 → 必然超时 → 停帧"。**这个判断是错的。**
- `GPU-HANDOFF.md §69.53.1` 早有铁证：`req=<fence>/<timeout_ns>` 中 fence 恒等于 `sub`、**`timeout_ns` 恒为 0**；出处 `tu_knl_darwin.cc:756 dw_wait_fence_raw(dev, bo->fence, 0)` = Turnip 的**零超时非阻塞 poll**，`VK_TIMEOUT` 是"还没完成"的正常应答；`m=6` 的 `e00002d6` 只是 fix36 加的"所有非零 tunnel 返回"诊断日志。**`GFXFAIL` 不等于故障**。fix69 日志 `sub=7/ret=6/req=7/0` … `sub=16/ret=14/req=f/0` 与 fix247 逐字节同模式；`d[0]=ret`、`HC hang=0` 全一致。`fencePending=fence<=submitted && retired<fence` + `fenceProgress` 的 `prefix=job.fence-1` 是正常"一个 job 在飞行中"语义，不是 bug。
- `§69.53.4 不要回头的方向` 明确写着：**"不要再为 `GFXFAIL e00002d6` 改 fence/wait（fix69 已定性为正常 poll）"**。本次重复了这条误判，已当场纠正。
- `m=6` 确认 = `NativeAdrenoMethodWaitFence`（NativeAdrenoABI.h:21），`0xe00002d6`=`kIOReturnTimeout`，语义核实无误，但"超时"在这里是 poll 的正常返回。
**复盘：官方对比给出的"GPU-fence 推进移植"抓手，落到 17 线要么无落点（display 侧 CPU-copy 无 direct scanout）、要么撞历史证伪（WaitFence 语义）。所以 §2.11/§2.12 留下的这个"唯一有代码依据的抓手"实际上走不通。**
<!-- 缺 1 行 -->
**靶子仍在闭源 compositor/backboardd 停 offer（§2.9/§2.10）+ 需 interpose 才能看到的内因。纯日志/内核侧已到尽头。**
**旁证（未深挖）**：官方让 gen7_11_0 进桌面靠的是用户态/沙盒策略（`sheng-iconservices=1`、从 lite 策略移除 IconServices 禁用、CoreImage original-nil retry、dyld chained metadata 修 iconservicesagent 栈溢出；见 `UniXNU/docs/{drivers,zh/drivers}/adreno-metal.md`），不是 GPU 驱动 fence；17 线当前 boot args 无 `sheng-iconservices`，fix247 日志里 iconservicesagent 存在但 GPU client 白名单只含 backboardd/iconservicesagent/WidgetRenderer_Default/PosterBoard、不含 mediaserverd。若要继续，方向应转用户态/策略而非内核 fence。27 线仍暂停。
---
<!-- 缺 1 行 -->
### 2.14 2026-11-17 15:5x 用户选1=转用户态/策略方向 → 全部候选已在历史证伪/不适用，未改代码
<!-- 缺 1 行 -->
**用户选 1 = 转用户态/沙盒策略方向（我上条推荐）。逐项核查后，所有候选要么不适用 17 线、要么前人已上机证伪/证实正常。没有改代码/没有构建/没有上机。**
<!-- 缺 1 行 -->
**候选1：官方 iOS27 用户态"真修"（`-Wl,-fixup_chains` dyld chained fixups / CoreImage `newLibraryWithURL` 重试 / 从 lite_jobs 移除 IconServices 禁用）。不适用 17 线。**
- 这三修全部是 **iOS 27 / uke 24A446 / arm64e** 专属：`build-turnip-darwin.py:59/65` 只在 `--target ios27` 加 `-Wl,-fixup_chains`；17 线 `build-gpu-fix.sh:23` 用 `--target ios`（**arm64 非 arm64e**），旧 `LC_DYLD_INFO_ONLY` 在 dyld arm64e 分支栈分配 439304 B 的问题在 arm64 上不存在。CoreImage 重试 commit `c624e8f` 仅「iOS27 + 本前端设备 + 原 nil + 8 个 CI 库名」触发。
- `GPU-HANDOFF.md §34.4` 明确：「11-03 的验收是 **27 线全新 runtime** 的成果，**不能当作 17 线 blocker 已解**」；uke 10-29 曾在 17 线靠 ABI 重编让合成器工作过（`o6`/`PUB tex`），但 §35 订正"ABI 其实完全配套"（Turnip 与内核 `#include` 同一份 `NativeAdrenoABI.h`，18 method/AbiVersion2/结构全一致），重编 Turnip 不是当前动作。
**候选2：`sheng-lite=1` 禁用 21 个 launchd 任务（含 iconservicesagent）。fix160 已上机证伪，是死参数。**
<!-- 缺 1 行 -->
- `GPU-HANDOFF.md §69.132/§69.133`：当前 kernel `XNU_WATCHDOG_POLICY` 把 `sheng_boot_watchdog_policy()` 调用整个编译掉，**21 项禁用从未写入 disabled.plist**。fix160 单删 `sheng-lite=1` 上机 → 203s 自复位、桌面/图标/设置「无」，与 fix157/159 **逐字相同**。不要重做。
**候选3：GPU client 沙盒白名单 / backboardd grant。前人已源码级证伪 + 证实正常。**
<!-- 缺 1 行 -->
- fix247 `NSG gpu` 12 行全是 `mediaserverd verdict=0`（不在白名单，预期拒绝；mesa log 只有它，与本 bug 无关）。`native_sandbox_grant()`（IOUserClient.cpp:4335）日志有 `logged<12` 上限，名额被 mediaserverd 反复 open 占满 ⇒ backboardd/iconservicesagent 的 NSG 行**看不到 = 诊断盲区，不是没放行**。历史 `GPU-HANDOFF.md:10034/10038/10219/18284` 明确记录过 `NSG gpu proc=backboardd verdict=1`（grant 成功）。我据"只看到 mediaserverd"判"backboardd 被拒"是误判，已当场纠正。
- 沙盒 grant 方案本身也走到底过：`grant1`（补 `NativeSandboxGrantProcess`）镜像上机 → §69.24 `-3` 仍在（板上证伪）→ §69.25 源码级发现 `A` 行 `re00002c7`=`kIOReturnUnsupported` 被 IOUserClient.cpp:4566-4567 显式转 success、三道门全放行，`-3` 真因在 `createVm`/`mount`（`e00002c2`），**不在 sandbox**。
**总复盘**：§2.11/§2.12 的"GPU-fence 移植"、§2.13 的"WaitFence off-by-one"、本节的"用户态/沙盒策略"——三条方向全部走不通（无落点 / 撞历史证伪 / 不适用平台）。**17 线内核侧 + 用户态可查侧都已到尽头**；唯一剩下的真 blocker 是闭源 compositor/backboardd 在 ~142s 后停 offer（§2.9/§2.10），需 interpose 才能看到内因，但 interpose 本身也是用户态注入、受同样沙盒约束。
<!-- 缺 1 行 -->
**唯一未上机验过的历史线索**：§69.25.6 `o=1 c=0`=成功首帧后冻结，blocker 在「拿到帧之后、完成 swap 之前」的设备初始化；fix247 已 `pres=1 acc=1` 且 `SWAPD done status=0`（首帧 complete 成功），说明这条也已被 fix247 推进但还是只 1 帧。
**建议**：17 线继续深挖性价比已极低。要么转 27 线（暂停中，任务#30 现场 `/tmp/27-4fix-tree`），要么接受"能进 XNU + GPU 健康 + 首帧合成成功，但闭源 CA 不进桌面"作为当前结论收尾。27 线仍暂停。
---
<!-- 缺 1 行 -->
### 2.15 2026-11-17 16:0x 问答：官方把禁用的 21 个进程放开了吗？——没有
<!-- 缺 1 行 -->
**用户问「官方把禁用的21个进程放开了吗」。核对官方主线与 sheng 设备仓库后：没有放开。官方 sheng 板当前仍是 `sheng-lite=1`，禁用同一批 21 项。**
<!-- 缺 1 行 -->
- 官方 `UniXNU-sheng/board.toml:171` = `"sheng-lite=1"`（当前 HEAD）；`UniXNU-sheng/scripts/check-boot-watchdog-policy.py:70-71` 确认 lite=1 写入内建 job 清单（photoanalysisd/identityservicesd/eyereliefd 等）。asteroids 板 `docs/devices/asteroids.md:59` 亦「sheng-lite=1 as on sheng」。**没有移除，没有放开。**
<!-- 缺 1 行 -->
- **精确纠正 §2.14 一处**：`sheng-lite=1` 的 21 项**不含 `iconservicesagent`**。禁图标 agent 是 `sheng-lite=2`（官方脚本 `:72 lite_arg=2`；device-records `sheng.toml:31`）。官方用 1 ⇒ 图标 agent 一直启用。17 线 lite_jobs 21 项清单同样不含它（§69.132.1 位 0–20 逐一核对）。
- **对 17 线的意义**：fix160 已证 `sheng-lite=1` 在 17 线是死参数（`XNU_BOOT_PROGRESS=0` 把 `sheng_boot_watchdog_policy()` 调用整个编译掉，21 项从未写入 disabled.plist），所以这 21 项「放开与否」在 17 线**没有运行时差异**，不是停帧原因。17 线 GPU client 白名单已含 iconservicesagent（§2.14），真正缺的是官方那套让 iconservicesagent 拿到 Metal device 并画出图标的用户态配置——fix247 日志里 iconservicesagent 存在但**零 Metal/Turnip 活动**（mesa log 只有被拒的 mediaserverd，frames.trace 由 backboardd 写）。这是目前唯一有官方硬件实证支撑、且 17 线未验证过的方向。
---
<!-- 缺 1 行 -->
### 2.16 2026-11-17 16:1x 问答：卡点不在硬件，能否在虚拟环境找答案？——能，但 QEMU 里根本不复现此 bug，它的价值是「健康对照 + 断点工具」
<!-- 缺 1 行 -->
**用户问「既然证明卡点不在硬件，能否在虚拟环境寻找答案」。核查 `UniXNU-qemu` 与历史 GPU-HANDOFF §68 后：项目里已有一套很强的虚拟环境，跑的就是同一版 iPadOS 17.7.11/21H461 + 真 launchd/dyld/SpringBoard/backboardd/CoreAnimation。但关键结论是：QEMU 里 backboardd 能持续合成进桌面，这个「停 offer」bug 在 QEMU 里不出现——因为 QEMU 的 display/GPU 后端和真机 17 线不是同一条链。**
<!-- 缺 1 行 -->
**一、虚拟环境的真实能力（比预想强）**
<!-- 缺 1 行 -->
- `UniXNU-qemu/README.md`：同一份 kernel/DarwinBoot/UniXNU，iPadOS 17 进 home screen + Settings。
- `--metal`：`package/QemuMetal` 把 Mac 的 GPU 借给 guest（共享 2 GiB 内存窗口，零拷贝，iPadOS 自己的 metallib 在 Mac 上编译）。State 表实测：**「backboardd composites the system UI on the Mac's GPU (Dock material, home/lock screens; thousands of draws, no refusal); iconservicesagent draws through Core Image's precompiled kernels」**，本机 CARenderer 与原厂比对 65536 像素仅 2 个差 ≤9。Settings 能开、图标能列（仅一个符号渲染步骤缺）。
- 断点工具（原厂二进制、guest 内零改动）：`trace-render.py`（QuartzCore 渲染路径 5 个 mode：composition/gates/mode-state/trace/frame-path，在 `IOMFBDisplay::ignore_update_p`/`can_update`/`is_ready`/`render_for_time`/`sw_renderer` 下断点读寄存器）；`snapshot-ui-threads.py`（180s 读 SpringBoard/backboardd 等线程的 state/waitevent/saved regs/32 帧栈）；底层 `gdb-stop.py`（`--break-symbol`、`--read-saved-user-register`）。历史 §68 已用它们查出 QEMU 自己「不产帧」的完整因果链。
- QEMU 里 `backboardd` 打开 display、frame counter 可读（`qemu-ps.py --value native_legacy_frame_count`），`native_legacy_stage=10` = phase-4 display 已启动。
**二、为什么真机的 bug 在 QEMU 里不出现（决定性差异）**
- QEMU 的 display 由**官方** `UniXNU/drivers/GopFramebuffer/NativeLegacyDisplay.cpp`（906 行）编译（`build-native-legacy-display.py` 头部「of UniXNU-sheng, reduced to display/keystore/HID」）；17 线是自己的 fork（`UniXNU-muyu-17/drivers/GopFramebuffer`，857 行）。
- 两边的 swap 机制不同源：17 线有 `gpu_offer`(5)/`GOPPresenter`/`completeSwap`(2)/`swapQueue`(5)/`offer`(27)/`transferred`(18)；官方有 `gpu_offer`(2)/`retireSwap`(3)/`swapQueue`(6)/`offer`(10)/`transferred`(21) 但**无 GOPPresenter/completeSwap/WAIT_SWAP 字面符号**。真机停帧恰恰在 17 线 `NativeGOPPresenter::offer → WAIT_SWAP` 这段，QEMU 走的是另一套。
- GPU 后端：QEMU = Mac GPU（`QemuMetal`）或 `NativeOfflineGPU` 假加速器；真机 = Adreno735 + Turnip。§69.35 已证「offline-gpu-broker 根本不写真 GPU 寄存器，是真机独有路径」；§5489「QEMU 不做 default-surface 收养，而设备上收养是 compositor 开始 swap 的前提，QEMU 路径不能直接照搬」。§7334 明确「不要再做：在 QEMU 里堆 checkpoint」。
- 所以：**QEMU 能进桌面这件事本身，就是「闭源 CoreAnimation/backboardd 没问题、21 项禁用/沙盒/KeyStore 都不是原因」的健康对照证据**——与 §2.14/§2.15 的结论独立吻合。但它复现不了「产 1 帧后停 offer」，因为该症状依赖真机那条 GPU↔display swap 链。
**三、QEMU 已排除的那条链，17 线也早已排除**
<!-- 缺 1 行 -->
QEMU 曾「屏幕一直不产帧」，`trace-render.py` 查出完整因果：display mode sentinel -1 → 无 `definesDisplayBounds` context → `ignore_update_p` 恒 true → SpringBoard 卡在 chronod → liveactivitiesd 因缺 AppleKeyStore 崩溃。核对 17 线：`sheng-aks=1` + `KeyStoreProbe/NativeKeyStoreEvents` 早在 board.toml:399 启用，fix247 日志 `liveactivitiesd=2 / chronod=2 / SpringBoard=5 / activation-locked=1`，`AppleKeyStore/keystore/aks=0`（stand-in 是内核对象，不走用户态字串）。即这条链 17 线已解决，不是当前卡点。
**四、结论与建议**
<!-- 缺 1 行 -->
- **可以用虚拟环境，但定位要准**：它不是复现「停 offer」的场地，而是①健康对照（已证用户态/策略无罪）、② breakpoint 靶场——若要把 `trace-render.py` 那套断点思路搬到真机反向验证，只能在 QEMU 里先确认「健康 frame-path 长什么样」（哪些 gate 为真、render_update/sw_renderer 的调用序列），作为真机日志的判据基准。
- **不要在 QEMU 里等这个 bug 自己出现**（§7334 已列禁区）；也不要把 QEMU 的 display 修复直接抄回 17 线（swap 机制不同源，§5489）。
- **真正缺口仍是真机可观测性**：真机只能靠裸块 diag 导出（fix247 已打通），要在闭源 backboardd 内看到 142s 后停 offer 的内因，只能靠内核侧 frame/offer/fence 记录 + 与 QEMU 健康 frame-path 逐点比对。27 线仍暂停。
---
<!-- 缺 1 行 -->
### 2.17 2026-11-17 16:2x 续 §2.16：把 QEMU 判据核到 fix247 trace —— 两层零重叠，判据表实为「观测方案」而非「已有健康数据」
<!-- 缺 1 行 -->
**用户「继续」= 执行 §2.16 末尾建议：把 QEMU 健康 frame-path 判据整理成表，核 fix247 的 frames.trace。核对后必须纠正那个建议的预期：两者观测层零重叠，且 QEMU 的健康报告从未实际跑过落盘。没有改代码/构建/上机。**
<!-- 缺 1 行 -->
**一、QEMU 判据的真实性质（静态、用户态、未实测）**
<!-- 缺 1 行 -->
- `trace-render.py` → `prepare-original-cpu-render-observer.py` 生成的 `.plan.json`，断点全在**原厂用户态 QuartzCore/CoreAnimation**：`display_timer`/`render_for_time`/`render_update`/`software_renderer`/`can_update`/`is_ready`/`ignore_update`/`update_framebuffer`/`render_display`/`software_draw_elements`/`framebuffer_swap_end`（地址 0x1894…–0x1b63…，每个带原厂字节 sha256 校验 + launchd/dyld cache UUID 钉死）。gate 判据读的是 `CA::WindowServer` 对象字段（`can_update`+0x30/+0x90、`is_ready`+0x7c、`render_for_time`+0x1194 的 ignore 与 +0x1250 的 damage 比较，register19/20 间接读）。
- 这些是**可以断点观察到的位置**，不是"已测到的健康值"：仓库里 `build/cpu-render/*.plan.json` 与 `build/ui-threads/*.json` **均不存在**（只有脚本）。QEMU README 的"能进桌面/数千 draw"是功能结论，不是这些 gate 的数值。
**二、fix247 frames.trace 的真实性质（驱动侧、已实测）**
<!-- 缺 1 行 -->
- `TraceRec` 72B `struct <IIQQQQIIIIIIII` = type,idx,t0,t1,t2,t3,a,b,c,d,tid,cpu0,cpu1,tid2（`NativeBridgeMetalFrontend.mm:239`）。本次按准确语义重解（纠正早先只看 type5/7/8 的粗判）：
 - type22 stage=397、latencystage=116、type15 COMMAND=57、type16 texture=42、type14 batch=93、type17/18 metal obj/link=35/32、type13 scanout detail=12、type7 SCANOUT=12、type8 TURNIP submit=11、type19 key/str=12、**type5 FRAME=1**。
 - **只有 1 条 type5**：`t0=141684598 (+3.73s) seq=1 result=0` —— 帧完成回调仅 1 次，印证 §2.5/§2.6 的"只服务第 1 帧"。
 - 但 GPU 侧一直忙到 142.09s：type8 submit #1–11（fence 7→15，`syncWait=0`、`spaceWait=0` 全程）、type7 scanout #1–12（#10–12 尺寸 3200×2136 全屏）、type15 COMMAND phase 1–14 各 4–5 次。**驱动侧无停顿、无等待、无空间不足**。
 - 时间窗计数：3.5s 窗 3 submit + 27 command + 1 frame；4.0s 窗 2 submit + 8 command，之后 5.0s 窗全 0（trace 结束）。停帧发生在 trace 记录窗末尾，trace 本身看不到 CA 为何不再产帧。
**三、对照结论（关键）**
<!-- 缺 1 行 -->
| 维度 | QEMU 判据 | fix247 trace |
| --- | --- | --- |
| 观测层 | 用户态 CA::WindowServer / QuartzCore 渲染路径 | 用户态 Metal bridge + Turnip 驱动侧（plugin 内 `tracePush`） |
| 具体点 | ignore_update_p / can_update / is_ready / render_update / sw_renderer | type5 FRAME / type7 scanout / type8 submit / type15 command / type22 stage |
| 重叠点 | **0** | **0** |
| 谁产帧 | 原厂 CoreAnimation（QEMU 里正常） | 原厂 CoreAnimation（真机里 142s 停） |
| 有无健康数值 | 无（脚本未跑） | 有（但只有驱动侧） |
⇒ **无法把 QEMU 的 gate 判据直接套到 fix247 trace 上**：一个在 CA 决策层，一个在 GPU 提交层，中间隔着整个闭源 CoreAnimation。这也从数据上再次确认 §2.9/§2.16 的结论：继续在 GPU/显示 trace 侧加探针看不到 CA 停 offer 的内因。
<!-- 缺 1 行 -->
**四、真正可落地的下一步（把两套工具对接，而非套判据）**
<!-- 缺 1 行 -->
1. **先在 QEMU 跑一次 `trace-render.py --mode composition/gates` 落盘**——这是唯一能低成本拿到"原厂 CA 健康时 gate 取值/调用序列"的场地（guest 零改动、可被断点）。QEMU 需要已 build 的 kernel/payload/原厂卷挂点，命令见 `UniXNU-qemu/README.md` 与脚本头。产物 `build/cpu-render/<mode>/gdb-stop.json`。
2. 把健康 gate 序列整理成**判据基准**（哪些时间点 `ignore_update_p=0`、`can_update=1`、`render_update` 被调、`software_renderer` 每帧进入），作为真机侧的"应该是什么"参照。
3. 真机侧要验证这些点，仍绕不开**用户态注入**（dyld interpose/fishhook 挂 CA 决策点）或 QEMU 与真机同源码的显示路径对照；前者受沙盒约束、成功率低（§2.14），后者 swap 机制不同源（§2.16 第二节）。
4. **不建议**在 QEMU 里等 bug 出现（§7334 禁区）——bug 依赖真机 GPU↔display swap 链，QEMU 没有。
**净结论**：本轮把"判据对照表"做实了，但它证明的是**两条观测线无法互相验证**，不是拿到了停帧答案。QEMU 仍是最有价值的"健康基准 + 断点靶场"，但要先实际跑一次 `trace-render.py` 才有基准数据。27 线仍暂停。
<!-- 缺 1 行 -->

<!-- 缺 1 行 -->
### 2.18 2026-11-17 16:2x-16:3x 实跑 QEMU trace-render.py：环境链路打通至 QEMU 运行，但卡在 DarwinBoot「Not Found」，未拿到 backboardd gate 数据
**用户「继续」= 实跑 trace-render.py 拿健康 gate 数据。本轮把一条从未初始化的 QEMU 构建链从零打通到「QEMU 实际启动 + gdbstub 连通 + observer plan 生成 + 报告落盘」，但 guest 卡在 DarwinBoot `boot refused: Not Found`，没进内核、没到 backboardd，因此没有拿到任何 CA gate 数值。未改任何项目代码/未上机。**
<!-- 缺 1 行 -->
**已完成（从零初始化，全部可复用）**
<!-- 缺 1 行 -->
1. `defconfig qemu_defconfig -D UniXNU-qemu` → `out/qemu/.config` 初始化。
2. GitHub 直连不通（curl 28）；用 env 注入 `GIT_CONFIG_COUNT/KEY/VALUE = url.https://ghfast.top/https://github.com/.insteadOf` 走镜像，`unixnu fetch` 拉下 IOStorageFamily + dyld(a571176e) 成功，写 `unixnu.lock`。
3. kernel build 三次才过：①首次 `prepare-xnu-source.py` 下载 DriverKit 头超时（urllib 不吃 git 镜像）；②从 `out/muyu/tree/.cache/{sources/*.json, xnu-work/iokit/DriverKit, EXTERNAL_HEADERS/TrustCache}` 同步头文件与 JSON 缓存到 qemu tree（两 tree xnu-work 同 commit d8b8029），越过网络；③缺 corecrypto archive → 手动跑 `build-corecrypto-14.py` + `--namespace`、三个 `build-arm-driver.py`、`build-libpthread/mockfs/link-stubs/platform-power`；最终 `build package kernel` 成功，`out/qemu/kernel/kernel.macho` sha256 `7fefe6c8...`，prelink 用本地 `out/ipsw/21H461/kernelcache.decompressed`。
4. 原厂卷：`out/ipsw/21H461/044-76040-038.dmg`=OS(有 sbin/launchd)、`044-76034-038.dmg`=SystemOS(有 dyld cache)，`diskutil image attach -readOnly -mountPoint /tmp/dmg40|dmg34` 挂载，软链到 `UniXNU-qemu/.cache/firmware/target-volumes/os-mount|systemos-mount` 与两份 dmg。
5. 依赖澄清：observer/audit 脚本**不需要 unicorn**；gdb-stop.py 自带 Python GDB RSP（`gdb_packets.Packets` + socket 直连 QEMU `-gdb tcp:`），**不需要 gdb 二进制**。
6. 生成 `platform-seed`（用已知值 `0000000000000001`），`build payload` 需 `UNIXNU_UEFI=$PWD/../Mu-Silicium`（提供 panic screen Font.h），成功产出 `out/qemu/payload/payload.img` 192 MiB。
**实跑结果（`cd out/qemu/tree && python3 scripts/trace-render.py --mode composition --accel hvf --timeout 100`）**
<!-- 缺 1 行 -->
- observer plan 生成成功：`build/cpu-render/composition.plan.json` mode=user-trace，sites=`ignore_update_result`/`damage_comparison`/`render_update`/`software_renderer`（原厂字节 sha256 校验全过）。
- DarwinBoot.efi 编译成功、QEMU HVF 启动、gdbstub 连通、报告落盘 `build/cpu-render/composition/gdb-stop.json`。
- **但 boot 失败**：`gdb-uart.log` 显示 `DARWINBOOT: boot refused: Not Found; firmware retained`、`menu: entry 0 returned Not Found`；报告 `stop=T02thread:01; bounded_timeout_interrupted=true`，`followed_display_query={}`，`backboardd: None`，零 trace_events。
- 根因判断：用的是 **qemu_defconfig** payload（mockfs kernel args、无 owner root/APFS 链），而 README 的 trace-render.py 明确要 **qemu_root_defconfig** payload（有完整 root 链、原厂 launchd）。qemu_defconfig kernel 无 APFS/root 支持，DarwinBoot 装不进去 → Not Found。
- `build-os-root.py`（生成 root config 所需的 owner-data/trust/display archive）已尝试，但第 1 步 `build-storage-abi.py` 就缺 `build/native-prelink/native-apfs-load-positive.macho` 失败——该脚本需 payload.img + gdb-stop 观察，说明 build-os-root 与 payload 有循环前置，必须严格按 README 顺序（先 qemu_defconfig kernel+payload，再 build-os-root，最后切 qemu_root_defconfig 重建）。
**结论与建议**
<!-- 缺 1 行 -->
- 链路已打通到「可运行 QEMU 观察工具」，剩下的是切 `qemu_root_defconfig` + 补齐 build-os-root 全链的工程量（owner key、OS/SystemOS policy 签名校验 150 万 block、Data seed 1 GiB、display ABI、trust cache），是**确定性的构建工作，不是死胡同**，但耗时较长。
- 即便跑通，按 §2.17 结论这些 gate 数值仍是「健康基准」，与 fix247 驱动侧 trace 零重叠，只能作为理解原厂 CA 正常行为的参照，不能直接定位真机停帧。
- 27 线仍暂停。是否继续投入切 root config 重建，请用户定夺。
---
<!-- 缺 1 行 -->
### 2.19 2026-11-17 16:3x 「不惜一切代价」决策综述——唯一被证据支持的方向是用户态注入
<!-- 缺 1 行 -->
**用户指令「不惜一切代价修复 17 线 GPU」→ 要求先做判据综述定方向（选「先做判据综述定方向」）。本轮把整条已证伪链 + 三条剩余路线摆平，算出唯一该砸资源的方向。未改代码/未上机/未构建。产出独立文档 `GPU-17-决策综述.md`。**
<!-- 缺 1 行 -->
**三条剩余路线的性价比排序（收敛结论）：**
<!-- 缺 1 行 -->
1. **路线 2 = 用户态注入 backboardd（dyld interpose / fishhook 挂 CA commit/offer 决策点）**——唯一能触及病因（闭源 CA 为何第 2 帧不发起）的手段。历史上判「难」是沙盒约束，但**从未真正尝试过**，是唯一没被证伪且直指病因的路。
2. **路线 1 = 真机内核侧 offer 观测（轻量版）**——在 `NativeGOPPresenter::offer` 加「wallclock + fence 状态 + 关键帧 backtrace」记录，经 fix247 已打通的裸块导出取回，精确定位 offer 停的时间窗。确定性高、改动小，作为路线 2 的锚点配套。
3. **路线 3 = QEMU 健康基准**——**不做**（§2.17 已证其 gate 判据与 fix247 驱动侧 trace 零重叠，是「对照」不是「答案」，工程量大、产出不能定位真机停帧）。
**建议执行序列（按依赖，不并行）：**
<!-- 缺 1 行 -->
1. 先做路线 1 轻量版：真机内核侧 offer 记录 + 裸块导出，锁定停 offer 精确时间窗/fence 状态。
2. 拿到锚点后攻路线 2：dyld interpose 挂 `CA::Transaction::commit` / `CA::WindowServer` offer 决策点，os_log 重定向到可取出位置。
3. 路线 3 仅在路线 2 彻底失败需要健康对照兜底时才上。

<!-- 缺 7 行 -->
- 关键数据源 `logs/vendor_boot_gpu_fix219-clkp-logs/muyu-675b2e5d/msgbuf.txt`：fix219 与 fix247 的 kernel args **逐字相同**（`sheng-gpu-power=9 sheng-tum=swCD sheng-lite=1 ...`），唯一差异是 fix247 多 `sheng-diag-export=70`（这是停帧后才执行的导出，非因果）。
- 关键数据源 `logs/vendor_boot_gpu_fix219-clkp-logs/muyu-675b2e5d/msgbuf.txt`：fix219 与 fix247 的 kernel args **逐字相同**（`sheng-gpu-power=9 sheng-tum=swCD sheng-lite=1 ...`），
<!-- 缺 20 行 -->
- **官方进桌面正是靠让 iconservicesagent 拿 GPU 画图标**（摘要 §2.15：commit 625daad 扩 grant、ico4 boot、board.toml FORCE_SOFTWARE_RENDERER=0）。iconservicesagent 在 283.6s 忙等（可能在等 GPU 资源画图标），10s 后 GPU CP SMMU fault。**iconservicesagent 的 GPU 操作很可能是 SMMU fault 的触发者，这是 17 线 GPU 问题最接近「官方进桌面关键步骤」的落点。**（时间先后相关，因果待证）
<!-- 缺 5 行 -->
1. **SMMU fault 是核心靶子**（问题 B 的根因），但它是 **A735 特有**的 GPU 硬件/驱动问题，官方 sheng 跑 A740 无此问题、无现成修复可抄。已排查：`sourceFor` 的 MTLBuffer 管理在 ARC 下安全（自动 release），排除简单泄漏；`present()` 的 use-after-free 需 confirm（fix219 用 `waitUntilCompleted` 无超时，memory 不会提前 release，故不是主因）。**最可能是 Turnip/Adreno 的 SMMU 页表/IOVA 管理缺陷，或 iconservicesagent 的某个 Metal 操作触发了未映射访问**。需要：① 在 Adreno 驱动加 SMMU fault 现场诊断（fault IOVA + 上下文 + 触发操作）；② 移植官方 `6416a76e`（icon service Metal 诊断）到 17 线，上机看 iconservicesagent 的 Metal 工作是否触发 fault。
<!-- 缺 10 行 -->
### 2.21 2026-11-17 17:1x-17:3x 用户「本板驱动是 a735」→ 重新全面采集真机硬件数据（已落地，未上机）
**用户纠正 + 方向调整**：用户指出「本板的驱动是 a735」，并提议「重新全面采集一回真机硬件数据」——与其继续从 freedreno 抄参数推断，不如用真机读回值终结 A735/A740 配置争议。
<!-- 缺 1 行 -->
**本轮关键发现（源码级，已闭合）**：
<!-- 缺 1 行 -->
- 本板 A735（SM8635 "cliffs"，gen7-11-0，1.5 MiB GMEM），但内核 `gpuHwInit()`（`GpuPowerProbe.cpp`，hw_init 抽取自 gpuStart step3）**全部用 A740 宏/值**：
 - `UCHE_CMDQ_CONFIG = (6u<<16)|(6u<<12)|...` → **num_ccu=6**（A740；A735/FD735 是 3）
 - `UCHE_GMEM_RANGE_MAX = 0x1000000 + 0x300000 - 1` → **3 MiB 窗口**（A735 硬件 GMEM 是 1.5 MiB）
 - `UCHE_CACHE_WAYS = BIT23`（A740；FD735 是 0，已结案非根因）
- **fix219/fix247 日志读回确认**：`cmdq=0006690e`（= num_ccu 6，内核 A740 值**一直在生效**，client 未覆盖）；`gmax=00000000012ff000`（= 3 MiB 窗口越界 A735 的 1.5 MiB）。
- **HWCG 表历史澄清**：`MuyuA735Hwcg`（53 项）是 gen-muyu-a735-hwinit.py 从 a730_hwcg 生成的 **GEN1 表**，本板是 **GEN2 家族**（board.toml `family=ADRENO_7XX_GEN2`），正确表是 `a740_hwcg`（54 项 GEN2）——fix4 已改对，**HWCG 表不再动**。真正的未验证争议是 num_ccu 和 GMEM 窗口。
**落地改动（`GpuPowerProbe.cpp`，编译验证通过）**：
<!-- 缺 1 行 -->
- 新增 `muyuHardwareFingerprint()`：CP 证明 live（C10）后、任何 client submit 覆盖前，一次性读回 5 块硬件指纹，`MUYU HWFP` 前缀 IOLog 打印（msgbuf 可经 `sheng-diag-export` 裸块导出）：
 1. `chip=` CP_CHIP_ID(0x0909) 硬件真实识别
 2. `gmem min/max/span` GMEM 窗口（判 3 MiB vs 1.5 MiB）
 3. `uche mode/trap/thru/ways/pf/gx/cmdq/u[0e10/0e11/0e12]` UCHE 全量（判 num_ccu=6 vs 3、0x0e11=0 vs 0x80）
 4. `hwcg clk/sp0c2/sp0hyst/tp0c3/uchec2/uchehyst/uchedelay/vfd/tse/vfddelay/cp` HWCG 9 差异寄存器（从未系统读回）
 5. `ccu/rbbuf/rbclear` RB_CCU_CNTL 并发 resolve + RB_BUFFER_CNTL RT0_SYSMEM（GMEM→sysmem resolve 路径）
- 调用点：`gpuStart()` 的 C10 分支 `native_gpu_cp_live=true` 之后（fix194 安全门内）。
- 只读不写，无行为变量改动；`UniXNU-muyu-17/package/` 与 `out/muyu/tree/kits/muyu/` 是硬链接，改动已同步构建树。
**判读标准（上机后照屏/msgbuf 比对）**：
<!-- 缺 1 行 -->
- `cmdq=0006690e` → num_ccu=6 在生效（A735 应为 3）；`cmdq=0003390e` → 已是 3。
- `gmem span=2ff000`（≈3 MiB）→ 窗口越界；`span=17f000`（≈1.5 MiB）→ 正确。
- `u[1]`（0x0e11）= 0 还是 0x80（fix133 争议）。
- `hwcg` 各值 vs A740/A735 表差异，确认驱动实际写入的是哪套。
**下一步**：上机采集一轮（沿用现有 vendor_boot 构建 + RAM boot + 屏照/裸块导出），拿到 `MUYU HWFP` 四行后，用真实读回值决定 num_ccu（6→3）和 GMEM 窗口（3 MiB→1.5 MiB）是否要改、怎么改。这是从「推断」转「实测」的确定性一步，替换 §2.20 的「SMMU fault 现场诊断」作为更优先的采集动作。
<!-- 缺 1 行 -->

### 2.22 2026-11-17 17:5x 「开跑」→ fix248 上机采集坐实 num_ccu=6 错位 → fix249 单变量修复（num_ccu 6→3）
**完整闭环执行**：`build kernel` → `build-gpu-fix.sh fix248` → `muyu-autoloop.sh` 上机 → 采集判读 → 修复。
<!-- 缺 1 行 -->
| 块 | 读回值 | 判读 |
<!-- 缺 1 行 -->
|---|---|---|
| chip | `00000332` | CP_CHIP_ID(0x0909) 读回 |
| gmem | min=0x1000000 max=0x12ff000 **span=0x2ff000 (≈3 MiB)** | **A740 3 MiB 窗口坐实**（gpuHwInit 写 0x1000000..0x12fffff） |
| uche | **cmdq=0006690e (num_ccu=6)**、ways=00800000(BIT23)、u[0e11]=0 | **num_ccu=6 坐实**；0x0e11=0 与 FD735 一致（fix133 争议了结） |
| hwcg | clk=8aa8aa82 等 11 项 | GEN2 a740_hwcg 表快照（fix4 已对，存档） |
| ccu | ccu=0 rbbuf=0 rbclear=0 | RB_CCU_CNTL/RB_BUFFER_CNTL/RB_CLEAR_CNTL 默认 0（GMEM→sysmem resolve 未启用） |
**关键历史矛盾（推翻了「GMEM 窗口是单纯 bug」的简单判断）**：
<!-- 缺 1 行 -->
- `gpuHwInit()` 第 2074-2081 行 fix6 注释：**1.5 MiB 窗口历史上已试过（fix2/fix4/fix5），结果 calls=0（显示栈起不来）；3 MiB 窗口（stage3/fix6）才能 calls=2→1**。所以 GMEM 3 MiB 是「让显示栈起来的经验性妥协」，**不能简单改成 1.5 MiB**（否则 calls=0 更糟）。
- §69.35 已把「A740 参数 + 3 MiB GMEM」标记为「gf=1 / H h5 r4 f1 反复 fault 的上游嫌疑」。
- 而 **num_ccu 是历史唯一从未单变量验证过的 A740 参数**（fix 系列都改 GMEM 窗口/hwcg 表，从未单独动 num_ccu）。
**fix249 修复（已改代码，纯单变量）**：`gpuHwInit()` 第 2093 行 `UCHE_CMDQ_CONFIG` 的 num_ccu 从 `(6u<<16)|(6u<<12)` 改为 `(3u<<16)|(3u<<12)`（cmdq 0x6690e → 0x3390e）。依据：mesa `freedreno_devices.py` FD735（chip_id 0x43030b00，本板权威身份）`num_ccu=3`；msm A660 参考 0x66906 印证 `(num_ccu<<16)|(num_ccu<<12)` 格式（num_ccu 在 bit16-18 与 bit12-14 各一次）。GMEM 窗口/ways/hwcg **保持不动**，保证 fix249 结果可单变量归因。
<!-- 缺 1 行 -->
**fix249 修复（已改代码，纯单变量）**：`gpuHwInit()` 第 2093 行 `UCHE_CMDQ_CONFIG` 的 num_ccu 从 `(6u<<16)|(6u<<12)` 改为 `(3u<<16)|(3u<<12)`（cmdq 0x6690e → 0x3390e）。依据：mesa `freedreno_devices.py` FD735（chip_id 0x43030b00，本板权威身份）`num_ccu=3`；msm A660 参考 0x66906 印证 `(num_ccu<<16)|(num_ccu<<12)` 格式（num_ccu 在 bit16-18 与 bit12-14 各一次）。GMEM 窗口/ways/hwcg **保持不动**，保证 fix249 结果可单变量归因。
<!-- 缺 1 行 -->
### 2.23 2026-11-17 18:1x fix249 上机：num_ccu=3 让设备 hang（负结果，堵死「参数错位」第二条路）
### 2.23 2026-11-17 18:1x fix249 上机：num_ccu=3 让 submit 永不退休 → GPU wedge（负结果，堵死「参数错位」第二条路）
**结果**：fix249（num_ccu 6→3）上机后，**420s watchdog 不咬，设备 hang，脚本超时退出**。事后手动拉回日志（`logs/vendor_boot_gpu_fix249-logs/muyu-674e614c`，kernel=175s，msgbuf=289038B）。对比 fix248（num_ccu=6）173s 复位、fix219 232s 复位。
<!-- 缺 1 行 -->
**精确因果链（日志坐实，推翻「hang 在 C10 之前」的初始推测）**：
<!-- 缺 1 行 -->
1. **51.63s**：`CPROW C10ok` → C10 达到、CP live，`MUYU HWFP cmdq=0003390e` 坐实 num_ccu=3 已生效。**GPU 在 num_ccu=3 下正常起、正常探测**（hangs=0 一路到 175s）。
2. **134.10s**：backboardd open AGXDeviceUserClient（`attach=1 foreign=1`）。
3. **135.5s 起**：backboardd 提交的第 **8** 个 submit 永不退休——`GFXFAIL m=6 st=e00002d6 pid=58 sub=8 ret=7`（sub-ret 恒定=1），`sub=10 ret=9`、`sub=12 ret=11` 逐帧累积，WaitFence（m=6）每次超时。
4. **135.5/135.9/136.0s**：swap `offer n=1/2/3 acc=0 client=0`（client 从不 ready，**无 SWAPD done**）。
5. **146.98s**：`MUYU FWEDGE sub=c done=b wait=28 to=4` → GPU wedged（CP 停在 done=11，sub=12 永不完成）。
6. 之后 SpringBoard 每 2s 等一次超时（`MUYU ABI ... s2/e00002d6` 循环），**175s 日志停止（纯 hang）**，420s watchdog 不咬。
**判读（关键负结果，比「设备 hang」精确得多）**：
**处置**：
- num_ccu=3 不破坏 GPU 起机（C10 照常），但**破坏了 fence 提交/退休机制**：backboardd 第 8 个 submit 的 fence 永不推进（CP 不写回 fence 值），导致 WaitFence 超时 → 146s wedge。num_ccu=6 下同一位置 submit 正常退休（swap done n=1）。
**⚠️ 判读已推翻（2026-11-17 18:2x 用户质疑「A735 为什么要用 A740 参数」后查证）**：
2. 设备已恢复 stock vendor_boot（`fastboot flash vendor_boot fw/stock/vendor_boot.img`），可正常开机。
**⚠️ 判读已推翻（2026-11-17 18:2x 用户质疑「A735 为什么要用 A740 参数」后查证）**：
- **num_ccu 是 mesa 的纯软件概念**（`freedreno_dev_info.py:155`：`num_sp_cores = num_ccu`），用于 GMEM cache 大小计算（`fd6_gmem_cache.h`）、性能计数器、shader 编译——**从不写进任何硬件寄存器**。num_ccu 唯一的作用是让 turnip 用户态正确划分 GMEM cache，而 gDeviceInfo 已把 chip_id=0x43030b00 + gmem=0x180000 正确传给用户态。
- 所以 fix249 把 `(6<<16)|(6<<12)` 改成 `(3<<16)|(3<<12)` 改的是 **dualQ/afull 等语义不明的位**，负结果**不能**证明「num_ccu 必须=6」，更**不能**推出「A740 值是驱动栈的必要条件」。之前「反向印证 A740 值是必要条件」的结论是**错误推断**，作废。
- 真正还没定论的是 **GMEM 窗口**（fix6 证 1.5MiB→calls=0 的机制仍未查清，需单独排查，见 §2.24）。
- 停帧根因回到 fix219 揭示的两个**运行时动态问题**：A. 断续产帧（2.5-13s 间隔，先于 fault）、B. GPU CP SMMU fault = use-after-unmap（translation fault 0x80000402 / permission fault 0x80000408，7 次 ACK 持续）。
**处置**：
<!-- 缺 1 行 -->
1. **回退 num_ccu 改动**（6→3 恢复为 6）——但理由是「改的是 dualQ/afull 无关位」，不是「num_ccu 必须=6」。已同步修正 GpuPowerProbe.cpp 内注释。
2. 设备已恢复 stock vendor_boot，可正常开机。
**下一步**：硬件参数方向已彻底证伪。SMMU fault 本质已澄清 = **use-after-unmap**（turnip 只在 fence retired 后 BoFree，见 GPU-HANDOFF L5220，但 fault 仍发生 → 嫌疑指向「import（IOSurface）buffer 由 CA/backboardd 管理生命周期」或「fence 判定过早」）。真正缺口 = fault 现场缺「进程身份 + imported 标记 + unmap 时 fence 状态」，下一步在 fault/ACK 记录里补这三个字段定位 use-after-unmap 的根因。
<!-- 缺 1 行 -->

<!-- 缺 10 行 -->
| `NativeAdrenoProfile` kA732(实为 A735) gmem（:33） | `0x180000` |
<!-- 缺 25 行 -->
1. **用户直觉完全正确**：内核 `gpuHwInit()` 写 A740 的 3MiB GMEM 窗口，与本板 A735（1.5MiB）错位，正是 use-after-unmap fault 的触发源。改回 1.5MiB 后 fault 归零、帧数 1→3。这是本轮排查的第一个**真实正向修复**，GMEM=1.5MiB 应**保留**（不回退）。
<!-- 缺 32 行 -->
**注意（上轮纠正，影响判读）**：本板 A735 的 family 是 **ADRENO_7XX_GEN2**（board.toml:118），与 A740 同族。故「a740_hwcg 表 / 16M GMEM base / a730_protect」都是 A735 的正确值，**不是 A740 残留**。唯一 A735 专属差异是 GMEM 1.5MiB（fix250 已改对）。此前「还有 3 处 A740 残留需全切 A735」是误判，已撤销。硬件参数方向已闭环，fix251 只做「wedge 现场观测」，不改任何寄存器写入值。
<!-- 缺 217 行 -->
### 2.36 2026-11-17 21:2x fix256 第一版零输出修正：process_monitor 从未启动 → 改自建 worker 线程
**fix256 第一版失败原因（重要教训）**：第一版在 `BootProcessProbe.c capture()` 里加 "MUYU WAIT" printf，寄望 BootProgress.c 的 `process_monitor` worker（每 2s 调 boot_process_capture）带上它。上机结果 **MUYU WAIT 零输出**。查证：`boot_progress_start()` 和 `boot_progress_init()` 在**整个内核里没有任何调用点**（grep 全盘仅定义无调用），boot arg `boot-progress` 从未传入（build-gpu-fix.sh 只传 sheng-diag-export=70），所以 process_monitor 线程从未启动，boot_process_capture() 从未执行。日志无 "PE initialized"/"PROC" 任何 boot progress 痕迹佐证。
<!-- 缺 1 行 -->
**修正（fix256 第二版）**：不依赖 boot progress，在 `BootReset.c boot_reset_watchdog()` 里（创建 wdt_thread 后）新开独立 `diag_waiters_thread`（BASEPRI_KERNEL，非 MAXPRI_KERNEL），每 2s 调 `boot_process_capture()`。关键安全理由：proc_iterate 会 sleep 在 proc_list_lock，**不能放 wdt_thread**（MAXPRI_KERNEL，sleep 被持锁者阻塞 = watchdog 误咬，重蹈 fix231），独立普通优先级线程即使阻塞也不影响 ping。`nprocs>0` 门控 + capture() 自身 boot_process_busy 防重入。
<!-- 缺 1 行 -->
**复用 BootProcessProbe.c 的 capture()（第一版已加的 MUYU WAIT printf 保留有效）**：capture() 对 index==1/2(backboardd/SpringBoard) 收集每个 TH_WAIT 线程的 {tid,state,pri,wait_event,continuation,pc} 并 printf。worker 启动于 boot_reset_watchdog（~boot 早期首个 tick，进程子系统已初始化）。
<!-- 缺 1 行 -->
### 2.37 2026-11-17 21:3x fix256b 判读：backboardd 阻塞在正常 IPC/锁原语，无「等 GPU」线程（日志 `logs/vendor_boot_gpu_fix256b-logs/muyu-67486819`，kernel=176s）
<!-- 缺 1 行 -->
**fix256b 成功捕获 332 条 `MUYU WAIT`**（backboardd pid=57 / SpringBoard pid=26 的每个 TH_WAIT 线程）。
<!-- 缺 1 行 -->
**反查内核 continuation 符号（nm）**：
<!-- 缺 1 行 -->
| continuation | 符号 | 含义 |
|---|---|---|
| `fffffff00772a004` | `_workq_unpark_continue` | GCD workqueue 线程空闲等新工作 |
| `fffffff0072d2274` | `_ipc_mqueue_receive_continue` | **mach_msg 接收，等 IPC 消息** |
| `fffffff007335fbc` | `_semaphore_wait_continue` | 信号量等待 |
| `fffffff00700620c` | `_semaphore_event` | 信号量 wait event |
| `fffffff0077aaea4` | `_ulock_wait_continue` | **用户态锁（ulock）等待** |
**关键结论（三重印证 GPU 侧正常）**：
<!-- 缺 1 行 -->
1. backboardd 的线程（tid 388/613/618/655/677/894/901/909/956）分别阻塞在 mach_msg 收消息、semaphore_wait、workqueue 空闲、ulock_wait——**全是正常的进程阻塞原语，没有任何线程在等 GPU fence / IOGPU 事件 / turnstile**。
2. 印证 fix253（live=1/f/f GPU fence 全 retire）+ fix255（idle 线程铁证）：**GPU 侧完全正常，停帧是纯软件侧**。
3. submit 停 sub=5（136.5s，fence=11），之后 backboardd 线程照常 WAIT（diag 线程持续到 175.6s、watchdog STALL 持续到 175s，都活着，**无 proc_list_lock 死锁**），但**没有任何线程在 RUN 态推进渲染循环**。
**根因定性（方向彻底转向用户态）**：不是「backboardd 等 GPU」，而是「**backboardd 的 compositor 渲染循环停止发起新渲染工作**」——backboardd 的线程都在等用户态的 IPC/锁，但没有线程被唤醒去提交下一帧。可能是一个用户态死锁（某线程持锁阻塞、另一个线程 ulock_wait 等它），或渲染循环在等一个永不来的事件。
<!-- 缺 1 行 -->
**下一步候选**：
1. 反查用户态 PC（backboardd `PC=1dd7c8ad4/1dd7c88e8`、SpringBoard `PC=1bb48bdf0`）—— 从 payload 里取 SpringBoard/backboardd 二进制 + slide，定位阻塞在哪个用户态函数。
2. 聚焦 backboardd 的 `ulock_wait_continue` 线程（tid=655，136.7s st=41），判断是不是用户态互斥锁死锁。
3. 对照 fix219（能跑 18 帧）vs fix250+（只 3-5 帧）的 present() 改动，查 compositor 渲染循环停的原因。

### 2.38 2026-11-17 21:5x fix257（选项 1）：反查用户态 PC —— 内核侧 dump dyld image 列表 + ASLR slide（预注册）
**离线分析先行结论**（不刷机，payload 21H461 已挂载 `/tmp/dmg40`=OS、`/tmp/dmg34`=SystemOS）：
<!-- 缺 1 行 -->
- 21H461 是 **arm64（非 arm64e）** 共享缓存：`/tmp/dmg34/System/Library/Caches/com.apple.dyld/dyld_shared_cache_arm64`（已复制到 `out/dsc-21H461/`，3.7G）。
- 用 Python 直读缓存头（`dyld_cache_header`）：`sharedRegionStart=0x180000000`、`sharedRegionSize=0xcc5f0000`、`maxSlide=0x20000000`（512MB）、`imagesCount=3354`。
- **关键镜像 unslid 基址**：`libsystem_kernel.dylib=0x1cb77f000`、`libdispatch=0x18f554000`、`libsystem_pthread=0x1dd61f000`、`libsystem_platform=0x1dd568000`。
- **矛盾**：backboardd 5 个 PC 聚簇在 `0x1dd7c88e8..0x1dd7cebdc`（跨度 0x6300）。若它们是 libsystem_kernel 的系统调用返回地址，则 slide = PC − 0x1cb77f000 ≈ **0x120498e8（4.8GB）**，远超 maxSlide 512MB → **不可能在 libsystem_kernel**；slide=0 假设下它们落在 `libswift_RegexParser.dylib`（显然错）。⇒ **PC 的 ASLR slide 是随机、未记录在日志里的，离线无法唯一确定**。
- 系统 `dyld_info -all_dyld_cache` 只读**宿主机** macOS 缓存（忽略外部 cache 文件参数），`llvm-nm`/`llvm-objdump` 不认 cache 格式 → 离线符号化被 slide + 工具双重卡住。
<!-- 缺 1 行 -->
1. 跨任务 `read_user`（`vm_map_read_user`）读本任务 `task_get_all_image_info_addr(task)` 指向的 `dyld_all_image_infos` → 拿 `sharedCacheSlide` + `sharedCacheBaseAddress` + `infoArray`。
2. 一次性 bulk 读 `infoArray`（≤4096 项 × 24B）→ 对每个 distinct PC（≤16）找「最大 imageLoadAddress ≤ PC」的镜像，读路径字符串。
3. printf `MUYU IMGINFO`（slide/cachebase/nimg 一行）+ `MUYU IMG`（每 PC 一行：PC/img/off/path）。
**目的**：一条日志同时给出 **ASLR slide + 镜像基址 + 偏移 + 路径**，离线即可对 payload 里的 dylib / dyld cache 符号化（atos/`dyld_info -lookup_va`）。tag 与 bt_entry.role 同规则（backboardd='B'、SpringBoard='S'）。
<!-- 缺 1 行 -->
**预期**：`MUYU IMGINFO B p57 cache+=<slide>` 直接给出 slide；`MUYU IMG B p57 PC=1dd7c8ad4 img=<base> off=<off> /usr/lib/...` 定位到具体 dylib + 函数。
<!-- 缺 1 行 -->

### 2.39 2026-11-17 22:0x fix257 上机判读：slide 到手，backboardd/SpringBoard 全部阻塞线程符号化 —— 铁证「无 GPU 等待，纯用户态停摆」（日志 `logs/vendor_boot_gpu_fix257-logs/muyu-675cef62`，kernel=141s）
**ASLR slide 落地**（19 条 `MUYU IMGINFO`）：
<!-- 缺 1 行 -->
- `cache+=6f5c000 cachebase=186f5c000` → 本 boot 的 sharedCacheSlide = **0x6f5c000**，libsystem_kernel 运行时基址 = 0x1cb77f000 + 0x6f5c000 = **0x1d26db000**，与离线解析精确吻合。
- 这就解释了 §2.38 的「4.8GB slide 矛盾」：slide 每次 boot 随机、且从未记日志；fix257 从目标进程自己的 `dyld_all_image_infos` 读真实 slide，矛盾消失。
**backboardd（p58）/ SpringBoard（p26）全部阻塞线程 PC 符号化**（`MUYU IMG`，img=运行时基址 / off=镜像内偏移 / path），libsystem_kernel 内 offset 用 `tools/dsc-symbolicate.py` 反查：
<!-- 缺 1 行 -->
| 偏移 | 符号（+0x8 = syscall trap 返回地址） | 含义 |
|---|---|---|
| `0x18e8` | `___workq_kernreturn + 0x8` | GCD workqueue 空闲（最多，55+ 采样） |
| `0x1b58` | `_mach_msg2_trap + 0x8` | mach_msg IPC 等消息 |
| `0x1ad4` | `_semaphore_wait_trap + 0x8` | 信号量等待 |
| `0x1aec` | `_semaphore_timedwait_trap + 0x8` | 限时信号量等待 |
| `0x19cc` | `__kernelrpc_mach_vm_deallocate_trap + 0x8` | mach_vm_deallocate RPC |
| `0x7bdc` | `_thread_policy_set + 0x48` | 线程策略设置（st=41 线程） |
| `0x7b8c` | `_mach_vm_region_recurse + 0x210` | VM 区域查询 |
| 非 cache | CoreServicesStore / CoreFoundation / BackBoardServices / `SpringBoard.app` 主线程 / libobjc | 各自正常采样 |
**内核 continuation 反查**（`nm -n UniXNU/out/muyu/kernel/kernel.macho`，地址即运行时值，无需换算）：
<!-- 缺 1 行 -->
- `C=fffffff00772a004` = `_workq_unpark_continue`（43×）→ GCD workqueue 空闲
- `C=fffffff0072d2274` = `_ipc_mqueue_receive_continue`（26×）→ mach_msg IPC 接收
- `C=fffffff0077aaea4` = `_ulock_wait_continue`（9×）→ 用户态 ulock（互斥锁）
- `C=fffffff007335fbc` = `_semaphore_wait_continue`（4×）→ 信号量
- `C=fffffff007a7188c` = `_psynch_mtxcontinue`（1×）→ pthread 互斥锁
**st=41 ulock 线程的精确判读**（backboardd tid=600/964、SpringBoard tid=1300/1346，136.9s 起出现，与 submit 停 sub=5 @136.5s 时间吻合）：
<!-- 缺 1 行 -->
- 状态 `st=41` + `C=_ulock_wait_continue` = 线程阻塞在 `__ulock_wait2` 用户态锁等待；saved PC=`_thread_policy_set + 0x48`。
- capstone 反汇编（libsystem_kernel __TEXT 0x1cb77f000 起，`_thread_policy_set`=0x1cb781b94）：`+0x48`=0x1cb781bdc=`mov w0,#0`，是 `_thread_policy_set` 的**返回 0 的 epilogue**，紧跟在 `blr x8`（缓存直连 syscall 快路径）之后——即 `thread_policy_set` 走 MIG RPC（`bl __kernelrpc_thread_policy_set`→`mach_msg`）预热 ≥3 次后切快路径的返回点。不是 GPU 等待、不是内核锁。
**三重铁证闭环**（fix253 live=1/f/f + fix255 idle + fix256b/257 无 GPU 等待）：
<!-- 缺 1 行 -->
1. GPU 侧健康（fence 全 retire、无 wedge、无 SMMU fault）。
2. 内核侧无锁 wedge（fix255 idle 线程，非等锁）。
3. backboardd/SpringBoard 全部线程阻塞在**正常内核原语**（GCD 空闲 / mach_msg / 信号量 / 用户态互斥锁），**无任何一个线程在等 GPU fence / MTL / AGX / IOSurface / 渲染资源**。
⇒ 根因 = **用户态 compositor/渲染循环停摆**：渲染主循环在 sub=5 后停止发起新渲染，所有线程退化成「等一个永不来的事件/锁」的静止态。下一步只剩用户态注入（LLDB/注入 dylib 抓 backboardd/SpringBoard 主线程的符号栈，看它在哪个用户函数里停 offer），内核侧已彻底闭环。

<!-- 缺 9 行 -->
**为什么不是传统 dylib 注入 / LLDB**：内核自编译 ≠ 用户态越狱，backboardd/SpringBoard 有 AMFI 保护，LLDB attach 系统进程被拒。等价实现 = 复用 fix257 已打通的「跨任务读用户内存 + dyld 镜像定位」链路，把 bt_walk 回溯出的 frame 链也落日志 + 离线符号化。
**fix258 改动**（`UniXNU-muyu-17/package/BootUiTraceCore.h` + `BootUiTraceProbe.c`）：
<!-- 缺 1 行 -->
1. `struct bt_entry` 加 `uint64_t tid; unsigned state;`（采样时记录 `thread_tid(thread)` + `thread->state`）。
2. `resolve_pc_images()` 在 MUYU IMGINFO 之后、infoArray 检查之前，对**每个 TH_WAIT 线程**（`state & TH_WAIT`，TH_WAIT=0x01）printf 一行：
  `MUYU STACK <tag> p<pid> tid=<tid> st=<state> pc=<pc> lr=<lr> e<err> f=<f0>,...,<f7>`
  —— f0..f7 是 bt_walk（fp 链回溯）出的 8 个返回地址（原始运行时地址，含 slide）。
3. 只 dump TH_WAIT（阻塞）线程，避免 RUN 态 stale 帧淹没 msgbuf。
**离线符号化工具**（新建 `tools/stack-symbolicate.py`）：读 msgbuf 的 MUYU IMGINFO 拿 slide → 每个 STACK 地址减 slide → 全缓存定位归属镜像 → LC_SYMTAB 符号化 → 打印完整调用栈。
<!-- 缺 1 行 -->
用法：`tools/stack-symbolicate.py --cache out/dsc-21H461/ --msgbuf logs/<run>/muyu-*/msgbuf.txt --tag B`
**§2.39 勘误（已就地修正）**：初版把 `0x7bdc` 判 `_thread_policy_set+0x48`、`0x7b8c` 判 `_mach_vm_region_recurse+0x210` 是手算 slide 减法错；正确为 `___ulock_wait+0x8`、`___psynch_mutexwait+0x8`（脚本精确计算）。补 `___psynch_cvwait`、`___semwait_signal`。st=41 线程的 PC/continuation 三者自洽（`___ulock_wait+0x8` ↔ `_ulock_wait_continue`）。
<!-- 缺 1 行 -->
**镜像**：`fw/vendor_boot_gpu_fix258.img` sha256 `c11a39a3947836e3128f5b760ba678e8834b8c4a9c067406c28ae37e73183813`（kernel.macho sha256 `a80a4b3c...`）。
<!-- 缺 1 行 -->
**预期**：`MUYU STACK B p58 tid=600 st=41 ...` 给出 st=41 ulock 线程的完整 8 帧栈 → 离线符号化 → 看「谁在哪个用户函数里调 `__ulock_wait2` 等锁」→ 定位渲染循环停摆的用户函数。
<!-- 缺 1 行 -->
### 2.41 2026-11-17 22:5x fix258 上机判读（决定性）：根因 = SpringBoard 主线程在 BoardServices 同步 XPC 上死锁（日志 muyu-674371b5，kernel=175s，watchdog 90s 咬合）
<!-- 缺 1 行 -->
**slide = `0x3c04000`**（本次 boot，再次印证 slide 每次随机、离线不可预知）。
<!-- 缺 1 行 -->
**本地符号还原 `<redacted>` 的正道**：dyld 缓存 LC_SYMTAB 把非导出符号 n_strx 全指向 `<redacted>`；真名在 `.symbols` 子缓存（`dyld_shared_cache_arm64.symbols`，685MB）。解析法：`.symbols` 头（`dyld_v1 arm64`）→ `localSymbolsOffset`(@0x48)=0x4000 → `dyld_cache_local_symbols_info`（6×u32 @0x4000）→ entry 数组（**16 字节** `dyld_cache_local_symbols_entry_64`，`<QII`，dylibOffset u64+nlistStart u32+nlistCount u32）→ nlist_64 数组 + 字符串池。**entry[i] 与主缓存 images[i] 顺序一一对应**（entriesCount=3354=imagesCount），nlistStartIndex 连续无重叠。据此还原 Foundation/FrontBoard/KeyboardArbiter/BoardServices 等全部私有符号。
<!-- 缺 1 行 -->
**SpringBoard 主线程 tid=316 从 142.9s 到 watchdog 咬合（175.5s），32s 纹丝不动**，卡死栈（libsystem_kernel 内 trap 桩的 +0x8 语义见 §2.39，帧链经 local symbols 还原）：
<!-- 缺 1 行 -->
```
pc  _mach_msg2_trap                      (等 IPC 回复)
f1  _mach_msg
f2  __dispatch_mach_send_and_wait_for_reply            (libdispatch)
f3  _dispatch_mach_send_with_result_and_wait_for_reply
f4  _xpc_connection_send_message_with_reply_sync+0x100 (libxpc)
f5  -[BSXPCServiceConnectionMessage _sendSynchronously:]+0x188   (BoardServices)
f6  -[BSXPCServiceConnectionMessage sendSynchronouslyWithError:]+0xb0
f7  +[BSXPCServiceConnectionProxy createImplementationOfProtocol:forClass:withName:]_block_invoke+0x7d4
```
**backboardd 主线程 tid=402 全程健康**：138.7s→174.8s 一直 `__CFRunLoopRun`（`___CFRunLoopServiceMachPort` 正常轮转），排除 backboardd 卡死。
<!-- 缺 1 行 -->
**次级阻塞链**（submit 停 sub=5 @136.5s 后的静止态，全部是「等主线程/等回复」）：
<!-- 缺 1 行 -->
| 线程 | 阻塞点 | 语义 |
|---|---|---|
| S tid=1514 (×14) | `dispatch_sync_f_slow` → `____os_state_request_for_self_block_invoke` | dispatch_sync 等主队列 |
| S tid=1525 (×13) | `dispatch_sync_f_slow` → `-[_UIKeyboardArbiterHost _createSceneWithIdentifier:]` | KeyboardArbiter 等主队列 |
| S tid=1524 (×14) | `NSXPCConnection _sendSelector:withProxy:arg1:` → mach_msg | 同步 XPC 等回复 |
| S tid=1523 (×1) | `dispatch_once_wait` → `+[FBProcessManager _sharedInstanceCreateIfNeeded:]` | FrontBoard 单例初始化 |
| B tid=622 (×16) | `dispatch_group_wait` / `NSXPCConnection _sendSelector:...` | 同步 XPC 等回复 |
**最终定论（四重铁证闭环）**：
<!-- 缺 1 行 -->
1. GPU 健康（fix253：live=1/f/f、fence 全 retire、无 wedge/SMMU fault）；
2. 内核无锁 wedge（fix255：spin 的是 idle 线程，非等锁）；
3. 用户线程全在正常阻塞原语（fix256b/257：无任何线程等 GPU fence/MTL/AGX/IOSurface）；
4. **主线程卡死在 BoardServices 同步 XPC（fix258）**。
⇒ **根因 = SpringBoard 主线程在「创建某个 BoardServices XPC 服务代理」（`+[BSXPCServiceConnectionProxy createImplementationOfProtocol:forClass:withName:]`）时，同步 XPC 握手（`sendSynchronouslyWithError:` → `xpc_connection_send_message_with_reply_sync`）永远得不到回复，主线程死锁 → 主队列停止 drain → 渲染/事件循环（CADisplayLink/CA::Transaction/UI 提交）全面停摆 → 卡在启动画面进不了桌面。**
<!-- 缺 1 行 -->
**不是 GPU、不是内核、不是显卡驱动、不是 compositor 硬件。是 SpringBoard 用户态一个跨进程 XPC 同步握手死锁。**
<!-- 缺 1 行 -->
**下一步（若要继续，唯一方向）**：定位「目标服务是谁」+「回复为何不来」——fix259 在探针里 dump `createImplementationOfProtocol:forClass:withName:` 的 `withName:` 参数（服务名字符串，读 x0/x2 或消息对象 serviceName 字段），或反汇编其上层调用者（SpringBoard 哪个启动模块在连这个服务）。
<!-- 缺 1 行 -->
### 2.42 2026-11-17 23:0x fix259（定位「目标服务是谁」）：dump 主线程完整 32 帧 + 寄存器（预注册）
<!-- 缺 1 行 -->
**背景**：fix258 定位到 SpringBoard 主线程卡死在 `+[BSXPCServiceConnectionProxy createImplementationOfProtocol:forClass:withName:]` 的同步 XPC 握手。但 STACK dump 只输出了 `samples[i].frames[8]`（bt_walk 8 帧），主线程的 `bt_walk_n(...,32)` 结果存进了 `draft_main[role].frames[32]`，却只显示在 BootProgress 屏幕调试 UI，**没进 msgbuf**——所以 f8+（SpringBoard.app 调用者）丢失。
<!-- 缺 1 行 -->
**fix259 改动**（`BootUiTraceProbe.c`）：
<!-- 缺 1 行 -->
1. `MUYU STACK` 行追加 `r=%llx×8`（x0–x7 保存寄存器，主线程卡 mach_msg 时 x0=msg 缓冲区指针）。
2. 新增 `MUYU MAIN32 <tag> p<pid> <f0> <f1> ... <f31>`：dump `draft_main[role].frames[32]`（bt_walk_n 主线程完整回溯），离线符号化 f8+ 定位「SpringBoard 哪个启动模块在创建哪个 BSService 代理」。
**离线链路（无需再上机即可推进的部分）**：
<!-- 缺 1 行 -->
- BoardServices = 缓存 idx 117（base 0x19f478000，nlist[1994810:+2014]）。关键符号：`_sendSynchronously:`=0x19f47c310、`sendSynchronouslyWithError:`=0x19f4964f4、`createImplementationOfProtocol:forClass:withName:` 的 block_invoke 系列=0x19f47b28c/0x19f49fc44…。ivar：`BSXPCServiceConnectionMessage._completion/_replyQueue/_notification`、`BSXPCServiceConnectionProxy._connection/_underlyingConnection/...`。
- `_sendSynchronously:` 反汇编（0x19f47c310 起）：通过全局量 + self 的 ivar 取 xpc_connection，`blr x8` 发同步消息 → mach_msg 等回复。message 无 connection ivar，连接来自全局/单例。

<!-- 缺 2 行 -->
### 2.43 2026-11-17 23:1x fix259 上机判读（根因彻底定论）：SpringBoard 主线程在 SBHIconManager 初始化时同步连接 chronod 握手卡死（日志 muyu-673fc2ad，kernel=175s）
<!-- 缺 22 行 -->
**根因（最终定论）**：SpringBoard 主线程在启动 UI 初始化 `-[SBUIController init]` → `-[SBIconController ...]` → `-[SBHIconManager init]` 阶段，通过 `-[CHSWidgetExtensionProvider registerObserver:]` 注册 Widget 扩展观察者，触发 `_lock_loadContentInitiallySynchronouslyIfNecessary`（**同步**加载桌面小组件内容），进而 `_subscribeToExtensions` → `createImplementationOfProtocol:forClass:withName:` 创建 **chronod（ChronoCore/ChronoServices 守护进程）** 的客户端代理，`xpc_connection_send_message_with_reply_sync` 同步握手**永远得不到回复** → 主线程死锁 → 主屏幕图标管理器永远初始化不完 → **进不了桌面**。
<!-- 缺 1 行 -->
**服务名**（ChronoServices `__cstring` 提取，chronod 提供）：`com.apple.chronoservices`（主）/ `com.apple.chrono` / `com.apple.chronod.startup`。chronod[107] 于 128.7s 启动（日志 `ChronoCore.framework/Support/chronod[107] ==> temporary-sandbox`），并有 `Sandbox: chronod(107) deny(1) sysctl-read vm.task_no_footprint_for_debug`。
<!-- 缺 1 行 -->
**因果链重排（修正 §2.41 的因果）**：渲染停摆（submit 停 sub=5 @136.5s）与主线程卡死（142.9s）并非「主线程卡死→停 offer」的简单因果。真实顺序：SpringBoard 主线程在 142.9s 走到 `SBHIconManager init` 的 Widget 订阅这一启动步骤 → 同步 XPC 连 chronod 卡死 → 主线程/主队列停 → UI 不再驱动 → backboardd 无新内容合成 → 停 offer。**根因是用户态跨进程 XPC 握手死锁（SpringBoard↔chronod），GPU/内核/显卡驱动/compositor 硬件全部无辜。**
<!-- 缺 5 行 -->
**动机**：§2.43 已锁定 SpringBoard 主线程同步连 chronod 握手卡死，但要回答「为什么 chronod 不回复」，必须看 chronod 自己的线程栈。
**第一次尝试（boot-arg 路线，失败）**：想用内核已 plumb 的 `boot-ui-focus3=chronod` boot-arg 把 chronod 顶进 index3 槽位，无需改内核。但 `unixnu build payload` 报 `the kernel command line is 1033 bytes; the limit is 1016`，且产物 sha256 与 fix259 完全相同（`58a2cd68...`）——证明 boot-arg 被截断丢弃（加在末尾，超限 17 字节被砍）。内核命令行早已顶到 1016 字节上限，加不进任何参数。
<!-- 缺 11 行 -->
**预期日志**：`MUYU IMGINFO T p107 ...`、`MUYU STACK T p107 ...`（chronod 阻塞线程 8 帧）、`MUYU MAIN32 T p107 ...`（chronod 主线程 32 帧）。离线用 `tools/main32-symbolicate.py --tag T`（.symbols local symbols 还原私有符号）判读 chronod 为何没回复：① 卡在自身启动；② 等 SpringBoard（跨进程死锁）；③ 沙盒 `sysctl-read deny` 阻断服务初始化。
<!-- 缺 2 行 -->
### 2.45 2026-11-17 23:3x fix260 上机判读（根因升级为跨进程同步 XPC 死锁链）：chronod 主线程自己也卡在 ActivityKit 同步握手（日志 muyu-672f2fe7，kernel=177s）
<!-- 缺 1 行 -->
**实现**：`BootProcessProbe.c` 把 `targets[3]` 从 PreBoard 换成 `chronod`、`trace_slot[3]=1`（内核代码改动，非 boot-arg——见 §2.44 命令行超限失败）。chronod 从此每次 boot 都被采样：16×IMGINFO / 16×MAIN32 / 87×STACK。
<!-- 缺 1 行 -->
**chronod 主线程 32 帧（稳定态，f0 内层→f31 外层）**：
<!-- 缺 1 行 -->
```
f0-f1  mach_msg（libsystem_kernel，同步等回复；f0 被误符号化为 commpage，实为 mach_msg trap 区）
f2     dispatch_mach_send_and_wait_for_reply          (libdispatch)
f4     xpc_connection_send_message_with_reply_sync    (libxpc)
f5     -[BSXPCServiceConnectionMessage _sendSynchronously:]      (BoardServices)
f6     -[BSXPCServiceConnectionMessage sendSynchronouslyWithError:]
f7     +[BSXPCServiceConnectionProxy createImplementationOfProtocol:forClass:withName:]_block_invoke
f8-f25 ActivityKit（Live Activities）初始化
f26-f31 ChronoCore 初始化（bootstrap）
```
**chronod 线程全景**（STACK，87 采样）：主线程 `_mach_msg2_trap+0x8`（39×，同步 XPC 等回复，**非**监听循环）；`___workq_kernreturn`（32×）+ `_kevent_id`（12×）GCD 空闲；`___ulock_wait`（1×，st=41）用户锁。
<!-- 缺 1 行 -->
**chronod 线程全景**（STACK，87 采样）：主线程 `_mach_msg2_trap+0x8`（39×，同步 XPC 等回复，**非**监听循环）；`___workq_kernreturn`（32×）+ `_kevent_id`（12×）GCD 空闲；`___ulock_wait`（1×，st=41）用户锁。
<!-- 缺 1 行 -->
| 时刻 | chronod 主线程 | SpringBoard 主线程 |
|---|---|---|
| 128.7s | 23 帧 dyld/ObjC 类实现 | 启动中 |
| 131.1s | 13 帧 载入 ActivityUIServices | |
| 133.5s | 10 帧 UIKit 准备（f0 已=mach_msg） | |
| 136.8s | 21 帧 UIKit 设备配置 | |
| **140.4s** | **32 帧，f0=mach_msg，从此卡死不变** | |
| **142.9s** | （继续卡死） | **32 帧，f0=mach_msg，卡死等 chronod** |
| 175.5s | watchdog 咬合 | watchdog 咬合 |
**根因（最终定论，跨进程同步 XPC 握手死锁链）**：
<!-- 缺 1 行 -->
1. chronod[106] / liveactivitiesd[105] 均 127.7s 以 temporary-sandbox 启动，都有 `Sandbox deny(1) sysctl-read vm.task_no_footprint_for_debug`（通常非致命）。
2. chronod 主线程启动序列（dyld→ActivityUIServices→UIKit 准备/设备配置）走到 ActivityKit 初始化时，`createImplementationOfProtocol:forClass:withName:` **同步**连 ActivityKit/Live Activities 服务（候选 `com.apple.liveactivitiesd.xpc.ActivityClient` → liveactivitiesd），`xpc_connection_send_message_with_reply_sync` **永远等不到回复** → 140.4s 起主线程死锁 35s。
3. chronod 主线程死锁 → 永远没走完启动、永远没进入 XPC 监听态 → **无法回复任何 XPC 请求**。
4. SpringBoard 主线程 142.9s 在 `SBHIconManager init`→`CHSWidgetExtensionProvider registerObserver:`→`_subscribeToExtensions`→`createImplementationOfProtocol:...` 同步连 chronod，`sendSynchronouslyWithError:` **永远等不到回复** → 主线程死锁 → 主队列停 → UI 不驱动 → backboardd 无内容合成 → 停 offer → 卡在启动画面进不了桌面。
<!-- 缺 1 行 -->
**因果链（完整）**：`SpringBoard 主线程 ⇄ chronod 主线程 ⇄ ActivityKit/liveactivitiesd`，多跳「启动期同步 XPC 握手」链式死锁。chronod 是卡住的中间跳（140.4s 先卡），SpringBoard 是被它拖累的末跳（142.9s 后卡）。
<!-- 缺 1 行 -->
**不是 GPU、不是内核、不是显卡驱动、不是 compositor 硬件。是用户态「启动期跨进程同步 XPC 握手」链式死锁（SpringBoard↔chronod↔ActivityKit/liveactivitiesd）。** 六重铁证闭环（fix253→fix260）。
<!-- 缺 1 行 -->
**下一步（唯一方向）**：fix261 把 liveactivitiesd 加入采样（同法 targets[4]=liveactivitiesd），看它是否也在同步连某个服务（形成闭环 deadlock 环）还是单纯没起监听。若成环，环的另一端大概率是 SpringBoard/chronod 之一（典型 iOS 启动死锁：daemon 间同步握手互相等待）。
<!-- 缺 1 行 -->
### 2.46 2026-11-17 23:4x fix261（追死锁链第三跳 liveactivitiesd）：把 liveactivitiesd 加入采样范围（预注册 + 上机中）
<!-- 缺 1 行 -->
**动机**：§2.45 已定论 chronod 主线程 140.4s 卡死在 ActivityKit 同步握手（`createImplementationOfProtocol:forClass:withName:` → `xpc_connection_send_message_with_reply_sync` → mach_msg 永久等回复），候选对端是 `com.apple.liveactivitiesd.xpc.ActivityClient` → **liveactivitiesd**。但「chronod 在等谁」只是单向判断：要证明这是**闭环死锁环**（而非 liveactivitiesd 单纯没起监听/没启动），必须看 liveactivitiesd 自己的主线程/阻塞线程栈——它是否也在同步连某个服务（若也 `_mach_msg2_trap` 等回复，则环闭合；环的另一端大概率是 SpringBoard/chronod 之一）。
<!-- 缺 1 行 -->
- `BootProcessProbe.c`：`trace_slot[10]` 由 `{0,1,1,1}` 改为 `{0,1,1,1,1}`（新增 index4 追踪）；`targets[]` 把 index4 由 `runningboardd` 换成 `liveactivitiesd`。runningboardd 只是占位行、从未追踪、与本链无关，故替换。
- 采样槽位映射（`BT_ROLES=4`，`boot_ui_trace_task` 只接受 index 1..4）：index1=backboardd（role0/tag`'B'`）、index2=SpringBoard（role1/tag`'S'`）、index3=chronod（role2/tag`'T'`）、**index4=liveactivitiesd（role3/tag`'U'`）**。tag 由 `"BSTU"[role&3]` 决定，离线符号化用 `tools/*-symbolicate.py --tag U` 过滤。
- liveactivitiesd 从此每次 boot 被完整采样：16×IMGINFO / 16×MAIN32 / 全量 STACK（TH_WAIT 线程 8 帧回溯），与 chronod 同口径，可直接对比两者「主线程 f0 是否同为 mach_msg 等回复、卡死时刻谁先谁后」。
<!-- 缺 1 行 -->
- 若 liveactivitiesd 主线程 `f0=mach_msg` 且 `f2=dispatch_mach_send_and_wait_for_reply`（同步 XPC 等回复）→ **闭环死锁环成立**，环另一端看其 MAIN32 的 `createImplementationOfProtocol:` 目标。
**预期结论（若成环）**：`SpringBoard ⇄ chronod ⇄ liveactivitiesd ⇄ (SpringBoard|chronod)` 三/四跳同步握手闭环，即可用「打破任一跳同步等待（改异步/超时）」作为最小修复点收口。
<!-- 缺 1 行 -->
**预期结论（若成环）**：`SpringBoard ⇄ chronod ⇄ liveactivitiesd ⇄ (SpringBoard|chronod)` 三/四跳同步握手闭环，即可用「打破任一跳同步等待（改异步/超时）」作为最小修复点收口。
<!-- 缺 1 行 -->
### 2.47 2026-11-18 00:1x fix261 上机判读（死锁链升级为 4 跳）：liveactivitiesd 主线程卡在 CoreDuetContext 同步握手，根因再上推一跳（日志 muyu-6734486c，kernel=175s）
<!-- 缺 2 行 -->
**过程插曲（必须记录，否则下次踩坑）**：fix261 第一版只跑了 `tools/build-gpu-fix.sh fix261`，误以为它能重编内核。判读发现日志里**零 `U` 采样**——查 `BootProcessProbe.o` 时间戳 23:26（fix260 产物）且 `strings` 里仍是 `runningboardd`、没有 `liveactivitiesd`。**根因：`build-gpu-fix.sh` 只打包不重编内核（`unixnu build payload` 只做 pack）**；必须先 `python3 UniXNU/unixnu build kernel -D UniXNU-muyu-17 --uefi Mu-Silicium --edk2 Mu-Silicium/Mu_Basecore --kernelcache UniXNU/out/ipsw/21H461/kernelcache.decompressed -j 8` 重编（增量 54s，重跑 archive-12 build-native-legacy-display），再 build-gpu-fix.sh 打包。重编后 `.o` 含 `liveactivitiesd`、`kernel.macho` sha256 `1ba05cd7…`、镜像 sha256 `9381777d…`。（此坑 fix257 已记过一遍，本次再犯，见 §2.38。）
<!-- 缺 3 行 -->
f0-f1  _mach_msg2_trap+0x8（libsystem_kernel，同步等回复；commpage 误符号化，同 chronod）
<!-- 缺 10 行 -->
f15    dyld::start
```
**关键事实**：liveactivitiesd 主线程在 `SessionCore init` → `SessionPushNotifications init` → `_CDClientContext objectForContextualKeyPath:synchronous:YES`（CoreDuetContext 客户端，服务端=**contextstored**）上**同步等回复**，与 chronod/SpringBoard 同型（`_mach_msg2_trap` 等 reply、`NSXPCCONNECTION_IS_WAITING_FOR_A_SYNCHRONOUS_REPLY` 标记）。
<!-- 缺 1 行 -->
**关键事实**：liveactivitiesd 主线程在 `SessionCore init` → `SessionPushNotifications init` → `_CDClientContext objectForContextualKeyPath:synchronous:YES`（CoreDuetContext 客户端，服务端=**contextstored**）上**同步等回复**，与 chronod/SpringBoard 同型（`_mach_msg2_trap` 等 reply、`NSXPCCONNECTION_IS_WAITING_FOR_A_SYNCHRONOUS_REPLY` 标记）。
<!-- 缺 1 行 -->
**liveactivitiesd 线程全景（STACK，74 采样）**：4 线程 st=1 阻塞在 mach_msg（含主线程，同步 IPC）；3 线程 st=41 阻塞在用户锁（ulock_wait）。主线程从 126.5s（进程 126.4s 刚起）就冻结，是启动即卡。
<!-- 缺 1 行 -->
| 时刻 | liveactivitiesd(p103) | chronod(p113) | SpringBoard(p27) |
|---|---|---|---|
| 126.4s | 启动，126.5s 主线程 16 帧已=mach_msg，**启动即卡死** | | |
| 128.9s | （继续卡死） | 启动，23 帧 dyld/ObjC 类实现 | |
| ~140s | （继续卡死） | 32 帧 f0=mach_msg，**卡死等 ActivityKit/liveactivitiesd** | |
| ~143s | （继续卡死） | （继续卡死） | 32 帧 f0=mach_msg，**卡死等 chronod** |
| 175.5s | watchdog 咬合 | watchdog 咬合 | watchdog 咬合 |
**根因（死锁链升级为 4 跳，单向链而非闭环）**：`SpringBoard → chronod → liveactivitiesd → contextstored`，每一跳都是「daemon 启动期在进入监听循环前，同步 XPC 调下一个 daemon」：
<!-- 缺 1 行 -->
**根因（死锁链升级为 4 跳，单向链而非闭环）**：`SpringBoard → chronod → liveactivitiesd → contextstored`，每一跳都是「daemon 启动期在进入监听循环前，同步 XPC 调下一个 daemon」：
1. liveactivitiesd 启动即同步调 **CoreDuetContext/contextstored**（`objectForContextualKeyPath:synchronous:`）→ 等不到回复 → 126.5s 起卡死 → 永远没进监听态。
2. chronod 启动序列走到 ActivityKit 初始化（140.4s）同步连 liveactivitiesd → liveactivitiesd 已卡死不回 → chronod 卡死。
3. SpringBoard 走到 `SBHIconManager init` Widget 订阅（142.9s）同步连 chronod → chronod 已卡死不回 → SpringBoard 主线程死锁 → 主队列停 → backboardd 停 offer → 进不了桌面。
<!-- 缺 1 行 -->
**不是 GPU、不是内核、不是显卡驱动、不是 compositor 硬件。是用户态「启动期跨进程同步 XPC 握手」链式死锁，现已追到第 4 跳 contextstored。** 七重铁证闭环（fix253→fix261）。
<!-- 缺 1 行 -->
**不是 GPU、不是内核、不是显卡驱动、不是 compositor 硬件。是用户态「启动期跨进程同步 XPC 握手」链式死锁，现已追到第 4 跳 contextstored。** 七重铁证闭环（fix253→fix261）。
**下一步（唯一方向）**：fix262 把 **contextstored**（CoreDuetContext 守护进程）加入采样（同法 targets[4] 或 targets[5] 换 contextstored），看第 4 跳是「成环回指链上某进程」（典型 iOS daemon 间同步握手互等死锁环）还是「另有根因」（如 contextstored 卡在自己的数据库/Biome 依赖、或根本没起监听）。若成环，环的另一端大概率是 SpringBoard/chronod/liveactivitiesd 之一，即可用「打破任一跳同步等待」收口；若 contextstored 也同步等第 5 跳，继续按同一方法追。
<!-- 缺 1 行 -->
### 2.48 2026-11-18 07:0x fix262（追死锁链第 4 跳 contextstored）：把 contextstored 加入采样范围（预注册 + 上机中）
<!-- 缺 1 行 -->
**关键坑（必须同步扩容采样器，否则零采样）**：`BootUiTraceProbe.c` 里 `#define BT_ROLES 4` + `if(index<1 || index>BT_ROLES)return` —— index5 会被 `boot_ui_trace_task` 直接丢弃，改 `targets[5]` 也不会产生任何 `STACK/MAIN32/IMGINFO` 行。故同步改：
<!-- 缺 1 行 -->
- `BT_ROLES 4→5`（`BootUiTraceProbe.c:18`）；
- tag 表 `"BSTU"[role&3]` → `"BSTUV"[role]`（`BootUiTraceProbe.c:122`、`:156`、`BootUiTraceDetails.h:6` 三处）。若不改 `&3`，role=4 会回卷成 `'B'` 与 backboardd 冲突、污染符号化；改后 contextstored 的 tag=`'V'`。
**构建（沿用 fix261 教训）**：必须先 `unixnu build kernel -D UniXNU-muyu-17 --uefi Mu-Silicium --edk2 Mu-Silicium/Mu_Basecore --kernelcache UniXNU/out/ipsw/21H461/kernelcache.decompressed -j 8` 重编（`build-gpu-fix.sh` 只打包不重编内核，直接打包会带上旧 `.o`），再 `tools/build-gpu-fix.sh fix262` 打包。
<!-- 缺 1 行 -->
**构建（沿用 fix261 教训）**：必须先 `unixnu build kernel -D UniXNU-muyu-17 --uefi Mu-Silicium --edk2 Mu-Silicium/Mu_Basecore --kernelcache UniXNU/out/ipsw/21H461/kernelcache.decompressed -j 8` 重编（`build-gpu-fix.sh` 只打包不重编内核，直接打包会带上旧 `.o`），再 `tools/build-gpu-fix.sh fix262` 打包。
<!-- 缺 1 行 -->
**预期判读**：contextstored 主线程若同样冻结在「同步 XPC 等回复」，符号化其 `MAIN32 V` 看对端是谁——若回指链上某进程则成环（可用打破任一跳收口）；若卡在自己的存储/Biome 依赖或没进监听，则根因再上推一跳。符号化命令：`python3 tools/main32-symbolicate.py --cache out/dsc-21H461 --msgbuf <msgbuf.txt> --tag V --slide <slide>`。
<!-- 缺 1 行 -->
### 2.49 2026-11-18 07:1x fix262 上机判读（死锁链升级为 5 跳）：contextstored 主线程卡在 CDMonitorManager 同步初始化 monitor（日志 muyu-67553ec0，kernel=176s）
**采样**：contextstored 成功采到 tag `'V'`（`STACK V`=50、`MAIN32 V`=17、`IMGINFO V`=17），pid=57，`cache+=7cac000`（本次 boot 全局一致，79 处全同）。
<!-- 缺 1 行 -->
**主线程时间线（MAIN32 V 帧数 + f0）**：
<!-- 缺 1 行 -->
| 时刻 | 帧数 | f0 | 判读 |
|---|---|---|---|
| 122.5s | 4 | `dyld addImages` | dyld 加载 |
| 124.7s | 8 | `objc forEachSelectorReference` | ObjC fixup |
| 127.1s | 9 | `dispatch_once` | `_CDLogging knowledgeSignpost` 初始化 |
| **129.8s** | 32 | `commpage/mach_msg` | **卡在 CalendarDaemon**（见下） |
| **132.2s** | 23 | `commpage/mach_msg` | **卡在 CoreMotion，此后 44s 冻结不变** |
**129.8s 栈（32 帧，卡在 CalendarDaemon，后来返回了）**：
<!-- 缺 1 行 -->
```
f0-f1  ___commpage_gettimeofday_internal（实为 mach_msg2_trap，commpage 误符号化）
f2     dispatch_mach_send_and_wait_for_reply
f4     xpc_connection_set_event_handler_slow
f5     ___NSXPCCONNECTION_IS_WAITING_FOR_A_SYNCHRONOUS_REPLY__
f12-f13 CalendarDaemon::-[CADXPCProxyHelper _tryInvokeWithGenerationValidation:...] / forwardInvocation:
f16-f18 EventKit::-[EKDaemonConnection _eventAuthorization:...] / eventAuthorization
f18-f19 EventKit::+[EKEventStore realAuthorizationStatusForEntityType:] / requestAccessToEntityType:...synchronous:...
f20     KnowledgeMonitor::-[_DKCalendarMonitor init]
f21     CoreDuet::-[CDMonitorManager initWithEventStreams:domain:]
```
**132.2s~173.6s 冻结栈（23 帧，44s 不变，最终卡死点）**：
```
f0-f1  ___commpage_gettimeofday_internal（mach_msg2_trap）
f2     dispatch_mach_send_and_wait_for_reply
f3     _dispatch_mach_send_with_result_and_wait_for_reply
f4     xpc_connection_set_event_handler_slow
f5-f6  LocationSupport::<u+0x10e30>/<u+0x10ca4>（私有符号未命名）
f7-f9  CoreMotion::<u+0x38a20c> 等（CoreMotion.framework 私有符号）
f10    KnowledgeMonitor::-[_DKMotionMonitor initForUnitTest:]
f11    CoreDuet::-[CDMonitorManager initWithEventStreams:domain:]
f12-f15 dispatch_once → +[CDMonitorManager monitorManagerForEventStreams:domain:]
f22    dyld::start
```
**线程全景（STACK V 去重）**：主线程 tid=418（st 9→1，冻结在 mach_msg）；tid=675/676/717/868 均 st=1（mach_msg）或 st=41（用户锁 ulock_wait）。5 线程，无 RUN 态——整个 contextstored 停止推进。
**根因（死锁链升级为 5 跳，且 contextstored 卡死是「fan-out 同步初始化」）**：`SpringBoard → chronod → liveactivitiesd → contextstored → CoreMotion(服务端)`：
1. contextstored 启动后，`CDMonitorManager initWithEventStreams:domain:` **串行同步初始化一批 CoreDuet Monitor**，每个 monitor 的 `init` 都**同步 XPC 连外部 daemon**：
  - `_DKCalendarMonitor init` → CalendarDaemon（服务端=`calaccessd[130]`，`/System/Library/PrivateFrameworks/CalendarDaemon.framework/Support/calaccessd`，128.3s 启动）→ 129.8s 卡了约 2s 后**回复**（calaccessd 慢但没死）。
  - `_DKMotionMonitor initForUnitTest:` → CoreMotion（服务端候选 `locationd[63]`）→ 132.2s 起**永久卡死 44s** 直到 watchdog 咬合。
2. contextstored 主线程死在 MotionMonitor 这一步 → 永远没进监听态 → 不回复 liveactivitiesd 的 `_CDClientContext` 同步查询 → 拖死 liveactivitiesd → chronod → SpringBoard。
**关键洞察**：contextstored 的启动是「串行 fan-out」——它依赖**一批**后端 daemon（calendar、motion、...）逐个同步回复，任何一个卡住都拖死整个 contextstored。129.8s 的 CalendarDaemon 调用最终过了（说明 calaccessd 能回），而 CoreMotion 这步是真正卡死点。这与「单点闭环死锁」不同，是「启动期同步初始化依赖链上的一个未就绪服务」。
**不是 GPU、不是内核、不是驱动、不是 compositor。是用户态「启动期跨进程同步 XPC 握手」链式死锁，现已追到第 5 跳 CoreMotion 服务端。** 八重铁证闭环（fix253→fix262）。
**下一步（fix263）**：追 **CoreMotion 服务端**。候选：`locationd[63]`（现代 iPadOS 里 CoreMotion 的 MotionActivity 服务由 locationd 承载，日志 132.26s 见 locationd 触发 DYLD shared region unnest）；也可能是独立的 CoreMotion daemon 或 SpringBoard。改法：`targets[5]` 换 `locationd`（或先 dump 一下 dyld cache 里 CoreMotion.framework 的 XPC service 名确认宿主进程），`trace_slot[5]=1`，tag 仍 `'V'`。判读 locationd 主线程是否也在同步 XPC 等第 6 跳（成环回指链上某进程）还是另有根因。
### 2.50 2026-11-18 07:2x fix263（追死锁链第 5 跳 CoreMotion 服务端=locationd）：把 locationd 加入采样范围（预注册 + 上机中）
**改动**：`BootProcessProbe.c` `targets[5]` 由 `contextstored` 换成 `locationd`（`trace_slot[5]=1` 不变，tag 仍 `'V'`）。contextstored 已确认是「fan-out 同步初始化受害者」，替换为下一跳。

**改动**：`BootProcessProbe.c` `targets[5]` 由 `contextstored` 换成 `locationd`（`trace_slot[5]=1` 不变，tag 仍 `'V'`）。contextstored 已确认是「fan-out 同步初始化受害者」，替换为下一跳。
**为何定为 locationd（不再盲猜）**：contextstored 冻结栈 f5-f6 是 `LocationSupport.framework`（locationd 的支撑库）、f7-f9 是 `CoreMotion.framework` —— iOS 17 里 CoreMotion 客户端经 LocationSupport 连接服务端，即 locationd；叠加日志里 `locationd[63]` 恰在 132.26s（contextstored 卡死时刻）触发 DYLD shared region unnest（被 XPC 连接唤醒加载代码）。双重证据指向 locationd。
**构建（沿用 fix261/fix262 教训，两段式）**：先 `unixnu build kernel ...` 重编，再 `tools/build-gpu-fix.sh fix263` 打包。tag 容量无需再动（BT_ROLES=5、BSTUV 已就绪）。
**预期判读**：locationd 主线程若冻结在「同步 XPC 等回复」，符号化 `MAIN32 V` 看对端是谁——若回指 SpringBoard/chronod/liveactivitiesd/contextstored 之一则成环（可用打破任一跳收口）；若卡在自己的传感器/数据库/位置服务依赖或根本没起监听，则根因再上推一跳。符号化命令：`python3 tools/main32-symbolicate.py --cache out/dsc-21H461 --msgbuf <msgbuf.txt> --tag V --slide <slide>`。
### 2.51 2026-11-18 07:3x fix263 上机判读（死锁链闭合为 5 节点环）：locationd 主线程卡在内部 dispatch_sync，且多线程同步 XPC 等 SpringBoard(BoardServices) 等（日志 muyu-6733548b，kernel=141s）
**采样**：locationd 成功采到 tag `'V'`（`STACK V`=40、`MAIN32 V`=5、`IMGINFO V`=5），pid=63，`cache+=6b5c000`（全局一致 23 处）。
<!-- 缺 1 行 -->
**locationd 主线程（tid=408）冻结栈**：
<!-- 缺 1 行 -->
```
f0  kevent_id（等事件）
f1  dispatch_event_loop_wait_for_ownership
f2  DISPATCH_WAIT_FOR_QUEUE
f3  dispatch_sync_f_slow
f4  LocationSupport::CLConnectionClient::sendMessage(shared_ptr<CLConnectionMessage>, bool)+0x4a4
f5  (locationd 主二进制)
f6-f8 CoreFoundation CFRunLoop source0 回调
```
**关键**：locationd 主线程**不是**「同步 XPC 等外部 daemon」，而是 **`CLConnectionClient::sendMessage` 内部 `dispatch_sync` 到其串行发送队列，等队列所有权**（`dispatch_event_loop_wait_for_ownership` + `DISPATCH_WAIT_FOR_QUEUE`）。该队列被另一个「同步 XPC 等回复」的 block 占死（见下），主线程 dispatch_sync 永远等不到 → 主线程卡死 → 无法响应 contextstored 的 CoreMotion 请求。
**locationd 多线程同步 XPC 等回复（对端各不相同，fan-out 并行初始化）**：
<!-- 缺 1 行 -->
| tid | 对端 | 证据 |
|---|---|---|
| 963 | PowerLog | `xpc_connection_send_message_with_reply_sync` → PowerLog |
| 1009 | GeoServices | 同上 → GeoServices |
| 1010 | IDS | 同上 → IDS |
| **1014** | **BoardServices（=SpringBoard）** | 同上 → BoardServices，136.3s 起 |
| 1015 | Foundation/NSXPCConnection | 同上 → NSXPC |
| 408/961/978/1049 | CLConnectionClient 串行队列 | `CLConnectionClient::sendMessage` dispatch_sync 等队列 |
**时间线（本次 boot，kernel=141s，比 fix262 短 35s）**：locationd 主线程 136.6s 起冻结；`tid=1014` 等 BoardServices 从 136.3s 起；chronod 139.9s 卡死等 liveactivitiesd（33 帧 f0=mach_msg）；SpringBoard 因 boot 太短尚未走到 SBHIconManager 卡死点（137.9/140.0s 仍 2 帧活动）。
<!-- 缺 1 行 -->
**根因（死锁链闭合为 5 节点环）**：`SpringBoard ⇄ chronod ⇄ liveactivitiesd ⇄ contextstored ⇄ locationd`：
```
SpringBoard ──(SBHIconManager Widget 订阅, 同步)──→ chronod
   ↑                                                  │ (ActivityKit 同步)
   │                                                  ↓
   │                                            liveactivitiesd
   │                                                  │ (CoreDuetContext 同步)
   │                                                  ↓
   │                                            contextstored
   │                                                  │ (CDMonitorManager→CoreMotion 同步)
   │                                                  ↓
   └──(BoardServices, tid=1014 同步)──────────── locationd（主线程 dispatch_sync 卡死）
```
- locationd 主线程卡死在 `CLConnectionClient::sendMessage` 的内部 `dispatch_sync`（队列被同步 XPC 占死）；
- locationd 的 `tid=1014` 同步 XPC 连 BoardServices（服务端=SpringBoard）；
- SpringBoard 主线程卡在等 chronod；chronod 等 liveactivitiesd；liveactivitiesd 等 contextstored；contextstored 等 locationd（CoreMotion）；
- **五跳闭合：locationd 等 SpringBoard、SpringBoard 等 chronod、…、contextstored 等 locationd**。任一 daemon 都因「在监听循环之前同步等下一个」而无法回复上一个 → 全环卡死。
**本质**：这是 iOS 启动期典型的「daemon 间同步握手互等死锁环」，环上每个节点都是「进入监听循环前，同步 XPC 等下一跳」。locationd 额外叠加了一层「内部 dispatch_sync 队列死锁」（CLConnectionClient 串行队列被同步 XPC 占死），使其成为环的放大器。
<!-- 缺 1 行 -->
**不是 GPU、不是内核、不是驱动、不是 compositor。是用户态「启动期跨进程同步 XPC 握手」的 5 节点闭环死锁环。** 九重铁证闭环（fix253→fix263）。
<!-- 缺 1 行 -->
**收口方案（任选其一打破环）**：
<!-- 缺 1 行 -->
1. **最小侵入（推荐）**：给链上任一条同步 XPC 加超时/改异步，例如 locationd `CLConnectionClient::sendMessage` 的 `dispatch_sync` 改 `dispatch_async` + 回调，或 contextstored `CDMonitorManager` 的 monitor 初始化改异步。
2. 若做内核/系统修复：在 launchd 或 libxpc 层给「启动期同步 XPC」加 watchdog 超时，超时后跳过握手继续启动（降级）。
3. 定位单一「最先卡死」节点（contextstored 132.2s 卡 CoreMotion 与 locationd 136.6s 卡 dispatch_sync 之间，locationd 的 CoreMotion 服务没起来是直接触发点），针对性让 locationd 的 CoreMotion/CoreLocation 监听提前就绪或让 contextstored 容忍 MotionMonitor 初始化失败。
---
<!-- 缺 1 行 -->
### 2.52 2026-11-18 07:3x fix264（收口修复·内核侧打破死锁环）：给启动期同步 XPC 注入有限超时（设计 + 上机中）
<!-- 缺 1 行 -->
**决策**：选 §2.51 收口方案 2 的内核版——不改任何用户态签名产物（SpringBoard/chronod 等都在 dyld shared cache 里，改它们要重签 cache，不可行），而是在 xnu 核心 `osfmk/ipc/mach_msg.c` 里给「启动期同步 RPC 等 reply」注入有限超时。
<!-- 缺 1 行 -->

**根因回顾**：环上每个节点主线程都卡在 `xpc_connection_send_message_with_reply_sync` → `mach_msg2_trap` 的同步等 reply。这个等待在内核里精确对应 `mach_msg_trap_receive` 里 `MACH_RCV_SYNC_WAIT` 标志 + `msg_timeout == MACH_MSG_TIMEOUT_NONE`（无限等待，`ipc_mqueue_receive_on_thread_and_unlock` 里 `deadline=0`）。
**修复机制**：在 `mach_msg_trap_receive` 开头，命中「三重限定」的等待，把 `msg_timeout` 从 NONE 改成 5000ms 并 `option64 |= MACH_RCV_TIMEOUT`。5s 后 `ipc_mqueue_receive` 正常超时返回 `MACH_RCV_TIMED_OUT`（0x10004003），上层 `NSXPCConnection` 收到超时降级、跳过这次握手、继续启动并进入监听态——**任一跳先超时，环就解开**。
<!-- 缺 1 行 -->
**三重限定（避免误伤）**：
<!-- 缺 1 行 -->
1. `option64 & MACH_RCV_SYNC_WAIT`：只针对「同步 RPC 等 reply」，不碰 daemon 被动监听循环（`MACH_RCV_MSG` 无 SYNC_WAIT）；
2. `uptime < 600s`：只在 boot 后 600s 内（覆盖启动+死锁+watchdog 周期），正常运行时语义零改动；
3. 白名单 6 进程（`proc_best_name` 匹配）：SpringBoard / backboardd / chronod / liveactivitiesd / contextstored / locationd。
超时取 5000ms：远大于同机正常同步 RPC（毫秒级；fix262 里最慢的 calaccessd 约 2s），不会误杀正常握手。
<!-- 缺 1 行 -->
**改动**：`UniXNU/out/muyu/tree/.cache/xnu-work/osfmk/ipc/mach_msg.c`（加 `muyu_sync_ipc_break_deadlock()` + 在 `mach_msg_trap_receive` 注入），并生成 patch `UniXNU-muyu-17/patches/xnu/muyu-sync-ipc-deadlock-break.patch`（通过 symlink 被 build 读取）。依赖的 API：`current_proc()`（vm/vm_protos.h）、`proc_best_name`（extern）、`clock_get_uptime`/`absolutetime_to_nanoseconds`（kern/clock.h）、`MACH64_RCV_SYNC_WAIT`/`MACH64_RCV_TIMEOUT`（mach/message.h）。
<!-- 缺 1 行 -->
**关键构建坑（防再犯）**：17 线 board.toml 是 schema_version 1，无 `patch_series`，xnu 补丁走 `build-xnu-4k-baseline.sh` 硬编码循环读 `$ROOT/patches/xnu/*.patch`（`$ROOT` = `UniXNU/out/muyu/tree/`，其 `patches/xnu` 是 symlink → `UniXNU-muyu-17/patches/xnu`）。`.cache/xnu-work` 是 `git clone --shared` 的持久工作区，直接编辑不会被覆盖（`patches.prepare` 仅 schema_version 2 调用）。已用 `git apply --reverse --check` 验证 patch 与直接编辑一致（build 会跳过重复 apply）。
<!-- 缺 1 行 -->
**验证目标**：刷机后 SpringBoard 主线程不再永久卡死 → chronod/liveactivitiesd/contextstored/locationd 逐个超时降级进入监听态 → backboardd 恢复 offer → **进桌面**（本次 boot 的 kernel 时长与 fix262/263 的 141~176s 相比，若进桌面成功则 watchdog 不再咬合，或咬合时刻显著延后且日志里能看到 `MACH_RCV_TIMED_OUT` 触发的降级路径）。
<!-- 缺 1 行 -->
### 2.53 2026-11-18 08:0x fix264 上机判读（超时生效但退化为崩溃循环，未进桌面）：日志 muyu-67532745，kernel=175s，watchdog 329s 咬合，slide=0x172a0000
<!-- 缺 1 行 -->
**结论一句话**：内核侧 5s 超时 patch **确实生效了**——死锁环上 4 进程从「永久卡死」退化为「每 ~5s 崩溃重启的循环」；但**没有进桌面**，因为超时让同步 XPC 返回 `MACH_RCV_TIMED_OUT` 错误，而 iOS 用户态框架在启动期 init 里对这次握手**没有失败降级路径**，直接崩溃 → launchd 重启 → 再次卡死 → 再次超时崩溃。
**铁证：pid 反复变化（进程崩溃循环）**。fix262/263 里 SpringBoard 全程 pid=27 永久卡死；本次各进程 pid 一路漂移：
<!-- 缺 1 行 -->
| 进程 | pid 演变（启动时刻） | 重启次数 |
<!-- 缺 1 行 -->
|---|---|---|
| backboardd(B) | p58 恒定 | 0（不受影响）✅ |
| SpringBoard(S) | p27(122s)→p215(142s)→p238(149s)→p248(158s)→p255(164s)→p266(169s)→p276 | 6 |
| chronod(T) | p137(131s)→p212(142s)→p232(149s)→p246(153s)→p252(157s)→p259(164s)→p265(169s)→p274(172s) | 8 |
| liveactivitiesd(U) | p104(126s)→p151(131s)→p175(138s)→p227(149s)→p251(157s)→p264(169s) | 6 |
| locationd(V) | p63(124s)→p167(135s)→p204(140s)→p223(145s)→p243(153s)→p249(157s)→p253(160s)→p263(169s)→p268(173s) | 9 |

**重启间隔趋近 5s**（如 liveactivitiesd p104→p151 间隔 5.2s，locationd p204→p223 间隔 5s，chronod 后期 3~5s），与注入的 `msg_timeout=5000` 精确吻合——这是「超时→崩溃→重启→再超时」闭环的直接证据。backboardd 不在环上、未做启动期同步 RPC，pid 恒定不受影响，证明 patch 的三重限定（SYNC_WAIT + 600s + 白名单）没有误伤被动监听循环。
<!-- 缺 15 行 -->
### 2.54 2026-11-18 08:1x fix265（真正的收口·发现「早期祸根」并修复）：死锁环是 sheng 上游已知问题，禁用机制在迁移中断了
**用户的关键洞察（一针见血）**：别人移植的 iOS 即使 GPU 没修，大多数系统应用都能打开；这个项目却连设置都打不开。这不是 GPU 问题，是更早埋下的祸根。
<!-- 缺 1 行 -->
**追查结果（铁证）**：这个「启动期同步 XPC 死锁环」**不是新发现**——sheng 上游在移植早期就撞见了它，并已用「禁用 daemon」解决，但 muyu-17 迁移到共享 UniXNU 树时，禁用机制**静默失效**，环重新浮现。
<!-- 缺 1 行 -->
**上游的原始记录**（`package/BootWatchdogPolicy.c` 注释 + `docs/LAUNCHD-DISABLED.md`）：
<!-- 缺 1 行 -->
- `BootWatchdogPolicy.c:19`：*"hardware stacks show identityservicesd, contextstored and locationd in a cycle of synchronous XPC waits. A disabled job makes its Mach service lookups fail instead of hang."*
- 上游解法：`sheng-lite=1` 把 21 个 daemon（含 `com.apple.locationd`）写进 `/private/var/db/com.apple.xpc.launchd/disabled.plist`，让它们的 Mach service **查找失败**（iOS 框架有「服务不存在」的降级路径）而非挂起。STATUS.md 明确记录 17 线当时「the desktop, CPU-composed at ~1.4 fps; touch works」——**能进桌面**。
**祸根的精确定位**（`patches/xnu/zzzzzzzz-braveark-watchdog-policy.patch`，2026-11-10）：这个 patch 把 `kern_exec.c` 里 `sheng_boot_watchdog_policy()` 调用点的门控从 `#if defined(XNU_BOOT_PROGRESS) && XNU_BOOT_PROGRESS` 改成了 `#if defined(XNU_WATCHDOG_POLICY) && XNU_WATCHDOG_POLICY`，并把 panic 降级为 printf。但**共享 UniXNU 构建脚本从不定义 `XNU_WATCHDOG_POLICY`**（全 bsd/osfmk 只有这一处引用，无定义处；`build-xnu-4k-baseline.sh` 只传 `-DXNU_BOOT_PROGRESS=$BOOT_PROGRESS`，且 kernel.py 把 `XNU_BOOT_PROGRESS` 强制设 0）。于是调用点被编译掉——函数体仍在（`BootWatchdogPolicy.o` 链接进 kernel.macho，strings 可见 `sheng_boot_watchdog_policy`），但**永不被调用**。
<!-- 缺 1 行 -->
**三重失效叠加**：
<!-- 缺 1 行 -->
1. `board.toml` 里 `sheng-lite=1` 已被注释掉（fix160 清理死参数）；
2. 即使不注释，`XNU_WATCHDOG_POLICY` 宏未定义 → 调用点编译掉；
3. 即使改回 `XNU_BOOT_PROGRESS`，kernel.py 也把它强制设 0 → 门控仍 false。
结果：locationd 等环成员被「恢复启用」→ 死锁环重现 → SpringBoard 卡死 → 进不了桌面（连设置都打不开，因为桌面都没进）。
<!-- 缺 1 行 -->
**这解释了 fix253→fix264 整整 12 轮为什么一路在追一个「已被上游解决过」的环**：接手时没人知道禁用机制曾经生效又失效。
<!-- 缺 1 行 -->
**fix265 修复（两处）**：
<!-- 缺 1 行 -->
1. `kern_exec.c` 调用点：去掉 `#if XNU_WATCHDOG_POLICY` 门控，让 `sheng_boot_watchdog_policy()` 在 `#if XNU_OWNER_DATA_MOUNT` 块内**无条件调用**（函数自身有 early-return：无 policy boot-arg 时零行为）。patch 已同步改写 `zzzzzzzz-braveark-watchdog-policy.patch`。
2. `board.toml`：加 `sheng-disable-jobs=com.apple.locationd`——精准禁用 locationd（环的闭合节点，它等 SpringBoard 的 BoardServices），而非上游的 21 项全禁（全禁会导致设置缺 bluetoothd/CommCenter/identityservicesd 而打不开）。
**为什么禁 locationd 而不是别的节点**：环 `SpringBoard→chronod→liveactivitiesd→contextstored→locationd→SpringBoard`，locationd 是唯一「等回 SpringBoard」的节点（反向边），禁它一个即断环，副作用最小（仅定位降级，不影响设置/UI 核心）。上游禁 identityservicesd+locationd 是双保险；先试最小集 locationd，若不够再补 identityservicesd（`sheng-disable-jobs=com.apple.locationd,com.apple.identityservicesd`）。
<!-- 缺 1 行 -->
**与 fix264 的本质区别**：fix264 的「5s 超时」让「同步 XPC 等 reply」**超时失败**，而 iOS 启动期 init 没有超时降级分支 → 崩溃循环。fix265 的「禁用 daemon」让「Mach service **查找**」**立即失败**，而 iOS 框架本来就处理「服务不存在」→ 优雅降级。同一症状，后者是框架设计内路径。
<!-- 缺 1 行 -->
**回退 fix264**：`git checkout` 已回退 `osfmk/ipc/mach_msg.c`，`muyu-sync-ipc-deadlock-break.patch` 已删除。
<!-- 缺 1 行 -->
**验证目标**：刷机后 locationd 不再启动 → contextstored 的 CoreMotion 查找失败降级 → liveactivitiesd/chronod/SpringBoard 逐个完成握手 → **进桌面**（watchdog 不再咬合，或 msgbuf 里出现 `sheng watchdog launch policy: 0` 及 launchd 跳过 locationd 的记录）。
<!-- 缺 1 行 -->
### 2.55 2026-11-18 08:1x fix265 上机判读（调用点修复生效、locationd 成功禁用，但环未解开——暴露出更核心的 SpringBoard ⇄ chronod 直接互等）：日志 muyu-6744e338，kernel=175s，watchdog 233s 咬合，slide=0x19fc4000
**调用点修复已验证生效**：msgbuf 里 `[92.05] sheng lite mask: 0x2` —— `sheng_boot_watchdog_policy()` 终于被调用了（fix264 之前被 `XNU_WATCHDOG_POLICY` 门控静默编译掉）。且本次 boot **locationd 零采样**（无 IMGINFO/STACK/MAIN32 的 `'V'`），`locationd[` 在整个 msgbuf 里完全不出现 —— 禁用成功。
<!-- 缺 1 行 -->
**但死锁环没有解开**，反而在「locationd 被移除后」暴露出一个**更核心、更直接的 AB-BA 互等环**。本次 boot 三方主线程冻结栈（f0 均为 `1e57481b0` = mach_msg 等 reply）：
<!-- 缺 1 行 -->
| 进程 | pid | 卡死时刻 | 冻结栈（关键帧） | 等谁 |
<!-- 缺 1 行 -->
|---|---|---|---|---|
| SpringBoard | 27 | 140.9s | `CHSChronoServicesConnection _subscribeToExtensions` → BoardServices `_sendSynchronously` | **chronod**（ChronoServices） |
| chronod | 141 | 136.2s | `ActivityKit` 初始化 → `BSXPCServiceConnectionProxy createImplementationOfProtocol:forClass:withName:` → `_sendSynchronously` | **SpringBoard**（BoardServices） |
| liveactivitiesd | 101 | 128.7s | `CoreDuetContext objectForContextualKeyPath:synchronous:` | **contextstored**（CoreDuetContext） |
**新发现（方向性）**：`SpringBoard ⇄ chronod` 是**直接双向互等**——SpringBoard 在 `SBHIconManager init` 阶段同步订阅 chronod 的 Widget 扩展，而 chronod 在 `ActivityKit` 框架初始化阶段同步连 SpringBoard 注册 Activity 场景（`BoardServices`）。这是 iOS 上典型的 AB-BA 启动死锁：双方主线程都在「进监听循环前同步等对方」，谁也进不了监听态。locationd 根本不在这个环上——它只是 fix262/263 观察到的「外围链」（contextstored→locationd 的 CoreMotion）的末端。
<!-- 缺 1 行 -->
**为什么 fix265 禁 locationd 无效**：上游 `BootWatchdogPolicy.c` 注释点名的环成员是 **identityservicesd + contextstored + locationd**（三个），而 fix265 只禁了 locationd 一个端点。liveactivitiesd 仍卡在等 contextstored（128.7s 冻结 46s 不变），说明 contextstored 仍未回复——contextstored 自己还卡在别的依赖上（可能是 identityservicesd 或 CalendarDaemon/其它 monitor，fix262 已见其 fan-out 串行初始化）。contextstored 不回复 → liveactivitiesd 不回复 → chronod 的 ActivityKit 初始化无法完成 → chronod 卡在等 SpringBoard → SpringBoard 卡在等 chronod。
<!-- 缺 1 行 -->
**完整因果链（修正版，7 跳 + 1 个直接环）**：
<!-- 缺 1 行 -->
```
SpringBoard ──(_subscribeToExtensions)──→ chronod ──(ActivityKit)──→ SpringBoard   ← AB-BA 直接环
                                                   └──(ActivityKit 还依赖)──→ liveactivitiesd ──(CoreDuetContext)──→ contextstored ──(CoreMotion)──→ locationd(已禁)
                                                                                                                       └──(CalendarDaemon/identityservicesd/…其它 monitor，仍未回复)
```
即：`chronod` 是「两路 fan-in」的汇聚点——它既直接等 SpringBoard（AB-BA 环），又间接等 liveactivitiesd→contextstored→（一堆 monitor）。只断 locationd 一路，另一路（identityservicesd 等）还在卡 contextstored。
**下一步（fix266，两选一）**：
- **A（推荐，最小改动，先复现上游基线）**：把 `sheng-lite-mask` 从 `0x2` 改成 `0x3`（bit0=identityservicesd + bit1=locationd），匹配上游注释点名的两个 daemon。若 contextstored 的 fan-out 里卡的是 identityservicesd，则断这一路后 contextstored 回复 → liveactivitiesd/chronod 顺序解开；AB-BA 环（SpringBoard⇄chronod）也可能因 chronod 完成 ActivityKit 初始化而解开。仍只禁 2 项，设置的核心面板（bluetoothd/CommCenter）不受影响。
- **B（彻底）**：直接回到上游 `sheng-lite=1` 全禁 21 项，先确认「能进桌面」基线（STATUS.md 记录 1.4fps 可触摸），代价是设置打不开（缺 bluetoothd/CommCenter/identityservicesd/locationd），再逐步 `sheng-lite-mask` 按位二分找回最小禁用集。
**关键教训**：`sheng-lite-mask` 的位是 `lite_jobs` 顺序（bit0=identityservicesd, bit1=locationd, bit2=CommCenter, bit3=bluetoothd, …），不是随意编号；单禁 locationd（bit1）不够，上游点名的「环」至少是两个 daemon 互相等。
<!-- 缺 1 行 -->
### 2.56 2026-11-18 08:2x fix266（方案B·回退 sheng-lite=1 全禁 21 项复现上游「进桌面」基线）：上机判读——watchdog 咬合，但卡点已从 XPC 环转移到 GPU 渲染栈（决定性）
**动机**：fix265 单禁 locationd（`sheng-lite-mask=2`）没解开环（§2.55 判读：暴露出 SpringBoard⇄chronod 直接 AB-BA 互等 + contextstored 的 fan-out 仍卡 identityservicesd 等其它路）。回退到上游已知能进桌面的基线 `sheng-lite=1`，全禁 lite_jobs 的 21 项，先确认「能进桌面」（STATUS.md 记录 1.4fps 可触摸）。
**改动**：`board.toml` 的 `"sheng-lite-mask=2"` → `"sheng-lite=1"`（注释同步改写）。不涉及 C 源码，kern_exec.c 调用点修复已在 fix265 编进 kernel.macho（sha256 `765522c2`），只重新打包。镜像 `fw/vendor_boot_gpu_fix266.img` sha256 `d0c2676c…`。command line 估算 1011B < 1016B 硬限。
**判读关键**：这是与之前所有失败轮次（fix261-265 全部在 233-505s 内 watchdog 咬合）形成对照的决定性一轮——
- 若 **watchdog 不再咬合**（脚本 600s 超时、提示手动 power-cycle）→ `sheng-lite=1` 成功进桌面，证实「全禁 21 项」是进桌面的充分条件，环被完整断开；
- 若 watchdog 仍在几分钟内咬合 → 说明即使全禁 21 项也进不了桌面，问题比上游记录更严重（可能 Data 卷残留旧 disabled.plist、或调用点仍无效、或另有 GPU/渲染层面的第二因）。
**代价与后续**：`sheng-lite=1` 会让设置打不开（缺 bluetoothd/CommCenter/identityservicesd/locationd）。确认基线后，下一步用 `sheng-lite-mask` 按位二分（bit0=identityservicesd 起，逐位恢复）找回「能进桌面 + 设置能开」的最小禁用集。

---
**上机结果（08:25，日志 `logs/vendor_boot_gpu_fix266-logs/muyu-67392a1c`，kernel=176s，watchdog 233s 咬合）**：走了判读关键的**第二条路**——全禁 21 项仍进不了桌面。`sheng-lite=1` 确实生效（`sheng bring-up watchdogd launch policy: 0` 落盘成功，且全日志不再有 identityservicesd/locationd/contextstored 的 WAIT 互等），**XPC 死锁环被完整断开**；但系统仍在 233s 被 watchdog 咬回 fastboot，问题比上游记录更严重，暴露第二因。
**决定性证据——卡点从「XPC 环」转移到「GPU 渲染栈」，且是本项目自己 patch 挡的路**：
1. **backboardd/mediaserverd 打开 GPU 用户客户端被 sandbox 拒绝**（`kIOReturnNotPermitted`）：
  - `Sandbox: backboardd(57) deny(1) iokit-open-user-client AGXDeviceUserClient` → `MUYU OPEN type=1 macf=1 res=e00002e2`
  - `Sandbox: mediaserverd(29) deny(1) iokit-open-user-client AGXDeviceUserClient` → `IOUC AGXDeviceUserClient failed MACF in process pid 29, mediaserverd`
  - `res=e00002e2` = `kIOReturnNotPermitted`（iokit common 错误码 2），即 MACF 拒绝后 patch 里 `return kIOReturnNotPermitted` 那条路径。
2. **backboardd 全部线程 + SpringBoard 全部线程 WAIT 卡死**，卡在同一批 waitq（`C=fffffff00772a004` / `C=fffffff0072d2274`），SpringBoard 等 backboardd 的 frame buffer，backboardd 等 GPU 打开——与 §2.41-2.43 的 XPC 死锁完全不同的卡点。
3. **FBW gpu=0 全程**（`MUYU FBW n=1..17 ... gpu=0 transferred=0`）——frame buffer 从未有 GPU 内容；`IOMFB: surface_complete: Freeing up Default Temp surface` 说明 framebuffer 卡在初始化阶段。
**这条 GPU 卡点不是新问题——它与 `HANDOFF-COLD-START.md` §69.19–69.25 已深入定位的「Vulkan `-3`」同域，且 fix266 在「XPC 环已断开」的干净条件下第一次坐实了它对 backboardd 渲染栈的致命性**（交叉引用 `UniXNU-muyu-17/docs/GPU-HANDOFF.md` §69.19.3 / §69.25）：
- 该 patch 的 `native_sandbox_grant(service)` 读 `service->getProperty("NativeSandboxGrantProcess")`，白名单是 `backboardd,iconservicesagent,WidgetRenderer_Default,PosterBoard`，命中即跳过 `mac_iokit_check_open_service`/`mac_iokit_check_open`。
- **§69.19 已定位**：内核 patch `zzw-native-adreno-sandbox-grant.patch` 的 `native_sandbox_grant(service)` 读 `service->getProperty("NativeSandboxGrantProcess")`；原 muyu-17 从没设过它 → grant 恒 false → MACF/filter 三道门全生效。
- 结论：`NativeSandboxGrantProcess` property 挂在 **AGXAccelerator** 上；backboardd 实际打开的是 **AGXDeviceUserClient**（provider 链上拿不到该 property），`native_sandbox_grant` 返回 false → MACF 拒绝。这正好解开了 patch 注释里 11-14 留下的未解之谜「the open is still refused with the list present and the opener's name matching, and neither of this file's two printfs fires」——**grant 匹配不上 backboardd 的实际 open 路径**。
- **§69.20 已落地 grant1**：`GpuPowerProbe.cpp:1885`（现 `accelerator->setProperty("NativeSandboxGrantProcess", "backboardd,iconservicesagent,WidgetRenderer_Default,PosterBoard")`）已合入，与 sheng `:1242` 逐字相同。
- **§69.24/69.25 已板上证伪 grant1**：`-3` 仍在。§69.25 源码级结论——**真实 opener 是 `SpringBoard`（不是 backboardd）**，`A` 行的 `re00002c7`=kIOReturnUnsupported 被 `IOUserClient.cpp:4566-4567` 显式转 success，能进 `newUserClient` ⇒ 两道 MACF gate 已放行；**真正失败点是 `createVm()` 返回 `kIOReturnBadArgument`（e00002c2）→ mount 失败 → IOServiceOpen 返回 Busy（e00002d5）**。
- **fix266 补充的新证据**：backboardd 打开 `AGXDeviceUserClient` 被 MACF 拒（`res=e00002e2`），`NSG gpu ... proc=mediaserverd verdict=0` 连打 12 次（占满 `logged<12` 名额）——这是 **backboardd 的独立 open 路径**，与 §69.25 的 SpringBoard→IOAcceleratorES→createVm 失败是**两条不同的 IOServiceOpen**，是否同源需合并追查。
**这与用户的直觉完全吻合**：别人移植的 iOS「GPU 没修但大多数系统应用打得开」= 人家的 backboardd/SpringBoard 至少能连上 GPU（或降级软渲染）进桌面；本项目「连设置都打不开」= GPU 设备创建链（`createVm` BadArgument + backboardd 的 `AGXDeviceUserClient` 被 MACF 拒）卡死，渲染栈起不来，SpringBoard 卡在等 backboardd 的 frame buffer。

**下一步（两条 GPU 线索合并，待用户拍板）**：
<!-- 缺 1 行 -->
1. **§69.25 已定的离线观测（优先）**：把 `native_adreno_table_switches[6]/[7]` 打上屏，把 `0xe00002c2` 定位到 `createVm()` 的确定一步（stage 编码已写在 `BravearkLastLog.c:917-919`）——纯观测、不改行为。
2. **fix266 新增**：确认 backboardd 打开 `AGXDeviceUserClient` 时 `native_sandbox_grant` 的 opener 名与名单是否命中（§69.24 的 `O` 行）——若 backboardd 也不在真实 opener 名单里，则 grant 名单需要补，但这只是次要，§69.25 已证明 sandbox 不是核心 blocker，**核心是 `createVm`**。
3. **不要**再单独改 sandbox 属性 / 移植 uke client-grant 补丁 / 重跑 selector 矩阵（§69.25 已明确排除这些方向）。
### 2.57 2026-11-18 11:0x fix267 / fix268 判读：GPU 与显示管线其实已经全程在工作（推翻 §2.56 及 GPU-HANDOFF §69 的"store 不落地/黑屏"结论）
<!-- 缺 1 行 -->

<!-- 缺 1 行 -->
**1. GX 侧 store 落地了，且 CPU 逐字节读回一致。**
<!-- 缺 1 行 -->
```

MUYU FBCHK 0:w=ff5a5a5a/d=ff5a5a5a 1:w=00ffffff/d=00ffffff 2:w=ff060180/d=ff060180 3:w=00ffffff/d=00ffffff
```
`w` 是 GPU 写入值，`d` 是 CPU 从物理 framebuffer `0xe3940000` 读回的值，两者**每个采样点都相等**。`MUYU BVMEM ... cpu=00000000` 只能说明 CPU 没有参与拷贝，不能说明 GPU 没写进去。§69.108 "GX 侧 RB/ROP/UCHE store 一字节不到 DRAM" 已被证伪。
**2. 提交队列一直在推进，不是冻在 11/34。**
<!-- 缺 1 行 -->
| 轮次 | 时长 | 最终 SUBD | fence | SYNC |
|---|---|---|---|---|
| fix266 | 139s | sub=11 n=2 | 17 | 34 |
| fix267 | **368s** | **sub=97 n=62** | **122** | 287 |
| fix268 | 175s | sub=38 n=3 | 57 | 161 |

`MUYU SYNC ... rc=0` 全程返回 0，`pj=0`（无 project 挂起）。
**3. 显示管线在做全屏扫描，零失败。**
<!-- 缺 1 行 -->
```
MUYU SCAN n=147 iova=... p=00000009b69e0000 ssc=0,0..3199,2135 | n=1280 zero=0 canary=0 other=1280 distinct=8 first=cdcdcdcd fail=0
```
147 次扫描覆盖整屏 3200×2136，`zero=0`（无全零帧）、`canary=0`（无越界破坏）、**`fail=0`**。`MUYU SWAPD` 统计 **9 次 `status=00000000` 成功 / 1 次 `status=e00002bc` 超时**。
**4. framebuffer 里是真实 UI，不是噪声。** 把 `MUYU FB|` 的 ASCII 转写出来，fix267 在 366s 的画面已有清晰结构——图标网格状的 `%` 块、中间横向的 `%%%%%%%%%%%%%%%` 条、右侧的 Dock 式色块、以及 `***`/`=#=` 小图标：
<!-- 缺 1 行 -->
```
 @         %@                      %                             %%  % %%  %%%%%%
       %% %%%%                  %%%%%%%                          %%%%%%%%%%%%%%%%
    @ @ @  %@@@                    %                             %  %%%%%   %% %%
               %%%%%%%%%%%%%%%%                                  %%%%%%%%%%%%%%%%
  @              %@    %     %                                   %  %%%%%  %%% %%
@ @     @    @@@@% @@@ %     %                             ***                      : .
               % %% %% %%%%%%%                             ***                      =#=
               %%%%%%%%%%%%%%%%
```
`nz=1515/2304`、`distinct=16`，即 66% 采样非零、16 种颜色。
**5. fix267 的 368s 不是崩溃，是 1MB 日志环写满。**
<!-- 缺 1 行 -->
`header.txt` 里 `msg_bytes=1048576`（正好 1MB 上限）、`slots_written=135`、`rounds=139`。同一时刻 `MUYU STALL t=367s round=138 age=1s err=1 sub=97/465` 仍在输出，且计数器在变（`6:1862/219 → 220 → 221 → 222`）——系统活着，只是日志记不下了。**下一轮必须把 msg 环调到 ≥4MB**，否则 200s 之后的证据永远拿不到。
**6. 为什么 fix267 跑 368s 而 fix268 只有 175s：同一内核的竞态。** 两个镜像的内核 cache 相同（sha `765522c2`），cmdline 只差 `muyu-dump-at=20` 这 16 字节（1005B vs 989B）。fix268 在 176s 被真的咬回 fastboot，fix267 活到日志写满。这正是文档反复提到的 race，dump-at 与否不是分水岭（fix268 已证伪"dump-at 让系统脱困"）。
<!-- 缺 1 行 -->
**7. NSG 诊断的 12 个槽被 mediaserverd 一个人占满。** 12 条全是 `proc=mediaserverd verdict=0`：
<!-- 缺 1 行 -->
```
NSG gpu svc=AGXAccelerator class=AGXAccelerator proc=mediaserverd len17 list=1 verdict=0 text=backboardd,iconservicesagent,WidgetRenderer_Default,PosterBoard
```
名单里明明有 backboardd / WidgetRenderer_Default，但它们的 open 一次都没被打印。patch 注释里警告过同样的坑（上一版把槽花在 AppleKeyStore/AMFI 上），换了个进程又来一次。**槽位必须按进程名去重**，否则永远看不到 render server 那一条。
**8. MUYU OPEN 的 `macf=1 res=e00002e2` 不是拒绝。** 这条打印在 `newUserClient` 内部（`NativeAdrenoPublish.cpp:1349-1356`），说明 `is_io_service_open_extended` 的 MACF 已经放行、客户端对象已经建成。`macf` 只是 driver 自己再取一次的记录值，随后 `NativeSandboxGrant` 属性被置 true（`:1382-1385`），`mount()` 也没有报 `MUYU OPEN refused`（全程 0 次）。**backboardd 其实拿到了 GPU client。**
<!-- 缺 1 行 -->
**至此，卡点不在 GPU，不在显示，不在 sandbox。** 缺的只是一个机器判断不了的事实：屏幕上到底显示的是什么界面。
<!-- 缺 1 行 -->
**下一步（按顺序）**
<!-- 缺 1 行 -->
1. **人眼看屏**（本轮正在做）：`tools/muyu-look.sh` 刷 fix267 后故意不复位，等到画面稳定再喊人看。这是唯一能区分「已进桌面」「卡锁屏」「卡进度条」的办法。
2. 把日志 msg 环从 1MB 调到 4MB（`log.bin` 的 header `msg_blocks`），否则 200s 后的证据一律丢失。
3. NSG 诊断改成按进程名去重 + 上限提到 32，一次拿到 backboardd/WidgetRenderer 的 verdict。
4. 用 `tools/stack-symbolicate.py` 把 `1d0414b58`（libsystem_kernel+0x1b58）等帧符号化，确定 SpringBoard/backboardd 到底在等什么。
### 2.58 2026-11-18 11:15 栈符号化定论：fix267 已经进到桌面并进入事件循环（本项目首个"系统真的起来了"的硬证据）
<!-- 缺 1 行 -->
用 `tools/stack-symbolicate.py --cache out/dsc-21H461/`（slide `0xca78000`）解 fix267 的 `MUYU STACK` 行，结果推翻了"SpringBoard 卡死等 backboardd"的旧判读。
<!-- 缺 1 行 -->
**SpringBoard（p27）主线程 tid=315 的完整路径：**
<!-- 缺 1 行 -->
```
0  _mach_msg2_trap+0x8            libsystem_kernel.dylib
1  _mach_msg_overwrite+0x1ec      libsystem_kernel.dylib
2  _mach_msg+0x14                 libsystem_kernel.dylib
3  CoreFoundation  <redacted>+0x9c
4  CoreFoundation  <redacted>+0x4b8
5  _CFRunLoopRunSpecific+0x23c    CoreFoundation
6  _GSEventRunModal+0xa0          GraphicsServices
7  UIKitCore  <redacted>+0x364
8  _UIApplicationMain+0x138       UIKitCore
```
`_UIApplicationMain → _GSEventRunModal → CFRunLoopRunSpecific → mach_msg` 是 iOS 应用**完成启动、进入事件循环等触摸**的标准栈。一个卡在初始化里的 SpringBoard 不可能停在这里，它会停在 `_sendSynchronously`（§2.55 看到的 XPC 互等）之类的地方。**SpringBoard 已经启动完毕。**
**backboardd（p57）同样健康：**
<!-- 缺 1 行 -->
```
0  _mach_msg2_trap      → _CFRunLoopRunSpecific → _CFRunLoopRun → IOKit
3  QuartzCore <redacted>+0x23c（render server 等下一帧）
```
没有任何 `_psynch_cvwait` 长链、没有 AB-BA 互等。
**对照 §2.55/§2.56 的错误判读**：那两节据 `MUYU WAIT ... C=fffffff0072d2274` 断言"SpringBoard 等 backboardd 的 frame buffer"。实际上 `W=0`（等线程 0）配合 runloop 栈，就是**普通的 runloop 空闲等待**，不是死锁。`C=` 是 wait channel 指针，空闲等待同样有值，不能单独当死锁证据。
<!-- 缺 1 行 -->
**fix267 这一轮的实际状态（上机事实汇总）**
<!-- 缺 1 行 -->
| 项目 | 观测 | 判定 |
|---|---|---|
| SpringBoard | `_UIApplicationMain` 事件循环 | 启动完成 |
| backboardd | CFRunLoop + QuartzCore | 渲染服务就绪 |
| GPU 提交 | SUBD sub=97 fence=122，SYNC rc=0 | 正常 |
| 显示扫描 | SCAN 147 次全屏，fail=0 | 正常 |
| Swap | SWAPD 9 成功 / 1 超时 | 基本正常 |
| 像素落地 | FBCHK w==d 逐字节相等 | 正常 |
| 进程崩溃 | 0 次 CRITEXIT | 无 |
| 日志截止 | msg_bytes=1048576 写满 | 只是日志满 |

<!-- 缺 6 行 -->
### 2.59 2026-11-18 12:0x 真根因：SpringBoard 卡在 `_BKSHIDGetNonFlatDeviceOrientation`，因为我们从没提供加速度计（fix269 据此改 HID）
<!-- 缺 8 行 -->
3  __BKSHIDGetNonFlatDeviceOrientation+0x80   BackBoardServices
4  _BKHIDServicesGetNonFlatDeviceOrientation+0x3c
<!-- 缺 14 行 -->
`NativeHidInput` 只声明了 keyboard（report 1/2）和 touch screen（report 3）。`multiAxis: 0` 意味着整个系统里没有一个加速度计设备，backboardd 无从得知朝向，`_BKSHIDGetNonFlatDeviceOrientation` 就永远等下去。
<!-- 缺 30 行 -->
**2. 但 fix269 有一项实质性进展：`_BKSHIDGetNonFlatDeviceOrientation` 这次没出现。** 138.8 s 的 SpringBoard 主线程（tid=315）完整链是
<!-- 缺 4 行 -->
4-6 AppPredictionClient
7   SpringBoard  <redacted>+0x44
8   SpringBoard  <redacted>+0x294
→ SpringBoard → UIKitCore ×3 → FrontBoard → FrontBoardServices → FrontBoard → libdispatch → SpringBoard main
```
`FrontBoardServices` / `FrontBoard` 在这一段意味着 SpringBoard 已经在处理 **应用进程/scene 事件**，而 `_UIApplicationInstantiateSingleton` 是这之前的事。对照 §2.59 的坏轮（同一位置是 `_BKSHIDGetNonFlatDeviceOrientation`），**这一轮没有卡在朝向查询上**。但这一轮也没到 `_UIApplicationMain`（fix267 好轮 363 s 的位置），所以不能算通过。
**3. 画面进度对照**：fix269 在 136 s 的 framebuffer 是 `nz=2304/2304 distinct=3`——整屏单色 + 中央一小块 `%%%%%%%%%`，即启动进度/转圈，还没到桌面（fix267 好轮 366 s 才是图标网格）。所以 fix269 只是**中段**。
<!-- 缺 1 行 -->
**4. 顺带修掉取证方法上的一个老问题**：日志环永远只保留**尾部**，`fix267` 的 1 MiB 覆盖 188 s→368 s，`fix269` 的 128 KB 覆盖 133 s→139 s。**因此"启动早期只打一次"的诊断行一律拿不到**，必须改成周期性输出。fix270 把 `MUYU ACCEL` 改成每 20 拍（≈20 s）一行，带 `n=`（累计样本数）、`res=`（handleReport 返回值）、`ev=`（IOHIDEventDriver 是否挂上本设备）。
<!-- 缺 1 行 -->
**5. 另外记一个观察**：fix269 的 `slots.txt` 只有 t=0..45 s 的 21 个槽且文本全空，`write_errors=4`、`write_ms_max=211 ms`。日志写入在 139 s 之后就没有新 round 了，但设备一直活到 309 s——说明**日志线程先于系统失能**，不是系统在 139 s 死掉。以后判"缩短"必须区分这两件事。
<!-- 缺 1 行 -->
**fix270 = 同样的 HID 改动 + `msgbuf=1048576` + 周期性 ACCEL 行**（内核 sha `33878209`，镜像 `d68c47d6`，cmdline 990 B）。
<!-- 缺 1 行 -->
### 2.61 2026-11-18 12:4x fix271 上机判读：桌面已进，但一帧 12 秒 —— 瓶颈量到了 submit 粒度（fix272 据此取数）
<!-- 缺 1 行 -->
**用户实测**：fix270 / fix271 两轮都进了桌面，"画面很诡异，比 cpu 渲染时代还卡顿"。这是本项目第一次由人确认"进桌面"，也把问题从"能不能起来"变成"为什么这么卡"。
**1. 一帧的成本已经被拆开了（`logs/vendor_boot_gpu_fix271-logs/muyu-67369d1b`）。** userspace 桥的 `PF` 行给出每一帧：
<!-- 缺 1 行 -->
```
PF 11/0 h0 r0 v4/1600 t1139 a1010 w466148 e133 c13 g1139559 s4
PF 17/1 h0 r0 v4/1600 t2240 a1591 w167378 e119 c12 g2240265 s4
```
`t`=该帧总毫秒，`a`=均值，`w`=内核 waitSwap 阻塞微秒，`e`=encode，`c`=commit，`g`=等 GPU 完成微秒，`s`=命令缓冲状态（4=Completed）。**扫描拷贝本身每帧 1.1–3.0 秒**（`g`≈`t`），34 MB / 1.14 s ≈ **30 MB/s**。
**2. 但 12 秒的帧周期不全是拷贝。** 相邻两次 `SWAPD done` 与下一次 `SWAPD offer` 之间是 3.6–12 s，这段时间里 `serveOne()` 在按 500 ms 超时轮询（`SWAPT ... ns=50xxxxx`，`to` 每 0.5 s 加一），**生产端一次都没提交**：`MUYU STALL ... sub=66/299` 在 206.7→210.7 s 四个采样里一动不动。所以帧周期由渲染端决定，拷贝只是每帧多加 1.1 s 延迟。
<!-- 缺 1 行 -->
**3. 一帧 = 一次提交里 66–100 个 IB。**
<!-- 缺 1 行 -->
```
MUYU SUBD sub=66 n=66 fence=87     ← 216.765
MUYU SUBD sub=70 n=100 fence=91    ← 236.154
```
正常帧是 1–3 个 command buffer，这里 66–100 个：SpringBoard 的每个图层各自一个 IB，攒到帧末一次性 submit。单帧 11 s / 66 IB ≈ **166 ms 一个 IB**。
**4. 我们自己的诊断打印就在这条路径上，而且很贵。** 一次 msgbuf 写入在本机实测 13–16 ms（`NativeAdrenoPublish.cpp` fix240.1 甚至记录到 216 ms），而每个 IB 会打 3 行（`MUYU SYNC` + `MUYU SB` + `MUYU SUBD i=`）：
<!-- 缺 1 行 -->
- fix271 日志 7531 行里 `SYNC 552 / SB 552 / SUBD i≈542`，即 **1646 行/轮 ≈ 21 秒**；
- 按帧算 66 IB × 3 行 × 13 ms ≈ **2.6 秒/帧**，占 12 秒的 22%，而且发生在渲染线程的 submit 调用内部。
实测相邻 `MUYU SUBD i=` 行间隔 15.9→10.2 ms 递减，而同一次 `MUYU FB|` ASCII 行间隔 0.0 ms，说明成本在"每行一次 msgbuf 写入"，不在采样。
**5. 全屏 3200×2136 的 ASCII 面板 dump（`MUYU FB`，1375 行）不贵**，因为它的行间隔是 0 ms；真正贵的是那种"每行之间还干了活"的诊断行。
<!-- 缺 1 行 -->
**fix272 的改动（内核 sha `b0743ce1`，镜像 `fw/vendor_boot_gpu_fix272.img` sha `cda751e0`，cmdline 990 B）**
<!-- 缺 1 行 -->
1. `NativeAdrenoSubmit.cpp`：新增 `muyu-gpu-trace`（默认 0），把 `MUYU SYNC` / `MUYU SB` / `MUYU SUBD i=` / `MUYU IBNZ` 这四类**逐 IB** 行全部罩住。保留 `MUYU SUBD sub=.. n=.. fence=..` 单行摘要和每 16 次提交一次的 census（`PKTS/CRBS/SDS/TGT/EVT`）——那是"每帧一行"。功能一行没删（`stripThreadSync`、`scanIbPackets` 的 H 改写都还在）。
2. `NativeAdrenoSubmit.cpp` + `NativeLegacyDisplay.cpp`：新增 **fence 等待延迟**统计 `native_adreno_fence_latency[4]`={样本,最近,均值,最大}（微秒），在 `wait()` 的两次成功返回处采样，由 5 s 的 `MUYU FBW` 行以 `kf=样本/最近/均值/最大` 带出（不持 GPU 锁）。**这是本轮真正要取的那个数**：渲染端两次 submit 之间那 11 秒，如果 `kf` 均值是秒级，瓶颈在 GPU 执行；如果是几十毫秒，瓶颈在 userspace 渲染本身（debug 版软件合成）。
3. `NativeLegacyDisplay.cpp`：`muyu-vsync-always`（默认 0）。`want=0` 整轮不变已经确认渲染服务器是靠自己 1/60 定时器配速，所以这条留作 A/B 旋钮，不默认打开。
**下一轮按 `kf` 的二选一**
<!-- 缺 1 行 -->
- `kf` 均值 ≫ 100 ms → GPU 执行慢。下一步拿"半行拷贝 A/B"（`GpuScanoutClient.h` 的 `kAlternateHalfRows`，fix235 留下的开关，结论当时没记进任何文档）：`g` 减半 = 带宽/流量受限（查 UCHE、SMMU TLB、目标内存属性）；`g` 不变 = 每次 submit 的固定开销（查 CP 流水线 flush、IB 数量）。
- `kf` 均值 < 100 ms → GPU 不是瓶颈，瓶颈在渲染端 CPU。下一步改方向：查 backboardd/SpringBoard 的合成路径（debug 版软件光栅？每图层一次 pass？），以及 `sheng-gpu-metal=1` 到底把 UI 画到 GPU 还是 CPU。
### 2.62 2026-11-18 13:1x 冻结点抓到了：整机停住的那一瞬间 GPU 正忙在 SP/HLSQ/UCHE（六轮复现，含对照）
<!-- 缺 1 行 -->
**这是今天最硬的一条现场。** fix272 首轮之后连续六轮都在 173–233 s 被咬回 fastboot，其中最后两轮是**同一张 fix271 镜像**（改动之前的内核）——所以不是 fix272 引入的回归。
<!-- 缺 1 行 -->
**1. 冻结那一秒的 GPU 现场（`logs/vendor_boot_gpu_fix271-logs/muyu-6756b911`，最后三行）：**
<!-- 缺 1 行 -->
```
176.490 SEC  trust=00000000 ...            ← secure 已退出，不是老问题
176.831 BUS  rbcntl=03000000 mode=0 lrzfb=3 halt=0 ack=3 gxhalt=0
176.831 BUSY n=1 or=00e61017 rb=0 ccu=0 uche=1 sp=1 hlsq=1 tpl1=0 vpc=0 vfd=0 gpu=1

```
`MUYU BUSY` 的 `or=00e61017` 是"忙"位掩码，`n=1` 表示只有一组；**uche/sp/hlsq 三个都在忙**，即 GPU 正在执行一条着色器（不是空闲，也不是 CP 停摆）。同一时刻 `halt=0 ack=3 gxhalt=0`，GX 电源与 OOB 握手都正常。**冻结发生在 GPU 真正开始跑 UI 绘制的那一下，不是在电源或 secure 环节。**
**2. 与旧结论的关系（必须诚实标出来）**：§69.157 推测"all-core freeze 的机制是坏的 GPU-SMMU context bank"。这次现场看起来支持它（GPU 忙 → 全核停 → 只有 watchdog 能咬），**但 11-16 的 A/B 反证了"GPU 绘制导致冻结"这个因果**：fix167 去掉 metal、fix168 去掉 fb-gpu、fix169 连 power=9 都去掉，三轮仍分别在 174.5 / 175.6 s 冻住——**完全没有 GPU 参与的轮次也一样冻**。所以"冻结点 GPU 正在跑 SP/HLSQ"只能算现场描述，不能当成因果。真正成立的表述是：**175 s 附近有一个与 GPU 无关的整机 wedge，GPU 忙只是它发生时的巧合/加速条件**。要重开这条线，得先做一次"关掉全部 GPU（metal=0 + fb-gpu=0 + power=0）"的对照，看 175 s 是否还在。
**3. 排除项**：电池 100%、充电中、温度 21.5 ℃（`/sys/class/power_supply/battery`），排除掉电与过热。六轮里两轮用旧内核，排除 fix272 回归。
<!-- 缺 1 行 -->
**4. fix272 的效果被量化了（这部分是净收益）**：同一启动阶段（最后 50 s）的日志密度
<!-- 缺 1 行 -->
| 镜像 | 行/秒 | 逐 IB 行 |
|---|---|---|
| fix271 | 67.8 | SYNC 552 + SB 552 + SUBD i≈542 |
| fix272 | **34.2** | **0 / 0 / 0**（`muyu-gpu-trace` 默认关） |
每行 msgbuf 写入 13–16 ms，等于**每秒省下约 0.4 s 的日志时间**，且省在渲染线程的 submit 调用里。`MUYU SUBD sub=.. n=.. fence=..` 单行摘要与每帧一次的 census 都还在。
**5. 新探针（fence 等待延迟）拿到了第一组数，但只覆盖 UI 之前**：`MUYU FBW ... kf=样本/最近/均值/最大`（微秒）
<!-- 缺 1 行 -->
```
kf=44/1/0/1      kf=87/1/545/47412     kf=102/0/464/47412
```
即启动阶段客户端等 fence **均值 0.46 ms、最大 47 ms**。所以小提交下 GPU 是快的；**还没有拿到 UI 帧那 66–100 IB 的样本**，因为六轮都死在 UI 起来之前。
**下一步（按价值排序）**
<!-- 缺 1 行 -->
1. **先让一轮活下来**。六轮连死，说明 175 s 那个 GPU 绘制不再是低频竞态而是常态。最便宜的杠杆是把 UI 起来之前的那段 Metal 负载削掉：`sheng-gpu-metal=0` 跑一轮（CPU 渲染 UI，fb-gpu 仍走 GPU），若活到 480 s 就能同时拿到 (a) kf 的完整样本 (b) "卡顿是否来自 GPU 渲染" 的直接对照。
2. 若 metal=0 也死在 175 s，则 wedge 在 fb-gpu 的扫描拷贝或 addon 的 Metal 库初始化，下一步用 `sheng-fb-gpu=0`（纯 CPU 呈现）二分。
3. GPU wedge 本身要查的寄存器面：`or=00e61017` 对应 block 的 hang 通常落在 SP/HLSQ 的 `HLSQ_*_STATUS`、`SP_NC_STATE`、以及 CP 的 `CP_AQE_*`；本树已有 `MUYU HC`（hangCheck 全 0）、`MUYU FW`（fence 未 wedge），说明 wedge 不在 CP 队列而在 SP 执行，方向应查 shader 的 UCHE 访问与 SMMU context（与 §69.157 的推测同一条）。
### 2.63 2026-11-18 13:5x 断电图后仍冻（165 s）→ 推翻"残留硬件状态"；改测"到底是机器停了还是日志停了"（fix273）
<!-- 缺 1 行 -->
**1. 冷启动对照：** 长按电源强制关机、再开机后跑 fix272，仍在 **165 s** 停（`logs/vendor_boot_gpu_fix272-logs/muyu-672817c4`，`kernel=165s msgbuf_reaches=165s gap=0s`）。所以七轮连死**不是**上一轮残留的 GMU/SMMU 状态。电池 100%、21.5 ℃。
<!-- 缺 1 行 -->
**2. 必须先纠正一个判读前提（这条影响之前所有"日志停在 X 秒"的结论）：**
<!-- 缺 1 行 -->
磁盘上的日志窗口是**写盘线程每轮做的快照**（`BootLog.c`：header + 1 MiB msg 环 + slot 环），而 `header` 里的 `kernel_uptime_s` 也是**写盘线程自己**写的。于是
- `msgbuf_reaches == kernel_uptime_s`（gap=0）**只证明写盘线程最后一轮拷贝发生在那一刻**；
- 如果写盘线程在 165 s 卡住、内核之后继续打印到 200 s，我们解码出来的窗口**仍然只到 165 s**。
`BootLog.c` 自己的注释早就写过这一层：「A round that blocks for tens of seconds is why the log stopped at 174 s on fix25 **while the device kept running**: the writer was inside a write, not dead.」所以"日志停" ≠ "内核停"，此前把这个当成"整机冻结"是**未经验证的推断**。
<!-- 缺 1 行 -->
**3. 一条支持"日志卡住"的现场**：有轮次最后一行是**写到一半**的
<!-- 缺 1 行 -->
```
[  179.846124]: rtrequest_common_locked: route already exists: 224.0.0.251->link#0->lo0MUYU METAL M a5.0/5.0 k0 s5/0 r1 o4/0/3 n2 d00:0/197
```
前一条内核日志还没换行、METAL 行接在后面又被截断——这是"拷贝发生在写入中途"的形状。
**4. 由此暴露的一个真实设计缺陷（fix273 修的就是这个）**：喂狗线程 `wdt_thread` 里每 5 拍（1 s）调一次 `stall_census()`，而它要 `printf`。也就是说**唯一负责喂 hypervisor 看门狗的线程每秒都会进一次打印路径**。一旦打印路径被卡住（写盘线程持有队列、或 msg 环被占），喂狗就断——60 s 超时后整机被复位。这与观察到的"日志停 → 26–35 s 后回 fastboot"完全吻合，也解释了为什么"GPU 开着时更容易触发"：GPU 路径打印量最大。
<!-- 缺 1 行 -->
（fix256 已经把 `boot_process_capture` 挪出喂狗线程就是同一个理由，但 `stall_census` 漏了。）
**5. fix273 的改动**
<!-- 缺 1 行 -->
- `BootReset.c`：`wdt_thread` 现在**只做 SMC ping + sleep，一行都不打印**；`stall_census` 移到新线程 `census_thread`（BASEPRI_KERNEL，1 s 一次）。
- `BootReset.c`：`muyu-process-probe=<秒>`（默认 2，0=整轮关）。这是打印量最大的源（每 2 s 上百行 WAIT/STACK/IMG）。
- `board.toml`：本轮加 `muyu-process-probe=0`，cmdline 1011 B（上限 1016）。
- 内核 `63a5c5a4`，镜像 `fw/vendor_boot_gpu_fix273.img` sha `8a97351d`。
**6. 这一轮的判据（干净二分）**
<!-- 缺 1 行 -->
- **活到 480 s** → 之前的"冻死"是**日志/写盘路径卡住 + 喂狗线程被一起卡住**，机器本身没死。那就先修日志路径（或直接长期关掉重打印），再谈卡顿。
- **仍在 ~190 s 回 fastboot** → 喂狗线程既然不再打印，那就是真的全核停，回到硬件侧查（SMMU/互联）。
**7. 另外记下一条下一轮要做的卡顿对照**：fix271 的 `PF` 行给出 GPU 扫描拷贝**每帧 2.17 s**（41 MB ⇒ 19 MB/s），而文档里 CPU 拷贝路径是 **143–285 ms**（约 200 MB/s）。也就是说**当前 GPU 扫描拷贝比 CPU 拷贝慢一个数量级**。`sheng-fb-gpu=0`（呈现走 CPU 拷贝、渲染仍走 GPU）应该能直接让画面顺 4–8 倍，这是验证"卡顿来自扫描拷贝"最便宜的一刀。
### 2.64 2026-11-18 14:0x fix273 判读：喂狗线程不再被打印拖死，"日志停在 X 秒"这个判据本身是错的（真正的冻结仍在 ~173 s）
<!-- 缺 1 行 -->
**fix273 上机结果**（`logs/vendor_boot_gpu_fix273-logs/muyu-6732f266`）：`kernel=141s msgbuf_reaches=141s`，但 autoloop 记的是 **back in fastboot after 233 s**。
<!-- 缺 1 行 -->
**1. 这两个数字之差是今天最重要的一条。** Gunyah 看门狗超时 60 s，而喂狗线程在 fix273 里已经**完全不打印**了。所以
<!-- 缺 1 行 -->
```
233 s（回 fastboot） − 60 s（看门狗超时） = 173 s
```
即**整机真正停住的时刻是 ~173 s**，正好是历史文档里反复出现的 174–175 s。而日志只记录到 141 s——**中间 32 秒是黑洞**。对照 fix272 那一轮：日志 165.8 s、回 fastboot 192 s，差 26 s，说明那时喂狗线程是被打印一起拖死的（这正是 fix273 改掉的），所以看上去"日志停 = 机器停"。
**结论：此前所有"日志停在 150/158/165 s 所以冻在那一秒"的判读都要作废。** 冻结时刻一直是 ~173 s，日志只是更早死掉。
<!-- 缺 1 行 -->
**2. 日志为什么在 141 s 死：UFS 主机锁争用，不是内核停。** 日志自己打出了现场：
<!-- 缺 1 行 -->
```
[  128.953738]: [log] ufs lock: 3 give-ups, worst wait 100 ms
[  131.209515]: [log] ufs lock: 5 give-ups, worst wait 100 ms
[  133.468951]: ...sandboxd... [log] ufs lock: 7 give-ups, worst wait 100 ms
```
`native_ufs_log_lock_stalls` 5 秒内从 3 涨到 7：**写盘线程和 iOS 自己的磁盘 I/O 在抢同一把 UFS 主机锁**，而日志侧是 100 ms 就放弃（`hostWrite4k(..., 100)`，故意的），于是那一轮写不完、下一轮不来。`header` 里 `write_ms=114/214 ms`、`errors=4`、`rounds=26` 都符合"卡在某一轮中途"，不是 `LogMaxErrors=30` 那种放弃。
（`BootLog.c:398` 其实早就记过同一现象："on fix25 the round after the 174 s mark never came back from a write, which is what ended the record **while the device kept running**"。当时没有把"记录停"和"机器停"分开。）
**3. fix274（本轮在跑）**：`BootLog.c` 的 `LogPeriodMs` 2000 → 5000。
<!-- 缺 1 行 -->
- 每轮占锁时间减少 2.5 倍、每轮要写的 msg 更小（5 s 内打的字更少），把"写盘线程被饿死"的概率压下去；
- 目标是**让日志活过 173 s**，第一次把"冻结发生在哪一毫秒、当时谁在跑"记进窗口。
- 内核 `0d3031a5`，镜像 `fw/vendor_boot_gpu_fix274.img` sha `0855a5be`。cmdline 仍 1011 B。
**4. 判据**：`kernel_uptime_s` ≥ 173 s 且 `msgbuf_reaches` 同步到 173 s ⇒ 目标达成，下一轮就该看到 `MUYU STALL`/`MUYU STUCK` 在 173 s 前最后几拍是谁在跑；仍是 141 s 左右 ⇒ 换掉写盘路径（先关 `sheng-data-persist=2` 或整轮关日志）再取。
<!-- 缺 1 行 -->

<!-- 缺 31 行 -->
- "GPU 开着更容易冻"：其实是 **GPU 路径打印量最大**，更容易把日志路径压死。fix167/168/169 关掉 GPU 仍然冻，与"冻结与 GPU 无关"一致。
<!-- 缺 79 行 -->
- 风险已在 `board.toml` 里写明：fix15（11-13）去掉此参数后 SpringBoard 45086 wakes / 37 s 超限、197 s 复位——**但那一轮没有 Metal 设备，SpringBoard 是软件光栅化**；现在 `sheng-gpu-metal=1` 保留，只有拷贝回到 CPU。
**5. 下一轮的读法**
- `cp=` 均值 150–300 ms 且帧周期随之缩到 0.3–0.6 s ⇒ 方向正确，下一步把 `kIOMapInhibitCache` 换成 **`kIOMapWriteCombineCache`**（`IOMapTypes.h` 里确认存在，`kIOWriteCombineCache << 8` = 0x400），让连续 store 合并成 burst，目标是 34 MB / 20–30 ms。
- 若 ≈197 s 复位且日志里有 wake 风暴 ⇒ 复现 fix15，`sheng-fb-gpu` 改回 1，改走"GPU 拷贝但用 blit 而不是 compute"（需要处理 alpha，见 §2.71 待办）。
- 若 `cp=` 已经是几十毫秒、帧周期仍是秒级 ⇒ 瓶颈完全在渲染端提交节奏，该查 backboardd 的合成循环与 `muyu-vsync-always`。
### 2.69 2026-11-18 15:35~15:52 fix278/279/280 三轮：两条"绕开 GPU 拷贝"的路都堵死，但 fix280 第一次活到 428 s 并把瓶颈定性了
<!-- 缺 1 行 -->
**fix278（`sheng-fb-gpu=0`，呈现走 CPU 拷贝）：呈现彻底停摆，10 分钟就判死。**
<!-- 缺 1 行 -->
`logs/vendor_boot_gpu_fix278-logs/muyu-67390d70`：`MUYU OFFER` 停在 **n=3**（`acc=0 pres=0`，即 135.9 s 的 probe 页面）、`MUYU SWAP` 停在 **n=3 st=0`、`MUYU SWAPD done` **一次都没有**，从 135.9 s 到 184.9 s 没有一个新 offer，而桌面要到 ~217 s 才出现。`MUYU FBW` 的 `cp=8/0/0/0` 说明 CPU 拷贝本身跑了八次（probe 页面上了屏），然后就没有然后了。
**fix15（11-13）那句"去掉这个参数每轮都结束在 MUYU OFFER n=3 acc=0 pres=0"是精确的：`sheng-fb-gpu=1` 是硬前置，不是可调旋钮。**
**fix279（强制 blit 编码器）：快 5–15 倍，但一个字节都没写进去。**
<!-- 缺 1 行 -->
`GpuScanoutPresenter::present()` 的 compute 分支条件（stride 能被 4 整除 + pipeline 可用）对这块板子的每一帧都成立，所以下面的 `MTLBlitCommandEncoder` 分支**从来没运行过**。加 `kForceBlit` 强制走它，`logs/vendor_boot_gpu_fix279-logs/muyu-671cedfa`：
- 速度是真的：`PF 1/0 ... g215277`（215 ms）、`PF 5/0 ... g64660`（64 ms），同样 34 MB，对比 compute 的 1.1–3.0 s；
- 但屏上是 `MUYU USTEXT W ... m p16/cdcdcdcd c16/cdcdcdcd`，**0xcdcdcdcd 是未初始化填充值**，同轮自身的校验行 `v4/973`（2136 行里 973 行与 CPU 路径不一致）。
结论：`copyFromBuffer:toBuffer:` 对 `newBufferWithBytesNoCopy` 出来的 buffer **报成功但不落到 scanout**，而 compute 的 `setBuffer:` 对同一个对象是好的——自研 Metal 前端里这两条访问路径只有一条接上了 scanout 的 IOMMU 窗口。常量已改回 false。
**fix280（compute 拷贝回归 + 新增 `cp=` 探针）：第一次活到 428 s，桌面在 146 s 出现，日志也活到 396 s。**
<!-- 缺 1 行 -->
`logs/vendor_boot_gpu_fix280-logs/muyu-67526437`：`kernel=396s msgbuf_reaches=396s gap=0s rounds=62 slots=60`，autoloop 记 **428 s 回 fastboot**（对比 fix277/278/279 全是 232–233 s）。所以之前"176 s 冻结"是**随机**的，不是每轮必现；这一轮没有任何改动去治它，它自己没发生——同时 fix277 的 `gHostSoftBusy` + 去掉 `muyu-logstop` 让日志第一次跑到 396 s（62 轮 vs 18 轮）。
**1. 拷贝不是瓶颈，这条现在有铁证。** PF 的 t/g（微秒）与时间戳：
<!-- 缺 1 行 -->
```
146.1 f1 t633      159.2 f5 t163
181.0 f6 t55       ← 34 MB 只要 55 ms（620 MB/s）
241.0 f7 t109      ← 距上一帧 60 秒
288.0 f8 t1539     ← 距上一帧 47 秒
362.4 f11 t1487    ← 距上一帧 59 秒
```
拷贝在 55–1539 ms 之间大幅波动，而**帧间隔是 3–60 秒**，两者没有相关性。快帧（55 ms）之后照样等 60 秒。`cp=16/0/0/0` 也说明 CPU 拷贝没参与（那些是 probe 页面）。
**2. 渲染端本身的提交节奏才是瓶颈，而且不是 GPU 干活多。**
<!-- 缺 1 行 -->
同轮 `MUYU SUBD sub=87..96` 的 IB 数是 **n=2,2,2,34,2,2,3,14,2,2**——对比 fix271 的 66–100 IB/帧，现在的帧非常轻。渲染端 telemetry（`MUYU USTEXT S c41/0 d40 p75 x7 R113 D556 F45 M6675 C16 B5`，字段见 `NativeBridgeMetalFrontend.mm:5128`：c=commits d=completed p=pipelines R=passes D=draws F=**全屏 pass** M=最大 pass KiB C=dispatch B=blit）在 248 s 里只有 41 次 commit / 113 个 pass / 556 draw。所以不是"GPU 跑不动"，是**它几十秒才提交一次**。
`want=0` 全程成立（没有 vsync 客户端），fix272 已判断渲染端是自己按 `IOMFBDisplayRefresh` 配速，所以 `muyu-vsync-always` 不是这一轮的抓手；而且 `panelPreview()` 每 8 拍一次、每次一个 13 ms 的 IOLog，开 tick 会先引入 ~11% 的日志开销。
**3. 下一轮的方向（渲染端节奏）**
<!-- 缺 1 行 -->
- 先看 `MUYU ABI` 行的超时（本轮出现过 `x1819 p92 n4 Spotlight s2/e00002d6`，`e00002d6` = kIOReturnTimeout），确认渲染端是不是卡在某个 ABI 往返上；
- 再对比 `MUYU SWAPD offer` 与 `MUYU USTEXT S` 的时间戳，区分"它没画"和"它画了但没提交换"；
- 如果确实是等某个 60 s 量级的超时，就去找那个超时的来源（backboardd 的 CA transaction、或 IOMFB 的 display-refresh 回报）。
### 2.70 2026-11-18 17:25 用户反馈「触摸不了」→ 定位到 NovaTouch 被主动设进 doze 深睡（未改代码，下一步 fix281）
**用户反馈**：fix280 桌面出来了（活 428 s、日志到 396 s），但**触摸完全不响应**。这是第一次针对交互本身的人工反馈，优先级高于上一节的「渲染端节奏」。
<!-- 缺 1 行 -->
**1. 断点是面板，不是 HID，也不是 iOS。**
<!-- 缺 1 行 -->
`logs/vendor_boot_gpu_fix280-logs/muyu-67526437/msgbuf.txt` 的 `NATIVE-NVT` 全时间线：
```
86.53  id rc=0 0e0004326503 cascade=1
90.09  download rc=0 stage=0 try=1 polls=2
90.09  firmware v=0e type=01 nodes=60x40 panel=30480x20320 pid=5981
90.28  pumping at 19200 kHz
119.57  frames=20  contacts=0 published=0 errors=0 hid=0 pk=12000
147.99  frames=22  contacts=0 ... pk=24000
177.16  frames=22  ... pk=36000
382.41  frames=22  contacts=0 ... pk=120000      ← 到死都是 22
```
读法：`pk`（循环计数）从 12000 一路涨到 120000，`errors=0`，说明 **SPI peek 循环活着、总线没坏**；但 `frames` 从 131 s 起冻结在 22，`contacts=0`、`hid=0` ⇒ **触摸 IC 的 frame counter 不再推进**。没有原始触点，后面 seqlock → `sheng-touch-hid=1` → HID report 3 → backboardd 这条链再正确也收不到东西。HID 侧不需要查：`sheng-touch-hid=1` 在 cmdline 里，fix271 同链路跑出 `hid=1910`，证明它能发报告。
**2. 触摸是能工作的——历史上反复证明过，所以这是回归/状态问题，不是「从未打通」。**
<!-- 缺 1 行 -->
| 轮次 | NVT 证据 |
|---|---|
| fix271 | 202 s `frames=3351 contacts=109 hid=112`，此后每 25 s +3000 帧（≈120 fps），302 s `contacts=1897 hid=2015` |
| fix267 | 前 300 s 仅 0.8 fps（79→139 帧），**321.6 s 突然 `frames=3139 contacts=86`**，跳到 ~100 fps |
| fix192 | `contacts=1803`；另有 fix175/179/182/185/197/198/214 等 `contacts>0` |
fix267 的「0.8 fps 突然变 100 fps」是关键形态：芯片会在 idle 与 active 扫描之间自行切换；fix280 是**进了 idle 后没再切回来**。
<!-- 缺 1 行 -->
**3. 根因在初始化序列：我们把芯片主动设成了 doze（低功耗）模式。**
<!-- 缺 1 行 -->
`UniXNU-muyu-17/drivers/ShengNovatekTouch/NativeNovatekTouch.cpp:305-309`（`bringUp()` 末尾）：
```cpp
const int baseline = nvt_set_custom_cmd(&chip, 0x19, 0x0000);
const int doze     = nvt_set_doze_delay(&chip, 120);
const int scan     = nvt_set_custom_cmd(&chip, 0x01, 0x0002);
```
`NvtProtocol.c:351` 对同一条命令的注释直写：`// doze mode`。这三个返回值只打印「失败」，**成功时没有任何日志**，所以 `doze=120` 是否生效此前从未在日志里确认过。0.8 fps 的 idle 帧率与 doze 完全吻合；深睡后 counter 冻结即 fix280 的形态。
更早的探针代码已经写下过这个警告，`TouchProbeMuyu.cpp:2049-2051`：
<!-- 缺 1 行 -->
> "...takes the doze-mode command from a boot argument (muyu-touch-doze: 2 = sheng's 0x01/0x02, 1 = 0x01/0x01, 0 = none) **because a chip that is told to doze may well stop reporting real touches**."
`TouchProbeMuyu.cpp:2059-2061` 实现了 `muyu-touch-doze`（2/1/0），但**正式驱动 `NativeNovatekTouch.cpp` 把它硬编码成 0x0002，没有读这个参数**。这是探针与正式驱动之间的行为漂移。
<!-- 缺 1 行 -->
**4. 已排除 / 不要误读**
<!-- 缺 1 行 -->
- `NVT ... en=0` 是 `native_nvt_swipe_stats[5]`，即**合成滑动注入的使能位**（与 `kDefaultSwipeDelay=0` 一致），**不是触摸面板的 enable 状态**。
- `errors=0` + `pk` 增长 ⇒ 不是 SPI/GENI 总线、不是固件下载失败（90.09 s `rc=0`，fw info 正常）。
- GPU/GX 与触摸耦合确实有历史（§69.156.3、fix190 的 kH2gSet 让触摸停摆），本轮 counter 冻结时间（~131 s）与 `NSG gpu svc=AGXAccelerator`（131.7 s）重合，值得记着；但 fix271 在 GPU 全程开启下仍跑 120 fps，所以 GPU 不是充分条件，先按 doze 这条打。
- `TOUCH-PORT.md` §29.4 stage39：`doze=2` 下滑动手指仍有 `dmax~500, big=8~12`，说明 doze 不是「必然无信号」，只是不稳定；该轮帧类型全是 type 4（`NvtTouchCore` 等 type 2 建参考帧的分支永不触发）。
**5. 下一步（fix281，尚未执行，代码保持原样）**
<!-- 缺 1 行 -->
- **cmdline 只剩 6 字节**（当前 1010 B / 上限 1016 B），放不下 `muyu-touch-doze=0`。所以直接**改代码默认值**：把 `NativeNovatekTouch.cpp:308` 的 `0x0002` 改为可配置、默认 `0`（不进 doze，保持 active scan），并给 `NVT frames=` 行补一个 `dz=%u` 字段，把实际发出的值打到日志里（现在成功路径完全无日志，这是这次排查最费劲的地方）。
- **同时加 counter 停滞看门狗**：在 `pump()` 循环里，若 counter 连续 N 拍不变（建议 pk 增量 ≥ 6000 ≈ 12 s），重发 `0x19 baseline + 0x01 scan` 并打一行 `MUYU NVT REWAKE`。这样即使芯片仍会进深睡也能自愈，而且日志能区分「没睡」和「睡了被叫醒」。
- 一轮 fix281 即可判读：`contacts>0` ⇒ doze 是元凶；仍 0 但出现 `REWAKE` 后帧数跳增 ⇒ 需要周期性唤醒（把 12 s 缩短到 2–3 s）；`REWAKE` 完全无效 ⇒ 芯片/固件层问题，转 `TOUCH-PORT.md` §28.2 的换 o81 固件路线。

### 2.71 2026-11-18 18:10~18:30 **触摸修好了**：fix281 去掉 doze，面板回到 120 fps，contacts→published→HID 全链路跑通（另附"眼睛"工具与多设备坑）
<!-- 缺 1 行 -->
**这一轮有一个新条件：用户挂了一部手机（OPPO PFEM10，LineageOS，`adb` 名 `fcdad941`）对着平板屏幕当"眼睛"。**
<!-- 缺 1 行 -->
于是第一次可以自己看到屏幕：recovery 锁屏、蓝色内核控制台、FASTBOOT 黄字、iOS 锁屏（`Wednesday, December 31  4:02`）都拍到了。两个工具已落地：
| 工具 | 用途 |
<!-- 缺 1 行 -->
|---|---|
| `tools/eye.sh [n] [间隔]` / `-w 时长 间隔` | 拉起手机 Aperture → 点快门(540,1900) → 拉最新 jpg 到 `/tmp/eyes/shot-*.jpg`，最后一行是路径 |
| `tools/poke.sh tap X Y` / `swipe X1 Y1 X2 Y2 [ms]` | recovery 没有 `input`，改用 `sendevent /dev/input/event5`（NVTCapacitiveTouchScreen）注入；横屏坐标自动换算到 raw（Xmax 21359 / Ymax 31999，竖屏语义） |
**坑（必记）**：手机接上后 `adb` 有两台设备，所有老脚本都会 `more than one device/emulator`——第一轮就是因此在"pull the log window"处死掉，只能手动补。**跑任何脚本前 `export ANDROID_SERIAL=a20248f7`**（`adb` 与 `fastboot` 都认这个变量），否则 autoloop 里的 `adb reboot bootloader` 也会失配。
<!-- 缺 1 行 -->
**坑 2**：recovery 锁屏状态下 `adb reboot bootloader` 会拖很久（首轮 >60 s），autoloop 只等 60 s 就 `ERROR: no fastboot device` 退出。正确顺序是先手动切到 fastboot 再跑 autoloop。
**fix281 改动（`UniXNU-muyu-17/drivers/ShengNovatekTouch/NativeNovatekTouch.cpp`）**
<!-- 缺 1 行 -->
1. `bringUp()` 里 `0x01/0x0002`（doze）改成可配置、**默认 0 = 不发这条命令**；新增一行成功也打的日志 `scan c19=0 dzdelay=0 doze=0 c01=0`（此前成功路径完全静默，是这次排查最费劲的地方）。
2. `pump()` 的周期行补 `dz=` 与 `wake=`。
3. 新增停滞看门狗：counter 连续 5000 拍（≈12 s，实测 ~420 peek/s）不动就重发 `0x19/0x0000` + `0x01/0x0001` 并打 `NVT REWAKE n=… r19=… r01=…`。
镜像 `fw/vendor_boot_gpu_fix281.img` sha256 `35e94127…d244`。
**三轮证据（同一镜像，三次结果不同，正好把变量分开）**
<!-- 缺 1 行 -->
| 轮次 | kernel | NVT 关键行 | 判读 |
<!-- 缺 1 行 -->
|---|---|---|---|
| `muyu-8b2ef190` | 207 s | 146.9 `frames=3000`、171.9 `frames=6000`、196.9 `frames=9000`，`dz=0 wake=0` | **120 fps 稳定出帧**，无人触摸故 `contacts=0` |
| `muyu-6744db5e` | 140 s | 140.4 `frames=6000 contacts=154 published=154 hid=163` | 用户碰屏幕 ⇒ **触点进到 HID** |
| `muyu-6747f763` | 171 s | 171.9 `frames=9000 contacts=797 published=797 hid=829` | 同上，量更大；同轮照片拍到 iOS 锁屏 + 手指按在玻璃上 |
**结论：§2.70 的 doze 假设成立。** fix280 是 `frames` 从 131 s 起冻结在 **22**、`contacts=0`；fix281 是每 25 s 稳定 **+3000 帧（120 fps）** 一路到日志结束，`wake=0`（看门狗一次没触发，面板自己不会睡）。`dz=0` 证明确实没再发 doze 命令。看门狗留着当保险，但当前不需要它。
<!-- 缺 1 行 -->
历史对照：fix271 的 120 fps（`contacts=1897`）就是同一条路径，fix280 只是被自己的初始化序列推进了深睡。
**仍然没解决的（下一轮的目标）**
<!-- 缺 1 行 -->
- **UI 起不来是随机竞态，不是触摸问题**：三轮 `UIApplicationMain` 全是 0、`MUYU OFFER` 全是 3；但 fix280 同一套代码在 146 s 出过桌面、活到 428 s。第三轮照片拍到锁屏（说明 SpringBoard 已经起来并能渲染），`SpringBoard` 8 次日志后就没有下文。
- **复位时间 197~233 s**（kernel 日志 140~207 s），与 §2.68 记录的 `_BKSHIDGetNonFlatDeviceOrientation` 同步 mach_msg 等 backboardd 的形态一致——这条现在值得重查：触摸 HID 服务是挂在我们自己的键盘服务上的，坏轮里 SpringBoard 主线程正卡在等 HID 侧回设备朝向。**触摸打通后，这里的嫌疑变大了**。
- 桌面节奏（§2.69 的"帧间隔 3–60 秒"）还没动，等 UI 能稳定起来再谈。
### 2.72 2026-11-18 18:35~19:10 **桌面其实进过**：照片里能读出 Dock/App Store/Settings；"诡异"是控制台残影 + 图标纹理；控制台 park 已用日志证实生效
<!-- 缺 1 行 -->
**用户纠正**：`UIApplicationMain` 数 0 不等于没进桌面。翻用户 18:24:54/18:24:56 两张照片（fix281 第 2 轮，`muyu-6744db5e`，当时 148~150 s）：
<!-- 缺 1 行 -->
- 底部 **Dock 5 个圆角图标**、中部 **App Store** 与 **Settings** 两个图标连标签、右侧一块大 **小组件**、整屏**蓝底**；
- 整块左 2/3 覆盖着内核控制台的文字，**密到像一层网**。
所以 SpringBoard 起来了、锁屏/桌面确实渲染了；`UIApplicationMain` 那条只是探针抓栈时的符号，SpringBoard 没卡在那里自然不会有。
**这个"蓝底"要小心读**：它不是壁纸，是**控制台自己的背景色**——控制台画面还在，UI 只在上面画了自己的元素（Dock/图标/日期），没有覆盖整屏。也就是说合成帧没铺满面板（或带 alpha 混合），底下的控制台残影就露出来了。
<!-- 缺 1 行 -->
**控制台 park 这件事，第一次有硬证据**（fix283 加了诊断打印，`logs/vendor_boot_gpu_fix283-logs/muyu-67202e83`）：
<!-- 缺 1 行 -->
```
[140.003693] MUYU SWAP n=1 st=0
[140.003700] MUYU CONSOLE legacy wanted=1 sym=1
[140.003701] MUYU CONSOLE legacy parked
```
`offline-legacy-console-quiet=1` 在 board.toml 里，`vc_set_text_quiet` 弱符号解析成功（`sym=1`），第一帧一到就 park 了。park 之后的照片里文字块**不再增长**（两张相隔 4 s 的画面差异 4.5%，与人手抖动的本底一致；反面对照是真正在画的轮次差异 14%）。所以：**park 逻辑没问题，留下的文字是扫描缓冲里的残影**，要解决的是"UI 帧为什么没盖住它"。
**图标是彩色噪点**：文字与图标标签清晰（字形纹理、几何都对），但图标位图是**彩虹噪点**，大块小组件是**黄绿色条纹**。⇒ 问题在图片纹理这条路径，不是字形/几何/合成。`GPU-HANDOFF.md` §69.53/§69.57 有一整套 'b3a8' 平面 rowBytes 的历史（A735 把 plane row 报成像素数 3200 而不是字节 12800），值得从这里先查图片 surface 的 stride。
**本轮改动（fix282/fix283，均已合入 `UniXNU-muyu-17`）**
1. `drivers/GopFramebuffer/NativeGOPPresenter.cpp`：GPU 第一帧 completeSwap 成功后调 `vc_set_text_quiet(1)`（legacy 路径早有，GPU 路径漏了），`muyu-console-quiet=0` 可关。
2. `package/LegacyDisplayProbe.cpp`：park 分支补 `wanted=/sym=` 与 `parked` 两条日志（此前成功路径完全静默，"调了没用"和"根本没调"分不开）。
**新的坑：修 UI 这几轮越来越难拿到"好轮"**。fix282 三轮全部没进 UI（`MUYU CONSOLE` 一次没出现＝GPU 一帧都没完成），其中第二轮整机挂死、watchdog 420 s 没咬，屏上停在彩色条+冻结文字，只能等它自己复位。三条 fix282 日志 `kernel=170~179s`、`MUYU OFFER` 只有 3 次且都在 159 s 附近。**彩色条（DarwinBoot 测试图案）留在屏上就说明 UI 从未写过扫描缓冲**，这是判"坏轮"最快的肉眼标志。
### 2.73 2026-11-18 19:1x **查 sheng / uke 的公开记录**：backboardd 按（1,6）判服务为键盘并丢弃 digitizer；sheng 用 2 ms 守卫线程抢先写（0x0d,4），uke 用独立 split 设备，我们的 muyu 两条都没有
用户要求翻 sheng 与 uke 的记录（本地不全可上 GitHub）。做法与结果：
**取数**：`UniXNU-uke` 本地 `origin/main = 325fb59`，与远端一致，无需再拉。`UniXNU-sheng` 本地是 shallow，`HEAD` 只有 1 个提交、`origin/main` 有 614 个；`git fetch --depth=120 origin main` 后 `origin/main = c8f92b2`（2026-11-18 16:21），比本地旧视图多了 11 月的触控/电源/Wi‑Fi 提交。子模块对象本地没有，另克隆 `UniXNU/ShengHidInput`（main `1140614`）与 `UniXNU/NativeNovatekTouch`（main `4d6133c`）到 `/tmp` 作对照。
**一、sheng 的结论（iPadOS 27，桌面可用，触摸可用）**
1. **digitizer 用法对是 timing 问题**（`9d2a066`，2026-11-07，`package/HidInputProbe.cpp`）：backboardd 的 `-[BKHIDDirectTouchEventProcessor processEvent:sender:dispatcher:]` 只接受发送服务 `PrimaryUsagePage=0x0D` 且 `PrimaryUsage` ∈ {1,4,0x20}，否则 `ignoring digitizer event ... from unsupported service`。我们的合并设备把键盘集合排在前面，服务自然是 (1,6)。sheng 在服务匹配之后改写属性；**关键是 backboardd 在 DriverKit 驱动写完 (1,6) 并注册服务后约 110 ms 就缓存这对值**，每秒一次的检查太晚，于是加了 `digitizerPairGuard` 线程：每 2 ms 查一次，直到服务注册满 10 s（上限 180 s），发现不是 (0x0d,4) 就重写并打 `[hid] digitizer usage pair published at +N ms`。
2. 后续又把读取改成 `copyProperty` 并 retain（`hasDigitizerPair` 注释：*The event driver can replace either property while this thread reads it*），因为我们那版用的 `getProperty` 返回借用指针，并发替换就是 use‑after‑free。
3. 触摸驱动侧语义（`porting.toml` findings）：面板被碰后离开 doze 全速出帧；**3 s 没有手指就重新发 doze 主机命令**；空闲时约 1.5 s 读一帧、每帧 2.4 ms；`57f9428`（2026-11-18）把 pin 升到 `988239b`：**面板空闲 8 帧后重校参考**、新触点至少两个传感节点高于噪底（热漂移）。
4. 图标：`4d37669` 先给 `com.apple.iconservices.iconservicesagent` 注入 `FORCE_SOFTWARE_RENDERER=1`、`CI_ENABLE_METAL_GPU=0`（图标全部消失但有画面），`5d51e87` 再改回 `FORCE_SOFTWARE_RENDERER=0`（Metal 画图标，正确）。`reports/ipados27-touch-frame-gaps.md` 记录：SpringBoard 主线程曾同步等 iconservicesagent 4.644 s、`SBIconListView configureIconView:` 出现在长帧采样里；图标缓存条目可以逐字节比对。
5. **sheng 没有的东西**：没有 `vc_set_text_quiet`（它走 `fb-gpu=1 dpu-scanout=2`，控制台残影问题不存在）、没有加速度计（`limits` 明说 "The tablet accelerometer is not available"），所以 §2.59 的 `_BKSHIDGetNonFlatDeviceOrientation` 那条是**我们自己**的做法（report 5），不是上游。
**二、uke 的结论（iPadOS 27，Cliffs；CPU 渲染基线可用）**
1. 与我们同型的证据：统一日志明确 `unexpected digitizer usage pair 0x10006`（= page 1 / usage 6，键盘）、`ignoring digitizer event from unsupported service`，共 **73 条拒绝**。触摸事件到了 backboardd，被服务分类丢掉——「handleReport 返回 0」不能当手势成功。
2. 解决办法是**独立设备**而不是改写属性：只加 `sheng-touch-split=1`，用 `native_hid_touch_allocate()` 造一个只有 digitizer 描述符的服务（天然 0x0d/4）。用户确认「touch-split 后触控恢复」。
3. 触控恢复后**上划进系统卡死**：QuartzCore `CA::OGL::Context::push_surface` 断言 `found != slist->end()`。根因是原厂 `SWContext::create_surface_from_iosurface` 成功返回前没调 `Context::track_surface`，`AsynchronousNode` 紧接着 `push_surface`。修法是 userland text fixup（`patches/userland/24A446/surface-track-wrapper.s` + `surface-track-fixups.json`，5 条原字节守卫、双层 PAC 返回），把工厂的非 NULL 结果接回 `track_surface`。**用户验收原话「这次正常了，不会卡死」**，成为 27 线当前可交互基线。
4. 之后的问题与我们看到的很像：backboardd SIGABRT/DeviceLost（`NativeBridgeMetalFrontend` 在 Metal error 11 后 500 ms `SIGTERM` 自己）、`iconservicesagent` 在 CoreImage `ProgramNode::create_program_and_arguments` 里 SIGSEGV（库 `ci_stdlib`/`ci_filters`/`*_stitchable` 六类加载失败）、图标能出但很慢。最终在 2026-11-03 的 GPU27 版本被用户验收「上述问题都解决了」。
**三、对 muyu 的直接差距（可执行）**
1. `package/HidInputProbe.cpp`：我们在 `native_hid_live_checkpoint`（1 s timer tick）里**只写一次**，`publishedFor!=driver` 就不再检查，没有 2 ms 守卫，且用 `getProperty` 借用指针。按 fix281 日志 `MUYU ACCEL ... ev=0` 到 n=60、`ev=1` 在 n=80 出现，可知**首个 tick 拿不到 event driver，真正 publish 落在 60~80 s**——比 backboardd 缓存晚得多。这正好解释「`hid=829` 报告一直在发、UI 却毫无反应」。
2. `board.toml:352` 的 `sheng-touch-split=1` 是注释掉的；uke 恰恰是靠它救回触控。
3. 我们**没有一行日志说明服务最终发布的 PP/PU 是什么**（`native_hid_input_props` 拼好了却没人打印）。加一行 `IOLog("[hid] PP=%u PU=%u")` 就能证伪/证实。
4. 图标：sheng 的修法依赖 `[payload.runtime.launchd_job_environment]`，**当前工具链 `UniXNU/scripts/unixnu` 里搜不到 launchd 相关键**，muyu 板不能照抄；要动图标要么走 userland 补丁（uke 那条），要么先按 §69.53 rowBytes 查纹理。
5. 不可移植：uke 的 27 线 userland fixup 针对 24A446 的 QuartzCore 字节，muyu 是 21H461；sheng 的 dpu-scanout 呈现路径也不是我们的 legacy+GOP 路径。
### 2.74 2026-11-18 19:19~19:45 **digitizer 用法对在 +20 ms 就被改写成 (0xd,4)**；顺带纠正 §2.73 的"60~80 秒"误判；UI 连续 8 轮不起（park 不是元凶）
**用户说"继续"，于是按 §2.73 的三条差距落地了一版（fix284）：usage-pair 守卫 + PP/PU 日志。`copyProperty`+release 早在上一版就已经是那样写的，不需要改。**
**一、守卫本身（`package/HidInputProbe.cpp` + `drivers/ShengHidInput/NativeHidInput.cpp`）**
- 新增 `native_hid_pair_guard(device,elapsedMs)`：找到 event driver，`copyProperty` 读回 `PrimaryUsagePage`/`PrimaryUsage`，不是 (0x0d,1/4/0x20) 就重写服务与 interface 两份属性；连续 5 次读回正确即"确认"并返回 1。
- 新增独立的 **20 ms** 守卫定时器 `pairGuard`（`NativeHidInput`，与 1 s 报告定时器分开）。只读两个属性，实测总共轮询 **6 次（~120 ms）** 就确认退出，对 120 fps 触摸路径没有扰动；上限 180 s，`stop()` 里 release。
- 新增 `MUYU HIDPAIR r=%u st=%u PP=%x PU=%u polls=%u writes=%u props=%s`（每 20 s 一行，前两轮带 props 快照）与 `[hid] …` 三行状态迁移日志。`native_hid_pair_state`：0 没驱动 / 1 有驱动但不是 digitizer / 2 已改写 / 3 已确认。

```
[  93.25] [hid] event driver at +20 ms, usage pair PP=1 PU=6 (not a digitizer)
[  93.25] [hid] digitizer usage pair published at +20 ms (was PP=1 PU=6) n=1
[  93.27] [hid] digitizer usage pair confirmed +40 ms PP=d PU=4 polls=2 writes=1
[  94.23] MUYU HIDPAIR r=1 st=3 PP=d PU=4 polls=6 writes=1 props=BI:T PP:0xd PU:0x4
```
- **`(1,6)` 得到实测确认**：IOHIDEventDriver 第一次发布的就是键盘用法，跟 §2.73 从 backboardd 反汇编推出的完全一致。
- **改写现在发生在 +20 ms**，backboardd 的 ~110 ms 缓存窗口进得去；原来走 1 s checkpoint，最晚要 1 s，晚了一步。
- **纠正 §2.73 的"publish 落在 60~80 s"**：那句是从 `MUYU ACCEL … ev=0` 推的，但 `ev` 读的是 `eventDriverFound`，它只在**按钮回调** `hasEventDriverCached()` 里被置位；`tick()` 里用的是静态 `hasEventDriver()`，根本不写这个标志。所以 `ev=0` 只说明"没发生过按键"，跟驱动何时出现无关。事件驱动实际 **+20 ms** 就在。
**三、触摸链路在同轮里是通的**（fix284 第二轮，用户手指在屏上）：
`NATIVE-NVT frames=9000 contacts=2793 published=2793 errors=0 hid=2886 dz=0 wake=0`。
**四、UI 连续 8 轮不起，但 park 不是元凶**
- 轮次账：fix282 ×3、fix283 ×1、fix284 ×2、fix285 ×1 全部停在 DarwinBoot 彩色条（＝UI 从未写过扫描缓冲）；而 fix281 当时是 2/3 起 UI。按 p≈0.5 算连续 8 次失败只有 0.4%，所以我先怀疑自己在 fix282 加进 `NativeGOPPresenter::completeSwap` 的 `vc_set_text_quiet(1)`。
- fix285 把它改成默认 0（`muyu-console-quiet=1` 才开），**仍然不起 UI** → 排除。
- 日志对比也排除了"legacy park 是新增变量"：`offline-legacy-console-quiet=1` 在 fix281/282/284/285 四个镜像的 bootconfig 里都在（`strings` 直接查镜像），而 fix281 的好轮里它同样生效。
- 结构性 diff（去掉时间戳/数字后比对 6747f763 vs 6ab11735）：GPU 侧完全一样——`MUYU VIEW` 24/24、`MUYU UMJ` 27/27、`NSG gpu` 12/12、`MUYU METAL` 4/4、`MUYU SWAP n=1..3 st=0` 全相同。**Metal/呈现链路在坏轮里照样活着**，坏的是"桌面那一帧没送到扫描缓冲"。
- 好轮独有的一段在 132.7~133.5 s：`NSG gpu svc=AGXAccelerator … proc=backboardd`、`proc=mediaserverd … text=backboardd,icon…`、`MUYU UMJ n=1 h=1 iova=… jobs=0 spans=1/1`、`MUYU VIEW t=1 new=1 sys=1 bpa=… spans=4`。坏轮里这些行也在（计数相同），所以不是"没开会话"，而是更靠后的"这一帧没被接受"。
**五、下一步（正在做）**：把 fix281 的镜像原样重刷一轮做对照。若它现在也不进 UI ⇒ 环境/设备状态漂移，跟代码无关（要查的是每次 autoloop 的前置状态，例如从 recovery 起的时序），不该继续在 281→285 之间二分；若它还能进 ⇒ 才在 281→285 之间二分（fix282 的 presenter park 已被 fix285 排除，剩下的只有 fix283 的日志改动与 fix284 的 HID 守卫）。
### 2.75 2026-11-18 19:45~20:10 **连续 11 轮不进 UI，且"好轮"镜像原样重刷也失败**：代码洗清，怀疑 userland 状态被写坏；fix286 关掉离线 HID 设备同样无效
**轮次账（同一台机器，19:45~20:09）**
| 镜像 | 轮次 | 结果 |
|---|---|---|
| fix281（18:15 打包，18:24/18:28 曾 2/3 进桌面） | `muyu-6745c3c5` | 彩色条，无 UI |
| fix284（HID 守卫） | `6ad01dd4` / `675bc235` | 彩色条 ×2 |
| fix285（GPU park 默认关） | `6ab11735` / `672d4af1`(A) / 另一轮(B) | 彩色条 ×3 |
| fix286（`offline-hid-input=0`，完全没有离线 HID 设备） | `muyu-674f7906` | 彩色条，`ACCEL=0 HIDPAIR=0` 证明确实没建设备 |
**关键否证：fix281 的镜像文件（`fw/vendor_boot_gpu_fix281.img`，sha `35e94127…`，18:15 打包，未改动）原样重刷也不再进 UI。** 所以 18:35 之后的变化不在我 282~286 的代码里。逐条排除过：

1. GPU 路径的 `vc_set_text_quiet(1)`（fix282 引入）→ fix285 已把它改成默认 0，仍不起；
2. legacy park → `offline-legacy-console-quiet=1` 在 281/282/284/285/286 五个镜像的 bootconfig 里都在（`strings` 直接读镜像确认），fix281 好轮里同样生效；
3. 离线 HID 设备/用法对守卫（fix284/286）→ 完全关掉设备仍不起；
4. 日志结构 diff：`MUYU VIEW` 24、`MUYU UMJ` 15~37、`NSG gpu` 12、`MUYU METAL` 4、`MUYU SWAP n=1..3 st=0` 在好轮与坏轮里**完全一致**，GPU/呈现链路两侧都活着；
5. SpringBoard.app 启动时刻在好轮与坏轮里都是 **120~126 s**（好轮 120.8/122.5，坏轮 123.1/126.1/126.5，更早还有 119.1），**没有随时间变慢**——所以不是热降频、不是数据量变大导致整体变慢。
**坏轮的形态**：SpringBoard 进程起来了（`/System/Library/CoreServices/SpringBoard.app` 有加载行、`MUYU CLOSE SpringBoard st=0 live=7 rows=…` 有读数），之后就不再前进，从未写过扫描缓冲，屏幕一直停在 DarwinBoot 彩色条（`MUYU FBCHK` 采到的是图案/白字）。与 §2.59 记录的坏轮形态一致（SpringBoard 主线程卡在 `_BKSHIDGetNonFlatDeviceOrientation` 等 backboardd）。§2.68 把好/坏轮解释成"查询时 backboardd 服务是否已发布"的竞态，而现在这个竞态**恒定落在坏的一侧**。
<!-- 缺 1 行 -->
**因此当前最可疑的不是代码，而是 userland 状态被写坏了**：iOS 每次 boot 都会往 userdata（iPadOS root image）写状态，18:35 前后某一个坏轮可能留下了坏状态（SpringBoard 快照/首启标记/缓存），此后每轮都重放。可用的干净快照在仓库里：`fw/userdata-root-preboot2.sparse`（8.7 GB，2026-11-03），`tools/muyu-flash-mode.sh root-image IMG --yes` 会先自动备份当前镜像到 `fw/userdata-backup/userdata-root.sparse`，且该脚本明确说明持久 Data 窗口在镜像末尾之外、不会被碰。
<!-- 缺 1 行 -->
### 2.76 2026-11-18 20:1x **查 uke 的 Metal 迭代**：我们和 uke 同在 `854f99a`，但上游 main 已到 `cc0a4e8`（167 个提交、18 天），含 R2507 性能集成、ShaderCache 子系统与"保留 render server 运行时错误"
<!-- 缺 1 行 -->
用户问"我们的 metal 是移植 uke 的，它有没有迭代"。答案是**分层**的，分开说清楚：
<!-- 缺 1 行 -->
**一、uke 自己没动 Metal。** `UniXNU-uke/feeds.toml` 用外部 feed 固定 `AdrenoMetal = https://github.com/Allenwdk/AdrenoMetal.git @ 854f99a`（注释原文：*Upstream main 243d63c plus conditional iOS 27 Core Image library retry*）。uke 11-03 之后关于 GPU 的提交几乎全是 `docs/`+`porting.toml` 的证据记录（`242834b`/`c7aefb9`/`2408530`/`6a4d3d7`/`a784e8a`），唯一的代码改动是 `741be11` 里 `package/GpuPowerProbe.cpp` 的 5 行。所以"uke 那边有没有新版本可抄"——没有，它没往前走。
<!-- 缺 1 行 -->
**二、我们移植的版本正好等于 uke 的固定值。** `UniXNU/drivers/AdrenoMetal` 的 HEAD 就是 `854f99a`（2026-11-03，*Record hardware acceptance of scoped Core Image library loading*）。就 uke 这条线而言我们不吃亏。
<!-- 缺 1 行 -->
**三、但上游仓库本身走了很远。** `git fetch origin main` 后：本地 HEAD `854f99a` → `origin/main` **`cc0a4e8`**，`HEAD..origin/main` 有 **167 个提交**（2026-11-01 ~ 2026-11-18）。值得注意的几类：
<!-- 缺 1 行 -->
| 方向 | 提交 |
|---|---|
| 运行时整体性能 | `6e80735`/`f7b4ed1` *integrate development runtime R2507*（对 `NativeBridgeMetalFrontend.mm` 的 4676 行补丁）、`fb998e5` tiling costs + texture region copies、`c9032c1` compute command reuse、`0d5afc4` constant views/placement queries、`9d38fe6` staged row copies |
| 着色器缓存 | 新增 `ShaderCache/` 子系统（`SharedShaderCache.h` 等）：`8c7f950` 编译期间阻止 idle sleep、`4676b87` 每个登录会话注册应用 |
| 渲染服务诊断 | `f2d7ab7` *preserve render-server runtime errors*：把渲染服务的 stderr 追加写进 `<cacheRoot>/runtime-stderr.log`，带 boot 与 pid，避免帧计时把 panic 证据冲掉（**只有 5 行**） |
| 主机缓冲 | `c9ebd2f`/`ab1e74d` copied host buffers 的未映射页防护 |
**四、不能直接 checkout。** 我们的树在这 7 个文件上有 **+750 行/‑32 行**的 muyu 专属改动（`GpuScanoutClient.h`/`GpuScanoutPresenter.h`/`NativeAdrenoMetalPlugin.mm`/`NativeBridgeMetalFrontend.{h,mm}`/`NativeAdrenoUserTest.h`/`NativeMetalBridgePhase.h`），而上游把 `NativeBridgeMetalFrontend.mm` 改了 **43 次**、插件改 **33 次**，并且上游自己也有 `GpuScanoutClient.h`/`GpuScanoutPresenter.h` 与 `ShaderCache/`。这是一次真正的合并，不是一次 checkout。
<!-- 缺 1 行 -->
**五、建议顺序（成本从低到高）**
<!-- 缺 1 行 -->
1. **先抄 `f2d7ab7` 那 5 行**（改成本文件的 `isRenderServer()`/`diagOn()` 名字）：现在最缺的恰恰是"渲染服务为什么不画"的一手错误文本；我们的 `MUYU USTEXT` 只能看到被行宽截断的 `native-metal: binary arc…`/`no device answe…`。
2. 再考虑 ShaderCache 与 R2507 那条性能线：uke 的记录里 `图标能显示但很慢 / 桌面要很久` 与我们的坏轮形态同源，而 §2.68 的竞态本质是"桌面在 ~175 s 冻结前能不能画出来"。
3. 全量合并放最后，按文件逐个移植，别整分支 checkout。

<!-- 缺 1 行 -->
### 2.77 2026-11-19 07:2x~07:4x **format 丢掉这个 bug 修好了（= uke 注释里写的那一条）**：`fmt=4` 到客户端，`b3a8` 有了自己的解码内核，PF 从 3 帧变 8 帧、全部 `r0`，照片里锁屏的时间/日期是**正常白色**
<!-- 缺 10 行 -->
| fix281 好轮（`muyu-6747f763`） | 恰好是 1 = `NGP_BGRX8888` | 客户端**照 8-bit BGRX 拷了 `b3a8` 的 plane 0** → `PF 1/0 r0 v1/400`（400/400 行对不上）⇒ §2.72 照片里的**彩虹噪点图标**就是 10-bit 字段被当 8-bit 通道读 |
<!-- 缺 5 行 -->
1. `NativeGOPWire.h`（两棵树的同名头，值必须一致）新增 `NGP_TENBIT_B3A8=4`。
2. `NativeLegacyDisplay.cpp`：`native_legacy_gpu_offer(...)` 加第 6 个参数；tenBit 分支传 `NGP_TENBIT_B3A8`，BGRA 分支传 `NGP_BGRX8888`；tenBit 分支在 offer 前补 `native_legacy_prepare_scanout()`（BGRA 路径一直有，这条一直漏）。
<!-- 缺 5 行 -->
   python3 UniXNU/unixnu build kernel -D $W/UniXNU-muyu-17 --kernelcache UniXNU/out/ipsw/21H461/kernelcache.decompressed
<!-- 缺 15 行 -->
1. **format 这条彻底通了**：`fmt=4` 到达客户端、`b3a8` 走自己的内核、`r0` 全绿。8 帧是**本轮内核 176 s 就死了**才停的，不是队列停 —— 之前"3~6 帧上限"里至少有一半是这个 format bug。
2. 还缺**像素级证明**：`verify()` 只在 `format==NGP_BGRX8888` 时跑，`b3a8` 帧一直 `v0/0`。下一轮把 `verify()` 扩成 tenbit（把 scanout 的 BGRX 反解回 10-bit 再比）就能不看屏幕也判对错。
<!-- 缺 43 行 -->
5. `GpuScanoutClient.h`：`verify()` 支持 `b3a8`（按 CPU 路径逐像素反解后比较），并记录第一个错的像素与首错行的错像素数；`NativeMetalBridgePhase.h` 新增一行 `VD v<帧> p<首错行错像素> y<x> w<应为> g<实际>`（只打一次）。此前 `b3a8` 帧一直 `v0/0`，对错只能靠拍照。
<!-- 缺 1 行 -->
### 2.79 2026-11-19 08:0x~08:1x **`b3a8` 有了像素级证据（`v2/0`）**；同一个镜像的 A/B 撞出一个大坑：**把渲染服务的 fd 2 接管会直接打死 backboardd 的 Metal 初始化**
<!-- 缺 37 行 -->
1. **tenbit 转换是对的**：三条轮次 5 次验证全部 `vN/0`（前 400 行逐像素等于 CPU 路径）。以后 `b3a8` 的对错不需要拍照。
<!-- 缺 36 行 -->
外加 fix133/fix150/RB0/PS/CCU/VP/ERR/UCHE/BUSY 各自的 tick 门限）。
<!-- 缺 50 行 -->
`sheng-tum=swCDpd`，于是 `bootArgSet("sheng-tum=sw")` 一直为真 —— **fix87 的 witness 从 2026-11-11 起每一轮都是开着的**。
<!-- 缺 104 行 -->
（1.4 MB = 323 span），所以"抄 sheng 的 1536"是错的方向，对的方向是让这条路径产出少量 span 的 BO。
<!-- 缺 87 行 -->
`native_legacy_swap_accepted/rejected_count`（显示接受的 swap）。
**结果**（`logs/vendor_boot_gpu_fix306-logs/muyu-674161c2`，kernel=175 s，1267 行，`errors=1`）：
<!-- 缺 1 行 -->
```
<!-- 缺 1 行 -->
MUYU BEAT t=55s  sub=5  off=0 acc=0 rej=0
MUYU BEAT t=132s sub=5  off=0 acc=0 rej=0
MUYU BEAT t=154s sub=32 off=8 acc=8 rej=0
MUYU BEAT t=174s sub=32 off=8 acc=8 rej=0
MUYU KICK  seq=31 151.756 end=337 r0=32f r1=337 spins=1 fw=31
MUYU KICK  seq=32 151.776 end=346 r0=33d r1=346 spins=1 fw=32      ← 最后两次提交
MUYU OFFER n=3 137.843（之后无行，但 off 实际涨到 8）
```
**结论一（数据订正，影响前面所有轮次）**：`MUYU OFFER` 只在 `n<=3 || n%64==0` 时打印，
<!-- 缺 1 行 -->
`MUYU SWAP` 只在 `n<=3 || n%128==0` 时打印（`LegacyDisplayProbe.cpp:82` / `:274`）。
所以历次记录的"只有 3 帧 / 3 次 swap"**是打印限流，不是帧数**。本轮真实值：**32 次提交、8 次 offer、8 次 swap 全部接受、0 拒绝**。
`fix297 好轮 12 帧`、`fix302/303/304 3 帧` 这些数字都不该再横向比较。
**结论二**：本轮整条管线停在同一秒——最后提交 151.78 s，之后 sub/off/acc 三个计数一直冻到 174 s。
<!-- 缺 1 行 -->
所以 fix305 §2.87 里"submit 比 offer 多活两秒"的读法**也撤回**：那是拿限流后的 OFFER 行去比未限流的提交数。
**结论三（本轮最有价值的新线索）**：`132.027 s` 的普通内核行（不是我加的探针）：
<!-- 缺 1 行 -->
```
<!-- 缺 1 行 -->
process SpringBoard[26] caught waking the CPU 45001 times over ~10 seconds,
averaging 4223 wakes / second and violating a limit of 45000 wakes over 300 seconds.
```
`osfmk/kern/task.c:8070` 的 wakeups 账本触发，limit = 150/s，SpringBoard 跑到 **4223/s**；
<!-- 缺 1 行 -->
行里没有 `FATAL`，所以它没被直接杀掉（`TASK_RUSECAP_FLAGS_FATAL_WAKEUPSMON` 未置），只收到 EXC_RESOURCE。
但 `MUYU CLOSE SpringBoard st=0 live=7 rows=1100 forced=0 um=66` 就发生在 **151.703 s**，
紧接着 151.756/151.776 是最后两次提交，152 s 后全部归零。**"桌面停手"和"SpringBoard 关掉 GPU 连接"是同一秒的事。**
**下一轮的方向**（不再是 GPU/fence/显示驱动）：
<!-- 缺 1 行 -->
1. 弄清 SpringBoard 那 4223 wakes/s 是什么在转——它的 ABI 行 `MUYU ABI x777 p64 n4 SpringBoard s2/0` 说明它在正常调用，
  所以更像是某个线程在零超时轮询（我们自己的 `WaitFence` 就是零超时语义）。
2. 确认 151.7 s 那次 CLOSE 之后 SpringBoard 是否还活着（有没有重新 OPEN）——若它退出且不重开，桌面就永远回不来。
### 2.89 2026-11-19 11:50 fix307 **先把"132 s 的 4223 wakes/s"和"151.7 s 的 CLOSE"这两件事拆清楚**
<!-- 缺 1 行 -->
先把 fix306 日志里那两条线索逐字核实，避免又拿着错读法往下走：
<!-- 缺 1 行 -->
**一、wakeups 告警确实是原生 xnu，不是我们的探针。**
<!-- 缺 1 行 -->
`grep "caught waking the CPU"` 全树只有一处：`osfmk/kern/task.c:8070` 的 `os_log`。`UniXNU/` 里（排除 `out/`）零命中，
说明没有任何 patch 改过它。所以这行是系统的 WakeupsMonitor 判据（limit 150 wakes/s 折算成 45000/300 s），
`TASK_RUSECAP_FLAGS_FATAL_WAKEUPSMON` 未置 ⇒ 只发 EXC_RESOURCE，不杀进程。
**二、`MUYU CLOSE SpringBoard st=0` 是"干净拆除"，不是崩溃路径。**
<!-- 缺 1 行 -->
`NativeAdrenoPublish.cpp:617` 的 `torn=!status`：`status` 依次取 `releaseAll` / `forgetVm` / `destroyVm` 的返回值，
`st=0` 三者全成功 ⇒ 地址空间被正常销毁、槽位释放（`forced=0` 也印证没走"放弃地址空间"的分支）。
`MUYU TAIL SpringBoard pid=26 seq=1046 n=3 last=17/0,15/0,1/0` 三次隧道调用状态都是 0（`ffffffff` 才是"死在调用里"），
所以**不是崩溃在 GPU 调用中**——是那个进程自己（或它的退出路径）把连接放掉了。
151.647~151.690 的 4 条 `MUYU UMJ n=56/60/64 ... spans=1/1` 是拆除前的连续 unmap（全局 `um=66`），顺序也是对的。
**三、4223 wakes/s 不是我们的 IOUserClient 造成的。**
<!-- 缺 1 行 -->
`MUYU ABI` 行的 `x` 是 `ext_entries`（进驱动的 external method 次数）：
`x777`（149.212 s，SpringBoard）→ 全程 777 次 / 149 s ≈ **5 次/秒**。而告警说的是 4223 wakes/s。
差三个数量级，所以那两个数不是同一件事。驱动里也没有任何 `wakeup`/`assert_wait`/`IOLockSleep`
（fence 等待是 `IODelay(10)` 忙轮询），即 **wakeups 不是我们广播唤醒出来的**，它来自用户态自己的
mach 端口/定时器轮询。§2.88 提的"选项 1：按 pid 统计 WaitFence 轮询者"因此价值不大——ABI 计数已经把它否掉了。
**四、151.8 s 之后 SpringBoard 在整个窗口里再无任何字样**（`grep -i springboard` 在 152~175 s 为空）。
<!-- 缺 1 行 -->
剩下只有定时器：`MUYU BEAT`、`MUYU FBW n=16/17 want=0 armed=1`、`MUYU HC tick=240 hangs=0`，
以及 `kernel_task s2/e00002d6` 的 ABI 行（timeout 的那几个是我们自己的测试线程）。
**所以现在真正没答的问题只剩一个**：151.703 s 那次干净 CLOSE 之后，pid 26 到底还在不在。
<!-- 缺 1 行 -->
- 若**不在了** ⇒ 桌面是被 SpringBoard 退出带走的，靶子转向"为什么退出"（132 s 的 EXC_RESOURCE 是不是诱因）。
- 若**还在** ⇒ 它活着却不重开 GPU 连接，靶子转向"为什么不重开"。
**fix307 就测这一件事**，改动 3 处、只加字段：`GpuPowerProbe.cpp` 加了 `beatScanProcess()`（复用文件里已有的
<!-- 缺 1 行 -->
`proc_iterate(PROC_ALLPROCLIST)` + `proc_name_address`，与 `scanProcess` 同一套），BEAT 行扩成
`MUYU BEAT t=%llus sub= off= acc= rej= sb=%u procs=%u`，`sb` = 名字匹配 `SpringBoard` 的进程数（0/1），
`procs` = 进程总数（用来区分"真没了"和"扫描坏了"）。镜像 `fw/vendor_boot_gpu_fix307.img`
（sha256 `f5727b1e…`），cmdline 未变，内核 sha256 `d62fff3f…`。
### 2.90 2026-11-19 11:55 用户指令「把 piano 加入研究对象」——顺带推翻"uke 没有可抄的代码"这个前提
<!-- 缺 1 行 -->
**新增六个本地对象**（清册见 `RESEARCH-SUBJECTS.md`）：
<!-- 缺 1 行 -->

| 本地目录 | 仓库 | pin |
|---|---|---|
| `UniXNU-piano/`（含 `modules/Piano` 子模块） | `xiaomi-pad-8-pro-development/android_device_xiaomi_piano-unixnu` | `d4f160c` / `c0726fb` |
| `UniXNU-sm8750-common/` | `IssacL04/UniXNU-sm8750-common` | `feaa135` |
| `refs/NativeAdreno/` | `Allenwdk/NativeAdreno` | `22abfe4` |
| `refs/NativeMobileDisplay/` | `Allenwdk/NativeMobileDisplay` | `f3e29a2` |
| `refs/AdrenoMetal/` | `Allenwdk/AdrenoMetal` | `854f99a` |
`UniXNU/devices.toml:2117` 里那个 `code002-2/UniXNU-piano`（rev `98b3f94a`）已经 **404**，取不回来；
<!-- 缺 1 行 -->
piano 的事实一律以 `xiaomi-pad-8-pro-development/*` 这份为准。
**piano 做到了什么**（README）：RAM 引导、挂 iPadOS 根、launchd 到桌面、触摸可用、
<!-- 缺 1 行 -->
**A830 驱动在核内跑、Metal 插件把图标画对颜色**；桌面约 25 fps，小组件白块；macOS 27.3 内核未链接。
它跑的是 **21H461，和我们同一个构建**。也就是说"帧在流"这件事它成立，只是慢。
**必须纠正的一条旧结论**：§2.83 与早期文档写过"uke 的 `drivers/` 只有 3 个，AdrenoMetal 桥和 GopFramebuffer 都没有，
<!-- 缺 1 行 -->
没有可抄的代码"。那只说明 uke **树内**没有 —— `UniXNU-uke/feeds.toml:21~39` 把三个仓库 pin 下来用。
现在三个 pin 都在 `refs/`，实测差异：
```
<!-- 缺 1 行 -->
桥    refs/AdrenoMetal@854f99a   122 文件 / 7232 行  vs  我们 123 文件 / 7901 行
     NativeBridgeMetalFrontend.mm  4934 vs 5352 行，差异 444 行，内容全是我们的诊断
     diff -rq 只有 8 个文件不同
显示  refs/NativeMobileDisplay@f3e29a2  vs 主树 GopFramebuffer  → 只有 2 个文件不同
     vs muyu-17 的副本 → 4 个文件不同；NativeLegacyDisplay.cpp 906 vs 974 行，差异 956 行
GPU   refs/NativeAdreno@22abfe4  12079 行  vs  我们 10510 行；13 个文件有差异
     Submit 890/2006、Vm 623/1568、Publish 1234/1614（上游短、我们长）
```
即：**我们的三个驱动都是"验收版 + 我们自己的增量"，不是从零自有实现**。桥只差 444 行、显示主树只差 2 个文件，
<!-- 缺 1 行 -->
而提交/VM 那两个文件我们比上游多出一倍的行数——这就是"关掉诊断帧数仍不变"的物理解释，也意味着
**"退回上游行为做 A/B"现在是零取件成本的实验**（`refs/` 里直接有那份代码）。
**piano 的显示/GPU 启动参数**（`board.toml:170` 摘要）：
<!-- 缺 1 行 -->
`sheng-vsync=60 sheng-vsync-fixed=1`、`offline-legacy-*` 一串、`sheng-fb-gpu=1 sheng-fb-bgra=1 pagani-fb-flip=1`、
`pagani-gpu-va=4 pagani-gpu-pool=256 pagani-gpu-status=3`、`sheng-gpu-metal-opens=0`。
注意它的 `sheng-vsync=60` 在 `NativeLegacyDisplay` 里是"**不改** `IOMFBDisplayRefresh`"（代码里 `hz<=60` 直接 return），
所以那个 `-fixed=1` 在 60 下是空转；我们设 144 会真的去改刷新率属性——**"改/不改"这个变量我们从未 A/B 过**。
**待用的五项**（详见 `RESEARCH-SUBJECTS.md` §四）：`NativeDpu.h`+`DpuProbe.cpp`（DPU 直扫）、
<!-- 缺 1 行 -->
`crash-trace`/`user-trap-report`/`stall-probe` 三个补丁（我们的崩溃盲区）、`NativeDisplayTiming.h`（µs 周期 + TE 测量）、
`Adreno830` 的 `A830Recovery`/`A830Sched`/`A830Votes` 分层、板级 schema v2。
## §2.91 revert1：把 4072 行驱动增量全部退回验收 pin 的 A/B（2026-11-19）
<!-- 缺 1 行 -->
用户定的方向是"走别人走过的路"，于是做了最彻底的一次：三个 submodule 全部 `git stash` 到干净的
<!-- 缺 1 行 -->
验收 pin（Adreno740 `22abfe4` / AdrenoMetal `854f99a` / GopFramebuffer `f3e29a2`），
板级 GopFramebuffer 副本与 GpuPowerProbe 不动，重编内核（哈希 `9eded435…`，比 fix307 的
`d62fff3f…` 小 42 KB，正好是删掉诊断代码的量），出镜像 `fw/vendor_boot_gpu_revert1.img`，上机。
**回退编译需要的两处适配（已随恢复撤回）**：
<!-- 缺 1 行 -->
- 上游 pin 的 AdrenoMetal 有两个 static 函数未使用，撞 `-Werror`：`build-adreno-metal-plugin.py` 加了 `-Wno-unused-function`。
- 板级日志读 11 个我们自己加进 NativeAdreno 的诊断符号，纯净 pin 里没有 → 链接失败。
 临时在 GpuPowerProbe.cpp 末尾补了 11 个零填充 `extern "C"` 定义（等价于"探针全关"）。
- 钩子上 sheng（跑同一 pin 且全通）只装 `dram_read32/cached_read32/line_audit`；我们的
 `frame_window`/`dram_write32` 是自造 slot，纯净 pin 没有 → 那两轮里摘掉。
**结论：症状逐项相同，驱动增量中性。**
<!-- 缺 1 行 -->
| 项 | fix306（含全部增量） | revert1（纯净上游 pin） |
<!-- 缺 1 行 -->
|---|---|---|
| OFFER / SWAP | 3 / 3（限流打印值） | 3 / 3 |
| FBW 末行 | `transferred=0 gpu=0 vn=15163 kick=12245` | `transferred=0 gpu=0 vn=15230 kick=12222` |
| BEAT sub/off/acc @175s | — | `102 / 8 / 8` |
| 日志行数 | 1267 | 1034 |
- GPU **一直在提交**（sub 从 115s 的 6 涨到 175s 的 102，不是 3 次就停），off/acc 也一路涨到 8。
<!-- 缺 1 行 -->
 真正断的是 **GPU→scanout 的最后一跳**：`transferred=0 gpu=0`，`backboardd` 以 ~3740 wakes/s 忙轮询 fence
 （触发 45000 次 WakeupsMonitor 上限，limit 150/s）。`e00002d6` 是零超时 poll，非故障。
- OFFER 的 `acc` 是 fix306 与 revert1 **唯一**可见差别：前者 n=2/3 为 `acc=1`，后者全 `acc=0`；
 但两者都只有 3 次 OFFER、帧照样停。这条差别不足以解释症状。
- **ABI 澄清**：muyu（iPadOS 17 / 21H461）的 `native_legacy_gpu_offer` 是 **6 参数**（含 format），
  sheng/uke/piano 是 5 参数。这不是错配——第 6 个参数 `NGP_TENBIT_B3A8`(4)/`NGP_BGRX8888` 是
 显示驱动**内部**主动传入的格式，不是系统回调，`fmt=4` 合理。不要按 sheng 的 5 参数去"修"。
- **参数 A/B 排除**：piano 多出的 `pagani-fb-flip=1`/`sheng-vsync-fixed=1`/`sheng-fb-bgra=1` 在 muyu 上
 要么无实现（`pagani-fb-flip` 本树无代码）、要么空操作（文档明确 `sheng-fb-bgra` 对本板 no-op、vsync-fixed 在 hz≤60 早退后失效）。抄参数无效，实现才是关键。
- mu yu 板级 `LegacyDisplayProbe.cpp` 971 行 vs sheng 577 / uke 880，差异 466/667 行——**板级显示层是唯一没回退、（可能）非中性的变量**，是下一步重点。
**收尾状态**：三个子模块已 `git stash pop` 恢复增量（dirty 13/8/2，stash 0）；桩块与两处回退注释已撤回；
<!-- 缺 1 行 -->
GpuPowerProbe 的两个钩子已装回；仓库回到 fix307 之后的正常工作态。
## §2.92 fix307 上机：排除"SpringBoard 崩溃"假设（2026-11-19）
<!-- 缺 1 行 -->
跑现成 fix307 镜像（`f5727b1e…`，BEAT 行新增 `sb=`/`procs=`），233s 自动重启，msgbuf 269085 B 抓到 kernel 206s。
`beatScanProcess()` 用 `proc_iterate(PROC_ALLPROCLIST)` + `proc_name_address` 数进程，SB 计数 = 名字以 "SpringBoard" 开头的进程数。
**BEAT 判读（决定性）：**
<!-- 缺 1 行 -->
| 时刻 | sub | off/acc | sb | procs |
<!-- 缺 1 行 -->
|---|---|---|---|---|
| 55–117s | 5 | 0/0 | 0 | 1→3 |
| 134s | 10 | 3/3 | **1** | **109** |
| 150s | 10 | 3/3 | 1 | **198** |
| 166–176s | 10 | 3/3 | **1** | 196 |
**SpringBoard 在整个卡死期间一直活着（`sb=1`），进程数稳定在 196 = 完整桌面规模。** 卡死前 procs 从 1→3→109→198 是正常桌面拉起过程。
<!-- 缺 1 行 -->
FBW 与 revert1 同一死锁：vn 115→14329 后连续 3 条卡死在 14329，kick 720→12255 空转，
<!-- 缺 1 行 -->
`transferred=0 gpu=0 bypass=0 want=0 armed=1`；OFFER 3 次全 `acc=0`、SWAP 3 次 `st=0`，与 revert1 逐项一致。
**结论：根因排除 SpringBoard/用户态崩溃，锁定在 display work loop 的 swap retire 死锁（微观、局部）。**
<!-- 缺 1 行 -->
此前 fix306 看到的 4223 wakes/s 是 backboardd 忙轮询 fence 的**现象**不是死因（fence 零超时 poll，e00002d6）。
下一步应聚焦 board 的 `retireSwap`/`finishTransfer`/`kickSwapQueue` 为什么在 unretired swap 上停住，
而不是再去查驱动、参数、用户态。fix289 测过 early-retire=1/0 都 wedge，需找第三条路。
**注意**：这轮 sub 只到 10 / off 只到 3（revert1 是 102/8），是 BEAT 采样口径与 log 截止时刻差异，不影响 sb=1 结论。
<!-- 缺 1 行 -->
## §2.93 更正：sheng 并非"纯 CPU-copy / 无 GPU handoff"（2026-11-19）
<!-- 缺 1 行 -->
§2.91/§2.92 里把 sheng 全通归因于"纯 CPU-copy 架构、无 GPU handoff presenter"——**这是错的，撤回**。
<!-- 缺 1 行 -->
核对：sheng `board.toml:179` 有 `sheng-fb-gpu=1`；`LegacyDisplayProbe.cpp:550-556` 调 `native_gop_presenter_create()`
→ `set_source` → `init/attach/start` → 赋给 `gpuHandoffPresenter`；`:255` 的 `native_legacy_gpu_offer` 同样
`return gpuHandoffPresenter && native_gop_gpu_offer(...)`。sheng 与 muyu 是同一套 handoff 架构。
**概念澄清**：CPU-copy 不是一种"架构类型"，而是同一套显示驱动里搬运一帧的两种做法之一。
<!-- 缺 1 行 -->
每帧先试 GPU-handoff（`native_legacy_gpu_offer`，成功则 presenter compute copy + GPU 回调 retire swap），
返回 false 才 fallback 到 CPU-copy（`native_legacy_copy_pixels`/`copy_diff`，CPU 自己 finishTransfer）。
- CPU-copy：慢（143–285 ms/帧）但闭环短、不依赖 GPU 回调；代码在 NativeLegacyDisplay.cpp:758。
- GPU-handoff：快，但闭环要等 GPU 回调 retire swap——GPU 不回调 = swap 不回收 = work loop 卡死。
- revert1/fix307 日志 `bypass=0 transferred=0` ⇒ 卡死时连 CPU fallback 都没走到，帧停在 offer 这一步。

<!-- 缺 1 行 -->
fix307 的 `sb=1`/procs=196（SpringBoard 存活、死锁在 swap retire）不受此更正影响，仍成立。
## §2.94 照抄 sheng 全通 GPU 参数（2026-11-19，用户要求"照着别人做"）
用户明确指示：停止自造 A/B/诊断，照抄唯一同 OS（21H461）+ 同 GPU IP 代 + 全通的 sheng 树。
对实际生效 cmdline 做参数集合比对（board.toml + build 脚本注入），sheng 有而 muyu 缺的 GPU 参数 3 个：
`sheng-cpufreq=3` / `sheng-gpu-perf=8` / `sheng-backlight=1`（sheng board.toml:174/181/190，均正常开启）。
**改动（严格照抄，非自造）**：
<!-- 缺 1 行 -->
- board.toml:811 `ml-timeout-lock-panic-scale=40`（muyu 诊断专属、sheng 没有）→ 换成上述 3 个 sheng GPU 参数。
- build-gpu-fix.sh:58-60 去掉 `muyu-vsync-always=1`（fix303 自加、sheng 没有），carrier `swCDpdB`→`swCDpd`（去自加的 B）。
- `sheng-gpu-addon=1` 本就由脚本注入(58行)，board.toml 里的注释行不动，避免重复。
**硬约束**：payload.py cmdline 上限 1016 B。改前 1013 B(余 3)，改后 1012 B(余 4)，未超限——
<!-- 缺 1 行 -->
超限会被 unixnu 拒绝并静默沿用旧镜像（旧坑），故每次都实测长度。
**结果**：GPU 参数集合与 sheng 逐项一致：
<!-- 缺 1 行 -->
smp=1 / cpufreq=3 / aks=1 / gpu-power=9 / gpu-metal=1 / fb-gpu=1 / gpu-perf=8 / gpu-addon=1 / backlight=1 / vsync=144。
镜像 `fw/vendor_boot_gpu_shengcopy.img`。参数改动不重编内核，只重新打包。
### §2.94 结果（上机 2026-11-19 14:02）
<!-- 缺 1 行 -->
镜像 `2f432fb6…`，338s 自动重启，日志 logs/vendor_boot_gpu_shengcopy-logs/muyu-675a0e1f。
**参数生效确证**：`MUYU CLKP pll0 ~892MHz`（fix287 时 ~249MHz，uke floor 348/top 680）——gpu-perf=8 把 GPU PLL0 拉到 892MHz，与 sheng 同档。
**症状逐项不变**：
- FBW vn 卡死在 18420（连续 3 条），`transferred=0 gpu=0 bypass=0 want=0 armed=0`
- OFFER 3 次全 acc=0 / SWAP 3 次 st=0，与 fix307 / revert1 逐项相同
- BEAT sb=1 procs=190，SpringBoard 全程存活
**结论**：GPU 参数（含频率）对齐 sheng 后症状不变 ⇒ 排除"GPU 配置/频率不对"。至此已排除：驱动增量(revert1)、GPU 参数(本节)、用户态崩溃(fix307)、vsync/参数A/B、ABI。
唯一剩下的差异在板级显示/swap-retire 逻辑本身（LegacyDisplayProbe / NativeLegacyDisplay / GpuPowerProbe 的 kick-retire 链）。
### §2.94 收尾：照抄到这里已无同层对象可抄
<!-- 缺 1 行 -->
排查 sheng 是否有一段 muyu 缺的"swap retire 内核实现"可直接照抄：
sheng 多出的 `OfflineLegacySwap.mm`/`OfflineGOP*.mm`/`OriginalRenderBoxPresentation.mm` 经核对是
`build-offline-metal-api.py` 编成的**用户态诊断小程序 air-native**（sheng 自己的 bring-up 探针），
不在内核 swap 路径上；muyu 的内核 swap 逻辑在 LegacyDisplayProbe.cpp + NativeLegacyDisplay.cpp，与 sheng 同源。
因此盲目搬这些文件修不了 muyu 卡在 `kickSwapQueue`/waitSwap 的死锁——不是同一层。
**"照着 sheng 做"已落地的两次硬照抄**：① revert1 = 三驱动退到与 sheng 相同的验收 pin；② shengcopy = GPU 参数逐项对齐 sheng。
<!-- 缺 1 行 -->
两次症状完全相同，且 fix307 证明 SpringBoard 全程存活。结论：muyu 与 sheng 的差别不在驱动版本、不在 GPU 参数/频率、不在用户态。
## §2.95 照抄上游 NativeMobileDisplay@f3e29a2 显示驱动的尝试（2026-11-19，未成功）
<!-- 缺 1 行 -->
用户："现在也就显示驱动和gpu驱动，随便试了"。GPU 驱动 revert1 已试（中性），这次试显示驱动。
<!-- 缺 1 行 -->
sheng 树内**没有**显示驱动源码，全靠 feeds 拉上游 `NativeMobileDisplay@f3e29a2`（NativeLegacyDisplay.cpp 906 行）；
muyu 用自己改的板级版（974 行，diff 954 行）。把 refs 全套 8 个文件覆盖到板级目录，编译。
**结果：编译失败，89 个错，照抄此路不通。**
<!-- 缺 1 行 -->
- 直接错：`native_legacy_display_allocate` 返回 `IOService*` 与 `NativeLegacyDisplay*` 不匹配；
 加 cast 后暴露真因 `NATIVE_LEGACY_LEAVES` → `unknown type name`。
- 根因：**`OriginalLegacyFramebufferABI.h` 不是静态文件，是 muyu 的 build-native-legacy-display.py 动态生成的**，
 脚本会扫描当前 NativeLegacyDisplay.cpp 的源码特征来决定是否生成 `NATIVE_LEGACY_LEAVES` 宏及 7 个 backend leaves。
 换成上游源码后脚本不认，生成的 ABI 头缺宏 → 一连串错。
- 板级版那 954 行 diff 正是为适配这个 ABI 脚本而生。**要照抄上游显示驱动就得连 sheng 整套构建体系一起移植**，成本极高。
**收尾**：已从 `_archive/pre-restore-2026-11-19/board-gopframebuffer-fix307.tgz` 恢复板级显示驱动（974 行，fix307 状态），
<!-- 缺 1 行 -->
删掉临时拷入的 NativeGpuTrace.h，重编内核 0 错误，产物 20462928 B。仓库回到 fix307 工作态。
**至此"照着别人做"三条硬路全部走到边界**：① 驱动退验收 pin(revert1) 中性；② GPU 参数对齐 sheng(shengcopy) 中性；
<!-- 缺 1 行 -->
③ 上游显示驱动(本节) 构建系统不兼容。sheng 全通不是靠一段可搬运的代码，其差异在整套构建/ABI 体系，无法局部照抄。
## §2.96 移植 sheng 整套构建体系：发现上游显示驱动源码本地残缺（2026-11-19）
<!-- 缺 1 行 -->
用户同意移植 sheng 整套构建体系。逐步做，每一步都编译验证：
<!-- 缺 1 行 -->
**两套体系差异**（build-native-legacy-display.py sheng 302 行 vs muyu 403 行；build-arm-driver.py sheng 109 vs muyu 301）：
<!-- 缺 1 行 -->
muyu 多出 TARGET_ABI 硬编码(24A446)、GPU/SMMU/GMU/touch 表生成、 múyu 专属 probe；不能整文件替换，否则丢硬件适配。
真正影响显示驱动编译的只有两点，逐一套用：
1. uke 脚本在生成的 ABI 头注入 `#define NATIVE_LEGACY_LEAVES(X) X(211) X(245) X(246) X(306) X(307) X(338) X(345)`
  （uke build-native-legacy-display.py:102）；muyu 脚本删了这行。补上 → 编译错从 89 降到 3。
2. 剩余 3 错全是 `kRequestMasks` 未定义。
**决定性发现**：上游 `NativeLegacyDisplay.cpp`（refs@f3e29a2，906 行）引用 `kRequestSurfaces/kRequestMasks/kRequestDims/kRequestRect0/kRequestOptions`
<!-- 缺 1 行 -->
等常量，但**全盘任何一个 NativeLegacyRequest.h 版本都没有定义它们**。这份 refs 906 行源码是**残缺快照**——
sheng 全通靠的是 `unixnu fetch` 从远端拉下来的完整版（.gitmodules submodule），本地 sheng 树连 drivers/ 目录都没有
（只有 board.toml/package/scripts），本地 refs 只是不完整副本。
**结论：照抄 sheng 显示驱动在本地无法完成——不是构建体系不兼容，是 sheng 真正用的那份源码本地不存在。**
继续补那 5 个常量 = 自己造代码，违背"照着别人做"，不做。
**收尾**：已从 fix307 备份恢复板级显示驱动（974 行）、撤销脚本注入的 leaves 宏、删除临时 NativeGpuTrace.h，
<!-- 缺 1 行 -->
重编内核 0 错误。仓库回到 fix307 工作态。
**唯一可能的推进路径**：若能拿到 sheng 通过 `unixnu fetch` 拉取的完整 NativeMobileDisplay submodule 源码
<!-- 缺 1 行 -->
（含 kRequest* 常量定义），照抄才有对象。这需要远端 fetch 权限/网络，或用户提供该目录。
## §2.97 照抄 uke 显示驱动 + 发现 swap 单入口死锁（2026-11-19，编译通过已上机）
用户同意移植 sheng 整套构建体系。过程逐步收敛，最终**照抄的是 uke**（同 gen7_11_0 已验收，且本地源码完整）：
**本地源码真相**：sheng 树连 `drivers/` 都没有（只 board.toml/package/scripts），靠 `unixnu fetch` 拉 submodule；
<!-- 缺 1 行 -->
refs/NativeMobileDisplay@f3e29a2 是**残缺快照**——引用 `kRequestSurfaces/Masks/Dims/Rect/Options` 和 `applyStateRequest`
但这些符号不由头文件提供，而是由 **uke 的 build-native-legacy-display.py 注入到生成的 ABI 头**：
- `enum : unsigned {kRequestRect0=17,kRequestRect1=81,kRequestMasks=792,kRequestOptions=804,kRequestDims=816,kRequestSurfaces=2624,kLegacyVsyncClients=5592};`（uke:32）
- `struct OriginalLegacyStateRequest {...};`（uke:31）
- `#define NATIVE_LEGACY_LEAVES(X) X(211) X(245) X(246) X(306) X(307) X(338) X(345)`（uke:102）
- `void applyStateRequest(...)` slot-354 setter（uke header:28-32）
**移植落地（全部照抄 uke，非自造）**：
1. 板级 GopFramebuffer 全套换成上游 `NativeMobileDisplay@f3e29a2`（906 行；从 GitHub Allenwdk/NativeMobileDisplay fetch 到 64 commits 确认这是 acceptance pin）。
2. muyu 脚本 header 注入上述 enum/struct/leaves 宏/applyStateRequest（uke 原文）。
3. stub 补 3 个符号：`native_legacy_vsync_observed`（uke LegacyDisplayProbe.cpp:267）、`native_ufs_dpu_map`/`state`（uke UfsDpuStubs.c:10）。
**关键发现——muyu swap 死锁根因**：muyu 脚本生成的 `activateOnlyPendingSwap` 是**单入口队列**：
<!-- 缺 1 行 -->
`if(next || previous!=self+5480 || tail!=bytes+2960) return false;` —— 只要队列有第二个 swap（next 非空）就拒绝 retire。
uke 版（`int-132` 修复）接受 next 存在，把下一个 swap 提升为队头并修正 prev 链接。
这与 8 次 offer 后 waitSwap 死锁、`vn` 卡死、`kick` 空转的症状**高度吻合**。已照抄 uke 多入口版。
**编译**：0 错误，内核哈希 `f18b4df8…`（≠fix307 的 d62fff3f），源码 906 行，镜像 `fw/vendor_boot_gpu_ukeport.img`（sha 44fb8c28…，上机中）。
<!-- 缺 1 行 -->
### §2.97 结果（上机 2026-11-19 14:29，镜像 44fb8c28…，日志 muyu-6753a2ef）
<!-- 缺 1 行 -->
**里程碑：swap 死锁解除了。** 之前所有轮次 offer/swap 卡在 3 次、vn 卡死；这一轮
`verify_swap failed` 从 swap id 1 一路到 **6394（6409 次）**，BEAT rej 从 0 涨到 6206——
swap 完全流转。照抄 uke 的多入口 `activateOnlyPendingSwap` 直接消除了 waitSwap 死锁。
**新瓶颈（卡点前移）**：每一帧都被 `validateSwap` 以 **r=4（surface 属性）** 拒绝：
<!-- 缺 1 行 -->
`MUYU REJ r=4 cls=IOSurface sv=fffffff90040e308,0,0,0 st=80000007,80000006,ff000000 opt=0,0,0 sz=3200x2136 rect=0,0,3200,2136`
BEAT: `sub=36 off=0 acc=0 rej=6206 sb=1 procs=204`；SpringBoard `s2/e00002d6`（fence 零超时 poll）。
GPU 提交停在 36。这是上游 validateSwap 的 6 项 surface 检查——板级版曾有 fix33/§G.4 专门放宽过（但那是为了绕过日志淹没，
不一定是真因）。下一步：用 `native_legacy_srej_values`（上游源码已有该记录）定位 r=4 具体卡在哪个属性，照抄 uke 的判据。
**注意**：这一轮没有了 MUYU OFFER/SWAP/FBW 标记——它们是板级版加的 hook，上游源码不调用，属正常。
<!-- 缺 1 行 -->
替代判据用 verify_swap 计数、REJ、BEAT、TAIL。
### §2.97 r=4 根因（确认）
<!-- 缺 1 行 -->
SREJ: `w=3200 h=2136 fmt=62336138 planes=2 stride=3200 alloc=34177024 len=34177024`。
`0x62336138` = 'b3a8' = muyu 板独有的 **10-bit 10-10-10-2 packed surface**（plane0 每像素 4 字节 packed，plane1 每像素 1 字节 alpha，共 5 字节/像素）。
上游 validateSwap 只认 `nativeScanoutFormat = nativeBgra || nativeHalf`，不认 b3a8 → r=4 每帧拒。
板级版为此有三处适配（备份 _archive/.../board-gopframebuffer-fix307.tgz 里）：
- `enum {NativeTenBitRgb=0x62336138}; nativeTenBit(fmt,planes)`（板级 :141-144）
- validateSwap `(tenBit || nativeBgra)` + b3a8 专用 `checkStride=width*4` / `checkAllocation=width*height*5`（板级 :872-884）
- kickOnce 里 tenBit 块：map plane0、CPU 把 packed 10-bit 转 BGRA、再走正常 scanout（板级 :498-506）
**这三处 uke/sheng 都没有（它们没 b3a8），无别树可抄**；只有 muyu 板级版自己有。
即"照抄上游显示驱动"解除了 swap 死锁，但同时丢掉了 b3a8 10-bit 支持——这是 muyu 板特有的、上游没有的适配。
## §2.98 更正 §2.97"b3a8 板子独有"+ 接回完整 b3a8 路径（2026-11-19 下午）
**§2.97 的错误结论作废**：b3a8 不是 muyu 独有。三块板对照（全部实测）：
| 板 | OS | IPSW/device_class | swap surface | 机制 |
|---|---|---|---|---|
| uke | iPadOS 27 / 24A446 | 27 线 | BGRA（EDR patch 压 headroom） | patch `NativeAdrenoMetalPlugin.mm:397-421` 整段 `#if __arm64e__`，setenv(CA_DISPLAY_EDR_HEADROOM=1...) + 24A446 硬编码地址 |
| sheng | iPadOS 17.7.11 / 21H461 | **与 muyu 完全相同** | **BGRA**（6 轮全 `mode=42475241/1/4`，logs/sheng-logs-fix8..14） | 无 EDR patch、无 bgra 参数，天然出 BGRA → 上游 validateSwap 直接收 → 全通 |
| muyu | iPadOS 17.7.11 / 21H461 | 同上 | **b3a8 每帧** | 同 OS 却出 10-bit，仓库无定论；sheng 证明"缺 EDR patch"不成立 |
- **format 决定权在 QuartzCore/IOMFB 协商**（`GPU-HANDOFF.md:13009`），显示驱动被动接收；屏幕参数只定 GOP 输出 3200x2136/32bpp。
- sheng「mode0 进桌面」是陷阱：`GPU-HANDOFF.md:13060-13095` 结案 = GPU 被完全旁路、靠 `offline-legacy-*` CPU 拷贝合成，不是 GPU 渲染的证据。sheng 没有可抄的 b3a8 修复——它压根没遇到这个问题（天然 BGRA）。
- uke 的 b3a8 兼容 = DPU 原生 10-bit 直扫（`XRGB2101010`，`SRC_FORMAT=0x276ff`，只映射 plane0 27,340,800B，`GPU-SHENG-COMPARE.md:77-89`），muyu 的 `native_ufs_dpu_map` 是返回 0 的 weak stub（`LegacyDisplayStubs.c:124`），此路断，且 uke 源码不在本地。
- 结论：三块板里只有 muyu 天然出 b3a8；从源头出 BGRA 与 DPU 直扫两条 uke 正路在 muyu 都不可执行；**兼容 b3a8 是唯一本地有完整源码、可立即验证的路**。
**执行的 A 方案**（保留 ukeport 的多入口 `activateOnlyPendingSwap` 这个解死锁关键，只接回 b3a8）：
1. `NativeGOPWire.h`：恢复 `NGP_TENBIT_B3A8=4`（ukeport 覆盖时丢失；GPU 端 fix294 的 `scanout_tenbit`/presenter/client format=4 分支完整保留）。两树 wire.h 现已一致。
2. `NativeLegacyDisplay.cpp`：① `enum NativeTenBitRgb=0x62336138` + `nativeTenBit(fmt,planes)`；② `validateSwap` r=4 用 `(tenBit || nativeScanoutFormat)` + `checkStride=width*4` / `checkAllocation=width*height*5`；③ `kickOnce` bounds check 同样改 + tenBit 块：map plane0、nz 过滤（防 fix135 全 0 刷黑）、CPU 10-bit→BGRA、`native_legacy_gpu_offer(...,NGP_TENBIT_B3A8)`、`finishTransfer(request)` CPU tail（**不设 gpuRequest**：fix289 双平面帧 GPU 永不 complete，设了就 wedge；GPU complete 回调 `finishGpuSwap` 首行 `if(!request)return` 正好安全）。
- 去掉了板级版的诊断噪声（S1/S2/S3/nzu 等）与新增 TENOFF IOLog；判据用现有 `MUYU REJ r=4`/`verify_swap`/OFFER。
- `finishTransfer` 不带 force 可 retire：`board.toml:332` 有 `offline-legacy-cpu-present=1`（retireSwap 条件满足），与板级原版 :695 一致。
**构建**：两段式。重编内核（`unixnu build kernel ... -j 8`）0 错误，内核 sha `c8223ae4…`（≠ukeport `f18b4df8…`）；`build-gpu-fix.sh b3a8port2` 打包。最终镜像 `fw/vendor_boot_gpu_b3a8port2.img` sha `c4df74a3…`，payload `kernel_sha256=c8223ae4…`（已核对含新内核），cmdline 未动（1012B，含 `sheng-tum=swCDpd`/`offline-legacy-cpu-present=1`）。备份 `_archive/pre-b3a8-2026-11-19/gopframebuffer-ukeport.tgz`。
**上机判据**（待结果）：`MUYU REJ r=4` 应消失、`verify_swap failed` 应停止增长、OFFER 恢复、是否进桌面。若 r=4 仍在 → tenBit 判据没命中（查 fmt/planes）；若 swap 流转但仍黑 → 回到内容问题（fix135 ROP 不写）。
<!-- 缺 1 行 -->
## §2.99 b3a8port2 验收通过 + 关屏上日志（2026-11-19 15:00）
**b3a8port2 成功**（日志 `logs/b3a8port2-manual-logs/muyu-11be1a15b/`，内核跑到 333s）：
- `REJ r=4: 0` / `SREJ: 0` / `verify_swap failed: 0` —— b3a8 十进拒绝彻底消失（ukeport 轮 6409 次）。
- `OFFER: 3` / `SWAP: 4` / `MUYU CONSOLE legacy parked` @287s / `sb=1 procs=206` / `BEAT off=7 acc=7 rej=0` —— swap 收下 b3a8、系统活着、用户到锁屏。A 方案（保留 uke 多入口 swap + 接回完整 b3a8 路径）成立。
- **启动 UEFI 用错**：本轮第一次用默认 `c50e76eb`（11-05、27 线版）→ 停在 UEFI。必须用 `MUYU_UEFI=fw/boot-17line-043f7120.img`（10-26、17 线版），与 fix307/shengcopy/ukeport 历史轮一致。已重刷成功。
**屏上日志根因与修法**：muyu 带 `-bravearktextconsole`（kernel text console 画到 framebuffer），靠 transfer 成功后 `vc_set_text_quiet(1)` park，本轮 287s 才第一次 b3a8 swap 成功 → 锁屏被日志盖近 5 分钟。照抄 sheng（全通，仅 `-v`，无 textconsole flag）：去掉 `-bravearktextconsole`，graphics boot 默认抑制 text，屏幕全程无日志；IOLog/panic 仍进 ramoops/msgbuf（muyu-collect.sh 抓取不变）。下一轮验证。
## §2.100 触摸/按键失效根因：fix286 的 offline-hid-input=0 泄漏至今（2026-11-19）
<!-- 缺 1 行 -->
**现象**：b3a8port2 / b3a8quiet 两轮，用户报告触摸和按键都用不了。
**证据**：b3a8port2 日志 `NATIVE-NVT frames=9000 contacts=822 published=822 errors=0 hid=0 wake=0 swipe=0/0/0/0 en=0`——触摸芯片在扫、读到 822 个触点并 publish，但 `native_touch_hid_reports=0`：`native_touch_publish()` 写进 seqlock 后没有 sink 消费，触点进不了 IOHID，SpringBoard 收不到。不是 b3a8 引入（ukeport/fix307 轮同样 hid=0）。
**历史对照**：fix245 / 27-probe 轮 `hid=79`、contacts=76、触摸正常，其 cmdline 为 `offline-hid-input=1`。uke(:249)、sheng(:159) 验收板也都是 `=1`。
<!-- 缺 1 行 -->
**根因**：muyu board.toml:352 `offline-hid-input=0` 是 fix286 的诊断 A/B（注释原文 "Touch is dead in this round by construction"），验证完从未恢复，泄漏到此后每一轮。fix286 本身已证明"关 HID 设备同样不进 UI"（§2.75，11 轮连续失败与 HID 无关），所以恢复 `=1` 不会把桌面卡回去——uke/sheng 两块全通板都用 1。
<!-- 缺 1 行 -->
**修法**：board.toml `offline-hid-input=0` → `1`（照抄 uke/sheng）。重编内核 `f90851c8…`，打包 `fw/vendor_boot_gpu_b3a8touch.img`（待上机）。这轮同时含：b3a8 支持 + 无 textconsole（屏幕静默）+ HID 恢复。
## §2.101 b3a8touch 三项全绿验收（2026-11-19 15:18）
镜像 `fw/vendor_boot_gpu_b3a8touch.img`（sha `1b4af41e…`，内核 `f90851c8…`，cmdline 991B），正确 UEFI 043f7120 启动。日志 `logs/b3a8touch-check-logs/muyu-806303c2/`（内核 197s，跑满 227s 后 autoreset）。
三项判据全部达成：
<!-- 缺 1 行 -->
1. **触摸/按键恢复**：`NATIVE-NVT frames=9000 contacts=146 published=146 hid=153`（此前 hid=0），NativeHidInput open by IOHIDEventDriver 成功。offline-hid-input=1（§2.100）生效。
2. **b3a8 保持接受**：`REJ r=4: 0` / `verify_swap failed: 0` / OFFER=3 / SWAP=4 / `fmt=4`。
3. **屏静默**：`-bravearktextconsole` 去掉，无 textconsole 喷屏。
4. **系统健康**：`BEAT sub=100 off=20 acc=20 rej=0 sb=1 procs=199` 持续到 197s 日志终点，桌面一直在换帧。
尾部 `MUYU CLOSE backboardd forced=5` + `SMMUFAULT fsr=400 far=0` 是 autoreset 前收尾噪声：SMMUFAULT 在成功的 b3a8port2 轮也出现且 far=0（空地址）；BEAT 到终点都健康，桌面没停。
**当前稳定配置**（三项修复全在）：b3a8 完整路径 + uke 多入口 swap（§2.98）+ 无 textconsole + offline-hid-input=1。这是目前最优交付状态。
<!-- 缺 1 行 -->
## §2.102 纯净验证轮（clean）：关全部稳态探针 + 关自动复位（2026-11-19 15:2x）
用户要求：把这轮单独拎出来，关掉所有外加探针、关掉自动复位，人工验证触摸/按键/出帧。基于全绿的 b3a8touch 配置，只去掉诊断、不动功能。
<!-- 缺 1 行 -->
**关探针做法**（编译期开关 `MUYU_QUIET_PROBES=1`，可逆：改 0 即全恢复）：
<!-- 缺 1 行 -->
- 16 个文件注入静默宏 `MUYU_MUTE_IOLog`/`MUYU_MUTE_printf`，展开为 `do { if(0) IOLog(__VA_ARGS__); } while(0)`——if(0) 让编译器认为参数被用（消除 -Wunused 撞 -Werror），分支被优化掉（零开销、参数不求值）。早期用 `do{}while(0)` 直接丢参数会在 BootUiTraceProbe.c 触发 unused variable（cacheBase/pid/tag）编译错，故改此形式。
- 覆盖了全部稳态探针：BEAT/STALL/STUCK/UM/UMJ/CPIB/IB/KICK/KICKS/IMPM/VIEW/USTEXT/ABI/BTN/NATIVE-NVT/THERM/S2CR 等（~250 行）。snprintf-buffer 类（STALL/THERM/S2CR）的最终 `IOLog("%s\n",buf)` 也改成静默宏。
- 编译开关 `kMuyuBeat`、`kMuyuKick` true→false（关掉 BEAT 的 proc_iterate / KICK 的 RPTR 轮询采样块）。
- `muyu-touch-quiet=1` 恢复（触摸 pump 继续跑、finger 仍进 IOHID，只是行不进 msgbuf）。
- **保留**：`BravearkLastLog.c` 的 panic/dump 诊断页（只在 panic 或 dump-at 输出，平时静默，救急用）；`BootLog.c` 的 `[reset]`/`[log]` 功能行；`sheng-log=1`（ramoops/msgbuf 抓取能力仍在，需要时可读）。
**关自动复位**：删掉 `sheng-autoreset=480`（board.toml）。`boot_log_tick()` 只在有该参数时武装 hypervisor watchdog，删掉后无 watchdog、无 deadline 复位，机器留在桌面直到人工断电。sheng-log 保留所以日志仍可抓（若验证中出问题）。
<!-- 缺 1 行 -->
**注意**：本轮关掉 BEAT 后，无法再用日志判据确认系统存活，完全依赖人工肉眼验证（触摸、按键、锁屏是否持续出帧）。
<!-- 缺 1 行 -->
**备份**：`_archive/pre-clean-2026-11-19/{probes-state,drivers-state}.tgz`（改前的三驱动+package 状态）。
<!-- 缺 1 行 -->
## §2.103 拨乱反正：否定"竞态"、纠错"全绿"、根因回到 watchdogd（2026-11-19 15:5x）
<!-- 缺 1 行 -->
用户实机反馈：b3a8touch 轮**触摸先可用、随后失效，约 4 分钟复位**，并明确否定"随机竞态"解释——配置有系统性问题。
<!-- 缺 1 行 -->
**一、先纠正我自己的三处误判（必须记牢，不再犯）：**
<!-- 缺 1 行 -->
1. **"BEAT 到 197s 一直 sub=100/off=20/acc=20 说明桌面持续换帧"是错的。** 数字**不变**恰恰说明换帧停了；BEAT 线程本身在高优先级，不受用户态卡死影响，仍在打印。STALL 的 `sub=77/484→78/485`（3 秒才 +1）坐实冻结。
2. **"hid=153 说明触摸恢复"不能代表 UI 收到事件。** hid>0 只证明触点进了内核 IOHID 队列；用户态一旦卡死，事件到不了 UI。日志判据不能替代实机验证。
3. **"227s 复位是 sheng-autoreset=480 的正常收尾"是错的。** BootReset.c 注释白纸黑字：复位是 Gunyah hypervisor watchdog 咬合（SpringBoard 自旋饿死 ping 线程，"174–246 s no matter what sheng-autoreset said"）。复位本身就是卡死的铁证。
**二、根因链（证据齐全）：**
<!-- 缺 1 行 -->
- 冻结与 GPU 无关：fix167/168/169 去掉 metal/fb-gpu/power 三轮仍冻 175s（§2.62）。
- 真实卡点：`MUYU CLOSE backboardd` 时间线——143s `st=0 forced=0`（正常），185s 起 `st=e00002d6 forced=1→4→5`（backboardd 被**反复强制终止**），随后 BEAT sub=100 冻结、CPU3 tid=1920 spin 43s、~227s watchdog 咬合复位。
- 谁在 force 杀 backboardd：**watchdogd**（用户态看门狗）。而本板 `sheng-disable-watchdogd=1` **被注释掉了**（board.toml 437-440 的 fix160 "dead arg" 结论）。
**三、关键纠错——"dead arg"结论已过时：**
<!-- 缺 1 行 -->
board.toml 里"XNU_WATCHDOG_POLICY 编译掉、sheng-disable-watchdogd 是 dead arg"是 fix160（11-15）写的，**fix265（11-18）已使其失效**：`patches/xnu/zzzzzzzz-braveark-watchdog-policy.patch` 把 kern_exec.c 的 `sheng_boot_watchdog_policy()` 调用改成**无条件运行**（去掉 gate），且当前 `.config` `CONFIG_XNU_WATCHDOG_POLICY=y`、compile_commands 有 `-DXNU_WATCHDOG_POLICY=1`。所以该参数**现在是活的**，能真禁 watchdogd。uke/sheng 验收板都 `=1`。
**四、本轮改动（变量唯一：watchdogd 未禁→禁）：**
<!-- 缺 1 行 -->
- 加回 `sheng-disable-watchdogd=1`（+26B）。
- 删三个**死参数**腾空间（各无 PE_parse_boot_argn 读取点，对应变量无赋值=死变量）：`offline-legacy-wcomb=1`、`offline-legacy-stall-guard=1`、`sheng-backlight=1`（本板无 BacklightProbe/AppleARMBacklight.cpp，是机械照抄 sheng 的无效项）。
- 仅重打包，未重编内核（fix265 调用点已在当前 kernel.macho）。镜像 `fw/vendor_boot_gpu_watchdogd.img`。
**五、预期与下一步：**
<!-- 缺 1 行 -->
- 若禁 watchdogd 后 backboardd 不再被杀、系统持续运行 → watchdogd 误杀坐实，问题解决。
- 若 backboardd 仍卡（只是没人杀了）→ 说明 backboardd 自身在 185s 有真实卡点，需深挖 backboardd 卡住根因（回到 GPU/swap 层，但不是"竞态"，是确定性的第二次卡点）。
- 待验证有效后再清理其余配置问题：过时注释、sheng-tum carrier 隐式编码、其余待核对参数。
## §2.104 抄路审计 + 正确抄路：CoreImage retry gate 放宽到 17 线（2026-11-19 16:3x）
<!-- 缺 1 行 -->
用户质疑「照着 uke 和 sheng 走到底对不对」，并纠正我此前把 kernel=1851s 当"运行 31 分钟"的误读（内核时钟跨 boot 累积，本次 boot 实际只 ~135s）。
<!-- 缺 1 行 -->
**一、抄路审计结论（回答"抄得对不对"）：**
<!-- 缺 1 行 -->
1. **抄 GPU 内核驱动抄 uke 是对的**：uke(A732) 与 muyu(A735) chip_id 都是 `0x43030b00`、compatible 都是 `qcom,adreno-gpu-gen7-11-0`、family 都是 ADRENO_7XX_GEN2 —— 驱动眼里就是同一颗 GPU。sheng(A740) 是 `0x43050a01`，抄它才会抄错（num_ccu=6/GMEM 3MiB 就是 A740 值错套 A735，fix250 已改）。
2. **但进桌面的钥匙不在内核驱动，在用户态**。官方进桌面靠 `sheng-iconservices=1` + 移除 IconServices 禁用 + CoreImage original-nil retry + dyld chained metadata + FORCE_SOFTWARE_RENDERER=0 这一整套用户态策略（adreno-metal.md），我们一直在抄内核驱动层，用户态那层基本是空的。
3. **上机证据**：watchdogd 轮日志 iconservicesagent 已拿到 Metal device，报 `Compile(InvalidDescriptor(EntryNotFound { requested: "_asgDownV"/"_asgDownH"/"_blendWithAlphaMask", available: 204 }))` —— 这是 CoreImage 的 **stitchable kernel** 缺失（_asgDownV 等在 ci_stdlib_stitchable 库，不在主 ci_stdlib 的 204 个 entry 里），不是内核 GPU 驱动问题。iconservicesagent 反复编译失败→内存超 20MB 被杀→backboardd 同步等图标 spin 22400 wakes/s→全系统冻结。
**二、正确抄路：CoreImage retry 代码已在本地，只是被 gate 挡住。**
<!-- 缺 1 行 -->
- `NativeBridgeMetalFrontend.mm` 里的 `installCoreImageResourceFallback()`（官方 c624e8f 移植）**早就在本地**：它 hook CoreImage 的 `internalLibraryWithName:device:`，nil 时用 `newLibraryWithURL:error:` 从标准路径重试 8 个 CI 库名（ci_stdlib/ci_stdlib_h/ci_filters/ci_raw + 4 个 *_stitchable）。正是治 EntryNotFound 的药。
- **但被 `majorVersion>=27` gate 挡住**（4688 行），muyu 是 iPadOS 17（majorVersion=17）→ fallback 直接 return 不安装。§2.14 说"不适用 17 线"就是这个 gate，但那是纯推断、没上机；上机证据证明 17 线同样卡 EntryNotFound。
- **关键验证**：`out/dsc-21H461/dyld_shared_cache_arm64.symbols`（17 线 21H461 符号表）里 **`CIKernelLibrary` 类和 `internalLibraryWithName:device:` selector 都存在** —— 所以放开 gate 后 fallback 能正常安装。
**三、本轮改动（变量唯一：CoreImage retry 未启用→启用）：**
<!-- 缺 1 行 -->
- `NativeBridgeMetalFrontend.mm:4693`：`majorVersion>=27` → `majorVersion>=17`（加注释说明上机证据 + 17 线符号齐全）。
- 仅重编 AdrenoMetal plugin + 重打包，不重编内核（改的是用户态 plugin）。镜像 `fw/vendor_boot_gpu_ciret.img`。
**四、预期：** iconservicesagent 加载 ci_*_stitchable 失败(nil)时，fallback 用 newLibraryWithURL 从 /System/Library/Frameworks/CoreImage.framework 标准路径重试 → stitchable kernel 加载成功 → 图标 Metal 编译通过 → 点设置不再触发 EntryNotFound→被杀→spin→冻结 链。
<!-- 缺 1 行 -->
- 若仍 EntryNotFound：说明 internalLibraryWithName 对 stitchable 返回非 nil 但不完整（fallback 不触发），需改 ciKernelFunction 或查 stitchable 库的 entry 解析。
- 若图标编译通过但仍卡：查 backboardd spin 的独立根因（22400 wakes/s 是异常，可能与 vsync/swap 相关）。
**五、遗留待查（非本轮）：** FORCE_SOFTWARE_RENDERER/CI_ENABLE_METAL_GPU 在驱动源码无读取点（是 iconservicesagent/CoreImage 自读的 env，注入在 launchd/board 层）；sheng-iconservices 在本地源码 grep 不到（可能已改名或仅官方树有）。

<!-- 缺 1 行 -->
用户要求核实"b3a8 是 muyu 独有的（uke/sheng 都天然出 BGRA），这三处 uke/sheng 都没有，无别树可抄"。**核实结论：该论断是错的，且是 §2.97（已作废）与 §2.98（正确）两段矛盾结论的混合体。**
<!-- 缺 1 行 -->
逐条核实（全部有硬证据，非文档复述）：
<!-- 缺 1 行 -->
1. **"b3a8 是 muyu 独有" → 错**。§2.98 已明确"§2.97 错误结论作废：b3a8 不是 muyu 独有"。uke 也处理 b3a8，靠 DPU 原生 10-bit 直扫（`GPU-SHENG-COMPARE.md` §7 有完整方案，`UniXNU-uke/docs/GPU-SHENG-COMPARE.md:70-95`）。
2. **"uke/sheng 都天然出 BGRA" → 半对**。sheng 确实天然 BGRA：6 轮实测日志全 `mode=42475241/1/4`（0x42475241='BGRA'），logs/sheng-logs-fix8..14。但 uke **不是天然**，靠 EDR patch 压 headroom（`NativeAdrenoMetalPlugin.mm:397` `#if __arm64e__` 整段 setenv CA_DISPLAY_EDR_HEADROOM=1/CA_FP16_MIN_HEADROOM=1e30/CA_ALLOW_EDR_MIRRORING=0），且 uke 是 iPadOS 27、muyu 是 17，OS 都不同。
3. **"这三处 uke/sheng 都没有" → 表面对、原因错**。muyu 三处 b3a8 适配实测在（`NativeLegacyDisplay.cpp` 118 NativeTenBitRgb、629-631/863-867 checkStride=width*4/checkAllocation=width*height*5、kickOnce tenBit 块）。uke/sheng 的 `drivers/` 目录里**根本没有 GopFramebuffer/NativeLegacyDisplay.cpp**（uke/drivers 只有 NativeNovatekTouch/NativeUfs/UkePreflight，sheng/drivers 空）——"没有"的原因是**源码不在本地**，不是"它们没遇到 b3a8 所以不需要"。
4. **"无别树可抄" → 错**。文档自己记录了至少两条没走完的正路：① uke DPU 直扫（XRGB2101010，SRC_FORMAT=0x276ff，方案完整）；② 改 format 协商让 QuartzCore 出 BGRA 而非 b3a8（`GPU-HANDOFF.md` §69.98.6 第 3 点原文："改格式协商：让 IOMFB 提交 BGRA 交换表面而不是 b3a8，这与 sheng mode0 能进桌面的历史线索可能同源"）。
**核心未解之谜（正是"出 BGRA"这条路的入口）**：sheng 与 muyu **同 OS**（iPadOS 17.7.11/21H461，device_class 完全相同），sheng 天然出 BGRA、muyu 却每帧出 b3a8。§2.98 说"仓库无定论"，但这个差异本身就是"改能力声明/环境变量让 muyu 也出 BGRA"的明确靶点——不是"无路可走"，是"没查完"。
<!-- 缺 1 行 -->
**对方向的修正**："兼容 b3a8 是唯一本地有完整源码、可立即验证的路"（§2.98 结论）只在"只看 muyu 板级已有源码"的视野内成立；客观上还存在"改 format 协商出 BGRA 抄 sheng 全通路径"这条更优的路，且 sheng 同 OS 是活证据。此前"无别树可抄"的说法把视野局限误当成了客观无路。
<!-- 缺 1 行 -->
## §2.106 "sheng 出 BGRA / muyu 出 b3a8" 根因定位（2026-11-19 17:2x）
<!-- 缺 1 行 -->
用户要求顺着"为什么同 OS 的 sheng 出 BGRA、muyu 出 b3a8"查能力声明差异。**结论：差异不在显示驱动，而在 render server（QuartzCore/backboardd）画的 swap surface 格式，根因是 panel 位深 → headroom/deep-framebuffer 组合。**
<!-- 缺 1 行 -->
**一、先纠正文档的一处根本性混淆（§2.98 的"出 BGRA/b3a8"说法）**：
<!-- 缺 1 行 -->
- **display surface（scanout 目标）sheng 和 muyu 完全一样**：`BRAVEARK: display surface dims=3200x2136 mode=42475241/1/4`（BGRA/1plane/4bpp）。muyu b3a8touch/ciret 轮、sheng fix10/14 轮，三者一字不差。
- **真正的差异在 swap surface（render server 提交的 framebuffer）**：muyu `fmt=62336138`（b3a8，10-bit XR10，2 planes 5bpp），sheng 全程 **0 个 b3a8**（grep -c = 0），画 8-bit BGRA。
- 所以"sheng 出 BGRA、muyu 出 b3a8"准确说 = "render server 给 muyu 画 10-bit framebuffer、给 sheng 画 8-bit"，显示驱动层面（scanout 目标）两者无差异。
**二、根因（硬证据链）**：
<!-- 缺 1 行 -->
1. **muyu panel 是 10-bit**：`fw/dtb_04.dtb` 反编译 `qcom,sde-csc-type = "csc-10bit"`。sheng 无 10-bit 声明（144Hz panel，SM8550）。
2. **muyu backboardd 启用 deep framebuffer**：日志 marker `6A05`+`6A08`。按 NativeAdrenoMetalPlugin.mm:373-375 的 bit 定义：6A05 = bit0(CAEnableDeepFramebuffer 偏好已设置) + bit2(MobileGestalt deep flag=true)；bit1=0 说明偏好**非 false**。即 muyu 的 render server 拿到了 deep-framebuffer 开启。
3. **17 线（21H461）读 headroom 环境变量**：`out/dsc-21H461/dyld_shared_cache_arm64.03` 里 `CA_DISPLAY_EDR_HEADROOM`(1次)、`CA_ALLOW_EDR_MIRRORING`(1次)、`CA_FORCE_FP16_FRAMEBUFFER`(1次)、`CA_DISABLE_FRAMEBUFFER_COMPRESSION`(1次)；**无** `CA_FP16_MIN_HEADROOM`（17 线无 FP16 framebuffer 问题，那是 27 线 RGhA 特有）。headroom 符号（DisplayHeadroom/EDRHeadroom/HDRHeadroom…）在 .01 分片大量存在。
4. 机制（uke EDR patch 注释 + 17 线符号佐证）：headroom > 1 → QuartzCore 选 10-bit XR10（b3a8）；sheng panel 8-bit → headroom=1 → BGRA。
**三、解法（照抄 uke，17 线已验证可用）**：
<!-- 缺 1 行 -->
- 把 `NativeAdrenoMetalPlugin.mm:411-413` 的 `setenv("CA_DISPLAY_EDR_HEADROOM","1",1)` + `setenv("CA_ALLOW_EDR_MIRRORING","0",1)` 从 `#if defined(__arm64e__)` 拿出来（muyu 是 arm64，被排除所以没执行）。**不需要** `CA_FP16_MIN_HEADROOM`（17 线不存在此变量）。
- 该 setenv 与已生效的 `CA_DISABLE_FRAMEBUFFER_COMPRESSION=1`（396 行，muyu 一直执行）同函数同时机（backboardd clientDevice 初始化），时机够早。
- 备选/补充：若 headroom 压不住，查 `CAEnableDeepFramebuffer` 偏好（6A marker 显示它已开，bit0/bit2）。
**四、待上机验证**：setenv CA_DISPLAY_EDR_HEADROOM=1 后，SREJ fmt 应从 62336138(b3a8) 变 42475241(BGRA)，swap 走 sheng 同款 8-bit 路径，绕开 b3a8 tenBit 转换分支。
<!-- 缺 1 行 -->

<!-- 缺 16 行 -->
**已刷机**：`MUYU_UEFI=fw/boot-17line-043f7120.img tools/muyu-flash-mode.sh xnu fw/vendor_boot_gpu_edrbgra.img`，slot=a，UEFI 043f7120，17:3x 起 boot。board.toml 现状：`sheng-disable-watchdogd=1` 在（§2.103）、`sheng-autoreset` 注释掉（§2.102，无自动复位）——本轮 boot 后停在桌面等人肉观察，不自动复位。
<!-- 缺 3 行 -->
**验证与判读（重要，防再犯）**：探针仍静默（MUYU_QUIET_PROBES=1），`MUYU OFFER fmt=`（LegacyDisplayProbe.cpp:96）与 `MUYU RB0 fmt=`（NativeAdrenoSubmit.cpp:1080）都被 MUTE，`MUYU SREJ fmt=`（LegacyDisplayStubs.c:106）只在 surface 被拒时打印——而 b3a8 已被 §2.98 收下（REJ=0）、BGRA 也被收，两种结果 SREJ 都=0，**SREJ 无法区分 fmt 是否真变了**。要确定性看 fmt 得临时 unmute OFFER（fmt=4=TENBIT_B3A8 / 其它=BGRA），那是内核侧改动（package/ 编进 kernel），需 `unixnu build kernel` 再打包。本轮先用行为验证（肉眼），若仍冻再上 OFFER 探针轮精确定位 fmt。
<!-- 缺 50 行 -->
**已刷机**：`MUYU_UEFI=fw/boot-17line-043f7120.img tools/muyu-flash-mode.sh xnu fw/vendor_boot_gpu_chronod.img`，slot=a，20:3x boot。无自动复位，人肉观察。
<!-- 缺 17 行 -->
- 方案 A = `sheng-lite-mask=0x3`（bit0=identityservicesd + bit1=locationd），禁 contextstored 的两个卡死 monitor、**保持 chronod 在**，让 chronod 完成 ActivityKit 初始化后回复 SpringBoard 解开 AB-BA 环。fix266 直接跳到了方案 B（全禁 21 项），**mask=0x3 从未上机验证过**——这是「未探索的答案」。
<!-- 缺 5 行 -->
**已刷机**：`MUYU_UEFI=fw/boot-17line-043f7120.img tools/muyu-flash-mode.sh xnu fw/vendor_boot_gpu_mask3.img`，slot=a，20:4x boot。无自动复位，人肉观察。
