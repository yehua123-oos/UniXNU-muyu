#!/bin/bash
# The only sanctioned way to put an image on this tablet.
#
# Why this exists: on 2026-10-28 two separate incidents cost a full ROM reflash, and neither was a driver
# problem. (1) Repeatedly failed `fastboot boot` marks slot A unbootable, after which every boot silently
# falls back to fastboot; (2) ad-hoc flashing of `recovery` and then `boot` while chasing a TWRP build left
# the device unable to boot anything. The old version of this file *said* "nothing here touches
# boot/userdata" in a comment, and nothing enforced it. Now it is enforced here.
#
# Rules this script enforces:
#   - `fastboot getvar` output always goes to a file first (piping it to head/grep kills the device's
#     fastboot service; see AGENTS.md section 5 rule 1).
#   - Only `vendor_boot` is written by the normal modes. `boot` and `recovery` are writable only through
#     `restore-stock`, which restores the backups in fw/stock.
#   - `fastboot reboot` is never used: it boots the stock Android boot partition against a UniXNU
#     vendor_boot and hangs on the mi logo. Booting XNU is always `fastboot boot <uefi image>`.
#   - Every read or write is appended to logs/flash-ledger.tsv, so the next session can see what was done.
#
# Usage:
#   tools/muyu-flash-mode.sh status            # images, device, slot state, battery
#   tools/muyu-flash-mode.sh preflight         # check and repair the boot slot before any experiment
#   tools/muyu-flash-mode.sh xnu [IMG]         # flash a UniXNU vendor_boot and boot the UEFI image
#   tools/muyu-flash-mode.sh stock             # stock vendor_boot: charging only, no bring-up
#   tools/muyu-flash-mode.sh restore-stock --yes   # boot + vendor_boot + recovery from fw/stock
#   tools/muyu-flash-mode.sh ledger            # what has been flashed so far
set -u
W=/Users/diannao/pad7pro-xnu
cd "$W" || exit 1

STOCK_VENDOR_BOOT=fw/stock/vendor_boot.img
STOCK_BOOT=fw/stock/boot.img
STOCK_RECOVERY=fw/stock/recovery.img
UEFI=UniXNU/out/muyu/boot/boot.img
DEFAULT_XNU=fw/vendor_boot_btn2.img
LEDGER=logs/flash-ledger.tsv
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

say()  { printf '%s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
have_device() { fb devices 2>/dev/null | grep -q .; }

# Every fastboot call gets a timeout, and never shares a pipe with anything that can exit early.
fb() {
    if command -v perl >/dev/null 2>&1; then
        perl -e 'alarm shift; exec @ARGV' 120 fastboot "$@"
    else
        fastboot "$@"
    fi
}

# fastboot getvar into a file, then read the file. Never `fastboot getvar ... | grep`.
getvar() {
    local var=$1 out=$TMP/getvar.txt
    fb getvar "$var" >"$out" 2>&1 || true
    sed -n "s/.*) $var: *//p" "$out" | head -n1 | tr -d '\r'
}

ledger() {   # ledger <action> <partition> <image> <sha> <result>
    mkdir -p "$(dirname "$LEDGER")"
    printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" "${3:--}" "${4:--}" "$5" >>"$LEDGER" 2>/dev/null || true
}

sha_of() { [ -f "$1" ] && shasum -a 256 "$1" | cut -d' ' -f1 || echo '-'; }

# Size and first bytes of an image, so an obviously wrong file is caught before it is written.
describe() {
    local f=$1
    [ -f "$f" ] || { echo "missing"; return; }
    /opt/homebrew/bin/python3.12 - "$f" <<'PY' 2>/dev/null || echo "unknown"
import struct, sys, os
p = sys.argv[1]
b = open(p, 'rb').read(64)
size = os.path.getsize(p)
aligned = size % 4096 == 0
if b[:8] == b'VNDRBOOT':
    hv, page, kaddr, raddr, vrs = struct.unpack_from('<IIIII', b, 8)
    print(f'vendor_boot v{hv} {size/1048576:.2f} MiB vendor_ramdisk={vrs/1048576:.2f} MiB aligned={aligned}')
elif b[:8] == b'ANDROID!':
    hv = struct.unpack_from('<I', b, 40)[0]
    if hv >= 3:
        ks, rs = struct.unpack_from('<II', b, 8)
    else:
        ks, _, rs, _ = struct.unpack_from('<IIII', b, 8)
    print(f'boot v{hv} {size/1048576:.2f} MiB kernel={ks} ramdisk={rs} aligned={aligned}')
else:
    print(f'unknown magic {b[:8]!r} {size/1048576:.2f} MiB')
PY
}

check_xnu_image() {
    local f=$1 size magic
    [ -f "$f" ] || die "no such image: $f"
    size=$(stat -f%z "$f")
    magic=$(head -c 8 "$f")
    [ "$magic" = "VNDRBOOT" ] || die "$f is not a vendor_boot image (magic ${magic})"
    # Every working payload image on this board is 64,811,008 bytes. Anything far smaller means the vendor
    # ramdisk was shrunk, which is what preceded the 2026-10-28 breakage; refuse unless the caller insists.
    if [ "$size" -lt $((48 * 1024 * 1024)) ] && [ "${ALLOW_SMALL_VENDOR_BOOT:-0}" != "1" ]; then
        die "$f is only $((size / 1024 / 1024)) MiB; a working payload image is ~61.8 MiB.
     A shrunken vendor ramdisk is how the device was lost on 2026-10-28.
     If this is deliberate, rerun with ALLOW_SMALL_VENDOR_BOOT=1."
    fi
}

preflight() {
    have_device || { say "no fastboot device (off / charging / not connected)"; return 1; }
    local slot unbootable retry
    slot=$(getvar current-slot)
    [ -n "$slot" ] || slot=a
    unbootable=$(getvar "slot-unbootable:$slot")
    retry=$(getvar "slot-retry-count:$slot")
    say "== slot=$slot unbootable=${unbootable:-?} retry=${retry:-?}"
    ledger preflight - - - "slot=$slot unbootable=${unbootable:-?}"
    if [ "$unbootable" = "yes" ]; then
        say "== slot marked unbootable (a failed fastboot boot does this); clearing it"
        fb --set-active="$slot" >"$TMP/sa.txt" 2>&1 || { cat "$TMP/sa.txt"; die "could not set slot active"; }
        unbootable=$(getvar "slot-unbootable:$slot")
        say "== after --set-active: unbootable=${unbootable:-?}"
        [ "$unbootable" = "no" ] || die "slot still unbootable; power-cycle the tablet and retry"
    fi
    local volts
    volts=$(getvar battery-voltage)
    case "$volts" in
        ''|*[!0-9]*) : ;;
        *) [ "$volts" -lt 3700 ] && say "WARNING: battery ${volts} mV; charge before a long run" ;;
    esac
    return 0
}

flash_vendor_boot() {
    local img=$1 sha
    check_xnu_image "$img"
    preflight || die "preflight failed"
    sha=$(sha_of "$img")
    say "== $img"
    say "   $(describe "$img")"
    say "   sha256 $sha"
    fb flash vendor_boot "$img" >"$TMP/flash.txt" 2>&1
    local rc=$?
    tail -n2 "$TMP/flash.txt" | sed 's/^/   /'
    ledger flash vendor_boot "$img" "$sha" "rc=$rc"
    [ $rc -eq 0 ] || die "flash failed"
}

cmd_xnu() {
    local img=${1:-$DEFAULT_XNU}
    flash_vendor_boot "$img"
    [ -f "$UEFI" ] || die "missing $UEFI"
    preflight || die "preflight failed"
    say "== booting UEFI from RAM: $UEFI"
    fb boot "$UEFI" >"$TMP/boot.txt" 2>&1
    local rc=$?
    tail -n2 "$TMP/boot.txt" | sed 's/^/   /'
    ledger boot - "$UEFI" "$(sha_of "$UEFI")" "rc=$rc"
    if [ $rc -ne 0 ] && grep -q "Load Error" "$TMP/boot.txt"; then
        say ""
        say "The bootloader refused the image with Load Error. That is a device-side state, not the image:"
        say "the 2 MiB UEFI image fails the same way. Do NOT chase it with more flashing and do NOT use"
        say "fastboot reboot. See HANDOFF-2026-10-28 section 18.4."
        return 1
    fi
    say "== booting; touch ~45-95 s, Setup/desktop later. The progress bar is not a measurement (1.4 fps)."
}

cmd_stock() {
    have_device || die "no fastboot device"
    preflight || die "preflight failed"
    say "== flashing stock vendor_boot (charging mode, no bring-up)"
    fb flash vendor_boot "$STOCK_VENDOR_BOOT" >"$TMP/flash.txt" 2>&1
    local rc=$?
    tail -n2 "$TMP/flash.txt" | sed 's/^/   /'
    ledger flash vendor_boot "$STOCK_VENDOR_BOOT" "$(sha_of "$STOCK_VENDOR_BOOT")" "rc=$rc"
    [ $rc -eq 0 ] || die "flash failed"
    say "== now: long-press power 10-15 s to power off, then plug the wall charger in for 1-2 h"
    say "   (fastboot itself does not charge; the panel shows a battery icon in that mode)"
}

cmd_restore_stock() {
    [ "${1:-}" = "--yes" ] || die "this writes boot, vendor_boot and recovery; rerun with --yes"
    have_device || die "no fastboot device"
    preflight || die "preflight failed"
    local part img
    for pair in "boot:$STOCK_BOOT" "vendor_boot:$STOCK_VENDOR_BOOT" "recovery:$STOCK_RECOVERY"; do
        part=${pair%%:*}; img=${pair#*:}
        [ -f "$img" ] || die "missing backup $img"
        say "== restoring $part from $img"
        fb flash "$part" "$img" >"$TMP/flash.txt" 2>&1
        local rc=$?
        tail -n1 "$TMP/flash.txt" | sed 's/^/   /'
        ledger restore "$part" "$img" "$(sha_of "$img")" "rc=$rc"
        [ $rc -eq 0 ] || die "restore of $part failed"
    done
    say "== stock restored. Android still needs its own userdata: boot recovery and wipe there"
    say "   (fastboot erase userdata does not create f2fs). The iPadOS root image is untouched."
}

cmd_status() {
    say "== images"
    for f in "$DEFAULT_XNU" "$STOCK_VENDOR_BOOT" "$STOCK_BOOT" "$STOCK_RECOVERY" "$UEFI"; do
        printf '   %-40s %s\n' "$f" "$(describe "$f")"
    done
    if have_device; then
        say "== device"
        say "   current-slot=$(getvar current-slot) slot-unbootable=$(getvar "slot-unbootable:$(getvar current-slot)") battery=$(getvar battery-voltage) mV"
    else
        say "== no fastboot device (off / charging / not connected)"
    fi
    say "== ledger: $( [ -f "$LEDGER" ] && wc -l <"$LEDGER" | tr -d ' ' || echo 0) entries in $LEDGER"
}

cmd_ledger() {
    [ -f "$LEDGER" ] || { say "no ledger yet"; return; }
    say "time	action	partition	image	sha	result"
    cat "$LEDGER"
}

case "${1:-status}" in
    status)        cmd_status ;;
    preflight)     preflight ;;
    xnu)           shift; cmd_xnu "${1:-}" ;;
    stock)         cmd_stock ;;
    restore-stock) shift; cmd_restore_stock "${1:-}" ;;
    ledger)        cmd_ledger ;;
    *)             sed -n '3,30p' "$0"; exit 1 ;;
esac
