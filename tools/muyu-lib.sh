#!/usr/bin/env bash
# muyu-lib.sh — autoloop / collect 共用的原语。
# 每条都对应 AUTOLOOP.md §4 里的一条血泪坑，改动前先读那一节。
set -uo pipefail

# ROOT = 设备仓库根（本文件在 <root>/tools/ 下）
MUYU_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MUYU_LOG_DIR="$MUYU_ROOT/logs"

# ---- 0) 语音兜底：需要人手时喊出来，而不是干等 --------------------------------
muyu_say() {
  local msg="$*"
  printf '\a[muyu] %s\n' "$msg" >&2
  if command -v say >/dev/null 2>&1; then
    say -v Tingting "$msg" >/dev/null 2>&1 &
  fi
  if [ -x "$MUYU_ROOT/tools/muyu-say.sh" ]; then
    "$MUYU_ROOT/tools/muyu-say.sh" "$msg" >/dev/null 2>&1 &
  fi
}

# ---- 1) fastboot 探测：绝不把 fastboot 接到会提前退出的管道（§4.1） ----------
muyu_fb_devices() {
  local out
  out="$(fastboot devices 2>/dev/null > /tmp/muyu-fb.$$ 2>&1; cat /tmp/muyu-fb.$$)"
  rm -f "/tmp/muyu-fb.$$"
  printf '%s\n' "$out" | awk '/fastboot$/{print $1}'
}

muyu_in_fastboot() { [ -n "$(muyu_fb_devices)" ]; }

muyu_wait_fastboot() {          # muyu_wait_fastboot <timeout_s>
  local t="${1:-420}" i=0
  while [ "$i" -lt "$t" ]; do
    muyu_in_fastboot && return 0
    sleep 2; i=$((i+2))
  done
  return 1
}

muyu_wait_fastboot_gone() {     # §4.2：`fastboot boot` 返回后它还会短暂在列
  local t="${1:-30}" i=0
  while [ "$i" -lt "$t" ]; do
    muyu_in_fastboot || return 0
    sleep 2; i=$((i+2))
  done
  return 1
}

# ---- 2) 设备可能在 recovery 而不是 fastboot（§4.3） --------------------------
muyu_to_fastboot() {
  local t="${1:-120}"
  if muyu_in_fastboot; then return 0; fi
  if command -v adb >/dev/null 2>&1 && [ -n "$(adb devices 2>/dev/null | awk 'NR>1 && $2=="recovery"{print $1}')" ]; then
    adb reboot bootloader >/dev/null 2>&1 || true
  fi
  muyu_wait_fastboot "$t"
}

# ---- 3) 恢复 stock vendor_boot -------------------------------------------------
muyu_restore_stock() {
  local img="$MUYU_ROOT/fw/stock/vendor_boot.img"
  [ -f "$img" ] || { muyu_say "stock vendor_boot 不在 $img"; return 1; }
  if [ -x "$MUYU_ROOT/tools/muyu-flash-mode.sh" ]; then
    "$MUYU_ROOT/tools/muyu-flash-mode.sh" stock >/dev/null 2>&1 && return 0
  fi
  muyu_wait_fastboot 60 || return 1
  fastboot flash vendor_boot "$img" >/dev/null 2>&1
}

# ---- 4) 拉 32 MiB 日志窗口（§3：参数写死，换设备必须改） --------------------
MUYU_LOG_BLOCK="${MUYU_LOG_BLOCK:-/dev/block/sda32}"
MUYU_LOG_SKIP="${MUYU_LOG_SKIP:-58980347}"
MUYU_LOG_COUNT="${MUYU_LOG_COUNT:-8192}"
MUYU_LOG_BYTES=$((MUYU_LOG_COUNT * 4096))

muyu_pull_window() {            # muyu_pull_window <out.bin>
  local out="$1"
  adb wait-for-device >/dev/null 2>&1 || { muyu_say "adb 等不到设备"; return 1; }
  adb reboot recovery >/dev/null 2>&1 || true
  sleep 8
  adb wait-for-device >/dev/null 2>&1 || { muyu_say "recovery 没起来"; return 1; }
  if ! adb exec-out "dd if=$MUYU_LOG_BLOCK bs=4096 skip=$MUYU_LOG_SKIP count=$MUYU_LOG_COUNT" > "$out" 2>/dev/null; then
    muyu_say "dd 失败"; return 1
  fi
  local sz; sz=$(stat -f%z "$out" 2>/dev/null || stat -c%s "$out" 2>/dev/null || echo 0)
  if [ "$sz" != "$MUYU_LOG_BYTES" ]; then
    muyu_say "日志窗口 $sz 字节，预期 $MUYU_LOG_BYTES —— userdata 布局可能变了"
    return 2
  fi
  return 0
}

# ---- 5) 解码（可选：找不到 decoder 就保留原始 bin） -------------------------
muyu_decode_window() {          # muyu_decode_window <window.bin> <outdir>
  local bin="$1" out="$2"
  mkdir -p "$out"
  local dec=""
  for c in "$MUYU_ROOT/../UniXNU-sheng/scripts/read-sheng-log.py" \
           "$MUYU_ROOT/../UniXNU/scripts/read-sheng-log.py" \
           "$MUYU_ROOT/scripts/read-sheng-log.py"; do
    [ -f "$c" ] && dec="$c" && break
  done
  if [ -n "$dec" ]; then
    python3 "$dec" --decode "$bin" --out "$out" 2>&1 | tail -3
    return $?
  fi
  muyu_say "找不到 read-sheng-log.py，原始窗口保留在 $bin"
  return 1
}
