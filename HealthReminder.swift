import Cocoa

private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: 1
        )
    }
}

private enum Palette {
    static let background = NSColor(hex: 0xF2EDE4)
    static let card = NSColor(hex: 0xFAF6EE)
    static let border = NSColor(hex: 0xD4CCBC)
    static let primary = NSColor(hex: 0x5B7C99)
    static let titleBar = NSColor(hex: 0x3A5266)
    static let success = NSColor(hex: 0x7BA05B)
    static let text = NSColor(hex: 0x2C2825)
    static let secondaryText = NSColor(hex: 0x6B6359)
}

private enum Posture: String {
    case sitting = "🪑 端坐"
    case standing = "🧍 站立"
    case active = "🚶 活动"
    case resting = "☕ 休息"
}

private struct ReminderEvent {
    let hour: Int
    let minute: Int
    let type: String
    let extra: String?
    let posture: Posture?

    init(hour: Int, minute: Int, type: String, extra: String?, posture: Posture?) {
        self.hour = hour
        self.minute = minute
        self.type = type
        self.extra = extra
        self.posture = posture
    }

    init(minuteOfDay: Int, type: String, extra: String?, posture: Posture?) {
        self.init(
            hour: minuteOfDay / 60,
            minute: minuteOfDay % 60,
            type: type,
            extra: extra,
            posture: posture
        )
    }

    var key: String { String(format: "%02d:%02d-%@", hour, minute, type) }
    var minuteOfDay: Int { hour * 60 + minute }
}


private struct ReminderRequest {
    let id = UUID()
    let type: String
    let extra: String?
    let date: String
}

private struct ReminderConfig {
    let emoji: String
    let animal: String
    let title: String
    let subtitle: String
    let cuteLine: String
    let items: [String]
    var showsWater = false
    var showsSummary = false
}


private struct DailyState {
    var date: String
    var waterML: Int
    var done: Int
    var skipped: Int
    var snoozed: Int
}

private final class StateStore {
    private let path = NSString(string: "~/.health_reminder/state.json").expandingTildeInPath
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    func load() -> DailyState {
        let today = dateFormatter.string(from: Date())
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["date"] as? String == today else {
            let state = DailyState(date: today, waterML: 0, done: 0, skipped: 0, snoozed: 0)
            save(state)
            return state
        }

        let stats = object["stats"] as? [String: Any] ?? [:]
        return DailyState(
            date: today,
            waterML: object["water_ml"] as? Int ?? 0,
            done: stats["done"] as? Int ?? 0,
            skipped: stats["skipped"] as? Int ?? 0,
            snoozed: stats["snoozed"] as? Int ?? 0
        )
    }

    func save(_ state: DailyState) {
        let object: [String: Any] = [
            "date": state.date,
            "water_ml": state.waterML,
            "stats": [
                "done": state.done,
                "skipped": state.skipped,
                "snoozed": state.snoozed,
            ],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted]) else {
            return
        }
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: url, options: .atomic)
    }

    func update(_ mutation: (inout DailyState) -> Void) -> DailyState {
        var state = load()
        mutation(&state)
        save(state)
        return state
    }
}

private struct WorkPeriod: Codable, Equatable {
    var name: String
    var startHour: Int
    var endHour: Int
}

private struct AppSettings: Codable {
    var workPeriods = [
        WorkPeriod(name: "上午", startHour: 10, endHour: 12),
        WorkPeriod(name: "下午", startHour: 14, endHour: 19),
        WorkPeriod(name: "晚间", startHour: 20, endHour: 23),
    ]
    var hasStandingDesk = true
    var standIntervalMinutes = 40
    var sitDurationMinutes = 20
    var waterEyeIntervalMinutes = 30
    var dailyWaterTargetML = 1500
    var cupSizeML = 250
    var showExerciseReminder = false

    var maxCups: Int { max(dailyWaterTargetML / max(cupSizeML, 50), 1) }
}

private final class SettingsStore {
    private let path = NSString(string: "~/.health_reminder/settings.json").expandingTildeInPath

    var existsOnDisk: Bool { FileManager.default.fileExists(atPath: path) }

    func load() -> AppSettings {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return settings
    }

    func save(_ settings: AppSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: url, options: .atomic)
    }
}


private final class ReminderPanelController: NSWindowController, NSWindowDelegate {
    enum Action {
        case done
        case snooze
        case skip
    }

    private let request: ReminderRequest
    private let config: ReminderConfig
    private let stateStore: StateStore
    private let waterTargetML: Int
    private let cupSizeML: Int
    private let onAction: (Action) -> Void
    private var checkboxes: [NSButton] = []
    private var doneButton: NSButton!
    private var hintLabel: NSTextField!
    private var waterLabel: NSTextField?
    private var waterProgress: NSProgressIndicator?

    init(
        request: ReminderRequest,
        config: ReminderConfig,
        stateStore: StateStore,
        waterTargetML: Int,
        cupSizeML: Int,
        onAction: @escaping (Action) -> Void
    ) {
        self.request = request
        self.config = config
        self.stateStore = stateStore
        self.waterTargetML = waterTargetML
        self.cupSizeML = cupSizeML
        self.onAction = onAction

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 560),
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = config.title
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true

        super.init(window: panel)
        panel.delegate = self
        buildInterface()
    }

    required init?(coder: NSCoder) { nil }

    func windowShouldClose(_ sender: NSWindow) -> Bool { false }

    func present() {
        guard let window else { return }
        NSSound(named: "Glass")?.play()
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func dismissSilently() {
        window?.orderOut(nil)
    }

    private func buildInterface() {
        guard let window else { return }
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Palette.background.cgColor
        window.contentView = root

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 18, right: 0)
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        let titleView = NSView()
        titleView.wantsLayer = true
        titleView.layer?.backgroundColor = Palette.titleBar.cgColor
        titleView.translatesAutoresizingMaskIntoConstraints = false
        titleView.heightAnchor.constraint(equalToConstant: 92).isActive = true

        let animal = label(config.animal, size: 44, color: NSColor(hex: 0xF5F0E6))

        animal.translatesAutoresizingMaskIntoConstraints = false
        titleView.addSubview(animal)

        let suffix = request.extra.map { "  ·  \($0)" } ?? ""
        let title = label("\(config.emoji)  \(config.title)\(suffix)", size: 19, weight: .bold, color: NSColor(hex: 0xF5F0E6))
        title.translatesAutoresizingMaskIntoConstraints = false
        titleView.addSubview(title)

        let cute = label(config.cuteLine, size: 12, color: NSColor(hex: 0xBFD0DE))
        cute.translatesAutoresizingMaskIntoConstraints = false
        titleView.addSubview(cute)

        NSLayoutConstraint.activate([
            animal.leadingAnchor.constraint(equalTo: titleView.leadingAnchor, constant: 20),
            animal.centerYAnchor.constraint(equalTo: titleView.centerYAnchor),
            title.leadingAnchor.constraint(equalTo: animal.trailingAnchor, constant: 12),
            title.trailingAnchor.constraint(lessThanOrEqualTo: titleView.trailingAnchor, constant: -20),
            title.topAnchor.constraint(equalTo: titleView.topAnchor, constant: 18),
            cute.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            cute.trailingAnchor.constraint(lessThanOrEqualTo: titleView.trailingAnchor, constant: -20),
            cute.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 4),
        ])
        stack.addArrangedSubview(titleView)
        titleView.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true


        let subtitle = label(config.subtitle, size: 13, color: Palette.secondaryText)
        addPadded(subtitle, to: stack, top: 2)

        if config.showsWater || config.showsSummary {
            addWaterSection(to: stack, includesStats: config.showsSummary)
        }

        let itemCard = NSStackView()
        itemCard.orientation = .vertical
        itemCard.alignment = .leading
        itemCard.spacing = 7
        itemCard.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        itemCard.wantsLayer = true
        itemCard.layer?.backgroundColor = Palette.card.cgColor
        itemCard.layer?.borderColor = Palette.border.cgColor
        itemCard.layer?.borderWidth = 1
        itemCard.layer?.cornerRadius = 6

        for item in config.items {
            let checkbox = NSButton(checkboxWithTitle: item, target: self, action: #selector(checksChanged))
            checkbox.font = NSFont.systemFont(ofSize: 13)
            checkbox.contentTintColor = Palette.text
            checkbox.setButtonType(.switch)
            checkbox.lineBreakMode = .byWordWrapping
            checkbox.cell?.wraps = true
            checkbox.widthAnchor.constraint(equalToConstant: 508).isActive = true
            checkboxes.append(checkbox)
            itemCard.addArrangedSubview(checkbox)
        }
        addPadded(itemCard, to: stack)

        hintLabel = label("请勾选做过的动作，然后点“完成了”", size: 11, color: Palette.secondaryText)
        hintLabel.alignment = .center
        hintLabel.widthAnchor.constraint(equalToConstant: 536).isActive = true
        addPadded(hintLabel, to: stack)

        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        buttons.distribution = .fill
        buttons.spacing = 10

        let skipButton = button("跳过", action: #selector(skip), emphasized: false)
        buttons.addArrangedSubview(skipButton)

        if config.showsWater {
            let cupButton = button("💧 +1 杯", action: #selector(addCup), emphasized: false)
            buttons.addArrangedSubview(cupButton)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        buttons.addArrangedSubview(spacer)
        buttons.addArrangedSubview(button("⏰ 5 分钟后再提醒", action: #selector(snooze), emphasized: false))

        doneButton = button("完成了", action: #selector(done), emphasized: true)
        doneButton.isEnabled = false
        buttons.addArrangedSubview(doneButton)
        addPadded(buttons, to: stack)

        stack.layoutSubtreeIfNeeded()
        let height = stack.fittingSize.height
        window.setContentSize(NSSize(width: 580, height: max(500, min(height, 760))))
    }

    private func addWaterSection(to stack: NSStackView, includesStats: Bool) {
        let state = stateStore.load()
        let card = NSStackView()
        card.orientation = .vertical
        card.alignment = .leading
        card.spacing = 8
        card.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        card.wantsLayer = true
        card.layer?.backgroundColor = Palette.card.cgColor
        card.layer?.borderColor = Palette.border.cgColor
        card.layer?.borderWidth = 1
        card.layer?.cornerRadius = 6

        let heading = label(includesStats ? "今日统计" : "今日饮水", size: 13, weight: .semibold, color: Palette.text)
        card.addArrangedSubview(heading)

        waterLabel = label("", size: 13, color: Palette.text)
        card.addArrangedSubview(waterLabel!)

        let progress = NSProgressIndicator()
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = Double(waterTargetML)

        progress.controlSize = .regular
        progress.widthAnchor.constraint(equalToConstant: 508).isActive = true
        waterProgress = progress
        card.addArrangedSubview(progress)

        if includesStats {
            let stats = label(
                "完成的提醒：\(state.done) 个    推迟：\(state.snoozed) 个    跳过：\(state.skipped) 个",
                size: 12,
                color: Palette.secondaryText
            )
            card.addArrangedSubview(stats)
        }

        refreshWater()
        addPadded(card, to: stack)
    }

    private func addPadded(_ view: NSView, to stack: NSStackView, top: CGFloat = 0) {
        let wrapper = NSView()
        wrapper.translatesAutoresizingMaskIntoConstraints = false
        view.translatesAutoresizingMaskIntoConstraints = false
        wrapper.addSubview(view)
        stack.addArrangedSubview(wrapper)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor, constant: 22),
            view.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor, constant: -22),
            view.topAnchor.constraint(equalTo: wrapper.topAnchor, constant: top),
            view.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
            wrapper.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    private func label(
        _ text: String,
        size: CGFloat,
        weight: NSFont.Weight = .regular,
        color: NSColor
    ) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = NSFont.systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.maximumNumberOfLines = 0
        field.lineBreakMode = .byWordWrapping
        return field
    }

    private func button(_ title: String, action: Selector, emphasized: Bool) -> NSButton {
        let control = NSButton(title: title, target: self, action: action)
        control.bezelStyle = .rounded
        control.controlSize = .large
        control.keyEquivalent = emphasized ? "\r" : ""
        if emphasized {
            control.contentTintColor = Palette.primary
        }
        return control
    }

    private func refreshWater() {
        let state = stateStore.load()
        let percent = min(state.waterML * 100 / max(waterTargetML, 1), 100)
        waterLabel?.stringValue = "\(state.waterML) / \(waterTargetML) ml  (\(percent)%)"
        waterProgress?.doubleValue = Double(min(state.waterML, waterTargetML))
    }


    @objc private func checksChanged() {
        let checked = checkboxes.filter { $0.state == .on }.count
        doneButton.isEnabled = checked == checkboxes.count
        hintLabel.stringValue = "已完成 \(checked) / \(checkboxes.count)"
        hintLabel.textColor = doneButton.isEnabled ? Palette.success : Palette.secondaryText
    }

    @objc private func addCup() {
        _ = stateStore.update { $0.waterML += cupSizeML }
        refreshWater()
        hintLabel.stringValue = "已记录 +\(cupSizeML) ml"
        hintLabel.textColor = Palette.success
    }


    @objc private func done() {
        guard checkboxes.allSatisfy({ $0.state == .on }) else { return }
        closeAndReport(.done)
    }

    @objc private func snooze() { closeAndReport(.snooze) }
    @objc private func skip() { closeAndReport(.skip) }

    private func closeAndReport(_ action: Action) {
        window?.orderOut(nil)
        onAction(action)
    }
}

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private var settings: AppSettings
    private let isFirstRun: Bool
    private let onSave: (AppSettings) -> Void
    private var workStartFields: [NSPopUpButton] = []
    private var workEndFields: [NSPopUpButton] = []
    private var periodStack: NSStackView!
    private var standingDeskToggle: NSButton!
    private var standIntervalField: NSTextField!
    private var sitDurationField: NSTextField!
    private var waterIntervalField: NSTextField!
    private var waterTargetField: NSTextField!
    private var cupSizeField: NSTextField!

    fileprivate init(
        settings: AppSettings,
        isFirstRun: Bool,
        onSave: @escaping (AppSettings) -> Void
    ) {

        self.settings = settings
        self.isFirstRun = isFirstRun
        self.onSave = onSave

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 640),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = isFirstRun ? "欢迎使用 🐣 初始设置" : "⚙️ 设置"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false

        super.init(window: panel)
        panel.delegate = self
        buildInterface()
    }

    required init?(coder: NSCoder) { nil }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        saveAndClose()
        return true
    }

    private func saveAndClose() {
        applyFields()
        onSave(settings)
    }

    private func applyFields() {
        for index in settings.workPeriods.indices where index < workStartFields.count {
            settings.workPeriods[index].startHour = workStartFields[index].selectedTag()
            settings.workPeriods[index].endHour = workEndFields[index].selectedTag()
        }

        settings.hasStandingDesk = standingDeskToggle.state == .on
        settings.standIntervalMinutes = clampInt(standIntervalField.stringValue, fallback: settings.standIntervalMinutes, minimum: 10, maximum: 120)
        settings.sitDurationMinutes = clampInt(sitDurationField.stringValue, fallback: settings.sitDurationMinutes, minimum: 5, maximum: 60)
        settings.waterEyeIntervalMinutes = clampInt(waterIntervalField.stringValue, fallback: settings.waterEyeIntervalMinutes, minimum: 10, maximum: 120)
        settings.dailyWaterTargetML = clampInt(waterTargetField.stringValue, fallback: settings.dailyWaterTargetML, minimum: 500, maximum: 4000)
        settings.cupSizeML = clampInt(cupSizeField.stringValue, fallback: settings.cupSizeML, minimum: 100, maximum: 500)
    }

    private func clampInt(_ text: String, fallback: Int, minimum: Int, maximum: Int) -> Int {
        let value = Int(text) ?? fallback
        return min(max(value, minimum), maximum)
    }

    private func buildInterface() {
        guard let window else { return }
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Palette.background.cgColor
        window.contentView = root

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        root.addSubview(scroll)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = stack

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            scroll.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -70),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.topAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.widthAnchor),
        ])

        if isFirstRun {
            let welcome = label("🐨 欢迎使用健康提醒！先花 1 分钟告诉我你的工作习惯吧～", size: 14, weight: .semibold, color: Palette.text)
            stack.addArrangedSubview(welcome)
        }

        let periodTitle = label("🕘 工作时间段", size: 14, weight: .semibold, color: Palette.text)
        stack.addArrangedSubview(periodTitle)

        periodStack = NSStackView()
        periodStack.orientation = .vertical
        periodStack.alignment = .leading
        periodStack.spacing = 8
        for period in settings.workPeriods {
            periodStack.addArrangedSubview(makePeriodRow(period))
        }
        stack.addArrangedSubview(periodStack)

        let deskTitle = label("🦒 站立方式", size: 14, weight: .semibold, color: Palette.text)
        stack.addArrangedSubview(deskTitle)

        standingDeskToggle = NSButton(
            checkboxWithTitle: "我有升降桌（站立时可以在桌前工作）",
            target: self,
            action: nil
        )
        standingDeskToggle.state = settings.hasStandingDesk ? .on : .off
        standingDeskToggle.contentTintColor = Palette.text
        stack.addArrangedSubview(standingDeskToggle)

        let intervalCard = NSStackView()
        intervalCard.orientation = .vertical
        intervalCard.alignment = .leading
        intervalCard.spacing = 8
        intervalCard.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        intervalCard.wantsLayer = true
        intervalCard.layer?.backgroundColor = Palette.card.cgColor
        intervalCard.layer?.borderColor = Palette.border.cgColor
        intervalCard.layer?.borderWidth = 1
        intervalCard.layer?.cornerRadius = 6

        standIntervalField = numberField("\(settings.standIntervalMinutes)")
        sitDurationField = numberField("\(settings.sitDurationMinutes)")
        waterIntervalField = numberField("\(settings.waterEyeIntervalMinutes)")
        waterTargetField = numberField("\(settings.dailyWaterTargetML)")
        cupSizeField = numberField("\(settings.cupSizeML)")

        intervalCard.addArrangedSubview(row("坐多久后提醒站立（分钟）", standIntervalField))
        intervalCard.addArrangedSubview(row("每次站立多久（分钟）", sitDurationField))
        intervalCard.addArrangedSubview(row("喝水 / 护眼间隔（分钟）", waterIntervalField))
        intervalCard.addArrangedSubview(row("每日饮水目标（ml）", waterTargetField))
        intervalCard.addArrangedSubview(row("一杯的容量（ml）", cupSizeField))
        stack.addArrangedSubview(intervalCard)

        let note = label("💡 提醒以护眼、站立走动和喝水为主，运动锻炼提醒已默认关闭。", size: 12, color: Palette.secondaryText)
        stack.addArrangedSubview(note)

        let saveButton = NSButton(title: isFirstRun ? "🚀 开始使用" : "保存", target: self, action: #selector(save))
        saveButton.bezelStyle = .rounded
        saveButton.controlSize = .large
        saveButton.keyEquivalent = "\r"
        saveButton.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(saveButton)
        NSLayoutConstraint.activate([
            saveButton.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            saveButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18),
        ])
    }

    @objc private func save() {
        saveAndClose()
        close()
    }

    private func makePeriodRow(_ period: WorkPeriod) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 8

        let name = label("\(period.name)  ", size: 13, color: Palette.text)
        row.addArrangedSubview(name)

        let start = hourPopup(selected: period.startHour)
        let end = hourPopup(selected: period.endHour)
        workStartFields.append(start)
        workEndFields.append(end)
        row.addArrangedSubview(start)
        row.addArrangedSubview(label("点到", size: 12, color: Palette.secondaryText))
        row.addArrangedSubview(end)
        row.addArrangedSubview(label("点", size: 12, color: Palette.secondaryText))
        return row
    }

    private func hourPopup(selected: Int) -> NSPopUpButton {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        for hour in 0...23 {
            let item = NSMenuItem(title: "\(hour):00", action: nil, keyEquivalent: "")
            item.tag = hour
            popup.menu?.addItem(item)
        }
        popup.selectItem(withTag: selected)
        popup.translatesAutoresizingMaskIntoConstraints = false
        return popup
    }

    private func numberField(_ value: String) -> NSTextField {
        let field = NSTextField(string: value)
        field.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        field.alignment = .center
        field.wantsLayer = true
        field.layer?.cornerRadius = 4
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 80).isActive = true
        return field
    }

    private func row(_ title: String, _ field: NSTextField) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 10
        let text = label(title, size: 13, color: Palette.text)
        row.addArrangedSubview(text)
        row.addArrangedSubview(field)
        return row
    }

    private func label(
        _ text: String,
        size: CGFloat,
        weight: NSFont.Weight = .regular,
        color: NSColor
    ) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = NSFont.systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.maximumNumberOfLines = 0
        field.lineBreakMode = .byWordWrapping
        return field
    }
}


private func buildSchedule(from settings: AppSettings) -> [ReminderEvent] {
    var events: [ReminderEvent] = []
    let standInterval = max(settings.standIntervalMinutes, 10)
    let sitDuration = max(settings.sitDurationMinutes, 5)
    let waterInterval = max(settings.waterEyeIntervalMinutes, 10)
    let sortedPeriods = settings.workPeriods.sorted { $0.startHour < $1.startHour }

    for period in sortedPeriods {
        let start = max(period.startHour, 0) * 60
        let end = max(period.endHour, period.startHour + 1) * 60
        guard end > start else { continue }

        events.append(ReminderEvent(
            minuteOfDay: start,
            type: "start",
            extra: period.name,
            posture: .sitting
        ))

        // 喝水/护眼：从时段起点每 waterInterval 分钟一次（与坐站循环独立）
        var water = start + waterInterval
        while water < end {
            events.append(ReminderEvent(
                minuteOfDay: water,
                type: "water_eye",
                extra: nil,
                posture: nil
            ))
            water += waterInterval
        }

        // 坐站循环：坐 standInterval 分钟 → 站 sitDuration 分钟 → 循环
        var cursor = start
        var isStandingPhase = false
        while true {
            cursor += isStandingPhase ? sitDuration : standInterval
            if cursor >= end { break }
            events.append(ReminderEvent(
                minuteOfDay: cursor,
                type: isStandingPhase ? "sit" : (settings.hasStandingDesk ? "stand" : "walk"),
                extra: nil,
                posture: isStandingPhase
                    ? .sitting
                    : (settings.hasStandingDesk ? .standing : .active)
            ))
            isStandingPhase.toggle()
        }
    }

    if sortedPeriods.count > 0 {
        for period in sortedPeriods.dropLast() {
            let end = max(period.endHour, period.startHour + 1) * 60
            guard end < 24 * 60 else { continue }
            let breakType = end <= 13 * 60 ? "break_noon" : "break_evening"
            events.append(ReminderEvent(
                minuteOfDay: end,
                type: breakType,
                extra: period.name,
                posture: .resting
            ))
        }

        if let closingPeriod = sortedPeriods.last {
            let end = max(closingPeriod.endHour, closingPeriod.startHour + 1) * 60
            let breakType = end >= 21 * 60 ? "end" : (end <= 13 * 60 ? "break_noon" : "break_evening")
            events.append(ReminderEvent(
                minuteOfDay: end,
                type: breakType,
                extra: closingPeriod.name,
                posture: .resting
            ))
        }
    }

    return events.sorted { $0.minuteOfDay < $1.minuteOfDay }
}

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem!

    private var refreshTimer: Timer?
    private var scheduleTimer: Timer?
    private var firedEventKeys = Set<String>()
    private var firedDate = ""
    private var lastScheduleCheck: Date?
    private let stateStore = StateStore()
    private let settingsStore = SettingsStore()
    private var settings = AppSettings()
    private var settingsWindowController: SettingsWindowController?
    private var pendingReminders: [ReminderRequest] = []
    private var currentPanel: ReminderPanelController?
    private var currentRequest: ReminderRequest?
    private var snoozeTimers: [Timer] = []
    private var notificationObservers: [NSObjectProtocol] = []
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private var schedule: [ReminderEvent] = []

    private func rebuildSchedule() {
        schedule = buildSchedule(from: settings)
    }


    static fileprivate let configs: [String: ReminderConfig] = [
        "start": ReminderConfig(
            emoji: "🪑", animal: "🐨", title: "工作开始", subtitle: "调整到正确坐姿",
            cuteLine: "小考拉帮你把姿势摆好啦～",
            items: [
                "双脚平放地面，膝盖 90°",
                "腰靠顶住腰椎（腰带位置往上 5cm）",
                "眼睛对准屏幕中心（不是上沿）",
                "视距保持 75–90cm",
            ]
        ),
        "water_eye": ReminderConfig(
            emoji: "💧", animal: "🐧", title: "喝水 + 眼睛休息", subtitle: "定时一次（必做）",
            cuteLine: "小企鹅陪你去喝口水～",
            items: [
                "站起来喝一小杯水（小口慢饮）",
                "看 6 米外的物体 20 秒（20-20-20）",
                "顺便做几个收下巴动作",
            ],
            showsWater: true
        ),
        "stand": ReminderConfig(
            emoji: "🧍", animal: "🦒", title: "切换到站立", subtitle: "坐够啦，该站一站",
            cuteLine: "长颈鹿说：像我一样站直一点～",
            items: [
                "桌面升到站立高度（手肘 90°）",
                "做收下巴 × 10 次",
                "做猫牛式 × 10 次（扶桌）",
                "做肩绕环 × 5 次（前 + 后）",
            ]
        ),
        "walk": ReminderConfig(
            emoji: "🚶", animal: "🐕", title: "起来走动一下", subtitle: "没有升降桌也没关系",
            cuteLine: "小狗催你出去遛一遛啦～",
            items: [
                "离开椅子走动 3–5 分钟",
                "接一杯水慢慢喝",
                "看看远处，让眼睛休息",
                "顺便做几个收下巴动作",
            ],
            showsWater: true
        ),
        "sit": ReminderConfig(
            emoji: "🪑", animal: "🐯", title: "切换到坐姿", subtitle: "站了一会儿啦",
            cuteLine: "小老虎提醒你坐回正确姿势～",
            items: ["桌面降到坐姿高度", "调整腰靠位置", "双脚平放，膝盖 90°"]
        ),
        "break_noon": ReminderConfig(
            emoji: "🍱", animal: "🐹", title: "上午工作结束", subtitle: "午间休息",
            cuteLine: "小仓鼠也去吃饭啦，你也要好好休息～",
            items: [
                "离开屏幕，让眼睛充分休息",
                "站起来走 5 分钟",
                "轻柔活动颈肩和腰背",
                "午饭后不要立即久坐",
            ]
        ),
        "break_evening": ReminderConfig(
            emoji: "🍽️", animal: "🐰", title: "这段工作结束", subtitle: "休息一下",
            cuteLine: "小兔子蹦跳着说：休息时间到啦～",
            items: [
                "离开屏幕，让眼睛充分休息",
                "站起来走 5 分钟",
                "放松颈肩和腰背",
            ]
        ),
        "end": ReminderConfig(
            emoji: "🌙", animal: "🦉", title: "今日工作结束", subtitle: "统计 + 拉伸",
            cuteLine: "小猫头鹰说：今天辛苦啦，早点休息～",
            items: [
                "站起来走 5 分钟",
                "做一组拉伸（特别是腰）",
                "晚上不要立即躺下，1 小时后再睡",
            ],
            showsSummary: true
        ),
    ]


    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "今日饮水 0 ml", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        add(menu, "⚙️ 初始化 / 设置", #selector(openSettings))
        add(menu, "📊 今日统计", #selector(showStats))
        menu.addItem(NSMenuItem.separator())
        add(menu, "💧 立即喝水提醒", #selector(water))
        add(menu, "🧍 立即站立提醒", #selector(stand))
        add(menu, "🌙 立即收工统计", #selector(triggerEnd))
        menu.addItem(NSMenuItem.separator())
        add(menu, "退出", #selector(quit))
        statusItem.menu = menu

        settings = settingsStore.load()
        rebuildSchedule()
        if !settingsStore.existsOnDisk {
            DispatchQueue.main.async { [weak self] in
                self?.openSettings()
            }
        }


        let workspaceCenter = NSWorkspace.shared.notificationCenter
        notificationObservers.append(workspaceCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleDateBoundary()
            self?.checkSchedule()
        })
        let center = NotificationCenter.default
        notificationObservers.append(center.addObserver(
            forName: NSNotification.Name.NSSystemClockDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleDateBoundary()
            self?.checkSchedule()
        })
        notificationObservers.append(center.addObserver(
            forName: NSNotification.Name.NSSystemTimeZoneDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleDateBoundary()
            self?.checkSchedule()
        })

        let refreshTimer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        RunLoop.main.add(refreshTimer, forMode: .common)
        self.refreshTimer = refreshTimer

        let scheduleTimer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            self?.checkSchedule()
        }
        RunLoop.main.add(scheduleTimer, forMode: .common)
        self.scheduleTimer = scheduleTimer
        refresh()
        checkSchedule()
    }

    func applicationWillTerminate(_ notification: Notification) {
        refreshTimer?.invalidate()
        scheduleTimer?.invalidate()
        snoozeTimers.forEach { $0.invalidate() }
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let center = NotificationCenter.default
        notificationObservers.forEach {
            workspaceCenter.removeObserver($0)
            center.removeObserver($0)
        }
        notificationObservers.removeAll()
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
    }

    private func posture(at date: Date, calendar: Calendar = .current) -> Posture {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let minuteOfDay = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        return schedule
            .filter { $0.minuteOfDay <= minuteOfDay && $0.posture != nil }
            .last?.posture ?? .resting
    }

    private func refresh() {
        let state = stateStore.load()
        let cups = min(state.waterML / max(settings.cupSizeML, 50), settings.maxCups)
        statusItem.button?.title = "💧 \(cups)/\(settings.maxCups) · \(posture(at: Date()).rawValue)"
        statusItem.menu?.items.first?.title =
            "今日饮水 \(state.waterML)/\(settings.dailyWaterTargetML) ml"
    }


    private func enqueue(_ type: String, _ extra: String? = nil) {
        pendingReminders.append(ReminderRequest(
            type: type,
            extra: extra,
            date: dateFormatter.string(from: Date())
        ))
        presentNextReminder()
    }

    private func handleDateBoundary() {
        let today = dateFormatter.string(from: Date())
        let hasStaleCurrent = currentRequest.map { $0.date != today } ?? false
        let hasStalePending = pendingReminders.contains { $0.date != today }
        guard firedDate != today || hasStaleCurrent || hasStalePending else { return }

        if hasStaleCurrent {
            currentPanel?.dismissSilently()
            currentPanel = nil
            currentRequest = nil
        }
        pendingReminders.removeAll { $0.date != today }
        snoozeTimers.forEach { $0.invalidate() }
        snoozeTimers.removeAll()
        firedDate = today
        firedEventKeys.removeAll()
        lastScheduleCheck = nil
        presentNextReminder()
    }

    private func presentNextReminder() {
        let today = dateFormatter.string(from: Date())
        pendingReminders.removeAll { $0.date != today }
        guard currentPanel == nil, let request = pendingReminders.first else { return }
        guard let config = AppDelegate.configs[request.type] else {
            pendingReminders.removeFirst()
            presentNextReminder()
            return
        }

        let panel = ReminderPanelController(
            request: request,
            config: config,
            stateStore: stateStore,
            waterTargetML: settings.dailyWaterTargetML,
            cupSizeML: settings.cupSizeML
        ) { [weak self] action in
            self?.handle(action, for: request)
        }

        pendingReminders.removeFirst()
        currentRequest = request
        currentPanel = panel
        panel.present()
    }

    private func handle(_ action: ReminderPanelController.Action, for request: ReminderRequest) {
        guard currentRequest?.id == request.id else { return }

        currentPanel = nil
        currentRequest = nil
        let today = dateFormatter.string(from: Date())
        guard request.date == today else {
            handleDateBoundary()
            presentNextReminder()
            return
        }

        switch action {
        case .done:
            _ = stateStore.update {
                $0.done += 1
                if request.type == "water_eye" { $0.waterML += 200 }
            }
        case .skip:
            _ = stateStore.update { $0.skipped += 1 }
        case .snooze:
            _ = stateStore.update { $0.snoozed += 1 }
            let snoozeTimer = Timer(timeInterval: 300, repeats: false) { [weak self] firedTimer in
                guard let self else { return }
                self.snoozeTimers.removeAll { $0 === firedTimer }
                guard request.date == self.dateFormatter.string(from: Date()) else { return }
                self.enqueue(request.type, request.extra)
            }
            snoozeTimers.append(snoozeTimer)
            RunLoop.main.add(snoozeTimer, forMode: .common)
        }

        refresh()
        presentNextReminder()
    }

    private func checkSchedule() {
        handleDateBoundary()
        let now = Date()
        let calendar = Calendar.current
        let today = dateFormatter.string(from: now)

        if firedDate != today {
            firedDate = today
            firedEventKeys.removeAll()
            lastScheduleCheck = nil
        }

        let gracePeriod: TimeInterval = 5 * 60
        let lowerBound = max(lastScheduleCheck ?? now.addingTimeInterval(-15), now.addingTimeInterval(-gracePeriod))
        let startOfDay = calendar.startOfDay(for: now)

        for event in schedule {
            guard let eventDate = calendar.date(
                byAdding: .minute,
                value: event.minuteOfDay,
                to: startOfDay
            ) else { continue }
            guard eventDate > lowerBound && eventDate <= now else { continue }
            guard !firedEventKeys.contains(event.key) else { continue }
            firedEventKeys.insert(event.key)
            enqueue(event.type, event.extra)
        }
        lastScheduleCheck = now
        refresh()
    }

    @objc private func water() { enqueue("water_eye") }
    @objc private func stand() {
        enqueue(settings.hasStandingDesk ? "stand" : "walk")
    }
    @objc private func triggerEnd() { enqueue("end") }
    @objc private func showStats() { enqueue("end", "当前") }
    @objc private func openSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(
                settings: settings,
                isFirstRun: !settingsStore.existsOnDisk
            ) { [weak self] updated in
                guard let self else { return }
                self.settings = updated
                self.settingsStore.save(updated)
                self.rebuildSchedule()
                self.firedEventKeys.removeAll()
                self.lastScheduleCheck = nil
                self.refresh()
            }
        }
        settingsWindowController?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindowController?.window?.orderFrontRegardless()
    }
    @objc private func quit() { NSApp.terminate(nil) }
}


private func runPostureTests() {
    var settings = AppSettings()
    let events = buildSchedule(from: settings)

    // 事件按时间升序
    for index in 1..<events.count {
        precondition(
            events[index].minuteOfDay >= events[index - 1].minuteOfDay,
            "schedule not sorted at \(events[index].key)"
        )
    }

    // 三个时段的开始事件
    for (minute, name) in [(600, "上午"), (840, "下午"), (1200, "晚间")] {
        precondition(
            events.contains { $0.minuteOfDay == minute && $0.type == "start" && $0.extra == name },
            "missing start event \(name)@\(minute)"
        )
    }

    // 关键事件存在性
    precondition(events.contains { $0.minuteOfDay == 630 && $0.type == "water_eye" }, "missing water at 10:30")
    precondition(events.contains { $0.minuteOfDay == 640 && $0.type == "stand" }, "missing stand at 10:40")
    precondition(events.contains { $0.minuteOfDay == 720 && $0.type == "break_noon" }, "missing break_noon at 12:00")
    precondition(events.contains { $0.minuteOfDay == 1140 && $0.type == "break_evening" }, "missing break_evening at 19:00")
    precondition(events.contains { $0.minuteOfDay == 1380 && $0.type == "end" }, "missing end at 23:00")

    // 无升降桌时 stand 全部变为 walk
    settings.hasStandingDesk = false
    let walkEvents = buildSchedule(from: settings)
    precondition(!walkEvents.contains { $0.type == "stand" }, "stand should become walk without desk")
    precondition(walkEvents.contains { $0.type == "walk" }, "walk missing without desk")
    settings.hasStandingDesk = true

    func postureAt(_ minute: Int) -> Posture {
        events.last { $0.minuteOfDay <= minute && $0.posture != nil }?.posture ?? .resting
    }

    let cases: [(Int, Posture)] = [
        (0, .resting), (599, .resting), (600, .sitting), (630, .sitting),
        (640, .standing), (660, .sitting), (700, .standing), (719, .standing),
        (720, .resting), (839, .resting), (840, .sitting), (880, .standing),
        (900, .sitting), (940, .standing), (1060, .standing), (1119, .sitting),
        (1140, .resting), (1200, .sitting), (1240, .standing), (1379, .standing),
        (1380, .resting),
    ]
    for (minute, expected) in cases {
        let actual = postureAt(minute)
        precondition(
            actual == expected,
            "posture test failed at \(minute / 60):\(minute % 60): expected \(expected.rawValue), got \(actual.rawValue)"
        )
    }
    print("schedule & posture tests passed")
}

if CommandLine.arguments.contains("--self-test") {
    runPostureTests()
} else if let demoIndex = CommandLine.arguments.firstIndex(of: "--demo") {
    let mode = CommandLine.arguments.indices.contains(demoIndex + 1)
        ? CommandLine.arguments[demoIndex + 1]
        : "water_eye"
    let app = NSApplication.shared
    let delegate = DemoAppDelegate(mode: mode)
    app.delegate = delegate
    app.run()
} else {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}

private final class DemoAppDelegate: NSObject, NSApplicationDelegate {
    private let mode: String
    private var panel: ReminderPanelController?
    private var settingsWindow: SettingsWindowController?

    init(mode: String) {
        self.mode = mode
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)

        if mode == "settings" {
            settingsWindow = SettingsWindowController(settings: AppSettings(), isFirstRun: true) { _ in
                NSApp.terminate(nil)
            }
            settingsWindow?.window?.center()
            settingsWindow?.showWindow(nil)
            settingsWindow?.window?.orderFrontRegardless()
        } else {
            let config = AppDelegate.configs[mode] ?? AppDelegate.configs["water_eye"]!
            let request = ReminderRequest(type: mode, extra: nil, date: "demo")
            panel = ReminderPanelController(
                request: request,
                config: config,
                stateStore: StateStore(),
                waterTargetML: 1500,
                cupSizeML: 250
            ) { _ in
                NSApp.terminate(nil)
            }
            panel?.present()
        }
    }
}

