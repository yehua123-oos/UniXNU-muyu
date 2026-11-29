#!/bin/bash
# One unattended round of the 17-line loop.
#
# What it does, in order:
#   1. flash the given vendor_boot and RAM-boot the UEFI (the only two writes this board allows);
#   2. do nothing else and wait: the kernel itself writes "bootloader" into the PMIC SDAM cell and arms the Gunyah watchdog,
#      and the watchdog restarts the tablet into fastboot. No key press, no cable, no host action;
#   3. when fastboot answers again, restore the stock vendor_boot (TWRP cannot start on a payload ramdisk);
#   4. reboot into recovery, pull the persistent log window and decode it;
#   5. print the [reset] lines, which say whether the cell was written and which restart path was taken.
#
# Measured on 2026-11-13 (fix9-fix14): the restart arrives 145-246 s after `fastboot boot`, 6 out of 6 times. The spread is the system's
# own crash timing (AMFI kills launchd at 90-95 s on most boots) plus the hypervisor watchdog's timeout, which did not follow the
# set-time value in ms. Treat the wait as "a few minutes", not as a number.
#
# Usage:
#   tools/muyu-autoloop.sh fw/vendor_boot_gpu_fix14.img [timeout_s]
set -u
W=/Users/diannao/pad7pro-xnu
cd "$W" || exit 1

IMG=${1:?usage: muyu-autoloop.sh IMG [timeout_s]}
TIMEOUT=${2:-420}
UEFI=${MUYU_UEFI:-fw/boot-17line-043f7120.img}
TAG=$(basename "$IMG" .img)

say() { printf '%s %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# fastboot must never be piped into something that can exit early (AGENTS.md section 5 rule 1).
fbdev() { fastboot devices 2>/dev/null | grep -q .; }

say "== round $TAG"
say "== flash + boot"
MUYU_UEFI="$UEFI" tools/muyu-flash-mode.sh xnu "$IMG" 2>&1 | sed 's/^/   /' || die "flash/boot refused"
BOOTED=$(date +%s)

say "== waiting for the kernel's own restart into fastboot (max ${TIMEOUT}s, no host action)"
while :; do
    if fbdev; then
        EL=$(( $(date +%s) - BOOTED ))
        say "== back in fastboot after ${EL}s, unattended"
        break
    fi
    if [ $(( $(date +%s) - BOOTED )) -ge "$TIMEOUT" ]; then
        die "no restart after ${TIMEOUT}s: the watchdog did not bite. The tablet is hung; hold power 10-15 s and rerun."
    fi
    sleep 5
done

# The payload replaced the vendor ramdisk, so recovery cannot start until the stock one is back. This is also what restores charging.
say "== restore stock vendor_boot"
tools/muyu-flash-mode.sh stock 2>&1 | sed -n '/OKAY\|ERROR/p' | sed 's/^/   /'

say "== reboot into recovery"
perl -e 'alarm 60; exec @ARGV' fastboot reboot recovery >/dev/null 2>&1
for _ in $(seq 1 90); do
    adb devices 2>/dev/null | grep -qw recovery && break
    sleep 1
done
adb devices 2>/dev/null | grep -qw recovery || die "recovery did not come up"

say "== pull the log window"
OUT="logs/${TAG}-window.bin"
adb exec-out 'dd if=/dev/block/sda32 bs=4096 skip=58980347 count=8192 2>/dev/null' > "$OUT" || die "read failed"
[ "$(stat -f%z "$OUT")" -eq 33554432 ] || die "window is $(stat -f%z "$OUT") bytes, expected 32 MiB (userdata layout changed?)"

say "== decode"
python3 UniXNU-sheng/scripts/read-sheng-log.py --decode "$OUT" --out "logs/${TAG}-logs" 2>&1 | sed 's/^/   /'
RUN=$(ls -dt "logs/${TAG}-logs"/muyu-* 2>/dev/null | head -1)
[ -n "$RUN" ] || die "no run decoded (empty window?)"

say "== reset lines"
grep -n "\[reset\]" "$RUN/msgbuf.txt" | sed 's/^/   /' || say "   (none: the cell write and the probe never ran)"
say "== artifact: $RUN"
