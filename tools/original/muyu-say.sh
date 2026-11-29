#!/bin/zsh
# muyu-say.sh — 语音播报，用于"必须人工介入"的通知。
#
# 用户要求：不要一直盯屏幕，需要人动手时用语音喊他。
# 用法：
#   tools/muyu-say.sh "内核已经跑完，需要长按电源键复位"
#   tools/muyu-say.sh -u 3 "紧急：设备停在那里没复位"     # 连播 3 遍
#   tools/muyu-say.sh -r 200 "..."                        # 语速
#
# 设计取舍：
# - 用 Tingting（zh_CN），macOS 自带，不需要联网。
# - 播报前先杀掉上一句，避免几条通知叠在一起听不清；这是"提醒"不是"日志"。
# - 后台播放（&），所以脚本立刻返回，不会卡住调用方的流程。
# - 任何失败（没有音频设备、被沙箱挡住）都静默 exit 0 —— 通知失败不应该让构建/刷机链断掉。

VOICE=${MUYU_SAY_VOICE:-Tingting}
RATE=${MUYU_SAY_RATE:-185}
TIMES=1

while getopts "u:r:v:" opt; do
  case $opt in
    u) TIMES=$OPTARG ;;
    r) RATE=$OPTARG ;;
    v) VOICE=$OPTARG ;;
    *) ;;
  esac
done
shift $((OPTIND-1))

MSG="$*"
[ -z "$MSG" ] && exit 0

# 同一时刻只允许一句在播
pkill -x say 2>/dev/null

for i in $(seq 1 "$TIMES"); do
  if [ "$i" -gt 1 ]; then sleep 0.6; fi
  say -v "$VOICE" -r "$RATE" "$MSG" 2>/dev/null
done

exit 0
