#!/bin/bash
# 等你按完电源键，把日志收回来。
#
# 用在"系统活着、watchdog 没咬、设备挂着"这种必须人工复位的场景：
#   1. 等 fastboot 重新出现（默认最多 30 分钟，中途可以先去干别的）；
#   2. 切回 stock vendor_boot（payload ramdisk 下 recovery 起不来，而且这一步恢复充电）；
#   3. 进 recovery、拉 32 MiB 持久日志窗口、解码；
#   4. 把 MUYU 探针行打出来，然后语音说一声"好了"。
#
# 用法：
#   tools/muyu-collect.sh usb10-sync [timeout_s] &
#
# 注意：它假设设备当前*不在* fastboot（正挂着等复位）。如果已经在 fastboot，会立刻往下走。
set -u
W=/Users/diannao/pad7pro-xnu
cd "$W" || exit 1

TAG=${1:?usage: muyu-collect.sh TAG [timeout_s]}
TIMEOUT=${2:-1800}

say() { printf '%s %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
vnotify() { [ -x tools/muyu-say.sh ] && tools/muyu-say.sh -u "${2:-2}" "$1"; }
fbdev() { fastboot devices 2>/dev/null | grep -q .; }

say "== 等设备回到 fastboot（最多 ${TIMEOUT}s，这是等人按电源键的那一段）"
START=$(date +%s)
while :; do
    fbdev && break
    if [ $(( $(date +%s) - START )) -ge "$TIMEOUT" ]; then
        vnotify "等了很久也没等到设备回到 fastboot。这轮日志先放弃了。" 2
        die "no fastboot after ${TIMEOUT}s"
    fi
    sleep 5
done
say "== fastboot 回来了（等了 $(( $(date +%s) - START ))s）"

say "== 恢复 stock vendor_boot"
tools/muyu-flash-mode.sh stock 2>&1 | sed -n '/OKAY\|ERROR/p' | sed 's/^/   /'

say "== 进 recovery"
perl -e 'alarm 60; exec @ARGV' fastboot reboot recovery >/dev/null 2>&1
for _ in $(seq 1 90); do
    adb devices 2>/dev/null | grep -qw recovery && break
    sleep 1
done
adb devices 2>/dev/null | grep -qw recovery || { vnotify "恢复模式没有起来，日志取不到。" 3; die "recovery did not come up"; }

say "== 拉日志窗口"
OUT="logs/${TAG}-window.bin"
adb exec-out 'dd if=/dev/block/sda32 bs=4096 skip=58980347 count=8192 2>/dev/null' > "$OUT" || die "read failed"
[ "$(stat -f%z "$OUT")" -eq 33554432 ] || die "window is $(stat -f%z "$OUT") bytes, expected 32 MiB"

say "== 解码"
rm -rf "logs/${TAG}-logs"
python3 UniXNU-sheng/scripts/read-sheng-log.py --decode "$OUT" --out "logs/${TAG}-logs" 2>&1 | tail -3 | sed 's/^/   /'
RUN=$(ls -dt "logs/${TAG}-logs"/muyu-* 2>/dev/null | head -1)
[ -n "$RUN" ] || die "no run decoded"

say "== 探针行"
grep -a "MUYU USB" "$RUN/msgbuf.txt" | sed 's/^/   /' || say "   (没有 MUYU USB)"
say "== artifact: $RUN"
vnotify "第 ${TAG} 轮日志已经收好了。" 1
