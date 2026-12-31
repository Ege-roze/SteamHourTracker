#if NATIVE_IOS
import Foundation

enum Device {
    static var uptime: Double { ProcessInfo.processInfo.systemUptime }

    static func monday(_ date: Date) -> Int {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = .current
        let start = cal.dateInterval(of: .weekOfYear, for: date)?.start ?? cal.startOfDay(for: date)
        return Int(start.timeIntervalSince1970)
    }

    private static var file: URL {
        URL.applicationSupportDirectory.appending(path:"sessions-v1.json")
    }

    static func restore() -> Tracker {
        var tracker = (try? JSONDecoder().decode(Tracker.self, from:Data(contentsOf:file))) ?? Tracker()
        tracker.advanceWeek(to:monday(.now))
        return tracker
    }

    static func save(_ tracker: Tracker) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(tracker).write(to:file, options:[.atomic,.completeFileProtection])
    }
}
#endif
