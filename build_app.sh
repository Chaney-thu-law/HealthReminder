#!/bin/bash
# build_app.sh — 把健康提醒包装成 macOS .app 放到桌面
# 用法: ./build_app.sh

set -e

APP_NAME="HealthReminder"
APP_DISPLAY_NAME="健康提醒"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# 真实 .app 放在 /Applications（系统级目录，Launch Services 自动注册）
APP_DIR="/Applications/${APP_NAME}.app"
# 桌面建一个 symlink 方便双击
DESKTOP_LINK="$HOME/Desktop/${APP_NAME}.app"

echo "==================================================="
echo "  Building ${APP_DISPLAY_NAME}.app ..."
echo "==================================================="

# 1. 清理旧的
rm -rf "$APP_DIR"

# 3. 创建标准 .app 目录结构
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

# 4. 编译原生 Swift 菜单栏宿主
swiftc "$SCRIPT_DIR/HealthReminder.swift" \
    -o "$APP_DIR/Contents/MacOS/${APP_NAME}" \
    -framework Cocoa

# 5. 写 Info.plist

cat > "$APP_DIR/Contents/Info.plist" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>com.user.${APP_NAME}</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_DISPLAY_NAME}</string>
    <key>CFBundleVersion</key>
    <string>1.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>LSMinimumSystemVersion</key>
    <string>11.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST_EOF

# 6. Ad-hoc 代码签名（防止 Gatekeeper 拦截双击）
echo ""
echo "─── Ad-hoc 签名 ───"
codesign --force --deep --sign - "$APP_DIR" 2>&1 | head -5 || echo "  (codesign 未安装或失败，但一般没事)"

# 7. 注册到 Launch Services（确保 Finder 双击能找到）
echo ""
echo "─── 注册到 Launch Services ───"
LSREG="/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"
"$LSREG" -f "$APP_DIR" 2>&1 | head -3
echo "  ✓ 已注册"

# 8. 在桌面建 symlink（方便用户双击）
if [ -e "$DESKTOP_LINK" ] || [ -L "$DESKTOP_LINK" ]; then
    rm -f "$DESKTOP_LINK"
fi
ln -s "$APP_DIR" "$DESKTOP_LINK"
echo "  ✓ 桌面 symlink: $DESKTOP_LINK → $APP_DIR"

echo ""
echo "✓ Done!"
echo ""
echo "  App 真身: $APP_DIR"
echo "  桌面快捷: $DESKTOP_LINK"
echo ""
echo "─────────────────────────────────────────────────"
echo "  使用方法:"
echo "─────────────────────────────────────────────────"
echo "  直接双击桌面上的 \"健康提醒.app\" 即可"
echo ""
echo "  如果改动了代码，重新构建:"
echo "    ./build_app.sh"
echo "─────────────────────────────────────────────────"