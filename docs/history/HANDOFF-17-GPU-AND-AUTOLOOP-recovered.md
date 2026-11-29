# HANDOFF-17-GPU-AND-AUTOLOOP（从工具调用 trace 重建）

> 📌 **历史存档**：这是当时的交接原文，不是现状。现状见 `STATE.md`；与其他文档冲突时以 `docs/CONSISTENCY-2026-11-29.md` 的裁定为准。


> **来源**：`~/.workbuddy/traces/` 里 73 次 `cat >> HANDOFF-17-GPU-AND-AUTOLOOP.md` 的 heredoc 正文，
> 按调用时间排序拼接，共 143240 字符。
>
> **这不是原文的全部**。原文约 993 KB，在云端：
> <https://www.workbuddy.cn/space/d/HPwNKLiMZSchMce2dWSEiy>
> 本文件覆盖的是**后期**段落（§2.13 → §2.110，约 fix221 → fix307）；
> §1（板级事实）、§2.1–§2.12、§3（无人值守闭环）、§4、§5 只在云端原文里。
>
> 拼接方式：逐段按 `startedAt` 排序，段内原样保留；段与段之间可能缺过渡句。

---

<!-- appended 2026-11-17 07:50 -->
---

### 2.13 2026-11-17 15:3x 方向1（用户选1=fence 推进）调研 → 两条路径均证伪，未改代码

**用户选 1 = 移植官方 `gpuWrote/fenceTick` GPU-fence 推进。深入调研后确认这条方向的两条路径都不对症，主动停下，没有改代码/没有构建/没有上机。**

**路径A：直接移植官方 `gpuWrote/fenceTick`（NativeLegacyDisplay.cpp）。证伪。**
- 官方 `gpuWrote()`（官方 NativeLegacyDisplay.cpp:339）整段挂在 `directOn`（direct scanout / DPU mdp `latchRequest`/`latchTimer`）分支里，靠 `fenceTimer` 200µs 轮询 GPU fence 再决定 flip/retire。
- 17 线编译树 `GopFramebuffer → UniXNU-muyu-17/drivers/GopFramebuffer`（857 行 vs 官方 906 行），**没有 DPU mdp 映射、没有 direct scanout**，走的是 CPU-copy + 已有 `transferred`/`finishTransfer`/`retireSwap` 状态机。移植整段无处安放。
- 生产者侧 `native_adreno_fences`/`_detail` 在 17 线编译的 `Adreno740/NativeAdrenoPublish.cpp:1532/1546` **已存在强实现**；缺的只是 display 侧消费者，而 CPU-copy 路径不需要它。
- fix247 `SWAPD done n=1 seq=1 status=00000000 map=1`：第 1 帧 swap **已经 complete+retire**（`retireSwap` 生效）。fence 机制想解决的"swap 未完成致 compositor 等"不成立。

**路径B：改 WaitFence 语义修 `req=sub, ret=sub-1` off-by-one。证伪——是重复历史误判，务必不要再碰。**
- 我一度据 fix247 `GFXFAIL m=6 ... sub=8 ret=7 req=8/0 wf=8/8/7`（+10/9、12/11、14/13 四条）判定"backboardd 的 WaitFence 请求 fence 恰等于刚 submitted、retired 永远小 1 → 必然超时 → 停帧"。**这个判断是错的。**
- `GPU-HANDOFF.md §69.53.1` 早有铁证：`req=<fence>/<timeout_ns>` 中 fence 恒等于 `sub`、**`timeout_ns` 恒为 0**；出处 `tu_knl_darwin.cc:756 dw_wait_fence_raw(dev, bo->fence, 0)` = Turnip 的**零超时非阻塞 poll**，`VK_TIMEOUT` 是"还没完成"的正常应答；`m=6` 的 `e00002d6` 只是 fix36 加的"所有非零 tunnel 返回"诊断日志。**`GFXFAIL` 不等于故障**。fix69 日志 `sub=7/ret=6/req=7/0` … `sub=16/ret=14/req=f/0` 与 fix247 逐字节同模式；`d[0]=ret`、`HC hang=0` 全一致。`fencePending=fence<=submitted && retired<fence` + `fenceProgress` 的 `prefix=job.fence-1` 是正常"一个 job 在飞行中"语义，不是 bug。
- `§69.53.4 不要回头的方向` 明确写着：**"不要再为 `GFXFAIL e00002d6` 改 fence/wait（fix69 已定性为正常 poll）"**。本次重复了这条误判，已当场纠正。
- `m=6` 确认 = `NativeAdrenoMethodWaitFence`（NativeAdrenoABI.h:21），`0xe00002d6`=`kIOReturnTimeout`，语义核实无误，但"超时"在这里是 poll 的正常返回。

**复盘：官方对比给出的"GPU-fence 推进移植"抓手，落到 17 线要么无落点（display 侧 CPU-copy 无 direct scanout）、要么撞历史证伪（WaitFence 语义）。所以 §2.11/§2.12 留下的这个"唯一有代码依据的抓手"实际上走不通。**
**靶子仍在闭源 compositor/backboardd 停 offer（§2.9/§2.10）+ 需 interpose 才能看到的内因。纯日志/内核侧已到尽头。**
**旁证（未深挖）**：官方让 gen7_11_0 进桌面靠的是用户态/沙盒策略（`sheng-iconservices=1`、从 lite 策略移除 IconServices 禁用、CoreImage original-nil retry、dyld chained metadata 修 iconservicesagent 栈溢出；见 `UniXNU/docs/{drivers,zh/drivers}/adreno-metal.md`），不是 GPU 驱动 fence；17 线当前 boot args 无 `sheng-iconservices`，fix247 日志里 iconservicesagent 存在但 GPU client 白名单只含 backboardd/iconservicesagent/WidgetRenderer_Default/PosterBoard、不含 mediaserverd。若要继续，方向应转用户态/策略而非内核 fence。27 线仍暂停。

<!-- appended 2026-11-17 07:57 -->
---

### 2.14 2026-11-17 15:5x 用户选1=转用户态/策略方向 → 全部候选已在历史证伪/不适用，未改代码

**用户选 1 = 转用户态/沙盒策略方向（我上条推荐）。逐项核查后，所有候选要么不适用 17 线、要么前人已上机证伪/证实正常。没有改代码/没有构建/没有上机。**

**候选1：官方 iOS27 用户态"真修"（`-Wl,-fixup_chains` dyld chained fixups / CoreImage `newLibraryWithURL` 重试 / 从 lite_jobs 移除 IconServices 禁用）。不适用 17 线。**
- 这三修全部是 **iOS 27 / uke 24A446 / arm64e** 专属：`build-turnip-darwin.py:59/65` 只在 `--target ios27` 加 `-Wl,-fixup_chains`；17 线 `build-gpu-fix.sh:23` 用 `--target ios`（**arm64 非 arm64e**），旧 `LC_DYLD_INFO_ONLY` 在 dyld arm64e 分支栈分配 439304 B 的问题在 arm64 上不存在。CoreImage 重试 commit `c624e8f` 仅「iOS27 + 本前端设备 + 原 nil + 8 个 CI 库名」触发。
- `GPU-HANDOFF.md §34.4` 明确：「11-03 的验收是 **27 线全新 runtime** 的成果，**不能当作 17 线 blocker 已解**」；uke 10-29 曾在 17 线靠 ABI 重编让合成器工作过（`o6`/`PUB tex`），但 §35 订正"ABI 其实完全配套"（Turnip 与内核 `#include` 同一份 `NativeAdrenoABI.h`，18 method/AbiVersion2/结构全一致），重编 Turnip 不是当前动作。

**候选2：`sheng-lite=1` 禁用 21 个 launchd 任务（含 iconservicesagent）。fix160 已上机证伪，是死参数。**
- `GPU-HANDOFF.md §69.132/§69.133`：当前 kernel `XNU_WATCHDOG_POLICY` 把 `sheng_boot_watchdog_policy()` 调用整个编译掉，**21 项禁用从未写入 disabled.plist**。fix160 单删 `sheng-lite=1` 上机 → 203s 自复位、桌面/图标/设置「无」，与 fix157/159 **逐字相同**。不要重做。

**候选3：GPU client 沙盒白名单 / backboardd grant。前人已源码级证伪 + 证实正常。**
- fix247 `NSG gpu` 12 行全是 `mediaserverd verdict=0`（不在白名单，预期拒绝；mesa log 只有它，与本 bug 无关）。`native_sandbox_grant()`（IOUserClient.cpp:4335）日志有 `logged<12` 上限，名额被 mediaserverd 反复 open 占满 ⇒ backboardd/iconservicesagent 的 NSG 行**看不到 = 诊断盲区，不是没放行**。历史 `GPU-HANDOFF.md:10034/10038/10219/18284` 明确记录过 `NSG gpu proc=backboardd verdict=1`（grant 成功）。我据"只看到 mediaserverd"判"backboardd 被拒"是误判，已当场纠正。
- 沙盒 grant 方案本身也走到底过：`grant1`（补 `NativeSandboxGrantProcess`）镜像上机 → §69.24 `-3` 仍在（板上证伪）→ §69.25 源码级发现 `A` 行 `re00002c7`=`kIOReturnUnsupported` 被 IOUserClient.cpp:4566-4567 显式转 success、三道门全放行，`-3` 真因在 `createVm`/`mount`（`e00002c2`），**不在 sandbox**。

**总复盘**：§2.11/§2.12 的"GPU-fence 移植"、§2.13 的"WaitFence off-by-one"、本节的"用户态/沙盒策略"——三条方向全部走不通（无落点 / 撞历史证伪 / 不适用平台）。**17 线内核侧 + 用户态可查侧都已到尽头**；唯一剩下的真 blocker 是闭源 compositor/backboardd 在 ~142s 后停 offer（§2.9/§2.10），需 interpose 才能看到内因，但 interpose 本身也是用户态注入、受同样沙盒约束。
**唯一未上机验过的历史线索**：§69.25.6 `o=1 c=0`=成功首帧后冻结，blocker 在「拿到帧之后、完成 swap 之前」的设备初始化；fix247 已 `pres=1 acc=1` 且 `SWAPD done status=0`（首帧 complete 成功），说明这条也已被 fix247 推进但还是只 1 帧。
**建议**：17 线继续深挖性价比已极低。要么转 27 线（暂停中，任务#30 现场 `/tmp/27-4fix-tree`），要么接受"能进 XNU + GPU 健康 + 首帧合成成功，但闭源 CA 不进桌面"作为当前结论收尾。27 线仍暂停。

<!-- appended 2026-11-17 08:05 -->
---

### 2.15 2026-11-17 16:0x 问答：官方把禁用的 21 个进程放开了吗？——没有

**用户问「官方把禁用的21个进程放开了吗」。核对官方主线与 sheng 设备仓库后：没有放开。官方 sheng 板当前仍是 `sheng-lite=1`，禁用同一批 21 项。**

- 官方 `UniXNU-sheng/board.toml:171` = `"sheng-lite=1"`（当前 HEAD）；`UniXNU-sheng/scripts/check-boot-watchdog-policy.py:70-71` 确认 lite=1 写入内建 job 清单（photoanalysisd/identityservicesd/eyereliefd 等）。asteroids 板 `docs/devices/asteroids.md:59` 亦「sheng-lite=1 as on sheng」。**没有移除，没有放开。**
- **精确纠正 §2.14 一处**：`sheng-lite=1` 的 21 项**不含 `iconservicesagent`**。禁图标 agent 是 `sheng-lite=2`（官方脚本 `:72 lite_arg=2`；device-records `sheng.toml:31`）。官方用 1 ⇒ 图标 agent 一直启用。17 线 lite_jobs 21 项清单同样不含它（§69.132.1 位 0–20 逐一核对）。
- **官方进桌面/显示图标靠的不是放开这 21 项**，而是让 `iconservicesagent` 真正用 GPU 画图标，四件事：① `commit 625daad` 把 `NativeSandboxGrantProcess` 扩成进程名列表，加入 iconservicesagent/WidgetRenderer/PosterBoard (open native GPU user client)；② `ico4` boot `41dcdcce`：iconservicesagent PID168 拿到 Adreno740 Metal device、建 command queue、8 CB/149 draws、495 次 submit/retire 零 replay；③ `ico4-lock-fix` boot `41ee75ce`：冷缓存下 Home Screen 完整 Settings/App Store 图标、488 提交全 retire（commit 4897398 pin）；④ board.toml 给该 agent 设 `FORCE_SOFTWARE_RENDERER=0`/`CI_ENABLE_METAL_GPU=0`，stock J820 Jetsam 15 MiB inactive hard limit 是已知约束。反证：`sheng-lite=2` 禁 iconservicesagent → boot `50d4021e7` 图标 artwork 全丢、Settings 仍开。
- **对 17 线的意义**：fix160 已证 `sheng-lite=1` 在 17 线是死参数（`XNU_BOOT_PROGRESS=0` 把 `sheng_boot_watchdog_policy()` 调用整个编译掉，21 项从未写入 disabled.plist），所以这 21 项「放开与否」在 17 线**没有运行时差异**，不是停帧原因。17 线 GPU client 白名单已含 iconservicesagent（§2.14），真正缺的是官方那套让 iconservicesagent 拿到 Metal device 并画出图标的用户态配置——fix247 日志里 iconservicesagent 存在但**零 Metal/Turnip 活动**（mesa log 只有被拒的 mediaserverd，frames.trace 由 backboardd 写）。这是目前唯一有官方硬件实证支撑、且 17 线未验证过的方向。

<!-- appended 2026-11-17 08:08 -->
---

### 2.16 2026-11-17 16:1x 问答：卡点不在硬件，能否在虚拟环境找答案？——能，但 QEMU 里根本不复现此 bug，它的价值是「健康对照 + 断点工具」

**用户问「既然证明卡点不在硬件，能否在虚拟环境寻找答案」。核查 `UniXNU-qemu` 与历史 GPU-HANDOFF §68 后：项目里已有一套很强的虚拟环境，跑的就是同一版 iPadOS 17.7.11/21H461 + 真 launchd/dyld/SpringBoard/backboardd/CoreAnimation。但关键结论是：QEMU 里 backboardd 能持续合成进桌面，这个「停 offer」bug 在 QEMU 里不出现——因为 QEMU 的 display/GPU 后端和真机 17 线不是同一条链。**

**一、虚拟环境的真实能力（比预想强）**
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
QEMU 曾「屏幕一直不产帧」，`trace-render.py` 查出完整因果：display mode sentinel -1 → 无 `definesDisplayBounds` context → `ignore_update_p` 恒 true → SpringBoard 卡在 chronod → liveactivitiesd 因缺 AppleKeyStore 崩溃。核对 17 线：`sheng-aks=1` + `KeyStoreProbe/NativeKeyStoreEvents` 早在 board.toml:399 启用，fix247 日志 `liveactivitiesd=2 / chronod=2 / SpringBoard=5 / activation-locked=1`，`AppleKeyStore/keystore/aks=0`（stand-in 是内核对象，不走用户态字串）。即这条链 17 线已解决，不是当前卡点。

**四、结论与建议**
- **可以用虚拟环境，但定位要准**：它不是复现「停 offer」的场地，而是①健康对照（已证用户态/策略无罪）、② breakpoint 靶场——若要把 `trace-render.py` 那套断点思路搬到真机反向验证，只能在 QEMU 里先确认「健康 frame-path 长什么样」（哪些 gate 为真、render_update/sw_renderer 的调用序列），作为真机日志的判据基准。
- **不要在 QEMU 里等这个 bug 自己出现**（§7334 已列禁区）；也不要把 QEMU 的 display 修复直接抄回 17 线（swap 机制不同源，§5489）。
- **真正缺口仍是真机可观测性**：真机只能靠裸块 diag 导出（fix247 已打通），要在闭源 backboardd 内看到 142s 后停 offer 的内因，只能靠内核侧 frame/offer/fence 记录 + 与 QEMU 健康 frame-path 逐点比对。27 线仍暂停。

<!-- appended 2026-11-17 08:11 -->
---

### 2.17 2026-11-17 16:2x 续 §2.16：把 QEMU 判据核到 fix247 trace —— 两层零重叠，判据表实为「观测方案」而非「已有健康数据」

**用户「继续」= 执行 §2.16 末尾建议：把 QEMU 健康 frame-path 判据整理成表，核 fix247 的 frames.trace。核对后必须纠正那个建议的预期：两者观测层零重叠，且 QEMU 的健康报告从未实际跑过落盘。没有改代码/构建/上机。**

**一、QEMU 判据的真实性质（静态、用户态、未实测）**
- `trace-render.py` → `prepare-original-cpu-render-observer.py` 生成的 `.plan.json`，断点全在**原厂用户态 QuartzCore/CoreAnimation**：`display_timer`/`render_for_time`/`render_update`/`software_renderer`/`can_update`/`is_ready`/`ignore_update`/`update_framebuffer`/`render_display`/`software_draw_elements`/`framebuffer_swap_end`（地址 0x1894…–0x1b63…，每个带原厂字节 sha256 校验 + launchd/dyld cache UUID 钉死）。gate 判据读的是 `CA::WindowServer` 对象字段（`can_update`+0x30/+0x90、`is_ready`+0x7c、`render_for_time`+0x1194 的 ignore 与 +0x1250 的 damage 比较，register19/20 间接读）。
- 这些是** można 断点观察到的位置**，不是"已测到的健康值"：仓库里 `build/cpu-render/*.plan.json` 与 `build/ui-threads/*.json` **均不存在**（只有脚本）。QEMU README 的"能进桌面/数千 draw"是功能结论，不是这些 gate 的数值。

**二、fix247 frames.trace 的真实性质（驱动侧、已实测）**
- `TraceRec` 72B `struct <IIQQQQIIIIIIII` = type,idx,t0,t1,t2,t3,a,b,c,d,tid,cpu0,cpu1,tid2（`NativeBridgeMetalFrontend.mm:239`）。本次按准确语义重解（纠正早先只看 type5/7/8 的粗判）：
  - type22 stage=397、latencystage=116、type15 COMMAND=57、type16 texture=42、type14 batch=93、type17/18 metal obj/link=35/32、type13 scanout detail=12、type7 SCANOUT=12、type8 TURNIP submit=11、type19 key/str=12、**type5 FRAME=1**。
  - **只有 1 条 type5**：`t0=141684598 (+3.73s) seq=1 result=0` —— 帧完成回调仅 1 次，印证 §2.5/§2.6 的"只服务第 1 帧"。
  - 但 GPU 侧一直忙到 142.09s：type8 submit #1–11（fence 7→15，`syncWait=0`、`spaceWait=0` 全程）、type7 scanout #1–12（#10–12 尺寸 3200×2136 全屏）、type15 COMMAND phase 1–14 各 4–5 次。**驱动侧无停顿、无等待、无空间不足**。
  - 时间窗计数：3.5s 窗 3 submit + 27 command + 1 frame；4.0s 窗 2 submit + 8 command，之后 5.0s 窗全 0（trace 结束）。停帧发生在 trace 记录窗末尾，trace 本身看不到 CA 为何不再产帧。

**三、对照结论（关键）**
| 维度 | QEMU 判据 | fix247 trace |
| --- | --- | --- |
| 观测层 | 用户态 CA::WindowServer / QuartzCore 渲染路径 | 用户态 Metal bridge + Turnip 驱动侧（plugin 内 `tracePush`） |
| 具体点 | ignore_update_p / can_update / is_ready / render_update / sw_renderer | type5 FRAME / type7 scanout / type8 submit / type15 command / type22 stage |
| 重叠点 | **0** | **0** |
| 谁产帧 | 原厂 CoreAnimation（QEMU 里正常） | 原厂 CoreAnimation（真机里 142s 停） |
| 有无健康数值 | 无（脚本未跑） | 有（但只有驱动侧） |

⇒ **无法把 QEMU 的 gate 判据直接套到 fix247 trace 上**：一个在 CA 决策层，一个在 GPU 提交层，中间隔着整个闭源 CoreAnimation。这也从数据上再次确认 §2.9/§2.16 的结论：继续在 GPU/显示 trace 侧加探针看不到 CA 停 offer 的内因。

**四、真正可落地的下一步（把两套工具对接，而非套判据）**
1. **先在 QEMU 跑一次 `trace-render.py --mode composition/gates` 落盘**——这是唯一能低成本拿到"原厂 CA 健康时 gate 取值/调用序列"的场地（guest 零改动、可被断点）。QEMU 需要已 build 的 kernel/payload/原厂卷挂点，命令见 `UniXNU-qemu/README.md` 与脚本头。产物 `build/cpu-render/<mode>/gdb-stop.json`。
2. 把健康 gate 序列整理成**判据基准**（哪些时间点 `ignore_update_p=0`、`can_update=1`、`render_update` 被调、`software_renderer` 每帧进入），作为真机侧的"应该是什么"参照。
3. 真机侧要验证这些点，仍绕不开**用户态注入**（dyld interpose/fishhook 挂 CA 决策点）或 QEMU 与真机同源码的显示路径对照；前者受沙盒约束、成功率低（§2.14），后者 swap 机制不同源（§2.16 第二节）。
4. **不建议**在 QEMU 里等 bug 出现（§7334 禁区）——bug 依赖真机 GPU↔display swap 链，QEMU 没有。

**净结论**：本轮把"判据对照表"做实了，但它证明的是**两条观测线无法互相验证**，不是拿到了停帧答案。QEMU 仍是最有价值的"健康基准 + 断点靶场"，但要先实际跑一次 `trace-render.py` 才有基准数据。27 线仍暂停。

<!-- appended 2026-11-17 08:28 -->
---

### 2.18 2026-11-17 16:2x-16:3x 实跑 QEMU trace-render.py：环境链路打通至 QEMU 运行，但卡在 DarwinBoot「Not Found」，未拿到 backboardd gate 数据

**用户「继续」= 实跑 trace-render.py 拿健康 gate 数据。本轮把一条从未初始化的 QEMU 构建链从零打通到「QEMU 实际启动 + gdbstub 连通 + observer plan 生成 + 报告落盘」，但 guest 卡在 DarwinBoot `boot refused: Not Found`，没进内核、没到 backboardd，因此没有拿到任何 CA gate 数值。未改任何项目代码/未上机。**

**已完成（从零初始化，全部可复用）**
1. `defconfig qemu_defconfig -D UniXNU-qemu` → `out/qemu/.config` 初始化。
2. GitHub 直连不通（curl 28）；用 env 注入 `GIT_CONFIG_COUNT/KEY/VALUE = url.https://ghfast.top/https://github.com/.insteadOf` 走镜像，`unixnu fetch` 拉下 IOStorageFamily + dyld(a571176e) 成功，写 `unixnu.lock`。
3. kernel build 三次才过：①首次 `prepare-xnu-source.py` 下载 DriverKit 头超时（urllib 不吃 git 镜像）；②从 `out/muyu/tree/.cache/{sources/*.json, xnu-work/iokit/DriverKit, EXTERNAL_HEADERS/TrustCache}` 同步头文件与 JSON 缓存到 qemu tree（两 tree xnu-work 同 commit d8b8029），越过网络；③缺 corecrypto archive → 手动跑 `build-corecrypto-14.py` + `--namespace`、三个 `build-arm-driver.py`、`build-libpthread/mockfs/link-stubs/platform-power`；最终 `build package kernel` 成功，`out/qemu/kernel/kernel.macho` sha256 `7fefe6c8...`，prelink 用本地 `out/ipsw/21H461/kernelcache.decompressed`。
4. 原厂卷：`out/ipsw/21H461/044-76040-038.dmg`=OS(有 sbin/launchd)、`044-76034-038.dmg`=SystemOS(有 dyld cache)，`diskutil image attach -readOnly -mountPoint /tmp/dmg40|dmg34` 挂载，软链到 `UniXNU-qemu/.cache/firmware/target-volumes/os-mount|systemos-mount` 与两份 dmg。
5. 依赖澄清：observer/audit 脚本**不需要 unicorn**；gdb-stop.py 自带 Python GDB RSP（`gdb_packets.Packets` + socket 直连 QEMU `-gdb tcp:`），**不需要 gdb 二进制**。
6. 生成 `platform-seed`（用已知值 `0000000000000001`），`build payload` 需 `UNIXNU_UEFI=$PWD/../Mu-Silicium`（提供 panic screen Font.h），成功产出 `out/qemu/payload/payload.img` 192 MiB。
7. 链接 `out/qemu/tree/refer/dyld → out/feeds/dyld-e673fe37`（commit 匹配）。

**实跑结果（`cd out/qemu/tree && python3 scripts/trace-render.py --mode composition --accel hvf --timeout 100`）**
- observer plan 生成成功：`build/cpu-render/composition.plan.json` mode=user-trace，sites=`ignore_update_result`/`damage_comparison`/`render_update`/`software_renderer`（原厂字节 sha256 校验全过）。
- DarwinBoot.efi 编译成功、QEMU HVF 启动、gdbstub 连通、报告落盘 `build/cpu-render/composition/gdb-stop.json`。
- **但 boot 失败**：`gdb-uart.log` 显示 `DARWINBOOT: boot refused: Not Found; firmware retained`、`menu: entry 0 returned Not Found`；报告 `stop=T02thread:01; bounded_timeout_interrupted=true`，`followed_display_query={}`，`backboardd: None`，零 trace_events。
- 根因判断：用的是 **qemu_defconfig** payload（mockfs kernel args、无 owner root/APFS 链），而 README 的 trace-render.py 明确要 **qemu_root_defconfig** payload（有完整 root 链、原厂 launchd）。qemu_defconfig kernel 无 APFS/root 支持，DarwinBoot 装不进去 → Not Found。
- `build-os-root.py`（生成 root config 所需的 owner-data/trust/display archive）已尝试，但第 1 步 `build-storage-abi.py` 就缺 `build/native-prelink/native-apfs-load-positive.macho` 失败——该脚本需 payload.img + gdb-stop 观察，说明 build-os-root 与 payload 有循环前置，必须严格按 README 顺序（先 qemu_defconfig kernel+payload，再 build-os-root，最后切 qemu_root_defconfig 重建）。

**结论与建议**
- 链路已打通到「可运行 QEMU 观察工具」，剩下的是切 `qemu_root_defconfig` + 补齐 build-os-root 全链的工程量（owner key、OS/SystemOS policy 签名校验 150 万 block、Data seed 1 GiB、display ABI、trust cache），是**确定性的构建工作，不是死胡同**，但耗时较长。
- 即便跑通，按 §2.17 结论这些 gate 数值仍是「健康基准」，与 fix247 驱动侧 trace 零重叠，只能作为理解原厂 CA 正常行为的参照，不能直接定位真机停帧。
- 27 线仍暂停。是否继续投入切 root config 重建，请用户定夺。

<!-- appended 2026-11-17 12:00 -->
### 2.28 2026-11-17 19:5x fix252：完整 blit IB 捕获 + 两处工具/判读纠错（日志 `logs/vendor_boot_gpu_fix252-logs/muyu-6730697e`，kernel=175s）

**改动（两处）**：
1. `GpuPowerProbe.cpp` `dumpCpIb()`：dump 16 dword→**64 dword（256B）**，8 dword 一行（`MUYU CPIB ib1 %02x:` 前缀）；并新增 ib2 前 8 dword dump。原因：fix251 的 `ibdump[128]` 缓冲区静默截断到 **14 dword**，源/目标地址寄存器从没抓到。
2. `tools/muyu-pm4-decode.py`：**寄存器字段 12 位 `0xFFF` → 18 位 `0x3FFFF`**（`pm4_pkt4_hdr` 是 `(regindx&0x3ffff)<<8`）；`CP_BLIT` opcode 笔误 `0x70`→`0x2c`；补 R2D blit 寄存器名（GRAS_A2D/RB_A2D/TPL1_A2D/SP_A2D）。

**两个纠错（推翻 fix251 判读的两条）**：
- fix251 的「reg0401/reg0c00/reg02d2/reg09bf」是 12 位截断的错误解码，正确是 **GRAS_A2D_SRC_XMIN(0x8401)/RB_A2D_BLT_CNTL(0x8c00)/TPL1_A2D_BLT_CNTL(0xb2d2)/SP_A2D_OUTPUT_INFO(0xa9bf)**。
- 这条 IB 不是「GMEM→sysmem resolve」，而是 **`CP_BLIT(BLIT_OP_SCALE=3)` 的 R2D 2D-blit**（mesa `tu_clear_blit.cc` `r2d_run` 发射，`BLIT_OP_SCALE` 注释「used for mipmap generation」）。

**完整 blit 参数（第一个 blit，ib1=0x110c48000）**：
```
T4 GRAS_A2D_SRC_XMIN x4   0 / 0xc700 / 0 / 0        (源矩形 X[0,199] Y[0,0])
T7 CP_BLIT                00000003 (BLIT_OP_SCALE)
T4 RB_A2D_BLT_CNTL        07f08300 ; GRAS_A2D_BLT_CNTL 07f08300
T4 TPL1_A2D_BLT_CNTL      20000000 ; SP_A2D_OUTPUT_INFO 0000f41c
T4 TPL1_A2D_SRC_TEXTURE_*  INFO=00500083 SIZE=000080c8 BASE=0x1095cef80 PITCH=0
T4 RB_A2D_DEST_BUFFER_*    INFO=00000083 BASE=0x103d36f80 PITCH=0
T4 GRAS_A2D_DEST_TL/BR     0 / 0xc7
```
- **源** = `0x00000001095cef80`（sysmem GPU VA，非 GMEM）；**目标** = `0x0000000103d36f80`（sysmem）。
- **大小** = 200×1（`SRC_TEXTURE_SIZE` WIDTH=200 HEIGHT=1）。连续 blit 的源/目标地址各前进 0xc80=3200 字节（=200×16Bpp），是**按 200×1 逐行 blit 一张大图**。
- **源/目标 PITCH 寄存器均为 0**：异常（地址步长 3200 说明 pitch 应为 3200），但对「单行 1-row blit」可能无害（pitch 只在多行时用于行间步进）。存疑，非本轮定论。

**CP 实际在推进，blit 不是最终卡点（推翻「CP 卡在 blit」）**：
- `CPROW` 行显示 ring 指针 137.27s `r6c/82` → 137.88s `rb4/ca` → 138.02s `rec/fa` → 138.58s `r128/136` → 139.02s `r158/166`，fence 7→9→11→13→15。CP 穿过了 blit。
- 138.58s `MUYU GX` 首次 `uche=1 sp=1 gpu=1`（3D render 开始），`rbbm=00e61017 s3=00d00000`。
- **真正 wedge**：`MUYU STALL` 从 151s 到 175s `sub=13/40` 冻结（`native_adreno_submit_ibs[0]=13` 不再增长），`err=2`；同时 **CPU0 被 pid 1871 连续占用 33s+**（`0:1871/9→33` 持续递增）——这是软件侧 spin，不是纯 GPU 硬件挂死。

**下一步候选（修正后）**：
1. 定位 submit #13 是什么命令流（对照 fence=15 已 retire 但 submit=13 冻结的错位），dump 它的 IB + CP 状态。
2. 定位 pid 1871 是什么进程（STALL 行已给出 tid，日志里可匹配进程名），判断是它 spin 卡住 submit，还是等 GPU。
3. pitch=0 是否真触发 R2D 引擎挂死（单变量改 pitch 验证），但优先级低于 1/2（blit 已被证明不是最终卡点）。

<!-- appended 2026-11-17 12:13 -->
### 2.29 2026-11-17 20:1x fix253：dump submit #13（最后一次 submit）的完整 IB 命令流（预注册）

**背景（为何做这个）**：fix252 已证 freeze 时 CP 空闲（fence 15 已 retire）、wedge 是软件侧（compositor 停 offer + CPU spin）。故 freeze 时的 CP 现场意义有限；要回答「最后一次 submit 渲染了什么、是否一条正常结束的帧」，得 dump submit #13 提交的所有 IB。

**关键数据（fix252 日志已有，供判读对照）**：
- `submit_ibs[0]=13`（submit() 调用 13 次）、`submit_ibs[1]=40`（累计 40 个 IB buffer）。`MUYU SB` 恰 40 行、`MUYU IBNZ` 恰 13 行，一一吻合。
- 最后一次 submit（#13，`IBNZ iova=0000000127fdf000`，139.10s）提交 **2 个 IB**：
  - i=0：`iova=0x127fdf000`，`cbytes=36c`（220 dword 有效）
  - i=1：`iova=0x127fc3000`，`cbytes=554`
- 这两个 IB 是 turnip 每次 submit 动态分配的 cmdstream（0x127fc000 系列，每次换地址），不是固定 prologue。`ib_log` 只记 buffers[0]，**第二个 IB 从未被看**。

**改动**：`NativeAdrenoSubmit.cpp` 在 ib_log 块后新增 `MUYU SUBD` —— 每次 submit 打印 `sub=<序号> n=<count> fence=<号>`，并对**每个** IB dump 前 32 dword（`MUYU SUBD i=<buf> iova=...:<32 dword>`）。sub 序号 = `native_adreno_submit_ibs[0]`（入口已 +1，1-based）。

**预注册判读**：
- 看最后一次 `MUYU SUBD sub=13 ...` 的两个 IB 开头 opcode：若是 render（Type4 draw state + CP_DRAW_INDX 0x46 / CP_EXEC_CS 等）则 submit #13 是一条正常渲染帧；若是 blit（CP_BLIT 0x2c）则是 mipmap/resolve；若结尾有 CP_EVENT_WRITE7 fence 事件则帧「正常结束」。
- 结合 fence 号映射：SUBD 的 fence 与 STALL 的 fence=15 对照，确认 submit #13 的 fence 是否就是最后 retire 的 15。
- 若 submit #13 的 IB 是正常帧且 fence 已 retire，则问题锁定在「submit #13 之后、#14 之前」的软件侧（compositor 不再调 submit），下一步转向定位 pid 1871 进程。

<!-- appended 2026-11-17 12:27 -->
### 2.30 2026-11-17 20:2x fix253 判读：submit 序列 = prologue + mipmap blit；`live=1/b/b` 铁证 GPU 无 wedge（日志 `logs/vendor_boot_gpu_fix253-logs/muyu-675e8d59`，kernel=175s）

**fix253 完整 submit 序列（SUBD，dump 每次 submit 所有 IB 前 32 dword）**：
```
sub=1 131.47s fence(next)=6  n=1  i0=0x100028000 (prologue)
sub=2 134.52s fence=8        n=8  i0=0x100044000 (prologue) + i1..i7 全 CP_BLIT
sub=3 134.79s fence=9        n=2  两个都是 prologue (0x10002c000 / 0x110cc8000)
sub=4 135.21s fence=10       n=8  prologue(0x11fb02000) + 7 个 CP_BLIT
sub=5 135.41s fence=11       n=2  两个都是 prologue (0x121521000 / 0x100cd2000)
—— 之后 submit 停，sub=5/21 冻结到 175s（这次只到 sub=5，fix252 到 sub=13，停点随机）
```

**命令流解码（权威 opcode，mesa adreno_pm4.xml）**：
- prologue = `CP_NOP(0x10)` + 4×`CP_EVENT_WRITE7(0x46)`（事件 0x18/0x19/0x28/0x33）+ `CP_WAIT_FOR_IDLE(0x26)` + Type4 写 `0x0e17`(UCHE_CACHE_WAYS)/`0xb600` 等。
- blit = `CP_BLIT(0x2c) BLIT_OP_SCALE=3`（mipmap 生成），与 fix252 一致。
- **真正的 draw 不在 prologue 前 32 dword**：`MUYU PKTS` 显示 `draw=4 op38=4(CP_DRAW_INDX_OFFSET) op3f=6(CP_INDIRECT_BUFFER) op22=0` —— draw 在 CP_INDIRECT_BUFFER 指向的 draw_cs secondary IB 里，SUBD 只 dump 了 prologue。

**铁证 GPU 无 wedge（fix253 独有，价值最大）**：
```
135.744s MUYU FW wait=24 to=2 fence=a obs=9 sub=a done=9 hj=9/0/0/0 live=1/b/b fw=b/0
145.772s MUYU FWEDGE sub=a done=9 wait=24 to=2
```
- `live=1/b/b` = fenceProgress 的 live 值：**fsub=11(b)、pret=11(b)** —— CP 在 135.7s 就已写完了 fence 11（最后一次 submit 的 fence）。之后 25s（到 160s）compositor 既不提交、也不 wait（`wait=24` 不变）。
- `FWEDGE sub=a done=9` 是 **stale 快照假象**：`sub/done` 来自 `native_adreno_fence_wait[4/5]`，只在 timed-out wait 时刷新；compositor 停 offer 后不再 wait，计数冻结在 9（fix242 注释早已预判）。
- 结论：**GPU 侧把所有提交的 fence 全跑完了（pret=fsub=11），wedge 是纯软件侧**——compositor 在 submit #5（135.4s）后停止提交新帧 + 停止 wait，CPU 进入 spin。

**CPU spin 进程（STUCK）**：cpu0 tid=102（sec 反复 5+）、cpu2 tid=206、cpu4 tid=217、cpu5 tid=213、cpu6 tid=1873（sec=32）、cpu7 tid=219。对比 fix252 的 cpu0 tid=1871——spin 进程不固定（竞态随机），但 cpu6 的 187x 系列（backboardd 相关）反复出现。

**下一步（根因已锁定软件侧，方向应切到选项 2）**：
1. 定位 spin 线程 tid=102/1873/206/213/217/219 是什么进程，判断谁在 spinlock、等什么。
2. 查 compositor 为什么在 submit #5 后停 offer（Metal 层的 present 循环 / backboardd 的 frame 循环）。
3. GPU 参数方向已彻底闭环，无需再动寄存器。

<!-- appended 2026-11-17 12:33 -->
### 2.31 2026-11-17 20:3x fix254：STUCK 行反查 spin 线程的 pid + 进程名（预注册）

**背景（选项 2：定位 spin 进程）**：fix253 STUCK 只记 `thread_tid`（`thread->thread_id`，全局 thread id，**不是 pid**），日志里无法离线匹配进程。fix231 曾用 `proc_name()` 反查但 hang（sleep 在 process lock）。

**关键 API 甄别（XNU feed xnu-0b4b910d）**：
- `thread_tid(thread)` = `thread->thread_id`（全局递增，非 pid）—— 这就是 STUCK 里的 "tid"。
- `proc_name()` 会 sleep（fix231 hang 的根因），弃用。
- `proc_best_name(proc)` = `p->p_name[0]` 或 `p->p_comm[0]`（**纯字段读取，不 sleep**）✓
- `proc_getpid(proc)` = `p->p_pid`（**纯字段读取**）✓（`proc_pid()` 另有 `proc_require` 审计，弃用）
- `get_threadtask(thread)` = `__pure2` 纯函数 ✓；`get_bsdtask_info(task)` = 返回 task->bsd_info ✓

**改动**（`BootReset.c` stall_census）：新增 `last_thread[8]` 保存 spin 线程指针；STUCK 行从 thread→task→proc 纯字段读取反查，输出改为 `MUYU STUCK cpu=%u tid=%d pid=%d name=%.31s sec=%u`。

**预注册判读**：
- 看 `MUYU STUCK ... pid=%d name=%s`，直接读出 spin 进程名（预期 backboardd / SpringBoard / 某 daemon）。
- 若 name 是 backboardd → compositor 自己 spin；若是 SpringBoard → UI 进程 spin；若 pid=0/kernel_task → 内核线程。
- 对照 fix252/fix253 的 tid（1871/1873/102/206/213/217/219）应能对应到稳定的一两个进程。
- 风险：proc_best_name 读的 p_name 缓冲区在进程销毁时可能短暂无效，但最多读到乱码/旧值，不会 hang（与 fix231 本质区别）。

<!-- appended 2026-11-17 12:45 -->
### 2.32 2026-11-17 20:4x fix254 判读：spin 的是 watchdogd + kernel_task，不是 backboardd/SpringBoard（日志 `logs/vendor_boot_gpu_fix254-logs/muyu-673d1cda`，kernel=175s）

**选项 2 答案（反查 pid/进程名成功）**：
```
[145.87s] MUYU STUCK cpu=4 tid=1874 pid=207 name=watchdogd sec=5
其余 STUCK 全是 pid=0 name=kernel_task（tid 102/204/206/208/210/213/217/219/258）
```

**关键结论（推翻了 fix252/fix253 的「compositor/backboardd spin」假设）**：
1. **watchdogd（pid=207）** 是唯一 spin 的 user-space 进程：submit 停在 137s（sub=9），**3s 后（140s）watchdogd 开始在 cpu4 spin，连续 34s 到 175s**（`4:1874/0→34` 单调递增）。
2. **多个 kernel_task 内核线程**（pid=0）在 spin：cpu6 tid=210（run_len→23）、cpu7 tid=219（run_len→28），从 ~150s 起持续。
3. **backboardd/SpringBoard 根本没出现在 STUCK**——它们的线程处于 WAIT（阻塞等待）而非 RUN（spin），所以 `cpu_active_thread` 采不到。这正是死锁/优先级反转的形态：低优先级持锁者被阻塞，高优先级（watchdogd/内核线程）在 spin 等锁，compositor 在 WAIT 等 fence。

**时间线**：137s submit 停（sub=9/31，fence 15，`live=1/f/f` GPU 已跑完）→ 140s watchdogd 开始 spin → 150s 内核线程 tid210/219 持续 spin → 175s 日志停。91-130s 各 CPU 线程正常轮换（boot 期 daemon 启动），spin 是 137s 后才开始的。

**注意**：日志里 `/usr/libexec/audiomxd[102]` 的 `[102]` 是 **pid=102**，与 STUCK 的 `tid=102`（thread_id=102，kernel_task 内核线程）是**不同命名空间**，纯属数字巧合——再次印证 thread_tid≠pid。

**下一步（fix255，定位 wait_event）**：
1. 在 STUCK 里记录 spin 线程的 `thread->wait_event` + `thread->continuation` + saved PC（`thread->machine.upcb`），看 watchdogd 和内核线程在等什么锁/事件。
2. BootProcessProbe.c 已有这套字段读取能力（`wait/continuation/userPC`，simple_lock_try 保护），可直接复用。
3. 方向已从「GPU 硬件/驱动」彻底转到「内核锁/调度 wedge」。

<!-- appended 2026-11-17 12:49 -->
### 2.33 2026-11-17 20:4x fix255：STUCK 行追加 wait_event / continuation / saved PC，定位 spin 线程在等哪把锁（预注册）

**背景（定位内核级 wedge 的具体锁）**：fix254 已证 spin 的是 watchdogd(pid=207) + 多个 kernel_task 内核线程(pid=0)，且 backboardd/SpringBoard 在 WAIT 而非 RUN。要定位「谁持锁、谁等锁」，需要 spin 线程的阻塞上下文：`wait_event`（阻塞等待的事件）、`continuation`（下次调度的续体函数）、`upcb` 里保存的 PC（内核态上下文）。

**字段读取 API（XNU feed xnu-0b4b910d，均已在 BootProcessProbe.c capture() 同套使用并编译通过）**：
- `th->wait_event`（event64_t，thread.h:392）
- `th->continuation`（thread_continue_t，thread.h:455）
- `th->machine.upcb`（arm/thread.h:107，arm_saved_state_t*）→ `get_saved_state_pc()`（static inline，mach/arm/thread_status.h:549）
- 保护：`simple_lock_try(&th->sched_lock, &thread_lck_grp)`（非阻塞，simple_lock.h:311）+ `ml_set_interrupts_enabled(false)`（arm/machine_routines.h:79）+ `thread_unlock(th)`

**改动**（`BootReset.c` stall_census STUCK 块）：补 include `<kern/simple_lock.h>` + `<arm/thread.h>`；STUCK 行从 `tid/pid/name/sec` 扩为 `tid/pid/name/sec W=%llx C=%llx PC=%llx`。读取在 `simple_lock_try` 保护 + 关中断下完成，try 失败则三字段全 0（不 sleep、不阻塞——规避 fix232/fix231 的 hang）。

**预注册判读**：
- watchdogd 的 `W/C/PC`：若 W 是某锁地址 + C 是 `turnstile`/`ml_set_interrupts` 相关续体 → 它在 spin 等一把具体锁；PC 落点可用 nm 反查符号名。
- kernel_task 线程（tid 210/219）的 `W/C/PC`：内核线程 spin 通常是 scheduler/simplelock 或 idle 的 continuation。
- 若三字段全 0（try 失败）→ 线程 sched_lock 竞争激烈，间接说明它正被高频率调度，本身也是信号。
- 风险：RUN 态线程的 wait_event 可能是上一次阻塞的残留值（非当前等待），需结合 PC 落点交叉判断，避免重蹈「stale 快照」误读。

<!-- appended 2026-11-17 13:02 -->
### 2.34 2026-11-17 21:0x fix255 判读：spin 的内核线程=idle 线程，系统是「集体停滞」不是「锁 wedge」（日志 `logs/vendor_boot_gpu_fix255-logs/muyu-6751d0a1`，kernel=477s）

**核心铁证（fix255 独有）**：
```
[370.0s] MUYU STUCK cpu=4 tid=217 pid=0 name=kernel_task sec=5 W=0 C=fffffff00732aab8 PC=0
```
`C=fffffff00732aab8` 用 nm 反查 = **`_idle_thread`** 符号。即：被 census 采到「连续 5s spin」的内核线程，其 continuation 是 idle 线程体——它们就是**空闲线程**，CPU 真的没活干，不是「spin 等锁」。

**推翻了 fix254 的结论**：
- fix254 以为「watchdogd + kernel_task 内核线程 spin 等锁 = 优先级反转」。
- fix255 铁证：64 条 STUCK 里，59 条是 kernel_task 且 `W=0 C=0 PC=0`（wait_event=0 说明没在等任何事件、upcb=0 说明从没进过用户态、continuation 或 0 或 `_idle_thread`）。**这些是 idle，不是等锁的线程**。
- 唯一非 idle 的 spin：watchdogd（148.3s，`PC=100f36b0c` 用户态）和 launchd（105.7s，`PC=100869968` 用户态），各只出现一次 sec=5，且不持续——是 boot 期正常忙等，不是死锁点。

**系统真实形态（重新定性）**：
- 139s submit 停 sub=9（fence=15），141s `live=1/f/f`（GPU 把 fence 15 全跑完），之后**系统集体停滞**：所有用户态线程（backboardd/SpringBoard/compositor）进入 WAIT，CPU 上只剩 idle 线程空转，一直持续到 477s（watchdog 咬）。
- 这不是「某个线程 spin 卡死」，而是「**所有该干活的线程都在等一个永远不会来的东西，系统陷入集体 idle**」。

**排除一个干扰项（sandbox deny AGXDeviceUserClient）**：
- fix255 日志里 backboardd(58)/mediaserverd(29) 反复 `sandbox deny iokit-open-user-client AGXDeviceUserClient`，`MUYU OPEN res=e00002e2`（=kIOReturnNotPermitted）。
- 对照 fix221（能跑 6 帧）/fix240/fix243/fix255：**deny 次数都是 7-9 次**，一直存在 → 是背景噪音（backboardd 的 sandbox profile 从不授权直接 open 这个 client，正常路径走别的中介），**不是停帧根因**。

**下一步（fix256，真正的关键问题变了）**：
- 根因问题是「**backboardd 在 WAIT 什么**」（不是「spin 线程等什么锁」）。fix255 的 STUCK 只采 RUN 态 spin 线程，采不到 WAIT 的 backboardd。
- fix256 应：census 里专门 dump backboardd（+SpringBoard）的线程状态 + `wait_event` + `continuation` + upcb，读它在等哪个事件/锁。
- BootProcessProbe.c 已有这套字段读取能力，可加一个「按进程名定向采样」或在 stall_census 里直接对 backboardd 的 task 做字段读取。

<!-- appended 2026-11-17 13:10 -->
### 2.35 2026-11-17 21:1x fix256：dump backboardd/SpringBoard 的 WAIT 线程 wait_event（预注册）

**背景（fix255 的转折）**：fix255 铁证 spin 的内核线程=idle（`_idle_thread`），系统是「集体停滞」（所有用户线程 WAIT、CPU 空转），不是「锁 wedge」。根因问题从「spin 线程等什么锁」变成「**backboardd 在 WAIT 什么**」。fix255 的 STUCK 只采 RUN 态 spin 线程，采不到 WAIT 的 backboardd。

**复用现有 worker（关键，不新开线程）**：BootProgress.c `process_monitor` 线程（`boot_process_probe`，独立于 watchdog 的 MAXPRI_KERNEL 线程）每 2s 调 `boot_process_capture()` → `capture()` 已遍历 backboardd/SpringBoard 的 task->threads（task_lock_try + simple_lock_try + 关中断保护），但只取第一个线程、且结果只进 UI 不进 msgbuf。

**改动**（`BootProcessProbe.c` capture()）：对 index==1(backboardd)/index==2(SpringBoard)，遍历线程时额外收集**每个 TH_WAIT 态线程**（最多 8 个）的 `{tid, state, sched_pri, wait_event, continuation, upcb PC}`，循环后 printf 到 msgbuf：`MUYU WAIT <name> p<pid> tid=%llu st=%x pri=%d W=%llx C=%llx PC=%llx`。

**预注册判读**：
- `W`（wait_event）：非 0 = 在等某个事件/锁地址（内核态可反查符号）；0 = 可能 mach_msg 等 IPC 或等待无显式 event。
- `C`（continuation）：内核态续体函数，nm 反查符号 → 区分 `mach_msg_continue`（等 IPC）/`turnstile`（等锁）/fence 等。
- `PC`（upcb）：用户态 PC，反查是哪个系统调用阻塞。
- 对照关键问题：backboardd 是在等 GPU fence（live=1/f/f 已 retire，若还等 fence 则矛盾）、还是等 mach_msg（等 render server 消息）、还是等某把锁（优先级反转）。

<!-- appended 2026-11-17 13:24 -->
### 2.36 2026-11-17 21:2x fix256 第一版零输出修正：process_monitor 从未启动 → 改自建 worker 线程

**fix256 第一版失败原因（重要教训）**：第一版在 `BootProcessProbe.c capture()` 里加 "MUYU WAIT" printf，寄望 BootProgress.c 的 `process_monitor` worker（每 2s 调 boot_process_capture）带上它。上机结果 **MUYU WAIT 零输出**。查证：`boot_progress_start()` 和 `boot_progress_init()` 在**整个内核里没有任何调用点**（grep 全盘仅定义无调用），boot arg `boot-progress` 从未传入（build-gpu-fix.sh 只传 sheng-diag-export=70），所以 process_monitor 线程从未启动，boot_process_capture() 从未执行。日志无 "PE initialized"/"PROC" 任何 boot progress 痕迹佐证。

**修正（fix256 第二版）**：不依赖 boot progress，在 `BootReset.c boot_reset_watchdog()` 里（创建 wdt_thread 后）新开独立 `diag_waiters_thread`（BASEPRI_KERNEL，非 MAXPRI_KERNEL），每 2s 调 `boot_process_capture()`。关键安全理由：proc_iterate 会 sleep 在 proc_list_lock，**不能放 wdt_thread**（MAXPRI_KERNEL，sleep 被持锁者阻塞 = watchdog 误咬，重蹈 fix231），独立普通优先级线程即使阻塞也不影响 ping。`nprocs>0` 门控 + capture() 自身 boot_process_busy 防重入。

**复用 BootProcessProbe.c 的 capture()（第一版已加的 MUYU WAIT printf 保留有效）**：capture() 对 index==1/2(backboardd/SpringBoard) 收集每个 TH_WAIT 线程的 {tid,state,pri,wait_event,continuation,pc} 并 printf。worker 启动于 boot_reset_watchdog（~boot 早期首个 tick，进程子系统已初始化）。

<!-- appended 2026-11-17 13:36 -->
### 2.37 2026-11-17 21:3x fix256b 判读：backboardd 阻塞在正常 IPC/锁原语，无「等 GPU」线程（日志 `logs/vendor_boot_gpu_fix256b-logs/muyu-67486819`，kernel=176s）

**fix256b 成功捕获 332 条 `MUYU WAIT`**（backboardd pid=57 / SpringBoard pid=26 的每个 TH_WAIT 线程）。

**反查内核 continuation 符号（nm）**：
| continuation | 符号 | 含义 |
|---|---|---|
| `fffffff00772a004` | `_workq_unpark_continue` | GCD workqueue 线程空闲等新工作 |
| `fffffff0072d2274` | `_ipc_mqueue_receive_continue` | **mach_msg 接收，等 IPC 消息** |
| `fffffff007335fbc` | `_semaphore_wait_continue` | 信号量等待 |
| `fffffff00700620c` | `_semaphore_event` | 信号量 wait event |
| `fffffff0077aaea4` | `_ulock_wait_continue` | **用户态锁（ulock）等待** |

**关键结论（三重印证 GPU 侧正常）**：
1. backboardd 的线程（tid 388/613/618/655/677/894/901/909/956）分别阻塞在 mach_msg 收消息、semaphore_wait、workqueue 空闲、ulock_wait——**全是正常的进程阻塞原语，没有任何线程在等 GPU fence / IOGPU 事件 / turnstile**。
2. 印证 fix253（live=1/f/f GPU fence 全 retire）+ fix255（idle 线程铁证）：**GPU 侧完全正常，停帧是纯软件侧**。
3. submit 停 sub=5（136.5s，fence=11），之后 backboardd 线程照常 WAIT（diag 线程持续到 175.6s、watchdog STALL 持续到 175s，都活着，**无 proc_list_lock 死锁**），但**没有任何线程在 RUN 态推进渲染循环**。

**根因定性（方向彻底转向用户态）**：不是「backboardd 等 GPU」，而是「**backboardd 的 compositor 渲染循环停止发起新渲染工作**」——backboardd 的线程都在等用户态的 IPC/锁，但没有线程被唤醒去提交下一帧。可能是一个用户态死锁（某线程持锁阻塞、另一个线程 ulock_wait 等它），或渲染循环在等一个永不来的事件。

**下一步候选**：
1. 反查用户态 PC（backboardd `PC=1dd7c8ad4/1dd7c88e8`、SpringBoard `PC=1bb48bdf0`）—— 从 payload 里取 SpringBoard/backboardd 二进制 + slide，定位阻塞在哪个用户态函数。
2. 聚焦 backboardd 的 `ulock_wait_continue` 线程（tid=655，136.7s st=41），判断是不是用户态互斥锁死锁。
3. 对照 fix219（能跑 18 帧）vs fix250+（只 3-5 帧）的 present() 改动，查 compositor 渲染循环停的原因。

<!-- appended 2026-11-17 14:42 -->
### 2.40 2026-11-17 22:4x fix258（用户态注入的等价实现）：内核侧 dump 阻塞线程完整符号栈（预注册 + 上机中）

**为什么不是传统 dylib 注入 / LLDB**：内核自编译 ≠ 用户态越狱，backboardd/SpringBoard 有 AMFI 保护，LLDB attach 系统进程被拒。等价实现 = 复用 fix257 已打通的「跨任务读用户内存 + dyld 镜像定位」链路，把 bt_walk 回溯出的 frame 链也落日志 + 离线符号化。

**fix258 改动**（`UniXNU-muyu-17/package/BootUiTraceCore.h` + `BootUiTraceProbe.c`）：
1. `struct bt_entry` 加 `uint64_t tid; unsigned state;`（采样时记录 `thread_tid(thread)` + `thread->state`）。
2. `resolve_pc_images()` 在 MUYU IMGINFO 之后、infoArray 检查之前，对**每个 TH_WAIT 线程**（`state & TH_WAIT`，TH_WAIT=0x01）printf 一行：
   `MUYU STACK <tag> p<pid> tid=<tid> st=<state> pc=<pc> lr=<lr> e<err> f=<f0>,...,<f7>`
   —— f0..f7 是 bt_walk（fp 链回溯）出的 8 个返回地址（原始运行时地址，含 slide）。
3. 只 dump TH_WAIT（阻塞）线程，避免 RUN 态 stale 帧淹没 msgbuf。

**离线符号化工具**（新建 `tools/stack-symbolicate.py`）：读 msgbuf 的 MUYU IMGINFO 拿 slide → 每个 STACK 地址减 slide → 全缓存定位归属镜像 → LC_SYMTAB 符号化 → 打印完整调用栈。
用法：`tools/stack-symbolicate.py --cache out/dsc-21H461/ --msgbuf logs/<run>/muyu-*/msgbuf.txt --tag B`

**§2.39 勘误（已就地修正）**：初版把 `0x7bdc` 判 `_thread_policy_set+0x48`、`0x7b8c` 判 `_mach_vm_region_recurse+0x210` 是手算 slide 减法错；正确为 `___ulock_wait+0x8`、`___psynch_mutexwait+0x8`（脚本精确计算）。补 `___psynch_cvwait`、`___semwait_signal`。st=41 线程的 PC/continuation 三者自洽（`___ulock_wait+0x8` ↔ `_ulock_wait_continue`）。

**镜像**：`fw/vendor_boot_gpu_fix258.img` sha256 `c11a39a3947836e3128f5b760ba678e8834b8c4a9c067406c28ae37e73183813`（kernel.macho sha256 `a80a4b3c...`）。

**预期**：`MUYU STACK B p58 tid=600 st=41 ...` 给出 st=41 ulock 线程的完整 8 帧栈 → 离线符号化 → 看「谁在哪个用户函数里调 `__ulock_wait2` 等锁」→ 定位渲染循环停摆的用户函数。

<!-- appended 2026-11-17 14:59 -->
### 2.41 2026-11-17 22:5x fix258 上机判读（决定性）：根因 = SpringBoard 主线程在 BoardServices 同步 XPC 上死锁（日志 muyu-674371b5，kernel=175s，watchdog 90s 咬合）

**slide = `0x3c04000`**（本次 boot，再次印证 slide 每次随机、离线不可预知）。

**本地符号还原 `<redacted>` 的正道**：dyld 缓存 LC_SYMTAB 把非导出符号 n_strx 全指向 `<redacted>`；真名在 `.symbols` 子缓存（`dyld_shared_cache_arm64.symbols`，685MB）。解析法：`.symbols` 头（`dyld_v1 arm64`）→ `localSymbolsOffset`(@0x48)=0x4000 → `dyld_cache_local_symbols_info`（6×u32 @0x4000）→ entry 数组（**16 字节** `dyld_cache_local_symbols_entry_64`，`<QII`，dylibOffset u64+nlistStart u32+nlistCount u32）→ nlist_64 数组 + 字符串池。**entry[i] 与主缓存 images[i] 顺序一一对应**（entriesCount=3354=imagesCount），nlistStartIndex 连续无重叠。据此还原 Foundation/FrontBoard/KeyboardArbiter/BoardServices 等全部私有符号。

**SpringBoard 主线程 tid=316 从 142.9s 到 watchdog 咬合（175.5s），32s 纹丝不动**，卡死栈（libsystem_kernel 内 trap 桩的 +0x8 语义见 §2.39，帧链经 local symbols 还原）：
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

**次级阻塞链**（submit 停 sub=5 @136.5s 后的静止态，全部是「等主线程/等回复」）：
| 线程 | 阻塞点 | 语义 |
|---|---|---|
| S tid=1514 (×14) | `dispatch_sync_f_slow` → `____os_state_request_for_self_block_invoke` | dispatch_sync 等主队列 |
| S tid=1525 (×13) | `dispatch_sync_f_slow` → `-[_UIKeyboardArbiterHost _createSceneWithIdentifier:]` | KeyboardArbiter 等主队列 |
| S tid=1524 (×14) | `NSXPCConnection _sendSelector:withProxy:arg1:` → mach_msg | 同步 XPC 等回复 |
| S tid=1523 (×1) | `dispatch_once_wait` → `+[FBProcessManager _sharedInstanceCreateIfNeeded:]` | FrontBoard 单例初始化 |
| B tid=622 (×16) | `dispatch_group_wait` / `NSXPCConnection _sendSelector:...` | 同步 XPC 等回复 |

**最终定论（四重铁证闭环）**：
1. GPU 健康（fix253：live=1/f/f、fence 全 retire、无 wedge/SMMU fault）；
2. 内核无锁 wedge（fix255：spin 的是 idle 线程，非等锁）；
3. 用户线程全在正常阻塞原语（fix256b/257：无任何线程等 GPU fence/MTL/AGX/IOSurface）；
4. **主线程卡死在 BoardServices 同步 XPC（fix258）**。

⇒ **根因 = SpringBoard 主线程在「创建某个 BoardServices XPC 服务代理」（`+[BSXPCServiceConnectionProxy createImplementationOfProtocol:forClass:withName:]`）时，同步 XPC 握手（`sendSynchronouslyWithError:` → `xpc_connection_send_message_with_reply_sync`）永远得不到回复，主线程死锁 → 主队列停止 drain → 渲染/事件循环（CADisplayLink/CA::Transaction/UI 提交）全面停摆 → 卡在启动画面进不了桌面。**

**不是 GPU、不是内核、不是显卡驱动、不是 compositor 硬件。是 SpringBoard 用户态一个跨进程 XPC 同步握手死锁。**

**下一步（若要继续，唯一方向）**：定位「目标服务是谁」+「回复为何不来」——fix259 在探针里 dump `createImplementationOfProtocol:forClass:withName:` 的 `withName:` 参数（服务名字符串，读 x0/x2 或消息对象 serviceName 字段），或反汇编其上层调用者（SpringBoard 哪个启动模块在连这个服务）。

<!-- appended 2026-11-17 15:08 -->
### 2.42 2026-11-17 23:0x fix259（定位「目标服务是谁」）：dump 主线程完整 32 帧 + 寄存器（预注册）

**背景**：fix258 定位到 SpringBoard 主线程卡死在 `+[BSXPCServiceConnectionProxy createImplementationOfProtocol:forClass:withName:]` 的同步 XPC 握手。但 STACK dump 只输出了 `samples[i].frames[8]`（bt_walk 8 帧），主线程的 `bt_walk_n(...,32)` 结果存进了 `draft_main[role].frames[32]`，却只显示在 BootProgress 屏幕调试 UI，**没进 msgbuf**——所以 f8+（SpringBoard.app 调用者）丢失。

**fix259 改动**（`BootUiTraceProbe.c`）：
1. `MUYU STACK` 行追加 `r=%llx×8`（x0–x7 保存寄存器，主线程卡 mach_msg 时 x0=msg 缓冲区指针）。
2. 新增 `MUYU MAIN32 <tag> p<pid> <f0> <f1> ... <f31>`：dump `draft_main[role].frames[32]`（bt_walk_n 主线程完整回溯），离线符号化 f8+ 定位「SpringBoard 哪个启动模块在创建哪个 BSService 代理」。

**离线链路（无需再上机即可推进的部分）**：
- BoardServices = 缓存 idx 117（base 0x19f478000，nlist[1994810:+2014]）。关键符号：`_sendSynchronously:`=0x19f47c310、`sendSynchronouslyWithError:`=0x19f4964f4、`createImplementationOfProtocol:forClass:withName:` 的 block_invoke 系列=0x19f47b28c/0x19f49fc44…。ivar：`BSXPCServiceConnectionMessage._completion/_replyQueue/_notification`、`BSXPCServiceConnectionProxy._connection/_underlyingConnection/...`。
- `_sendSynchronously:` 反汇编（0x19f47c310 起）：通过全局量 + self 的 ivar 取 xpc_connection，`blr x8` 发同步消息 → mach_msg 等回复。message 无 connection ivar，连接来自全局/单例。

**预期**：`MUYU MAIN32 S p27 ...` 给出主线程 f0–f31 → 离线符号化 f8+ → 定位 SpringBoard.app 里调用 `createImplementationOfProtocol:forClass:withName:` 的模块/方法 → 反汇编该调用点还原 withName 服务名（NSConstantString）→ 确定「哪个服务握手卡住」+「为什么回复不来」。

<!-- appended 2026-11-17 15:18 -->
### 2.43 2026-11-17 23:1x fix259 上机判读（根因彻底定论）：SpringBoard 主线程在 SBHIconManager 初始化时同步连接 chronod 握手卡死（日志 muyu-673fc2ad，kernel=175s）

**slide = `0x6828000`**（第三次 boot，slide 再次不同，铁证 slide 每次随机）。

**主线程 32 帧（`MUYU MAIN32`，bt_walk_n 回溯）完整符号化**——f8+ 揭示 SpringBoard 实际调用者（SpringBoard.app 主二进制只是 118KB stub，实码在共享缓存 `SpringBoard.framework/SpringBoard`，local symbols 可还原）：
```
f5  -[BSXPCServiceConnectionMessage _sendSynchronously:]                  (BoardServices)
f6  -[BSXPCServiceConnectionMessage sendSynchronouslyWithError:]
f7  +[BSXPCServiceConnectionProxy createImplementationOfProtocol:forClass:withName:]_block_invoke
f8  ChronoServices::-[CHSChronoServicesConnection _subscribeToExtensions]_block_invoke
f11 ChronoServices::-[CHSChronoServicesConnection _subscribeToExtensions]
f12 ChronoServices::-[CHSServerSubscription _lock_createServerSubscriptionIfNecessary:]
f14 ChronoServices::-[CHSServerSubscription subscribeWithResult:error:]
f15 ChronoServices::-[CHSWidgetExtensionProvider _lock_loadContentInitiallySynchronouslyIfNecessary]
f16 ChronoServices::-[CHSWidgetExtensionProvider registerObserver:]
f17 SpringBoardHome::-[SBHIconManager init]                               ★主屏幕图标管理器
f18 SpringBoard::-[SBIconController initWithMainDisplayWindowScene:...]   ★图标控制器
f20 SpringBoard::-[SBUIController init]                                   ★UI 控制器
f22 SpringBoard::-[SpringBoard _completeStartupAfterMainSceneConnect:]    ★启动收尾
f27 UIKitCore::+[UIScene _sceneForFBSScene:create:withSession:connectionOptions:]
f31 FrontBoardServices::-[FBSWorkspace _calloutQueue_executeCalloutFromSource:withBlock:]
```

**根因（最终定论）**：SpringBoard 主线程在启动 UI 初始化 `-[SBUIController init]` → `-[SBIconController ...]` → `-[SBHIconManager init]` 阶段，通过 `-[CHSWidgetExtensionProvider registerObserver:]` 注册 Widget 扩展观察者，触发 `_lock_loadContentInitiallySynchronouslyIfNecessary`（**同步**加载桌面小组件内容），进而 `_subscribeToExtensions` → `createImplementationOfProtocol:forClass:withName:` 创建 **chronod（ChronoCore/ChronoServices 守护进程）** 的客户端代理，`xpc_connection_send_message_with_reply_sync` 同步握手**永远得不到回复** → 主线程死锁 → 主屏幕图标管理器永远初始化不完 → **进不了桌面**。

**服务名**（ChronoServices `__cstring` 提取，chronod 提供）：`com.apple.chronoservices`（主）/ `com.apple.chrono` / `com.apple.chronod.startup`。chronod[107] 于 128.7s 启动（日志 `ChronoCore.framework/Support/chronod[107] ==> temporary-sandbox`），并有 `Sandbox: chronod(107) deny(1) sysctl-read vm.task_no_footprint_for_debug`。

**因果链重排（修正 §2.41 的因果）**：渲染停摆（submit 停 sub=5 @136.5s）与主线程卡死（142.9s）并非「主线程卡死→停 offer」的简单因果。真实顺序：SpringBoard 主线程在 142.9s 走到 `SBHIconManager init` 的 Widget 订阅这一启动步骤 → 同步 XPC 连 chronod 卡死 → 主线程/主队列停 → UI 不再驱动 → backboardd 无新内容合成 → 停 offer。**根因是用户态跨进程 XPC 握手死锁（SpringBoard↔chronod），GPU/内核/显卡驱动/compositor 硬件全部无辜。**

**下一步（唯一方向）**：把 chronod（p107）加入采样范围（fix260），dump chronod 主线程栈，看它为什么没回复握手（卡在启动？等 SpringBoard？沙盒 deny？）。备选：临时让 SpringBoard 跳过 Widget 订阅（非易事，闭源），或排查 chronod 的沙盒 `sysctl-read` deny 是否阻断其服务初始化。

<!-- appended 2026-11-17 15:25 -->
### 2.44 2026-11-17 23:2x fix260（追 chronod 那半边）：把 chronod 加入采样范围（预注册 + 上机中）

**动机**：§2.43 已锁定 SpringBoard 主线程同步连 chronod 握手卡死，但要回答「为什么 chronod 不回复」，必须看 chronod 自己的线程栈。

**第一次尝试（boot-arg 路线，失败）**：想用内核已 plumb 的 `boot-ui-focus3=chronod` boot-arg 把 chronod 顶进 index3 槽位，无需改内核。但 `unixnu build payload` 报 `the kernel command line is 1033 bytes; the limit is 1016`，且产物 sha256 与 fix259 完全相同（`58a2cd68...`）——证明 boot-arg 被截断丢弃（加在末尾，超限 17 字节被砍）。内核命令行早已顶到 1016 字节上限，加不进任何参数。

**第二次尝试（内核代码路线，采用）**：直接改 `BootProcessProbe.c`：
```c
static unsigned trace_slot[10]={0,1,1,1};   // 原 {0,1,1}
static const char *targets[]={"launchd","backboardd","SpringBoard","chronod", ...};  // index3: PreBoard→chronod
```
- chronod 落到 index3 → role2 → tag `'T'`（`"BSTU"[2]`）。
- PreBoard 是 pre-SpringBoard 启动画面进程，与本问题无关且此前未追踪，替换无损失。
- 彻底绕开命令行长度限制，且 chronod 以后每次 boot 都被采样，可复现。

**预期日志**：`MUYU IMGINFO T p107 ...`、`MUYU STACK T p107 ...`（chronod 阻塞线程 8 帧）、`MUYU MAIN32 T p107 ...`（chronod 主线程 32 帧）。离线用 `tools/main32-symbolicate.py --tag T`（.symbols local symbols 还原私有符号）判读 chronod 为何没回复：① 卡在自身启动；② 等 SpringBoard（跨进程死锁）；③ 沙盒 `sysctl-read deny` 阻断服务初始化。

**内核改动**：`UniXNU-muyu-17/package/BootProcessProbe.c`（targets[3]=chronod + trace_slot[3]=1）。

<!-- appended 2026-11-17 15:37 -->
### 2.45 2026-11-17 23:3x fix260 上机判读（根因升级为跨进程同步 XPC 死锁链）：chronod 主线程自己也卡在 ActivityKit 同步握手（日志 muyu-672f2fe7，kernel=177s）

**slide = `0x19c1c000`**（第四次 boot，slide 再次不同）。chronod 本次 pid=106（tag `'T'`，落到 index3/role2）。

**实现**：`BootProcessProbe.c` 把 `targets[3]` 从 PreBoard 换成 `chronod`、`trace_slot[3]=1`（内核代码改动，非 boot-arg——见 §2.44 命令行超限失败）。chronod 从此每次 boot 都被采样：16×IMGINFO / 16×MAIN32 / 87×STACK。

**chronod 主线程 32 帧（稳定态，f0 内层→f31 外层）**：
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

**决定性时间线**（MAIN32 帧数 + f0 演变）：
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
1. chronod[106] / liveactivitiesd[105] 均 127.7s 以 temporary-sandbox 启动，都有 `Sandbox deny(1) sysctl-read vm.task_no_footprint_for_debug`（通常非致命）。
2. chronod 主线程启动序列（dyld→ActivityUIServices→UIKit 准备/设备配置）走到 ActivityKit 初始化时，`createImplementationOfProtocol:forClass:withName:` **同步**连 ActivityKit/Live Activities 服务（候选 `com.apple.liveactivitiesd.xpc.ActivityClient` → liveactivitiesd），`xpc_connection_send_message_with_reply_sync` **永远等不到回复** → 140.4s 起主线程死锁 35s。
3. chronod 主线程死锁 → 永远没走完启动、永远没进入 XPC 监听态 → **无法回复任何 XPC 请求**。
4. SpringBoard 主线程 142.9s 在 `SBHIconManager init`→`CHSWidgetExtensionProvider registerObserver:`→`_subscribeToExtensions`→`createImplementationOfProtocol:...` 同步连 chronod，`sendSynchronouslyWithError:` **永远等不到回复** → 主线程死锁 → 主队列停 → UI 不驱动 → backboardd 无内容合成 → 停 offer → 卡在启动画面进不了桌面。

**因果链（完整）**：`SpringBoard 主线程 ⇄ chronod 主线程 ⇄ ActivityKit/liveactivitiesd`，多跳「启动期同步 XPC 握手」链式死锁。chronod 是卡住的中间跳（140.4s 先卡），SpringBoard 是被它拖累的末跳（142.9s 后卡）。

**不是 GPU、不是内核、不是显卡驱动、不是 compositor 硬件。是用户态「启动期跨进程同步 XPC 握手」链式死锁（SpringBoard↔chronod↔ActivityKit/liveactivitiesd）。** 六重铁证闭环（fix253→fix260）。

**下一步（唯一方向）**：fix261 把 liveactivitiesd 加入采样（同法 targets[4]=liveactivitiesd），看它是否也在同步连某个服务（形成闭环 deadlock 环）还是单纯没起监听。若成环，环的另一端大概率是 SpringBoard/chronod 之一（典型 iOS 启动死锁：daemon 间同步握手互相等待）。

<!-- appended 2026-11-18 00:05 -->
### 2.54 2026-11-18 08:1x fix265（真正的收口·发现「早期祸根」并修复）：死锁环是 sheng 上游已知问题，禁用机制在迁移中断了

**用户的关键洞察（一针见血）**：别人移植的 iOS 即使 GPU 没修，大多数系统应用都能打开；这个项目却连设置都打不开。这不是 GPU 问题，是更早埋下的祸根。

**追查结果（铁证）**：这个「启动期同步 XPC 死锁环」**不是新发现**——sheng 上游在移植早期就撞见了它，并已用「禁用 daemon」解决，但 muyu-17 迁移到共享 UniXNU 树时，禁用机制**静默失效**，环重新浮现。

**上游的原始记录**（`package/BootWatchdogPolicy.c` 注释 + `docs/LAUNCHD-DISABLED.md`）：
- `BootWatchdogPolicy.c:19`：*"hardware stacks show identityservicesd, contextstored and locationd in a cycle of synchronous XPC waits. A disabled job makes its Mach service lookups fail instead of hang."*
- 上游解法：`sheng-lite=1` 把 21 个 daemon（含 `com.apple.locationd`）写进 `/private/var/db/com.apple.xpc.launchd/disabled.plist`，让它们的 Mach service **查找失败**（iOS 框架有「服务不存在」的降级路径）而非挂起。STATUS.md 明确记录 17 线当时「the desktop, CPU-composed at ~1.4 fps; touch works」——**能进桌面**。

**祸根的精确定位**（`patches/xnu/zzzzzzzz-braveark-watchdog-policy.patch`，2026-11-10）：这个 patch 把 `kern_exec.c` 里 `sheng_boot_watchdog_policy()` 调用点的门控从 `#if defined(XNU_BOOT_PROGRESS) && XNU_BOOT_PROGRESS` 改成了 `#if defined(XNU_WATCHDOG_POLICY) && XNU_WATCHDOG_POLICY`，并把 panic 降级为 printf。但**共享 UniXNU 构建脚本从不定义 `XNU_WATCHDOG_POLICY`**（全 bsd/osfmk 只有这一处引用，无定义处；`build-xnu-4k-baseline.sh` 只传 `-DXNU_BOOT_PROGRESS=$BOOT_PROGRESS`，且 kernel.py 把 `XNU_BOOT_PROGRESS` 强制设 0）。于是调用点被编译掉——函数体仍在（`BootWatchdogPolicy.o` 链接进 kernel.macho，strings 可见 `sheng_boot_watchdog_policy`），但**永不被调用**。

**三重失效叠加**：
1. `board.toml` 里 `sheng-lite=1` 已被注释掉（fix160 清理死参数）；
2. 即使不注释，`XNU_WATCHDOG_POLICY` 宏未定义 → 调用点编译掉；
3. 即使改回 `XNU_BOOT_PROGRESS`，kernel.py 也把它强制设 0 → 门控仍 false。

结果：locationd 等环成员被「恢复启用」→ 死锁环重现 → SpringBoard 卡死 → 进不了桌面（连设置都打不开，因为桌面都没进）。

**这解释了 fix253→fix264 整整 12 轮为什么一路在追一个「已被上游解决过」的环**：接手时没人知道禁用机制曾经生效又失效。

**fix265 修复（两处）**：
1. `kern_exec.c` 调用点：去掉 `#if XNU_WATCHDOG_POLICY` 门控，让 `sheng_boot_watchdog_policy()` 在 `#if XNU_OWNER_DATA_MOUNT` 块内**无条件调用**（函数自身有 early-return：无 policy boot-arg 时零行为）。patch 已同步改写 `zzzzzzzz-braveark-watchdog-policy.patch`。
2. `board.toml`：加 `sheng-disable-jobs=com.apple.locationd`——精准禁用 locationd（环的闭合节点，它等 SpringBoard 的 BoardServices），而非上游的 21 项全禁（全禁会导致设置缺 bluetoothd/CommCenter/identityservicesd 而打不开）。

**为什么禁 locationd 而不是别的节点**：环 `SpringBoard→chronod→liveactivitiesd→contextstored→locationd→SpringBoard`，locationd 是唯一「等回 SpringBoard」的节点（反向边），禁它一个即断环，副作用最小（仅定位降级，不影响设置/UI 核心）。上游禁 identityservicesd+locationd 是双保险；先试最小集 locationd，若不够再补 identityservicesd（`sheng-disable-jobs=com.apple.locationd,com.apple.identityservicesd`）。

**与 fix264 的本质区别**：fix264 的「5s 超时」让「同步 XPC 等 reply」**超时失败**，而 iOS 启动期 init 没有超时降级分支 → 崩溃循环。fix265 的「禁用 daemon」让「Mach service **查找**」**立即失败**，而 iOS 框架本来就处理「服务不存在」→ 优雅降级。同一症状，后者是框架设计内路径。

**回退 fix264**：`git checkout` 已回退 `osfmk/ipc/mach_msg.c`，`muyu-sync-ipc-deadlock-break.patch` 已删除。

**验证目标**：刷机后 locationd 不再启动 → contextstored 的 CoreMotion 查找失败降级 → liveactivitiesd/chronod/SpringBoard 逐个完成握手 → **进桌面**（watchdog 不再咬合，或 msgbuf 里出现 `sheng watchdog launch policy: 0` 及 launchd 跳过 locationd 的记录）。

<!-- appended 2026-11-18 00:18 -->
### 2.55 2026-11-18 08:1x fix265 上机判读（调用点修复生效、locationd 成功禁用，但环未解开——暴露出更核心的 SpringBoard ⇄ chronod 直接互等）：日志 muyu-6744e338，kernel=175s，watchdog 233s 咬合，slide=0x19fc4000

**调用点修复已验证生效**：msgbuf 里 `[92.05] sheng lite mask: 0x2` —— `sheng_boot_watchdog_policy()` 终于被调用了（fix264 之前被 `XNU_WATCHDOG_POLICY` 门控静默编译掉）。且本次 boot **locationd 零采样**（无 IMGINFO/STACK/MAIN32 的 `'V'`），`locationd[` 在整个 msgbuf 里完全不出现 —— 禁用成功。

**但死锁环没有解开**，反而在「locationd 被移除后」暴露出一个**更核心、更直接的 AB-BA 互等环**。本次 boot 三方主线程冻结栈（f0 均为 `1e57481b0` = mach_msg 等 reply）：

| 进程 | pid | 卡死时刻 | 冻结栈（关键帧） | 等谁 |
|---|---|---|---|---|
| SpringBoard | 27 | 140.9s | `CHSChronoServicesConnection _subscribeToExtensions` → BoardServices `_sendSynchronously` | **chronod**（ChronoServices） |
| chronod | 141 | 136.2s | `ActivityKit` 初始化 → `BSXPCServiceConnectionProxy createImplementationOfProtocol:forClass:withName:` → `_sendSynchronously` | **SpringBoard**（BoardServices） |
| liveactivitiesd | 101 | 128.7s | `CoreDuetContext objectForContextualKeyPath:synchronous:` | **contextstored**（CoreDuetContext） |

**新发现（方向性）**：`SpringBoard ⇄ chronod` 是**直接双向互等**——SpringBoard 在 `SBHIconManager init` 阶段同步订阅 chronod 的 Widget 扩展，而 chronod 在 `ActivityKit` 框架初始化阶段同步连 SpringBoard 注册 Activity 场景（`BoardServices`）。这是 iOS 上典型的 AB-BA 启动死锁：双方主线程都在「进监听循环前同步等对方」，谁也进不了监听态。locationd 根本不在这个环上——它只是 fix262/263 观察到的「外围链」（contextstored→locationd 的 CoreMotion）的末端。

**为什么 fix265 禁 locationd 无效**：上游 `BootWatchdogPolicy.c` 注释点名的环成员是 **identityservicesd + contextstored + locationd**（三个），而 fix265 只禁了 locationd 一个端点。liveactivitiesd 仍卡在等 contextstored（128.7s 冻结 46s 不变），说明 contextstored 仍未回复——contextstored 自己还卡在别的依赖上（可能是 identityservicesd 或 CalendarDaemon/其它 monitor，fix262 已见其 fan-out 串行初始化）。contextstored 不回复 → liveactivitiesd 不回复 → chronod 的 ActivityKit 初始化无法完成 → chronod 卡在等 SpringBoard → SpringBoard 卡在等 chronod。

**完整因果链（修正版，7 跳 + 1 个直接环）**：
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

<!-- appended 2026-11-18 00:22 -->
### 2.56 2026-11-18 08:2x fix266（方案B·回退 sheng-lite=1 全禁 21 项复现上游「进桌面」基线）：上机中

**动机**：fix265 单禁 locationd（`sheng-lite-mask=2`）没解开环（§2.55 判读：暴露出 SpringBoard⇄chronod 直接 AB-BA 互等 + contextstored 的 fan-out 仍卡 identityservicesd 等其它路）。回退到上游已知能进桌面的基线 `sheng-lite=1`，全禁 lite_jobs 的 21 项，先确认「能进桌面」（STATUS.md 记录 1.4fps 可触摸）。

**改动**：`board.toml` 的 `"sheng-lite-mask=2"` → `"sheng-lite=1"`（注释同步改写）。不涉及 C 源码，kern_exec.c 调用点修复已在 fix265 编进 kernel.macho（sha256 `765522c2`），只重新打包。镜像 `fw/vendor_boot_gpu_fix266.img` sha256 `d0c2676c…`。command line 估算 1011B < 1016B 硬限。

**判读关键**：这是与之前所有失败轮次（fix261-265 全部在 233-505s 内 watchdog 咬合）形成对照的决定性一轮——
- 若 **watchdog 不再咬合**（脚本 600s 超时、提示手动 power-cycle）→ `sheng-lite=1` 成功进桌面，证实「全禁 21 项」是进桌面的充分条件，环被完整断开；
- 若 watchdog 仍在几分钟内咬合 → 说明即使全禁 21 项也进不了桌面，问题比上游记录更严重（可能 Data 卷残留旧 disabled.plist、或调用点仍无效、或另有 GPU/渲染层面的第二因）。

**代价与后续**：`sheng-lite=1` 会让设置打不开（缺 bluetoothd/CommCenter/identityservicesd/locationd）。确认基线后，下一步用 `sheng-lite-mask` 按位二分（bit0=identityservicesd 起，逐位恢复）找回「能进桌面 + 设置能开」的最小禁用集。

<!-- appended 2026-11-18 07:29 -->
### 2.68 2026-11-18 15:2x 转向卡顿（用户决策：放弃全程日志，优先调顺桌面）→ fix278 把呈现切回 CPU 拷贝

**用户决策**：`放弃全程日志，优先把桌面调顺`。日志阻塞那条线（fix275/276/277）暂停，不再为"取到全程日志"花轮次；fix277 的 `gHostSoftBusy` 保留（它让诊断写不再有机会毒掉块设备），`muyu-logstop=470` 也留着当安全网。

**1. 一次 Python 切片把 PF 行读全了，卡顿的第一项成本被量化到位。**
`NativeMetalBridgePhase.h:132` 的格式串是
`PF 帧/失败 h(半行) r(结果) v(校验/不一致行) t(总ms) a(均值) w(waitSwap微秒) e(encode) c(commit) g(等GPU微秒) s(命令缓冲状态) x(超时) k(complete) D(dead)`。
fix271 的真实样本（`logs/vendor_boot_gpu_fix271-logs/muyu-67369d1b`）：
```
217.6 PF 13/0 ... t1099 a1030 w353081 e133 c13 g1099009 s4       ← t ≈ g = 1.10 s
245.8 PF 13/1 ... t6000 a1385 w2583008 e254 c20 g6000439 s1      ← 撞 6 s 期限，整帧失败
252.5 PF 14/1 ... t2144 a1436 w169817 e86 c6 g2144175 s4
266.2 PF 16/1 ... t3025 a1553 w283642 e135 c13 g3025265 s4
275.1 PF 17/1 ... t2240 a1591 w167378 e119 c12 g2240265 s4
```
`e`+`c` 只有 0.1–0.3 ms，`t` 几乎全部等于 `g`：**一帧的时间就是"等 GPU 拷完"的时间**，用户在桌面上看到的卡顿就是这个数，1.1–3.0 秒/帧。

**2. 为什么这次拷贝贵：逐像素 compute 写非缓存设备内存。**
`SWAPD wait` 行给出面：`bytes=34177024 stride=12800 3200x2136 fmt=1`（**34 MB，stride 正好 = 宽×4，即 BGRA8888**）。
`GpuScanoutPresenter::present()` 的第一个分支是
```cpp
if (!(frame.stride & 3) && !(scanout_.stride & 3) && pipeline(opaque_, ..., @"scanout_opaque")) { ... compute ... }
```
stride 全是 4 的倍数，**所以永远走 compute，永远不走下面的 blit**。`scanout_opaque` 是 16×8 线程、每像素 1 次 4 字节读 + 1 次 4 字节写，共 680 万像素；目标就是 `bootMapping` 那块**用 `kIOMapInhibitCache` 映射的扫描内存**（`startHardware()` 里 `provider->mapDeviceMemoryWithIndex(0, kIOMapInhibitCache)`）。34 MB 的 4 字节非缓存写 = 11–34 MB/s，正是实测值。
注意 `GpuScanoutClient.h` 的 fix235 注释里同一个拷贝量记的是 **213–239 ms（190 MB/s）**，说明慢的不是"34 MB 这个量"，而是**这个写模式**。

**3. 还有第二个放大项：`transferred` 把帧周期越拖越长。**
`NativeLegacyDisplay.cpp` 的 GPU offer 分支写明：early retire 只让 compositor 可以画下一帧，但 `transferred` 一直为 true、直到拷贝结束（`finishGpuSwap`）。这期间 offer 被拒（日志 `MUYU SWAPD offer n=21..24 acc=0 busy=1` 连续四次），而 compositor 被拒后要退避很久：284.3 s 拷贝完 → 308.2 s 才提交下一帧（24 秒）。所以**拷贝慢会把帧周期放大 3–10 倍**，两者是同一条因果。

**4. fix278 的改动（只有一个变量：呈现路径）**
- `board.toml`：`sheng-fb-gpu=1` → **`=0`**。GPU 不再当 presentation client，`native_gop_gpu_offer()` 直接 NotReady，每帧走 `native_legacy_copy_pixels()`（64 位批量 store，同样的 inhibit-cache 映射）。实测记录是 **143–285 ms/swap**，比 1.1–3.0 s 快 5–15 倍；更关键的是拷贝跑在 swap 线程上、GPU 只画 SpringBoard 的 Metal 层，**两者不再挤同一条 GPU 队列**，`transferred` 的拒绝窗口也从 1–3 秒缩到 0.2 秒。
- `NativeLegacyDisplay.cpp`：`MUYU FBW` 行追加 **`cp=次数/最近/均值/最大`（毫秒）**，数据来自一直存在但从没被打印过的 `native_legacy_copy_*`。有了它，下一轮能直接读出"CPU 拷贝到底多少毫秒"，不用再猜。
- 风险已在 `board.toml` 里写明：fix15（11-13）去掉此参数后 SpringBoard 45086 wakes / 37 s 超限、197 s 复位——**但那一轮没有 Metal 设备，SpringBoard 是软件光栅化**；现在 `sheng-gpu-metal=1` 保留，只有拷贝回到 CPU。

**5. 下一轮的读法**
- `cp=` 均值 150–300 ms 且帧周期随之缩到 0.3–0.6 s ⇒ 方向正确，下一步把 `kIOMapInhibitCache` 换成 **`kIOMapWriteCombineCache`**（`IOMapTypes.h` 里确认存在，`kIOWriteCombineCache << 8` = 0x400），让连续 store 合并成 burst，目标是 34 MB / 20–30 ms。
- 若 ≈197 s 复位且日志里有 wake 风暴 ⇒ 复现 fix15，`sheng-fb-gpu` 改回 1，改走"GPU 拷贝但用 blit 而不是 compute"（需要处理 alpha，见 §2.71 待办）。
- 若 `cp=` 已经是几十毫秒、帧周期仍是秒级 ⇒ 瓶颈完全在渲染端提交节奏，该查 backboardd 的合成循环与 `muyu-vsync-always`。

<!-- appended 2026-11-18 07:52 -->
### 2.69 2026-11-18 15:35~15:52 fix278/279/280 三轮：两条"绕开 GPU 拷贝"的路都堵死，但 fix280 第一次活到 428 s 并把瓶颈定性了

**fix278（`sheng-fb-gpu=0`，呈现走 CPU 拷贝）：呈现彻底停摆，10 分钟就判死。**
`logs/vendor_boot_gpu_fix278-logs/muyu-67390d70`：`MUYU OFFER` 停在 **n=3**（`acc=0 pres=0`，即 135.9 s 的 probe 页面）、`MUYU SWAP` 停在 **n=3 st=0`、`MUYU SWAPD done` **一次都没有**，从 135.9 s 到 184.9 s 没有一个新 offer，而桌面要到 ~217 s 才出现。`MUYU FBW` 的 `cp=8/0/0/0` 说明 CPU 拷贝本身跑了八次（probe 页面上了屏），然后就没有然后了。
**fix15（11-13）那句"去掉这个参数每轮都结束在 MUYU OFFER n=3 acc=0 pres=0"是精确的：`sheng-fb-gpu=1` 是硬前置，不是可调旋钮。**

**fix279（强制 blit 编码器）：快 5–15 倍，但一个字节都没写进去。**
`GpuScanoutPresenter::present()` 的 compute 分支条件（stride 能被 4 整除 + pipeline 可用）对这块板子的每一帧都成立，所以下面的 `MTLBlitCommandEncoder` 分支**从来没运行过**。加 `kForceBlit` 强制走它，`logs/vendor_boot_gpu_fix279-logs/muyu-671cedfa`：
- 速度是真的：`PF 1/0 ... g215277`（215 ms）、`PF 5/0 ... g64660`（64 ms），同样 34 MB，对比 compute 的 1.1–3.0 s；
- 但屏上是 `MUYU USTEXT W ... m p16/cdcdcdcd c16/cdcdcdcd`，**0xcdcdcdcd 是未初始化填充值**，同轮自身的校验行 `v4/973`（2136 行里 973 行与 CPU 路径不一致）。
结论：`copyFromBuffer:toBuffer:` 对 `newBufferWithBytesNoCopy` 出来的 buffer **报成功但不落到 scanout**，而 compute 的 `setBuffer:` 对同一个对象是好的——自研 Metal 前端里这两条访问路径只有一条接上了 scanout 的 IOMMU 窗口。常量已改回 false。

**fix280（compute 拷贝回归 + 新增 `cp=` 探针）：第一次活到 428 s，桌面在 146 s 出现，日志也活到 396 s。**
`logs/vendor_boot_gpu_fix280-logs/muyu-67526437`：`kernel=396s msgbuf_reaches=396s gap=0s rounds=62 slots=60`，autoloop 记 **428 s 回 fastboot**（对比 fix277/278/279 全是 232–233 s）。所以之前"176 s 冻结"是**随机**的，不是每轮必现；这一轮没有任何改动去治它，它自己没发生——同时 fix277 的 `gHostSoftBusy` + 去掉 `muyu-logstop` 让日志第一次跑到 396 s（62 轮 vs 18 轮）。

**1. 拷贝不是瓶颈，这条现在有铁证。** PF 的 t/g（微秒）与时间戳：
```
146.1 f1 t633      159.2 f5 t163
181.0 f6 t55       ← 34 MB 只要 55 ms（620 MB/s）
241.0 f7 t109      ← 距上一帧 60 秒
288.0 f8 t1539     ← 距上一帧 47 秒
362.4 f11 t1487    ← 距上一帧 59 秒
```
拷贝在 55–1539 ms 之间大幅波动，而**帧间隔是 3–60 秒**，两者没有相关性。快帧（55 ms）之后照样等 60 秒。`cp=16/0/0/0` 也说明 CPU 拷贝没参与（那些是 probe 页面）。

**2. 渲染端本身的提交节奏才是瓶颈，而且不是 GPU 干活多。**
同轮 `MUYU SUBD sub=87..96` 的 IB 数是 **n=2,2,2,34,2,2,3,14,2,2**——对比 fix271 的 66–100 IB/帧，现在的帧非常轻。渲染端 telemetry（`MUYU USTEXT S c41/0 d40 p75 x7 R113 D556 F45 M6675 C16 B5`，字段见 `NativeBridgeMetalFrontend.mm:5128`：c=commits d=completed p=pipelines R=passes D=draws F=**全屏 pass** M=最大 pass KiB C=dispatch B=blit）在 248 s 里只有 41 次 commit / 113 个 pass / 556 draw。所以不是"GPU 跑不动"，是**它几十秒才提交一次**。
`want=0` 全程成立（没有 vsync 客户端），fix272 已判断渲染端是自己按 `IOMFBDisplayRefresh` 配速，所以 `muyu-vsync-always` 不是这一轮的抓手；而且 `panelPreview()` 每 8 拍一次、每次一个 13 ms 的 IOLog，开 tick 会先引入 ~11% 的日志开销。

**3. 下一轮的方向（渲染端节奏）**
- 先看 `MUYU ABI` 行的超时（本轮出现过 `x1819 p92 n4 Spotlight s2/e00002d6`，`e00002d6` = kIOReturnTimeout），确认渲染端是不是卡在某个 ABI 往返上；
- 再对比 `MUYU SWAPD offer` 与 `MUYU USTEXT S` 的时间戳，区分"它没画"和"它画了但没提交换"；
- 如果确实是等某个 60 s 量级的超时，就去找那个超时的来源（backboardd 的 CA transaction、或 IOMFB 的 display-refresh 回报）。

<!-- appended 2026-11-18 09:26 -->
### 2.70 2026-11-18 17:25 用户反馈「触摸不了」→ 定位到 NovaTouch 被主动设进 doze 深睡（未改代码，下一步 fix281）

**用户反馈**：fix280 桌面出来了（活 428 s、日志到 396 s），但**触摸完全不响应**。这是第一次针对交互本身的人工反馈，优先级高于上一节的「渲染端节奏」。

**1. 断点是面板，不是 HID，也不是 iOS。**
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
| 轮次 | NVT 证据 |
|---|---|
| fix271 | 202 s `frames=3351 contacts=109 hid=112`，此后每 25 s +3000 帧（≈120 fps），302 s `contacts=1897 hid=2015` |
| fix267 | 前 300 s 仅 0.8 fps（79→139 帧），**321.6 s 突然 `frames=3139 contacts=86`**，跳到 ~100 fps |
| fix192 | `contacts=1803`；另有 fix175/179/182/185/197/198/214 等 `contacts>0` |

fix267 的「0.8 fps 突然变 100 fps」是关键形态：芯片会在 idle 与 active 扫描之间自行切换；fix280 是**进了 idle 后没再切回来**。

**3. 根因在初始化序列：我们把芯片主动设成了 doze（低功耗）模式。**
`UniXNU-muyu-17/drivers/ShengNovatekTouch/NativeNovatekTouch.cpp:305-309`（`bringUp()` 末尾）：
```cpp
const int baseline = nvt_set_custom_cmd(&chip, 0x19, 0x0000);
const int doze     = nvt_set_doze_delay(&chip, 120);
const int scan     = nvt_set_custom_cmd(&chip, 0x01, 0x0002);
```
`NvtProtocol.c:351` 对同一条命令的注释直写：`// doze mode`。这三个返回值只打印「失败」，**成功时没有任何日志**，所以 `doze=120` 是否生效此前从未在日志里确认过。0.8 fps 的 idle 帧率与 doze 完全吻合；深睡后 counter 冻结即 fix280 的形态。

更早的探针代码已经写下过这个警告，`TouchProbeMuyu.cpp:2049-2051`：
> "...takes the doze-mode command from a boot argument (muyu-touch-doze: 2 = sheng's 0x01/0x02, 1 = 0x01/0x01, 0 = none) **because a chip that is told to doze may well stop reporting real touches**."

`TouchProbeMuyu.cpp:2059-2061` 实现了 `muyu-touch-doze`（2/1/0），但**正式驱动 `NativeNovatekTouch.cpp` 把它硬编码成 0x0002，没有读这个参数**。这是探针与正式驱动之间的行为漂移。

**4. 已排除 / 不要误读**
- `NVT ... en=0` 是 `native_nvt_swipe_stats[5]`，即**合成滑动注入的使能位**（与 `kDefaultSwipeDelay=0` 一致），**不是触摸面板的 enable 状态**。
- `errors=0` + `pk` 增长 ⇒ 不是 SPI/GENI 总线、不是固件下载失败（90.09 s `rc=0`，fw info 正常）。
- GPU/GX 与触摸耦合确实有历史（§69.156.3、fix190 的 kH2gSet 让触摸停摆），本轮 counter 冻结时间（~131 s）与 `NSG gpu svc=AGXAccelerator`（131.7 s）重合，值得记着；但 fix271 在 GPU 全程开启下仍跑 120 fps，所以 GPU 不是充分条件，先按 doze 这条打。
- `TOUCH-PORT.md` §29.4 stage39：`doze=2` 下滑动手指仍有 `dmax~500, big=8~12`，说明 doze 不是「必然无信号」，只是不稳定；该轮帧类型全是 type 4（`NvtTouchCore` 等 type 2 建参考帧的分支永不触发）。

**5. 下一步（fix281，尚未执行，代码保持原样）**
- **cmdline 只剩 6 字节**（当前 1010 B / 上限 1016 B），放不下 `muyu-touch-doze=0`。所以直接**改代码默认值**：把 `NativeNovatekTouch.cpp:308` 的 `0x0002` 改为可配置、默认 `0`（不进 doze，保持 active scan），并给 `NVT frames=` 行补一个 `dz=%u` 字段，把实际发出的值打到日志里（现在成功路径完全无日志，这是这次排查最费劲的地方）。
- **同时加 counter 停滞看门狗**：在 `pump()` 循环里，若 counter 连续 N 拍不变（建议 pk 增量 ≥ 6000 ≈ 12 s），重发 `0x19 baseline + 0x01 scan` 并打一行 `MUYU NVT REWAKE`。这样即使芯片仍会进深睡也能自愈，而且日志能区分「没睡」和「睡了被叫醒」。
- 一轮 fix281 即可判读：`contacts>0` ⇒ doze 是元凶；仍 0 但出现 `REWAKE` 后帧数跳增 ⇒ 需要周期性唤醒（把 12 s 缩短到 2–3 s）；`REWAKE` 完全无效 ⇒ 芯片/固件层问题，转 `TOUCH-PORT.md` §28.2 的换 o81 固件路线。
- 上机后请用户实摸确认，不要只看 `contacts=` 计数（计数可能来自未上屏的 probe 阶段）。

<!-- appended 2026-11-18 10:31 -->
### 2.71 2026-11-18 18:10~18:30 **触摸修好了**：fix281 去掉 doze，面板回到 120 fps，contacts→published→HID 全链路跑通（另附"眼睛"工具与多设备坑）

**这一轮有一个新条件：用户挂了一部手机（OPPO PFEM10，LineageOS，`adb` 名 `fcdad941`）对着平板屏幕当"眼睛"。**
于是第一次可以自己看到屏幕：recovery 锁屏、蓝色内核控制台、FASTBOOT 黄字、iOS 锁屏（`Wednesday, December 31  4:02`）都拍到了。两个工具已落地：

| 工具 | 用途 |
|---|---|
| `tools/eye.sh [n] [间隔]` / `-w 时长 间隔` | 拉起手机 Aperture → 点快门(540,1900) → 拉最新 jpg 到 `/tmp/eyes/shot-*.jpg`，最后一行是路径 |
| `tools/poke.sh tap X Y` / `swipe X1 Y1 X2 Y2 [ms]` | recovery 没有 `input`，改用 `sendevent /dev/input/event5`（NVTCapacitiveTouchScreen）注入；横屏坐标自动换算到 raw（Xmax 21359 / Ymax 31999，竖屏语义） |

**坑（必记）**：手机接上后 `adb` 有两台设备，所有老脚本都会 `more than one device/emulator`——第一轮就是因此在"pull the log window"处死掉，只能手动补。**跑任何脚本前 `export ANDROID_SERIAL=a20248f7`**（`adb` 与 `fastboot` 都认这个变量），否则 autoloop 里的 `adb reboot bootloader` 也会失配。
**坑 2**：recovery 锁屏状态下 `adb reboot bootloader` 会拖很久（首轮 >60 s），autoloop 只等 60 s 就 `ERROR: no fastboot device` 退出。正确顺序是先手动切到 fastboot 再跑 autoloop。

**fix281 改动（`UniXNU-muyu-17/drivers/ShengNovatekTouch/NativeNovatekTouch.cpp`）**
1. `bringUp()` 里 `0x01/0x0002`（doze）改成可配置、**默认 0 = 不发这条命令**；新增一行成功也打的日志 `scan c19=0 dzdelay=0 doze=0 c01=0`（此前成功路径完全静默，是这次排查最费劲的地方）。
2. `pump()` 的周期行补 `dz=` 与 `wake=`。
3. 新增停滞看门狗：counter 连续 5000 拍（≈12 s，实测 ~420 peek/s）不动就重发 `0x19/0x0000` + `0x01/0x0001` 并打 `NVT REWAKE n=… r19=… r01=…`。
镜像 `fw/vendor_boot_gpu_fix281.img` sha256 `35e94127…d244`。

**三轮证据（同一镜像，三次结果不同，正好把变量分开）**

| 轮次 | kernel | NVT 关键行 | 判读 |
|---|---|---|---|
| `muyu-8b2ef190` | 207 s | 146.9 `frames=3000`、171.9 `frames=6000`、196.9 `frames=9000`，`dz=0 wake=0` | **120 fps 稳定出帧**，无人触摸故 `contacts=0` |
| `muyu-6744db5e` | 140 s | 140.4 `frames=6000 contacts=154 published=154 hid=163` | 用户碰屏幕 ⇒ **触点进到 HID** |
| `muyu-6747f763` | 171 s | 171.9 `frames=9000 contacts=797 published=797 hid=829` | 同上，量更大；同轮照片拍到 iOS 锁屏 + 手指按在玻璃上 |

**结论：§2.70 的 doze 假设成立。** fix280 是 `frames` 从 131 s 起冻结在 **22**、`contacts=0`；fix281 是每 25 s 稳定 **+3000 帧（120 fps）** 一路到日志结束，`wake=0`（看门狗一次没触发，面板自己不会睡）。`dz=0` 证明确实没再发 doze 命令。看门狗留着当保险，但当前不需要它。
历史对照：fix271 的 120 fps（`contacts=1897`）就是同一条路径，fix280 只是被自己的初始化序列推进了深睡。

**仍然没解决的（下一轮的目标）**
- **UI 起不来是随机竞态，不是触摸问题**：三轮 `UIApplicationMain` 全是 0、`MUYU OFFER` 全是 3；但 fix280 同一套代码在 146 s 出过桌面、活到 428 s。第三轮照片拍到锁屏（说明 SpringBoard 已经起来并能渲染），`SpringBoard` 8 次日志后就没有下文。
- **复位时间 197~233 s**（kernel 日志 140~207 s），与 §2.68 记录的 `_BKSHIDGetNonFlatDeviceOrientation` 同步 mach_msg 等 backboardd 的形态一致——这条现在值得重查：触摸 HID 服务是挂在我们自己的键盘服务上的，坏轮里 SpringBoard 主线程正卡在等 HID 侧回设备朝向。**触摸打通后，这里的嫌疑变大了**。
- 桌面节奏（§2.69 的"帧间隔 3–60 秒"）还没动，等 UI 能稳定起来再谈。

<!-- appended 2026-11-18 11:10 -->
### 2.72 2026-11-18 18:35~19:10 **桌面其实进过**：照片里能读出 Dock/App Store/Settings；"诡异"是控制台残影 + 图标纹理；控制台 park 已用日志证实生效

**用户纠正**：`UIApplicationMain` 数 0 不等于没进桌面。翻用户 18:24:54/18:24:56 两张照片（fix281 第 2 轮，`muyu-6744db5e`，当时 148~150 s）：
- 底部 **Dock 5 个圆角图标**、中部 **App Store** 与 **Settings** 两个图标连标签、右侧一块大 **小组件**、整屏**蓝底**；
- 整块左 2/3 覆盖着内核控制台的文字，**密到像一层网**。
所以 SpringBoard 起来了、锁屏/桌面确实渲染了；`UIApplicationMain` 那条只是探针抓栈时的符号，SpringBoard 没卡在那里自然不会有。

**这个"蓝底"要小心读**：它不是壁纸，是**控制台自己的背景色**——控制台画面还在，UI 只在上面画了自己的元素（Dock/图标/日期），没有覆盖整屏。也就是说合成帧没铺满面板（或带 alpha 混合），底下的控制台残影就露出来了。

**控制台 park 这件事，第一次有硬证据**（fix283 加了诊断打印，`logs/vendor_boot_gpu_fix283-logs/muyu-67202e83`）：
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

<!-- appended 2026-11-18 11:18 -->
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

<!-- appended 2026-11-18 11:45 -->
### 2.74 2026-11-18 19:19~19:45 **digitizer 用法对在 +20 ms 就被改写成 (0xd,4)**；顺带纠正 §2.73 的"60~80 秒"误判；UI 连续 8 轮不起（park 不是元凶）

**用户说"继续"，于是按 §2.73 的三条差距落地了一版（fix284）：usage-pair 守卫 + PP/PU 日志。`copyProperty`+release 早在上一版就已经是那样写的，不需要改。**

**一、守卫本身（`package/HidInputProbe.cpp` + `drivers/ShengHidInput/NativeHidInput.cpp`）**
- 新增 `native_hid_pair_guard(device,elapsedMs)`：找到 event driver，`copyProperty` 读回 `PrimaryUsagePage`/`PrimaryUsage`，不是 (0x0d,1/4/0x20) 就重写服务与 interface 两份属性；连续 5 次读回正确即"确认"并返回 1。
- 新增独立的 **20 ms** 守卫定时器 `pairGuard`（`NativeHidInput`，与 1 s 报告定时器分开）。只读两个属性，实测总共轮询 **6 次（~120 ms）** 就确认退出，对 120 fps 触摸路径没有扰动；上限 180 s，`stop()` 里 release。
- 新增 `MUYU HIDPAIR r=%u st=%u PP=%x PU=%u polls=%u writes=%u props=%s`（每 20 s 一行，前两轮带 props 快照）与 `[hid] …` 三行状态迁移日志。`native_hid_pair_state`：0 没驱动 / 1 有驱动但不是 digitizer / 2 已改写 / 3 已确认。

**二、实测（fix284 两轮 + fix285 一轮，三份日志完全一致）**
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

<!-- appended 2026-11-18 12:09 -->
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

**因此当前最可疑的不是代码，而是 userland 状态被写坏了**：iOS 每次 boot 都会往 userdata（iPadOS root image）写状态，18:35 前后某一个坏轮可能留下了坏状态（SpringBoard 快照/首启标记/缓存），此后每轮都重放。可用的干净快照在仓库里：`fw/userdata-root-preboot2.sparse`（8.7 GB，2026-11-03），`tools/muyu-flash-mode.sh root-image IMG --yes` 会先自动备份当前镜像到 `fw/userdata-backup/userdata-root.sparse`，且该脚本明确说明持久 Data 窗口在镜像末尾之外、不会被碰。

<!-- appended 2026-11-18 12:16 -->
### 2.76 2026-11-18 20:1x **查 uke 的 Metal 迭代**：我们和 uke 同在 `854f99a`，但上游 main 已到 `cc0a4e8`（167 个提交、18 天），含 R2507 性能集成、ShaderCache 子系统与"保留 render server 运行时错误"

用户问"我们的 metal 是移植 uke 的，它有没有迭代"。答案是**分层**的，分开说清楚：

**一、uke 自己没动 Metal。** `UniXNU-uke/feeds.toml` 用外部 feed 固定 `AdrenoMetal = https://github.com/Allenwdk/AdrenoMetal.git @ 854f99a`（注释原文：*Upstream main 243d63c plus conditional iOS 27 Core Image library retry*）。uke 11-03 之后关于 GPU 的提交几乎全是 `docs/`+`porting.toml` 的证据记录（`242834b`/`c7aefb9`/`2408530`/`6a4d3d7`/`a784e8a`），唯一的代码改动是 `741be11` 里 `package/GpuPowerProbe.cpp` 的 5 行。所以"uke 那边有没有新版本可抄"——没有，它没往前走。

**二、我们移植的版本正好等于 uke 的固定值。** `UniXNU/drivers/AdrenoMetal` 的 HEAD 就是 `854f99a`（2026-11-03，*Record hardware acceptance of scoped Core Image library loading*）。就 uke 这条线而言我们不吃亏。

**三、但上游仓库本身走了很远。** `git fetch origin main` 后：本地 HEAD `854f99a` → `origin/main` **`cc0a4e8`**，`HEAD..origin/main` 有 **167 个提交**（2026-11-01 ~ 2026-11-18）。值得注意的几类：
| 方向 | 提交 |
|---|---|
| 运行时整体性能 | `6e80735`/`f7b4ed1` *integrate development runtime R2507*（对 `NativeBridgeMetalFrontend.mm` 的 4676 行补丁）、`fb998e5` tiling costs + texture region copies、`c9032c1` compute command reuse、`0d5afc4` constant views/placement queries、`9d38fe6` staged row copies |
| 着色器缓存 | 新增 `ShaderCache/` 子系统（`SharedShaderCache.h` 等）：`8c7f950` 编译期间阻止 idle sleep、`4676b87` 每个登录会话注册应用 |
| 渲染服务诊断 | `f2d7ab7` *preserve render-server runtime errors*：把渲染服务的 stderr 追加写进 `<cacheRoot>/runtime-stderr.log`，带 boot 与 pid，避免帧计时把 panic 证据冲掉（**只有 5 行**） |
| 主机缓冲 | `c9ebd2f`/`ab1e74d` copied host buffers 的未映射页防护 |

**四、不能直接 checkout。** 我们的树在这 7 个文件上有 **+750 行/‑32 行**的 muyu 专属改动（`GpuScanoutClient.h`/`GpuScanoutPresenter.h`/`NativeAdrenoMetalPlugin.mm`/`NativeBridgeMetalFrontend.{h,mm}`/`NativeAdrenoUserTest.h`/`NativeMetalBridgePhase.h`），而上游把 `NativeBridgeMetalFrontend.mm` 改了 **43 次**、插件改 **33 次**，并且上游自己也有 `GpuScanoutClient.h`/`GpuScanoutPresenter.h` 与 `ShaderCache/`。这是一次真正的合并，不是一次 checkout。

**五、建议顺序（成本从低到高）**
1. **先抄 `f2d7ab7` 那 5 行**（改成本文件的 `isRenderServer()`/`diagOn()` 名字）：现在最缺的恰恰是"渲染服务为什么不画"的一手错误文本；我们的 `MUYU USTEXT` 只能看到被行宽截断的 `native-metal: binary arc…`/`no device answe…`。
2. 再考虑 ShaderCache 与 R2507 那条性能线：uke 的记录里 `图标能显示但很慢 / 桌面要很久` 与我们的坏轮形态同源，而 §2.68 的竞态本质是"桌面在 ~175 s 冻结前能不能画出来"。
3. 全量合并放最后，按文件逐个移植，别整分支 checkout。

<!-- appended 2026-11-18 23:41 -->
### 2.77 2026-11-19 07:2x~07:4x **format 丢掉这个 bug 修好了（= uke 注释里写的那一条）**：`fmt=4` 到客户端，`b3a8` 有了自己的解码内核，PF 从 3 帧变 8 帧、全部 `r0`，照片里锁屏的时间/日期是**正常白色**

**这一轮做的正是 §2.77 之前给的方案 1（用户回“1”）**：`native_gop_gpu_offer` 声明 7 个参数，`LegacyDisplayProbe.cpp` 的声明/调用只有 6 个，第 7 个 `format` 拿到的是寄存器垃圾 —— uke 的同一处代码对这个 bug 留了**原文注释**：

> *"This forwarder used to drop the argument, so the client read a register's leftovers (0x0a, 0x72 on device), refused every offer and the display fell back to scanning frames the GPU was still writing."*（`UniXNU-uke/package/LegacyDisplayProbe.cpp:304-307`）

我们的 11-11 移植是从 sheng 抄的 5 参数版（`LegacyDisplayProbe.cpp:24-26` 原文写着 "The 27-line uke version takes an extra `format` argument and MUST NOT be copied here"），这条注释现在被推翻了。

**旧日志已经把这个 bug 的两个面孔都拍到了**：
| 轮次 | 垃圾 format | 结果 |
|---|---|---|
| fix281 好轮（`muyu-6747f763`） | 恰好是 1 = `NGP_BGRX8888` | 客户端**照 8-bit BGRX 拷了 `b3a8` 的 plane 0** → `PF 1/0 r0 v1/400`（400/400 行对不上）⇒ §2.72 照片里的**彩虹噪点图标**就是 10-bit 字段被当 8-bit 通道读 |
| fix292（`muyu-673ef314`） | `0x0a` | `PF 0/1 r1`（kBadFrame）⇒ 每一帧都拒，屏上什么也不写 |

也就是说：**"UI 起不起得来是随机的"里有一半是未初始化寄存器**，跟竞态无关。

**改动（fix294）**
1. `NativeGOPWire.h`（两棵树的同名头，值必须一致）新增 `NGP_TENBIT_B3A8=4`。
2. `NativeLegacyDisplay.cpp`：`native_legacy_gpu_offer(...)` 加第 6 个参数；tenBit 分支传 `NGP_TENBIT_B3A8`，BGRA 分支传 `NGP_BGRX8888`；tenBit 分支在 offer 前补 `native_legacy_prepare_scanout()`（BGRA 路径一直有，这条一直漏）。
3. `LegacyDisplayProbe.cpp` / `LegacyDisplayStubs.c`：签名与转发同步；`MUYU OFFER` 行补 `fmt=`。
4. `GpuScanoutPresenter.h`：新增 `tenBit()` 分支 + `scanout_tenbit` 管线；`GpuScanoutClient.h` 的 PF 行改成"第一次失败 + 每 16 次一次"（fix292 的 6 次拒帧只打印了 1 行，读起来像"客户端不再收帧"）。
5. `shaders/scanout_convert.ll`：新增 `scanout_tenbit` 内核，按 CPU 路径逐字算：`0xff000000 | ((v>>22)&0xff)<<16 | ((v>>12)&0xff)<<8 | ((v>>2)&0xff)`；plane 0 = `width*4` 行距，plane 1（低位）不读 —— 与 `NativeLegacyDisplay.cpp:616-628` 完全一致。
6. **构建坑（必记）**：`tools/build-gpu-fix.sh` **只重打插件 + payload，不重编内核**。只跑它会拿 `out/muyu/kernel/kernel.macho` 的旧产物（f926 那轮就是 05:57 的 kernel 混进 fix294）。正确顺序：
   ```bash
   python3 UniXNU/unixnu build kernel -D $W/UniXNU-muyu-17 --kernelcache UniXNU/out/ipsw/21H461/kernelcache.decompressed
   # 再 build payload / patch-vendor-boot（参数同 build-gpu-fix.sh）
   ```
   验证：`strings kernel.macho | grep "fmt=%u"`，`strings NativeAdrenoMetal.bundle/NativeAdrenoMetal | grep scanout_tenbit`。

**上机（两轮，`fw/vendor_boot_gpu_fix294.img` sha256 `77dd4053…`）**
| | 第一轮 `muyu-6758142d`（481 s） | 第二轮 `muyu-673fac35`（176 s） |
|---|---|---|
| `MUYU OFFER` | `n=1..4 fmt=4` | `n=1..6+ fmt=4` |
| 客户端 | `PF 1/0 2/0 3/0`，**全是 `r0`** | `PF 1/0 … 8/0`，**8 帧全是 `r0`** |
| 单帧 GPU 拷贝 | `g=125~300 ms` | 同 |
| 结束原因 | 跑到 autoreset 481 s | 175 s 冻结（老问题） |

**照片（`tools/eye.sh`，第二轮 T+164 s / T+190 s）**：锁屏出来了 —— `Wednesday, December 31` + `4:02`，**字形是干净的白色、没有彩虹噪点**；整屏仍被内核控制台文字盖住（§2.72 的残影，文字是在 compositor 的 surface 里，不是我们没盖住），`MUYU CONSOLE legacy parked` 在 138.6 s 就打过了。T+213 s 屏黑（内核 176 s 死了之后面板关掉）。

**结论 / 下一步**
1. **format 这条彻底通了**：`fmt=4` 到达客户端、`b3a8` 走自己的内核、`r0` 全绿。8 帧是**本轮内核 176 s 就死了**才停的，不是队列停 —— 之前"3~6 帧上限"里至少有一半是这个 format bug。
2. 还缺**像素级证明**：`verify()` 只在 `format==NGP_BGRX8888` 时跑，`b3a8` 帧一直 `v0/0`。下一轮把 `verify()` 扩成 tenbit（把 scanout 的 BGRX 反解回 10-bit 再比）就能不看屏幕也判对错。
3. 剩下的老大难没变：**175 s 冻结**（两轮一好一坏）与**控制台文字在 surface 里**。前者按 §2.76 的建议先抄上游 `f2d7ab7`（渲染服务 stderr 落盘）拿一手错误文本。

<!-- appended 2026-11-18 23:52 -->
### 2.78 2026-11-19 07:5x **导出区一直有 frames.trace，我们每轮都导出、从来没取过**：解开后第一次看到渲染端自己的时间线 —— 第一帧在 135.3 s、每个合成帧要 3.2~4.8 s、160.85 s 之后渲染端整个停了，15 s 后内核才死

**怎么发现的**：上一轮结束只取了 msgbuf 窗口（`muyu-autoloop.sh` 的 `dd skip=58980347 count=8192`）。但 `package/MuyuFrameDiagExport.c` 在 `sheng-diag-export=<s>` 时会把 `frames.trace` + `mesa-*.log` 打进 **UFS 导出区**（窗口下方 `export_below=65536` 块），`BootLog.c` 把位置写进 header 的 `diag_first/diag_bytes`。`tools/muyu-collect-diag.sh` 早就会拉这一段，**autoloop 不拉**，于是每轮 header 里都写着 `diag_bytes=170823` 而 host 上什么都没有。

```
# 导出区起点 = 窗口起点 - export_below
adb exec-out 'dd if=/dev/block/sda32 bs=4096 skip=58914811 count=64' > diag.bin
# 解 SHEXR001 + M2VCACH1 → logs/<tag>-diag/exported/...
```
本轮已把这段搬进 `tools/muyu-autoloop.sh`（失败不影响 msgbuf），并把记录解包器做成 `tools/muyu-frames-trace.py`（72 B 记录，`NativeBridgeMetalFrontend.mm:226-240`）。

**fix294 第二轮（`muyu-673fac35`，176 s 冻结）的 frames.trace**：2252 条记录，135.3~160.8 s。

| 时间 | 事实 |
|---|---|
| 135.26 s | **第一个 Turnip 提交**（fence 7）。135 s 之前一次 GPU 提交都没有 —— 桌面在 135 s 前根本没开始画 |
| 137.1 s | cb#1：commit→回调 **1551 ms**，1 pass / 2 draw / 6.7 Mpx |
| 139.2~139.8 s | cb#2..#7：回调 45~389 ms（这是全程最快的一段） |
| 140.15~151.33 s | **11 s 没有任何命令缓冲** |
| 151.4 s | cb#10：commit 151.43 → 回调 152.03（+601 ms） |
| 152.02 s | cb#12：**11 pass / 63 draw / 20.4 Mpx**，commit 152.17 → 回调 **157.01（+4841 ms）** |
| 157.0 s | cb#14：同样 11 pass / 63 draw，commit 157.02 → 回调 **160.77（+3749 ms）** |
| 157.07 s | 扫描输出最后一帧（swap seq 6，`r0`，79 ms 拷完） |
| **160.85 s** | **frames.trace 最后一条记录**（写线程每 250 ms 一跳，说明整个 backboardd 在这一刻停了，不是只有渲染循环停） |
| 165.5~175.7 s | 内核侧照常打 `SUBD/FW/STALL`，最后一行 `MUYU FWEDGE sub=35 done=34`，175.667 s 之后 msgbuf 全停 |

关键旁证：
- 提交本身阻塞：`submit seq=26 fence=33 call=4786322us bufs=41`、`seq=30 fence=37 call=3181571us bufs=21` —— **ioctl 里等了 3.2~4.8 s**，不是我们扫描输出那条路（它每帧 79~300 ms）。
- 批次队列积压：最后一条 type 14 是 `depth=13`（全程峰值 21），渲染端停的时候还有 13 个批次没发出去。
- 冻结前 `MUYU DCVS lvl=8 busy=0%` / `MUYU BUSY n=0` —— **GPU 自报空闲，而 CP 队列里有活**，这与“提交几秒才回”是同一个现象的两面。
- `FWEDGE sub=35 done=34` 是**假警报**：同一行的 `live=1/38/38` 说明 CP 已经写到 fence 38（`sub/done` 只在等待超时时刷新，fix242 的注释已经写明）。

**结论改写**：之前把“3~6 帧上限”归到显示侧/队列，方向错了。显示侧每帧 `r0`、79~300 ms、最后一帧 157.07 s 正常；真正的瓶颈是**渲染端每个合成帧要 3.2~4.8 s**，且渲染端在 160.85 s 整体停摆，内核在 175.7 s 才跟着死。下一步该查的是“为什么 11 pass/63 draw 要 4.8 s”和“backboardd 在 160.85 s 为什么停了”，而不是显示队列。

**同轮另一个发现**：导出的 mesa 日志只有 `mesa-mediaserverd-29.log`（231 B，内容是 `IOServiceOpen(IOAcceleratorES,0x4147) failed: 0xe00002e2`），**没有 backboardd 的**。也就是说 `MESA_LOG=file,syslog` 的落文件在渲染服务里一直是失败的，渲染端的 Turnip 文本我们从来没拿到过 —— 这正是 §2.76 抄 `f2d7ab7` 要补的洞。

**改动（fix295）**
1. `tools/muyu-autoloop.sh`：每轮自动拉导出区 + 解包 + 打前 6 个命令缓冲。
2. `tools/muyu-frames-trace.py`：新增，`--tail/--all/汇总` 三种模式。
3. `NativeBridgeMetalFrontend.mm`：抄上游 `f2d7ab7`（5 行）—— 渲染服务的 stderr 追加进 `runtime-stderr.log`，带 boot 与 pid。与上游的两处差异：缓存根用函数参数（本树没有 `gCacheRoot`）；路径试两次（`<cache>/` 与写死的 `.../com.apple.backboardd/m2v/`），因为 `cache` 来自 `confstr(_CS_DARWIN_USER_CACHE_DIR)`，不保证就是导出区扫描的那个目录。
4. `MuyuFrameDiagExport.c`：`roots[]`/`wanted()` 增加 `runtime-stderr.log`，让它和其它证据走同一条裸块通道出机器。
5. `GpuScanoutClient.h`：`verify()` 支持 `b3a8`（按 CPU 路径逐像素反解后比较），并记录第一个错的像素与首错行的错像素数；`NativeMetalBridgePhase.h` 新增一行 `VD v<帧> p<首错行错像素> y<x> w<应为> g<实际>`（只打一次）。此前 `b3a8` 帧一直 `v0/0`，对错只能靠拍照。

<!-- appended 2026-11-19 00:12 -->
### 2.79 2026-11-19 08:0x~08:1x **`b3a8` 有了像素级证据（`v2/0`）**；同一个镜像的 A/B 撞出一个大坑：**把渲染服务的 fd 2 接管会直接打死 backboardd 的 Metal 初始化**

**一、verify(tenbit) 生效（fix295b `muyu-673c671b`）**
```
MUYU OFFER n=1 acc=1 pres=1 tc=0 fmt=4
MUYU USTEXT PF 1/0 h0 r0 v1/0 t432 a432 w102802 e7693 c45 g424530 s4 x0 k21
MUYU USTEXT PF 2/0 h0 r0 v2/0 t109 a270 w92179 e382 c32 g109226 s4 x0 k23 D
```
`v1/0` / `v2/0` = 两帧都在前 400 行逐像素与 CPU 路径**完全一致**（`0xff000000|((v>>22)&0xff)<<16|((v>>12)&0xff)<<8|((v>>2)&0xff)`），`VD` 行没出现（没有错像素才不打印）。§2.77 记的“肉眼看锁屏是白字”现在有了不看屏幕的证明，而且**零成本**：只有第一帧会全行扫，其余行首错即停。

顺带把 §2.78 的 frames.trace 证据补齐：同一轮 cb#1 的 `scheduled=+3312ms` —— **第一帧的提交就阻塞 3.3 s**，之后 cb#3/#5 只要 62~333 ms。所以“慢”不是显示侧拖的，是提交路径从一开始就慢（疑点指 DCVS：`MUYU DCVS lvl=8 busy=0%` 自报空闲）。

**二、A/B：stderr 重定向 = 打死渲染服务（这条必须记住）**
| 镜像 | 插件 | 结果 |
|---|---|---|
| fix295（stderr 抄进来） | `kRenderStderr=true` | 两轮都是：`MUYU USHB ... op=1/1 calls=0 txt=0`、`NSG gpu` 只探 mediaserverd、backboardd 一次都没开加速器；`MUYU USTEXT/OFFER/TENB/FB` 全 0；导出的 frames.trace 是**上一轮那份**（178992 B、cb 时间戳与 fix294 逐条相同） |
| fix295b（`kRenderStderr=false`，其余完全一样） | 关 | 一切正常：OFFER/USTEXT/PF/VD 全回来，frames.trace 是新写的（72360 B、137.160 s 起） |

判定：`native_bridge_metal_open` 里给 backboardd `dup2(fd, STDERR_FILENO)` 之后，`nmb_device_open` 再也走不通（`runtime-stderr.log` 里只有我们自己写的那行 pid=57 头，说明函数进来了、设备没开成）。上游 f2d7ab7 在 uke 上没这个问题，所以这是**本板/本插件组合的坑**，不是移植写错。代码保留在 `kRenderStderr=false` 后面并写清了原因。

**教训（对读取日志同样重要）**：导出的 frames.trace **不一定属于本轮**。判定本轮是否真的跑了：`MUYU USHB` 的 `op=`（打开次数，正常 5~8）与 `calls=`（方法调用数），只要 `op=1/1 calls=0` 就是废轮，trace 是上一轮残影。

**三、fix296：渲染服务的 Turnip 日志从来没落盘过**
导出的 mesa 目录里**只有** `mesa-mediaserverd-29.log`（231 B，`IOServiceOpen(0x4147) failed: 0xe00002e2`），从来没有 `mesa-backboardd-57.log`。原因是 `NativeAdrenoMetalPlugin.mm` 把 `MESA_LOG_FILE` 写死在 `/private/var/tmp/NativeAdrenoMetal.trace/`，而 backboardd 写不了这个目录（mediaserverd 能写）。同一个进程写 `.../com.apple.backboardd/m2v/` 却是成功的（frames.trace 与 295 的 runtime-stderr.log 都在那儿）。
改法：不写死路径，**先建后试**——`<user cache>/m2v` → `/private/var/tmp/NativeAdrenoMetal.trace` → `/tmp`，第一个 `open(O_CREAT)` 成功的才 `setenv`。这样渲染服务的 Turnip 文本终于能跟 frames.trace 一起走导出区出机器。

<!-- appended 2026-11-19 00:39 -->
### 2.80 2026-11-19 08:3x fix297（好轮，481 s）：**12 帧全 `r0`、验证 4 帧 0 不符；但渲染端仍然在 ~160 s 停止提交**，之后每 60 s 才有一帧

| | fix295b | fix296 | fix296b | **fix297（好轮）** |
|---|---|---|---|---|
| 内核活到 | 175 s | 175 s | 175 s（看门狗没咬，需手动复位） | **481 s（自己 autoreset）** |
| 扫描输出帧 | 2 | 1 | 1 | **12** |
| 失败帧 | 0 | 0 | 0 | **0** |
| verify | `v2/0` | `v1/0` | `v1/0` | `v4/0` |

fix297 的 12 帧到达时刻：139.9 / 140.8 / 141.5 / 152.1 / 157.8 / 159.8 / 181.9 / 241.0 / 301.1 / 362.7 / 421.4 / 480.7 —— 180 s 之后**每分钟一帧**。单帧 GPU 拷贝 9~1803 ms（`g`），多数 100~500 ms。

**两条稳定的结论**
1. **tenbit 转换是对的**：三条轮次 5 次验证全部 `vN/0`（前 400 行逐像素等于 CPU 路径）。以后 `b3a8` 的对错不需要拍照。
2. **渲染端在 ~160 s 停止提交，是每轮都发生的事**（fix294 r2 最后一帧 160.85 s、fix297 最后 cb 159.7 s），与“内核 175 s 死不死”是两件事：fix297 活到 481 s，但 160 s 之后 backboardd 一条命令缓冲都没有，屏上每分钟才换一帧。§2.78 的 3~5 s/帧也是这一段。**下一个该查的是“160 s 这个点发生了什么”**，而不是显示队列。

**fix297 顺带确认**：`mesa-backboardd-57.log` 现在出现在导出里（0 B —— 路径通了，但 Turnip 在渲染服务里没写任何一行，说明它的 `file` 输出本身没被触发，`MESA_LOG=file,syslog` 的 file 后端可能只在有 error 时写；mediaserverd 那份也只有 2 行 error）。导出器改成目录扫描后，m2v 目录里的三类文件（frames.trace / runtime-stderr.log / mesa-*.log）一次全出来。

<!-- appended 2026-11-19 01:15 -->
### 2.81 2026-11-19 08:5x **卡死点抓到了：一次 submit 4.14 s，其中 4.13 s 在"每处理一个 buffer"的那半段** —— 不是压环、不是 GPU、不是显示

**为什么要做这一轮**：§2.80 只知道渲染端 160.43 s 之后一条 Metal 调用都没有。frames.trace 记的是"调用发生之后"，记不到"调用进去了没出来"。

**探针（fix298，两处，都在内核，14 行代码）**
1. `NativeAdrenoSubmit::submit()` 里四个相位时间戳：`val`（每 buffer 校验 + IB 走查）、`pub`（hold + IB 缓存维护）、`ring`（写环/踢 CP）、`rest`（driveSwitch）。只在整次调用 > 100 ms 时打一行 `MUYU SUBT`。
2. 一个看门狗字 `native_adreno_submit_watch[8]`（busy/since/phase/count|pid/fence/worst/last/calls），由 `SubmitWatchGuard` 在**每条返回路径**清零（未返回就不清零 = 信号本身）；`gpuDcvsThread` 每 16 ms 采一次，卡住 1 s 起按 1/4/16/64 s 阶梯打 `MUYU SUBW`。

**上机（`fw/vendor_boot_gpu_fix298.img`，`muyu-676f2493`，175 s 冻结轮）**
```
MUYU SUBT n=39 sub=21 fence=29 rc=0 total=4140709us val=4130099us pub=10595us ring=12us rest=2us
MUYU SUBT n=21 sub=27 fence=39 rc=0 total=1454265us val=1420860us pub=33395us ring=8us  rest=1us
MUYU SUBW n=39 pid=57 phase=1 fence=0 stuck=4030ms worst=865ms calls=20      ← pid 57 = backboardd
```
`ring=12 µs`：压环和踢 CP 一直是微秒级，**跟 GPU 无关**。`val` 占 99.7%。`phase=1` 与 `val` 同一个位置。

**这一条把 §2.78 的"每帧 3~5 s"从"猜测"变成"测量"**：那 3~5 s 是**内核在 CPU 上走 IB + 读 GPU 寄存器**，不是 GPU 执行、不是 fence、不是显示队列。

<!-- appended 2026-11-19 01:32 -->
### 2.82 2026-11-19 09:0x **4.6 s 里没有一块是"必须做的"**：census 走查可以关（0 µs），0x17/0x1b 重写只占 0.5 ms，剩下的全是诊断寄存器读取

**fix299（`muyu-673268b8`，476 s 好轮）**：把 `scanIbPackets`（纯普查）按 carrier/trace 开关关掉，
并把两段走查分别计时后打进 SUBT 行：

```
MUYU SUBT n=43 sub=19 fence=29 rc=0 total=4658623us val=4608553us pub=50056us ring=11us scan=0us strip=491us
MUYU SUBT n=2  sub=7  fence=13 rc=0 total=340151us  val=335804us  pub=4336us  ring=8us  scan=0us strip=45us
```

两件事同时成立，也就同时否掉了两个猜测：
1. **census 不是瓶颈**（关掉后 `total` 几乎没变）；
2. **0x17/0x1b 重写不是瓶颈**（43 个 buffer 一共 0.49 ms）。
剩下的 `val` 全部来自循环里那些 **每 buffer 一次的 GPU 寄存器读**（fix128 的目标表面采样 4 次，
外加 fix133/fix150/RB0/PS/CCU/VP/ERR/UCHE/BUSY 各自的 tick 门限）。

**fix300（gate 到每个 submit 一次）**：`muyu-67350d85` 140 s 早死（这类波动），`muyu-6746c433` 481 s 好轮。
```
MUYU SUBT n=2 sub=9  fence=15 rc=0 total=970297us val=946169us pub=24119us ring=7us scan=0us strip=18us
```
**2 个 buffer 还要 0.95 s，而 strip 只有 18 µs** —— 说明"每 submit 一次"的那一整块自己就要 ~0.9 s，
平均每个寄存器读 ~40 ms。9 帧、仍然每分钟一帧，说明减掉的是**每 buffer 的边际成本**，不是固定那 0.9 s。

**fix301**：整块（目标表面/UCHE/SEC/RB/PS/CCU/VP/ERR/BUSY/import 普查/canary）全部收到 `muyu-gpu-trace` 后面。
它带的两处 UCHE 写 fix116 已经测过是空操作，所以关掉不影响提交内容。判据：SUBT 行的 `total` 应落到 ms 级；
若真落到 ms 级而帧数仍不涨，**"提交慢"这条主线就被排除**，矛头回到 §2.80 的"渲染端 160 s 不提交"。

<!-- appended 2026-11-19 01:42 -->
### 2.83 2026-11-19 09:2x~09:4x **提交从 4.66 s 降到 0.21 s，帧数没变** —— 那 4 秒是我们自己的诊断，不是瓶颈；渲染端的空档仍在

**fix301 两轮**（`muyu-676488cf` 175.6 s、`muyu-6744a966` 176.0 s）：
```
MUYU SUBT n=2 sub=25 fence=31 rc=0 total=211884us val=19us pub=211855us ring=7us rest=2us scan=0us strip=17us
```
`val` 从 4 130 099 µs → **19 µs**（诊断全关），整次 submit 从 4 658 623 → 211 884 µs。剩下的 212 ms 在 `pub`
（`retireCompleted` + `holdJob` + 写合并审计 + `peekWordsUncached(256)` + 那行 `MUYU SUBD`，后者本身 13~16 ms）。

**帧数没有变好**：4 帧（136.5 / 151.8 / 152.3 / 152.6 s），与 fix297 的 12 帧同一量级；
frames.trace 里前端活动在 **152.369 s** 结束（fix297 是 159.7 s），而内核到 176 s 才死 ——
**"渲染端提前 ~20 s 静默"这个形态完全没被提交速度影响**。同一份 trace 里还有一段 **14.59 s 完全没有前端活动**
（136.29 → 150.88 s），那段时间内核、CP、显示都正常。

**结论（这条要记）**：§2.78~§2.82 追的"每帧 3~5 s"有一半是我们自己的探针成本（`MUYU SUBD` 那类 13~16 ms/行 ×
每帧几十次，加上每 buffer 4 次寄存器采样 ×2~40 ms）。现在把探针关掉就快，但**帧数不变** ——
所以瓶颈在渲染端自己的节拍，不在内核提交路径。

**风险记录**：fix300 一轮 140 s 早死、fix301 两轮都在 ~176 s 死（fix299 曾 476 s、fix300 一轮 481 s）。
关掉的诊断里唯一有副作用的是两处 UCHE 写回（0x0e11/0x0e17，fix116 测过是空操作）与 canary 写，
但 175 s 冻结本来就是这个端口的常态硬币，暂按波动记，下一轮可做一次只恢复 UCHE 写回的 A/B。

<!-- appended 2026-11-19 02:08 -->
### 2.84 2026-11-19 09:45~10:10 fix302 **所有诊断全关** —— 帧数、静默时刻都没变；顺带纠正"176 s 死机"这个误判

**用户指令**：`把所有诊断关了`。这一轮不再逐个 block 关，而是给每条链路一个总开关，默认 false，
代码全留（把常量翻回 true 就整批回来）。

| 位置 | 开关 | 关掉的东西 |
|---|---|---|
| `Adreno740/NativeAdrenoSubmit.cpp` | `kMuyuDiag=false` | 看门狗字（`native_adreno_submit_watch` 四个相位）、`MUYU SUBT` 行、每 buffer 两次 `submitNowNs`、`native_adreno_ib_walk`、`gMuyuGpuTrace` 的整个 per-buffer 集、**每次 submit 的 IB 头 dump**（`peekWordsUncached` 会 clean+invalidate 最多 1 KiB，再拷 256 dword 进 4 槽环、打 `MUYU SUBD`）、coherence 双采样（`sample` 从 `true` 改 `kMuyuDiag`）、`MUYU AUD` 每 buffer 判定行 |
| `Adreno740/NativeAdrenoPublish.cpp` | `kMuyuDiag=false` | `MUYU USHB`（每 5 s，**在 `IOLockLock(g.lock)` 里**，单次 msgbuf 写过 216 ms）、`MUYU FW`（14 个字一变就打，同样在锁里） |
| `muyu-17/package/GpuPowerProbe.cpp` | `kMuyuDiag=false` | `MUYU SUBW`（16 ms 采样一次）、`MUYU DCVS` 每次决策行与每 10 s 汇总行 |
| `muyu-17/drivers/GopFramebuffer/NativeLegacyDisplay.cpp` | `kMuyuDiag=false` | `panelPreview()`：768 个面板采样 + 1 行 + 最多 17 行 ASCII，**每次 `kickOnce()`（即每个 swap）和每 8 个刷新 tick 都跑** |
| `AdrenoMetal/NativeAdrenoMetalPlugin.mm` | `kMetalDiag=false` | `SHENG_DIAG=1`（frames.trace 写线程、Turnip pass 戳、runtime stage ring、遥测行）、`MESA_LOG=file,syslog`、`MESA_LOG_FILE` 目录探测、**`SHENG_GPU_WITNESS`** |
| `tools/build-gpu-fix.sh` | 删 `--kernel-arg sheng-diag-export=70` | 70 s 时那次把 frames.trace + mesa-*.log 塞进 userdata 导出窗的 UFS 写入潮（本轮 `export_bytes=0`） |

**witness 这一条是本轮最大的意外收获**：`bootArgSet()` 是 `strstr` 子串匹配，板子的载体参数是
`sheng-tum=swCDpd`，于是 `bootArgSet("sheng-tum=sw")` 一直为真 —— **fix87 的 witness 从 2026-11-11 起每一轮都是开着的**。
它每次 commit 成功后再建并提交**第二条 command buffer**（把 34 MiB 表面的前 64 B blit 成 0xCD、填 64 B 探针
缓冲、再回拷 4 KiB），也就是每个 UI 帧多一次提交、多一个 fence、多两个 runtime 对象。之前所有 round 的
"每次提交"统计里都混着它。

**验证（`UniXNU/out/muyu/kernel/kernel.macho` 字符串）**：`MUYU SUBT / SUBW / SUBD / SYNC / USHB / PFB / AUD /
IBNZ` 全部 0 次；`MUYU FBW` 保留 2 次（有意）。

**fix302 一轮**（`muyu-67538558`，`tools/muyu-autoloop.sh` 500 s 超时后设备在 ~505 s 自行回到 fastboot）：

```
kernel=176s  msgbuf 1158 行（fix301 是 1553）  SUBT/SUBW=0 次
MUYU OFFER n=3  MUYU SWAP n=3  最后一次 swap 136.04 s
MUYU FBW n=1..10，最后一条 140.2 s（stateTimer 之后没有再跑）
MUYU 10BIT 3200x2136 nz=8344 alpha0=ff cb=d8060180 —— 与 fix300/301 **逐字节相同**
最后一条 MUYU 行 174.4 s（ABI），175.3 s 起全是 MUYU STALL（stall-guard 每秒 dump 一次栈）
```

**结论一（这条最值钱）**：诊断全关之后，帧数还是 3~4 个、渲染端静默的时刻还是 ~136 s、表面内容还是
`nz=8344/cb=d8060180`。**§2.78~2.83 追的"每帧 3~5 s"确实是我们自己的探针，但探针不是死因**；
把探针拿干净，桌面照样在同一条时间线上停手。下一步只能去渲染端（bridge 前端为什么不再 commit），
内核这边已经没有可关的东西了。

**结论二（纠正记录）**：以前写"fix300 死在 140 s / fix301 死在 176 s / fix299 活到 476 s"，那读的是**日志结束时刻**，
不是机器寿命。本轮日志同样在 176 s 结束，而机器一直活到 `sheng-autoreset=480` 才自己复位
（autoloop 的 500 s 超时比它短了 20 s，于是报了"watchdog did not bite"）。所以 "176 s 死" 应该改读成
"**176 s 之后内核不再打任何东西**"，机器的死活要用 `[reset]` / fastboot 回归时刻判断。
下一轮 autoloop 的超时至少要 560 s。`BootLog.c` 那边 `write_ms_max=222`、`write_errors=1`、`uptime_s=85`
说明**持久化写线程本身在 85 s 就掉了**，之后 msgbuf 里的 176 s 内容是靠内存里的 msg 区被后一轮捞出来的。

**风险 / 未做**：① 拿掉 `peekWordsUncached` 不影响提交（`publishMapped()` 在前，已经做完 CP 依赖的维护），
但这是"渲染正确性"上唯一一处有副作用的删改，若下一轮画面变黑，先把它单独放回来；② witness 关掉后
每帧少一次提交，帧率若要跟历史轮次对比，记得这一条变了；③ 诊断全关就没有 frames.trace 了，
下轮要么看图/看 `MUYU 10BIT`，要么把 `kMetalDiag` 单独翻回来。

<!-- appended 2026-11-19 02:16 -->
#### 2.84.1 fix302b（补最后一条诊断：插件侧的遥测镜像）

第一轮（fix302）里还剩 42 行 `MUYU USTEXT`。来源是 `NativeAdrenoMetalPlugin.mm` 的"遥测镜像"：
设备一打开就 14 次内核调用把整块遥测面板打进 msgbuf，另一个线程每 3 s 在任何一个计数器变动时再打 14 次
（合成中的机器几乎每帧都变）。同样收进 `kMetalDiag`。

**fix302b 一轮**（`muyu-672a193e`，232 s 自行回到 fastboot）：

```
1276 行（fix302 1158 / fix301 1553）   MUYU USTEXT 4 行（fix302 42 行）
MUYU OFFER n=1..3 / MUYU SWAP n=1..3 全部在 136.217 / 136.398 / 136.589 s，st=0
MUYU 10BIT 3200x2136 nz=8344 nzu=64 cb=d8060180 alpha0=ff —— 与 fix300/301/302 **每一个字都相同**
MUYU FBW n=1..17，一直打到 175.350 s（fix302 只到 n=10 / 140.2 s），kick=62/0/0/0，kf=46/0/0/2
```

**这两轮合起来给的结论（比"帧数没变"更具体）**：
`stateTimer` 在本轮**一直活到 175 s**，`vsyncTick` 的 `kick` 也累积到 62 次，而 `MUYU OFFER` 从 136.589 s 起就
再没有出现过一次。**显示端没死，是上游不再送 swap 进来** —— 把死因彻底从 `NativeLegacyDisplay` / GopFramebuffer
撇清，只剩 bridge 前端（`NativeBridgeMetalFrontend` 的 commit 链）。下一轮该动的地方就是它：
在 `-submit` 的各个 `ENCODE` 队列点、`encodeFlush`、`nmb_command_buffer_commit` 前后各记一个"这次 commit 在等什么"。

**附**：fix302b 机器在 232 s 复位（日志到 175 s），fix302 活到 480 s 自主复位 —— 同配置两轮差 250 s，
说明"复位时刻"这一项本身波动极大，不能当死因判据；能当判据的是 **offer 停止时刻（136.2~136.6 s，四轮一致）**。

<!-- appended 2026-11-19 02:42 -->
### 2.85 2026-11-19 10:30~10:40 fix303 **`muyu-vsync-always=1` 否证了"tick 饥饿"假设，把墙推进到 WaitFence**

**只改一行**：`tools/build-gpu-fix.sh` 的 payload 行加 `--kernel-arg muyu-vsync-always=1`。内核与插件都没重编（boot-arg 而已）。
镜像 `fw/vendor_boot_gpu_fix303.img`（sha256 `9398bf90…`），一轮 `muyu-6735b8c7`，kernel=481 s，1703 行。

**假设（fix272 注释自己写的）**：`want=0 armed=0` → `armVsync()` 从不武装 → 唯一推动 `kickOnce()` 的是下一次 swap 到来，
而 swap 要等上一次 retire ⇒ 一帧只能靠 30 s 超时推进。开 always 后 tick 无客户端也跑并自己 kick。

**实测直接否证**：

```
MUYU FBW n=1  (95.2s)   want=0 armed=1 kick=720       <- armed=1：开关生效，tick 从 95 s 跑到 476 s
MUYU FBW n=77 (476.4s)  want=0 armed=1 kick=55513     <- 144 Hz * 481 s
MUYU OFFER n=1..3  135.905 / 136.144 / 136.729 s      <- 与 fix302b 一样 3 次，时刻一致
```

tick 全速跑了 6 分钟、kick 累积 55513 次，**swap 还是 3 个，时间点和 fix302b 逐毫秒相同**。tick 饥饿不是瓶颈。

**真正的墙：`MUYU GFXFAIL m=6 st=e00002d6`（WaitFence 超时），6 次，全部 pid=57 backboardd**

| t (s) | sub/ret | fence 请求 / driver 已到 | ring RPTR |
|---|---|---|---|
| 135.863 | 8/7  | 8 / 7 | 0x7d |
| 136.131 | 9/8  | 9 / 8 | 0xa4 |
| 136.721 | 10/9 | a / 9 | 0xb7 |
| 150.743 | 11/10| b / a | 0xca |
| 150.872 | 12/11| c / b | 0xe5 |
| 150.971 | 13/12| d / c | 0xf4 |

两条关键读数：① **RPTR 每格都在前进** ⇒ CP 在消费 ring，不是 CP 停了；② **请求值与已完成值恒差 1，而且差值只在"下一次提交"时推进**
⇒ 当前这一帧的 fence 从不在等待窗口内回来。

`MUYU GX st=00000000 on=1 … sptpclk=00000000 sptppwr=00000000` —— 正是 fix109 记的"GMU 窗口关闭"形态，
这一行的 `on=1` 不能当作 GX 已上电的证据。

150.774 s 是最后一条 `MUYU 10BIT`，150.971 s 是最后一条 GFXFAIL，之后到 481 s 只剩 FBW / STALL / STUCK（BootReset 的 idle-CPU 误报）。

**为什么 fence 回不来：提交路径本身 211 ms**（fix301 实测 `total=211884us pub=211855us`，`ring=12us`）。
`pub` = `publishMapped()`，按 span 遍历做 cache 维护，而导入的 BO 是碎片化的：
本轮 `MUYU IMP` 只留 8 条（配额），最大一条 **bytes=0x160000（1.4 MB）/ spans=323**，
fix131 记过 34 MiB 的渲染目标是 **7326 个 4 KiB span**。客户端在提交返回前就开始了 WaitFence 计时，
211 ms 远超它的超时阈值 ⇒ 每帧都超时 ⇒ backboardd 走"GPU 没响应"的降级路径，不再提交。

**订正 §2.84 的一句话**：主树 `NativeAdrenoMemory.h:74` 废弃的是"固定 1536 MiB pool 被运行时块塞满后回退散页"这个做法
（404 个 BO 回退、96 次 96 MiB 失败、5.6 GB 维护），**不是"连续 BO"本身**。uke 现在的 replace 方案是 `allocateSystem`
（pageable VM object、客户端映射 VM object 本身），它同样要求 BO 有少量 span。我们这边**导入 BO 仍按 4 KiB 页散着**
（1.4 MB = 323 span），所以"抄 sheng 的 1536"是错的方向，对的方向是让这条路径产出少量 span 的 BO。

**下一步两个候选**：
1. **把 `pub=211 ms` 拆开**：在 `publishMapped()` 里按 span 计时（>1 ms 的 span 打一行），确认成本是页数还是数据量。
   这是唯一还没被测过的量，且它直接决定 WaitFence 会不会超时。
2. **给导入 BO 走大页/连续**：`importTask` 时按 64 KiB（16 页）合并请求，或让插件的 `BoAlloc` 走 `allocateSystem`。
   改的是"span 数"，不是"pool 容量"。

<!-- appended 2026-11-19 03:30 -->
### 2.86 2026-11-19 11:15~11:30 fix304 **拆开 pub：只有 1 ms，且 fix303 的 GFXFAIL 解读要撤回**

**做法**：不碰 publish 的语义，只在 `NativeAdrenoSubmit.cpp` 的 `vm_->publishMapped()` 前后读缓存层自带的
`native_adreno_cache_stats[5]`（{累计 ticks, 累计 bytes, 单次最长 ticks, 调用次数, write-combined 页数}），打印一行
`MUYU PUBT n= us= mcalls= mbytes= mus= ever=`。上限 80 行。

**一个工程坑**：先想用 boot-arg `muyu-pub-trace=1`，结果 payload 命令行 1013 B + 17 B > 1016 B 上限，`unixnu` 拒绝，
脚本继续往下跑，**产出的镜像 sha256 与 fix303 完全相同**（`9398bf90…`）——差点拿旧镜像当新轮次跑。改成编译期常量
`kMuyuPubTrace`，这一轮 cmdline 与 fix303 逐字节相同。

**结果**（`logs/vendor_boot_gpu_fix304-logs/muyu-6743f965`，kernel=175 s，1250 行，OFFER=3 / SWAP=3 / GFXFAIL=6，
表面 `nz=8344 cb=d8060180` 与前三轮相同）：

```
MUYU PUBT n=1  us=748  mcalls=11  mbytes=8753152  mus=744  ever=11us
MUYU PUBT n=8  us=400  mcalls=309 mbytes=10194944 mus=374  ever=11us
MUYU PUBT n=43 us=439  mcalls=429 mbytes=10686464 mus=399  ever=11us
MUYU PUBT n=12 us=1129 mcalls=463 mbytes=10829824 mus=1052 ever=11us
MUYU PUBT n=2  us=933  mcalls=894 mbytes=12374016 mus=820  ever=11us
```

**结论一**：`publishMapped()` 真实成本 **0.39~1.13 ms**，每次发布 309~958 次 maintain 调用、覆盖 8.7~12.6 MB，
单次最长 **11 µs**（`ever=11us` 是全局最大值，所以从未有过慢调用）。**fix301 的 `pub=211855us` 不是 publish**——
它量的是 `tLoop→tPub` 这段，而当时 `kMuyuDiag` 还开着，中间夹着那次「每次提交都做」的 IB 头 dump（`peekWordsUncached`
clean+invalidate 1 KiB + 拷 256 dword + `MUYU SUBD`）。fix302 把那段关掉，pub 就回到毫秒级。**"提交慢 211 ms 导致
fence 超时"这条链断在第一步。**

**结论二（撤回 §2.85）**：`MUYU GFXFAIL m=6 st=e00002d6 … req=8/0` 里的 `req=<fence>/<timeout>`，**timeout 恒为 0**，
出处是 Turnip 的 `tu_knl_darwin.cc dw_wait_fence_raw(dev, bo->fence, 0)` —— 零超时**非阻塞 poll**，`VK_TIMEOUT` 是
"还没好"的正常应答。`sub=N ret=N-1` 是"一个 job 在飞"的正常语义。**这不是故障，也不是停帧原因**——`GPU-HANDOFF.md §69.53`
和本文件 §2.13 早已定性过，我在 §2.85 又踩了一遍。`GFXFAIL` 这一行从此只当心跳看，不再当判据。

**两轮合起来剩下的确定事实**：显示端活到 175 s（`kick` 累积到 5.5 万，fix303）、发布 1 ms、CP 在消费 ring
（RPTR 0x7d→0xf4）、GPU 各块在超时那刻全空闲（fix303 GX 行）、前端在 ~136 s 后不再送 swap（fix301 trace 152 s 静默）。
**内核里能测的都已测完**：剩下唯一没分开的是「CP 有没有真的取走那一次提交」——fix305 在 `writeWptr` 之后直接采样 RPTR。

<!-- appended 2026-11-19 03:38 -->
### 2.87 2026-11-19 11:30~11:36 fix305 **kick 探针：CP 每次都立刻取走提交；顺带发现"渲染端静默"这个前提也是错的**

**做法**：`NativeAdrenoRing::submitWords()` 在 `writeWptr(end)` 之后立刻采样 `CP_RB_RPTR`，最多 40 次 ×10 µs（400 µs），
再读一次 fence 字：`MUYU KICK seq= end= r0= r1= spins= fw=`。上限 48 行。

**结果**（`logs/vendor_boot_gpu_fix305-logs/muyu-6754c148`，kernel=175 s，1238 行）：

```
seq=1  end=11  r0=11 r1=11 spins=0  fw=1      ← 传完 RPTR 就已经在 end
seq=2  end=1c  r0=14 r1=1c spins=1  fw=2
seq=5  end=3b  r0=34 r1=3b spins=1  fw=5
seq=7  end=52  r0=44 r1=52 spins=1  fw=7      ← 前 7 次：10~20 µs 内 RPTR 到 end，fence 立刻写成自身序号
seq=9  end=a4  r0=8f r1=8f spins=40 fw=8      ← 之后：400 µs 内到不了 end，fence 停在 seq-1
seq=12 end=d9  r0=d0 r1=d0 spins=40 fw=11
seq=17 end=1dc r0=147 r1=187 spins=40 fw=16   ← RPTR 明显在走（147→187），只是没走完
seq=22 end=2c0 r0=2b8 r1=2c0 spins=1  fw=22   ← 也有几次立刻完成
seq=41 end=561 r0=561 r1=561 spins=0  fw=41
```

**结论一（否证"CP 不取提交"）**：RPTR 每次都在动、而且多次在 10 µs 内到达 `end`。**WPTR 投递没有问题**，
`writeWptr` 这一层可以从怀疑名单里划掉。后面那些 `spins=40 fw=seq-1` 是"这一帧的 IB 还没跑完 400 µs"，
即正常的一个 job 在飞，与 §2.86 撤回的 GFXFAIL 语义一致。

**结论二（新事实，比上面更值钱）**：这 48 行的时间戳把渲染端的行为直接摊开了——

```
seq 1..5    51.6 ~ 53.7 s        （启动期，稀疏）
seq 6..7    134.54 / 134.57 s
seq 9..11   136.08 / 136.68 / 137.60 s
seq 12..48  149.17 ~ 150.75 s    ← 1.6 秒里 37 次提交，约 23 Hz
```

也就是**在显示侧最后一次 `MUYU OFFER`（136.60 s）之后两秒，渲染端还在以 23 Hz 提交**。之前几轮反复写的
"渲染端在 136~152 s 静默/停手"**没有依据**——`frames.trace` 的"前端静默"读的是另一类记录，不等于没有提交。
真正的裂缝是 **submit 与 offer 分离**：GPU 一直在画，画面不再送进 scanout client。

**一个待定项**：KICK 行不打 pid，所以这 37 次提交属于 backboardd 还是别的进程还没定；fix306 的 BEAT 行给了
submit / offer / swap 的总量关系，并且把 KICKS 行延伸到日志末尾（`MUYU KICKS seq= end= r= fw=`，每条一次读，上限 360 行）。

<!-- appended 2026-11-19 03:46 -->
### 2.88 2026-11-19 11:37~11:45 fix306 **心跳暴露了一件更糟的事：`MUYU OFFER`/`MUYU SWAP` 是限流的，"3 帧"这个数字从头到尾是假的**

**做法**：① `NativeAdrenoRing` 在 fix305 的 48 条轮询行之后改成每条一次读的 `MUYU KICKS`（上限 360）；
② `GpuPowerProbe` 的 DCVS 循环里每 2 s 打一行 `MUYU BEAT t=%us sub=%u off=%u acc=%u rej=%u`，
读的是 `native_adreno_wptr_fence[0]`（提交数）、`native_legacy_gpu_offer_calls`（offer 数）、
`native_legacy_swap_accepted/rejected_count`（显示接受的 swap）。

**结果**（`logs/vendor_boot_gpu_fix306-logs/muyu-674161c2`，kernel=175 s，1267 行，`errors=1`）：

```
MUYU BEAT t=55s  sub=5  off=0 acc=0 rej=0
MUYU BEAT t=132s sub=5  off=0 acc=0 rej=0
MUYU BEAT t=154s sub=32 off=8 acc=8 rej=0
MUYU BEAT t=174s sub=32 off=8 acc=8 rej=0
MUYU KICK  seq=31 151.756 end=337 r0=32f r1=337 spins=1 fw=31
MUYU KICK  seq=32 151.776 end=346 r0=33d r1=346 spins=1 fw=32      ← 最后两次提交
MUYU OFFER n=3 137.843（之后无行，但 off 实际涨到 8）
```

**结论一（数据订正，影响前面所有轮次）**：`MUYU OFFER` 只在 `n<=3 || n%64==0` 时打印，
`MUYU SWAP` 只在 `n<=3 || n%128==0` 时打印（`LegacyDisplayProbe.cpp:82` / `:274`）。
所以历次记录的"只有 3 帧 / 3 次 swap"**是打印限流，不是帧数**。本轮真实值：**32 次提交、8 次 offer、8 次 swap 全部接受、0 拒绝**。
`fix297 好轮 12 帧`、`fix302/303/304 3 帧` 这些数字都不该再横向比较。

**结论二**：本轮整条管线停在同一秒——最后提交 151.78 s，之后 sub/off/acc 三个计数一直冻到 174 s。
所以 fix305 §2.87 里"submit 比 offer 多活两秒"的读法**也撤回**：那是拿限流后的 OFFER 行去比未限流的提交数。

**结论三（本轮最有价值的新线索）**：`132.027 s` 的普通内核行（不是我加的探针）：

```
process SpringBoard[26] caught waking the CPU 45001 times over ~10 seconds,
averaging 4223 wakes / second and violating a limit of 45000 wakes over 300 seconds.
```

`osfmk/kern/task.c:8070` 的 wakeups 账本触发，limit = 150/s，SpringBoard 跑到 **4223/s**；
行里没有 `FATAL`，所以它没被直接杀掉（`TASK_RUSECAP_FLAGS_FATAL_WAKEUPSMON` 未置），只收到 EXC_RESOURCE。
但 `MUYU CLOSE SpringBoard st=0 live=7 rows=1100 forced=0 um=66` 就发生在 **151.703 s**，
紧接着 151.756/151.776 是最后两次提交，152 s 后全部归零。**"桌面停手"和"SpringBoard 关掉 GPU 连接"是同一秒的事。**

**下一轮的方向**（不再是 GPU/fence/显示驱动）：
1. 弄清 SpringBoard 那 4223 wakes/s 是什么在转——它的 ABI 行 `MUYU ABI x777 p64 n4 SpringBoard s2/0` 说明它在正常调用，
   所以更像是某个线程在零超时轮询（我们自己的 `WaitFence` 就是零超时语义）。
2. 确认 151.7 s 那次 CLOSE 之后 SpringBoard 是否还活着（有没有重新 OPEN）——若它退出且不重开，桌面就永远回不来。

<!-- appended 2026-11-19 03:51 -->
### 2.89 2026-11-19 11:50 fix307 **先把"132 s 的 4223 wakes/s"和"151.7 s 的 CLOSE"这两件事拆清楚**

先把 fix306 日志里那两条线索逐字核实，避免又拿着错读法往下走：

**一、wakeups 告警确实是原生 xnu，不是我们的探针。**
`grep "caught waking the CPU"` 全树只有一处：`osfmk/kern/task.c:8070` 的 `os_log`。`UniXNU/` 里（排除 `out/`）零命中，
说明没有任何 patch 改过它。所以这行是系统的 WakeupsMonitor 判据（limit 150 wakes/s 折算成 45000/300 s），
`TASK_RUSECAP_FLAGS_FATAL_WAKEUPSMON` 未置 ⇒ 只发 EXC_RESOURCE，不杀进程。

**二、`MUYU CLOSE SpringBoard st=0` 是"干净拆除"，不是崩溃路径。**
`NativeAdrenoPublish.cpp:617` 的 `torn=!status`：`status` 依次取 `releaseAll` / `forgetVm` / `destroyVm` 的返回值，
`st=0` 三者全成功 ⇒ 地址空间被正常销毁、槽位释放（`forced=0` 也印证没走"放弃地址空间"的分支）。
`MUYU TAIL SpringBoard pid=26 seq=1046 n=3 last=17/0,15/0,1/0` 三次隧道调用状态都是 0（`ffffffff` 才是"死在调用里"），
所以**不是崩溃在 GPU 调用中**——是那个进程自己（或它的退出路径）把连接放掉了。
151.647~151.690 的 4 条 `MUYU UMJ n=56/60/64 ... spans=1/1` 是拆除前的连续 unmap（全局 `um=66`），顺序也是对的。

**三、4223 wakes/s 不是我们的 IOUserClient 造成的。**
`MUYU ABI` 行的 `x` 是 `ext_entries`（进驱动的 external method 次数）：
`x777`（149.212 s，SpringBoard）→ 全程 777 次 / 149 s ≈ **5 次/秒**。而告警说的是 4223 wakes/s。
差三个数量级，所以那两个数不是同一件事。驱动里也没有任何 `wakeup`/`assert_wait`/`IOLockSleep`
（fence 等待是 `IODelay(10)` 忙轮询），即 **wakeups 不是我们广播唤醒出来的**，它来自用户态自己的
mach 端口/定时器轮询。§2.88 提的"选项 1：按 pid 统计 WaitFence 轮询者"因此价值不大——ABI 计数已经把它否掉了。

**四、151.8 s 之后 SpringBoard 在整个窗口里再无任何字样**（`grep -i springboard` 在 152~175 s 为空）。
剩下只有定时器：`MUYU BEAT`、`MUYU FBW n=16/17 want=0 armed=1`、`MUYU HC tick=240 hangs=0`，
以及 `kernel_task s2/e00002d6` 的 ABI 行（timeout 的那几个是我们自己的测试线程）。

**所以现在真正没答的问题只剩一个**：151.703 s 那次干净 CLOSE 之后，pid 26 到底还在不在。
- 若**不在了** ⇒ 桌面是被 SpringBoard 退出带走的，靶子转向"为什么退出"（132 s 的 EXC_RESOURCE 是不是诱因）。
- 若**还在** ⇒ 它活着却不重开 GPU 连接，靶子转向"为什么不重开"。

**fix307 就测这一件事**，改动 3 处、只加字段：`GpuPowerProbe.cpp` 加了 `beatScanProcess()`（复用文件里已有的
`proc_iterate(PROC_ALLPROCLIST)` + `proc_name_address`，与 `scanProcess` 同一套），BEAT 行扩成
`MUYU BEAT t=%llus sub= off= acc= rej= sb=%u procs=%u`，`sb` = 名字匹配 `SpringBoard` 的进程数（0/1），
`procs` = 进程总数（用来区分"真没了"和"扫描坏了"）。镜像 `fw/vendor_boot_gpu_fix307.img`
（sha256 `f5727b1e…`），cmdline 未变，内核 sha256 `d62fff3f…`。

<!-- appended 2026-11-19 04:00 -->
### 2.90 2026-11-19 11:55 用户指令「把 piano 加入研究对象」——顺带推翻"uke 没有可抄的代码"这个前提

**新增六个本地对象**（清册见 `RESEARCH-SUBJECTS.md`）：

| 本地目录 | 仓库 | pin |
|---|---|---|
| `UniXNU-piano/`（含 `modules/Piano` 子模块） | `xiaomi-pad-8-pro-development/android_device_xiaomi_piano-unixnu` | `d4f160c` / `c0726fb` |
| `UniXNU-sm8750-common/` | `IssacL04/UniXNU-sm8750-common` | `feaa135` |
| `refs/NativeAdreno/` | `Allenwdk/NativeAdreno` | `22abfe4` |
| `refs/NativeMobileDisplay/` | `Allenwdk/NativeMobileDisplay` | `f3e29a2` |
| `refs/AdrenoMetal/` | `Allenwdk/AdrenoMetal` | `854f99a` |

`UniXNU/devices.toml:2117` 里那个 `code002-2/UniXNU-piano`（rev `98b3f94a`）已经 **404**，取不回来；
piano 的事实一律以 `xiaomi-pad-8-pro-development/*` 这份为准。

**piano 做到了什么**（README）：RAM 引导、挂 iPadOS 根、launchd 到桌面、触摸可用、
**A830 驱动在核内跑、Metal 插件把图标画对颜色**；桌面约 25 fps，小组件白块；macOS 27.3 内核未链接。
它跑的是 **21H461，和我们同一个构建**。也就是说"帧在流"这件事它成立，只是慢。

**必须纠正的一条旧结论**：§2.83 与早期文档写过"uke 的 `drivers/` 只有 3 个，AdrenoMetal 桥和 GopFramebuffer 都没有，
没有可抄的代码"。那只说明 uke **树内**没有 —— `UniXNU-uke/feeds.toml:21~39` 把三个仓库 pin 下来用。
现在三个 pin 都在 `refs/`，实测差异：

```
桥    refs/AdrenoMetal@854f99a   122 文件 / 7232 行  vs  我们 123 文件 / 7901 行
      NativeBridgeMetalFrontend.mm  4934 vs 5352 行，差异 444 行，内容全是我们的诊断
      diff -rq 只有 8 个文件不同
显示  refs/NativeMobileDisplay@f3e29a2  vs 主树 GopFramebuffer  → 只有 2 个文件不同
      vs muyu-17 的副本 → 4 个文件不同；NativeLegacyDisplay.cpp 906 vs 974 行，差异 956 行
GPU   refs/NativeAdreno@22abfe4  12079 行  vs  我们 10510 行；13 个文件有差异
      Submit 890/2006、Vm 623/1568、Publish 1234/1614（上游短、我们长）
```

即：**我们的三个驱动都是"验收版 + 我们自己的增量"，不是从零自有实现**。桥只差 444 行、显示主树只差 2 个文件，
而提交/VM 那两个文件我们比上游多出一倍的行数——这就是"关掉诊断帧数仍不变"的物理解释，也意味着
**"退回上游行为做 A/B"现在是零取件成本的实验**（`refs/` 里直接有那份代码）。

**piano 的显示/GPU 启动参数**（`board.toml:170` 摘要）：
`sheng-vsync=60 sheng-vsync-fixed=1`、`offline-legacy-*` 一串、`sheng-fb-gpu=1 sheng-fb-bgra=1 pagani-fb-flip=1`、
`pagani-gpu-va=4 pagani-gpu-pool=256 pagani-gpu-status=3`、`sheng-gpu-metal-opens=0`。
注意它的 `sheng-vsync=60` 在 `NativeLegacyDisplay` 里是"**不改** `IOMFBDisplayRefresh`"（代码里 `hz<=60` 直接 return），
所以那个 `-fixed=1` 在 60 下是空转；我们设 144 会真的去改刷新率属性——**"改/不改"这个变量我们从未 A/B 过**。

**待用的五项**（详见 `RESEARCH-SUBJECTS.md` §四）：`NativeDpu.h`+`DpuProbe.cpp`（DPU 直扫）、
`crash-trace`/`user-trap-report`/`stall-probe` 三个补丁（我们的崩溃盲区）、`NativeDisplayTiming.h`（µs 周期 + TE 测量）、
`Adreno830` 的 `A830Recovery`/`A830Sched`/`A830Votes` 分层、板级 schema v2。

<!-- appended 2026-11-19 05:36 -->
## §2.91 revert1：把 4072 行驱动增量全部退回验收 pin 的 A/B（2026-11-19）

用户定的方向是"走别人走过的路"，于是做了最彻底的一次：三个 submodule 全部 `git stash` 到干净的
验收 pin（Adreno740 `22abfe4` / AdrenoMetal `854f99a` / GopFramebuffer `f3e29a2`），
板级 GopFramebuffer 副本与 GpuPowerProbe 不动，重编内核（哈希 `9eded435…`，比 fix307 的
`d62fff3f…` 小 42 KB，正好是删掉诊断代码的量），出镜像 `fw/vendor_boot_gpu_revert1.img`，上机。

**回退编译需要的两处适配（已随恢复撤回）**：
- 上游 pin 的 AdrenoMetal 有两个 static 函数未使用，撞 `-Werror`：`build-adreno-metal-plugin.py` 加了 `-Wno-unused-function`。
- 板级日志读 11 个我们自己加进 NativeAdreno 的诊断符号，纯净 pin 里没有 → 链接失败。
  临时在 GpuPowerProbe.cpp 末尾补了 11 个零填充 `extern "C"` 定义（等价于"探针全关"）。
- 钩子上 sheng（跑同一 pin 且全通）只装 `dram_read32/cached_read32/line_audit`；我们的
  `frame_window`/`dram_write32` 是自造 slot，纯净 pin 没有 → 那两轮里摘掉。

**结论：症状逐项相同，驱动增量中性。**

| 项 | fix306（含全部增量） | revert1（纯净上游 pin） |
|---|---|---|
| OFFER / SWAP | 3 / 3（限流打印值） | 3 / 3 |
| FBW 末行 | `transferred=0 gpu=0 vn=15163 kick=12245` | `transferred=0 gpu=0 vn=15230 kick=12222` |
| BEAT sub/off/acc @175s | — | `102 / 8 / 8` |
| 日志行数 | 1267 | 1034 |

- GPU **一直在提交**（sub 从 115s 的 6 涨到 175s 的 102，不是 3 次就停），off/acc 也一路涨到 8。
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
GpuPowerProbe 的两个钩子已装回；仓库回到 fix307 之后的正常工作态。

<!-- appended 2026-11-19 05:43 -->
## §2.92 fix307 上机：排除"SpringBoard 崩溃"假设（2026-11-19）

跑现成 fix307 镜像（`f5727b1e…`，BEAT 行新增 `sb=`/`procs=`），233s 自动重启，msgbuf 269085 B 抓到 kernel 206s。
`beatScanProcess()` 用 `proc_iterate(PROC_ALLPROCLIST)` + `proc_name_address` 数进程，SB 计数 = 名字以 "SpringBoard" 开头的进程数。

**BEAT 判读（决定性）：**

| 时刻 | sub | off/acc | sb | procs |
|---|---|---|---|---|
| 55–117s | 5 | 0/0 | 0 | 1→3 |
| 134s | 10 | 3/3 | **1** | **109** |
| 150s | 10 | 3/3 | 1 | **198** |
| 166–176s | 10 | 3/3 | **1** | 196 |

**SpringBoard 在整个卡死期间一直活着（`sb=1`），进程数稳定在 196 = 完整桌面规模。** 卡死前 procs 从 1→3→109→198 是正常桌面拉起过程。

FBW 与 revert1 同一死锁：vn 115→14329 后连续 3 条卡死在 14329，kick 720→12255 空转，
`transferred=0 gpu=0 bypass=0 want=0 armed=1`；OFFER 3 次全 `acc=0`、SWAP 3 次 `st=0`，与 revert1 逐项一致。

**结论：根因排除 SpringBoard/用户态崩溃，锁定在 display work loop 的 swap retire 死锁（微观、局部）。**
此前 fix306 看到的 4223 wakes/s 是 backboardd 忙轮询 fence 的**现象**不是死因（fence 零超时 poll，e00002d6）。
下一步应聚焦 board 的 `retireSwap`/`finishTransfer`/`kickSwapQueue` 为什么在 unretired swap 上停住，
而不是再去查驱动、参数、用户态。fix289 测过 early-retire=1/0 都 wedge，需找第三条路。

**注意**：这轮 sub 只到 10 / off 只到 3（revert1 是 102/8），是 BEAT 采样口径与 log 截止时刻差异，不影响 sb=1 结论。

<!-- appended 2026-11-19 05:45 -->
## §2.93 更正：sheng 并非"纯 CPU-copy / 无 GPU handoff"（2026-11-19）

§2.91/§2.92 里把 sheng 全通归因于"纯 CPU-copy 架构、无 GPU handoff presenter"——**这是错的，撤回**。
核对：sheng `board.toml:179` 有 `sheng-fb-gpu=1`；`LegacyDisplayProbe.cpp:550-556` 调 `native_gop_presenter_create()`
→ `set_source` → `init/attach/start` → 赋给 `gpuHandoffPresenter`；`:255` 的 `native_legacy_gpu_offer` 同样
`return gpuHandoffPresenter && native_gop_gpu_offer(...)`。sheng 与 muyu 是同一套 handoff 架构。

**概念澄清**：CPU-copy 不是一种"架构类型"，而是同一套显示驱动里搬运一帧的两种做法之一。
每帧先试 GPU-handoff（`native_legacy_gpu_offer`，成功则 presenter compute copy + GPU 回调 retire swap），
返回 false 才 fallback 到 CPU-copy（`native_legacy_copy_pixels`/`copy_diff`，CPU 自己 finishTransfer）。
- CPU-copy：慢（143–285 ms/帧）但闭环短、不依赖 GPU 回调；代码在 NativeLegacyDisplay.cpp:758。
- GPU-handoff：快，但闭环要等 GPU 回调 retire swap——GPU 不回调 = swap 不回收 = work loop 卡死。
- revert1/fix307 日志 `bypass=0 transferred=0` ⇒ 卡死时连 CPU fallback 都没走到，帧停在 offer 这一步。

**影响**：给用户的"强制 CPU-copy"实验选项前提不成立，价值需重估。sheng 全通的真实原因未定，不得再用"纯 CPU-copy"当结论。
fix307 的 `sb=1`/procs=196（SpringBoard 存活、死锁在 swap retire）不受此更正影响，仍成立。

<!-- appended 2026-11-19 05:53 -->
## §2.94 照抄 sheng 全通 GPU 参数（2026-11-19，用户要求"照着别人做"）

用户明确指示：停止自造 A/B/诊断，照抄唯一同 OS（21H461）+ 同 GPU IP 代 + 全通的 sheng 树。
对实际生效 cmdline 做参数集合比对（board.toml + build 脚本注入），sheng 有而 muyu 缺的 GPU 参数 3 个：
`sheng-cpufreq=3` / `sheng-gpu-perf=8` / `sheng-backlight=1`（sheng board.toml:174/181/190，均正常开启）。

**改动（严格照抄，非自造）**：
- board.toml:811 `ml-timeout-lock-panic-scale=40`（muyu 诊断专属、sheng 没有）→ 换成上述 3 个 sheng GPU 参数。
- build-gpu-fix.sh:58-60 去掉 `muyu-vsync-always=1`（fix303 自加、sheng 没有），carrier `swCDpdB`→`swCDpd`（去自加的 B）。
- `sheng-gpu-addon=1` 本就由脚本注入(58行)，board.toml 里的注释行不动，避免重复。

**硬约束**：payload.py cmdline 上限 1016 B。改前 1013 B(余 3)，改后 1012 B(余 4)，未超限——
超限会被 unixnu 拒绝并静默沿用旧镜像（旧坑），故每次都实测长度。

**结果**：GPU 参数集合与 sheng 逐项一致：
smp=1 / cpufreq=3 / aks=1 / gpu-power=9 / gpu-metal=1 / fb-gpu=1 / gpu-perf=8 / gpu-addon=1 / backlight=1 / vsync=144。
镜像 `fw/vendor_boot_gpu_shengcopy.img`。参数改动不重编内核，只重新打包。

<!-- appended 2026-11-19 06:03 -->
### §2.94 结果（上机 2026-11-19 14:02）
镜像 `2f432fb6…`，338s 自动重启，日志 logs/vendor_boot_gpu_shengcopy-logs/muyu-675a0e1f。
**参数生效确证**：`MUYU CLKP pll0 ~892MHz`（fix287 时 ~249MHz，uke floor 348/top 680）——gpu-perf=8 把 GPU PLL0 拉到 892MHz，与 sheng 同档。
**症状逐项不变**：
- FBW vn 卡死在 18420（连续 3 条），`transferred=0 gpu=0 bypass=0 want=0 armed=0`
- OFFER 3 次全 acc=0 / SWAP 3 次 st=0，与 fix307 / revert1 逐项相同
- BEAT sb=1 procs=190，SpringBoard 全程存活
**结论**：GPU 参数（含频率）对齐 sheng 后症状不变 ⇒ 排除"GPU 配置/频率不对"。至此已排除：驱动增量(revert1)、GPU 参数(本节)、用户态崩溃(fix307)、vsync/参数A/B、ABI。
唯一剩下的差异在板级显示/swap-retire 逻辑本身（LegacyDisplayProbe / NativeLegacyDisplay / GpuPowerProbe 的 kick-retire 链）。

<!-- appended 2026-11-19 06:03 -->
### §2.94 收尾：照抄到这里已无同层对象可抄
排查 sheng 是否有一段 muyu 缺的"swap retire 内核实现"可直接照抄：
sheng 多出的 `OfflineLegacySwap.mm`/`OfflineGOP*.mm`/`OriginalRenderBoxPresentation.mm` 经核对是
`build-offline-metal-api.py` 编成的**用户态诊断小程序 air-native**（sheng 自己的 bring-up 探针），
不在内核 swap 路径上；muyu 的内核 swap 逻辑在 LegacyDisplayProbe.cpp + NativeLegacyDisplay.cpp，与 sheng 同源。
因此盲目搬这些文件修不了 muyu 卡在 `kickSwapQueue`/waitSwap 的死锁——不是同一层。

**"照着 sheng 做"已落地的两次硬照抄**：① revert1 = 三驱动退到与 sheng 相同的验收 pin；② shengcopy = GPU 参数逐项对齐 sheng。
两次症状完全相同，且 fix307 证明 SpringBoard 全程存活。结论：muyu 与 sheng 的差别不在驱动版本、不在 GPU 参数/频率、不在用户态。

<!-- appended 2026-11-19 06:12 -->
## §2.95 照抄上游 NativeMobileDisplay@f3e29a2 显示驱动的尝试（2026-11-19，未成功）

用户："现在也就显示驱动和gpu驱动，随便试了"。GPU 驱动 revert1 已试（中性），这次试显示驱动。
sheng 树内**没有**显示驱动源码，全靠 feeds 拉上游 `NativeMobileDisplay@f3e29a2`（NativeLegacyDisplay.cpp 906 行）；
muyu 用自己改的板级版（974 行，diff 954 行）。把 refs 全套 8 个文件覆盖到板级目录，编译。

**结果：编译失败，89 个错，照抄此路不通。**
- 直接错：`native_legacy_display_allocate` 返回 `IOService*` 与 `NativeLegacyDisplay*` 不匹配；
  加 cast 后暴露真因 `NATIVE_LEGACY_LEAVES` → `unknown type name`。
- 根因：**`OriginalLegacyFramebufferABI.h` 不是静态文件，是 muyu 的 build-native-legacy-display.py 动态生成的**，
  脚本会扫描当前 NativeLegacyDisplay.cpp 的源码特征来决定是否生成 `NATIVE_LEGACY_LEAVES` 宏及 7 个 backend leaves。
  换成上游源码后脚本不认，生成的 ABI 头缺宏 → 一连串错。
- 板级版那 954 行 diff 正是为适配这个 ABI 脚本而生。**要照抄上游显示驱动就得连 sheng 整套构建体系一起移植**，成本极高。

**收尾**：已从 `_archive/pre-restore-2026-11-19/board-gopframebuffer-fix307.tgz` 恢复板级显示驱动（974 行，fix307 状态），
删掉临时拷入的 NativeGpuTrace.h，重编内核 0 错误，产物 20462928 B。仓库回到 fix307 工作态。

**至此"照着别人做"三条硬路全部走到边界**：① 驱动退验收 pin(revert1) 中性；② GPU 参数对齐 sheng(shengcopy) 中性；
③ 上游显示驱动(本节) 构建系统不兼容。sheng 全通不是靠一段可搬运的代码，其差异在整套构建/ABI 体系，无法局部照抄。

<!-- appended 2026-11-19 06:16 -->
## §2.96 移植 sheng 整套构建体系：发现上游显示驱动源码本地残缺（2026-11-19）

用户同意移植 sheng 整套构建体系。逐步做，每一步都编译验证：

**两套体系差异**（build-native-legacy-display.py sheng 302 行 vs muyu 403 行；build-arm-driver.py sheng 109 vs muyu 301）：
muyu 多出 TARGET_ABI 硬编码(24A446)、GPU/SMMU/GMU/touch 表生成、 múyu 专属 probe；不能整文件替换，否则丢硬件适配。
真正影响显示驱动编译的只有两点，逐一套用：
1. uke 脚本在生成的 ABI 头注入 `#define NATIVE_LEGACY_LEAVES(X) X(211) X(245) X(246) X(306) X(307) X(338) X(345)`
   （uke build-native-legacy-display.py:102）；muyu 脚本删了这行。补上 → 编译错从 89 降到 3。
2. 剩余 3 错全是 `kRequestMasks` 未定义。

**决定性发现**：上游 `NativeLegacyDisplay.cpp`（refs@f3e29a2，906 行）引用 `kRequestSurfaces/kRequestMasks/kRequestDims/kRequestRect0/kRequestOptions`
等常量，但**全盘任何一个 NativeLegacyRequest.h 版本都没有定义它们**。这份 refs 906 行源码是**残缺快照**——
sheng 全通靠的是 `unixnu fetch` 从远端拉下来的完整版（.gitmodules submodule），本地 sheng 树连 drivers/ 目录都没有
（只有 board.toml/package/scripts），本地 refs 只是不完整副本。

**结论：照抄 sheng 显示驱动在本地无法完成——不是构建体系不兼容，是 sheng 真正用的那份源码本地不存在。**
继续补那 5 个常量 = 自己造代码，违背"照着别人做"，不做。

**收尾**：已从 fix307 备份恢复板级显示驱动（974 行）、撤销脚本注入的 leaves 宏、删除临时 NativeGpuTrace.h，
重编内核 0 错误。仓库回到 fix307 工作态。

**唯一可能的推进路径**：若能拿到 sheng 通过 `unixnu fetch` 拉取的完整 NativeMobileDisplay submodule 源码
（含 kRequest* 常量定义），照抄才有对象。这需要远端 fetch 权限/网络，或用户提供该目录。

<!-- appended 2026-11-19 06:25 -->
## §2.97 照抄 uke 显示驱动 + 发现 swap 单入口死锁（2026-11-19，编译通过已上机）

用户同意移植 sheng 整套构建体系。过程逐步收敛，最终**照抄的是 uke**（同 gen7_11_0 已验收，且本地源码完整）：

**本地源码真相**：sheng 树连 `drivers/` 都没有（只 board.toml/package/scripts），靠 `unixnu fetch` 拉 submodule；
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
`if(next || previous!=self+5480 || tail!=bytes+2960) return false;` —— 只要队列有第二个 swap（next 非空）就拒绝 retire。
uke 版（`int-132` 修复）接受 next 存在，把下一个 swap 提升为队头并修正 prev 链接。
这与 8 次 offer 后 waitSwap 死锁、`vn` 卡死、`kick` 空转的症状**高度吻合**。已照抄 uke 多入口版。

**编译**：0 错误，内核哈希 `f18b4df8…`（≠fix307 的 d62fff3f），源码 906 行，镜像 `fw/vendor_boot_gpu_ukeport.img`（sha 44fb8c28…，上机中）。

<!-- appended 2026-11-19 06:29 -->
### §2.97 结果（上机 2026-11-19 14:29，镜像 44fb8c28…，日志 muyu-6753a2ef）
**里程碑：swap 死锁解除了。** 之前所有轮次 offer/swap 卡在 3 次、vn 卡死；这一轮
`verify_swap failed` 从 swap id 1 一路到 **6394（6409 次）**，BEAT rej 从 0 涨到 6206——
swap 完全流转。照抄 uke 的多入口 `activateOnlyPendingSwap` 直接消除了 waitSwap 死锁。

**新瓶颈（卡点前移）**：每一帧都被 `validateSwap` 以 **r=4（surface 属性）** 拒绝：
`MUYU REJ r=4 cls=IOSurface sv=fffffff90040e308,0,0,0 st=80000007,80000006,ff000000 opt=0,0,0 sz=3200x2136 rect=0,0,3200,2136`
BEAT: `sub=36 off=0 acc=0 rej=6206 sb=1 procs=204`；SpringBoard `s2/e00002d6`（fence 零超时 poll）。
GPU 提交停在 36。这是上游 validateSwap 的 6 项 surface 检查——板级版曾有 fix33/§G.4 专门放宽过（但那是为了绕过日志淹没，
不一定是真因）。下一步：用 `native_legacy_srej_values`（上游源码已有该记录）定位 r=4 具体卡在哪个属性，照抄 uke 的判据。

**注意**：这一轮没有了 MUYU OFFER/SWAP/FBW 标记——它们是板级版加的 hook，上游源码不调用，属正常。
替代判据用 verify_swap 计数、REJ、BEAT、TAIL。

<!-- appended 2026-11-19 06:29 -->
### §2.97 r=4 根因（确认）
SREJ: `w=3200 h=2136 fmt=62336138 planes=2 stride=3200 alloc=34177024 len=34177024`。
`0x62336138` = 'b3a8' = muyu 板独有的 **10-bit 10-10-10-2 packed surface**（plane0 每像素 4 字节 packed，plane1 每像素 1 字节 alpha，共 5 字节/像素）。
上游 validateSwap 只认 `nativeScanoutFormat = nativeBgra || nativeHalf`，不认 b3a8 → r=4 每帧拒。
板级版为此有三处适配（备份 _archive/.../board-gopframebuffer-fix307.tgz 里）：
- `enum {NativeTenBitRgb=0x62336138}; nativeTenBit(fmt,planes)`（板级 :141-144）
- validateSwap `(tenBit || nativeBgra)` + b3a8 专用 `checkStride=width*4` / `checkAllocation=width*height*5`（板级 :872-884）
- kickOnce 里 tenBit 块：map plane0、CPU 把 packed 10-bit 转 BGRA、再走正常 scanout（板级 :498-506）
**这三处 uke/sheng 都没有（它们没 b3a8），无别树可抄**；只有 muyu 板级版自己有。
即"照抄上游显示驱动"解除了 swap 死锁，但同时丢掉了 b3a8 10-bit 支持——这是 muyu 板特有的、上游没有的适配。

<!-- appended 2026-11-19 06:50 -->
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

<!-- appended 2026-11-19 07:00 -->
## §2.99 b3a8port2 验收通过 + 关屏上日志（2026-11-19 15:00）

**b3a8port2 成功**（日志 `logs/b3a8port2-manual-logs/muyu-11be1a15b/`，内核跑到 333s）：
- `REJ r=4: 0` / `SREJ: 0` / `verify_swap failed: 0` —— b3a8 十进拒绝彻底消失（ukeport 轮 6409 次）。
- `OFFER: 3` / `SWAP: 4` / `MUYU CONSOLE legacy parked` @287s / `sb=1 procs=206` / `BEAT off=7 acc=7 rej=0` —— swap 收下 b3a8、系统活着、用户到锁屏。A 方案（保留 uke 多入口 swap + 接回完整 b3a8 路径）成立。
- **启动 UEFI 用错**：本轮第一次用默认 `c50e76eb`（11-05、27 线版）→ 停在 UEFI。必须用 `MUYU_UEFI=fw/boot-17line-043f7120.img`（10-26、17 线版），与 fix307/shengcopy/ukeport 历史轮一致。已重刷成功。

**屏上日志根因与修法**：muyu 带 `-bravearktextconsole`（kernel text console 画到 framebuffer），靠 transfer 成功后 `vc_set_text_quiet(1)` park，本轮 287s 才第一次 b3a8 swap 成功 → 锁屏被日志盖近 5 分钟。照抄 sheng（全通，仅 `-v`，无 textconsole flag）：去掉 `-bravearktextconsole`，graphics boot 默认抑制 text，屏幕全程无日志；IOLog/panic 仍进 ramoops/msgbuf（muyu-collect.sh 抓取不变）。下一轮验证。

<!-- appended 2026-11-19 07:13 -->
## §2.100 触摸/按键失效根因：fix286 的 offline-hid-input=0 泄漏至今（2026-11-19）

**现象**：b3a8port2 / b3a8quiet 两轮，用户报告触摸和按键都用不了。

**证据**：b3a8port2 日志 `NATIVE-NVT frames=9000 contacts=822 published=822 errors=0 hid=0 wake=0 swipe=0/0/0/0 en=0`——触摸芯片在扫、读到 822 个触点并 publish，但 `native_touch_hid_reports=0`：`native_touch_publish()` 写进 seqlock 后没有 sink 消费，触点进不了 IOHID，SpringBoard 收不到。不是 b3a8 引入（ukeport/fix307 轮同样 hid=0）。

**历史对照**：fix245 / 27-probe 轮 `hid=79`、contacts=76、触摸正常，其 cmdline 为 `offline-hid-input=1`。uke(:249)、sheng(:159) 验收板也都是 `=1`。

**根因**：muyu board.toml:352 `offline-hid-input=0` 是 fix286 的诊断 A/B（注释原文 "Touch is dead in this round by construction"），验证完从未恢复，泄漏到此后每一轮。fix286 本身已证明"关 HID 设备同样不进 UI"（§2.75，11 轮连续失败与 HID 无关），所以恢复 `=1` 不会把桌面卡回去——uke/sheng 两块全通板都用 1。

**修法**：board.toml `offline-hid-input=0` → `1`（照抄 uke/sheng）。重编内核 `f90851c8…`，打包 `fw/vendor_boot_gpu_b3a8touch.img`（待上机）。这轮同时含：b3a8 支持 + 无 textconsole（屏幕静默）+ HID 恢复。

<!-- appended 2026-11-19 07:19 -->
## §2.101 b3a8touch 三项全绿验收（2026-11-19 15:18）

镜像 `fw/vendor_boot_gpu_b3a8touch.img`（sha `1b4af41e…`，内核 `f90851c8…`，cmdline 991B），正确 UEFI 043f7120 启动。日志 `logs/b3a8touch-check-logs/muyu-806303c2/`（内核 197s，跑满 227s 后 autoreset）。

三项判据全部达成：
1. **触摸/按键恢复**：`NATIVE-NVT frames=9000 contacts=146 published=146 hid=153`（此前 hid=0），NativeHidInput open by IOHIDEventDriver 成功。offline-hid-input=1（§2.100）生效。
2. **b3a8 保持接受**：`REJ r=4: 0` / `verify_swap failed: 0` / OFFER=3 / SWAP=4 / `fmt=4`。
3. **屏静默**：`-bravearktextconsole` 去掉，无 textconsole 喷屏。
4. **系统健康**：`BEAT sub=100 off=20 acc=20 rej=0 sb=1 procs=199` 持续到 197s 日志终点，桌面一直在换帧。

尾部 `MUYU CLOSE backboardd forced=5` + `SMMUFAULT fsr=400 far=0` 是 autoreset 前收尾噪声：SMMUFAULT 在成功的 b3a8port2 轮也出现且 far=0（空地址）；BEAT 到终点都健康，桌面没停。

**当前稳定配置**（三项修复全在）：b3a8 完整路径 + uke 多入口 swap（§2.98）+ 无 textconsole + offline-hid-input=1。这是目前最优交付状态。

<!-- appended 2026-11-19 07:28 -->
## §2.102 纯净验证轮（clean）：关全部稳态探针 + 关自动复位（2026-11-19 15:2x）

用户要求：把这轮单独拎出来，关掉所有外加探针、关掉自动复位，人工验证触摸/按键/出帧。基于全绿的 b3a8touch 配置，只去掉诊断、不动功能。

**关探针做法**（编译期开关 `MUYU_QUIET_PROBES=1`，可逆：改 0 即全恢复）：
- 16 个文件注入静默宏 `MUYU_MUTE_IOLog`/`MUYU_MUTE_printf`，展开为 `do { if(0) IOLog(__VA_ARGS__); } while(0)`——if(0) 让编译器认为参数被用（消除 -Wunused 撞 -Werror），分支被优化掉（零开销、参数不求值）。早期用 `do{}while(0)` 直接丢参数会在 BootUiTraceProbe.c 触发 unused variable（cacheBase/pid/tag）编译错，故改此形式。
- 覆盖了全部稳态探针：BEAT/STALL/STUCK/UM/UMJ/CPIB/IB/KICK/KICKS/IMPM/VIEW/USTEXT/ABI/BTN/NATIVE-NVT/THERM/S2CR 等（~250 行）。snprintf-buffer 类（STALL/THERM/S2CR）的最终 `IOLog("%s\n",buf)` 也改成静默宏。
- 编译开关 `kMuyuBeat`、`kMuyuKick` true→false（关掉 BEAT 的 proc_iterate / KICK 的 RPTR 轮询采样块）。
- `muyu-touch-quiet=1` 恢复（触摸 pump 继续跑、finger 仍进 IOHID，只是行不进 msgbuf）。
- **保留**：`BravearkLastLog.c` 的 panic/dump 诊断页（只在 panic 或 dump-at 输出，平时静默，救急用）；`BootLog.c` 的 `[reset]`/`[log]` 功能行；`sheng-log=1`（ramoops/msgbuf 抓取能力仍在，需要时可读）。

**关自动复位**：删掉 `sheng-autoreset=480`（board.toml）。`boot_log_tick()` 只在有该参数时武装 hypervisor watchdog，删掉后无 watchdog、无 deadline 复位，机器留在桌面直到人工断电。sheng-log 保留所以日志仍可抓（若验证中出问题）。

**注意**：本轮关掉 BEAT 后，无法再用日志判据确认系统存活，完全依赖人工肉眼验证（触摸、按键、锁屏是否持续出帧）。

**备份**：`_archive/pre-clean-2026-11-19/{probes-state,drivers-state}.tgz`（改前的三驱动+package 状态）。

<!-- appended 2026-11-19 08:05 -->
## §2.103 拨乱反正：否定"竞态"、纠错"全绿"、根因回到 watchdogd（2026-11-19 15:5x）

用户实机反馈：b3a8touch 轮**触摸先可用、随后失效，约 4 分钟复位**，并明确否定"随机竞态"解释——配置有系统性问题。

**一、先纠正我自己的三处误判（必须记牢，不再犯）：**
1. **"BEAT 到 197s 一直 sub=100/off=20/acc=20 说明桌面持续换帧"是错的。** 数字**不变**恰恰说明换帧停了；BEAT 线程本身在高优先级，不受用户态卡死影响，仍在打印。STALL 的 `sub=77/484→78/485`（3 秒才 +1）坐实冻结。
2. **"hid=153 说明触摸恢复"不能代表 UI 收到事件。** hid>0 只证明触点进了内核 IOHID 队列；用户态一旦卡死，事件到不了 UI。日志判据不能替代实机验证。
3. **"227s 复位是 sheng-autoreset=480 的正常收尾"是错的。** BootReset.c 注释白纸黑字：复位是 Gunyah hypervisor watchdog 咬合（SpringBoard 自旋饿死 ping 线程，"174–246 s no matter what sheng-autoreset said"）。复位本身就是卡死的铁证。

**二、根因链（证据齐全）：**
- 冻结与 GPU 无关：fix167/168/169 去掉 metal/fb-gpu/power 三轮仍冻 175s（§2.62）。
- 真实卡点：`MUYU CLOSE backboardd` 时间线——143s `st=0 forced=0`（正常），185s 起 `st=e00002d6 forced=1→4→5`（backboardd 被**反复强制终止**），随后 BEAT sub=100 冻结、CPU3 tid=1920 spin 43s、~227s watchdog 咬合复位。
- 谁在 force 杀 backboardd：**watchdogd**（用户态看门狗）。而本板 `sheng-disable-watchdogd=1` **被注释掉了**（board.toml 437-440 的 fix160 "dead arg" 结论）。

**三、关键纠错——"dead arg"结论已过时：**
board.toml 里"XNU_WATCHDOG_POLICY 编译掉、sheng-disable-watchdogd 是 dead arg"是 fix160（11-15）写的，**fix265（11-18）已使其失效**：`patches/xnu/zzzzzzzz-braveark-watchdog-policy.patch` 把 kern_exec.c 的 `sheng_boot_watchdog_policy()` 调用改成**无条件运行**（去掉 gate），且当前 `.config` `CONFIG_XNU_WATCHDOG_POLICY=y`、compile_commands 有 `-DXNU_WATCHDOG_POLICY=1`。所以该参数**现在是活的**，能真禁 watchdogd。uke/sheng 验收板都 `=1`。

**四、本轮改动（变量唯一：watchdogd 未禁→禁）：**
- 加回 `sheng-disable-watchdogd=1`（+26B）。
- 删三个**死参数**腾空间（各无 PE_parse_boot_argn 读取点，对应变量无赋值=死变量）：`offline-legacy-wcomb=1`、`offline-legacy-stall-guard=1`、`sheng-backlight=1`（本板无 BacklightProbe/AppleARMBacklight.cpp，是机械照抄 sheng 的无效项）。
- 仅重打包，未重编内核（fix265 调用点已在当前 kernel.macho）。镜像 `fw/vendor_boot_gpu_watchdogd.img`。

**五、预期与下一步：**
- 若禁 watchdogd 后 backboardd 不再被杀、系统持续运行 → watchdogd 误杀坐实，问题解决。
- 若 backboardd 仍卡（只是没人杀了）→ 说明 backboardd 自身在 185s 有真实卡点，需深挖 backboardd 卡住根因（回到 GPU/swap 层，但不是"竞态"，是确定性的第二次卡点）。
- 待验证有效后再清理其余配置问题：过时注释、sheng-tum carrier 隐式编码、其余待核对参数。

<!-- appended 2026-11-19 08:39 -->
## §2.104 抄路审计 + 正确抄路：CoreImage retry gate 放宽到 17 线（2026-11-19 16:3x）

用户质疑「照着 uke 和 sheng 走到底对不对」，并纠正我此前把 kernel=1851s 当"运行 31 分钟"的误读（内核时钟跨 boot 累积，本次 boot 实际只 ~135s）。

**一、抄路审计结论（回答"抄得对不对"）：**
1. **抄 GPU 内核驱动抄 uke 是对的**：uke(A732) 与 muyu(A735) chip_id 都是 `0x43030b00`、compatible 都是 `qcom,adreno-gpu-gen7-11-0`、family 都是 ADRENO_7XX_GEN2 —— 驱动眼里就是同一颗 GPU。sheng(A740) 是 `0x43050a01`，抄它才会抄错（num_ccu=6/GMEM 3MiB 就是 A740 值错套 A735，fix250 已改）。
2. **但进桌面的钥匙不在内核驱动，在用户态**。官方进桌面靠 `sheng-iconservices=1` + 移除 IconServices 禁用 + CoreImage original-nil retry + dyld chained metadata + FORCE_SOFTWARE_RENDERER=0 这一整套用户态策略（adreno-metal.md），我们一直在抄内核驱动层，用户态那层基本是空的。
3. **上机证据**：watchdogd 轮日志 iconservicesagent 已拿到 Metal device，报 `Compile(InvalidDescriptor(EntryNotFound { requested: "_asgDownV"/"_asgDownH"/"_blendWithAlphaMask", available: 204 }))` —— 这是 CoreImage 的 **stitchable kernel** 缺失（_asgDownV 等在 ci_stdlib_stitchable 库，不在主 ci_stdlib 的 204 个 entry 里），不是内核 GPU 驱动问题。iconservicesagent 反复编译失败→内存超 20MB 被杀→backboardd 同步等图标 spin 22400 wakes/s→全系统冻结。

**二、正确抄路：CoreImage retry 代码已在本地，只是被 gate 挡住。**
- `NativeBridgeMetalFrontend.mm` 里的 `installCoreImageResourceFallback()`（官方 c624e8f 移植）**早就在本地**：它 hook CoreImage 的 `internalLibraryWithName:device:`，nil 时用 `newLibraryWithURL:error:` 从标准路径重试 8 个 CI 库名（ci_stdlib/ci_stdlib_h/ci_filters/ci_raw + 4 个 *_stitchable）。正是治 EntryNotFound 的药。
- **但被 `majorVersion>=27` gate 挡住**（4688 行），muyu 是 iPadOS 17（majorVersion=17）→ fallback 直接 return 不安装。§2.14 说"不适用 17 线"就是这个 gate，但那是纯推断、没上机；上机证据证明 17 线同样卡 EntryNotFound。
- **关键验证**：`out/dsc-21H461/dyld_shared_cache_arm64.symbols`（17 线 21H461 符号表）里 **`CIKernelLibrary` 类和 `internalLibraryWithName:device:` selector 都存在** —— 所以放开 gate 后 fallback 能正常安装。

**三、本轮改动（变量唯一：CoreImage retry 未启用→启用）：**
- `NativeBridgeMetalFrontend.mm:4693`：`majorVersion>=27` → `majorVersion>=17`（加注释说明上机证据 + 17 线符号齐全）。
- 仅重编 AdrenoMetal plugin + 重打包，不重编内核（改的是用户态 plugin）。镜像 `fw/vendor_boot_gpu_ciret.img`。

**四、预期：** iconservicesagent 加载 ci_*_stitchable 失败(nil)时，fallback 用 newLibraryWithURL 从 /System/Library/Frameworks/CoreImage.framework 标准路径重试 → stitchable kernel 加载成功 → 图标 Metal 编译通过 → 点设置不再触发 EntryNotFound→被杀→spin→冻结 链。
- 若仍 EntryNotFound：说明 internalLibraryWithName 对 stitchable 返回非 nil 但不完整（fallback 不触发），需改 ciKernelFunction 或查 stitchable 库的 entry 解析。
- 若图标编译通过但仍卡：查 backboardd spin 的独立根因（22400 wakes/s 是异常，可能与 vsync/swap 相关）。

**五、遗留待查（非本轮）：** FORCE_SOFTWARE_RENDERER/CI_ENABLE_METAL_GPU 在驱动源码无读取点（是 iconservicesagent/CoreImage 自读的 env，注入在 launchd/board 层）；sheng-iconservices 在本地源码 grep 不到（可能已改名或仅官方树有）。

<!-- appended 2026-11-19 09:10 -->
## §2.105 核实"b3a8 独有/无别树可抄"论断（2026-11-19 17:1x）

用户要求核实"b3a8 是 muyu 独有的（uke/sheng 都天然出 BGRA），这三处 uke/sheng 都没有，无别树可抄"。**核实结论：该论断是错的，且是 §2.97（已作废）与 §2.98（正确）两段矛盾结论的混合体。**

逐条核实（全部有硬证据，非文档复述）：
1. **"b3a8 是 muyu 独有" → 错**。§2.98 已明确"§2.97 错误结论作废：b3a8 不是 muyu 独有"。uke 也处理 b3a8，靠 DPU 原生 10-bit 直扫（`GPU-SHENG-COMPARE.md` §7 有完整方案，`UniXNU-uke/docs/GPU-SHENG-COMPARE.md:70-95`）。
2. **"uke/sheng 都天然出 BGRA" → 半对**。sheng 确实天然 BGRA：6 轮实测日志全 `mode=42475241/1/4`（0x42475241='BGRA'），logs/sheng-logs-fix8..14。但 uke **不是天然**，靠 EDR patch 压 headroom（`NativeAdrenoMetalPlugin.mm:397` `#if __arm64e__` 整段 setenv CA_DISPLAY_EDR_HEADROOM=1/CA_FP16_MIN_HEADROOM=1e30/CA_ALLOW_EDR_MIRRORING=0），且 uke 是 iPadOS 27、muyu 是 17，OS 都不同。
3. **"这三处 uke/sheng 都没有" → 表面对、原因错**。muyu 三处 b3a8 适配实测在（`NativeLegacyDisplay.cpp` 118 NativeTenBitRgb、629-631/863-867 checkStride=width*4/checkAllocation=width*height*5、kickOnce tenBit 块）。uke/sheng 的 `drivers/` 目录里**根本没有 GopFramebuffer/NativeLegacyDisplay.cpp**（uke/drivers 只有 NativeNovatekTouch/NativeUfs/UkePreflight，sheng/drivers 空）——"没有"的原因是**源码不在本地**，不是"它们没遇到 b3a8 所以不需要"。
4. **"无别树可抄" → 错**。文档自己记录了至少两条没走完的正路：① uke DPU 直扫（XRGB2101010，SRC_FORMAT=0x276ff，方案完整）；② 改 format 协商让 QuartzCore 出 BGRA 而非 b3a8（`GPU-HANDOFF.md` §69.98.6 第 3 点原文："改格式协商：让 IOMFB 提交 BGRA 交换表面而不是 b3a8，这与 sheng mode0 能进桌面的历史线索可能同源"）。

**核心未解之谜（正是"出 BGRA"这条路的入口）**：sheng 与 muyu **同 OS**（iPadOS 17.7.11/21H461，device_class 完全相同），sheng 天然出 BGRA、muyu 却每帧出 b3a8。§2.98 说"仓库无定论"，但这个差异本身就是"改能力声明/环境变量让 muyu 也出 BGRA"的明确靶点——不是"无路可走"，是"没查完"。

**对方向的修正**："兼容 b3a8 是唯一本地有完整源码、可立即验证的路"（§2.98 结论）只在"只看 muyu 板级已有源码"的视野内成立；客观上还存在"改 format 协商出 BGRA 抄 sheng 全通路径"这条更优的路，且 sheng 同 OS 是活证据。此前"无别树可抄"的说法把视野局限误当成了客观无路。

<!-- appended 2026-11-19 09:29 -->
## §2.106 "sheng 出 BGRA / muyu 出 b3a8" 根因定位（2026-11-19 17:2x）

用户要求顺着"为什么同 OS 的 sheng 出 BGRA、muyu 出 b3a8"查能力声明差异。**结论：差异不在显示驱动，而在 render server（QuartzCore/backboardd）画的 swap surface 格式，根因是 panel 位深 → headroom/deep-framebuffer 组合。**

**一、先纠正文档的一处根本性混淆（§2.98 的"出 BGRA/b3a8"说法）**：
- **display surface（scanout 目标）sheng 和 muyu 完全一样**：`BRAVEARK: display surface dims=3200x2136 mode=42475241/1/4`（BGRA/1plane/4bpp）。muyu b3a8touch/ciret 轮、sheng fix10/14 轮，三者一字不差。
- **真正的差异在 swap surface（render server 提交的 framebuffer）**：muyu `fmt=62336138`（b3a8，10-bit XR10，2 planes 5bpp），sheng 全程 **0 个 b3a8**（grep -c = 0），画 8-bit BGRA。
- 所以"sheng 出 BGRA、muyu 出 b3a8"准确说 = "render server 给 muyu 画 10-bit framebuffer、给 sheng 画 8-bit"，显示驱动层面（scanout 目标）两者无差异。

**二、根因（硬证据链）**：
1. **muyu panel 是 10-bit**：`fw/dtb_04.dtb` 反编译 `qcom,sde-csc-type = "csc-10bit"`。sheng 无 10-bit 声明（144Hz panel，SM8550）。
2. **muyu backboardd 启用 deep framebuffer**：日志 marker `6A05`+`6A08`。按 NativeAdrenoMetalPlugin.mm:373-375 的 bit 定义：6A05 = bit0(CAEnableDeepFramebuffer 偏好已设置) + bit2(MobileGestalt deep flag=true)；bit1=0 说明偏好**非 false**。即 muyu 的 render server 拿到了 deep-framebuffer 开启。
3. **17 线（21H461）读 headroom 环境变量**：`out/dsc-21H461/dyld_shared_cache_arm64.03` 里 `CA_DISPLAY_EDR_HEADROOM`(1次)、`CA_ALLOW_EDR_MIRRORING`(1次)、`CA_FORCE_FP16_FRAMEBUFFER`(1次)、`CA_DISABLE_FRAMEBUFFER_COMPRESSION`(1次)；**无** `CA_FP16_MIN_HEADROOM`（17 线无 FP16 framebuffer 问题，那是 27 线 RGhA 特有）。headroom 符号（DisplayHeadroom/EDRHeadroom/HDRHeadroom…）在 .01 分片大量存在。
4. 机制（uke EDR patch 注释 + 17 线符号佐证）：headroom > 1 → QuartzCore 选 10-bit XR10（b3a8）；sheng panel 8-bit → headroom=1 → BGRA。

**三、解法（照抄 uke，17 线已验证可用）**：
- 把 `NativeAdrenoMetalPlugin.mm:411-413` 的 `setenv("CA_DISPLAY_EDR_HEADROOM","1",1)` + `setenv("CA_ALLOW_EDR_MIRRORING","0",1)` 从 `#if defined(__arm64e__)` 拿出来（muyu 是 arm64，被排除所以没执行）。**不需要** `CA_FP16_MIN_HEADROOM`（17 线不存在此变量）。
- 该 setenv 与已生效的 `CA_DISABLE_FRAMEBUFFER_COMPRESSION=1`（396 行，muyu 一直执行）同函数同时机（backboardd clientDevice 初始化），时机够早。
- 备选/补充：若 headroom 压不住，查 `CAEnableDeepFramebuffer` 偏好（6A marker 显示它已开，bit0/bit2）。

**四、待上机验证**：setenv CA_DISPLAY_EDR_HEADROOM=1 后，SREJ fmt 应从 62336138(b3a8) 变 42475241(BGRA)，swap 走 sheng 同款 8-bit 路径，绕开 b3a8 tenBit 转换分支。

<!-- appended 2026-11-19 09:40 -->
## §2.107 edrbgra 轮：EDR headroom 压 1 强制出 BGRA（2026-11-19 17:3x）

执行 §2.106 的解法——把两个 setenv 从 `#if __arm64e__` 拿出来，让 muyu（arm64）也压 headroom。

**改动（唯一变量：arm64 上也 setenv CA_DISPLAY_EDR_HEADROOM=1 / CA_ALLOW_EDR_MIRRORING=0）**：
- `UniXNU/drivers/AdrenoMetal/NativeAdrenoMetalPlugin.mm`：把 `setenv("CA_DISPLAY_EDR_HEADROOM","1",1)` + `setenv("CA_ALLOW_EDR_MIRRORING","0",1)` 从 `#if defined(__arm64e__)`（397-454）里拿出来，放到 `setenv("CA_DISABLE_FRAMEBUFFER_COMPRESSION","1",1)`（396 行）之后、`#if defined(__arm64e__)` 之前，加注释说明 17 线 dsc-21H461 已含这两个 env 读取点。
- `setenv("CA_FP16_MIN_HEADROOM","1e30",1)` **留在 arm64e 块内**（17 线无此变量，是 27 线 RGhA 特有）。
- 仅重编 AdrenoMetal plugin + 重打包，不重编内核（改的是用户态 plugin）。

**二进制核对**：新 arm64 bundle `NativeAdrenoMetal`（Mach-O arm64）现含 `CA_DISPLAY_EDR_HEADROOM`、`CA_ALLOW_EDR_MIRRORING`、`CA_DISABLE_FRAMEBUFFER_COMPRESSION` 三串，**不含** `CA_FP16_MIN_HEADROOM`——证明两个 setenv 已对 arm64 编译进来、FP16 那行仍被 arm64e 门挡住，符合预期。

**构建产物**：
- `fw/vendor_boot_gpu_edrbgra.img` — 77,393,920 B，sha256 `c8df0f83215f0b765c0cb6abbad123045da4e6d19e5faa911f248a5cd2e96aa1`
- `fw/gpuaddon-edrbgra.bin` — 10 files，CDHash 三枚 `35f24a0d… / aeffd19c… / 66bbfc6c…`
- `fw/trust-21H461/owner-trust-17-edrbgra.bundle`（addon `2ea89a49146d` trust `5950e519eaf8`）

**已刷机**：`MUYU_UEFI=fw/boot-17line-043f7120.img tools/muyu-flash-mode.sh xnu fw/vendor_boot_gpu_edrbgra.img`，slot=a，UEFI 043f7120，17:3x 起 boot。board.toml 现状：`sheng-disable-watchdogd=1` 在（§2.103）、`sheng-autoreset` 注释掉（§2.102，无自动复位）——本轮 boot 后停在桌面等人肉观察，不自动复位。

**预期**：render server 画 8-bit BGRA 而非 b3a8 → display 走 nativeScanoutFormat 原生路径、绕开 b3a8 tenBit CPU 转换 → 稳定桌面 + 触摸可用 + 不卡死。

**验证与判读（重要，防再犯）**：探针仍静默（MUYU_QUIET_PROBES=1），`MUYU OFFER fmt=`（LegacyDisplayProbe.cpp:96）与 `MUYU RB0 fmt=`（NativeAdrenoSubmit.cpp:1080）都被 MUTE，`MUYU SREJ fmt=`（LegacyDisplayStubs.c:106）只在 surface 被拒时打印——而 b3a8 已被 §2.98 收下（REJ=0）、BGRA 也被收，两种结果 SREJ 都=0，**SREJ 无法区分 fmt 是否真变了**。要确定性看 fmt 得临时 unmute OFFER（fmt=4=TENBIT_B3A8 / 其它=BGRA），那是内核侧改动（package/ 编进 kernel），需 `unixnu build kernel` 再打包。本轮先用行为验证（肉眼），若仍冻再上 OFFER 探针轮精确定位 fmt。

**待上机结果**：人肉观察是否进桌面 / 触摸可用 / 是否在 ~185s 卡死；复位后 `tools/muyu-collect.sh edrbgra` 拉 msgbuf 核对 backboardd 是否还 force 杀 + SREJ/REJ 计数。

<!-- appended 2026-11-19 09:55 -->
## §2.108 edrbgra 判读：三修复全生效，但核心 blocker（backboardd 停 offer）未动（2026-11-19 17:5x）

日志 `logs/edrbgra-logs/muyu-6d12b78a`（kernel=180s，msgbuf 打到 174s，writer 85s 停）。用户实机：依旧卡住。

**一、三个修复全部生效（日志铁证）：**
1. **watchdogd 禁用生效**：`MUYU CLOSE backboardd` 全文 **0 次**（watchdogd 轮是 143s st=0 → 185s forced=1→4→5）。backboardd 不再被 force 杀。`sheng bring-up watchdogd launch policy: 0 (hardware watchdog not implemented)` 佐证。
2. **CoreImage retry 生效**：`EntryNotFound` / `_asgDownV` / `_asgDownH` / `_blendWithAlphaMask` / `stitchable` 全文 **0 次**（watchdogd 轮 iconservicesagent 报 Compile(InvalidDescriptor(EntryNotFound))）。stitchable kernel 编译不再报错。
3. **EDR headroom 待确认**：`MUYU OFFER fmt=`(LegacyDisplayProbe.cpp:96) 与 `MUYU RB0 fmt=`(NativeAdrenoSubmit.cpp:1080) 都被 MUTE，`MUYU SREJ fmt=` 只在被拒时打印且本轮 `SREJ=0`/`REJ r=4=0`——**fmt 是否 b3a8→BGRA 本轮日志无法确定**（§2.107 预埋的伏笔应验）。

**二、卡死的新形态（对比 watchdogd 轮）：**
- backboardd 不再被外部杀，但 UI 仍冻 → **watchdogd 误杀是"果"不是"因"**，坐实。
- 触摸持续到最后：`165.65s NATIVE-NVT frames=9000 contacts=438 published=438 hid=445`（内核 IOHID 队列一直在进触点）。
- CPU wake 告警（boot 期常见，非停帧直接证据）：launchd 102.6s 6827w/s、SpringBoard 124.7s 5493w/s、backboardd 143.5s 1658w/s。
- 无 panic、无 STALL、无 force 杀、无 GPU hang/fence 错误。

**三、两个新线索（都需进一步查，未定论）：**
1. **swap file 失败**：`95.345588 Failed to open swap file 30`（EROFS）+ `vm_swap_create_file failed @ 95 secs`。时序：95.344s VM Swap Subsystem ON 就尝试建 swap，但 /private/var（OwnerData disk1s1）95.524s 才 mount-complete——**swap 在数据卷挂载前就尝试，EROFS 因当时根卷只读**。且之后无重试，整个 boot 无 swap。board.toml [kernel] 注释已知 full_defconfig 有此问题，但 userland_defconfig 仍中招。是否导致内存压力 → backboardd 第 2 帧分配失败，待查。
2. **iconservicesagent 零 Metal 活动**：122.4s 启动（`iconservicesagent[94]` protobox 行）后全文**再无任何活动**（无 EntryNotFound、无 mesa log、无 draw/submit）。印证 §2.14/§2.15 的"fix247 里 iconservicesagent 存在但零 Metal/Turnip 活动"。BootWatchdogPolicy.c:37 注释「iconservicesagent dies in CI::GLContext::init」——ciret 修了 EntryNotFound（init 的一步），但它仍可能在 init 的下一步静默失败（无日志）。

**四、结论：** 核心 blocker 仍是 §2.7/§2.14 那条「backboardd compositor ~142s 完成首帧后停 offer，根因在闭源 CA + 真机 swap 链」。三修复都没碰到它。官方四件事本地已做 ①NativeSandboxGrantProcess(GpuPowerProbe.cpp:2156) + ③CoreImage retry(ciret)，**还差 ④ `FORCE_SOFTWARE_RENDERER=0`/`CI_ENABLE_METAL_GPU=0` 注入给 iconservicesagent**（官方 commit 5d51e87 的正确值；本地无注入机制，是 launchd 层 env）。②是 ①③④ 组合的结果。

**五、下一步候选（待用户定）：**
- A. 实现 ④ FORCE_SOFTWARE_RENDERER=0 注入（官方四件事最后一块，未上机验证，需实现 launchd 层 env 注入机制）。
- B. 内核重编 unmute OFFER/RB0 fmt 探针，确认 b3a8→BGRA 是否真发生（排除 b3a8 诱因）+ 看 iconservicesagent 卡在 init 哪一步。
- C. 修 swap file 时序（数据卷挂载后再建 swap，或改 swap 路径）。
- D. 转 27 线 / 接受收尾。

<!-- appended 2026-11-19 12:35 -->
## §2.109 chronod 轮：创造性解法——精准禁 chronod 断 AB-BA 环，恢复全部 21 项（2026-11-19 20:3x）

**用户定调**：「照着做就是挑答案，不是创造答案，资料不够就去挖掘资料，一定能解决问题」。据此放弃转 27 线/收尾，回到 17 线把根因挖穿。

**挖掘结论（把 §2.41-2.58 的线索连成闭环）**：

1. **§2.41/2.43 已六重铁证定根因**：不是 GPU、不是内核、不是 compositor——是 **SpringBoard 主线程在 `SBHIconManager init` 阶段 `_subscribeToExtensions` 同步连 chronod（`com.apple.chronoservices`）握手死锁**。§2.45-2.51 追出完整环：
   `SpringBoard ⇄ chronod`（AB-BA 直接环）`→ liveactivitiesd → contextstored → locationd`。
2. **backboardd 全程健康**（§2.41 tid=402 一直 `__CFRunLoopRun`）——「停 offer」是果不是因：SpringBoard 主线程死锁 → 不再提交 UI → backboardd 无帧可合成。
3. **当前 sheng-lite=1 是"照抄 sheng 27 线的答案"**：`lite_jobs` 21 项（sheng/uke/muyu 三树完全相同）里**根本没有 chronod/liveactivitiesd/contextstored**。sheng 27 线的环是 identityservicesd+contextstored+locationd，与 muyu 17 线环不同。sheng-lite=1 靠"间接断 chronod 下游链"才断环，代价是把 Settings 需要的 CommCenter/bluetoothd/identityservicesd/locationd 也禁了 → **"点设置卡死"的根因**。
4. **外部独立验证**（ios-alioth 项目 PROJECT-MAP.md）：chronod 的 launchd label = `com.apple.chronod`（plist），注册的 Mach service = `com.apple.chronoservices`；SpringBoard 等 chronod 失败的表现是 `failed lookup: name = com.apple.chronoservices, requestor = SpringBoard`——**优雅降级，不死锁**。alioth 里 chronod 缺失只致 widget 白块、系统照常进桌面。

**创造性解法（唯一变量）**：用 `sheng-disable-jobs=com.apple.chronod` 精准禁 chronod 一个节点（AB-BA 环的汇聚点），移除 `sheng-lite=1`（恢复全部 21 项）。
- 机制：SpringBoard 的 chronoservices 查找 failed-lookup 优雅降级 → 继续启动进监听循环 → 响应 locationd 的 BoardServices → 全环按序解开。
- `BootWatchdogPolicy.c` 逻辑核过：`sheng-disable-watchdogd=1`（enabled）+ `sheng-disable-jobs`（jobs）只要其一非空就不 early-return，**每 boot 重写 disabled.plist** = {watchdogd, chronod}，单次改动即覆盖旧 21 项残留（无需 sheng-lite-reset 两阶段）。

**改动**：`UniXNU-muyu-17/board.toml` line 421 `"sheng-lite=1"` → `"sheng-disable-jobs=com.apple.chronod"`（注释改写 §2.109 说明）。仅改 boot-arg，不重编内核（sheng_boot_watchdog_policy 调用点 fix265 已无条件生效）。

**镜像**：`fw/vendor_boot_gpu_chronod.img` 77,393,920 B，sha256 `b6b5c8e495a72b88d08a0fb092017174f6c44f08a7f65eb7ff452fc9d0606eb9`。cmdline 核对：`sheng-disable-jobs=com.apple.chronod` + `sheng-disable-watchdogd=1` 在、`sheng-lite=1` 0 次（已移除）。cmdline 436→460 B，余 556 B。

**已刷机**：`MUYU_UEFI=fw/boot-17line-043f7120.img tools/muyu-flash-mode.sh xnu fw/vendor_boot_gpu_chronod.img`，slot=a，20:3x boot。无自动复位，人肉观察。

**预期**：进桌面（SpringBoard 不死锁）+ Settings 能开（CommCenter/bluetoothd/identityservicesd/locationd 恢复）+ 不卡死；代价 = 桌面小组件白块（chronod 禁，与 alioth 同款可接受降级）。

**验证要点（人肉）**：①能否进桌面；②**点设置是否还卡死**（这是本轮最想解的死锁，之前 sheng-lite=1 必卡）；③是否 ~185s 又冻；④复位后 `tools/muyu-collect.sh chronod` 拉 msgbuf，重点看 `sheng lite mask`/`failed lookup: name = com.apple.chronoservices`/`CLOSE backboardd` 计数。

<!-- appended 2026-11-19 12:46 -->
## §2.110 chronod 判读 + mask3 轮：禁 chronod 方向错误，改回 fix265 方案 A（2026-11-19 20:4x）

**用户反馈**：「只禁这个现在连锁屏都进不去」——比 sheng-lite=1（能进桌面）更糟，立即收日志 `logs/chronod-logs/muyu-6c454ced`（kernel=180s, writer=85s）。

**chronod 轮判读（推翻 §2.109 的假设）**：
1. **chronod 全程 0 次出现**（禁成功），但 **没有 `failed lookup: com.apple.chronoservices` 降级日志** —— SpringBoard 没有走「优雅降级」。
2. SpringBoard 118.5s LISTEN、131.7s `caught waking CPU 45042 times` 后**全程静默**，锁屏界面未渲染。
3. **对照铁证**：edrbgra 轮（sheng-lite=1，能进桌面）里 `chronod(96)` **在跑**（123.5s Sandbox 行）——lite_jobs 21 项里本就没有 chronod。
4. **结论**：chronod 是 SpringBoard 早期启动（锁屏渲染前的 `SBHIconManager init → _subscribeToExtensions`）的**硬依赖**，禁它让 SpringBoard 卡死在更早阶段，连锁屏都出不来。§2.109 引用的 ios-alioth「chronod 缺失只致 widget 白块」不适用于此（alioth 是 chronod 从未启动的完整移植，走了不同降级路径；muyu 是 chronod 突然被禁，SpringBoard 启动路径不变、卡在等它）。**§2.55 早已写明「SpringBoard ⇄ chronod 是 AB-BA 直接环」，chronod 是环上被 SpringBoard 直接等待的节点，不是可禁的安全断点。**

**正确方向 = fix265 方案 A（§2.55 早已给出但从未执行）**：
- §2.55 判读 fix265 单禁 locationd（mask=0x2）失败的根因：`contextstored` 的 fan-out 串行初始化还卡 **identityservicesd 等其它 monitor**（不止 locationd 一路）。上游 BootWatchdogPolicy.c 注释点名的环成员 = **identityservicesd + contextstored + locationd**。
- 方案 A = `sheng-lite-mask=0x3`（bit0=identityservicesd + bit1=locationd），禁 contextstored 的两个卡死 monitor、**保持 chronod 在**，让 chronod 完成 ActivityKit 初始化后回复 SpringBoard 解开 AB-BA 环。fix266 直接跳到了方案 B（全禁 21 项），**mask=0x3 从未上机验证过**——这是「未探索的答案」。

**改动**：`UniXNU-muyu-17/board.toml` line 425 `"sheng-disable-jobs=com.apple.chronod"` → line 426 `"sheng-lite-mask=3"`（注释改写 §2.110）。仅改 boot-arg，不重编内核（sheng_boot_watchdog_policy 调用点 fix265 已无条件生效，chronod 轮日志 `sheng bring-up watchdogd launch policy: 0` 佐证）。

**镜像**：`fw/vendor_boot_gpu_mask3.img` 77,393,920 B，sha256 `6927bdb02305ee233b21a7f085b686c317fb6e90cbe403e398d6403b830c148a`。cmdline 核对：`sheng-lite-mask=3` + `sheng-disable-watchdogd=1` 在，`sheng-lite=1`/`sheng-disable-jobs` 0 次（已移除）。

**已刷机**：`MUYU_UEFI=fw/boot-17line-043f7120.img tools/muyu-flash-mode.sh xnu fw/vendor_boot_gpu_mask3.img`，slot=a，20:4x boot。无自动复位，人肉观察。

**预期**：禁 identityservicesd + locationd 两节点断 contextstored fan-out 死锁 → chronod 完成 ActivityKit 初始化 → 回复 SpringBoard → 进桌面；CommCenter/bluetoothd 等 19 项恢复 → **Settings 能开**（本轮最想验证的死锁）。

**验证要点（人肉）**：①能否进桌面；②**点设置是否还卡死**；③是否 ~185s 又冻；④复位后 `tools/muyu-collect.sh mask3` 拉 msgbuf，重点看 `sheng lite mask: 0x3` + contextstored/liveactivitiesd/chronod 是否还有互等 + `CLOSE backboardd` 计数。

**若 mask=3 仍不够（连锁屏进不去或设置仍卡）**：扩到 `sheng-lite-mask=0xF`（+CommCenter+bluetoothd），或重编内核采样 contextstored（禁 locationd 前提下）确定它还卡哪个 monitor。
