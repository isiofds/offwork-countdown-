import AppKit
import UserNotifications
import Darwin

// MARK: - 上班倒计时（macOS 菜单栏常驻小工具）
final class CountdownApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate {

    private var statusItem: NSStatusItem!
    private var tickTimer: Timer?
    private var settingsWindow: NSWindow?

    private var timeField: NSTextField!
    private var hoursPopup: NSPopUpButton!
    private var endTimeLabel: NSTextField!
    private var notifyCheckbox: NSButton!

    private var infoMenuItem: NSMenuItem!
    private var notifyMenuItem: NSMenuItem!

    private var lastNotifiedKey: Double?
    private let defaults = UserDefaults.standard
    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "H:mm"
        return f
    }()

    // MARK: 持久化设置
    private var startHour: Int {
        get {
            guard let v = defaults.object(forKey: "startHour") as? Int else { return 9 }
            return (0..<24).contains(v) ? v : 9
        }
        set { defaults.set(newValue, forKey: "startHour") }
    }

    private var startMinute: Int {
        get {
            guard let v = defaults.object(forKey: "startMinute") as? Int else { return 0 }
            return (0..<60).contains(v) ? v : 0
        }
        set { defaults.set(newValue, forKey: "startMinute") }
    }

    private var workHours: Double {
        get {
            guard let v = defaults.object(forKey: "workHours") as? Double else { return 9 }
            return (1...24).contains(v) ? v : 9
        }
        set { defaults.set(newValue, forKey: "workHours") }
    }

    private var notifyEnabled: Bool {
        get { defaults.object(forKey: "notifyEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "notifyEnabled") }
    }

    // MARK: - 生命周期
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        migrateSettingsIfNeeded()
        setupStatusItem()
        if notifyEnabled { requestNotificationAuthorization() }

        tick()
        let timer = Timer(timeInterval: 1.0, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    private func migrateSettingsIfNeeded() {
        let version = defaults.object(forKey: "settingsVersion") as? Int ?? 0
        guard version < 3 else { return }
        let hours = defaults.object(forKey: "workHours") as? Double ?? 9
        defaults.set(hours == 4 ? 4.0 : 9.0, forKey: "workHours")
        defaults.set(3, forKey: "settingsVersion")
    }

    // MARK: - 菜单栏
    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        statusItem.button?.toolTip = "点击设置"

        let menu = NSMenu()
        infoMenuItem = NSMenuItem(title: "计算中…", action: nil, keyEquivalent: "")
        menu.addItem(infoMenuItem)
        menu.addItem(NSMenuItem.separator())

        menu.addItem(NSMenuItem(title: "设置上班时间…", action: #selector(openSettings), keyEquivalent: ","))

        notifyMenuItem = NSMenuItem(title: "到点提醒", action: #selector(toggleNotify), keyEquivalent: "n")
        menu.addItem(notifyMenuItem)

        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "退出", action: #selector(quitApp), keyEquivalent: "q"))

        statusItem.menu = menu
        refreshMenu()
    }

    private func refreshMenu() {
        notifyMenuItem?.state = notifyEnabled ? .on : .off
    }

    // MARK: - 倒计时逻辑
    @objc private func tick() {
        let now = Date()
        let start = dateToday(hour: startHour, minute: startMinute)
        let end = start.addingTimeInterval(workHours * 3600)
        let lunchStart = dateToday(hour: 11, minute: 30)
        let lunchEnd = dateToday(hour: 13, minute: 0)
        let hasLunch = start < lunchEnd && end > lunchStart

        infoMenuItem.title = "上班 \(timeFormatter.string(from: start))，下班 \(timeFormatter.string(from: end))"

        if now >= end {
            statusItem.button?.title = "🥳 下班啦"
            notifyIfNeeded(target: end)
            return
        }

        if hasLunch && now >= lunchStart && now < lunchEnd {
            let target = min(lunchEnd, end)
            let text = format(Int(target.timeIntervalSince(now)))
            statusItem.button?.title = "🍚 \(text)"
            return
        }

        var target = end
        if hasLunch && now < lunchStart {
            target = lunchStart
        }
        let text = format(Int(target.timeIntervalSince(now)))
        statusItem.button?.title = "🥳 \(text)"
    }

    private func format(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return String(format: "%02d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }

    private func dateToday(hour: Int, minute: Int) -> Date {
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month, .day], from: Date())
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        return cal.date(from: comps) ?? Date()
    }

    // MARK: - 通知
    private func requestNotificationAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notifyIfNeeded(target: Date) {
        guard notifyEnabled else { return }
        let key = target.timeIntervalSince1970
        if lastNotifiedKey == key { return }

        let stored = defaults.object(forKey: "lastNotifyTarget") as? Double
        lastNotifiedKey = key
        defaults.set(key, forKey: "lastNotifyTarget")

        if stored != key { sendNotification() }
    }

    private func sendNotification() {
        let content = UNMutableNotificationContent()
        content.title = "🥳 下班啦"
        content.body = "今天辛苦了，关掉电脑，去享受生活吧！"
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "offwork.\(Date().timeIntervalSince1970)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    // MARK: - 菜单动作
    @objc private func toggleNotify() {
        notifyEnabled.toggle()
        if notifyEnabled { requestNotificationAuthorization() }
        refreshMenu()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - 设置窗口
    @objc private func openSettings() {
        NSApp.activate(ignoringOtherApps: true)

        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 350, height: 210),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "上班倒计时 · 设置"
            window.isReleasedWhenClosed = false
            window.delegate = self
            buildSettingsUI(in: window)
            settingsWindow = window
        }

        syncSettingsUI()
        settingsWindow?.center()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func buildSettingsUI(in window: NSWindow) {
        guard let view = window.contentView else { return }

        let startLabel = NSTextField(labelWithString: "上班时间")
        startLabel.frame = NSRect(x: 20, y: 163, width: 80, height: 20)
        view.addSubview(startLabel)

        let field = NSTextField(frame: NSRect(x: 105, y: 159, width: 165, height: 28))
        field.bezelStyle = .roundedBezel
        field.isBezeled = true
        field.placeholderString = "8:15"
        field.font = .systemFont(ofSize: 13)
        field.target = self
        field.action = #selector(settingsChanged(_:))
        field.delegate = self
        view.addSubview(field)
        timeField = field

        let hoursLabel = NSTextField(labelWithString: "工作时长")
        hoursLabel.frame = NSRect(x: 20, y: 125, width: 80, height: 20)
        view.addSubview(hoursLabel)

        let popup = NSPopUpButton(frame: NSRect(x: 105, y: 122, width: 110, height: 26), pullsDown: false)
        popup.addItem(withTitle: "4 小时")
        popup.lastItem?.tag = 40
        popup.addItem(withTitle: "9 小时")
        popup.lastItem?.tag = 90
        popup.target = self
        popup.action = #selector(settingsChanged(_:))
        view.addSubview(popup)
        hoursPopup = popup

        let preview = NSTextField(labelWithString: "")
        preview.frame = NSRect(x: 225, y: 125, width: 110, height: 20)
        preview.font = .systemFont(ofSize: 12)
        preview.textColor = .secondaryLabelColor
        view.addSubview(preview)
        endTimeLabel = preview

        let cb1 = NSButton(checkboxWithTitle: "到点时发送通知提醒",
                           target: self, action: #selector(checkboxToggled(_:)))
        cb1.frame = NSRect(x: 20, y: 85, width: 310, height: 20)
        view.addSubview(cb1)
        notifyCheckbox = cb1

        let cancel = NSButton(title: "取消", target: self, action: #selector(closeSettings))
        cancel.frame = NSRect(x: 180, y: 18, width: 70, height: 28)
        cancel.bezelStyle = .rounded
        view.addSubview(cancel)

        let save = NSButton(title: "保存", target: self, action: #selector(saveSettings))
        save.frame = NSRect(x: 255, y: 18, width: 75, height: 28)
        save.bezelStyle = .rounded
        save.keyEquivalent = "\r"
        view.addSubview(save)
    }

    private func syncSettingsUI() {
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month, .day], from: Date())
        comps.hour = startHour
        comps.minute = startMinute
        comps.second = 0
        timeField?.stringValue = timeFormatter.string(from: cal.date(from: comps) ?? Date())
        hoursPopup?.selectItem(withTag: Int(workHours * 10))
        notifyCheckbox?.state = notifyEnabled ? .on : .off
        updatePreview()
    }

    private func currentSettings() -> (hour: Int, minute: Int, hours: Double) {
        let parts = timeField.stringValue.split(separator: ":", omittingEmptySubsequences: false)
        var hour = startHour
        var minute = startMinute
        if parts.count == 2,
           let h = Int(parts[0]), let m = Int(parts[1]),
           (0..<24).contains(h), (0..<60).contains(m) {
            hour = h
            minute = m
        }
        let hours = Double(hoursPopup.selectedItem?.tag ?? 90) / 10
        return (hour, minute, hours)
    }

    private func updatePreview() {
        let settings = currentSettings()
        let end = dateToday(hour: settings.hour, minute: settings.minute)
            .addingTimeInterval(settings.hours * 3600)
        endTimeLabel?.stringValue = "预计 \(timeFormatter.string(from: end)) 下班"
    }

    func controlTextDidChange(_ obj: Notification) {
        updatePreview()
    }

    @objc private func settingsChanged(_ sender: Any) {
        updatePreview()
    }

    @objc private func checkboxToggled(_ sender: NSButton) {
        _ = sender
    }

    @objc private func closeSettings() {
        settingsWindow?.close()
    }

    @objc private func saveSettings() {
        let settings = currentSettings()
        startHour = settings.hour
        startMinute = settings.minute
        workHours = settings.hours
        notifyEnabled = notifyCheckbox.state == .on

        if notifyEnabled { requestNotificationAuthorization() }
        refreshMenu()
        tick()
        settingsWindow?.close()
    }
}

// MARK: - 单实例锁（防止重复打开产生多个菜单栏图标）
let lockPath = "/tmp/offworkcountdown.lock"
let lockFD = open(lockPath, O_RDWR | O_CREAT, mode_t(0o600))
if lockFD >= 0 {
    if flock(lockFD, LOCK_EX | LOCK_NB) != 0 {
        // 已有实例持有锁，当前进程直接退出
        exit(0)
    }
}

// MARK: - 启动
let app = NSApplication.shared
let delegate = CountdownApp()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
