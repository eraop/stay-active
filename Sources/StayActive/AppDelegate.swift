import AppKit
import ApplicationServices
import IOKit.pwr_mgt
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var toggleItem: NSMenuItem!
    private var autoOffItem: NSMenuItem!
    private var autoOffMenu: NSMenu!
    private var remainingItem: NSMenuItem!
    private var idleItem: NSMenuItem!
    private var permItem: NSMenuItem!
    private var lastItem: NSMenuItem!
    private var versionItem: NSMenuItem!
    private var loginItem: NSMenuItem!

    private var timer: Timer?
    private var offTimer: Timer?
    private var offDeadline: Date?
    private var assertionID: IOPMAssertionID = 0
    private var active = false
    private var nudgeCount = 0
    private var lastNudge: Date?
    private var lastNudgeOK = true
    private let interval: TimeInterval = 60
    private let timeFmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f }()
    private let clockFmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Installer.moveToApplicationsIfNeeded()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        toggleItem = item("", #selector(toggle))
        menu.addItem(toggleItem)
        autoOffItem = NSMenuItem(title: "Auto Turn Off", action: nil, keyEquivalent: "")
        autoOffMenu = NSMenu()
        autoOffItem.submenu = autoOffMenu
        menu.addItem(autoOffItem)
        menu.addItem(.separator())
        remainingItem = info(); idleItem = info(); permItem = info(); lastItem = info(); versionItem = info()
        versionItem.title = "Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")"
        [remainingItem, idleItem, permItem, lastItem, versionItem].forEach { menu.addItem($0!) }
        menu.addItem(.separator())
        menu.addItem(item("View Log", #selector(openLog)))
        loginItem = item("Launch at Login", #selector(toggleLogin))
        menu.addItem(loginItem)
        menu.addItem(item("Quit", #selector(quit), key: "q"))
        statusItem.menu = menu
        // Timers may fire late after sleep, so re-check the deadline on wake.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.checkAutoOff() }
        Log.write("App launched (Accessibility: \(AXIsProcessTrusted() ? "granted" : "not granted"))")
        refresh()
    }

    private func info() -> NSMenuItem {
        let i = NSMenuItem(title: "", action: nil, keyEquivalent: ""); i.isEnabled = false; return i
    }

    private func item(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key); i.target = self; return i
    }

    func menuWillOpen(_ menu: NSMenu) { rebuildAutoOffMenu(); refresh() }

    // MARK: - On / Off

    @objc private func toggle() { active ? stop() : start() }

    private func start() {
        guard confirmAccessibility() else { return }
        IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                    "Stay Active" as CFString, &assertionID)
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        active = true; nudgeCount = 0; lastNudge = nil; lastNudgeOK = true
        Log.write("▶ Turned on (preventing sleep, checking every \(Int(interval))s)")
        scheduleAutoOff()
        refresh()
    }

    private func stop() {
        guard active else { return }
        timer?.invalidate(); timer = nil
        offTimer?.invalidate(); offTimer = nil; offDeadline = nil
        if assertionID != 0 { IOPMAssertionRelease(assertionID); assertionID = 0 }
        Log.clear()
        active = false
        refresh()
    }

    /// Without Accessibility the nudges are not delivered as real input: the system idle timer resets,
    /// but apps still see no activity. So Stay Active refuses to turn on and points the user to System Settings.
    private func confirmAccessibility() -> Bool {
        if AXIsProcessTrusted() { return true }
        Log.write("Turn on: Accessibility permission not granted")
        // Adds Stay Active to the Accessibility list; macOS shows its own prompt only the first time.
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(opts) { return true }
        showAccessibilityAlert(title: "Accessibility Permission Required")
        return false
    }

    private func showAccessibilityAlert(title: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = "Stay Active needs it to move the pointer the way you would, so macOS and every app see you as active. It stays off until the permission is granted.\n\nEnable Stay Active in System Settings → Privacy & Security → Accessibility, then turn it on again. If it is already enabled, remove it with − and add it again."
        a.addButton(withTitle: "Open Settings")
        a.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
    }

    private func tick() {
        checkAutoOff()
        guard active else { return }
        // The permission can be revoked, or lost after an ad hoc signed build, while on.
        guard AXIsProcessTrusted() else {
            stop()
            showAccessibilityAlert(title: "Stay Active Turned Off")
            return
        }
        let before = Idle.seconds()
        if before < interval - 1 { return }   // the user was active recently
        Idle.nudgePointer()
        nudgeCount += 1; lastNudge = Date()
        verifyNudge(idleBefore: before, deadline: Date().addingTimeInterval(3))
    }

    /// Both must reset: the system idle timer and the input counter that apps read.
    /// The latter updates about half a second after the system timer, so poll for a while.
    private func verifyNudge(idleBefore: Double, deadline: Date) {
        guard active else { return }
        let after = Idle.seconds()
        let eventAfter = Idle.eventSeconds()
        if (after >= 2 || eventAfter >= 2) && Date() < deadline {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.verifyNudge(idleBefore: idleBefore, deadline: deadline)
            }
            return
        }
        lastNudgeOK = after < 2 && eventAfter < 2
        if lastNudgeOK {
            Log.write("✓ Kept awake: idle \(Int(idleBefore))s → \(Int(after))s")
        } else {
            Log.write("✗ Failed: system idle \(Int(after))s, input idle seen by apps \(Int(eventAfter))s (check Accessibility permission)")
        }
        refresh()
    }

    // MARK: - Auto turn off

    private func scheduleAutoOff() {
        offTimer?.invalidate(); offTimer = nil
        offDeadline = AutoOff.saved.deadline()
        guard let d = offDeadline else {
            Log.write("Auto turn off: never")
            return
        }
        let t = Timer(fire: d, interval: 0, repeats: false) { [weak self] _ in self?.checkAutoOff() }
        RunLoop.main.add(t, forMode: .common)
        offTimer = t
        Log.write("Auto turn off at \(clockFmt.string(from: d))")
    }

    private func checkAutoOff() {
        guard active, let d = offDeadline, Date() >= d else { return }
        stop()
    }

    @objc private func chooseAutoOff(_ sender: NSMenuItem) {
        guard let index = sender.representedObject as? Int else { return }
        applyAutoOff(AutoOff.presets[index])
        reopenMenu()
    }

    @objc private func chooseAutoOffTime() {
        let picker = NSDatePicker()
        picker.datePickerElements = .hourMinute
        picker.datePickerStyle = .textFieldAndStepper
        if case .at(let h, let m) = AutoOff.saved {
            picker.dateValue = Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date())!
        } else {
            picker.dateValue = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date())!
        }
        picker.sizeToFit()

        let a = NSAlert()
        a.messageText = "Turn off automatically at"
        a.informativeText = "If the time has already passed today, Stay Active turns off at that time tomorrow."
        a.accessoryView = picker
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        defer { reopenMenu() }
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let c = Calendar.current.dateComponents([.hour, .minute], from: picker.dateValue)
        applyAutoOff(.at(hour: c.hour ?? 18, minute: c.minute ?? 0))
    }

    /// Clicking a menu item always closes the whole menu; show it again so the new time is visible.
    private func reopenMenu() {
        DispatchQueue.main.async { [weak self] in self?.statusItem.button?.performClick(nil) }
    }

    /// Saves the choice; while on, the countdown restarts from now.
    private func applyAutoOff(_ choice: AutoOff) {
        AutoOff.saved = choice
        if active { scheduleAutoOff() }
        rebuildAutoOffMenu()
        refresh()
    }

    private func rebuildAutoOffMenu() {
        let saved = AutoOff.saved
        autoOffMenu.removeAllItems()
        for (i, preset) in AutoOff.presets.enumerated() {
            let mi = item(preset.title, #selector(chooseAutoOff(_:)))
            mi.representedObject = i
            mi.state = preset == saved ? .on : .off
            autoOffMenu.addItem(mi)
            if preset == .never { autoOffMenu.addItem(.separator()) }
        }
        autoOffMenu.addItem(.separator())
        var timeTitle = "At Specific Time…"
        if case .at = saved { timeTitle = "\(saved.title)…" }
        let timeItem = item(timeTitle, #selector(chooseAutoOffTime))
        if case .at = saved { timeItem.state = .on }
        autoOffMenu.addItem(timeItem)
    }

    /// Only set while on; it is cleared on turn off and computed again on the next turn on.
    private func autoOffDeadline() -> Date? { active ? offDeadline : nil }

    private func autoOffTimeText() -> String {
        // While off there is no deadline yet, so show the chosen rule instead.
        guard active else { return AutoOff.saved.title }
        guard let d = autoOffDeadline() else { return "Never" }
        let time = clockFmt.string(from: d)
        return Calendar.current.isDateInToday(d) ? time : "Tomorrow \(time)"
    }

    private func autoOffRemainingText() -> String? {
        guard let d = autoOffDeadline() else { return nil }
        let mins = max(0, Int(d.timeIntervalSinceNow / 60))
        return mins >= 60 ? "\(mins / 60)h \(mins % 60)m" : "\(mins)m"
    }

    // MARK: - Other menu actions

    @objc private func openLog() {
        if !FileManager.default.fileExists(atPath: Log.url.path) { Log.write("Log created") }
        NSWorkspace.shared.open(Log.url)
    }

    @objc private func toggleLogin() {
        let svc = SMAppService.mainApp
        do {
            if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
        } catch {
            let a = NSAlert(); a.messageText = "Could not change setting"
            a.informativeText = "\(error.localizedDescription)\nMove Stay Active to the Applications folder and try again."
            NSApp.activate(ignoringOtherApps: true); a.runModal()
        }
        refresh()
    }

    @objc private func quit() { stop(); NSApp.terminate(nil) }

    // MARK: - UI

    /// Shows `detail` right-aligned after the title, all ending at one shared tab stop.
    private func setTitlesWithDetail(_ rows: [(NSMenuItem, String, String)]) {
        let font = NSFont.menuFont(ofSize: 0)
        func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
        let infoWidth = [remainingItem, idleItem, permItem, lastItem, versionItem].map { width($0!.title) }.max() ?? 0
        let rowWidth = rows.map { width($0.1) + width($0.2) + 32 }.max() ?? 0
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .right, location: ceil(max(infoWidth, rowWidth)))]

        for (menuItem, title, detail) in rows {
            let s = NSMutableAttributedString(string: title, attributes: [.font: font])
            s.append(NSAttributedString(string: "\t\(detail)",
                                        attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]))
            s.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: s.length))
            menuItem.title = title
            menuItem.attributedTitle = s
        }
    }

    private func refresh() {
        let img = NSImage(systemSymbolName: active ? "cup.and.saucer.fill" : "cup.and.saucer",
                          accessibilityDescription: "Stay Active")
        img?.isTemplate = true
        statusItem.button?.image = img
        statusItem.button?.appearsDisabled = !active
        statusItem.button?.toolTip = active ? "Stay Active: On" : "Stay Active: Off"

        idleItem.title = "System idle: \(Int(Idle.seconds()))s"
        permItem.title = "Accessibility: \(AXIsProcessTrusted() ? "✓ Granted" : "✗ Not granted")"
        if let t = lastNudge {
            lastItem.title = "Last nudge: \(timeFmt.string(from: t)) \(lastNudgeOK ? "✓" : "✗") (\(nudgeCount) total)"
        } else {
            lastItem.title = active ? "Last nudge: none yet (after 1 min idle)" : "Last nudge: —"
        }
        let remaining = autoOffRemainingText()
        remainingItem.title = remaining.map { "Turns off in \($0)" } ?? ""
        remainingItem.isHidden = remaining == nil
        setTitlesWithDetail([
            (toggleItem, active ? "Turn Off" : "Turn On", active ? "● On" : "○ Off"),
            (autoOffItem, "Auto Turn Off", autoOffTimeText()),
        ])
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
}
