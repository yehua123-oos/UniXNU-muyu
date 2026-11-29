#!/bin/bash
# Read whatever charge state this tablet exposes, in each mode it can be in.
#
# Why: on this board fastboot does not charge (measured 2026-10-26), so the only modes that do are
# power-off charging and Android/recovery. This script only reads - no flash, no boot, nothing written.
#
#   tools/muyu-power-check.sh
#
# Modes:
#   fastboot  -> fastboot getvar battery-soc / battery-voltage / charger-status if the ABL exports them
#   recovery  -> adb shell cat /sys/class/power_supply/battery/{capacity,voltage_now,status}
#   Android   -> same sysfs paths
#   off       -> nothing to read; the panel shows a battery icon while it charges
set -u
W=/Users/diannao/pad7pro-xnu
cd "$W" || exit 1

say() { printf '%s\n' "$*"; }

fb=$(command -v fastboot)
ad=$(command -v adb)

say "== usb devices macOS can see:"
ioreg -p IOUSB -w0 2>/dev/null | sed -n '2,30p' | grep -v "Root" | sed 's/^/   /' || true

if [ -n "$fb" ]; then
    # getvar blocks forever when no device is in fastboot, so probe with a timeout.
    if command -v perl >/dev/null 2>&1; then
        dev=$(perl -e 'alarm 6; exec @ARGV' fastboot devices 2>/dev/null | head -1)
    else
        dev=$(fastboot devices 2>/dev/null | head -1)
    fi
    if [ -n "${dev:-}" ]; then
        say "== fastboot device: $dev"
        for var in battery-soc battery-soc-ok battery-voltage charger-status slot-count; do
            out=$( (perl -e 'alarm 5; exec @ARGV' fastboot getvar "$var" 2>&1 || true) | grep -m1 "$var" || true)
            [ -n "$out" ] && say "   $out"
        done
    else
        say "== fastboot: no device (fastboot does not charge on this board anyway)"
    fi
fi

if [ -n "$ad" ]; then
    if command -v perl >/dev/null 2>&1; then
        adev=$(perl -e 'alarm 6; exec @ARGV' adb devices 2>/dev/null | sed -n '2p')
    else
        adev=$(adb devices 2>/dev/null | sed -n '2p')
    fi
    if printf '%s' "${adev:-}" | grep -q "device\|recovery"; then
        say "== adb device: $adev"
        for f in capacity voltage_now status health; do
            v=$( (perl -e 'alarm 6; exec @ARGV' adb shell "cat /sys/class/power_supply/battery/$f 2>/dev/null" 2>/dev/null) | tr -d '\r')
            [ -n "${v:-}" ] && say "   battery/$f = $v"
        done
    else
        say "== adb: no device"
    fi
fi

say ""
say "reminder: the only reliably charging modes here are power-off (panel shows a battery icon) and"
say "Android/recovery. Aim for 30%+ before a bring-up boot."
