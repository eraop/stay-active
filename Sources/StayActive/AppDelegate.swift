import AppKit
import ApplicationServices
import IOKit.pwr_mgt
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var toggleItem: NSMenuItem!
    private var stateItem: NSMenuItem!
    private var autoOffInfoItem: NSMenuItem!
    private var autoOffMenu: NSMenu!
    private var idleItem: NSMenuItem!
    private var permItem: NSMenuItem!
    private var lastItem: NSMenuItem!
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
        stateItem = info(); autoOffInfoItem = info(); idleItem = info(); permItem = info(); lastItem = info()
        [stateItem, autoOffInfoItem, idleItem, permItem, lastItem].forEach { menu.addItem($0!) }
        menu.addItem(.separator())
        toggleItem = item("", #selector(toggle))
        menu.addItem(toggleItem)
        let autoOffItem = NSMenuItem(title: "Auto Turn Off", action: nil, keyEquivalent: "")
        autoOffMenu = NSMenu()
        autoOffItem.submenu = autoOffMenu
        menu.addItem(autoOffItem)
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
                                    "StayActive" as CFString, &assertionID)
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

    /// Returns false if the user cancelled or went to System Settings.
    private func confirmAccessibility() -> Bool {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(opts) { return true }
        Log.write("Turn on: Accessibility permission not granted")
        let a = NSAlert()
        a.messageText = "Accessibility Permission Required"
        a.informativeText = "Enable StayActive in System Settings → Privacy & Security → Accessibility, then click \"Turn On\" again.\n\nWithout it, StayActive can only prevent sleep. It cannot stop the screen saver from locking the screen or keep chat apps online."
        a.addButton(withTitle: "Open Settings")
        a.addButton(withTitle: "Turn On Anyway")
        a.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        switch a.runModal() {
        case .alertFirstButtonReturn:
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            return false
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    private func tick() {
        checkAutoOff()
        guard active else { return }
        let before = Idle.seconds()
        if before < interval - 1 { return }   // the user was active recently
        Idle.nudgePointer()
        usleep(200_000)
        let after = Idle.seconds()
        nudgeCount += 1; lastNudge = Date()
        lastNudgeOK = after < 2
        if lastNudgeOK {
            Log.write("✓ Kept awake: idle \(Int(before))s → \(Int(after))s")
        } else {
            Log.write("✗ Failed: still idle for \(Int(after))s (check Accessibility permission)")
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
        a.informativeText = "If the time has already passed today, StayActive turns off at that time tomorrow."
        a.accessoryView = picker
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let c = Calendar.current.dateComponents([.hour, .minute], from: picker.dateValue)
        applyAutoOff(.at(hour: c.hour ?? 18, minute: c.minute ?? 0))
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

    private func autoOffSummary() -> String {
        guard active else { return "Auto off: \(AutoOff.saved.title.lowercased())" }
        guard let d = offDeadline else { return "Auto off: never" }
        let mins = max(0, Int(d.timeIntervalSinceNow / 60))
        let left = mins >= 60 ? "\(mins / 60)h \(mins % 60)m" : "\(mins)m"
        return "Auto off: \(clockFmt.string(from: d)) (in \(left))"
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
            a.informativeText = "\(error.localizedDescription)\nMove StayActive to the Applications folder and try again."
            NSApp.activate(ignoringOtherApps: true); a.runModal()
        }
        refresh()
    }

    @objc private func quit() { stop(); NSApp.terminate(nil) }

    // MARK: - UI

    private func refresh() {
        let img = NSImage(systemSymbolName: active ? "cup.and.saucer.fill" : "cup.and.saucer",
                          accessibilityDescription: "StayActive")
        img?.isTemplate = true
        statusItem.button?.image = img
        statusItem.button?.appearsDisabled = !active
        statusItem.button?.toolTip = active ? "StayActive: On" : "StayActive: Off"

        stateItem.title = active ? "● On: screen will not lock" : "○ Off"
        autoOffInfoItem.title = autoOffSummary()
        idleItem.title = "System idle: \(Int(Idle.seconds()))s"
        permItem.title = "Accessibility: \(AXIsProcessTrusted() ? "✓ Granted" : "✗ Not granted")"
        if let t = lastNudge {
            lastItem.title = "Last nudge: \(timeFmt.string(from: t)) \(lastNudgeOK ? "✓" : "✗") (\(nudgeCount) total)"
        } else {
            lastItem.title = active ? "Last nudge: none yet (after 1 min idle)" : "Last nudge: —"
        }
        toggleItem.title = active ? "Turn Off" : "Turn On"
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
}
