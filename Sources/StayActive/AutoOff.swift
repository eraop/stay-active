import Foundation

/// When StayActive turns itself off. The choice is remembered across launches.
enum AutoOff: Equatable {
    case never
    case after(minutes: Int)
    case at(hour: Int, minute: Int)

    static let presets: [AutoOff] = [.never, .after(minutes: 30), .after(minutes: 60),
                                     .after(minutes: 120), .after(minutes: 240), .after(minutes: 480)]
    // Default keeps a forgotten session from running overnight.
    static let fallback: AutoOff = .after(minutes: 480)

    private static let key = "autoOff"

    static var saved: AutoOff {
        get { UserDefaults.standard.string(forKey: key).flatMap(AutoOff.init(raw:)) ?? fallback }
        set { UserDefaults.standard.set(newValue.raw, forKey: key) }
    }

    /// Absolute time to turn off, counted from `now`. A clock time already past today means tomorrow.
    func deadline(from now: Date = Date()) -> Date? {
        switch self {
        case .never:
            return nil
        case .after(let m):
            return now.addingTimeInterval(TimeInterval(m * 60))
        case .at(let h, let m):
            let cal = Calendar.current
            let today = cal.date(bySettingHour: h, minute: m, second: 0, of: now)!
            return today > now ? today : cal.date(byAdding: .day, value: 1, to: today)!
        }
    }

    var title: String {
        switch self {
        case .never: return "Never"
        case .after(let m) where m < 60: return "After \(m) Minutes"
        case .after(let m) where m == 60: return "After 1 Hour"
        case .after(let m): return "After \(m / 60) Hours"
        case .at(let h, let m): return String(format: "At %02d:%02d", h, m)
        }
    }

    // Stored as "never", "after:30" or "at:18:30".
    private var raw: String {
        switch self {
        case .never: return "never"
        case .after(let m): return "after:\(m)"
        case .at(let h, let m): return "at:\(h):\(m)"
        }
    }

    private init?(raw: String) {
        let p = raw.split(separator: ":").map(String.init)
        switch (p.first, p.count) {
        case ("never", 1): self = .never
        case ("after", 2): guard let m = Int(p[1]), m > 0 else { return nil }; self = .after(minutes: m)
        case ("at", 3):
            guard let h = Int(p[1]), let m = Int(p[2]), (0..<24).contains(h), (0..<60).contains(m) else { return nil }
            self = .at(hour: h, minute: m)
        default: return nil
        }
    }
}
