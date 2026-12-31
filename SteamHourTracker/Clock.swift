import Foundation

struct Game: Identifiable, Codable, Equatable {
    let id: UInt32
    var title: String
    var goal = 3600
    var elapsed = 0
    var steamMinutes: Int?
    var previousSteamMinutes: Int?
    var pinned = true
    var finished: Bool { goal > 0 && elapsed >= goal }

    var fraction: Double {
        guard goal > 0 else { return 0 }
        return min(1, Double(elapsed) / Double(goal))
    }
}

struct Tracker: Codable {
    var games: [Game] = []
    var profile: String?
    var weekStart = 0
    var weekly: [UInt32: Int] = [:]
    var weeklyTotal: Int { weekly.values.reduce(0,+) }

    static var example: Tracker {
        var tracker = Tracker()
        tracker.games = [
            Game(id: 730, title: "Counter-Strike 2", goal: 36000, elapsed: 23400),
            Game(id: 413150, title: "Stardew Valley", goal: 28800, elapsed: 9900),
            Game(id: 1091500, title: "Cyberpunk 2077", goal: 21600, elapsed: 18000),
            Game(id: 570, title: "Dota 2", pinned: false),
            Game(id: 620, title: "Portal 2", pinned: false),
            Game(id: 440, title: "Team Fortress 2", pinned: false)
        ]
        tracker.weekly = [730:23400, 413150:9900, 1091500:18000]
        return tracker
    }

    mutating func advanceWeek(to monday: Int) {
        if weekStart > 0 && monday > weekStart { weekly.removeAll() }
        weekStart = max(monday, weekStart)
    }

    mutating func credit(id: UInt32, seconds: Int, inWeek: Int) {
        guard seconds > 0, let i = games.firstIndex(where: { $0.id == id }) else { return }
        let game = games[i]
        let amount = game.goal == 0 ? seconds : max(0, min(game.goal - game.elapsed, seconds))
        games[i].elapsed += amount
        let overlap = max(0, amount - max(0, seconds - inWeek))
        if overlap > 0 { weekly[id, default: 0] += overlap }
    }
}

func duration(_ time: Int) -> String {
    let hours = time / 3600, minutes = (time / 60) % 60
    if hours == 0 { return "\(minutes) dk" }
    if minutes == 0 { return "\(hours) sa" }
    return "\(hours) sa \(minutes) dk"
}

func clockTime(_ time: Int) -> String {
    func pad(_ number: Int) -> String { number < 10 ? "0\(number)" : String(number) }
    return pad(time / 3600) + ":" + pad(time / 60 % 60) + ":" + pad(time % 60)
}

/// Each running game has its own monotonic anchor. Snapshots never write Steam playtime.
struct Sessions {
    var tracker: Tracker
    private(set) var anchors: [UInt32: Double] = [:]

    init(_ initial: Tracker) { tracker = initial }

    mutating func tick(_ now: Double, wall: Int, monday: Int) {
        tracker.advanceWeek(to: monday)
        for (id, start) in anchors {
            let delta = Int(max(0, now - start))
            guard delta > 0 else { continue }
            tracker.credit(id: id, seconds: delta, inWeek: max(0, wall - tracker.weekStart))
            if tracker.games.first(where: { $0.id == id })?.finished != false {
                anchors.removeValue(forKey: id)
            } else {
                anchors[id] = start + Double(delta)
            }
        }
    }

    mutating func toggle(_ id: UInt32, now: Double) {
        guard let game = tracker.games.first(where: { $0.id == id }),
              game.pinned && !game.finished else { return }
        if anchors.removeValue(forKey: id) == nil { anchors[id] = now }
    }

    var nextDeadline: Double? {
        var next: Double?
        for (id, start) in anchors {
            guard let game = tracker.games.first(where: { $0.id == id }), game.goal > 0 else { continue }
            let end = start + Double(max(0,game.goal - game.elapsed))
            next = min(end,next ?? end)
        }
        return next
    }

    mutating func pauseAll() { anchors.removeAll() }

    mutating func edit(_ id: UInt32, goal: Int? = nil, pinned: Bool? = nil, reset: Bool = false) {
        guard let i = tracker.games.firstIndex(where: { $0.id == id }) else { return }
        if let goal, (0...604800).contains(goal) { tracker.games[i].goal = goal }
        if let pinned { tracker.games[i].pinned = pinned }
        if reset { tracker.games[i].elapsed = 0 }
        if reset || tracker.games[i].finished || !tracker.games[i].pinned {
            anchors.removeValue(forKey: id)
        }
    }
}
