"""
popup.py — 弹窗
===============
由 health_reminder.py (菜单栏) 通过 subprocess 启动。
也支持直接运行: python3 popup.py --type water_eye
"""

import sys
import subprocess
import datetime
import tkinter as tk
from pathlib import Path

# 让 core.py 可被导入
sys.path.insert(0, str(Path(__file__).parent))
from core import (
    StateManager, REMINDER_CONFIG,
    COLOR_BG, COLOR_CARD, COLOR_BORDER, COLOR_PRIMARY, COLOR_TITLE_BAR,
    COLOR_SUCCESS, COLOR_WARNING, COLOR_TEXT, COLOR_TEXT_LIGHT, COLOR_PROGRESS_BG,
    FONT_TITLE, FONT_SUBTITLE, FONT_BODY, FONT_BUTTON, FONT_SMALL, FONT_TINY,
    CUP_SIZE_ML, WATER_PER_REMINDER,
)


# ============================================================
# 弹窗
# ============================================================
class ReminderPopup:
    def __init__(self, event_type, extra=None):
        self.event_type = event_type
        self.extra = extra
        self.root = tk.Tk()
        self.root.withdraw()
        self.state = StateManager()
        self.water_canvas = None
        self.water_progress_data = None
        self.events = []  # for snooze

    # ------------------------------------------------------------
    # 声音
    # ------------------------------------------------------------
    def play_sound(self):
        try:
            subprocess.Popen(
                ["afplay", "/System/Library/Sounds/Glass.aiff"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
        except Exception:
            pass

    # ------------------------------------------------------------
    # 饮水进度可视化
    # ------------------------------------------------------------
    def _draw_water_progress(self, canvas):
        ml, target, pct, cups, target_cups = self.water_progress_data
        canvas.delete("all")
        w = canvas.winfo_width()
        if w < 100:
            return

        canvas.create_text(
            12, 10, text="💧 今日饮水",
            anchor="nw", font=FONT_SMALL, fill=COLOR_TEXT_LIGHT,
        )
        canvas.create_text(
            w - 12, 10,
            text=f"{ml} / {target} ml  ({int(pct * 100)}%)",
            anchor="ne", font=FONT_BODY, fill=COLOR_TEXT,
        )

        bar_x, bar_y, bar_w, bar_h = 12, 36, w - 24, 16
        canvas.create_rectangle(
            bar_x, bar_y, bar_x + bar_w, bar_y + bar_h,
            fill=COLOR_PROGRESS_BG, outline="",
        )
        if pct > 0:
            fill_w = int(bar_w * pct)
            canvas.create_rectangle(
                bar_x, bar_y, bar_x + fill_w, bar_y + bar_h,
                fill=COLOR_SUCCESS, outline="",
            )

        cup_size, gap = 18, 6
        cups_y = bar_y + bar_h + 14
        filled = int(cups)
        target_cups_int = int(target_cups)
        for i in range(target_cups_int):
            x = 12 + i * (cup_size + gap)
            color = COLOR_SUCCESS if i < filled else COLOR_PROGRESS_BG
            canvas.create_oval(
                x, cups_y, x + cup_size, cups_y + cup_size,
                fill=color, outline=COLOR_BORDER, width=1,
            )

        canvas.create_text(
            w - 12, cups_y + cup_size // 2,
            text=f"{filled} / {target_cups_int} 杯",
            anchor="e", font=FONT_SMALL, fill=COLOR_TEXT_LIGHT,
        )

    def _build_water_progress(self, parent):
        ml, target, pct, cups, target_cups = self.state.get_water_progress()
        self.water_progress_data = (ml, target, pct, cups, target_cups)

        frame = tk.Frame(parent, bg=COLOR_CARD)
        self.water_canvas = tk.Canvas(
            frame, height=90, bg=COLOR_CARD,
            highlightthickness=0, bd=0,
        )
        self.water_canvas.pack(fill="x", padx=14, pady=(8, 12))
        self.water_canvas.bind(
            "<Configure>",
            lambda e: self._draw_water_progress(self.water_canvas),
        )
        return frame

    def _refresh_water_progress(self):
        self.water_progress_data = self.state.get_water_progress()
        if self.water_canvas is not None:
            self._draw_water_progress(self.water_canvas)

    # ------------------------------------------------------------
    # 今日统计 widget
    # ------------------------------------------------------------
    def _build_summary(self, parent):
        ml, target, pct, cups, target_cups = self.state.get_water_progress()
        stats = self.state.get_stats()

        frame = tk.Frame(parent, bg=COLOR_CARD)

        tk.Label(
            frame, text="📊 今日统计",
            font=FONT_SUBTITLE, fg=COLOR_TEXT, bg=COLOR_CARD,
        ).pack(anchor="w", padx=14, pady=(12, 6))

        progress_frame = self._build_water_progress(frame)
        progress_frame.pack(fill="x")

        tk.Frame(frame, bg=COLOR_BORDER, height=1).pack(fill="x", padx=14, pady=8)

        stats_text = (
            f"✅ 完成的提醒：{stats.get('done', 0)} 个      "
            f"⏰ 推迟：{stats.get('snoozed', 0)} 个      "
            f"→  跳过：{stats.get('skipped', 0)} 个"
        )
        tk.Label(
            frame, text=stats_text,
            font=FONT_BODY, fg=COLOR_TEXT, bg=COLOR_CARD,
        ).pack(anchor="w", padx=14, pady=(0, 12))

        if pct >= 1.0:
            msg = "🎉 今日饮水达标！"
        elif pct >= 0.7:
            msg = "👍 今日饮水接近目标"
        elif pct >= 0.3:
            msg = "💪 继续喝水"
        else:
            msg = "⚠️  饮水偏少，注意补水"
        tk.Label(
            frame, text=msg,
            font=FONT_SMALL, fg=COLOR_TEXT_LIGHT, bg=COLOR_CARD,
        ).pack(anchor="w", padx=14, pady=(0, 12))

        return frame

    # ------------------------------------------------------------
    # 主弹窗
    # ------------------------------------------------------------
    def show(self):
        config = REMINDER_CONFIG.get(self.event_type, REMINDER_CONFIG["start"])
        self.play_sound()
        ts = datetime.datetime.now().strftime("%H:%M:%S")
        print(f"[{ts}] 弹出: {config['title']} {self.extra or ''}")

        show_water = config.get("show_water_progress", False)
        show_summary = config.get("show_summary", False)
        if show_summary:
            w, h = 600, 700
        elif show_water:
            w, h = 580, 580
        else:
            w, h = 540, 520

        dialog = tk.Toplevel(self.root)
        dialog.title(config["title"])
        dialog.configure(bg=COLOR_BG)
        dialog.attributes("-topmost", True)

        sw = dialog.winfo_screenwidth()
        sh = dialog.winfo_screenheight()
        x = (sw - w) // 2
        y = (sh - h) // 3
        dialog.geometry(f"{w}x{h}+{x}+{y}")
        dialog.resizable(False, False)

        dialog.transient(self.root)
        dialog.grab_set()
        dialog.protocol("WM_DELETE_WINDOW", lambda: None)

        # === 标题栏 ===
        title_frame = tk.Frame(dialog, bg=COLOR_TITLE_BAR, height=76)
        title_frame.pack(fill="x")
        title_frame.pack_propagate(False)
        title_text = f"{config['emoji']}  {config['title']}"
        if self.extra:
            title_text += f"  ·  {self.extra}"
        tk.Label(
            title_frame, text=title_text,
            font=FONT_TITLE, fg="#F5F0E6", bg=COLOR_TITLE_BAR,
        ).pack(side="left", padx=20, pady=18)

        # === 副标题 ===
        tk.Label(
            dialog, text=config["subtitle"],
            font=FONT_SUBTITLE, fg=COLOR_TEXT_LIGHT, bg=COLOR_BG,
        ).pack(pady=(16, 6), anchor="w", padx=25)

        # === 可选：饮水进度 ===
        if show_water and not show_summary:
            self.water_canvas = None
            progress_frame = self._build_water_progress(dialog)
            progress_frame.pack(fill="x", padx=20, pady=(0, 4))

        # === 可选：今日统计 ===
        if show_summary:
            summary_frame = self._build_summary(dialog)
            summary_frame.pack(fill="x", padx=20, pady=(0, 4))

        # === 动作清单 ===
        items_frame = tk.Frame(dialog, bg=COLOR_CARD)
        items_frame.pack(fill="x", padx=20, pady=(8, 6))

        self.check_vars = []
        for item in config["items"]:
            var = tk.BooleanVar(value=False)
            self.check_vars.append(var)
            tk.Checkbutton(
                items_frame, text=item, variable=var,
                font=FONT_BODY, bg=COLOR_CARD, fg=COLOR_TEXT,
                selectcolor=COLOR_CARD, activebackground=COLOR_CARD,
                anchor="w", wraplength=520, padx=12, pady=6,
                relief="flat", bd=0,
            ).pack(fill="x", anchor="w")

        # === 进度提示 ===
        progress_label = tk.Label(
            dialog, text="", font=FONT_SMALL,
            fg=COLOR_TEXT_LIGHT, bg=COLOR_BG,
        )
        progress_label.pack(pady=(2, 2))

        def update_progress(*_):
            checked = sum(1 for v in self.check_vars if v.get())
            total = len(self.check_vars)
            progress_label.config(text=f"已完成 {checked} / {total}")
            if checked == total and total > 0:
                done_btn.config(bg=COLOR_SUCCESS, text="✅  全部完成！")
            else:
                done_btn.config(bg=COLOR_PRIMARY, text="✅  完成了")

        for v in self.check_vars:
            v.trace_add("write", update_progress)

        # === 按钮区 ===
        button_frame = tk.Frame(dialog, bg=COLOR_BG)
        button_frame.pack(fill="x", padx=20, pady=(6, 14), side="bottom")

        result = {"action": None}

        def on_done():
            if self.check_vars and not all(var.get() for var in self.check_vars):
                tip.config(text="请先勾选全部动作；无法完成时可选择推迟或跳过")
                return
            result["action"] = "done"
            dialog.destroy()

        def on_snooze():
            result["action"] = "snooze"
            dialog.destroy()

        def on_skip():
            result["action"] = "skip"
            dialog.destroy()

        def on_add_cup():
            self.state.add_water(CUP_SIZE_ML)
            self._refresh_water_progress()
            tip.config(text=f"✅ 已记录 +{CUP_SIZE_ML} ml")

        done_btn = tk.Button(
            button_frame, text="✅  完成了",
            font=FONT_BUTTON, bg=COLOR_PRIMARY, fg="#FBF7EE",
            activebackground="#4A6A85", activeforeground="#FBF7EE",
            relief="flat", padx=22, pady=12, cursor="hand2",
            command=on_done,
        )
        done_btn.pack(side="right", padx=(5, 0))

        tk.Button(
            button_frame, text="⏰  5 分钟后再提醒",
            font=FONT_BODY, bg=COLOR_CARD, fg=COLOR_TEXT,
            activebackground="#EDE5D5", relief="flat",
            padx=15, pady=12, cursor="hand2", command=on_snooze,
        ).pack(side="right", padx=5)

        if show_water:
            tk.Button(
                button_frame, text="💧 +1 杯",
                font=FONT_BODY, bg=COLOR_CARD, fg=COLOR_SUCCESS,
                activebackground="#EDE5D5", relief="flat",
                padx=12, pady=12, cursor="hand2", command=on_add_cup,
            ).pack(side="left", padx=(0, 5))

        tk.Button(
            button_frame, text="跳过",
            font=FONT_SMALL, bg=COLOR_BG, fg=COLOR_TEXT_LIGHT,
            activebackground=COLOR_BG, relief="flat",
            cursor="hand2", command=on_skip,
        ).pack(side="left", padx=5)

        tip = tk.Label(
            dialog, text="💡 勾上做过的动作，然后点「完成」",
            font=FONT_TINY, fg=COLOR_TEXT_LIGHT, bg=COLOR_BG,
        )
        tip.pack(pady=(0, 4))

        def on_quit(event):
            result["action"] = "quit"
            dialog.destroy()

        dialog.bind("<Command-q>", on_quit)

        self.current_dialog = dialog
        dialog.wait_window()
        self.current_dialog = None

        # === 处理结果 ===
        action = result["action"]
        if action == "done":
            self.state.inc_stat("done")
            if self.event_type == "water_eye":
                self.state.add_water(WATER_PER_REMINDER)
            print(f"  ✓ 完成")
        elif action == "snooze":
            self.state.inc_stat("snoozed")
            popup_args = [
                sys.executable,
                str(Path(__file__).resolve()),
                "--type",
                self.event_type,
            ]
            if self.extra:
                popup_args += ["--extra", self.extra]
            subprocess.Popen(
                [
                    sys.executable,
                    "-c",
                    (
                        "import os,sys,time; time.sleep(300); "
                        "os.execv(sys.argv[0], sys.argv)"
                    ),
                    *popup_args,
                ],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            print(f"  ⏰ 推迟")
        elif action == "skip":
            self.state.inc_stat("skipped")
            print(f"  → 跳过")
        elif action == "quit":
            print(f"  ✕ 用户退出 (Cmd+Q)")
            self.root.quit()

    def run(self):
        self.show()
        self.root.mainloop()


# ============================================================
# 入口
# ============================================================
def parse_args():
    event_type = "water_eye"
    extra = None
    args = sys.argv[1:]
    i = 0
    while i < len(args):
        if args[i] == "--type" and i + 1 < len(args):
            event_type = args[i + 1]
            i += 2
        elif args[i] == "--extra" and i + 1 < len(args):
            extra = args[i + 1]
            i += 2
        elif args[i] == "--test":
            # 测试模式：弹窗中加水模拟数据
            event_type = "water_eye"
            i += 1
        else:
            i += 1
    return event_type, extra


def main():
    event_type, extra = parse_args()

    # 测试模式：预先模拟数据
    if "--test-end" in sys.argv:
        # 模拟一个工作日的数据
        state = StateManager()
        for _ in range(8):
            state.add_water(200)
        for _ in range(15):
            state.inc_stat("done")
        for _ in range(2):
            state.inc_stat("snoozed")
        event_type = "end"
        extra = "测试"

    if "--test" in sys.argv:
        event_type = "water_eye"
        extra = "测试"

    popup = ReminderPopup(event_type, extra)
    popup.run()


if __name__ == "__main__":
    main()