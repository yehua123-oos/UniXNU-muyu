#!/bin/bash
# Stock-recovery reconnaissance for the missing Novatek NT36532E firmware.
#
# The touch part answers its id from ROM and nothing else (TOUCH-PORT §27), so the host has to
# download a firmware image. The stock module `nt36532_touch.ko` lives in the dynamic partition
# `vendor_dlkm`, which SELinux hides from adb shell in Android; stock *recovery* has an
# unauthenticated adbd (HANDOFF-2026-10-25-TOUCH3 §6.1), so the only question this script asks is
# whether any path in there is readable as uid 2000 - a firmware file under /vendor/firmware, a
# copy under /system_dlkm, or the raw partition itself.
#
# Read-only: nothing is written to the device. It does replace vendor_boot with the stock one, so
# reflash fw/vendor_boot_patched.img afterwards (the last echo says so).
#
# The device has to be in fastboot first: long-press power 10-15 s, then volume-down + power.
set -u
W=/Users/diannao/pad7pro-xnu
OUT=$W/logs/2026-10-25-touch/recovery-recon
mkdir -p "$OUT"
cd "$W" || exit 1

say() { printf '%s\n' "$*" | tee -a "$OUT/session.log"; }
run() {   # run <name> <shell command>
    say "== $1"
    adb shell "$2" >"$OUT/$1.txt" 2>&1
    sed -n '1,40p' "$OUT/$1.txt" | sed 's/^/   /'
}

fastboot devices | tee -a "$OUT/session.log"
say "== flash stock vendor_boot"
fastboot flash vendor_boot fw/stock/vendor_boot.img 2>&1 | tail -3 | tee -a "$OUT/session.log"
say "== boot stock boot.img (lands in recovery; adbd needs no authorization)"
fastboot boot fw/stock/boot.img 2>&1 | tail -2 | tee -a "$OUT/session.log"
adb wait-for-device || exit 1
for i in $(seq 1 60); do [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" != "" ] && break; sleep 2; done
sleep 5

run props        'getprop | grep -E "ro.boot|ro.product.device|ro.build.type" | sort'
run enforce      'getenforce; id; cat /proc/cmdline'
run mounts       'mount | grep -Ei "vendor|dlkm|system|super|mapper"'
run vendor-ls    'ls -la /vendor/ 2>&1 | head -40'
run fw-dirs      'ls -la /vendor/firmware /vendor/firmware_mnt /vendor/firmware_mnt/image 2>&1 | head -60'
run dlkm-dirs    'ls -la /vendor_dlkm /vendor_dlkm/lib/modules /system_dlkm/lib/modules 2>&1 | head -40'
run nt36-files   'for d in /vendor /vendor_dlkm /system_dlkm /odm /system; do find $d -xdev -iname "*nt36*" -o -iname "*novatek*" -o -iname "*xiaomi_touch*" 2>/dev/null; done | head -40'
run block-list   'ls -la /dev/block/by-name/ 2>&1 | head -50'
run mapper       'ls -la /dev/block/mapper 2>&1 | head -40'
run dm-lines     'cat /proc/partitions 2>&1 | head -60'
run kmsg-touch   'dmesg | grep -iE "novatek|nt36|nvt" | tail -40'
# The three read attempts that decide whether recovery is a usable firmware channel.
say "== read tests"
adb shell 'dd if=/vendor_dlkm/lib/modules/nt36532_touch.ko of=/dev/null bs=4096 count=1 2>&1' | tee "$OUT/read-ko.txt"
adb shell 'dd if=/dev/block/by-name/vendor_dlkm of=/dev/null bs=4096 count=1 2>&1' | tee "$OUT/read-by-name.txt"
adb shell 'dd if=/dev/block/mapper/vendor_dlkm of=/dev/null bs=4096 count=1 2>&1' | tee "$OUT/read-mapper.txt"
say "== read tests done (avc denials are the answer: permissive=1 means the data is reachable)"
adb shell 'dmesg | grep -i avc | tail -20' | tee -a "$OUT/session.log"
say "== done; reflash the patched image before the next XNU boot:"
say "   fastboot flash vendor_boot fw/vendor_boot_patched.img && fastboot boot UniXNU/out/muyu/boot/boot.img"
