#!/bin/bash
# Boot determinism census for the muyu XNU port.
#
# The open question from 2026-11-02/03: after the ADT was put back into upstream's shape
# (`fw/vendor_boot_nofs1.img`, no /filesystems node) one boot reached the iPadOS desktop. Does it do that
# every time, or was the *old* "2 of 4 boots never reach userland" still hiding something? The criterion is
# the original one: boot N times, count how many reach the desktop.
#
# Why a separate script instead of just `muyu-flash-mode.sh xnu`: the vendor_boot does not change during the
# census, so re-flashing 62 MiB before every attempt adds a variable (and minutes) and can wedge fastboot.
# The image is written once, then each attempt is only `fastboot boot <UEFI>`.
#
# Run records go to logs/boot-census.tsv, one row per attempt, so the count survives this session.
# The verdict itself is human: the host cannot see the panel, and USB enumeration on this Mac does not
# report the tablet (`system_profiler SPUSBDataType` is empty even in recovery), so there is no honest
# automatic "desktop reached" signal. What this script removes is the typing, not the looking.
#
# Usage:
#   tools/muyu-boot-census.sh status                  # tally + last rows + device state
#   tools/muyu-boot-census.sh start                   # boot once (device must be in fastboot), log "pending"
#   tools/muyu-boot-census.sh start --from-recovery   # first attempt: adb reboot bootloader, then boot
#   tools/muyu-boot-census.sh verdict ok|fail [note]  # settle the pending attempt
#   tools/muyu-boot-census.sh battery                 # percent/voltage while sitting in recovery
#   tools/muyu-boot-census.sh coldready               # is the battery high enough to start the census?
#
# The cold-boot loop, in full (one power-button round per attempt):
#   1. Tablet off. Hold power+volume-down until the fastboot screen appears.
#   2. tools/muyu-boot-census.sh start
#   3. Watch the panel: does it reach the lock screen / desktop? Note roughly how long.
#   4. tools/muyu-boot-census.sh verdict ok|fail "<seconds>"
#   5. Long-press power 10-15 s to power off; repeat from 1.
#
# `start` prefers the pending row being settled first: if you start twice without a verdict it keeps the
# first attempt as "unobserved" instead of silently dropping it.
set -u
W=/Users/diannao/pad7pro-xnu
cd "$W" || exit 1

UEFI=UniXNU/out/muyu/boot/boot.img
VENDOR_BOOT=fw/vendor_boot_nofs1.img
CENSUS=logs/boot-census.tsv
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# A 3.70 V reading is the "charge me" line this board uses; below it a boot that dies mid-way costs an hour.
MIN_MV_FOR_CENSUS=${MUYU_MIN_MV:-3800}

say()  { printf '%s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

fb() {
    if command -v perl >/dev/null 2>&1; then
        perl -e 'alarm shift; exec @ARGV' "${MUYU_FB_TIMEOUT:-120}" fastboot "$@"
    else
        fastboot "$@"
    fi
}
have_fb() { fb devices 2>/dev/null | grep -q .; }
adb_state() { adb devices 2>/dev/null | sed -n '2,${/^$/d;p}' | awk '{print $2}' | head -n1; }
sha_of() { [ -f "$1" ] && shasum -a 256 "$1" | cut -d' ' -f1 || echo '-'; }
now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

# fastboot getvar output goes to a file first; piping it has killed the device's fastboot service before.
getvar() {
    local var=$1 out=$TMP/getvar.txt
    fb getvar "$var" >"$out" 2>&1 || true
    sed -n "s/.*$var: *//p" "$out" | head -n1 | tr -d '\r'
}
battery_mv() { local v; v=$(getvar battery-voltage); case "$v" in ''|*[!0-9]*) echo '-';; *) echo "$v";; esac; }

row_new() {   # row_new <mode> <battery_mV> <boot_rc> <verdict> <note>
    mkdir -p "$(dirname "$CENSUS")"
    local attempt=1
    [ -f "$CENSUS" ] && attempt=$(( $(awk 'END{print NR}' "$CENSUS") + 1 ))
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$attempt" "$(now)" "$1" "$(sha_of "$VENDOR_BOOT")" "$2" "$3" "$4" "$5" >>"$CENSUS"
    say "$attempt"
}
pending_attempt() {   # id of the last row if it is still unresolved
    [ -f "$CENSUS" ] || return 1
    awk -F'\t' '$7=="pending"{id=$1} END{if(id)print id}' "$CENSUS"
}
settle_row() {   # settle_row <id> <verdict> <note>
    local id=$1 verdict=$2 note=${3:-} tmp="$TMP/census.awk"
    [ -f "$CENSUS" ] || die "no census rows yet"
    awk -F'\t' -v OFS='\t' -v id="$id" -v v="$verdict" -v n="$note" '
        $1==id { $7=v; if (n!="") $8=n } { print }' "$CENSUS" >"$tmp" && mv "$tmp" "$CENSUS"
}

cmd_status() {
    if [ -f "$CENSUS" ]; then
        say "== census ($CENSUS)"
        awk -F'\t' '
            NR>1 || 1 {
                if ($7=="ok") ok++; else if ($7=="fail") fail++; else if ($7=="pending") pend++; else unobs++
                if ($7=="ok" && $8!="" && $8 ~ /^[0-9]+$/ && (best==0 || $8<best)) best=$8
            }
            END {
                printf "   attempts=%d  ok=%d  fail=%d  pending=%s  unobserved=%d\n", ok+fail+pend+unobs, ok, fail, pend+0, unobs+0
                if (best) printf "   fastest successful attempt: %d s\n", best
            }' "$CENSUS"
        say "== last rows"
        { head -n1 "$CENSUS"; tail -n 6 "$CENSUS"; } | awk -F'\t' '{printf "   %-3s %-20s %-6s %-9s %-6s %-10s %s\n", $1, $2, $3, $4, $6, $7, $8}'
    else
        say "== no census yet ($CENSUS)"
    fi
    if have_fb; then
        say "== device: fastboot (slot=$(getvar current-slot) battery=$(battery_mv) mV)"
    else
        local st; st=$(adb_state)
        case "$st" in
            recovery) say "== device: android recovery via adb (charging). `start --from-recovery` reboots to fastboot" ;;
            device)   say "== device: android (adb)" ;;
            '')       say "== device: not visible (off / charging / not connected)" ;;
            *)        say "== device: adb state $st" ;;
        esac
    fi
}

cmd_start() {
    local mode=cold want=fastboot note=''
    while [ $# -gt 0 ]; do
        case "$1" in
            --cold) mode=cold ;;
            --warm) mode=warm; want=fastboot ;;
            --from-recovery) want=recovery ;;
            --note) shift; note=${1:-} ;;
            *) die "unknown option $1" ;;
        esac
        shift
    done

    local prev; prev=$(pending_attempt || true)
    if [ -n "${prev:-}" ]; then
        say "!! attempt $prev is still pending (no verdict). Remember: was it a desktop? Settle it with:"
        say "   tools/muyu-boot-census.sh verdict ok|fail <note>"
        return 1
    fi

    [ -f "$UEFI" ] || die "missing $UEFI"
    [ -f "$VENDOR_BOOT" ] || die "missing $VENDOR_BOOT"

    if [ "$want" = recovery ]; then
        [ "$(adb_state)" = recovery ] || die "no device in android recovery (adb), so --from-recovery does not apply"
        say "== rebooting from recovery to the bootloader (warm: the ABL is re-entered, not power-cycled)"
        adb reboot bootloader >/dev/null 2>&1 || die "adb reboot bootloader failed"
        mode=warm
        local i
        for i in $(seq 1 40); do have_fb && break; sleep 1; done
        have_fb || die "device did not show up in fastboot; power-cycle it into fastboot by hand"
    fi

    have_fb || die "no fastboot device. Power off (long-press power 10-15 s), then power+volume-down into fastboot."
    local mv; mv=$(battery_mv)
    case "$mv" in
        ''|*[!0-9]*) : ;;
        *) [ "$mv" -lt "$MIN_MV_FOR_CENSUS" ] && say "!! battery ${mv} mV is below ${MIN_MV_FOR_CENSUS} mV; a boot that dies early wastes the round (set MUYU_MIN_MV to override)" ;;
    esac

    # A failed fastboot boot marks the slot unbootable; the next `fastboot boot` then behaves differently.
    # Clearing it is what the flash script's preflight does, and it is cheap.
    local slot unbootable
    slot=$(getvar current-slot); [ -n "$slot" ] || slot=a
    unbootable=$(getvar "slot-unbootable:$slot")
    if [ "$unbootable" = "yes" ]; then
        say "== slot $slot is marked unbootable; clearing with --set-active"
        fb --set-active="$slot" >"$TMP/sa.txt" 2>&1 || { cat "$TMP/sa.txt"; die "could not set slot active"; }
    fi

    say "== booting UEFI from RAM: $UEFI"
    say "   vendor_boot in flash: $VENDOR_BOOT ($(sha_of "$VENDOR_BOOT"))"
    fb boot "$UEFI" >"$TMP/boot.txt" 2>&1
    local rc=$?
    tail -n2 "$TMP/boot.txt" | sed 's/^/   /'
    if [ $rc -ne 0 ] && grep -q "Load Error" "$TMP/boot.txt"; then
        say ""
        say "The bootloader refused the image with Load Error. That is device state, not the image; do not"
        say "chase it with more flashing and do not use 'fastboot reboot'. See HANDOFF-2026-10-28 18.4."
        return 1
    fi
    local id; id=$(row_new "$mode" "$mv" "$rc" pending "$note")
    say ""
    say "== attempt $id accepted (mode=$mode, battery=${mv} mV) — watch the panel"
    say "   expected: UEFI logo -> XNU progress bar -> touch comes up -> lock screen / desktop"
    say "   then record: tools/muyu-boot-census.sh verdict ok|fail \"<seconds to desktop>\""
    [ $rc -eq 0 ] || say "   (fastboot returned $rc; that alone is not the boot verdict)"
}

cmd_verdict() {
    local verdict=${1:-} note=${2:-} id
    case "$verdict" in
        ok|fail) : ;;
        *) die "usage: verdict ok|fail [note]   (note is free text; put the time-to-desktop in it)" ;;
    esac
    id=$(pending_attempt || true)
    [ -n "${id:-}" ] || die "no pending attempt to settle"
    settle_row "$id" "$verdict" "$note"
    say "== attempt $id -> $verdict${note:+ ($note)}"
    [ -f "$CENSUS" ] && awk -F'\t' '$1=="'"$id"'"' "$CENSUS" | awk -F'\t' '{printf "   %s\t%s\t%s\t%s\n", $1, $6, $7, $8}'
}

cmd_battery() {
    local st; st=$(adb_state)
    if [ "$st" = recovery ] || [ "$st" = device ]; then
        adb shell 'for f in /sys/class/power_supply/battery/capacity /sys/class/power_supply/battery/voltage_now /sys/class/power_supply/battery/status; do printf "%s " "$(cat $f 2>/dev/null)"; done; echo' 2>/dev/null |
            awk '{printf "   capacity=%s%%  voltage=%d mV  status=%s\n", $1, $2/1000, $3}'
    elif have_fb; then
        say "   fastboot battery-voltage=$(battery_mv) mV"
    else
        die "device not visible over adb or fastboot"
    fi
}

cmd_coldready() {
    local st mv pct
    st=$(adb_state)
    if [ "$st" = recovery ] || [ "$st" = device ]; then
        read -r pct mv < <(adb shell 'echo $(cat /sys/class/power_supply/battery/capacity) $(cat /sys/class/power_supply/battery/voltage_now)' 2>/dev/null | tr -d '\r')
        mv=$(( ${mv:-0} / 1000 ))
    elif have_fb; then
        mv=$(battery_mv); pct='-'
    else
        die "device not visible over adb or fastboot"
    fi
    say "   capacity=${pct}%  voltage=${mv} mV  threshold=${MIN_MV_FOR_CENSUS} mV"
    if [ "$mv" -ge "$MIN_MV_FOR_CENSUS" ]; then
        say "   READY: start the census (power+volume-down into fastboot, then \`start\`)"
        return 0
    fi
    say "   NOT READY: keep charging in recovery (quick charge is ~1%/min; 3800 mV is roughly 40%)"
    return 1
}

case "${1:-status}" in
    status)    cmd_status ;;
    start)     shift; cmd_start "$@" ;;
    verdict)   shift; cmd_verdict "${1:-}" "${2:-}" ;;
    battery)   cmd_battery ;;
    coldready) cmd_coldready ;;
    *)         sed -n '4,30p' "$0"; exit 1 ;;
esac
