# 原始证据归档清单（2026-11-29）

**这份清单说明：本次恢复的原始证据被打包成什么、放在哪、怎么重建、怎么上传。**
归档本身**不在 git 里**（85 MB，且全是已压缩内容，进版本库没有意义）。

---

## 1. 归档

| 项 | 值 |
| --- | --- |
| 文件名 | `muyu-original-sessions.tar.zst` |
| 大小 | **85,560,132 B（81.6 MiB）** |
| sha256 | `216ed66171fe029081c6b4a694784c6648debdd7f4be67a952bc9ec0b8bc2e34` |
| 条目数 | **865**（28 个 DSH 会话 + 1 个目录 + 822 个 WorkBuddy 工具输出 + 目录项） |
| 本地位置 | `~/pad7pro-xnu/backup/muyu-original-sessions.tar.zst` |
| 内容来源 | `~/pad7pro-xnu/original-sessions/`（DSH `session-*.zstd` + WorkBuddy `*-render.txt`） |

## 2. 重建归档（内容一致则 sha256 一致）

```bash
cd ~/pad7pro-xnu
tar -cf - original-sessions | zstd -19 -T0 -o backup/muyu-original-sessions.tar.zst -f
shasum -a 256 backup/muyu-original-sessions.tar.zst
```

> 注意：`tar` 会记录文件 mtime/顺序，**换一台机器重建不会得到同一个 sha256**。
> 要逐字节一致，只解压、不重建 —— 这份归档就是基准。

## 3. 解压

```bash
cd ~/pad7pro-xnu && tar --use-compress-program=zstd -xf backup/muyu-original-sessions.tar.zst
# 得到 original-sessions/{dsh,recovered-workbuddy}/
```

DSH 的是 `.zstd` 单文件流，看内容：

```bash
zstd -d -c original-sessions/dsh/session-XXXX.zstd | head -3
```

WorkBuddy 的是 `{"content":"Stdout: ..."}` 的 JSON 文本，直接读。

## 4. 为什么没进 git / 没上传成功

| 尝试 | 结果 |
| --- | --- |
| 进 git | ❌ 85 MB 且已压缩（`.zstd` 再压无收益），会永久留在历史里 |
| GitHub Release 附件（经 VPN 代理 8686） | ❌ 23 KB/s，传到 4.7 MB 被 `Connection reset by peer`（curl 55） |
| GitHub Release 附件（直连，HTTP/1.1） | ❌ 22 KB/s，传到 2.9 MB 被 reset（curl 56） |

**结论：当前网络传不了这个体积。** 换网络（或换时段）后一条命令即可：

```bash
# 需要 token（scope: repo），release 已删除，先重建一个
T=<你的 token>
REL=$(curl -sS -X POST -H "Authorization: Bearer $T" \
  https://api.github.com/repos/yehua123-oos/UniXNU-muyu/releases \
  -d '{"tag_name":"recovery-2026-11-29","name":"Recovery evidence 2026-11-29"}' | jq -r .id)
curl -sS -X POST -H "Authorization: Bearer $T" -H "Content-Type: application/octet-stream" \
  --data-binary @~/pad7pro-xnu/backup/muyu-original-sessions.tar.zst \
  "https://uploads.github.com/repos/yehua123-oos/UniXNU-muyu/releases/$REL/assets?name=muyu-original-sessions-2026-11-29.tar.zst"
```

或者更省事：丢到网盘/iCloud/另一块硬盘。**它只是"再丢一次时的兜底"，不需要公开。**

## 5. 里面到底是什么（决定值不值得传）

| 内容 | 数量 | 价值 |
| --- | --- | --- |
| DSH 会话 `.zstd` | 28 个 / 86 MB | 19 份交接 + 91 个源文件的**原始出处**（已大部分入仓库） |
| WorkBuddy `tool-results/*.txt` | 822 个 / 17 MB | GPU 278 轮的**原始命令与输出**（已提炼成 `docs/GPU17-FINDINGS.md` 等三份文档） |

也就是说：**仓库里已经有它的结论与原文；这份归档只有"万一仓库里的重建有误，可以回查"的价值。**
优先级低于 Data 种子、`vendor_boot` 镜像、iPadOS 根镜像 —— 那三样是**无法重建**的。
