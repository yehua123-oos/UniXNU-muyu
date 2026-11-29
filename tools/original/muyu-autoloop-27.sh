#!/bin/bash
# One unattended round of the 27-line (iPadOS 27 / 24A446) loop.
#
# Built from the 17-line muyu-autoloop.sh, with the 27-line differences that matter:
#   - UEFI is the 27-line image (UniXNU/out/muyu/boot/boot.img, 2026-11-05, 96 MiB
#     fragment chain), NOT the 17-line boot-17line-043f7120.img. Override with MUYU_UEFI.
#   - vendor_boot is the 100 MiB fw/vendor_boot_27-uNNN.img, not the 64/77 MiB 17-line one.
#   - the device's PRIMARY output is the PANEL (docs/SCREEN-ONLY.md): USB CDC and Linux
#     ramoops were abandoned. A human must photograph the panel. BUT the UFS log window
#     (sheng-log=1 -> package/BootLog.c -> last 32 MiB of userdata) is still live and is
#     pulled here as a secondary, machine-readable channel. Verified 2026-11-17: recovery
#     dd at sda32 skip=58980347 yields a valid SHLOG001 header and decodes.
#
# What it does, in order (no hands on the tablet):
#   1. if the device is in adb/recovery, switch it to fastboot (the one step you cannot skip);
#   2. [preflight gate] check kernel.json loadable unless --skip-loadable-check; u159 was
#      false (missing IOHIDFamily) and must not be re-flashed blindly;
#   3. flash the given vendor_boot and RAM-boot the 27-line UEFI;
#   4. wait for the tablet to leave fastboot (XNU takes over), then wait for the kernel's
#      own watchdog to restart it back into fastboot; if it does not bite by TIMEOUT,
#      say out loud that a human must power-cycle and wait in muyu-collect-27.sh;
#   5. restore stock vendor_boot (TWRP cannot start on a payload ramdisk; this also restores charging);
#   6. reboot to recovery, pull the 32 MiB log window, decode it;
#   7. print the run summary and the key launchd/dyld/Data-mount lines; say "round done".
#
# Usage:
#   tools/muyu-autoloop-27.sh fw/vendor_boot_27-uNNN.img [timeout_s]
#   MUYU_UEFI=/path/to/uefi.img tools/muyu-autoloop-27.sh ...   # override UEFI
#   MUYU_SKIP_LOADABLE=1 tools/muyu-autoloop-27.sh ...          # skip the loadable gate
#
# Measured restart timing on the 17 line (fix9-fix14): 145-246 s, 6/6. The 27 line uses the
# same watchdog mechanism; treat the wait as "a few minutes", not a fixed number.
set -u
W=/Users/diannao/pad7pro-xnu
cd "$W" || exit 1

IMG=${1:?usage: muyu-autoloop-27.sh IMG [timeout_s]}
TIMEOUT=${2:-480}
UEFI=${MUYU_UEFI:-UniXNU/out/muyu/boot/boot.img}
TAG=$(basename "$IMG" .img)
LOG_WINDOW_SKIP=58980347
LOG_WINDOW_COUNT=8192          # 8192 * 4096 = 32 MiB

say() { printf '%s %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
vnotify() { [ -x tools/muyu-say.sh ] && tools/muyu-say.sh -u "${2:-2}" "$1"; }
fbdev() { fastboot devices 2>/dev/null | grep -q .; }
adbdev() { adb devices 2>/dev/null | grep -qw 'recovery\|device'; }

# --- preflight: the image must exist and (unless overridden) be loadable -----------------
[ -f "$IMG" ] || die "vendor_boot image not found: $IMG"
[ -f "$UEFI" ] || die "27-line UEFI image not found: $UEFI (set MUYU_UEFI?)"

if [ "${MUYU_SKIP_LOADABLE:-0}" != "1" ]; then
    say "== checking kernel loadable gate"
    PAYLOAD_JSON=UniXNU/out/muyu/payload/payload.json
    if [ -f "$PAYLOAD_JSON" ]; then
        LOADABLE=$(python3 -c "import json;print(json.load(open('$PAYLOAD_JSON')).get('loadable','?'))" 2>/dev/null || echo '?')
        case "$LOADABLE" in
            True|true|1) say "   loadable=$LOADABLE (ok)" ;;
            *) vnotify "27线内核 loadable 检查没通过（$LOADABLE）。u159 曾因缺 IOHIDFamily 为 false，请确认后再刷。" 3
               die "kernel loadable=$LOADABLE (refusing to flash; set MUYU_SKIP_LOADABLE=1 to override)" ;;
        esac
    else
        say "   no $PAYLOAD_JSON: cannot check loadable (u159 was false) - continuing with a warning"
    fi
fi

# --- step 1: get to fastboot -------------------------------------------------------------
if ! fbdev; then
    if adbdev; then
        say "== device is in adb (recovery), switching to fastboot"
        adb reboot bootloader >/dev/null 2>&1
        for _ in $(seq 1 60); do fbdev && break; sleep 1; done
    fi
fi
fbdev || { vnotify "找不到设备的 fastboot。请检查数据线，或者长按电源键重新开机。" 3; die "no fastboot device: connect the cable or power-cycle, then rerun"; }

# --- step 3: flash + boot ----------------------------------------------------------------
say "== round $TAG (27 line)"
say "== flash vendor_boot + boot 27-line UEFI"
MUYU_UEFI="$UEFI" tools/muyu-flash-mode.sh xnu "$IMG" 2>&1 | sed 's/^/   /' || die "flash/boot refused"
BOOTED=$(date +%s)

# `fastboot boot` returns while the tablet is still enumerated in fastboot; wait for it to
# leave first, or we would read the pre-boot state and cut the round short.
say "== waiting for the tablet to leave fastboot (XNU takes over)"
LEFT=0
for _ in $(seq 1 40); do
    if ! fbdev; then LEFT=1; break; fi
    sleep 1
done
if [ "$LEFT" -eq 0 ]; then
    vnotify "这一轮 27 线镜像没有起来，设备还停在 fastboot。需要你看一下。" 3
    die "the tablet never left fastboot: the payload did not start (check UEFI and slot)"
fi

# --- step 4: wait for the kernel's own watchdog restart ----------------------------------
say "== watching the PANEL now: photograph the screen (panel is the primary channel)"
say "== waiting for the kernel watchdog to restart into fastboot (max ${TIMEOUT}s)"
while :; do
    if fbdev; then
        EL=$(( $(date +%s) - BOOTED ))
        say "== back in fastboot after ${EL}s"
        break
    fi
    if [ $(( $(date +%s) - BOOTED )) -ge "$TIMEOUT" ]; then
        vnotify "第 ${TAG} 轮 ${TIMEOUT}s 没自动复位。请按电源键进 fastboot，然后跑 muyu-collect-27.sh ${TAG}。" 3
        die "no restart after ${TIMEOUT}s: watchdog did not bite. Power-cycle, then run tools/muyu-collect-27.sh $TAG"
    fi
    sleep 5
done

# --- step 5: restore stock vendor_boot ----------------------------------------------------
say "== restore stock vendor_boot"
tools/muyu-flash-mode.sh stock 2>&1 | sed -n '/OKAY\|ERROR\|==/p' | sed 's/^/   /'

# --- step 6: recovery + pull + decode -----------------------------------------------------
say "== reboot into recovery"
perl -e 'alarm 60; exec @ARGV' fastboot reboot recovery >/dev/null 2>&1
for _ in $(seq 1 90); do
    adb devices 2>/dev/null | grep -qw recovery && break
    sleep 1
done
adb devices 2>/dev/null | grep -qw recovery || { vnotify "恢复模式没起来，日志取不到。请手动开机。" 3; die "recovery did not come up"; }

say "== pull the 32 MiB log window (secondary channel; panel photos are primary)"
OUT="logs/${TAG}-window.bin"
adb exec-out "dd if=/dev/block/sda32 bs=4096 skip=${LOG_WINDOW_SKIP} count=${LOG_WINDOW_COUNT} 2>/dev/null" > "$OUT" || die "read failed"
[ "$(stat -f%z "$OUT")" -eq 33554432 ] || die "window is $(stat -f%z "$OUT") bytes, expected 32 MiB (userdata layout changed?)"
MAGIC=$(head -c 8 "$OUT")
[ "$MAGIC" = "SHLOG001" ] || say "   WARNING: unexpected window magic '$MAGIC' - log may be stale/empty"

say "== decode"
rm -rf "logs/${TAG}-logs"
python3 UniXNU-sheng/scripts/read-sheng-log.py --decode "$OUT" --out "logs/${TAG}-logs" 2>&1 | sed 's/^/   /'
RUN=$(ls -dt "logs/${TAG}-logs"/muyu-* 2>/dev/null | head -1)
[ -n "$RUN" ] || die "no run decoded (empty window?)"

# --- step 7: summary lines for the 27-line blocker (dyld / launchd / Data mount) ----------
say "== key lines (dyld / launchd / Data mount / failed job)"
if [ -f "$RUN/msgbuf.txt" ]; then
    grep -aE 'failed to start|dyld|shared.?cache|slide|disk[0-9]s[0-9]|Data|DoNotUseSEP|mount|sendsig|SIGSEGV|launchd' "$RUN/msgbuf.txt" | tail -40 | sed 's/^/   /' || say "   (none)"
fi
say "== artifact: $RUN"
vnotify "第 ${TAG} 轮 27 线跑完了，日志已经取到；面板照片还是要人看。" 1
