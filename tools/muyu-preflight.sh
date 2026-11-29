#!/usr/bin/env bash
# muyu-preflight.sh — 刷机前自检。四项全过才上机。
# 用法: tools/muyu-preflight.sh [payload.img] [vendor_boot.img]
# 只读：不碰设备、不写任何文件。
set -uo pipefail

PASS=0; FAIL=0; WARN=0
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; PASS=$((PASS+1)); }
bad()  { printf '  \033[31m✗\033[0m %s\n' "$*"; FAIL=$((FAIL+1)); }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; WARN=$((WARN+1)); }

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PAYLOAD="${1:-$ROOT/out/muyu/payload/payload.img}"
VBOOT="${2:-}"

echo "== muyu preflight =="
echo "repo: $ROOT"

echo
echo "[1] payload 是否带 Data 种子"
if [ ! -f "$PAYLOAD" ]; then
  warn "payload 不存在: ${PAYLOAD}（先 unixnu build payload）"
elif command -v mdir >/dev/null 2>&1; then
  if mdir -i "$PAYLOAD" ::/ 2>/dev/null | grep -qi 'scratch-data'; then
    ok "payload 内有 scratch-data.img"
  else
    bad "payload 内没有 scratch-data.img → panic 'offline scratch Data mount failed: 2'"
    warn "构建时必须加 --data-ramdisk <种子>"
  fi
elif strings -a "$PAYLOAD" 2>/dev/null | grep -qm1 'scratch-data'; then
  ok "payload 内容串里出现 scratch-data"
else
  warn "未探测到 scratch-data（装 mtools 可精确检查）"
fi

echo
echo "[2] owner trust cache"
TC="$ROOT/fw/trust-24A446/24A446-original-trust.bundle"
if [ -f "$TC" ] && [ "$(stat -f%z "$TC")" -gt 0 ]; then
  ok "trust bundle 存在 ($(stat -f%z "$TC") B)"
else
  warn "未找到非空的 $TC"
  warn "没有它 launchd 会被 MAC 策略 SIGKILL (namespace 9 code 0x8)"
  warn "生成: python3 tools/unwrap-im4p-trustcache.py <out.bundle> <in.dmg.trustcache>"
fi

echo
echo "[3] [userdata] 几何"
FL=$(grep -E '^[[:space:]]*first_lba' "$ROOT/board.toml" 2>/dev/null | head -1 | tr -d ' ')
LL=$(grep -E '^[[:space:]]*last_lba'  "$ROOT/board.toml" 2>/dev/null | head -1 | tr -d ' ')
if [ -n "$FL" ]; then
  ok "board.toml: $FL / $LL"
  case "$FL" in
    *0x2d3000*) warn "这是上游作者那台机器扩容后的几何；换设备必须用 live GPT 重推" ;;
  esac
else
  bad "board.toml 里没有 first_lba"
fi

echo
echo "[4] 种子卷 UUID 与内核配置一致"
UUID_CFG=$(grep -rhoE 'CONFIG_XNU_OWNER_DATA_VOLUME_UUID="[0-9A-Fa-f-]+"' "$ROOT/configs" 2>/dev/null | head -1 | cut -d'"' -f2)
[ -n "$UUID_CFG" ] && ok "defconfig: $UUID_CFG" || warn "configs/ 里没找到 CONFIG_XNU_OWNER_DATA_VOLUME_UUID"
SEED=""
for c in "$ROOT/fw/data-seed.img" "$ROOT"/fw/data-seed/*.dbr; do
  [ -f "$c" ] && SEED="$c" && break
done
if [ -z "$SEED" ]; then
  warn "本地没有 Data 种子（fw/data-seed.img 或 fw/data-seed/*.dbr）——见 REPRODUCE.md §2"
else
  ok "种子: $SEED"
  UUID_SEED=$(strings -a "$SEED" 2>/dev/null | grep -oE '[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}' | head -1)
  if [ -n "$UUID_SEED" ] && [ -n "$UUID_CFG" ]; then
    if [ "$(echo "$UUID_SEED" | tr 'a-f' 'A-F')" = "$(echo "$UUID_CFG" | tr 'a-f' 'A-F')" ]; then
      ok "UUID 一致 ($UUID_SEED)"
    else
      bad "UUID 不一致：种子=$UUID_SEED 内核=$UUID_CFG"
      warn "→ 内核按 UUID 找卷，不一致就是 'offline scratch Data mount failed: 2'"
    fi
  else
    warn "读不出种子 UUID（用 scripts/unpack-data-seed.py 看 seed.json）"
  fi
fi

echo
echo "[5] vendor_boot 尺寸"
if [ -n "$VBOOT" ] && [ -f "$VBOOT" ]; then
  SZ=$(stat -f%z "$VBOOT"); MIB=$((SZ/1024/1024))
  if [ "$SZ" -lt $((48*1024*1024)) ]; then
    bad "$VBOOT 只有 ${MIB} MiB（< 48 MiB 有失联风险）"
  else
    ok "$VBOOT = ${MIB} MiB"
  fi
else
  warn "未提供 vendor_boot 路径，跳过"
fi

echo
echo "== 结果: $PASS 通过 / $FAIL 失败 / $WARN 提示 =="
if [ "$FAIL" -gt 0 ]; then
  echo "→ 先修 FAIL 项，再看 FAILURES.md 与 REPRODUCE.md"
  exit 1
fi
echo "→ 可以上机: tools/muyu-flash-mode.sh xnu <vendor_boot.img>"
