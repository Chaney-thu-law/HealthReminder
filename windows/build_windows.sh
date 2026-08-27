#!/bin/bash
# build_windows.sh — 在 Windows 上构建 HealthReminder
# Windows 用户请在 PowerShell 中运行对应的 build_windows.ps1
# 本脚本仅在配置了 dotnet 的跨平台环境做编译检查时使用

set -e
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT="$SCRIPT_DIR/HealthReminder"

if ! command -v dotnet >/dev/null 2>&1; then
    echo "未找到 dotnet SDK。请先安装 .NET 8 SDK："
    echo "  https://dotnet.microsoft.com/download/dotnet/8.0"
    exit 1
fi

dotnet build "$PROJECT/HealthReminder.csproj" -c Release
echo "编译成功。在 Windows 上运行发布："
echo "  dotnet publish $PROJECT/HealthReminder.csproj -c Release -r win-x64 --self-contained false -o publish"
