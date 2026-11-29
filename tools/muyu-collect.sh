#!/usr/bin/env bash
# muyu-collect.sh — 设备挂死 / 没有自动复位时用：等它回 fastboot → 恢复 stock →
#                   recovery 拉 32 MiB 日志 → 解码 → 语音提醒。
#
# 用法: tools/muyu-collect.sh <TAG> [timeout_s]        (timeout 默认 1800 s = 30 min)
#       tools/muyu-collect.sh <TAG> 1800 &             ← 常规用法：挂后台，人去按电源键
#
# 依据: docs/AUTOLOOP.md §2。
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/muyu-lib.sh"

TAG="${1:-}"; TIMEOUT="${2:-1800}"
[ -n "$TAG" ] || { echo "用法: $0 <TAG> [timeout_s]" >&2; exit 2; }
mkdir -p "$MUYU_LOG_DIR"
BIN="$MUYU_LOG_DIR/$TAG-window.bin"
OUT="$MUYU_LOG_DIR/$TAG-logs"

echo "== collect: tag=$TAG 等 fastboot 最多 ${TIMEOUT}s =="
echo "   现在去按电源键（长按 10–15 s → 音量下+电源 进 fastboot）"

if ! muyu_wait_fastboot "$TIMEOUT"; then
  muyu_say "$TAG 等不到 fastboot，放弃"
  exit 3
fi
echo "[1/4] 有 fastboot 了，恢复 stock"
muyu_restore_stock || muyu_say "恢复 stock 失败"

echo "[2/4] 进 recovery 拉窗口"
muyu_pull_window "$BIN"; RC=$?
case "$RC" in
  0) echo "      窗口 $(stat -f%z "$BIN" 2>/dev/null || stat -c%s "$BIN") 字节" ;;
  2) muyu_say "窗口大小不对，核对 userdata 几何" ;;
  *) muyu_say "拉日志失败" ;;
esac

if [ "$RC" = 0 ]; then
  echo "[3/4] 解码"
  muyu_decode_window "$BIN" "$OUT" || true
  echo "[4/4] 产物: $OUT"
else
  echo "[3/4] 跳过解码（窗口不可用）"
fi

muyu_say "日志收集结束 $TAG"
echo "完成。判读前先看 docs/AUTOLOOP.md §4（单轮不可靠）"
