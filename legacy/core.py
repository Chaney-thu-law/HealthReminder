"""
core.py — 共享代码
=================
状态管理、配置、调度。供 popup.py 和 health_reminder.py 共用。
"""

import json
import datetime
from pathlib import Path

# ============================================================
# 配色（护眼：暖色 + 低蓝光）
# ============================================================
COLOR_BG          = "#F2EDE4"
COLOR_CARD        = "#FAF6EE"
COLOR_BORDER      = "#D4CCBC"
COLOR_PRIMARY     = "#5B7C99"
COLOR_TITLE_BAR   = "#3A5266"
COLOR_SUCCESS     = "#7BA05B"
COLOR_WARNING     = "#C8843C"
COLOR_TEXT        = "#2C2825"
COLOR_TEXT_LIGHT  = "#6B6359"
COLOR_PROGRESS_BG = "#E8E0D2"

# ============================================================
# 字体
# ============================================================
FONT_TITLE    = ("Helvetica", 20, "bold")
FONT_SUBTITLE = ("Helvetica", 13)
FONT_BODY     = ("Helvetica", 13)
FONT_BUTTON   = ("Helvetica", 13, "bold")
FONT_SMALL    = ("Helvetica", 11)
FONT_TINY     = ("Helvetica", 10)

# ============================================================
# 工作时间段
# ============================================================
WORK_PERIODS = [
    (10, 12, "上午"),
    (14, 19, "下午"),
    (20, 23, "晚间"),
]

# ============================================================
# 饮水目标
# ============================================================
DAILY_WATER_TARGET_ML = 1500
CUP_SIZE_ML           = 250
WATER_PER_REMINDER    = 200

# ============================================================
# 状态文件
# ============================================================
STATE_DIR  = Path.home() / ".health_reminder"
STATE_FILE = STATE_DIR / "state.json"

# ============================================================
# 提醒类型配置
# ============================================================
REMINDER_CONFIG = {
    "start": {
        "emoji": "🪑",
        "title": "工作开始",
        "subtitle": "调整到正确坐姿",
        "items": [
            "双脚平放地面，膝盖 90°",
            "腰靠顶住腰椎（腰带位置往上 5cm）",
            "32 寸屏幕：眼睛对准屏幕中心（不是上沿）",
            "视距保持 75–90cm",
            "屏幕色温 5000K、白底黑字",
        ],
    },
    "water_eye": {
        "emoji": "💧",
        "title": "喝水 + 眼睛休息",
        "subtitle": "每 30 分钟一次（必做）",
        "show_water_progress": True,
        "items": [
            "站起来喝 150–200ml 水（小口慢饮）",
            "看 6 米外的物体 20 秒（20-20-20）",
            "顺便做几个收下巴动作",
        ],
    },
    "stand": {
        "emoji": "🧍",
        "title": "切换到站立",
        "subtitle": "已坐 40 分钟",
        "items": [
            "桌面升到站立高度（手肘 90°）",
            "做收下巴 × 10 次",
            "做猫牛式 × 10 次（扶桌）",
            "做肩绕环 × 5 次（前 + 后）",
            "斜面疲劳垫放脚下",
        ],
    },
    "exercise": {
        "emoji": "💪",
        "title": "综合活动（长休息）",
        "subtitle": "8 分钟完整动作",
        "items": [
            "收下巴（chin tuck）× 10 次",
            "鸟狗式（bird-dog）× 10 次 / 边",
            "死虫式（dead bug）× 10 次",
            "臀桥 × 12 次",
            "切换坐 / 站姿势",
            "训练时用力呼气，不要憋气（高度近视！）",
        ],
    },
    "sit": {
        "emoji": "🪑",
        "title": "切换到坐姿",
        "subtitle": "已经站了一会",
        "items": [
            "桌面降到坐姿高度",
            "调整腰靠位置",
            "双脚平放，膝盖 90°",
        ],
    },
    "break_noon": {
        "emoji": "🍱",
        "title": "上午工作结束",
        "subtitle": "午间休息",
        "items": [
            "离开屏幕，让眼睛充分休息",
            "站起来走 5 分钟",
            "轻柔活动颈肩和腰背",
            "午饭后不要立即久坐",
        ],
    },
    "break_evening": {
        "emoji": "🍽️",
        "title": "下午工作结束",
        "subtitle": "晚餐与休息",
        "items": [
            "离开屏幕，让眼睛充分休息",
            "站起来走 5 分钟",
            "放松颈肩和腰背",
            "20:00 再开始晚间工作",
        ],
    },
    "end": {
        "emoji": "🌙",
        "title": "今日工作结束",
        "subtitle": "统计 + 拉伸",
        "show_summary": True,
        "items": [
            "站起来走 5 分钟",
            "做一组拉伸（特别是腰）",
            "晚上不要立即躺下，1 小时后再睡",
        ],
    },
}


# ============================================================
# 状态管理
# ============================================================
class StateManager:
    def __init__(self):
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        self.state = self._load()
        self._reset_if_new_day()

    def _default_state(self):
        return {
            "date": "",
            "water_ml": 0,
            "stats": {"done": 0, "skipped": 0, "snoozed": 0},
        }

    def _load(self):
        if STATE_FILE.exists():
            try:
                with open(STATE_FILE, encoding="utf-8") as f:
                    return json.load(f)
            except Exception:
                pass
        return self._default_state()

    def _save(self):
        try:
            with open(STATE_FILE, "w", encoding="utf-8") as f:
                json.dump(self.state, f, indent=2, ensure_ascii=False)
        except Exception as e:
            print(f"保存状态失败: {e}")

    def _reset_if_new_day(self):
        today = datetime.date.today().isoformat()
        if self.state.get("date") != today:
            self.state = self._default_state()
            self.state["date"] = today
            self._save()

    def add_water(self, ml):
        self._reset_if_new_day()
        self.state["water_ml"] = self.state.get("water_ml", 0) + ml
        self._save()

    def get_water_progress(self):
        self._reset_if_new_day()
        ml = self.state.get("water_ml", 0)
        target = DAILY_WATER_TARGET_ML
        pct = min(ml / target, 1.0) if target > 0 else 0
        cups = ml / CUP_SIZE_ML
        target_cups = target / CUP_SIZE_ML
        return ml, target, pct, cups, target_cups

    def inc_stat(self, key):
        self._reset_if_new_day()
        if "stats" not in self.state:
            self.state["stats"] = {}
        self.state["stats"][key] = self.state["stats"].get(key, 0) + 1
        self._save()

    def get_stats(self):
        self._reset_if_new_day()
        return dict(self.state.get("stats", {}))


# ============================================================
# 时间表生成
# ============================================================
def build_schedule():
    now = datetime.datetime.now()
    today = now.date()
    events = []

    def add(h, m, type_, extra=None):
        dt = datetime.datetime.combine(today, datetime.time(h, m))
        if dt > now - datetime.timedelta(seconds=30):
            events.append((dt, type_, extra))

    # 上午 10:00–12:00
    add(10, 0,  "start",      "上午")
    add(10, 30, "water_eye")
    add(10, 40, "stand")
    add(11, 0,  "sit")
    add(11, 30, "water_eye")
    add(11, 40, "stand")
    add(12, 0,  "break_noon")

    # 下午 14:00–19:00
    add(14, 0,  "start",      "下午")
    add(14, 30, "water_eye")
    add(14, 40, "stand")
    add(15, 0,  "sit")
    add(15, 30, "water_eye")
    add(15, 40, "stand")
    add(16, 0,  "sit")
    add(16, 30, "water_eye")
    add(16, 40, "stand")
    add(17, 0,  "sit")
    add(17, 30, "water_eye")
    add(17, 40, "exercise")
    add(18, 0,  "sit")
    add(18, 30, "water_eye")
    add(18, 40, "stand")
    add(19, 0,  "break_evening")

    # 晚间 20:00–23:00
    add(20, 0,  "start",      "晚间")
    add(20, 30, "water_eye")
    add(20, 40, "stand")
    add(21, 0,  "sit")
    add(21, 30, "water_eye")
    add(21, 40, "stand")
    add(22, 0,  "sit")
    add(22, 30, "water_eye")
    add(22, 40, "stand")
    add(23, 0,  "end",        "晚间")

    events.sort(key=lambda x: x[0])
    return events


def is_work_time():
    now = datetime.datetime.now()
    for sh, eh, _ in WORK_PERIODS:
        if sh <= now.hour < eh:
            return True
    return False