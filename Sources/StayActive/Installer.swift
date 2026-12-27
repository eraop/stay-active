import AppKit

/// On first launch outside /Applications, offers to copy the app there and relaunch.
/// Accessibility permission and Launch at Login are tied to the app's location.
enum Installer {
    static func moveToApplicationsIfNeeded() {
        let fm = FileManager.default
        let src = Bundle.main.bundleURL
        if src.path.hasPrefix("/Applications/") || CommandLine.arguments.contains("--no-move") { return }
        let dest = URL(fileURLWithPath: "/Applications").appendingPathComponent(src.lastPathComponent)

        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Move to Applications folder?"
        a.informativeText = "StayActive works best from the Applications folder. Accessibility permission and Launch at Login rely on it."
        a.addButton(withTitle: "Move to Applications")
        a.addButton(withTitle: "Not Now")
        guard a.runModal() == .alertFirstButtonReturn else { return }

        do {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            where app.processIdentifier != getpid() { app.terminate() }
            if fm.fileExists(atPath: dest.path) { try fm.trashItem(at: dest, resultingItemURL: nil) }
            try fm.copyItem(at: src, to: dest)
            // A translocated (read-only) copy cannot be trashed.
            if !src.path.contains("/AppTranslocation/") { try? fm.trashItem(at: src, resultingItemURL: nil) }
            Log.write("Installed to \(dest.path)")

            let cfg = NSWorkspace.OpenConfiguration()
            cfg.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: dest, configuration: cfg) { _, _ in
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
            // Keep this instance from finishing setup while the new one launches.
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 10))
            exit(0)
        } catch {
            let e = NSAlert()
            e.messageText = "Installation failed"
            e.informativeText = "\(error.localizedDescription)\n\nYou can drag StayActive into the Applications folder manually."
            e.runModal()
        }
    }
}
