# OBSERVABILITY —— 首要观测手段是「自动读日志」，不是拍屏
> 📅 **内容时点**：这条口径来自 2026-11-13 起的 278 轮实践；27 线是否同样适用仍待验证（见 §6）。




**答案：是，但仓库里一直没这么写。** 这份文档把口径统一，并解释和 2026-11-08
那份「唯一输出通道 = 面板」的决定是什么关系。

---

## 1. 结论（先给判据）

| 手段 | 地位 | 用来回答什么 |
| --- | --- | --- |
| **自动读日志闭环**（recovery + userdata 里 32 MiB 窗口 + 解码 + 单轮报告） | **首要**。278 轮 GPU 排查全部走这条 | 计数器的**趋势**、谁停了、停在第几秒 —— 文字量远超一屏 |
| **面板（拍照/录像）** | 次要，只补文字抓不到的 | 只在屏上存在几秒的：`MUYU COLD` 8 行（t+10 s）、panic 大字、进度条 stage 文本、UI 是否画出图标 |
| USB CDC ACM / Linux pstore | **已拆除**（2026-11-08） | 不再使用，别再重启（`docs/ABANDONED-CHANNELS.md`） |

一句话：**面板是用来捕捉"转瞬即逝"的，日志是用来判断"到底停在哪"的。**
两者不是替代关系；把拍屏当首要手段，会得到"看起来卡住了"这种无法证伪的结论。

## 2. 和 2026-11-08 决定的关系

`docs/SCREEN-ONLY.md` 写的是：

> 放弃 USB CDC ACM；放弃 Linux 侧取日志（`init_boot-reader` v1–v4、pstore/ramoops 读取）。
> **唯一输出通道 = 面板。**

被拆掉的是**两条**：XNU 内 USB 控制台、Linux 侧 pstore reader。
**recovery 里 `dd` 出 userdata 日志窗口这条是第三条，它没被杀** ——
2026-11-13 起的 278 轮全部依赖它，`tools/muyu-autoloop.sh` 就是它的自动化封装。

所以两句话都对，但说的是不同东西：

- 「唯一输出通道 = 面板」= **没有实时/串口式的日志出口**；
- 「首要观测 = 自动读日志」= **日志不靠实时出口，靠 userdata 里的持久窗口 + recovery 事后取**。

**仓库缺的就是这一句解释**，我补在这。

## 3. 自动读日志怎么工作

```
内核把 msgbuf 写进 userdata 尾部一个 32 MiB 的持久窗口
        ↓  （设备自己崩溃/看门狗复位，回到 fastboot）
恢复 stock vendor_boot → adb reboot recovery
        ↓
adb exec-out 'dd if=/dev/block/sda32 bs=4096 skip=58980347 count=8192'   # 33554432 B
        ↓
read-sheng-log.py --decode → logs/<TAG>-logs/muyu-*/msgbuf.txt
        ↓
muyu-round-report.py → 每条探针的次数/首末时间/40 s 分桶/计数器首末值 + 一句判读
```

一键版本：

```bash
tools/muyu-autoloop.sh fw/vendor_boot_xxx.img     # 刷→等自复位→恢复→拉窗口→解码
tools/muyu-collect.sh TAG 1800 &                  # 设备挂死、需要人按电源键时用
```

## 4. 前提与失败模式

| 前提 | 不满足时看到什么 | 怎么办 |
| --- | --- | --- |
| `userdata` 完好（里面有窗口） | `dd` 出来的大小 ≠ 33554432 | 先核对 `[userdata]` 几何，不要分析内容 |
| recovery 能起 | `adb` 进不去 recovery | 先 `muyu-flash-mode.sh stock` 恢复原厂 vendor_boot |
| 设备能自己复位 | 超时没有 fastboot | 换 `muyu-collect.sh`，人工按电源键 |
| 解码器在位 | 只得到 `window.bin` | `read-sheng-log.py --decode`；不在就先用 `muyu-round-report.py` 直接读文本 |

## 5. 为什么这比拍屏强（用数字说）

| | 自动读日志 | 拍照 |
| --- | --- | --- |
| 一轮耗时 | 4–5 分钟（人可以做别的事） | ~10 分钟且必须守着 |
| 单轮信息量 | 32 MiB → 数万行 | 一屏 ~44 行 |
| 能否做趋势 | 能（40 s 分桶、首末值） | 不能（除非连拍） |
| 重复性 | 同镜像可无人连跑 | 每次都靠人 |
| 结论可证伪 | 能（`muyu-round-report.py` 会标"单样本/停住/在推进"） | 只能写"看起来" |

`AUTOLOOP.md` §4 记的那条教训就是这个差别的代价：**单轮不可靠**（同一镜像 fix224 五轮 =
481/176/175/175/175 s），所以任何 A/B 必须同镜像重复 ≥2 次 —— 这在拍屏流程里做不到。

## 6. 还没解决的

- 27 线（24A446）**是否也用同一个窗口**，`docs/` 里没有明确记录；`STATE.md` 的判据仍以
  `MUYU DATA HB` 心跳为主。下次在 27 线上跑一次 `muyu-autoloop.sh` 就能确认。
- 窗口偏移 `skip=58980347` 是**这台机器扩容后的几何**，换设备必须重推（见 `REPRODUCE.md` §6）。
