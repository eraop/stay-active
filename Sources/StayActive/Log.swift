import Foundation

/// Appends to ~/Library/Logs/StayActive.log. The log is cleared when StayActive turns off.
enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/StayActive.log")

    private static let maxBytes = 200_000
    private static let fmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"; return f
    }()

    static func clear() { try? FileManager.default.removeItem(at: url) }

    static func write(_ msg: String) {
        let data = Data("\(fmt.string(from: Date()))  \(msg)\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: url)
        }
        trim()
    }

    // Keeps the newer half of the file, starting at a line boundary.
    private static func trim() {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int,
              size > maxBytes, let d = try? Data(contentsOf: url) else { return }
        var tail = d.suffix(size / 2)
        if let nl = tail.firstIndex(of: 10) { tail = tail[(nl + 1)...] }
        try? Data(tail).write(to: url)
    }
}
