# 小米平板 7 Pro (muyu) 运行 UniXNU / iPadOS — 移植工作区

> 📌 **历史存档**：这是当时的交接原文，不是现状。现状见 `STATE.md`；与其他文档冲突时以 `docs/CONSISTENCY-2026-11-29.md` 的裁定为准。


状态快照：2026-10-23 20:00（Asia/Shanghai）
工作目录：`~/pad7pro-xnu`

---

## 1. 设备事实（已在真机核实）

| 项 | 值 | 来源 |
| --- | --- | --- |
| 型号 / 代号 | 24091RPADC / **muyu** | `adb shell getprop` |
| SoC | Snapdragon 8s Gen 3（**SM8635**），Qualcomm 平台名 `pineapple` | `ro.board.platform`、PassMark |
| 内存 / 存储 | 12 GB LPDDR5X / UFS 4.0 | `/proc/meminfo`、官方规格 |
| 屏幕 | 11.2" 3200×2136（3.2K）144Hz | 官方规格 |
| 系统 | HyperOS **OS3.0.307.0.WOYCNXM**，Android 16 | `ro.build.version.incremental` |
| 解锁状态 | **已解锁**：`ro.boot.flash.locked=0`，`verifiedbootstate=orange` | getprop |
| 当前槽位 | `_a` | `ro.boot.slot_suffix` |
| DTB/DTBO 索引 | `dtb_idx=3`、`dtbo_idx=0` | getprop |

分区大小（`fastboot getvar partition-size`）：

| 分区 | 大小 |
| --- | --- |
| `boot_a` | 0x6000000（96 MiB） |
| `vendor_boot_a` | 0x6000000（96 MiB） |
| `init_boot_a` | 0x800000（8 MiB） |
| `userdata` | 0x38417FB000（约 225 GiB） |

结论：ABL 把 UniXNU payload 放进 `vendor_boot` 的 vendor ramdisk（和 uke 相同的启动路径），UEFI 用 `fastboot boot` 起。

---

## 2. 关键发现

1. **Mu-Silicium 上游已经支持 muyu**：
   - `Platforms/Xiaomi/muyuPkg`（`SOC_TYPE = 0` 即 SM8635，SMBIOS 直接写 "Xiaomi Pad 7 Pro"，`FD base 0xA7100000 / 3 MiB`）
   - `Resources/Configs/muyu.toml`
   - `Project-Silicium/Device-Binaries` 里有 `muyu/`（厂商 UEFI 驱动：MiPkg、QcomPkg、ArmPkg 等）
   → **UEFI 阶段不用从零写**，这是整个移植里最大的不确定项，现在基本消掉了。
2. **UniXNU 侧没有 muyu 设备仓库**。可用模板：
   - `Allenwdk/UniXNU-uke`（小米平板 7，SM7675）：小米 ABL、vendor_boot payload、HyperOS、CI 构建内核的全套脚本；
   - `tattwamashi/UniXNU-braveark`（SM8635 平板）：同 SoC 的板级数值（GIC、UFS、timer、splash）与 payload 参数。
3. **`fastboot fetch` 不可用**：ABL 与 fastbootd 都返回 "Device does not support fetch command"。因此无法从真机 dump 分区；`vendor_boot.img`、`gpt_main0.bin` 只能从官方 ROM 取（或启动第三方 recovery 后 `dd`）。
   - 补偿方案：官方 ROM 本身就是"备份"，随时可回刷；不动 `boot/init_boot/vendor_boot` 也不会有数据损失。
4. 网络：GitHub 直连约 20–30 KB/s，`ghfast.top` 镜像约 400 KB/s；小米 `bigota` 约 20 KB/s，Aliyun OSS 约 400 KB/s。大文件（5 GB 源码 + 8.7 GB OTA）需要数小时，宜后台/过夜下载。

---

## 3. 已收集的输入

```
fw/
  fw_muyu.zip                 87 MB  官方 firmware 包（xbl/uefi/abl/devcfg/xbl_config…）
  fwimg/firmware-update/      xbl.img 1.1MB、uefi.img 2.8MB、abl.img 292KB…
  dtb_04.dtb                  457 KB  CliffsP SoC DT（dtb_idx 3 对应）
  dtb_03.dtb                  419 KB  Cliffs7P SoC DT
  dtbo.img                    584 KB  LineageOS 设备仓库导出的 dtbo
  muyu_dt.txt                 15k 行 dtb_04 反编译结果
tools/fdt_dump.py             纯 Python FDT dumper（macOS 无 dtc 时用）
Mu-Silicium/                  288 MB 上游 UEFI（含 muyuPkg）
UniXNU/                       构建驱动 + 文档
UniXNU-uke/ UniXNU-braveark/  设备仓库模板
android_device_xiaomi_muyu/   LineageOS 设备树（分区/内核配置参考）
```

DT 里已确认：`interrupt-controller@17100000`（GICv3）、`ufshc@1d84000`、`ufsphy_mem@1d80000`、`kgsl-3d0@3d00000`（**Adreno735**，`qcom,adreno-gpu-gen7-11-0`）、`qcom,cliffsp`。触控与 panel 节点不在基础 DT 里（在 dtbo / 板级 overlay 中），需要合并 dtbo 或从真机取。

---

## 4. 阶段计划

| 阶段 | 内容 | 需要 | 验收 |
| --- | --- | --- | --- |
| 0 | 输入就绪 | 官方 ROM 的 `vendor_boot.img`、`gpt_main0.bin`；Device-Binaries/muyu | 文件齐全 |
| 1 | UEFI | Mu-Silicium + muyuPkg + Binaries/muyu，EDK2 构建（Linux 或 macOS clang） | `SILICIUM_UEFI.fd` 3 MiB；`fastboot boot` 后屏幕出现 UEFI 菜单 |
| 2 | UniXNU package | EDK2 构建 `UniXNU.efi` | 菜单里能看到 UniXNU 条目 |
| 3 | payload + bootimg | 设备仓库 `board.toml`、DTB、BootShim、`unixnu bootimg` | 启动镜像结构校验通过，payload 被识别 |
| 4 | DarwinBoot / XNU 入口 | 内核需要 **Xcode**（本机没有）→ GitHub Actions macOS runner 或安装 Xcode | 绿条 / XNU 控制台 |
| 5 | 存储 → 根卷 → 用户态 | NativeUfs 数值、userdata 几何、trust cache、Data seed | launchd / SpringBoard |

阶段 1 的构建不需要真机，只要源码和工具链；阶段 4 起才需要内核与 IPSW。

---

## 5. 待办清单

- [ ] 从官方 OTA/ROM 取 `vendor_boot.img`（合并 dtbo 后的 DTB）与 `gpt_main0.bin`
- [ ] 用 `unixnu` 从 `UniXNU-uke` 派生 `UniXNU-muyu`（board.toml 先照抄 braveark，改 muyu 数值）
- [ ] 在 Mu-Silicium 里放好 `Binaries/muyu`，跑 `python3 build_uefi.py` / `build_active_devices.sh muyu`
- [ ] BootShim + FD 打包成 boot.img（`fastboot boot` 验证）
- [ ] 内核：决定 Xcode 本地装 还是 Actions 跑（Actions 需要 fork + 推送权限）
- [ ] GPU：Adreno 735 数值（`[gpu]` 表）——现在 NativeAdreno 只认 740
- [ ] 触控：确认 panel/touch 型号（dtbo 合并后看 `qcom,dsi-display` / `novatek` / `goodix`）

---

## 6. 风险

- **显示**：uke 就是卡在 IOMFB 找不到默认 surface；muyu 的 panel 走 dtbo，DTB 合并必须正确。
- **GPU**：Adreno 735 没有现成驱动数值，GPU 合成桌面大概率要等。
- **网络**：本机到 GitHub 只有 20–30 KB/s，全部依赖镜像；5 GB 源码 + 8.7 GB OTA 是主要时间成本。
- **不可回退点**：只做 `fastboot boot`（RAM 启动）时零风险；一旦 `fastboot flash userdata` 就会清空平板数据。
- 以上都不影响 Android 正常使用，最坏情况是某次启动失败、重启即恢复。
