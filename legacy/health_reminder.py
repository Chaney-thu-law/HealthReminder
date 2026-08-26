"""
health_reminder.py — 菜单栏常驻
==============================
显示今日饮水进度 + 定时弹出提醒。

依赖: rumps
安装: pip3 install --user rumps

运行:   python3 health_reminder.py
退出:   菜单 → 退出
"""

import sys
import os
import subprocess
import datetime
from pathlib import Path

# 让 core.py 可被导入
sys.path.insert(0, str(Path(__file__).parent))
from core import (
    StateManager, build_schedule, is_work_time,
    DAILY_WATER_TARGET_ML, CUP_SIZE_ML, STATE_FILE,
)

# ============================================================
# 检查 rumps
# ============================================================
try:
    import rumps
except ImportError:
    print("=" * 50)
    print("错误: 需要安装 rumps")
    print("安装命令: pip3 install --user rumps")
    print("=" * 50)
    sys.exit(1)


SCRIPT_DIR = Path(__file__).parent
PYTHON_BIN = sys.executable

# 单实例锁文件
LOCK_FILE = Path.home() / ".health_reminder" / "app.lock"


# ============================================================
# 单实例保护
# ============================================================
def _kill_other_instances():
    """杀掉所有其它正在运行的 HealthReminder.app 进程（按可执行文件路径判断）"""
    try:
        my_pid = os.getpid()
        result = subprocess.run(
            ["pgrep", "-f", "HealthReminder.app/Contents/MacOS/HealthReminder"],
            capture_output=True, text=True
        )
        for pid_str in result.stdout.strip().split():
            pid = int(pid_str)
            if pid != my_pid:
                try:
                    os.kill(pid, 9)
                    print(f"  杀掉旧实例 PID {pid}")
                except (OSError, ProcessLookupError):
                    pass
    except Exception as e:
        print(f"清理旧实例时出错: {e}")


def acquire_single_instance():
    """如果已有实例在跑，杀掉它再启动新的（保证只有一份）"""
    LOCK_FILE.parent.mkdir(parents=True, exist_ok=True)

    # 1) 先按锁文件判断
    if LOCK_FILE.exists():
        try:
            old_pid = int(LOCK_FILE.read_text().strip())
            try:
                os.kill(old_pid, 0)
                # 锁还在 + 进程在跑 — 杀掉
                os.kill(old_pid, 9)
                print(f"  杀掉旧实例 PID {old_pid}（锁文件方式）")
            except (OSError, ProcessLookupError):
                pass
        except (ValueError, FileNotFoundError):
            pass

    # 2) 再按可执行文件路径兜底杀一遍（防止旧版本没写锁）
    _kill_other_instances()

    # 等一下让进程真正退出
    import time
    time.sleep(0.3)

    # 3) 写入新锁
    LOCK_FILE.write_text(str(os.getpid()))
    return True


def release_single_instance():
    try:
        if LOCK_FILE.exists():
            LOCK_FILE.unlink()
    except Exception:
        pass


# ============================================================
# 工具
# ============================================================
def launch_popup(event_type, extra=None):
    """通过 subprocess 启动弹窗"""
    args = [PYTHON_BIN, str(SCRIPT_DIR / "popup.py"), "--type", event_type]
    if extra:
        args.extend(["--extra", extra])
    try:
        subprocess.Popen(args)
    except Exception as e:
        print(f"启动弹窗失败: {e}")


# ============================================================
# 菜单栏应用
# ============================================================
class HealthReminderApp(rumps.App):
    def __init__(self):
        # 注意: name 不能含 emoji（rumps 会用它建 Application Support 目录）
        # quit_button=None 让菜单里有独立的"退出"按钮
        super().__init__(name="HealthReminder", title="💧 --/--", quit_button=None)
        self.state = StateManager()
        self.events = build_schedule()

        # === 菜单结构 ===
        self.water_info = rumps.MenuItem("今日饮水 0/1500 ml")
        self.water_info.set_callback(None)

        self.menu = [
            self.water_info,
            None,  # 分隔线
            rumps.MenuItem("💧  +1 杯 (250ml)", callback=self.add_cup),
            rumps.MenuItem("💧  +150ml", callback=self.add_150),
            None,
            rumps.MenuItem("📊  今日统计", callback=self.show_stats),
            None,
            rumps.MenuItem("立即喝水提醒", callback=self.trigger_water),
            rumps.MenuItem("立即站立提醒", callback=self.trigger_stand),
            rumps.MenuItem("立即综合活动", callback=self.trigger_exercise),
            rumps.MenuItem("立即收工统计", callback=self.trigger_end),
            None,
            rumps.MenuItem("测试 water_eye 弹窗", callback=self.test_water),
            rumps.MenuItem("测试 end 弹窗", callback=self.test_end),
            None,
            rumps.MenuItem("打开状态文件", callback=self.open_state),
            rumps.MenuItem("查看状态目录", callback=self.open_state_dir),
            None,
            rumps.MenuItem("退出", callback=rumps.quit_application),
        ]

        # === 定时器 ===
        # 每 30 秒检查一次时间表
        self.schedule_timer = rumps.Timer(self.check_schedule, 30)
        self.schedule_timer.start()

        # 每 5 秒刷新菜单栏（从外部 popup 更新状态后能立刻看到）
        self.refresh_timer = rumps.Timer(self.refresh_menu, 5)
        self.refresh_timer.start()

        self.refresh_menu(None)

    # ------------------------------------------------------------
    # 菜单栏刷新
    # ------------------------------------------------------------
    def refresh_menu(self, _):
        # 重新加载 state（因为 popup.py 可能修改了）
        self.state = StateManager()
        ml, target, pct, cups, target_cups = self.state.get_water_progress()
        filled = int(cups)
        total_cups = int(target_cups)

        # 标题: 💧 X/Y (杯)
        self.title = f"💧 {filled}/{total_cups}"

        # 详细信息
        self.water_info.title = (
            f"今日饮水: {ml}/{target} ml ({int(pct*100)}%)"
        )

        # 收工时间提示
        if filled >= total_cups:
            self.water_info.title += "  ✅"

    # ------------------------------------------------------------
    # 快捷操作
    # ------------------------------------------------------------
    def add_cup(self, _):
        self.state.add_water(CUP_SIZE_ML)
        self.refresh_menu(None)

    def add_150(self, _):
        self.state.add_water(150)
        self.refresh_menu(None)

    def show_stats(self, _):
        self.refresh_menu(None)
        ml, target, pct, cups, target_cups = self.state.get_water_progress()
        stats = self.state.get_stats()
        msg = (
            f"今日饮水: {ml}/{target} ml ({int(pct*100)}%)\n"
            f"🍶 {int(cups)}/{int(target_cups)} 杯\n\n"
            f"✅ 完成的提醒: {stats.get('done', 0)} 个\n"
            f"⏰ 推迟: {stats.get('snoozed', 0)} 个\n"
            f"→  跳过: {stats.get('skipped', 0)} 个"
        )
        rumps.notification("今日统计", "健康提醒", msg)

    # ------------------------------------------------------------
    # 立即触发弹窗
    # ------------------------------------------------------------
    def trigger_water(self, _):
        launch_popup("water_eye")

    def trigger_stand(self, _):
        launch_popup("stand")

    def trigger_exercise(self, _):
        launch_popup("exercise")

    def trigger_end(self, _):
        launch_popup("end", "手动触发")

    def test_water(self, _):
        launch_popup("water_eye", "测试")

    def test_end(self, _):
        # 先模拟一些数据
        for _ in range(4):
            self.state.add_water(200)
        for _ in range(8):
            self.state.inc_stat("done")
        launch_popup("end", "测试")

    # ------------------------------------------------------------
    # 其它
    # ------------------------------------------------------------
    def open_state(self, _):
        subprocess.Popen(["open", str(STATE_FILE)])

    def open_state_dir(self, _):
        subprocess.Popen(["open", str(STATE_FILE.parent)])

    # ------------------------------------------------------------
    # 时间表检查
    # ------------------------------------------------------------
    def check_schedule(self, _):
        if not is_work_time():
            return
        now = datetime.datetime.now()
        for dt, type_, extra in list(self.events):
            diff = (now - dt).total_seconds()
            if 0 <= diff < 60:
                self.events.remove((dt, type_, extra))
                launch_popup(type_, extra)
                ts = now.strftime("%H:%M:%S")
                print(f"[{ts}] 自动触发: {type_} {extra or ''}")
                break

    # ------------------------------------------------------------
    # 关键修复：覆盖 rumps.App.run()，在它启动 NSApp 前显式设 policy
    # 1 = NSApplicationActivationPolicyAccessory（菜单栏专用，不进 Dock）
    # 0 = NSApplicationActivationPolicyRegular（普通 app，会进 Dock）
    # ------------------------------------------------------------
    def run(self, **options):
        from AppKit import NSApplication, NSApplicationActivationPolicyAccessory
        NSApplication.sharedApplication().setActivationPolicy_(
            NSApplicationActivationPolicyAccessory
        )
        super().run(**options)


# ============================================================
# 入口
# ============================================================
def main():
    # 单实例保护
    acquire_single_instance()
    print("=" * 50)
    print("健康提醒助手 — 菜单栏模式")
    print(f"状态文件: {STATE_FILE}")
    print(f"PID: {os.getpid()}")
    print(f"退出: 菜单 → 退出")
    print("=" * 50)
    try:
        HealthReminderApp().run()
    finally:
        release_single_instance()


if __name__ == "__main__":
    main()