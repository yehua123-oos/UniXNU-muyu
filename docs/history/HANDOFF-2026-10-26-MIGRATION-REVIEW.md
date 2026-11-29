# 复核 · 2026-10-26 19:15 · 对 `HANDOFF-2026-10-26-MIGRATION.md`（豆包写）的逐条核对

> 📌 **历史存档**：这是当时的交接原文，不是现状。现状见 `STATE.md`；与其他文档冲突时以 `docs/CONSISTENCY-2026-11-29.md` 的裁定为准。


> 结论先说：那份交接**事实层面大部分是对的**（触摸核心已换、镜像哈希、BootWatchdogPolicy、
> SHNGROOT 布局、实验配置都对），但**有 5 处错**，其中两处会直接把下一场带进沟里：
> ① “OS 窗口 64B 全 0 ⇒ 格式待查” 是误判（真正原因是 dd 截短 6.03 MiB，我已经把窗口正确提取并**挂载成功**）；
> ② “挂载后搜 'Swipe up to upgrade' 找二进制” 是**死路** —— 这个字符串在 OS/SystemOS 两个卷
> 和整个 dyld shared cache 里**根本不存在**（ASCII 与 UTF-16 都查过）。
> 另外：**实验 5 的 `sheng-data-reset=2` + `sheng-lite=1` 还留在 `board.toml` 里**（reset=2 每次开机都会
> 擦掉持久 overlay），我已恢复基线并重做了 vendor_boot。

---

## 1. 核对通过的部分（可以信）

| 说法 | 核对结果 |
| --- | --- |
| `NvtTouchCore.{c,h}` 已换成上游（342/106 行） | ✅ 与 `ShengNovatekTouch-upstream/` **逐字节相同**；旧版备份在 `/tmp/muyu-nvt-backup/`（7676 B） |
| `NvtProtocol` 保留我们自己的版本 | ✅ 理由成立：`nvt_use_map` 在 `NativeNovatekTouch.cpp:285`、`TouchProbeMuyu.cpp:1725`，`nvt_boot_state` 在 `TouchProbeMuyu.cpp:1545/1560`，上游没有 |
| kernel `b0501dc6…`、hello 镜像 `da27accf…`、基线 `99dc8432…`、minmig `71fab2e5…`、ephemeral `44887289…` | ✅ 全部对得上 |
| `BootWatchdogPolicy.c` 是合并版（`lite_jobs`/`append_job`/`0x1f0` 分块写/`sheng_boot_setup_reset`/`sheng-data-reset`） | ✅ 140 行都在；`build-boot-log.py` 编的是 `kits/muyu/BootWatchdogPolicy.c`，与 `package/` 版 sha256 相同 |
| `make-muyu-adt.py` 在“有 data_ramdisk 且非 persistent”时写 `ephemeral-storage=1` | ✅（脚本第 165 行） |
| SHNGROOT 布局：条目自 0x18、128 B/条、OS `0x100000`/`0x16a408600`、SystemOS `0x16a600000`/`0xc4e00000` | ✅ 与镜像头、`userdata-root.json` 完全一致 |
| SystemOS 是**裸 APFS** | ✅（卷首 0x20 处就是 `NXSB`） |

## 2. 错的地方（会带偏下一场）

### 2.1 “`0x16a408600`=5797.6 MiB”“dd count=5790 少截 ~8 MiB”

- 正确值：`0x16a408600` = **6,077,580,800 B = 5796.03 MiB**；
- `dd bs=1m skip=1 count=5790` 得到 6,071,255,040 B，**短了 6,325,760 B（6.03 MiB）**，不是 ~8 MiB。

### 2.2 “OS 窗口头部 64B 全 0 → 格式待查 / 可能不是 GPT+APFS” —— **误判**

真实情况（在 `userdata-root.img` 的 `0x100000` 处直接读）：

```
window+0x000  00 00 …                    ← MBR（前 446 B 本来就是 0）
window+0x1FE  55 AA                      ← MBR 签名
window+0x200  "EFI PART"                 ← GPT 头（512 B 扇区，LBA1=0x200）
window+0x4400  APFS 容器起点（+0x20 处 NXSB）
```

⇒ 它是**标准 GPT+APFS 磁盘镜像**，头部 64 B 全 0 是 MBR 的正常形态。`hdiutil` 失败的**唯一**原因是 dd 截短。

**证据（本次已做）**：按完整长度提取后

```bash
python3 - <<'PY'   # 精确提取 6,077,580,800 B
src='/Users/diannao/pad7pro-xnu/UniXNU/out/muyu/userdata/userdata-root.img'
with open(src,'rb') as f, open('/tmp/os-full.img','wb') as o:
    f.seek(0x100000); left=0x16a408600
    import shutil; shutil.copyfileobj(f, o, 8<<20)  # 长度由下面 truncate 收口
PY
truncate -s 6077580800 /tmp/os-full.img
hdiutil attach -readonly -nobrowse -owners off -mountpoint /tmp/osmnt /tmp/os-full.img
# → /dev/disk10s1  41504653-…（APFS 卷）挂到 /tmp/osmnt，根目录 Applications/System/usr/… 齐全，rc=0
```

（注意 `count=5790` 不够；也可以 `dd bs=1m skip=1 count=5797` 再 `truncate -s 6077580800`。）

### 2.3 “对 SystemOS 窗口做同样处理” —— 那条命令的 skip 也是错的

- SystemOS 偏移是 `0x16a600000` = **6,079,643,648 B = 5798.44 MiB**，不是 5796 MiB；
- 用 `skip=5796` 提取会让文件整体错位 2.44 MiB，`hdiutil` 报“无可装载的文件系统”；
- 按字节精确提取 3,303,014,400 B 后，**SystemOS 也能挂载**（`/tmp/sysmnt`，`System/`、`usr/`）——
  里面就是 2.9 GB 的 dyld shared cache（54 个分片）。

### 2.4 “搜 'Swipe up to upgrade' → 定位二进制” —— **死路，别再花时间**

本次做了穷尽式搜索，全部 0 命中：

| 搜索范围 | ASCII | UTF-16LE |
| --- | --- | --- |
| 整个 `userdata-root.img`（豆包自己做过） | 0 | — |
| 挂载后的 **OS 卷**（`/tmp/osmnt`，含 `SpringBoard.app` 二进制、`Assets.car`、所有 `*.loctable`） | 0 | 0 |
| 挂载后的 **SystemOS 卷**（`/tmp/sysmnt`） | 0 | 0 |
| **dyld shared cache 全部分片**（`System/Library/Caches/com.apple.dyld/`，54 个文件、2.9 GB） | 0 | 0 |
| 中文写法（`上滑以升级` / `上滑` / `升级`，UTF-8 与 UTF-16）在 SpringBoard 相关 bundle 里 | 0 | 0 |

另外 `SpringBoard.app/SpringBoard` 只有 **120,864 B**（是个 thin stub，真实现和字符串都在 dyld cache 里），
所以“在 SpringBoard 二进制里找字符串”这条路本来也不会通。

**更重要的推论**：那个锁屏上的字很可能**不是** “Swipe up to upgrade”（这个措辞是我在提问里给用户选的，
用户只是挑了最接近的一项）。**不要再按这个字符串去反推逻辑**。

### 2.5 “任何阻止 datamigrator 的方式都卡 logo ⇒ 迁移是 muyu 必需步骤” —— 推理不成立

那张表里：

| 实验 | 是否“阻止迁移” | 结果 |
| --- | --- | --- |
| 1 minmig 种子（只改 `com.apple.migration` 偏好）| **不阻止** | 卡 logo |
| 2 ephemeral | 是（跳过迁移）| 卡 logo |
| 3 persistent + `reset=1` + 原种子 | 否 | **到锁屏** |
| 4 persistent + reset=1 + minmig | **不阻止** | 卡 logo |
| 5 reset=2 Hello + lite | 否 | 仍到锁屏 |

实验 1/4 并没有阻止迁移，却也卡 logo ⇒ 卡 logo 的共同因子是**改过种子里的偏好内容**（minmig/skip-setup）
或 **ephemeral**，不是“阻止了迁移”。而且实验 3/5 用的是**原种子**，都能到锁屏。
所以正确的结论只能是：**改 Data 种子的偏好（或让 Data ephemeral）会卡在 logo；升级门本身还没定位到。**

### 2.6 基线没有恢复（最危险的一条）

复核时 `board.toml` 里还留着：

```
"sheng-data-reset=2",   ← 每次开机擦掉持久 overlay（Data 回种子态）
"sheng-lite=1",
```

也就是**下一场只要照文档重编 payload，就会带着实验 5 的参数**。已经修好（注释掉，写明原因），
并重做了基线 vendor_boot：

| 产物 | sha256 |
| --- | --- |
| `UniXNU/out/muyu/kernel/kernel.macho`（含上游触摸核心） | `b0501dc6e617bf9a…` |
| `fw/vendor_boot_patched.img`（**基线**：原种子 + persistent + 无 reset/lite） | `b1f9af1220340914…` |
| 实验镜像 `-hello` / `-minmig` / `-ephemeral` / `-expE` / `-expF` / `-reset` | 保留在 `fw/`（别再拿去刷） |

## 3. 设备与电量（用户 19:10 报告）

- 平板**已经没电**，而且**只在开机最初几秒能充一点**；用户反复重启好几次才充到够进 fastboot 的电量。
- 所以**这一场不要刷机、不要启动 XNU**（XNU 一启动就断电，等于白充）。
- 充电建议（下次操作前先做）：
  1. 插上 5V/3A 充电器，**停在 fastboot**（ABL 在 fastboot 里能正常充电，不吃 XNU 的功耗）；
  2. 在 fastboot 里让它充到 30% 以上再动手；`fastboot getvar battery-voltage` / `battery-soc` 可读电量（如果 ABL 提供）；
  3. 需要长时间实验时，中间不要频繁重启（每次重启的 logo 阶段最费电）。

## 4. 下一场的方向（不再追字符串）

1. **先确认锁屏到底是什么**：一张清晰照片 + 输入几位密码看是否抖动/报“密码错误”。
   这一步决定是“有密码的锁屏”还是“升级流”。
2. **在设备上看真实 Data 卷，而不是看种子**：加一个内核探针（BSD vnode 层）列出
   `/private/var/keybags`、`/private/var/db/datamigrator`、`/private/var/mobile/Library/Preferences/com.apple.migration.plist`
   的**存在性与内容**，并打印 `mobile` 的偏好域是否可读。种子里的 `keybags` 是空的，
   但**持久 overlay 里可能已经有 iOS 自己建的 keybag** —— 这解释了“没设过密码却要密码”。
3. **如果确实要定位“升级门”**：在 VFS 层加一个**只读路径日志**（记录 SpringBoard/datamigrator 在锁屏前
   访问/失败的关键路径），比反汇编 dyld cache 快得多，而且我们本来就控制内核。
4. 触摸线不再动（已稳定）：需要时只做“上游 `NvtTouchCore` 手感实测 + 双指验证”。

## 5. 复核时新增的事实（可直接引用）

- OS 窗口 = GPT(512 B 扇区) + APFS，容器在 window+0x4400；完整提取后能正常挂载。
- SystemOS 窗口 = 裸 APFS 容器（0x20 处 `NXSB`），完整提取后能正常挂载，内含 2.9 GB dyld cache。
- `SpringBoard.app/SpringBoard` 是 120 KB 的 stub；字符串/实现都在 dyld cache。
- 两个卷 + dyld cache 里都没有 “Swipe up to upgrade”（ASCII/UTF-16/中文写法都查过）。
- `sheng-data-reset=2` 是“每次开机擦 overlay”的地雷，已从 `board.toml` 注释掉。
