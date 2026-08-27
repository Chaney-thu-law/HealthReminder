# 🐨 健康提醒 HealthReminder

一款为久坐办公者设计的健康提醒应用，支持 **macOS** 与 **Windows** 双平台。主打三件事：

- 💧 **喝水提醒** —— 定时提醒喝水，菜单栏/托盘实时显示今日饮水进度
- 👀 **护眼提醒** —— 20-20-20 法则，定时让眼睛休息
- 🧍 **站立 / 走动提醒** —— 久坐后提醒站立或走动，支持有无升降桌两种模式

特别适合颈椎、腰椎不适，或高度近视需要规律护眼的用户。

| 平台 | 技术栈 | 源码 |
|------|--------|------|
| macOS | Swift / AppKit（纯原生，无 Python） | [`HealthReminder.swift`](HealthReminder.swift) |
| Windows | C# / WinForms / .NET 8 | [`windows/`](windows/) |

## 📸 界面样例

**首次运行的初始化设置** —— 一分钟配置你的作息：

![初始化设置](screenshots/settings.png)

**喝水 + 护眼提醒**（小企鹅）—— 带饮水进度条，可以顺手 +1 杯：

![喝水护眼提醒](screenshots/water_eye.png)

**站立提醒**（长颈鹿）—— 勾选做完的动作才能点“完成了”：

![站立提醒](screenshots/stand.png)

**今日统计**（小猫头鹰）—— 最后一个工作时段结束时显示：

![今日统计](screenshots/end.png)

菜单栏常驻显示：`💧 3/6 · 🪑 端坐`（今日第几杯水 + 当前应该是坐、站、活动还是休息）。Windows 版在系统托盘悬停可看到同样信息。

## ✨ 特性

- 🐣 **首次运行初始化设置**：工作时间段、是否有升降桌、站立/坐姿/喝水间隔、每日饮水目标与杯量，全部可自定义
- 🐾 **八位动物提醒员**：考拉、企鹅、长颈鹿、小狗、老虎、仓鼠、兔子、猫头鹰，每种提醒都有自己的动物伙伴和一句可爱台词
- 🌈 **护眼暖色调 UI**：米色/暖白背景 + 深色文字，对散光友好
- ✅ **必须勾选动作才能完成**：防止随手关掉提醒，做完动作打个勾才算完成
- ⏰ **推迟 / 跳过**：暂时不方便时可以 5 分钟后再提醒，或跳过
- 🌙 **跨日自动过期**：昨天没处理的提醒不会阻塞今天的日程，也不会污染今天的统计
- 💤 **睡眠唤醒感知**：合盖过夜后唤醒会自动校正日程
- 📊 **每日统计**：完成 / 推迟 / 跳过数量与饮水进度
- 🚫 **无 Dock 图标**：纯菜单栏应用，不占任务栏

## 📦 安装教程

### macOS

**方式一：下载发布版（推荐）** —— 到 [Releases](../../releases) 页面下载 `HealthReminder-macOS.app.zip`，解压拖入「应用程序」文件夹后双击运行。如果 macOS 提示“无法验证开发者”，请到 **系统设置 → 隐私与安全性**，点“仍要打开”。

**方式二：自行构建** —— 需要 macOS 11+ 与 Xcode Command Line Tools（`xcode-select --install`）：

```bash
git clone https://github.com/Chaney-thu-law/HealthReminder.git
cd HealthReminder
./build_app.sh
```

### Windows

需要 [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0)（Windows 10/11 均可），在 PowerShell 中：

```powershell
git clone https://github.com/Chaney-thu-law/HealthReminder.git
cd HealthReminder\windows
.\build_windows.ps1
```

产物为 `publish\HealthReminder.exe`，双击运行后常驻系统托盘。详细说明见 [windows/README.md](windows/README.md)。

## 🚀 使用教程

### 第一步：初始化设置

首次启动会自动弹出「欢迎使用 🐣 初始设置」窗口：

1. **工作时间段**：默认上午 10–12、下午 14–19、晚间 20–23，按你的作息调整起止时间
2. **站立方式**：勾选「我有升降桌」则提醒你站着办公；没有升降桌就取消勾选，会改为提醒你起来走动 3–5 分钟
3. **提醒间隔**：
   - 坐多久后提醒站立（默认 40 分钟）
   - 每次站立多久（默认 20 分钟）
   - 喝水 / 护眼间隔（默认 30 分钟）
4. **饮水目标**：每日目标默认 1500ml，一杯默认 250ml，可按需调整

点「🚀 开始使用」保存。之后随时可以从菜单栏 **⚙️ 初始化 / 设置** 重新修改。

### 第二步：正常使用

应用常驻菜单栏（水滴图标），标题实时显示 `💧 第几杯/目标杯数 · 当前姿势`：

- 工作时间内会按设置自动弹出提醒窗口，每个提醒都列出具体动作清单
- 做完一项勾一项，全部勾选后「完成了」按钮才会亮起
- 弹窗里可以直接点「💧 +1 杯」记录喝水
- 不方便处理时点「⏰ 5 分钟后再提醒」或「跳过」
- 想手动触发：菜单栏可以「立即喝水提醒」「立即站立提醒」「立即收工统计」
- 菜单栏「📊 今日统计」随时查看今天的完成情况

### 第三步：收工

最后一个工作时段结束时，小猫头鹰会带来今日统计：完成了多少个提醒、推迟和跳过多少、喝水多少毫升。

## 🕘 工作原理

应用按你设置的工作时间段生成每日日程，以默认配置（10–12、14–19、20–23）为例：

| 时间 | 提醒 | 动物 |
|------|------|------|
| 10:00 / 14:00 / 20:00 | 工作开始，坐姿要点 | 🐨 考拉 |
| 每 30 分钟 | 喝水 + 护眼（20-20-20） | 🐧 企鹅 |
| 坐 40 分钟后 | 切换站立（有升降桌）或走动（无） | 🦒 长颈鹿 / 🐕 小狗 |
| 站 20 分钟后 | 切换回坐姿 | 🐯 老虎 |
| 12:00 / 19:00 | 午间 / 晚间休息 | 🐹 仓鼠 / 🐰 兔子 |
| 23:00 | 今日工作结束 + 统计 | 🦉 猫头鹰 |

数据保存在 `~/.health_reminder/`（`settings.json` 与 `state.json`），完全本地，不上传任何信息。

## 🗂 项目结构

```
HealthReminder.swift   # macOS 版全部源码（单文件 AppKit 应用）
build_app.sh           # macOS 一键构建脚本
windows/               # Windows 版（C# / WinForms / .NET 8）
  HealthReminder/      #   项目源码
  build_windows.ps1    #   一键构建脚本
  README.md            #   Windows 说明
screenshots/           # README 界面截图（macOS）
legacy/                # 早期 Python/rumps 版本（仅存档，不再使用）
```

## 🧪 自测

macOS：

```bash
swiftc HealthReminder.swift -o /tmp/HealthReminder -framework Cocoa
/tmp/HealthReminder --self-test
```

Windows：

```powershell
cd windows
dotnet run --project HealthReminder -- --self-test
```

## ❓ 常见问题

**Q: 提醒弹窗必须全部勾选才能完成吗？**
是的，这是刻意设计，防止提醒被无意识关掉。实在没时间做就点「跳过」，诚实记录对统计更有意义。

**Q: 昨天的提醒没点，今天会不会一直卡着？**
不会。跨日时旧提醒会自动静默过期，不会阻塞今天的日程，也不算入跳过统计。

**Q: 电脑合盖睡觉会漏掉提醒吗？**
唤醒后会自动校正日程，5 分钟内错过的提醒会补弹。

**Q: 怎么完全重置？**
退出应用后删除 `~/.health_reminder/` 文件夹，重新启动即回到首次运行状态。

## 🤝 贡献

欢迎提 Issue 和 Pull Request！

## 📄 许可证

[MIT](LICENSE)
