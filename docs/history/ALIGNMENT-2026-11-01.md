# 2026-11-01 上游对齐记录

> 📌 **历史存档**：这是当时的交接原文，不是现状。现状见 `STATE.md`；与其他文档冲突时以 `docs/CONSISTENCY-2026-11-29.md` 的裁定为准。


按 AGENTS §2.4 执行「落后 > 50 个提交就对表」。对齐前的差距：**落后 444 / 领先 1**。

---

## 0. 一句话结论

**对齐做完了 90%，构建卡在最后一步**：显示驱动继承的原始基类 ABI 与板级使用的不一致。
这是独立问题，不再属于「改名/对齐」范畴。

---

## 1. 已完成

### 1.1 基线

| 项 | 之前 | 现在 |
| --- | --- | --- |
| UniXNU HEAD | 快照 `79d81c1`（4 个提交，**与上游无共同祖先**）| 上游 `6790e7c` + 3 个板级提交 |
| 差距 | 444 / 1 | **0 / 7** |
| 备份 | — | 分支 `backup/pre-align`（可完整回退）|

由于历史不同源，`git merge` 被拒（unrelated histories），实际做法是 **reset 到 origin/main 再叠加板级改动**。

### 1.2 模块改名（AGENTS §2.2 要求用规范名）

上游把 12 个 submodule 全部改成规范名。已同步 42 个文件、165 处引用：

| 旧名 | 新名 |
| --- | --- |
| `NativeAdreno` | `Adreno740` |
| `NativeMetal` | `AdrenoMetal` |
| `NativeGeniSpi` | `QcomGeniSpi` |
| `NativeMobileDisplay` | `GopFramebuffer` |
| `NativeAES` | `SoftwareAES` |
| `NativeKeyStoreEvents` | `AppleKeyStoreState` |
| `NativeRamBlock` | `RamBlock` |
| `NativeVirtioBlock` / `VirtioConsole` | `VirtioMmioBlock` / `VirtioMmioConsole` |
| `NativePrelink` | `XnuPrelink` |
| `NativeUfs` | `ShengUfs` |
| `NativeHidInput` | `ShengHidInput` |
| `NativeNovatekTouch` | `ShengNovatekTouch` |

本地驱动副本目录同步改名（`drivers/ShengUfs`、`drivers/GopFramebuffer`、`drivers/ShengNovatekTouch`）。
C++ 符号名（`__ZTV19NativeMobileDisplay` 等）与归档文件名**有意保留旧名**，改名会破坏链接。

旧模块目录移到工作区 `old-modules/`，git 对象仍在（备份分支可恢复）。

### 1.3 源文件名映射

模块目录改名后，**源文件名没变**（`NativeAES.cpp`、`NativeRamBlock.cpp`…）。
`build-arm-driver.py` 加了 8 条映射，否则报 `no such file`。

### 1.4 预链接参考候选（`build/xnu-prelink/`）

显示相关的审计脚本要读 `build/xnu-prelink/native-owner-mobile-graphics-candidate.{macho,json}`，
而 prelink 阶段只写 `kernel.macho` + `kernel.json`。

两者内容等价——`kernel.json` 已包含审计校验的全部字段（`candidate_sha256`、
`original_executable_sha256`、`extents`）。因此新增：

- `[kernel.prelink] reference_candidate = "<name>"`（board.toml）
- `kernel.publish_reference_candidate()`（`scripts/unixnu/kernel.py`，prelink 成功后复制一份）

不 regererate、不重新解释任何数据。

---

## 2. 未完成：继承基类 ABI 不匹配

### 2.1 现象

`build-native-legacy-display.py` 第 126 行附近：

```
require(i<168 and names.get(name)==expected, 'Actual inherited native base symbol ' + str(i))
```

报 `Actual inherited native base symbol 2` 后中止（该字符串是失败前的最后一条输出）。

- `names` = 原始 iOS 内核的导出表
- `expected` = 我们编译产物的符号地址

### 2.2 尝试过的方案

| 方案 | 结果 |
| --- | --- |
| 用上游 `GopFramebuffer`（869 行）替换板级版（533 行）| ❌ 上游依赖的 `OriginalLegacyFramebufferABI.h` 是**构建时生成**的，且它期望的类定义与板级头文件不匹配 → 76 个编译错误 |
| 调整断言接受现有方法集 | 未采用（违反 AGENTS §2「不允许静默偏离」）|

### 2.3 判断

板级 `NativeLegacyDisplay.cpp` 是**早期版本**，上游已演进到 869 行。两者的头文件集合不同：

```
板级有：NativeGOPWire.h NativeHalfCodes.h NativeLegacyRequest.h OriginalMobileFramebufferABI.h
上游有：NativeGOPWire.h NativeHalfCodes.h NativeLegacyRequest.h OriginalMobileFramebufferABI.h
生成：  OriginalLegacyFramebufferABI.h（build-native-legacy-display.py 产出）
```

上游版本 include 了 `OriginalLegacyFramebufferABI.h`，但没有 `NativeLegacyDisplay` 类的完整定义路径，
说明**上游的命名空间/基类结构已经变了**，不是简单换文件能解决的。

### 2.4 下一步（建议）

1. 对照上游 `GopFramebuffer/AGENTS.md` 与 `README.md`，确认它期望的挂接方式；
2. 检查上游 `components.toml` 里 GopFramebuffer 的 `runtime_identifiers` 与 `build` 字段；
3. 可能需要按上游的 ABI 头重新适配板级显示驱动，而不是继续维护独立分支。

---

## 3. 保住的东西

| 项 | 位置 | 状态 |
| --- | --- | --- |
| GPU 成果（v2 性能表、one-way 发送、SET_VALUE、FEATURE_CTRL）| `kits/AdrenoFirmware` 分支 `muyu`，commit `b888963` | ✅ 已 pin，宿主测试全绿（510 + startup）|
| 板级补丁 | `patches-alignment/{AdrenoFirmware,DarwinBoot,NativeHidInput,NativeMobileDisplay}.patch` | ✅ 已导出 |
| 今天的 GPU 研究记录 | `HANDOFF-2026-10-31.md` §18–§24 | ✅ |
| 备��分支 | `UniXNU` 的 `backup/pre-align` | ✅ |

---

## 4. 构建状态

```
✅ submodules / tree
✅ corecrypto
✅ ArmDTPlatform / ArmCpu / SoftwareAES
✅ ShengUfs / build-ufs-original-bindings / RamBlock
✅ build-mockfs-fixture
✅ 显示审计 ×2（PASS）
❌ build-native-legacy-display 的继承基类 ABI 校验（第 12 步）
```

**设备仓库当前无法产出可刷镜像**；`fw/vendor_boot_gpu33.img` 仍是最后一个可刷版本。
