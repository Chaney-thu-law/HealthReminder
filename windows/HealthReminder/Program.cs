// HealthReminder — Windows 版
// 与 macOS 版 (HealthReminder.swift) 功能对齐：
// 菜单栏(托盘)常驻、喝水/护眼/站立提醒、动物伙伴、初始化设置、
// 必须勾选动作才能完成、推迟/跳过、跨日自动过期、本地 JSON 状态。
// 数据目录：%USERPROFILE%\.health_reminder\（与 macOS 版格式兼容）

using System.Drawing;
using System.Drawing.Drawing2D;
using System.Globalization;
using System.Media;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Windows.Forms;
using Microsoft.Win32;

namespace HealthReminder;

internal static class Program
{
    [STAThread]
    private static void Main(string[] args)
    {
        if (args.Contains("--self-test"))
        {
            SelfTest.Run();
            return;
        }

        ApplicationConfiguration.Initialize();

        if (args.Contains("--demo"))
        {
            int index = Array.IndexOf(args, "--demo");
            string mode = index >= 0 && index + 1 < args.Length ? args[index + 1] : "water_eye";
            RunDemo(mode);
            return;
        }

        Application.Run(new App());
    }

    private static void RunDemo(string mode)
    {
        var stateStore = new StateStore();
        if (mode == "settings")
        {
            var form = new SettingsForm(new AppSettings(), isFirstRun: true) { StartPosition = FormStartPosition.CenterScreen };
            form.Saved += _ => Application.ExitThread();
            form.Show();
            Application.Run(form);
            return;
        }

        if (!ReminderConfigs.All.TryGetValue(mode, out var config))
        {
            config = ReminderConfigs.All["water_eye"];
        }
        var request = new ReminderRequest(mode, null, "demo");
        var panel = new ReminderForm(
            request, config, stateStore,
            waterTargetML: 1500, cupSizeML: 250,
            _ => Application.ExitThread())
        { StartPosition = FormStartPosition.CenterScreen };
        Application.Run(panel);
    }
}

// ───────────────────────────── 调色板（护眼暖色） ─────────────────────────────

internal static class Palette
{
    public static readonly Color Background = Color.FromArgb(0xF2, 0xED, 0xE4);
    public static readonly Color Card = Color.FromArgb(0xFA, 0xF6, 0xEE);
    public static readonly Color Border = Color.FromArgb(0xD4, 0xCC, 0xBC);
    public static readonly Color Primary = Color.FromArgb(0x5B, 0x7C, 0x99);
    public static readonly Color TitleBar = Color.FromArgb(0x3A, 0x52, 0x66);
    public static readonly Color Success = Color.FromArgb(0x7B, 0xA0, 0x5B);
    public static readonly Color Text = Color.FromArgb(0x2C, 0x28, 0x25);
    public static readonly Color SecondaryText = Color.FromArgb(0x6B, 0x63, 0x59);
    public static readonly Color TitleText = Color.FromArgb(0xF5, 0xF0, 0xE6);
    public static readonly Color TitleSubtext = Color.FromArgb(0xBF, 0xD0, 0xDE);
}

// ───────────────────────────── 数据模型与存储 ─────────────────────────────

public class WorkPeriod
{
    public string Name { get; set; } = "上午";
    public int StartHour { get; set; } = 10;
    public int EndHour { get; set; } = 12;
}

public class AppSettings
{
    public List<WorkPeriod> WorkPeriods { get; set; } = new()
    {
        new WorkPeriod { Name = "上午", StartHour = 10, EndHour = 12 },
        new WorkPeriod { Name = "下午", StartHour = 14, EndHour = 19 },
        new WorkPeriod { Name = "晚间", StartHour = 20, EndHour = 23 },
    };
    public bool HasStandingDesk { get; set; } = true;
    public int StandIntervalMinutes { get; set; } = 40;
    public int SitDurationMinutes { get; set; } = 20;
    public int WaterEyeIntervalMinutes { get; set; } = 30;
    public int DailyWaterTargetMl { get; set; } = 1500;
    public int CupSizeMl { get; set; } = 250;

    [JsonIgnore]
    public int MaxCups => Math.Max(DailyWaterTargetMl / Math.Max(CupSizeMl, 50), 1);
}

public class DailyState
{
    public string Date { get; set; } = "";
    public int WaterMl { get; set; }
    public int Done { get; set; }
    public int Skipped { get; set; }
    public int Snoozed { get; set; }
}

internal static class StorePaths
{
    public static string Directory =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".health_reminder");
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower,
        WriteIndented = true,
    };

    public static T? Load<T>(string file)
    {
        try
        {
            var path = Path.Combine(Directory, file);
            if (!File.Exists(path)) return default;
            return JsonSerializer.Deserialize<T>(File.ReadAllText(path), JsonOptions);
        }
        catch
        {
            return default;
        }
    }

    public static void Save<T>(string file, T value)
    {
        try
        {
            System.IO.Directory.CreateDirectory(Directory);
            File.WriteAllText(Path.Combine(Directory, file), JsonSerializer.Serialize(value, JsonOptions));
        }
        catch
        {
            // 状态写失败不应让应用崩溃
        }
    }
}

internal sealed class SettingsStore
{
    private const string File = "settings.json";
    public bool ExistsOnDisk => System.IO.File.Exists(Path.Combine(StorePaths.Directory, File));

    public AppSettings Load() => StorePaths.Load<AppSettings>(File) ?? new AppSettings();
    public void Save(AppSettings settings) => StorePaths.Save(File, settings);
}

internal sealed class StateStore
{
    private const string File = "state.json";
    private static readonly string DateFormat = "yyyy-MM-dd";

    public DailyState Load()
    {
        var today = DateTime.Today.ToString(DateFormat, CultureInfo.InvariantCulture);
        var state = StorePaths.Load<DailyState>(File);
        if (state == null || state.Date != today)
        {
            state = new DailyState { Date = today };
            Save(state);
        }
        return state;
    }

    public void Save(DailyState state) => StorePaths.Save(File, state);

    public DailyState Update(Action<DailyState> mutate)
    {
        var state = Load();
        mutate(state);
        Save(state);
        return state;
    }
}

// ───────────────────────────── 日程生成 ─────────────────────────────

public enum Posture
{
    Sitting,
    Standing,
    Active,
    Resting,
}

internal static class PostureText
{
    public static string Of(Posture p) => p switch
    {
        Posture.Sitting => "🪑 端坐",
        Posture.Standing => "🧍 站立",
        Posture.Active => "🚶 活动",
        _ => "☕ 休息",
    };
}

public class ReminderEvent
{
    public int Hour { get; }
    public int Minute { get; }
    public string Type { get; }
    public string? Extra { get; }
    public Posture? Posture { get; }

    public ReminderEvent(int hour, int minute, string type, string? extra, Posture? posture)
    {
        Hour = hour; Minute = minute; Type = type; Extra = extra; Posture = posture;
    }

    public ReminderEvent(int minuteOfDay, string type, string? extra, Posture? posture)
        : this(minuteOfDay / 60, minuteOfDay % 60, type, extra, posture) { }

    public string Key => $"{Hour:00}:{Minute:00}-{Type}";
    public int MinuteOfDay => Hour * 60 + Minute;
}

internal static class ScheduleBuilder
{
    public static List<ReminderEvent> Build(AppSettings s)
    {
        var events = new List<ReminderEvent>();
        int standInterval = Math.Max(s.StandIntervalMinutes, 10);
        int sitDuration = Math.Max(s.SitDurationMinutes, 5);
        int waterInterval = Math.Max(s.WaterEyeIntervalMinutes, 10);

        var periods = s.WorkPeriods.OrderBy(p => p.StartHour).ToList();

        foreach (var period in periods)
        {
            int start = Math.Max(period.StartHour, 0) * 60;
            int end = Math.Max(period.EndHour, period.StartHour + 1) * 60;
            if (end <= start) continue;

            events.Add(new ReminderEvent(start, "start", period.Name, HealthReminder.Posture.Sitting));

            // 喝水/护眼：从时段起点每 waterInterval 分钟一次（与坐站循环独立）
            for (int t = start + waterInterval; t < end; t += waterInterval)
            {
                events.Add(new ReminderEvent(t, "water_eye", null, null));
            }

            // 坐站循环：坐 standInterval 分钟 → 站 sitDuration 分钟 → 循环
            int cursor = start;
            bool isStandingPhase = false;
            while (true)
            {
                cursor += isStandingPhase ? sitDuration : standInterval;
                if (cursor >= end) break;
                events.Add(new ReminderEvent(
                    cursor,
                    isStandingPhase ? "sit" : (s.HasStandingDesk ? "stand" : "walk"),
                    null,
                    isStandingPhase ? HealthReminder.Posture.Sitting
                        : (s.HasStandingDesk ? HealthReminder.Posture.Standing : HealthReminder.Posture.Active)));
                isStandingPhase = !isStandingPhase;
            }
        }

        if (periods.Count > 0)
        {
            foreach (var period in periods.Take(periods.Count - 1))
            {
                int end = Math.Max(period.EndHour, period.StartHour + 1) * 60;
                if (end >= 24 * 60) continue;
                string breakType = end <= 13 * 60 ? "break_noon" : "break_evening";
                events.Add(new ReminderEvent(end, breakType, period.Name, HealthReminder.Posture.Resting));
            }

            var last = periods[^1];
            int lastEnd = Math.Max(last.EndHour, last.StartHour + 1) * 60;
            string lastBreakType = lastEnd >= 21 * 60 ? "end"
                : lastEnd <= 13 * 60 ? "break_noon"
                : "break_evening";
            events.Add(new ReminderEvent(lastEnd, lastBreakType, last.Name, HealthReminder.Posture.Resting));
        }

        return events.OrderBy(e => e.MinuteOfDay).ToList();
    }

    public static Posture PostureAt(List<ReminderEvent> events, int minuteOfDay)
    {
        Posture posture = HealthReminder.Posture.Resting;
        foreach (var e in events)
        {
            if (e.MinuteOfDay <= minuteOfDay && e.Posture.HasValue) posture = e.Posture.Value;
        }
        return posture;
    }
}

// ───────────────────────────── 提醒配置（八位动物伙伴） ─────────────────────────────

public class ReminderConfig
{
    public string Emoji { get; init; } = "";
    public string Animal { get; init; } = "";
    public string Title { get; init; } = "";
    public string Subtitle { get; init; } = "";
    public string CuteLine { get; init; } = "";
    public string[] Items { get; init; } = Array.Empty<string>();
    public bool ShowsWater { get; init; }
    public bool ShowsSummary { get; init; }
}

internal static class ReminderConfigs
{
    public static readonly Dictionary<string, ReminderConfig> All = new()
    {
        ["start"] = new ReminderConfig
        {
            Emoji = "🪑", Animal = "🐨", Title = "工作开始", Subtitle = "调整到正确坐姿",
            CuteLine = "小考拉帮你把姿势摆好啦～",
            Items = new[]
            {
                "双脚平放地面，膝盖 90°",
                "腰靠顶住腰椎（腰带位置往上 5cm）",
                "眼睛对准屏幕中心（不是上沿）",
                "视距保持 75–90cm",
            },
        },
        ["water_eye"] = new ReminderConfig
        {
            Emoji = "💧", Animal = "🐧", Title = "喝水 + 眼睛休息", Subtitle = "定时一次（必做）",
            CuteLine = "小企鹅陪你去喝口水～",
            Items = new[]
            {
                "站起来喝一小杯水（小口慢饮）",
                "看 6 米外的物体 20 秒（20-20-20）",
                "顺便做几个收下巴动作",
            },
            ShowsWater = true,
        },
        ["stand"] = new ReminderConfig
        {
            Emoji = "🧍", Animal = "🦒", Title = "切换到站立", Subtitle = "坐够啦，该站一站",
            CuteLine = "长颈鹿说：像我一样站直一点～",
            Items = new[]
            {
                "桌面升到站立高度（手肘 90°）",
                "做收下巴 × 10 次",
                "做猫牛式 × 10 次（扶桌）",
                "做肩绕环 × 5 次（前 + 后）",
            },
        },
        ["walk"] = new ReminderConfig
        {
            Emoji = "🚶", Animal = "🐕", Title = "起来走动一下", Subtitle = "没有升降桌也没关系",
            CuteLine = "小狗催你出去遛一遛啦～",
            Items = new[]
            {
                "离开椅子走动 3–5 分钟",
                "接一杯水慢慢喝",
                "看看远处，让眼睛休息",
                "顺便做几个收下巴动作",
            },
            ShowsWater = true,
        },
        ["sit"] = new ReminderConfig
        {
            Emoji = "🪑", Animal = "🐯", Title = "切换到坐姿", Subtitle = "站了一会儿啦",
            CuteLine = "小老虎提醒你坐回正确姿势～",
            Items = new[] { "桌面降到坐姿高度", "调整腰靠位置", "双脚平放，膝盖 90°" },
        },
        ["break_noon"] = new ReminderConfig
        {
            Emoji = "🍱", Animal = "🐹", Title = "上午工作结束", Subtitle = "午间休息",
            CuteLine = "小仓鼠也去吃饭啦，你也要好好休息～",
            Items = new[]
            {
                "离开屏幕，让眼睛充分休息",
                "站起来走 5 分钟",
                "轻柔活动颈肩和腰背",
                "午饭后不要立即久坐",
            },
        },
        ["break_evening"] = new ReminderConfig
        {
            Emoji = "🍽️", Animal = "🐰", Title = "这段工作结束", Subtitle = "休息一下",
            CuteLine = "小兔子蹦跳着说：休息时间到啦～",
            Items = new[]
            {
                "离开屏幕，让眼睛充分休息",
                "站起来走 5 分钟",
                "放松颈肩和腰背",
            },
        },
        ["end"] = new ReminderConfig
        {
            Emoji = "🌙", Animal = "🦉", Title = "今日工作结束", Subtitle = "统计 + 拉伸",
            CuteLine = "小猫头鹰说：今天辛苦啦，早点休息～",
            Items = new[]
            {
                "站起来走 5 分钟",
                "做一组拉伸（特别是腰）",
                "晚上不要立即躺下，1 小时后再睡",
            },
            ShowsWater = true,
            ShowsSummary = true,
        },
    };
}

public record ReminderRequest(Guid Id, string Type, string? Extra, string Date);

// ───────────────────────────── 提醒弹窗 ─────────────────────────────

internal sealed class ReminderForm : Form
{
    public enum Action { Done, Snooze, Skip }

    private readonly ReminderRequest _request;
    private readonly ReminderConfig _config;
    private readonly StateStore _stateStore;
    private readonly int _waterTargetML;
    private readonly int _cupSizeML;
    private readonly Action? _onAction;

    private readonly List<CheckBox> _checkboxes = new();
    private readonly Font _uiFont = new("Microsoft YaHei UI", 9.5F);
    private readonly Font _emojiFont = new("Segoe UI Emoji", 24F);
    private Button _doneButton = null!;
    private Label _hintLabel = null!;
    private Label? _waterLabel;
    private ProgressBar? _waterProgress;
    private bool _allowClose;

    public ReminderForm(
        ReminderRequest request,
        ReminderConfig config,
        StateStore stateStore,
        int waterTargetML,
        int cupSizeML,
        Action? onAction)
    {
        _request = request;
        _config = config;
        _stateStore = stateStore;
        _waterTargetML = waterTargetML;
        _cupSizeML = cupSizeML;
        _onAction = onAction;

        Text = config.Title;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        ControlBox = false;
        ShowInTaskbar = false;
        TopMost = true;
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = Palette.Background;
        Font = _uiFont;
        AutoScaleMode = AutoScaleMode.Dpi;

        BuildInterface();
    }

    /// <summary>跨日过期时静默关闭：不触发动作回调。</summary>
    public void SilentClose()
    {
        _allowClose = true;
        Close();
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if (!_allowClose) e.Cancel = true;
        base.OnFormClosing(e);
    }

    public void PresentReminder()
    {
        SystemSounds.Asterisk.Play();
        Show();
        Activate();
    }

    private void BuildInterface()
    {
        var flow = new FlowLayoutPanel
        {
            FlowDirection = FlowDirection.TopDown,
            WrapContents = false,
            AutoSize = true,
            AutoScroll = true,
            Dock = DockStyle.Fill,
            BackColor = Palette.Background,
            Padding = new Padding(0, 0, 0, 16),
        };
        Controls.Add(flow);

        int contentWidth = 536;

        // ── 标题栏：动物 + 标题 + 台词 ──
        var header = new Panel { Width = contentWidth, Height = 92, BackColor = Palette.TitleBar, Margin = new Padding(12, 12, 12, 4) };
        var animal = new Label
        {
            Text = _config.Animal,
            Font = _emojiFont,
            AutoSize = true,
            ForeColor = Palette.TitleText,
            Location = new Point(10, 14),
        };
        var suffix = _request.Extra is null ? "" : $"  ·  {_request.Extra}";
        var title = new Label
        {
            Text = $"{_config.Emoji}  {_config.Title}{suffix}",
            Font = new Font(_uiFont, FontStyle.Bold),
            ForeColor = Palette.TitleText,
            AutoSize = true,
            Location = new Point(84, 16),
        };
        var cute = new Label
        {
            Text = _config.CuteLine,
            Font = new Font(_uiFont, 8.5F),
            ForeColor = Palette.TitleSubtext,
            AutoSize = true,
            Location = new Point(86, 46),
        };
        header.Controls.AddRange(new Control[] { animal, title, cute });
        flow.Controls.Add(header);

        // ── 副标题 ──
        flow.Controls.Add(MakeLabel(_config.Subtitle, Palette.SecondaryText, new Padding(22, 2, 12, 2)));

        // ── 饮水 / 统计卡片 ──
        if (_config.ShowsWater || _config.ShowsSummary)
        {
            flow.Controls.Add(BuildWaterCard(contentWidth));
        }

        // ── 动作清单卡片 ──
        var card = new Panel
        {
            Width = contentWidth,
            BackColor = Palette.Card,
            Padding = new Padding(14, 12, 14, 12),
            Margin = new Padding(12, 8, 12, 4),
            AutoSize = true,
        };
        card.Paint += (s, e) =>
        {
            using var pen = new Pen(Palette.Border);
            e.Graphics.DrawRectangle(pen, 0, 0, card.Width - 1, card.Height - 1);
        };
        var cardFlow = new FlowLayoutPanel
        {
            FlowDirection = FlowDirection.TopDown,
            WrapContents = false,
            Dock = DockStyle.Fill,
            AutoSize = true,
            BackColor = Palette.Card,
        };
        card.Controls.Add(cardFlow);

        foreach (var item in _config.Items)
        {
            var checkbox = new CheckBox
            {
                Text = item,
                Font = _uiFont,
                ForeColor = Palette.Text,
                AutoSize = true,
                MaximumSize = new Size(contentWidth - 32, 0),
                Margin = new Padding(0, 4, 0, 4),
            };
            checkbox.CheckedChanged += (s, e) => ChecksChanged();
            _checkboxes.Add(checkbox);
            cardFlow.Controls.Add(checkbox);
        }
        flow.Controls.Add(card);

        // ── 提示文字 ──
        _hintLabel = MakeLabel("请勾选做过的动作，然后点“完成了”", Palette.SecondaryText, new Padding(12, 4, 12, 2));
        _hintLabel.Width = contentWidth;
        _hintLabel.TextAlign = ContentAlignment.MiddleCenter;
        flow.Controls.Add(_hintLabel);

        // ── 按钮行 ──
        var buttons = new FlowLayoutPanel
        {
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = false,
            AutoSize = true,
            Margin = new Padding(12, 4, 12, 0),
            BackColor = Palette.Background,
        };
        buttons.Controls.Add(MakeButton("跳过", Skip, flat: true));
        if (_config.ShowsWater)
        {
            buttons.Controls.Add(MakeButton($"💧 +1 杯（{_cupSizeML}ml）", AddCup, flat: true));
        }
        buttons.Controls.Add(MakeButton("⏰ 5 分钟后再提醒", Snooze, flat: true));
        _doneButton = MakeButton("✓ 完成了", Done, flat: false);
        _doneButton.Enabled = false;
        buttons.Controls.Add(_doneButton);
        flow.Controls.Add(buttons);

        // 依据内容计算窗口高度
        int height = flow.VerticalScroll.Minimum + flow.DisplayRectangle.Height + 24;
        ClientSize = new Size(580, Math.Clamp(height, 420, 900));
    }

    private Control BuildWaterCard(int width)
    {
        var state = _stateStore.Load();
        var card = new Panel
        {
            Width = width,
            BackColor = Palette.Card,
            Padding = new Padding(14, 10, 14, 10),
            Margin = new Padding(12, 8, 12, 4),
            AutoSize = true,
        };
        var inner = new FlowLayoutPanel
        {
            FlowDirection = FlowDirection.TopDown,
            WrapContents = false,
            Dock = DockStyle.Fill,
            AutoSize = true,
            BackColor = Palette.Card,
        };
        card.Controls.Add(inner);

        inner.Controls.Add(MakeLabel(
            _config.ShowsSummary ? "今日统计" : "今日饮水",
            Palette.Text,
            new Padding(0, 0, 0, 4),
            bold: true));

        _waterLabel = MakeLabel("", Palette.Text, new Padding(0, 0, 0, 6));
        inner.Controls.Add(_waterLabel);

        _waterProgress = new ProgressBar
        {
            Width = width - 32,
            Minimum = 0,
            Maximum = Math.Max(_waterTargetML, 1),
            Height = 18,
        };
        inner.Controls.Add(_waterProgress);

        if (_config.ShowsSummary)
        {
            inner.Controls.Add(MakeLabel(
                $"完成的提醒：{state.Done} 个    推迟：{state.Snoozed} 个    跳过：{state.Skipped} 个",
                Palette.SecondaryText,
                new Padding(0, 6, 0, 0)));
        }

        RefreshWater();
        return card;
    }

    private void RefreshWater()
    {
        var state = _stateStore.Load();
        int percent = Math.Min(state.WaterMl * 100 / Math.Max(_waterTargetML, 1), 100);
        if (_waterLabel != null) _waterLabel.Text = $"{state.WaterMl} / {_waterTargetML} ml  ({percent}%)";
        if (_waterProgress != null) _waterProgress.Value = Math.Min(state.WaterMl, _waterTargetML);
    }

    private static Label MakeLabel(string text, Color color, Padding margin, bool bold = false)
    {
        return new Label
        {
            Text = text,
            ForeColor = color,
            AutoSize = true,
            Margin = margin,
            Font = new Font("Microsoft YaHei UI", 9.5F, bold ? FontStyle.Bold : FontStyle.Regular),
        };
    }

    private Button MakeButton(string text, EventHandler onClick, bool flat)
    {
        var button = new Button
        {
            Text = text,
            AutoSize = true,
            Padding = new Padding(10, 4, 10, 4),
            Margin = new Padding(4, 4, 4, 4),
            FlatStyle = FlatStyle.Flat,
            BackColor = flat ? Palette.Card : Palette.Primary,
            ForeColor = flat ? Palette.Text : Color.White,
            Font = _uiFont,
            Cursor = Cursors.Hand,
        };
        button.FlatAppearance.BorderSize = 1;
        button.FlatAppearance.BorderColor = Palette.Border;
        button.Click += onClick;
        return button;
    }

    private void ChecksChanged()
    {
        int checkedCount = _checkboxes.Count(c => c.Checked);
        bool allChecked = _checkboxes.Count > 0 && checkedCount == _checkboxes.Count;
        _doneButton.Enabled = allChecked;
        _hintLabel.Text = $"已完成 {checkedCount} / {_checkboxes.Count}";
        _hintLabel.ForeColor = allChecked ? Palette.Success : Palette.SecondaryText;
    }

    private void AddCup(object? sender, EventArgs e)
    {
        _stateStore.Update(s => s.WaterMl += _cupSizeML);
        RefreshWater();
        _hintLabel.Text = $"已记录 +{_cupSizeML} ml";
        _hintLabel.ForeColor = Palette.Success;
    }

    private void Done(object? sender, EventArgs e)
    {
        if (!_checkboxes.All(c => c.Checked)) return;
        CloseAndReport(Action.Done);
    }

    private void Snooze(object? sender, EventArgs e) => CloseAndReport(Action.Snooze);
    private void Skip(object? sender, EventArgs e) => CloseAndReport(Action.Skip);

    private void CloseAndReport(Action action)
    {
        _allowClose = true;
        Close();
        _onAction?.Invoke(action);
    }
}

// ───────────────────────────── 设置窗口（首次运行初始化） ─────────────────────────────

internal sealed class SettingsForm : Form
{
    public event Action<AppSettings>? Saved;

    private readonly bool _isFirstRun;
    private AppSettings _settings;
    private readonly List<(ComboBox start, ComboBox end)> _periodRows = new();
    private CheckBox _standingDeskToggle = null!;
    private NumericUpDown _standInterval = null!;
    private NumericUpDown _sitDuration = null!;
    private NumericUpDown _waterInterval = null!;
    private NumericUpDown _waterTarget = null!;
    private NumericUpDown _cupSize = null!;

    public SettingsForm(AppSettings settings, bool isFirstRun)
    {
        _settings = settings;
        _isFirstRun = isFirstRun;

        Text = isFirstRun ? "欢迎使用 🐣 初始设置" : "⚙️ 设置";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = Palette.Background;
        Font = new Font("Microsoft YaHei UI", 9.5F);
        ClientSize = new Size(560, 620);
        AutoScaleMode = AutoScaleMode.Dpi;

        BuildInterface();
    }

    private void BuildInterface()
    {
        int y = 16;

        if (_isFirstRun)
        {
            var welcome = new Label
            {
                Text = "🐨 欢迎使用健康提醒！先花 1 分钟告诉我你的工作习惯吧～",
                ForeColor = Palette.Text,
                Font = new Font(Font, FontStyle.Bold),
                AutoSize = true,
                Location = new Point(24, y),
            };
            Controls.Add(welcome);
            y += 40;
        }

        Controls.Add(Section("🕘 工作时间段", ref y));
        foreach (var period in _settings.WorkPeriods)
        {
            Controls.Add(PeriodRow(period, ref y));
        }
        y += 10;

        Controls.Add(Section("🦒 站立方式", ref y));
        _standingDeskToggle = new CheckBox
        {
            Text = "我有升降桌（站立时可以在桌前工作）",
            ForeColor = Palette.Text,
            Checked = _settings.HasStandingDesk,
            AutoSize = true,
            Location = new Point(28, y),
        };
        Controls.Add(_standingDeskToggle);
        y += 36;

        Controls.Add(Section("⏰ 提醒节奏与饮水", ref y));
        _standInterval = NumberField(_settings.StandIntervalMinutes, 10, 120);
        _sitDuration = NumberField(_settings.SitDurationMinutes, 5, 60);
        _waterInterval = NumberField(_settings.WaterEyeIntervalMinutes, 10, 120);
        _waterTarget = NumberField(_settings.DailyWaterTargetMl, 500, 4000);
        _cupSize = NumberField(_settings.CupSizeMl, 100, 500);

        Controls.Add(FieldRow("坐多久后提醒站立（分钟）", _standInterval, ref y));
        Controls.Add(FieldRow("每次站立多久（分钟）", _sitDuration, ref y));
        Controls.Add(FieldRow("喝水 / 护眼间隔（分钟）", _waterInterval, ref y));
        Controls.Add(FieldRow("每日饮水目标（ml）", _waterTarget, ref y));
        Controls.Add(FieldRow("一杯的容量（ml）", _cupSize, ref y));
        y += 8;

        var note = new Label
        {
            Text = "💡 提醒以护眼、站立走动和喝水为主，运动锻炼提醒已默认关闭。",
            ForeColor = Palette.SecondaryText,
            AutoSize = true,
            Location = new Point(28, y),
        };
        Controls.Add(note);
        y += 40;

        var save = new Button
        {
            Text = _isFirstRun ? "🚀 开始使用" : "保存",
            AutoSize = true,
            Padding = new Padding(16, 6, 16, 6),
            FlatStyle = FlatStyle.Flat,
            BackColor = Palette.Primary,
            ForeColor = Color.White,
            Font = new Font(Font, FontStyle.Bold),
            Location = new Point((ClientSize.Width - 140) / 2, y),
            Cursor = Cursors.Hand,
        };
        save.Click += (s, e) =>
        {
            ApplyFields();
            Saved?.Invoke(_settings);
            Close();
        };
        Controls.Add(save);
    }

    private Label Section(string text, ref int y)
    {
        var label = new Label
        {
            Text = text,
            ForeColor = Palette.Text,
            Font = new Font(Font, FontStyle.Bold),
            AutoSize = true,
            Location = new Point(24, y),
        };
        y += 32;
        return label;
    }

    private Control PeriodRow(WorkPeriod period, ref int y)
    {
        var row = new FlowLayoutPanel
        {
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = false,
            AutoSize = true,
            Location = new Point(28, y),
            BackColor = Palette.Background,
        };
        var start = HourPopup(period.StartHour);
        var end = HourPopup(period.EndHour);
        _periodRows.Add((start, end));

        row.Controls.Add(new Label { Text = $"{period.Name}   ", AutoSize = true, ForeColor = Palette.Text });
        row.Controls.Add(start);
        row.Controls.Add(new Label { Text = " 点到 ", AutoSize = true, ForeColor = Palette.SecondaryText });
        row.Controls.Add(end);
        row.Controls.Add(new Label { Text = " 点", AutoSize = true, ForeColor = Palette.SecondaryText });
        y += 36;
        return row;
    }

    private static ComboBox HourPopup(int selectedHour)
    {
        var combo = new ComboBox
        {
            DropDownStyle = ComboBoxStyle.DropDownList,
            Width = 76,
        };
        for (int hour = 0; hour <= 23; hour++)
        {
            combo.Items.Add($"{hour:00}:00");
        }
        combo.SelectedIndex = Math.Clamp(selectedHour, 0, 23);
        return combo;
    }

    private static NumericUpDown NumberField(int value, int min, int max)
    {
        return new NumericUpDown
        {
            Minimum = min,
            Maximum = max,
            Value = Math.Clamp(value, min, max),
            Width = 84,
        };
    }

    private Control FieldRow(string title, NumericUpDown field, ref int y)
    {
        var row = new FlowLayoutPanel
        {
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = false,
            AutoSize = true,
            Location = new Point(28, y),
            BackColor = Palette.Background,
        };
        row.Controls.Add(new Label { Text = title, AutoSize = true, ForeColor = Palette.Text, Width = 220 });
        row.Controls.Add(field);
        y += 34;
        return row;
    }

    private void ApplyFields()
    {
        for (int i = 0; i < _settings.WorkPeriods.Count && i < _periodRows.Count; i++)
        {
            _settings.WorkPeriods[i].StartHour = _periodRows[i].start.SelectedIndex;
            _settings.WorkPeriods[i].EndHour = _periodRows[i].end.SelectedIndex;
        }
        _settings.HasStandingDesk = _standingDeskToggle.Checked;
        _settings.StandIntervalMinutes = (int)_standInterval.Value;
        _settings.SitDurationMinutes = (int)_sitDuration.Value;
        _settings.WaterEyeIntervalMinutes = (int)_waterInterval.Value;
        _settings.DailyWaterTargetMl = (int)_waterTarget.Value;
        _settings.CupSizeMl = (int)_cupSize.Value;
    }
}

// ───────────────────────────── 主应用（托盘 + 调度） ─────────────────────────────

internal sealed class App : ApplicationContext
{
    private readonly StateStore _stateStore = new();
    private readonly SettingsStore _settingsStore = new();
    private AppSettings _settings = new();
    private List<ReminderEvent> _schedule = new();

    private NotifyIcon _trayIcon = null!;
    private readonly System.Windows.Forms.Timer _refreshTimer = new() { Interval = 5000 };
    private readonly System.Windows.Forms.Timer _scheduleTimer = new() { Interval = 15000 };

    private readonly List<ReminderRequest> _pendingReminders = new();
    private ReminderForm? _currentForm;
    private ReminderRequest? _currentRequest;
    private readonly List<System.Windows.Forms.Timer> _snoozeTimers = new();

    private readonly HashSet<string> _firedEventKeys = new();
    private string _firedDate = "";
    private DateTime? _lastScheduleCheck;

    private SettingsForm? _settingsForm;
    private static readonly string DateFormat = "yyyy-MM-dd";
    private static string Today => DateTime.Today.ToString(DateFormat, CultureInfo.InvariantCulture);

    public App()
    {
        _settings = _settingsStore.Load();
        _schedule = ScheduleBuilder.Build(_settings);

        BuildTray();

        _refreshTimer.Tick += (s, e) => RefreshTray();
        _scheduleTimer.Tick += (s, e) => CheckSchedule();
        _refreshTimer.Start();
        _scheduleTimer.Start();

        SystemEvents.PowerModeChanged += OnPowerModeChanged;
        SystemEvents.TimeChanged += OnSystemTimeChanged;

        RefreshTray();
        CheckSchedule();

        if (!_settingsStore.ExistsOnDisk)
        {
            // 首次运行：等消息循环启动后再弹初始化设置
            var defer = new System.Windows.Forms.Timer { Interval = 300 };
            defer.Tick += (s, e) =>
            {
                defer.Stop();
                defer.Dispose();
                OpenSettings();
            };
            defer.Start();
        }
    }

    private void OnPowerModeChanged(object? sender, PowerModeChangedEventArgs e)
    {
        if (e.Mode == PowerModes.Resume)
        {
            HandleDateBoundary();
            CheckSchedule();
        }
    }

    private void OnSystemTimeChanged(object? sender, EventArgs e)
    {
        HandleDateBoundary();
        CheckSchedule();
    }

    private static Icon BuildTrayIcon()
    {
        using var bmp = new Bitmap(32, 32);
        using (var g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using var body = new SolidBrush(Palette.Primary);
            g.FillEllipse(body, 4, 8, 24, 22);
            using var highlight = new SolidBrush(Color.FromArgb(0x9C, 0xBC, 0xD4));
            g.FillEllipse(highlight, 10, 13, 6, 10);
            g.FillEllipse(body, 12, 0, 8, 10);
        }
        return Icon.FromHandle(bmp.GetHicon());
    }

    private void BuildTray()
    {
        var menu = new ContextMenuStrip
        {
            BackColor = Palette.Card,
            Font = new Font("Microsoft YaHei UI", 9.5F),
        };
        menu.Items.Add(new ToolStripMenuItem("今日饮水 0 ml") { Enabled = false });
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("⚙️ 初始化 / 设置", null, (s, e) => OpenSettings());
        menu.Items.Add("📊 今日统计", null, (s, e) => Enqueue("end", "当前"));
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("💧 立即喝水提醒", null, (s, e) => Enqueue("water_eye"));
        menu.Items.Add("🧍 立即站立提醒", null, (s, e) => Enqueue(_settings.HasStandingDesk ? "stand" : "walk"));
        menu.Items.Add("🌙 立即收工统计", null, (s, e) => Enqueue("end"));
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("退出", null, (s, e) => ExitApp());

        _trayIcon = new NotifyIcon
        {
            Icon = BuildTrayIcon(),
            Text = "健康提醒",
            ContextMenuStrip = menu,
            Visible = true,
        };
        _trayIcon.DoubleClick += (s, e) => OpenSettings();
    }

    private void RefreshTray()
    {
        var state = _stateStore.Load();
        int cups = Math.Min(state.WaterMl / Math.Max(_settings.CupSizeMl, 50), _settings.MaxCups);
        var posture = ScheduleBuilder.PostureAt(_schedule, DateTime.Now.Hour * 60 + DateTime.Now.Minute);
        _trayIcon.Text = $"💧 {cups}/{_settings.MaxCups} · {PostureText.Of(posture)}";
        if (_trayIcon.ContextMenuStrip?.Items.Count > 0)
        {
            _trayIcon.ContextMenuStrip.Items[0].Text = $"今日饮水 {state.WaterMl}/{_settings.DailyWaterTargetMl} ml";
        }
    }

    private void OpenSettings()
    {
        if (_settingsForm is { IsDisposed: false })
        {
            _settingsForm.Activate();
            return;
        }
        _settingsForm = new SettingsForm(_settings, isFirstRun: !_settingsStore.ExistsOnDisk);
        _settingsForm.Saved += updated =>
        {
            _settings = updated;
            _settingsStore.Save(updated);
            _schedule = ScheduleBuilder.Build(_settings);
            _firedEventKeys.Clear();
            _lastScheduleCheck = null;
            RefreshTray();
        };
        _settingsForm.Show();
        _settingsForm.Activate();
    }

    // ── 提醒队列（同一天内一次只显示一个） ──

    private void Enqueue(string type, string? extra = null)
    {
        _pendingReminders.Add(new ReminderRequest(Guid.NewGuid(), type, extra, Today));
        PresentNextReminder();
    }

    private void PresentNextReminder()
    {
        string today = Today;
        _pendingReminders.RemoveAll(r => r.Date != today);
        if (_currentForm is { IsDisposed: false } || _pendingReminders.Count == 0) return;

        var request = _pendingReminders[0];
        _pendingReminders.RemoveAt(0);
        if (!ReminderConfigs.All.TryGetValue(request.Type, out var config))
        {
            PresentNextReminder();
            return;
        }

        var form = new ReminderForm(
            request, config, _stateStore,
            _settings.DailyWaterTargetMl, _settings.CupSizeMl,
            action => Handle(action, request));
        _currentRequest = request;
        _currentForm = form;
        form.PresentReminder();
    }

    private void Handle(ReminderForm.Action action, ReminderRequest request)
    {
        if (_currentRequest?.Id != request.Id) return; // 过期回调直接丢弃

        _currentForm = null;
        _currentRequest = null;

        if (request.Date != Today)
        {
            // 昨日的提醒今天才回应：不计入今日统计
            HandleDateBoundary();
            PresentNextReminder();
            return;
        }

        switch (action)
        {
            case ReminderForm.Action.Done:
                _stateStore.Update(s =>
                {
                    s.Done += 1;
                    if (request.Type == "water_eye") s.WaterMl += 200;
                });
                break;
            case ReminderForm.Action.Skip:
                _stateStore.Update(s => s.Skipped += 1);
                break;
            case ReminderForm.Action.Snooze:
                _stateStore.Update(s => s.Snoozed += 1);
                var timer = new System.Windows.Forms.Timer { Interval = 5 * 60 * 1000 };
                timer.Tick += (s, e) =>
                {
                    timer.Stop();
                    _snoozeTimers.Remove(timer);
                    if (request.Date != Today) return; // 跨日的推迟不再弹出
                    Enqueue(request.Type, request.Extra);
                };
                _snoozeTimers.Add(timer);
                timer.Start();
                break;
        }

        RefreshTray();
        PresentNextReminder();
    }

    // ── 跨日清理：昨日的窗口/队列/推迟全部过期 ──

    private void HandleDateBoundary()
    {
        string today = Today;
        bool staleCurrent = _currentRequest is { } cr && cr.Date != today;
        bool stalePending = _pendingReminders.Any(r => r.Date != today);
        if (_firedDate == today && !staleCurrent && !stalePending) return;

        if (staleCurrent)
        {
            if (_currentForm is { IsDisposed: false }) _currentForm.SilentClose();
            _currentForm = null;
            _currentRequest = null;
        }
        _pendingReminders.RemoveAll(r => r.Date != today);
        foreach (var timer in _snoozeTimers) timer.Stop();
        _snoozeTimers.Clear();
        _firedDate = today;
        _firedEventKeys.Clear();
        _lastScheduleCheck = null;
        PresentNextReminder();
    }

    // ── 定时调度（含 5 分钟补弹窗口） ──

    private void CheckSchedule()
    {
        HandleDateBoundary();

        var now = DateTime.Now;
        string today = now.ToString(DateFormat, CultureInfo.InvariantCulture);
        if (_firedDate != today)
        {
            _firedDate = today;
            _firedEventKeys.Clear();
            _lastScheduleCheck = null;
        }

        TimeSpan grace = TimeSpan.FromMinutes(5);
        var lowerBound = (_lastScheduleCheck ?? now.AddSeconds(-15));
        if (now - lowerBound > grace) lowerBound = now - grace;

        int nowMinute = now.Hour * 60 + now.Minute;
        foreach (var ev in _schedule)
        {
            if (ev.MinuteOfDay > nowMinute) continue;
            var eventTime = now.Date.AddMinutes(ev.MinuteOfDay);
            if (eventTime <= lowerBound || eventTime > now) continue;
            if (_firedEventKeys.Contains(ev.Key)) continue;
            _firedEventKeys.Add(ev.Key);
            Enqueue(ev.Type, ev.Extra);
        }
        _lastScheduleCheck = now;
        RefreshTray();
    }

    private void ExitApp()
    {
        _refreshTimer.Stop();
        _scheduleTimer.Stop();
        foreach (var timer in _snoozeTimers) timer.Stop();
        SystemEvents.PowerModeChanged -= OnPowerModeChanged;
        SystemEvents.TimeChanged -= OnSystemTimeChanged;
        _trayIcon.Visible = false;
        _trayIcon.Dispose();
        ExitThread();
    }
}

// ───────────────────────────── 自测 ─────────────────────────────

internal static class SelfTest
{
    public static void Run()
    {
        var settings = new AppSettings();
        var events = ScheduleBuilder.Build(settings);

        // 事件按时间升序
        for (int i = 1; i < events.Count; i++)
        {
            if (events[i].MinuteOfDay < events[i - 1].MinuteOfDay)
                throw new Exception($"schedule not sorted at {events[i].Key}");
        }

        // 三个时段的开始事件
        foreach (var (start, name) in new[] { (600, "上午"), (840, "下午"), (1200, "晚间") })
        {
            if (!events.Any(e => e.MinuteOfDay == start && e.Type == "start" && e.Extra == name))
                throw new Exception($"missing start event {name}@{start}");
        }

        // 首个站立发生在 10:40
        if (!events.Any(e => e.MinuteOfDay == 640 && e.Type == "stand"))
            throw new Exception("missing stand event at 10:40");

        // 首个喝水发生在 10:30
        if (!events.Any(e => e.MinuteOfDay == 630 && e.Type == "water_eye"))
            throw new Exception("missing water event at 10:30");

        // 午休 / 晚休 / 收工
        if (!events.Any(e => e.MinuteOfDay == 720 && e.Type == "break_noon"))
            throw new Exception("missing break_noon at 12:00");
        if (!events.Any(e => e.MinuteOfDay == 1140 && e.Type == "break_evening"))
            throw new Exception("missing break_evening at 19:00");
        if (!events.Any(e => e.MinuteOfDay == 1380 && e.Type == "end"))
            throw new Exception("missing end at 23:00");

        // 无升降桌时 stand 变成 walk
        settings.HasStandingDesk = false;
        var walkEvents = ScheduleBuilder.Build(settings);
        if (walkEvents.Any(e => e.Type == "stand")) throw new Exception("stand should become walk without desk");
        if (!walkEvents.Any(e => e.Type == "walk")) throw new Exception("walk missing without desk");
        settings.HasStandingDesk = true;

        // 姿势边界（默认 40 坐/20 站循环）
        var cases = new (int minute, Posture expected)[]
        {
            (0, Posture.Resting), (599, Posture.Resting), (600, Posture.Sitting),
            (630, Posture.Sitting), (640, Posture.Standing), (660, Posture.Sitting),
            (700, Posture.Standing), (719, Posture.Standing), (720, Posture.Resting),
            (839, Posture.Resting), (840, Posture.Sitting), (880, Posture.Standing),
            (900, Posture.Sitting), (940, Posture.Standing), (1060, Posture.Standing),
            (1139, Posture.Sitting), (1140, Posture.Resting), (1200, Posture.Sitting),
            (1240, Posture.Standing), (1379, Posture.Standing), (1380, Posture.Resting),
        };
        foreach (var (minute, expected) in cases)
        {
            var actual = ScheduleBuilder.PostureAt(events, minute);
            if (actual != expected)
                throw new Exception($"posture test failed at {minute / 60}:{minute % 60}: expected {expected}, got {actual}");
        }

        Console.WriteLine("schedule & posture tests passed");
    }
}
