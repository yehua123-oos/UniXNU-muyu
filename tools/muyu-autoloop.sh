#!/usr/bin/env bash
# muyu-autoloop.sh — 无人值守跑一轮：刷镜像 → 等它自己复位 → 回 fastboot → 恢复 stock →
#                    recovery 拉 32 MiB 日志 → 解码 → 打印 [reset]。
#
# 用法: tools/muyu-autoloop.sh <vendor_boot.img> [timeout_s]   (timeout 默认 420 s)
#       tools/muyu-autoloop.sh --dry-run <vendor_boot.img>     (只检查前置条件)
#
# 依据: docs/AUTOLOOP.md §1；实测复位在 fastboot boot 后 145–246 s 到达（6/6）。
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/muyu-lib.sh"

IMG=""; TIMEOUT=420; DRY=0
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) if [ -z "$IMG" ]; then IMG="$a"; else TIMEOUT="$a"; fi ;;
  esac
done

[ -n "$IMG" ] || { echo "用法: $0 <vendor_boot.img> [timeout_s]" >&2; exit 2; }
[ -f "$IMG" ] || { echo "没有这个文件: $IMG" >&2; exit 2; }

TAG="$(basename "$IMG" .img)-$(date +%H%M%S)"
mkdir -p "$MUYU_LOG_DIR"

echo "== autoloop: $IMG (timeout ${TIMEOUT}s, tag $TAG) =="

# ---- 前置检查 ----
if [ "$DRY" = 1 ]; then
  echo "[dry-run] 镜像 $(stat -f%z "$IMG" 2>/dev/null || stat -c%s "$IMG") 字节"
  echo "[dry-run] fastboot: $(muyu_fb_devices | tr '\n' ' ')"
  echo "[dry-run] adb:      $(adb devices 2>/dev/null | awk 'NR>1{printf "%s(%s) ",$1,$2}')"
  echo "[dry-run] stock:    $([ -f "$MUYU_ROOT/fw/stock/vendor_boot.img" ] && echo OK || echo 缺失)"
  echo "[dry-run] decoder:  $(ls "$MUYU_ROOT/../UniXNU-sheng/scripts/read-sheng-log.py" 2>/dev/null || echo 未找到)"
  exit 0
fi

# ---- 1) 刷 vendor_boot + RAM-boot -------------------------------------------
muyu_to_fastboot 180 || { muyu_say "等不到 fastboot"; exit 1; }
echo "[1/5] flash vendor_boot"
if [ -x "$MUYU_ROOT/tools/muyu-flash-mode.sh" ]; then
  "$MUYU_ROOT/tools/muyu-flash-mode.sh" xnu "$IMG" || { muyu_say "刷写失败"; exit 1; }
else
  fastboot --set-active=a >/dev/null 2>&1 || true
  fastboot flash vendor_boot "$IMG" || { muyu_say "刷写失败"; exit 1; }
  fastboot boot "$MUYU_ROOT/out/muyu/boot/boot.img" || { muyu_say "boot 失败"; exit 1; }
fi

# ---- 2) 先等它离开 fastboot（§4.2），再等它回来 -----------------------------
echo "[2/5] 等设备离开 fastboot"
muyu_wait_fastboot_gone 60 || muyu_say "设备一直停在 fastboot —— 镜像可能没起来"
echo "[2/5] 等它自己复位回 fastboot（最多 ${TIMEOUT}s）"
T0=$(date +%s)
if ! muyu_wait_fastboot "$TIMEOUT"; then
  muyu_say "超时没有自动复位，改用 tools/muyu-collect.sh $TAG"
  echo "[!] 超时；日志没有自动收。手动路线: tools/muyu-collect.sh $TAG 1800 &"
  exit 3
fi
T1=$(date +%s); ELAPSED=$((T1-T0))
echo "[2/5] 复位到达，用时 ${ELAPSED}s"

# ---- 3) 恢复 stock ----------------------------------------------------------
echo "[3/5] 恢复 stock vendor_boot"
muyu_restore_stock || muyu_say "恢复 stock 失败——注意充电可能不正常"

# ---- 4) recovery 拉日志 + 解码 ---------------------------------------------
echo "[4/5] 进 recovery 拉 32 MiB 窗口"
BIN="$MUYU_LOG_DIR/$TAG-window.bin"
OUT="$MUYU_LOG_DIR/$TAG-logs"
muyu_pull_window "$BIN"; PULL_RC=$?
case "$PULL_RC" in
  0) echo "      窗口 $BIN = $(stat -f%z "$BIN" 2>/dev/null || stat -c%s "$BIN") 字节" ;;
  2) muyu_say "窗口大小不对，先核对 userdata 几何" ;;
  *) muyu_say "拉日志失败" ;;
esac
if [ "$PULL_RC" = 0 ]; then
  muyu_decode_window "$BIN" "$OUT" || true
fi

# ---- 5) 报告 ---------------------------------------------------------------
echo "[5/5] [reset] tag=$TAG elapsed=${ELAPSED}s window=$([ -f "$BIN" ] && echo yes || echo no) decoded=$([ -d "$OUT" ] && ls "$OUT" | head -1 || echo no)"
printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "$TAG" "$ELAPSED" "$IMGFILE" "$(sha256sum "$IMG" 2>/dev/null | cut -c1-16)" \
  >> "$MUYU_LOG_DIR/autoloop-ledger.tsv" 2>/dev/null || true
echo "产物: $BIN  ${OUT}/"
echo "判读: 单轮不可靠，A/B 必须同镜像重复 >=2 次（docs/AUTOLOOP.md §4.4）"
