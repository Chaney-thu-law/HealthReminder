# build_windows.ps1 — 在 Windows 上构建并发布 HealthReminder
# 用法：在 PowerShell 中执行  .\build_windows.ps1
# 需要 .NET 8 SDK：https://dotnet.microsoft.com/download/dotnet/8.0

$ErrorActionPreference = "Stop"
$ProjectDir = Join-Path $PSScriptRoot "HealthReminder"

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    Write-Host "未找到 dotnet SDK，请先安装 .NET 8 SDK：" -ForegroundColor Yellow
    Write-Host "  https://dotnet.microsoft.com/download/dotnet/8.0"
    exit 1
}

# 自测
Write-Host "─── 运行自测 ───" -ForegroundColor Cyan
dotnet run --project $ProjectDir -- --self-test
if ($LASTEXITCODE -ne 0) { Write-Host "自测失败" -ForegroundColor Red; exit 1 }

# 发布单目录应用（依赖框架，体积小；如需免安装运行时改 --self-contained true）
Write-Host "─── 发布 ───" -ForegroundColor Cyan
dotnet publish $ProjectDir -c Release -r win-x64 --self-contained false -p:PublishSingleFile=true -o (Join-Path $PSScriptRoot "publish")

Write-Host ""
Write-Host "✓ 完成！程序位于: publish\HealthReminder.exe" -ForegroundColor Green
Write-Host "  双击即可运行（常驻系统托盘）"
Write-Host "  若需免安装 .NET 运行时的独立版本："
Write-Host "  dotnet publish $ProjectDir -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -o publish"
