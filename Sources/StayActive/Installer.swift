import AppKit

/// On first launch outside /Applications, offers to copy the app there and relaunch.
/// Accessibility permission and Launch at Login are tied to the app's location.
enum Installer {
    static func moveToApplicationsIfNeeded() {
        let fm = FileManager.default
        let src = Bundle.main.bundleURL
        // Gatekeeper runs quarantined apps from a read-only random path (App Translocation),
        // so judge the location by where the bundle really is.
        let original = originalURL(of: src)
        if original.path.hasPrefix("/Applications/") {
            // Copied without Finder, so still quarantined: clear it so the next launch is not translocated.
            if original != src { removeQuarantine(original) }
            return
        }
        if CommandLine.arguments.contains("--no-move") { return }
        let dest = URL(fileURLWithPath: "/Applications").appendingPathComponent(src.lastPathComponent)

        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Move to Applications folder?"
        a.informativeText = "Stay Active works best from the Applications folder. Accessibility permission and Launch at Login rely on it."
        a.addButton(withTitle: "Move to Applications")
        a.addButton(withTitle: "Not Now")
        guard a.runModal() == .alertFirstButtonReturn else { return }

        do {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            where app.processIdentifier != getpid() { app.terminate() }
            if fm.fileExists(atPath: dest.path) { try fm.trashItem(at: dest, resultingItemURL: nil) }
            // Earlier versions were installed as StayActive.app.
            let legacy = URL(fileURLWithPath: "/Applications/StayActive.app")
            if legacy != dest, fm.fileExists(atPath: legacy.path) { try? fm.trashItem(at: legacy, resultingItemURL: nil) }
            try fm.copyItem(at: src, to: dest)
            // Otherwise the copy is translocated again and the user is asked to move it once more.
            removeQuarantine(dest)
            try? fm.trashItem(at: original, resultingItemURL: nil)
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
            e.informativeText = "\(error.localizedDescription)\n\nYou can drag Stay Active into the Applications folder manually."
            e.runModal()
        }
    }

    private typealias OriginalPathFn = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?

    /// Maps a translocated bundle URL back to its real location (same URL if not translocated).
    private static func originalURL(of url: URL) -> URL {
        guard url.path.contains("/AppTranslocation/"),
              let lib = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
              let sym = dlsym(lib, "SecTranslocateCreateOriginalPathForURL") else { return url }
        let fn = unsafeBitCast(sym, to: OriginalPathFn.self)
        return fn(url as CFURL, nil)?.takeRetainedValue() as URL? ?? url
    }

    private static func removeQuarantine(_ url: URL) {
        let items = [url] + (FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL } ?? [])
        for item in items { removexattr(item.path, "com.apple.quarantine", XATTR_NOFOLLOW) }
    }
}
