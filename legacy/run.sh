#!/bin/bash
# 健康提醒助手 — 启动脚本（菜单栏模式）
# 用法: ./run.sh         启动菜单栏
#       ./run.sh popup   单独弹一个测试弹窗

cd "$(dirname "$0")"

if [ "$1" = "popup" ]; then
    # 单独运行弹窗（用于调试）
    exec python3 popup.py --test "$@"
elif [ "$1" = "popup-end" ]; then
    exec python3 popup.py --test-end
else
    exec python3 health_reminder.py
fi