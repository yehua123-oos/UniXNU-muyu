#!/bin/bash
# 增强版收日志：在 muyu-collect.sh 的 msgbuf 窗口基础上，额外尝试拉回 17-line 诊断修复产生的
#   frames.trace（fsync 落盘）和 mesa-*.log（Turnip 日志落文件）。
#
# 用在"系统活着、watchdog 没咬、需要人工长按电源键复位"的场景。整个流程在设备回到 fastboot 后自动跑完；
# 唯一的人手动作是按电源键。trace 提取全部容错：userdata 在 recovery 下能否挂载不确定，
# 失败不影响保底的 msgbuf 窗口。
#
# 用法：
#   tools/muyu-collect-diag.sh TAG [timeout_s] &
#   （例如 fix246-diag）；然后长按电源键 10-15 s 进 fastboot。
set -u
W=/Users/diannao/pad7pro-xnu
cd "$W" || exit 1

TAG=${1:?usage: muyu-collect-diag.sh TAG [timeout_s]}
TIMEOUT=${2:-1800}

say() { printf '%s %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
vnotify() { [ -x tools/muyu-say.sh ] && tools/muyu-say.sh -u "${2:-2}" "$1"; }
fbdev() { fastboot devices 2>/dev/null | grep -q .; }

say "== 等设备回到 fastboot（最多 ${TIMEOUT}s，等人按电源键那一段）"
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

# ---- 保底：msgbuf 持久日志窗口（裸块读，不依赖文件系统）----
say "== 拉 msgbuf 日志窗口"
OUT="logs/${TAG}-window.bin"
adb exec-out 'dd if=/dev/block/sda32 bs=4096 skip=58980347 count=8192 2>/dev/null' > "$OUT" || die "read failed"
[ "$(stat -f%z "$OUT")" -eq 33554432 ] || die "window is $(stat -f%z "$OUT") bytes, expected 32 MiB"

say "== 解码 msgbuf"
rm -rf "logs/${TAG}-logs"
python3 UniXNU-sheng/scripts/read-sheng-log.py --decode "$OUT" --out "logs/${TAG}-logs" 2>&1 | tail -3 | sed 's/^/   /'
RUN=$(ls -dt "logs/${TAG}-logs"/muyu-* 2>/dev/null | head -1)
[ -n "$RUN" ] || die "no run decoded"
say "== artifact(msgbuf): $RUN"

# ---- 诊断：frames.trace + mesa-*.log（fsync 落盘，在 userdata 文件系统里）----
DIAG="logs/${TAG}-diag"
mkdir -p "$DIAG"
say "== recovery 下探测 userdata 挂载点"
MOUNTS=$(adb shell 'mount 2>/dev/null | grep -iE "userdata|/data|sda32|apfs" | head -20' 2>/dev/null | tr -d '\r')
[ -n "$MOUNTS" ] && echo "$MOUNTS" | sed 's/^/   /' || say "   (mount 没列出 userdata，尝试常见路径)"

# 尝试直接读已知 iPadOS 路径；recovery 若已挂 userdata 通常能命中。
FRAME_PATHS="/private/var/mobile/Library/Caches/com.apple.backboardd/m2v/frames.trace
/mnt/userdata/private/var/mobile/Library/Caches/com.apple.backboardd/m2v/frames.trace
/data/private/var/mobile/Library/Caches/com.apple.backboardd/m2v/frames.trace"
MESA_DIRS="/private/var/tmp/NativeAdrenoMetal.trace
/mnt/userdata/private/var/tmp/NativeAdrenoMetal.trace
/data/private/var/tmp/NativeAdrenoMetal.trace"

say "== 尝试拉 frames.trace"
GOT_TRACE=0
while IFS= read -r p; do
    [ -z "$p" ] && continue
    sz=$(adb shell "stat -c %s '$p' 2>/dev/null || stat -f %z '$p' 2>/dev/null" 2>/dev/null | tr -d '\r' | head -1)
    case "$sz" in ''|0|*[!0-9]*) continue;; esac
    say "   found $p ($sz bytes)"
    adb exec-out "cat '$p'" > "$DIAG/frames.trace" 2>/dev/null
    [ "$(stat -f%z "$DIAG/frames.trace" 2>/dev/null)" -eq "$sz" ] && { GOT_TRACE=1; break; }
done <<< "$FRAME_PATHS"
[ "$GOT_TRACE" -eq 1 ] || say "   (没拿到 frames.trace：recovery 下 userdata 可能未挂载或路径不同)"

say "== 尝试拉 mesa-*.log"
GOT_MESA=0
while IFS= read -r d; do
    [ -z "$d" ] && continue
    files=$(adb shell "ls -1 '$d'/mesa-*.log 2>/dev/null" 2>/dev/null | tr -d '\r' | grep 'mesa-.*\.log' || true)
    [ -z "$files" ] && continue
    while IFS= read -r f; do
        [ -z "$f" ] && continue
        adb exec-out "cat '$f'" > "$DIAG/$(basename "$f")" 2>/dev/null
        say "   pulled $f"
        GOT_MESA=1
    done <<< "$files"
    [ "$GOT_MESA" -eq 1 ] && break
done <<< "$MESA_DIRS"
[ "$GOT_MESA" -eq 1 ] || say "   (没拿到 mesa-*.log：同上，userdata 挂载是候选卡点)"

say "== 诊断产物目录: $DIAG"
ls -la "$DIAG" 2>/dev/null | sed 's/^/   /'
vnotify "第 ${TAG} 轮日志收好了（msgbuf 已取，trace $([ $GOT_TRACE -eq 1 ] && echo 有 || echo 无)/mesa $([ $GOT_MESA -eq 1 ] && echo 有 || echo 无)）。" 1
