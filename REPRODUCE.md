# REPRODUCE.md — 从零到一个能刷的镜像

**这份文档解决一个问题：clone 了仓库也刷不起来。**

> **路径与命令以 [`docs/OPERATIONS.md`](docs/OPERATIONS.md) 为准**；本文是它的展开版，
> 只补「为什么」和「怎么造」。文件名冲突时信那份。
>
> ⚠️ **本文命令是 17 线（21H461）的。** 27 线（24A446）要用 24A446 的 kernelcache 与 trust cache、
> 另一套 defconfig —— 见 `docs/CONSISTENCY-2026-11-29.md` §5，该对照尚未补齐。
下面四项**不在仓库里**（体积或体积+版权原因），缺任何一项都编不出能启动的镜像。

---

## 0. 先自检（30 秒）

```bash
tools/muyu-preflight.sh          # 见 §5；四项全过再往下
```

四项清单：

| # | 检查 | 不过时的报错 |
| --- | --- | --- |
| 1 | payload 里有 `scratch-data.img` | `offline scratch Data mount failed: 2` |
| 2 | owner trust cache 是**裸 bundle**且非空 | `unexpected SIGKILL of launchd (namespace 9 code 0x8)` |
| 3 | `board.toml` 的 `[userdata]` LBA 是**你这台机器**的 | 数据写进错误块 / 挂上一个陌生的卷 |
| 4 | 种子卷 UUID == `CONFIG_XNU_OWNER_DATA_VOLUME_UUID` | 同上 `offline scratch Data mount failed: 2` |

---

## 1. 四个必须自备的输入

| 输入 | 从哪来 | 放进仓库哪 |
| --- | --- | --- |
| **Data 种子**（`*.dbr` 或 `data-seed.img`） | §2 | `fw/data-seed.img`（不进仓库） |
| **owner trust cache**（裸 bundle） | §3 | `fw/trust-<ver>/*.bundle`（不进仓库） |
| **vendor_boot 基底**（≈96 MiB，从本机原厂镜像取） | §4 | `fw/vendor_boot_base_96m.img` |
| **iPadOS 根镜像**（`userdata-root.sparse`，约 8.9 GB） | 只能从设备拉，或按 `scripts/rebuild-userdata-image.py` 重建 | `fw/userdata-backup/` |

> ⚠️ **根镜像是唯一副本**。它一旦被原厂安卓格式化覆盖，iPadOS 就再也起不来
> （报 `Failed to mount root device @IOKitBSDInit.cpp:94`）。

---

## 2. 造 Data 种子

种子 = 从 iPadOS 的 **OS 卷**里取一份 `/private/var` 骨架，做成 APFS 卷并扩到 userdata 末尾。

```bash
W=~/pad7pro-xnu                 # 你的工作目录
cd $W/UniXNU
./unixnu ipsw fetch OS -D ../UniXNU-muyu          # 需要 iPadOS 的 IPSW
mkdir -p .cache/firmware/target-volumes/os-mount
dmg=$(find out/ipsw -name '044-76040-038.dmg' -print -quit); test -n "$dmg"
hdiutil attach -readonly -nobrowse -mountpoint .cache/firmware/target-volumes/os-mount "$dmg"
python3 scripts/prepare-owner-data-fixture.py
cat build/owner-data-fixture/seed.json            # ← 记下 volume UUID
hdiutil detach .cache/firmware/target-volumes/os-mount
```

**关键**：`seed.json` 里的 UUID 必须等于 `configs/<你的>_defconfig` 里的
`CONFIG_XNU_OWNER_DATA_VOLUME_UUID`。不一致就改 defconfig，然后**重编内核**（这个值编译进内核）。

要扩到 200 GiB 再走 `.github/workflows/grow-data-seed.yml` 的同样流程。

---

## 3. 拆 trust cache

IPSW 里的 `.trustcache` 是 **IM4P / DER 封装**，而 DarwinBoot 的 `ValidTrustCaches()` 要**裸 bundle**：

```bash
cd $W
python3 tools/unwrap-im4p-trustcache.py fw/trust-24A446/24A446-original-trust.bundle \
        out/ipsw/21H461/044-76040-038.dmg.trustcache
# 多份就依次追加；输出路径永远是第一个参数
```

27 线用 `24A446` 那份，17 线用 `21H461` 那份。**不要混用**：
用错版本的表现是 launchd 被 MAC 策略 SIGKILL（`namespace 9 code 0x8`）。

---

## 4. vendor_boot 基底

```bash
# 从本机原厂镜像取（96 MiB）
fastboot --slot a getvar partition-size:vendor_boot_a    # 应显示 0x6000000
# 或用已经 dump 出来的备份
ls fw/vendor_boot_base_96m.img
```

`patch-vendor-boot.py` **只从 base 取** header / DTB / fragment 表 / bootconfig，
真正的内核参数来自 payload 里的 ADT —— 所以改 boot-arg 只需要重建 payload（1 分钟），不用动 base。

---

## 5. 构建与上机

```bash
W=~/pad7pro-xnu; P=/opt/homebrew/bin/python3.12
export PATH=/opt/homebrew/bin:/opt/homebrew/opt/llvm/bin:/opt/homebrew/opt/lld/bin:$PATH

# 内核（改 package/ drivers/ patches/ 才需要，5–12 分钟）
cd $W/UniXNU && $P unixnu build kernel -D ../UniXNU-muyu \
   --kernelcache out/ipsw/21H461/kernelcache.decompressed

# payload + vendor_boot（1 分钟）—— ★ 两个参数都不能省
$P unixnu build payload -D ../UniXNU-muyu --kernel out/muyu/kernel/kernel.macho \
   --unique-chip-id 0000000000000001 \
   --owner-trust-cache /tmp/muyu-static-system.bundle \
   --data-ramdisk ../fw/data-seed.img

$P ../UniXNU-muyu/scripts/patch-vendor-boot.py \
   --base ../fw/vendor_boot_base_96m.img \
   --payload out/muyu/payload/payload.img \
   --output ../fw/vendor_boot_<名字>.img

# 上机：只用这个脚本，不要手敲 fastboot
tools/muyu-flash-mode.sh status
tools/muyu-flash-mode.sh preflight
tools/muyu-flash-mode.sh xnu fw/vendor_boot_<名字>.img
```

`board.toml` 的 boot-args 有**约 1000 字节上限**，加参数前先数长度。

---

## 6. 外接设备必须先做的事

| 事 | 为什么 |
| --- | --- |
| 从 **live GPT** 重推 `[userdata] first_lba/last_lba` | 仓库里的 `0x2d3000 … 0x3b147fa` 是**我们这个用户**扩容后的几何；照抄会写到别人的块上 |
| 确认 `boot_a` / `vendor_boot_a` 各 96 MiB | 小一点 ABL 就可能不认 |
| 确认 kernelcache 是本机 IPSW 的 | 版本不匹配会在 prelink / 签名阶段失败 |

---

## 7. 判定成功

分三条线，**不要混用**：

| 线 | 成功标准 |
| --- | --- |
| 17 线（21H461） | `vendor_boot_nofs1.img`（`c7635cdb…`）能进 **iOS 桌面**；确定性判据：连续 5 轮 ≥4 轮进桌面 |
| 27 线（24A446） | launchd 能从共享缓存跑起来、boot tasks 启动；**目前已知卡点**：dyld 不提交 slide |
| 任何线 | `MUYU DATA HB` 心跳里 `n` 从 2 涨到 ~200（正常 t≈324 到 `procs=206`）；`n` 一直 2 = launchd 从未 exec |

---

## 8. 卡住了怎么办

先看 **`FAILURES.md`**（症状 → 根因 → 出处），再决定动手。
那里还有一节「已经排除的假设」，能省掉重复实验。
