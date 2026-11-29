# GPU（17 线）结论索引
> 📅 **内容时点**：覆盖 2026-11-13 → 11-19 的 17 线 GPU 排查；之后的进展看 `docs/history/HANDOFF-17-*.md`。
>
> ⚠️ **2026-11-29：本页的数值与判据不继承。** 它们量自一棵已被删除的代码树/镜像；重编之后
> `MUYU FBW` 的阈值、帧间隔、拷贝耗时都要重新取。**仍然可用的只有“怎么测”**（重复轮、分桶、
> 单样本不算趋势）。重立基线的协议见 [`GPU-BASELINE-2026-11-29.md`](GPU-BASELINE-2026-11-29.md)。


17 线从 2026-11-13 到 11-19 跑了 **278 轮**（fix10 → fix307）。原始记录约 500 KB，
分三份重建稿放在本目录（`HANDOFF-17-*.md`）。**这一页是它们的一页纸索引。**

> 缺 §1（板级事实）、§2.1–2.12 的正文与 §4/§5 —— 只在云端原文里：
> <https://www.workbuddy.cn/space/d/HPwNKLiMZSchMce2dWSEiy>

## 一、十条决定性结论（人工提炼，按重要性）

| # | 结论 | 证据 | 章节 |
| --- | --- | --- | --- |
| 1 | **GPU 侧是健康的**（*限 11-17 当时的手段*；11-19 后又找出 fmt=4 丢像素的真实 bug，见 §2.77） —— 停帧发生在合成端（闭源 CoreAnimation / backboardd），不是驱动或硬件 | fix219 连续渲染 44 帧 / 288 s；fix250 改对 GMEM 后 fault 归零仍有 3 帧 | §2.20 / §2.25 |
| 2 | **GMEM 窗口 3 MiB → 1.5 MiB 是唯一干净单变量验证过的正向修复** | `use-after-unmap` fault 7 次 → 0，帧 1 → 3，`span=17f000` | §2.24 / §2.25 |
| 3 | **"spin 的内核线程"其实是 idle 线程**，系统是集体停滞，不是锁 wedge | `C=fffffff00732aab8` 反查 = `_idle_thread`，推翻前一节判读 | §2.34（推翻 §2.27） |
| 4 | **SpringBoard 主线程卡在 `SBHIconManager` 初始化** —— 这是"进不了桌面"的直接落点 | fix259 全线程符号化 | §2.43 |
| 5 | **既有 b3a8 又有 BGRA 的真根因**：muyu 面板 10-bit（`csc-10bit`），render server 给它 10-bit、给 sheng 8-bit | 像素级证据 `v2/0` | §2.79 / §2.106 |
| 6 | **`frames.trace` 看不到东西不是没写，是没落盘** —— watchdog reset 杀掉进程，page cache 全丢 | 改成每 8 轮 `fsync` 后 trace 完整 | §2.6 |
| 7 | **裸块 diag 导出可行**：绕开 APFS，recovery 下 `dd` 就能拿到 `frames.trace` + mesa log | `SHEXR001` blob 69,632 B，解出 830 条 TraceRec | §2.8 / §2.9 |
| 8 | **不要改 `GpuScanoutClient::serveOne()`** 去"超时后主动 re-offer" —— 方向被推翻 | 逐条论证 | §2.10 |
| 9 | **`pub` 只有 1 ms，且 `MUYU OFFER`/`SWAP` 计数器是限流的** | fix304 拆解；fix303 的 GFXFAIL 解读因此撤回 | §2.86 / §2.88 |
| 11 | **PPT 式观感不是 CPU 合成造成的**（维护者 2026-11-29 指出；fix280 数据亦支持）：纯 CPU 路径约 1.4 fps，肉眼可用；3–60 s 一帧的是**GPU 呈现路径**。结构差异：老驱动只在客户端回调 `native_legacy_gpu_complete → finishGpuSwap()` 里放开 `transferred` 闩锁（`NativeLegacyDisplay.cpp:421`），**内核侧没有任何 fence/定时器去观察完成**；上游新增 `fenceTimer` + `fenceTick()` +（可选）Adreno740 的 `native_adreno_arm_display_watch` 独占监视器。没有那套东西时，渲染端晚回调多久，下一帧就被闩多久。见 `docs/DISPLAY-PORT-2026-11-29.md` 附七 |
| 10 | **禁 `chronod` 是错的**：SpringBoard 在早期直接等它，禁了连锁屏都出不来。`sheng-lite-mask=3` 是当时的替代提议，但 ⚠️ 10-27 的二分表证明「7 项网络 job 的每个真子集都失败」（`docs/history/SHENG-LITE-BISECT.md`），`0x3` 正是其真子集 ⇒ 大概率失败，**不是「未探索的答案」** | chronod 轮 0 次出现但 SpringBoard 118.5 s 后静默；对照 edrbgra 轮 chronod 在跑 | §2.109 / §2.110 |

## 二、反证条件 —— 什么观测会推翻上面这几条

**这一节比结论本身重要。** 这台机器上至少有 4 次"已定论"后来被自己的下一轮推翻
（§2.27→§2.34、§2.303→§2.86、§2.109→§2.110）。所以每条结论都写明**它的死法**：
出现什么读数就该撤回它。

| # | 结论 | 反证条件（出现即撤回） | 撤回后往哪看 |
| --- | --- | --- | --- |
| 1 | GPU 侧健康，停帧在合成端 | GMEM 已为 1.5 MiB 且 `MUYU ACK=0` 的情况下，仍出现帧数停在 1–3 之后**完全无 offer**，且 `SWAPT w=` 持续增长 | 合成端（CoreAnimation / backboardd 的 commit 决策） |
| 2 | GMEM 1.5 MiB 是正确值 | `MUYU HWFP gmem span` ≠ `17f000`；或 1.5 MiB 下 `MUYU ACK` 再次出现 | 回到 `gpuHwInit()` 的 `GMEM_RANGE_MAX` 与 DT 里的 gmem |
| 3 | "spin 的内核线程"是 idle 线程 | `MUYU STUCK` 的 `C=` 反查出来**不是** `_idle_thread`，而是某把锁的 `*_lock` / `lck_mtx_*` | 回到 §2.33 的 wait_event/continuation 采集，按真锁重新定位 |
| 4 | SpringBoard 卡在 `SBHIconManager` 初始化 | 符号化后主线程停在别的帧（如 CFPrefs / XPC reply） | 用 fix257 那套 dyld image 列表 + ASLR 反查重做符号化 |
| 5 | 面板 10-bit 导致 b3a8 | DT 里 `qcom,sde-csc-type` 不是 `csc-10bit`；或在 8-bit 面板上复现 b3a8 | 回到 `DISPLAY-RESOLUTION.md` 的格式链 |
| 6 | `frames.trace` 空是因为没落盘 | 加了每 8 轮 `fsync` 之后 trace 仍为空 | 检查 `MuyuFrameDiagExport` 的导出区偏移与 `export_below` |
| 7 | 裸块 diag 导出可行 | `dd` 出的 blob 里找不到 `SHEXR001` 魔数 | 导出区起点算错（`58980347-65536`）或 userdata 几何变了 |
| 8 | 不要改 `serveOne()` | 观测到 offer 队列里有**滞留未取的帧**（`offered > delivered` 且持续） | 那才说明消费端该主动 re-offer |
| 9 | `pub` 1 ms、计数器限流 | 同一秒内 `MUYU OFFER`/`SWAP` 增长超过观测到的上限 | 计数器本身在限流，任何"没变化"的判读都不可信 |
| 10 | 禁 `chronod` 是错的 | 禁用后**能到锁屏**（与 §2.110 相反） | `sheng-lite` 的 21 项表需要整表重测 |

### 用一句话概括

**任何"计数不变"的结论，先问三件事**：计数器是不是被限流了（#9）、采样是不是只有一条（`muyu-round-report.py` 会把它标成"单样本"）、
这条读数是不是在**另一个命名空间**里（`[102]` 是 pid，`tid=102` 是线程 id，项目里踩过）。


## 三、逐轮导航（机器抽取，仅用于定位；措辞不是原文结论）

| 章节 | 该节首句 |
| --- | --- |
| 续：导出区 frames.trace、tenbit 像素级验证、stderr A/B（fix295~fix297，§2.78/§2.79） | - 导出区一直没人取：`MuyuFrameDiagExport.c` 每轮把 `frames.trace` + `mesa-*.log` 打进 UFS 导出区（窗口下方 `export_below=65536` 块，起点 `58980347-65536`），`muyu-collect-diag.sh` 会拉而 `muyu-autoloop.sh` 不拉。已让 autoloop 自动拉+解包；新工具 `tools/muyu-frames- |
| 2.9 2026-11-17 15:09 fix247 上机结果——方向 A 成功 + 渲染端定性（接手人必读） | = ENOENT，无害）。blob `SHEXR001` 69632 B，收集器内联 M2VCACH1 解包。方向 A 的 4 处改动全部验证有效， |
| 2.10 2026-11-17 15:2x 方向 B 深挖——serveOne 方案被推翻，真凶锁定 GMU 冷启动阶段 3–5 | 先说结论：不要改 `GpuScanoutClient.h::serveOne()`。 我一开始想让它在 `WAIT_SWAP` 超时后主动 re-offer 一帧， |
| 2.11 2026-11-17 15:2x 官方主线对比（用户要求）——结论：无现成修复可抄，差异是板级/呈现路径 | 用户问"以前不是做过吗"→ 核查确认：coldstop=2/3/5 二分前人早已做完并上机（`fix175-cold2`、`fix177-cold3`、 |
| 2.12 2026-11-17 15:2x 板级方向（用户选 B）——结论：板级差异是背景，但 GPU 侧已证明健康，停帧在合成端 | 用户选 B：攻 A735 vs A740 板级差异，验证"停帧是否 A735 固件特有"。深挖结论如下： |
| 2.13 2026-11-17 15:3x 方向1（用户选1=fence 推进）调研 → 两条路径均证伪，未改代码 | 用户选 1 = 移植官方 `gpuWrote/fenceTick` GPU-fence 推进。深入调研后确认这条方向的两条路径都不对症，主动停下，没有改代码/没有构建/没有上机。 |
| 2.14 2026-11-17 15:5x 用户选1=转用户态/策略方向 → 全部候选已在历史证伪/不适用，未改代码 | 用户选 1 = 转用户态/沙盒策略方向（我上条推荐）。逐项核查后，所有候选要么不适用 17 线、要么前人已上机证伪/证实正常。没有改代码/没有构建/没有上机。 |
| 2.15 2026-11-17 16:0x 问答：官方把禁用的 21 个进程放开了吗？——没有 | 用户问「官方把禁用的21个进程放开了吗」。核对官方主线与 sheng 设备仓库后：没有放开。官方 sheng 板当前仍是 `sheng-lite=1`，禁用同一批 21 项。 |
| 2.16 2026-11-17 16:1x 问答：卡点不在硬件，能否在虚拟环境找答案？——能，但 QEMU 里根本不复现此 bug，它的价值是「健康对照 + 断点工具」 | 用户问「既然证明卡点不在硬件，能否在虚拟环境寻找答案」。核查 `UniXNU-qemu` 与历史 GPU-HANDOFF §68 后：项目里已有一套很强的虚拟环境，跑的就是同一版 iPadOS 17.7.11/21H461 + 真 launchd/dyld/SpringBoard/backboardd/CoreAnimation。但关键结论是：QEMU 里 backboardd 能持续合成进桌面，这个「停 offer」bug 在 QEM |
| 2.17 2026-11-17 16:2x 续 §2.16：把 QEMU 判据核到 fix247 trace —— 两层零重叠，判据表实为「观测方案」而非「已有健康数据」 | 用户「继续」= 执行 §2.16 末尾建议：把 QEMU 健康 frame-path 判据整理成表，核 fix247 的 frames.trace。核对后必须纠正那个建议的预期：两者观测层零重叠，且 QEMU 的健康报告从未实际跑过落盘。没有改代码/构建/上机。 |
| 2.18 2026-11-17 16:2x-16:3x 实跑 QEMU trace-render.py：环境链路打通至 QEMU 运行，但卡在 DarwinBoot「Not Found」，未拿到 backboardd g | 用户「继续」= 实跑 trace-render.py 拿健康 gate 数据。本轮把一条从未初始化的 QEMU 构建链从零打通到「QEMU 实际启动 + gdbstub 连通 + observer plan 生成 + 报告落盘」，但 guest 卡在 DarwinBoot `boot refused: Not Found`，没进内核、没到 backboardd，因此没有拿到任何 CA gate 数值。未改任何项目代码/未上机。 |
| 2.19 2026-11-17 16:3x 「不惜一切代价」决策综述——唯一被证据支持的方向是用户态注入 | 用户指令「不惜一切代价修复 17 线 GPU」→ 要求先做判据综述定方向（选「先做判据综述定方向」）。本轮把整条已证伪链 + 三条剩余路线摆平，算出唯一该砸资源的方向。未改代码/未上机/未构建。产出独立文档 `GPU-17-决策综述.md`。 |
| 2.21 2026-11-17 17:1x-17:3x 用户「本板驱动是 a735」→ 重新全面采集真机硬件数据（已落地，未上机） | 用户纠正 + 方向调整：用户指出「本板的驱动是 a735」，并提议「重新全面采集一回真机硬件数据」——与其继续从 freedreno 抄参数推断，不如用真机读回值终结 A735/A740 配置争议。 |
| 2.22 2026-11-17 17:5x 「开跑」→ fix248 上机采集坐实 num_ccu=6 错位 → fix249 单变量修复（num_ccu 6→3） | / gmem / min=0x1000000 max=0x12ff000 span=0x2ff000 (≈3 MiB) / A740 3 MiB 窗口坐实（gpuHwInit 写 0x1000000..0x12fffff） / |
| 2.23 2026-11-17 18:1x fix249 上机：num_ccu=3 让 submit 永不退休 → GPU wedge（负结果，堵死「参数错位」第二条路） | 结果：fix249（num_ccu 6→3）上机后，420s watchdog 不咬，设备 hang，脚本超时退出。事后手动拉回日志（`logs/vendor_boot_gpu_fix249-logs/muyu-674e614c`，kernel=175s，msgbuf=289038B）。对比 fix248（num_ccu=6）173s 复位、fix219 232s 复位。 |
| 2.36 2026-11-17 21:2x fix256 第一版零输出修正：process_monitor 从未启动 → 改自建 worker 线程 | fix256 第一版失败原因（重要教训）：第一版在 `BootProcessProbe.c capture()` 里加 "MUYU WAIT" printf，寄望 BootProgress.c 的 `process_monitor` worker（每 2s 调 boot_process_capture）带上它。上机结果 MUYU WAIT 零输出。查证：`boot_progress_start()` 和 `boot_progress_i |
| 2.37 2026-11-17 21:3x fix256b 判读：backboardd 阻塞在正常 IPC/锁原语，无「等 GPU」线程（日志 `logs/vendor_boot_gpu_fix256b-logs/muy | fix256b 成功捕获 332 条 `MUYU WAIT`（backboardd pid=57 / SpringBoard pid=26 的每个 TH_WAIT 线程）。 |
| 2.38 2026-11-17 21:5x fix257（选项 1）：反查用户态 PC —— 内核侧 dump dyld image 列表 + ASLR slide（预注册） | 离线分析先行结论（不刷机，payload 21H461 已挂载 `/tmp/dmg40`=OS、`/tmp/dmg34`=SystemOS）： |
| 2.39 2026-11-17 22:0x fix257 上机判读：slide 到手，backboardd/SpringBoard 全部阻塞线程符号化 —— 铁证「无 GPU 等待，纯用户态停摆」（日志 `logs/ve | ASLR slide 落地（19 条 `MUYU IMGINFO`）： |
| 2.41 2026-11-17 22:5x fix258 上机判读（决定性）：根因 = SpringBoard 主线程在 BoardServices 同步 XPC 上死锁（日志 muyu-674371b5，kernel= | slide = `0x3c04000`（本次 boot，再次印证 slide 每次随机、离线不可预知）。 |
| 2.42 2026-11-17 23:0x fix259（定位「目标服务是谁」）：dump 主线程完整 32 帧 + 寄存器（预注册） | 背景：fix258 定位到 SpringBoard 主线程卡死在 `+[BSXPCServiceConnectionProxy createImplementationOfProtocol:forClass:withName:]` 的同步 XPC 握手。但 STACK dump 只输出了 `samples[i].frames[8]`（bt_walk 8 帧），主线程的 `bt_walk_n(...,32)` 结果存进了 `draft_m |
| 2.43 2026-11-17 23:1x fix259 上机判读（根因彻底定论）：SpringBoard 主线程在 SBHIconManager 初始化时同步连接 chronod 握手卡死（日志 muyu-673fc2 | 根因（最终定论）：SpringBoard 主线程在启动 UI 初始化 `-[SBUIController init]` → `-[SBIconController ...]` → `-[SBHIconManager init]` 阶段，通过 `-[CHSWidgetExtensionProvider registerObserver:]` 注册 Widget 扩展观察者，触发 `_lock_loadContentInitiallySyn |
| 2.45 2026-11-17 23:3x fix260 上机判读（根因升级为跨进程同步 XPC 死锁链）：chronod 主线程自己也卡在 ActivityKit 同步握手（日志 muyu-672f2fe7，kerne | chronod 主线程 32 帧（稳定态，f0 内层→f31 外层）： |
| 2.46 2026-11-17 23:4x fix261（追死锁链第三跳 liveactivitiesd）：把 liveactivitiesd 加入采样范围（预注册 + 上机中） | 动机：§2.45 已定论 chronod 主线程 140.4s 卡死在 ActivityKit 同步握手（`createImplementationOfProtocol:forClass:withName:` → `xpc_connection_send_message_with_reply_sync` → mach_msg 永久等回复），候选对端是 `com.apple.liveactivitiesd.xpc.ActivityClie |
| 2.47 2026-11-18 00:1x fix261 上机判读（死锁链升级为 4 跳）：liveactivitiesd 主线程卡在 CoreDuetContext 同步握手，根因再上推一跳（日志 muyu-67344 | 过程插曲（必须记录，否则下次踩坑）：fix261 第一版只跑了 `tools/build-gpu-fix.sh fix261`，误以为它能重编内核。判读发现日志里零 `U` 采样——查 `BootProcessProbe.o` 时间戳 23:26（fix260 产物）且 `strings` 里仍是 `runningboardd`、没有 `liveactivitiesd`。根因：`build-gpu-fix.sh` 只打包不重编内核（`u |
| 2.48 2026-11-18 07:0x fix262（追死锁链第 4 跳 contextstored）：把 contextstored 加入采样范围（预注册 + 上机中） | 关键坑（必须同步扩容采样器，否则零采样）：`BootUiTraceProbe.c` 里 `#define BT_ROLES 4` + `if(index<1 // index>BT_ROLES)return` —— index5 会被 `boot_ui_trace_task` 直接丢弃，改 `targets[5]` 也不会产生任何 `STACK/MAIN32/IMGINFO` 行。故同步改： |
| 2.49 2026-11-18 07:1x fix262 上机判读（死锁链升级为 5 跳）：contextstored 主线程卡在 CDMonitorManager 同步初始化 monitor（日志 muyu-67553 | 主线程时间线（MAIN32 V 帧数 + f0）： |
| 2.50 2026-11-18 07:2x fix263（追死锁链第 5 跳 CoreMotion 服务端=locationd）：把 locationd 加入采样范围（预注册 + 上机中） | 为何定为 locationd（不再盲猜）：contextstored 冻结栈 f5-f6 是 `LocationSupport.framework`（locationd 的支撑库）、f7-f9 是 `CoreMotion.framework` —— iOS 17 里 CoreMotion 客户端经 LocationSupport 连接服务端，即 locationd；叠加日志里 `locationd[63]` 恰在 132.26s（con |
| 2.51 2026-11-18 07:3x fix263 上机判读（死锁链闭合为 5 节点环）：locationd 主线程卡在内部 dispatch_sync，且多线程同步 XPC 等 SpringBoard(Board | locationd 主线程（tid=408）冻结栈： |
| 2.52 2026-11-18 07:3x fix264（收口修复·内核侧打破死锁环）：给启动期同步 XPC 注入有限超时（设计 + 上机中） | 根因回顾：环上每个节点主线程都卡在 `xpc_connection_send_message_with_reply_sync` → `mach_msg2_trap` 的同步等 reply。这个等待在内核里精确对应 `mach_msg_trap_receive` 里 `MACH_RCV_SYNC_WAIT` 标志 + `msg_timeout == MACH_MSG_TIMEOUT_NONE`（无限等待，`ipc_mqueue_recei |
| 2.53 2026-11-18 08:0x fix264 上机判读（超时生效但退化为崩溃循环，未进桌面）：日志 muyu-67532745，kernel=175s，watchdog 329s 咬合，slide=0x172 | 结论一句话：内核侧 5s 超时 patch 确实生效了——死锁环上 4 进程从「永久卡死」退化为「每 ~5s 崩溃重启的循环」；但没有进桌面，因为超时让同步 XPC 返回 `MACH_RCV_TIMED_OUT` 错误，而 iOS 用户态框架在启动期 init 里对这次握手没有失败降级路径，直接崩溃 → launchd 重启 → 再次卡死 → 再次超时崩溃。 |
| 2.54 2026-11-18 08:1x fix265（真正的收口·发现「早期祸根」并修复）：死锁环是 sheng 上游已知问题，禁用机制在迁移中断了 | 用户的关键洞察（一针见血）：别人移植的 iOS 即使 GPU 没修，大多数系统应用都能打开；这个项目却连设置都打不开。这不是 GPU 问题，是更早埋下的祸根。 |
| 2.55 2026-11-18 08:1x fix265 上机判读（调用点修复生效、locationd 成功禁用，但环未解开——暴露出更核心的 SpringBoard ⇄ chronod 直接互等）：日志 muyu-67 | 调用点修复已验证生效：msgbuf 里 `[92.05] sheng lite mask: 0x2` —— `sheng_boot_watchdog_policy()` 终于被调用了（fix264 之前被 `XNU_WATCHDOG_POLICY` 门控静默编译掉）。且本次 boot locationd 零采样（无 IMGINFO/STACK/MAIN32 的 `'V'`），`locationd[` 在整个 msgbuf 里完全不出现  |
| 2.56 2026-11-18 08:2x fix266（方案B·回退 sheng-lite=1 全禁 21 项复现上游「进桌面」基线）：上机判读——watchdog 咬合，但卡点已从 XPC 环转移到 GPU 渲染栈（ | 判读关键：这是与之前所有失败轮次（fix261-265 全部在 233-505s 内 watchdog 咬合）形成对照的决定性一轮—— |
| 2.57 2026-11-18 11:0x fix267 / fix268 判读：GPU 与显示管线其实已经全程在工作（推翻 §2.56 及 GPU-HANDOFF §69 的"store 不落地/黑屏"结论） | 1. GX 侧 store 落地了，且 CPU 逐字节读回一致。 |
| 2.58 2026-11-18 11:15 栈符号化定论：fix267 已经进到桌面并进入事件循环（本项目首个"系统真的起来了"的硬证据） | 用 `tools/stack-symbolicate.py --cache out/dsc-21H461/`（slide `0xca78000`）解 fix267 的 `MUYU STACK` 行，结果推翻了"SpringBoard 卡死等 backboardd"的旧判读。 |
| 2.59 2026-11-18 12:0x 真根因：SpringBoard 卡在 `_BKSHIDGetNonFlatDeviceOrientation`，因为我们从没提供加速度计（fix269 据此改 HID） | 2. 但 fix269 有一项实质性进展：`_BKSHIDGetNonFlatDeviceOrientation` 这次没出现。 138.8 s 的 SpringBoard 主线程（tid=315）完整链是 |
| 2.61 2026-11-18 12:4x fix271 上机判读：桌面已进，但一帧 12 秒 —— 瓶颈量到了 submit 粒度（fix272 据此取数） | 1. 一帧的成本已经被拆开了（`logs/vendor_boot_gpu_fix271-logs/muyu-67369d1b`）。 userspace 桥的 `PF` 行给出每一帧： |
| 2.62 2026-11-18 13:1x 冻结点抓到了：整机停住的那一瞬间 GPU 正忙在 SP/HLSQ/UCHE（六轮复现，含对照） | 这是今天最硬的一条现场。 fix272 首轮之后连续六轮都在 173–233 s 被咬回 fastboot，其中最后两轮是同一张 fix271 镜像（改动之前的内核）——所以不是 fix272 引入的回归。 |
| 2.63 2026-11-18 13:5x 断电图后仍冻（165 s）→ 推翻"残留硬件状态"；改测"到底是机器停了还是日志停了"（fix273） | 1. 冷启动对照： 长按电源强制关机、再开机后跑 fix272，仍在 165 s 停（`logs/vendor_boot_gpu_fix272-logs/muyu-672817c4`，`kernel=165s msgbuf_reaches=165s gap=0s`）。所以七轮连死不是上一轮残留的 GMU/SMMU 状态。电池 100%、21.5 ℃。 |
| 2.64 2026-11-18 14:0x fix273 判读：喂狗线程不再被打印拖死，"日志停在 X 秒"这个判据本身是错的（真正的冻结仍在 ~173 s） | fix273 上机结果（`logs/vendor_boot_gpu_fix273-logs/muyu-6732f266`）：`kernel=141s msgbuf_reaches=141s`，但 autoloop 记的是 back in fastboot after 233 s。 |
| 2.69 2026-11-18 15:35~15:52 fix278/279/280 三轮：两条"绕开 GPU 拷贝"的路都堵死，但 fix280 第一次活到 428 s 并把瓶颈定性了 | fix278（`sheng-fb-gpu=0`，呈现走 CPU 拷贝）：呈现彻底停摆，10 分钟就判死。 |
| 2.70 2026-11-18 17:25 用户反馈「触摸不了」→ 定位到 NovaTouch 被主动设进 doze 深睡（未改代码，下一步 fix281） | 用户反馈：fix280 桌面出来了（活 428 s、日志到 396 s），但触摸完全不响应。这是第一次针对交互本身的人工反馈，优先级高于上一节的「渲染端节奏」。 |
| 2.71 2026-11-18 18:10~18:30 **触摸修好了**：fix281 去掉 doze，面板回到 120 fps，contacts→published→HID 全链路跑通（另附"眼睛"工具与多设备坑） | 这一轮有一个新条件：用户挂了一部手机（OPPO PFEM10，LineageOS，`adb` 名 `fcdad941`）对着平板屏幕当"眼睛"。 |
| 2.72 2026-11-18 18:35~19:10 **桌面其实进过**：照片里能读出 Dock/App Store/Settings；"诡异"是控制台残影 + 图标纹理；控制台 park 已用日志证实生效 | - 底部 Dock 5 个圆角图标、中部 App Store 与 Settings 两个图标连标签、右侧一块大 小组件、整屏蓝底； |
| 2.73 2026-11-18 19:1x **查 sheng / uke 的公开记录**：backboardd 按（1,6）判服务为键盘并丢弃 digitizer；sheng 用 2 ms 守卫线程抢先写（0x0d,4 | 一、sheng 的结论（iPadOS 27，桌面可用，触摸可用） |
| 2.74 2026-11-18 19:19~19:45 **digitizer 用法对在 +20 ms 就被改写成 (0xd,4)**；顺带纠正 §2.73 的"60~80 秒"误判；UI 连续 8 轮不起（park 不 | 用户说"继续"，于是按 §2.73 的三条差距落地了一版（fix284）：usage-pair 守卫 + PP/PU 日志。`copyProperty`+release 早在上一版就已经是那样写的，不需要改。 |
| 2.75 2026-11-18 19:45~20:10 **连续 11 轮不进 UI，且"好轮"镜像原样重刷也失败**：代码洗清，怀疑 userland 状态被写坏；fix286 关掉离线 HID 设备同样无效 | 轮次账（同一台机器，19:45~20:09） |
| 2.76 2026-11-18 20:1x **查 uke 的 Metal 迭代**：我们和 uke 同在 `854f99a`，但上游 main 已到 `cc0a4e8`（167 个提交、18 天），含 R2507 性能 | 一、uke 自己没动 Metal。 `UniXNU-uke/feeds.toml` 用外部 feed 固定 `AdrenoMetal = https://github.com/Allenwdk/AdrenoMetal.git @ 854f99a`（注释原文：*Upstream main 243d63c plus conditional iOS 27 Core Image library retry*）。uke 11-03 之后关于 GP |
| 2.77 2026-11-19 07:2x~07:4x **format 丢掉这个 bug 修好了（= uke 注释里写的那一条）**：`fmt=4` 到客户端，`b3a8` 有了自己的解码内核，PF 从 3 帧变 8  | / fix281 好轮（`muyu-6747f763`） / 恰好是 1 = `NGP_BGRX8888` / 客户端照 8-bit BGRX 拷了 `b3a8` 的 plane 0 → `PF 1/0 r0 v1/400`（400/400 行对不上）⇒ §2.72 照片里的彩虹噪点图标就是 10-bit 字段被当 8-bit 通道读 / |
| 2.79 2026-11-19 08:0x~08:1x **`b3a8` 有了像素级证据（`v2/0`）**；同一个镜像的 A/B 撞出一个大坑：**把渲染服务的 fd 2 接管会直接打死 backboardd 的 Me | 1. tenbit 转换是对的：三条轮次 5 次验证全部 `vN/0`（前 400 行逐像素等于 CPU 路径）。以后 `b3a8` 的对错不需要拍照。 |
| 2.89 2026-11-19 11:50 fix307 **先把"132 s 的 4223 wakes/s"和"151.7 s 的 CLOSE"这两件事拆清楚** | 一、wakeups 告警确实是原生 xnu，不是我们的探针。 |
| 2.90 2026-11-19 11:55 用户指令「把 piano 加入研究对象」——顺带推翻"uke 没有可抄的代码"这个前提 | 新增六个本地对象（清册见 `RESEARCH-SUBJECTS.md`）： |
| §2.91 revert1：把 4072 行驱动增量全部退回验收 pin 的 A/B（2026-11-19） | 回退编译需要的两处适配（已随恢复撤回）： |
| §2.92 fix307 上机：排除"SpringBoard 崩溃"假设（2026-11-19） | / 134s / 10 / 3/3 / 1 / 109 / |
| §2.94 结果（上机 2026-11-19 14:02） | 结论：GPU 参数（含频率）对齐 sheng 后症状不变 ⇒ 排除"GPU 配置/频率不对"。至此已排除：驱动增量(revert1)、GPU 参数(本节)、用户态崩溃(fix307)、vsync/参数A/B、ABI。 |
| §2.94 收尾：照抄到这里已无同层对象可抄 | `build-offline-metal-api.py` 编成的用户态诊断小程序 air-native（sheng 自己的 bring-up 探针）， |
| §2.95 照抄上游 NativeMobileDisplay@f3e29a2 显示驱动的尝试（2026-11-19，未成功） | 结果：编译失败，89 个错，照抄此路不通。 |
| §2.96 移植 sheng 整套构建体系：发现上游显示驱动源码本地残缺（2026-11-19） | 决定性发现：上游 `NativeLegacyDisplay.cpp`（refs@f3e29a2，906 行）引用 `kRequestSurfaces/kRequestMasks/kRequestDims/kRequestRect0/kRequestOptions` |
| §2.97 照抄 uke 显示驱动 + 发现 swap 单入口死锁（2026-11-19，编译通过已上机） | 用户同意移植 sheng 整套构建体系。过程逐步收敛，最终照抄的是 uke（同 gen7_11_0 已验收，且本地源码完整）： |
| §2.97 结果（上机 2026-11-19 14:29，镜像 44fb8c28…，日志 muyu-6753a2ef） | 里程碑：swap 死锁解除了。 之前所有轮次 offer/swap 卡在 3 次、vn 卡死；这一轮 |
| §2.97 r=4 根因（确认） | `0x62336138` = 'b3a8' = muyu 板独有的 10-bit 10-10-10-2 packed surface（plane0 每像素 4 字节 packed，plane1 每像素 1 字节 alpha，共 5 字节/像素）。 |
| §2.98 更正 §2.97"b3a8 板子独有"+ 接回完整 b3a8 路径（2026-11-19 下午） | §2.97 的错误结论作废：b3a8 不是 muyu 独有。三块板对照（全部实测）： |
| §2.99 b3a8port2 验收通过 + 关屏上日志（2026-11-19 15:00） | b3a8port2 成功（日志 `logs/b3a8port2-manual-logs/muyu-11be1a15b/`，内核跑到 333s）： |
| §2.100 触摸/按键失效根因：fix286 的 offline-hid-input=0 泄漏至今（2026-11-19） | 根因：muyu board.toml:352 `offline-hid-input=0` 是 fix286 的诊断 A/B（注释原文 "Touch is dead in this round by construction"），验证完从未恢复，泄漏到此后每一轮。fix286 本身已证明"关 HID 设备同样不进 UI"（§2.75，11 轮连续失败与 HID 无关），所以恢复 `=1` 不会把桌面卡回去——uke/sheng 两块全通板 |
| §2.101 b3a8touch 三项全绿验收（2026-11-19 15:18） | 2. b3a8 保持接受：`REJ r=4: 0` / `verify_swap failed: 0` / OFFER=3 / SWAP=4 / `fmt=4`。 |
| §2.103 拨乱反正：否定"竞态"、纠错"全绿"、根因回到 watchdogd（2026-11-19 15:5x） | 用户实机反馈：b3a8touch 轮触摸先可用、随后失效，约 4 分钟复位，并明确否定"随机竞态"解释——配置有系统性问题。 |
| §2.104 抄路审计 + 正确抄路：CoreImage retry gate 放宽到 17 线（2026-11-19 16:3x） | 一、抄路审计结论（回答"抄得对不对"）： |
| §2.106 "sheng 出 BGRA / muyu 出 b3a8" 根因定位（2026-11-19 17:2x） | 用户要求顺着"为什么同 OS 的 sheng 出 BGRA、muyu 出 b3a8"查能力声明差异。结论：差异不在显示驱动，而在 render server（QuartzCore/backboardd）画的 swap surface 格式，根因是 panel 位深 → headroom/deep-framebuffer 组合。 |
| 2.28 2026-11-17 19:5x fix252：完整 blit IB 捕获 + 两处工具/判读纠错（日志 `logs/vendor_boot_gpu_fix252-logs/muyu-6730697e`，ker | 1. `GpuPowerProbe.cpp` `dumpCpIb()`：dump 16 dword→64 dword（256B），8 dword 一行（`MUYU CPIB ib1 %02x:` 前缀）；并新增 ib2 前 8 dword dump。原因：fix251 的 `ibdump[128]` 缓冲区静默截断到 14 dword，源/目标地址寄存器从没抓到。 |
| 2.29 2026-11-17 20:1x fix253：dump submit #13（最后一次 submit）的完整 IB 命令流（预注册） | 背景（为何做这个）：fix252 已证 freeze 时 CP 空闲（fence 15 已 retire）、wedge 是软件侧（compositor 停 offer + CPU spin）。故 freeze 时的 CP 现场意义有限；要回答「最后一次 submit 渲染了什么、是否一条正常结束的帧」，得 dump submit #13 提交的所有 IB。 |
| 2.30 2026-11-17 20:2x fix253 判读：submit 序列 = prologue + mipmap blit；`live=1/b/b` 铁证 GPU 无 wedge（日志 `logs/vendor | fix253 完整 submit 序列（SUBD，dump 每次 submit 所有 IB 前 32 dword）： |
| 2.31 2026-11-17 20:3x fix254：STUCK 行反查 spin 线程的 pid + 进程名（预注册） | 背景（选项 2：定位 spin 进程）：fix253 STUCK 只记 `thread_tid`（`thread->thread_id`，全局 thread id，不是 pid），日志里无法离线匹配进程。fix231 曾用 `proc_name()` 反查但 hang（sleep 在 process lock）。 |
| 2.32 2026-11-17 20:4x fix254 判读：spin 的是 watchdogd + kernel_task，不是 backboardd/SpringBoard（日志 `logs/vendor_boot | 选项 2 答案（反查 pid/进程名成功）： |
| 2.33 2026-11-17 20:4x fix255：STUCK 行追加 wait_event / continuation / saved PC，定位 spin 线程在等哪把锁（预注册） | 背景（定位内核级 wedge 的具体锁）：fix254 已证 spin 的是 watchdogd(pid=207) + 多个 kernel_task 内核线程(pid=0)，且 backboardd/SpringBoard 在 WAIT 而非 RUN。要定位「谁持锁、谁等锁」，需要 spin 线程的阻塞上下文：`wait_event`（阻塞等待的事件）、`continuation`（下次调度的续体函数）、`upcb` 里保存的 PC（内 |
| 2.34 2026-11-17 21:0x fix255 判读：spin 的内核线程=idle 线程，系统是「集体停滞」不是「锁 wedge」（日志 `logs/vendor_boot_gpu_fix255-logs/m | 核心铁证（fix255 独有）： |
| 2.35 2026-11-17 21:1x fix256：dump backboardd/SpringBoard 的 WAIT 线程 wait_event（预注册） | 背景（fix255 的转折）：fix255 铁证 spin 的内核线程=idle（`_idle_thread`），系统是「集体停滞」（所有用户线程 WAIT、CPU 空转），不是「锁 wedge」。根因问题从「spin 线程等什么锁」变成「backboardd 在 WAIT 什么」。fix255 的 STUCK 只采 RUN 态 spin 线程，采不到 WAIT 的 backboardd。 |
| 2.40 2026-11-17 22:4x fix258（用户态注入的等价实现）：内核侧 dump 阻塞线程完整符号栈（预注册 + 上机中） | 为什么不是传统 dylib 注入 / LLDB：内核自编译 ≠ 用户态越狱，backboardd/SpringBoard 有 AMFI 保护，LLDB attach 系统进程被拒。等价实现 = 复用 fix257 已打通的「跨任务读用户内存 + dyld 镜像定位」链路，把 bt_walk 回溯出的 frame 链也落日志 + 离线符号化。 |
| 2.44 2026-11-17 23:2x fix260（追 chronod 那半边）：把 chronod 加入采样范围（预注册 + 上机中） | 第一次尝试（boot-arg 路线，失败）：想用内核已 plumb 的 `boot-ui-focus3=chronod` boot-arg 把 chronod 顶进 index3 槽位，无需改内核。但 `unixnu build payload` 报 `the kernel command line is 1033 bytes; the limit is 1016`，且产物 sha256 与 fix259 完全相同（`58a2cd68. |
| 2.68 2026-11-18 15:2x 转向卡顿（用户决策：放弃全程日志，优先调顺桌面）→ fix278 把呈现切回 CPU 拷贝 | 1. 一次 Python 切片把 PF 行读全了，卡顿的第一项成本被量化到位。 |
| 2.78 2026-11-19 07:5x **导出区一直有 frames.trace，我们每轮都导出、从来没取过**：解开后第一次看到渲染端自己的时间线 —— 第一帧在 135.3 s、每个合成帧要 3.2~4.8 s | 怎么发现的：上一轮结束只取了 msgbuf 窗口（`muyu-autoloop.sh` 的 `dd skip=58980347 count=8192`）。但 `package/MuyuFrameDiagExport.c` 在 `sheng-diag-export=<s>` 时会把 `frames.trace` + `mesa-*.log` 打进 UFS 导出区（窗口下方 `export_below=65536` 块），`BootLog. |
| 2.80 2026-11-19 08:3x fix297（好轮，481 s）：**12 帧全 `r0`、验证 4 帧 0 不符；但渲染端仍然在 ~160 s 停止提交**，之后每 60 s 才有一帧 | / / fix295b / fix296 / fix296b / fix297（好轮） / |
| 2.81 2026-11-19 08:5x **卡死点抓到了：一次 submit 4.14 s，其中 4.13 s 在"每处理一个 buffer"的那半段** —— 不是压环、不是 GPU、不是显示 | 为什么要做这一轮：§2.80 只知道渲染端 160.43 s 之后一条 Metal 调用都没有。frames.trace 记的是"调用发生之后"，记不到"调用进去了没出来"。 |
| 2.82 2026-11-19 09:0x **4.6 s 里没有一块是"必须做的"**：census 走查可以关（0 µs），0x17/0x1b 重写只占 0.5 ms，剩下的全是诊断寄存器读取 | fix299（`muyu-673268b8`，476 s 好轮）：把 `scanIbPackets`（纯普查）按 carrier/trace 开关关掉， |
| 2.83 2026-11-19 09:2x~09:4x **提交从 4.66 s 降到 0.21 s，帧数没变** —— 那 4 秒是我们自己的诊断，不是瓶颈；渲染端的空档仍在 | fix301 两轮（`muyu-676488cf` 175.6 s、`muyu-6744a966` 176.0 s）： |
| 2.84 2026-11-19 09:45~10:10 fix302 **所有诊断全关** —— 帧数、静默时刻都没变；顺带纠正"176 s 死机"这个误判 | / `Adreno740/NativeAdrenoSubmit.cpp` / `kMuyuDiag=false` / 看门狗字（`native_adreno_submit_watch` 四个相位）、`MUYU SUBT` 行、每 buffer 两次 `submitNowNs`、`native_adreno_ib_walk`、`gMuyuGpuTrace` 的整个 per-buffer 集、每次 submit 的 IB 头 dump（`p |
| 2.85 2026-11-19 10:30~10:40 fix303 **`muyu-vsync-always=1` 否证了"tick 饥饿"假设，把墙推进到 WaitFence** | 假设（fix272 注释自己写的）：`want=0 armed=0` → `armVsync()` 从不武装 → 唯一推动 `kickOnce()` 的是下一次 swap 到来， |
| 2.86 2026-11-19 11:15~11:30 fix304 **拆开 pub：只有 1 ms，且 fix303 的 GFXFAIL 解读要撤回** | 脚本继续往下跑，产出的镜像 sha256 与 fix303 完全相同（`9398bf90…`）——差点拿旧镜像当新轮次跑。改成编译期常量 |
| 2.87 2026-11-19 11:30~11:36 fix305 **kick 探针：CP 每次都立刻取走提交；顺带发现"渲染端静默"这个前提也是错的** | 结论一（否证"CP 不取提交"）：RPTR 每次都在动、而且多次在 10 µs 内到达 `end`。WPTR 投递没有问题， |
| 2.88 2026-11-19 11:37~11:45 fix306 **心跳暴露了一件更糟的事：`MUYU OFFER`/`MUYU SWAP` 是限流的，"3 帧"这个数字从头到尾是假的** | 结论一（数据订正，影响前面所有轮次）：`MUYU OFFER` 只在 `n<=3 // n%64==0` 时打印， |
| §2.105 核实"b3a8 独有/无别树可抄"论断（2026-11-19 17:1x） | 用户要求核实"b3a8 是 muyu 独有的（uke/sheng 都天然出 BGRA），这三处 uke/sheng 都没有，无别树可抄"。核实结论：该论断是错的，且是 §2.97（已作废）与 §2.98（正确）两段矛盾结论的混合体。 |
| §2.107 edrbgra 轮：EDR headroom 压 1 强制出 BGRA（2026-11-19 17:3x） | 改动（唯一变量：arm64 上也 setenv CA_DISPLAY_EDR_HEADROOM=1 / CA_ALLOW_EDR_MIRRORING=0）： |
| §2.108 edrbgra 判读：三修复全生效，但核心 blocker（backboardd 停 offer）未动（2026-11-19 17:5x） | 一、三个修复全部生效（日志铁证）： |
| §2.109 chronod 轮：创造性解法——精准禁 chronod 断 AB-BA 环，恢复全部 21 项（2026-11-19 20:3x） | 用户定调：「照着做就是挑答案，不是创造答案，资料不够就去挖掘资料，一定能解决问题」。据此放弃转 27 线/收尾，回到 17 线把根因挖穿。 |
| §2.110 chronod 判读 + mask3 轮：禁 chronod 方向错误，改回 fix265 方案 A（2026-11-19 20:4x） | chronod 轮判读（推翻 §2.109 的假设）： |
| 2.6 2026-11-17 新增：frame trace 落盘修复（新观测维度，已编译验证） | 1. `NativeBridgeMetalFrontend.mm` trace writer 加 `fsync`（对应官方 `beeab71 fix(diag): keep the frame trace through a reset`）： |
| 2.7 2026-11-17 14:05 fix246 上机结果——定性重大修正（接手人必读） | （`logs/fix246-diag-logs/muyu-673afbeb/`，解码成功，314919 B）。msgbuf 推翻了此前"GPU hang / 看门狗咬死"的整套叙事： |
| 2.8 2026-11-17 15:0x fix247：裸块 diag 导出（方向 A，已构建，未刷机） | `BootLogStubs.c` 里的 weak stub。不用改内核主体、不用碰 iOS 版本门（sheng 的 |
| 2.20 2026-11-17 16:4x-17:0x 「你可以决定任何事情」→ 深挖历史日志，重大突破：fix219 vs fix247 对照 + e00002bc 语义 + iconservicesagent 忙等线 | 用户全权授权。本轮纯分析（读历史日志/源码），未改代码/未上机。核心是推翻了 §2.19「病因=闭源 CA 停 offer」的单一结论，找到两个独立问题 + 一个可回退的退化点。 |
| 2.23 2026-11-17 18:1x fix249 上机：num_ccu=3 让设备 hang（负结果，堵死「参数错位」第二条路） | 结果：fix249（num_ccu 6→3）上机后，420s watchdog 不咬，设备 hang，脚本超时退出，无日志取回。对比 fix248（num_ccu=6）173s 正常复位、fix219（num_ccu=6）232s 正常复位。 |
| 2.24 2026-11-17 18:3x GMEM 窗口 3MiB vs 1.5MiB —— 首次干净的单变量验证（fix250） | 为什么现在才做：fix6 的「1.5MiB→calls=0」归因已被 §69.41 证伪（那是 `native_legacy_swap_hold=1` 永久丢帧 + 10ms OOB budget 两个脏变量），所以 GMEM 窗口 3MiB vs 1.5MiB 从未被干净地单变量验证过。§2.23 末尾「硬件参数方向已彻底证伪」的说法不准确，特此纠正。 |
| 2.25 2026-11-17 18:4x fix250 上机：GMEM=1.5MiB 坐实为正确值（use-after-unmap 消除、帧 1→3），但非全部根因 | / 帧数 / done n=1/2/3 @137.26/137.70/137.78s / ✅ 1→3 帧（fix248 仅 1 帧） / |
| 2.26 2026-11-17 19:0x fix251：FWEDGE/CP 冻结现场的 IB 命令上下文捕获（离线改动，待上机） | 先做日志取证（fix250 日志 `logs/vendor_boot_gpu_fix250-logs/muyu-6748836c` 已有，未上机）： |
