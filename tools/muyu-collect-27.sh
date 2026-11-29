#!/bin/bash
# 27-line companion to muyu-autoloop-27.sh: collect the log AFTER a human power-cycles.
#
# Use when the 27-line kernel stayed alive but the watchdog did not bite (the tablet hung
# with USB off): muyu-autoloop-27.sh will have told you over voice to power-cycle and then
# run this. It waits for fastboot, restores stock vendor_boot, enters recovery, pulls and
# decodes the 32 MiB UFS log window, then prints the 27-line blocker lines.
#
# Usage:
#   tools/muyu-collect-27.sh TAG [timeout_s] &
#     TAG     a label for this round, e.g. vendorboot-u159
#     timeout how long to wait for fastboot while a human presses power (default 1800 s)
#
# It assumes the device is currently NOT in fastboot (hung, waiting for a power cycle).
# If it is already in fastboot, it proceeds immediately.
set -u
W=/Users/diannao/pad7pro-xnu
cd "$W" || exit 1

TAG=${1:?usage: muyu-collect-27.sh TAG [timeout_s]}
TIMEOUT=${2:-1800}
LOG_WINDOW_SKIP=58980347
LOG_WINDOW_COUNT=8192

say() { printf '%s %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
vnotify() { [ -x tools/muyu-say.sh ] && tools/muyu-say.sh -u "${2:-2}" "$1"; }
fbdev() { fastboot devices 2>/dev/null | grep -q .; }

say "== 等 fastboot 回来（最多 ${TIMEOUT}s；这段是等人按电源键）"
START=$(date +%s)
while :; do
    fbdev && break
    if [ $(( $(date +%s) - START )) -ge "$TIMEOUT" ]; then
        vnotify "等了很久也没等到 fastboot。这轮 27 线日志先放弃。" 2
        die "no fastboot after ${TIMEOUT}s"
    fi
    sleep 5
done
say "== fastboot 回来了（等了 $(( $(date +%s) - START ))s）"

say "== 恢复 stock vendor_boot"
tools/muyu-flash-mode.sh stock 2>&1 | sed -n '/OKAY\|ERROR\|==/p' | sed 's/^/   /'

say "== 进 recovery"
perl -e 'alarm 60; exec @ARGV' fastboot reboot recovery >/dev/null 2>&1
for _ in $(seq 1 90); do
    adb devices 2>/dev/null | grep -qw recovery && break
    sleep 1
done
adb devices 2>/dev/null | grep -qw recovery || { vnotify "恢复模式没起来，日志取不到。" 3; die "recovery did not come up"; }

say "== 拉 32 MiB 日志窗口"
OUT="logs/${TAG}-window.bin"
adb exec-out "dd if=/dev/block/sda32 bs=4096 skip=${LOG_WINDOW_SKIP} count=${LOG_WINDOW_COUNT} 2>/dev/null" > "$OUT" || die "read failed"
[ "$(stat -f%z "$OUT")" -eq 33554432 ] || die "window is $(stat -f%z "$OUT") bytes, expected 32 MiB"
MAGIC=$(head -c 8 "$OUT")
say "   magic: $MAGIC"

say "== 解码"
rm -rf "logs/${TAG}-logs"
python3 UniXNU-sheng/scripts/read-sheng-log.py --decode "$OUT" --out "logs/${TAG}-logs" 2>&1 | tail -5 | sed 's/^/   /'
RUN=$(ls -dt "logs/${TAG}-logs"/muyu-* 2>/dev/null | head -1)
[ -n "$RUN" ] || die "no run decoded"

say "== 27 线卡点关键行"
if [ -f "$RUN/msgbuf.txt" ]; then
    grep -aE 'failed to start|dyld|shared.?cache|slide|disk[0-9]s[0-9]|Data|DoNotUseSEP|mount|sendsig|SIGSEGV|launchd' "$RUN/msgbuf.txt" | tail -40 | sed 's/^/   /' || say "   (none)"
fi
say "== artifact: $RUN"
vnotify "第 ${TAG} 轮 27 线日志已经收好了；面板照片还是要人看。" 1
