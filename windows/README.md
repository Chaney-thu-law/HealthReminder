# HealthReminder — Windows 版

与 macOS 版功能完全对齐的 Windows 实现（C# / WinForms / .NET 8）：

- 系统托盘常驻（水滴图标，悬停显示饮水进度与当前姿势）
- 喝水 + 护眼 / 站立 / 走动定时提醒
- 八位动物伙伴、暖色调界面、勾选动作才能完成
- 首次运行初始化设置（时间段、升降桌、间隔、饮水目标）
- 推迟 / 跳过、跨日自动过期、睡眠唤醒感知
- 状态存于 `%USERPROFILE%\.health_reminder\`，与 macOS 版文件格式兼容

## 构建

需要 [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0)（Windows 10/11 均可）。

在 PowerShell 中：

```powershell
cd windows
.\build_windows.ps1
```

产物：`publish\HealthReminder.exe`，双击运行（常驻系统托盘）。

## 手动命令

```powershell
# 自测（日程生成 + 姿势边界）
dotnet run --project HealthReminder -- --self-test

# 演示某个提醒弹窗（截图用）
dotnet run --project HealthReminder -- --demo water_eye
dotnet run --project HealthReminder -- --demo stand
dotnet run --project HealthReminder -- --demo end
dotnet run --project HealthReminder -- --demo settings

# 发布
dotnet publish HealthReminder -c Release -r win-x64 --self-contained false -p:PublishSingleFile=true -o publish
```

## 开机自启（可选）

把 `publish\HealthReminder.exe` 的快捷方式放入启动文件夹：

```powershell
$startup = [Environment]::GetFolderPath("Startup")
$shortcutPath = Join-Path $startup "HealthReminder.lnk"
$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut($shortcutPath)
$shortcut.TargetPath = Join-Path $PSScriptRoot "publish\HealthReminder.exe"
$shortcut.Save()
```

## 结构

```
HealthReminder/
  HealthReminder.csproj   # .NET 8 WinForms 项目
  Program.cs              # 全部源码（托盘/弹窗/设置/调度/自测）
build_windows.ps1         # 一键构建脚本
build_windows.sh          # 跨平台编译检查用（可选）
```
