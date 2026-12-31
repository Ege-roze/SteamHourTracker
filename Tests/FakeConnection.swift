import Foundation

// Offline-only. These doubles are excluded from the iPhone target and never open a socket.
struct AccountTicket: Codable {
    let name: String
    let refresh: String
    let steamID: String
}
@MainActor enum SteamSecurity {
    static var storage: AccountTicket?
    static func erase() throws { storage = nil }
    static func load() -> AccountTicket? { storage }
    static func save(_ ticket: AccountTicket) throws { storage = ticket }
    static func encrypt(_ password: String, key: PB) throws -> String { "fixture" }
}

@MainActor final class CMConnection {
    static var current: CMConnection?
    let owned: Set<UInt32> = [730,570]
    var onClose: ((Error)->Void)?
    var writes: [Set<UInt32>] = []
    static func open() async throws -> CMConnection {
        let instance = CMConnection()
        current = instance
        return instance
    }
    func call(_ method: String, _ request: PB) async throws -> PB { throw CMError.unsupported }
    func logOn(user:String,token:String,expected:String?) async throws -> String {
        guard expected == "76561197960265729" else { throw CMError.mismatch }
        return "76561197960265729"
    }
    func library() async throws -> [Game] { [Game(id:730,title:"CS2"),Game(id:570,title:"Dota 2")] }
    func close() { onClose?(CMError.cancelled) }
    func play(_ games:Set<UInt32>) async throws {
        try await Task.sleep(for:.milliseconds(10))
        writes.append(games)
    }
}

@MainActor enum EngineChecks {
    static func run() async throws -> String {
        let account = "76561197960265729"
        SteamSecurity.storage = AccountTicket(name:"test",refresh:"test",steamID:account)
        let engine = SteamEngine()
        engine.connect(.saved,expected:"other",remember:false)
        try await Task.sleep(for:.milliseconds(70))
        guard engine.account == nil, engine.library.isEmpty, !engine.busy else { return "mismatch" }
        engine.connect(.saved,expected:account,remember:false)
        try await Task.sleep(for:.milliseconds(70))
        guard engine.account == account, !engine.enabled, engine.library.count == 2,
              let cm = CMConnection.current else { return "login" }
        engine.setGames([730])
        guard !engine.submitting, cm.writes.isEmpty else { return "consent" }
        engine.enable()
        guard engine.accepts(730), !engine.accepts(1) else { return "ownership" }
        engine.setGames([730])
        try await Task.sleep(for:.milliseconds(70))
        guard engine.announced == [730] else { return "start" }
        engine.setGames([730,570])
        engine.setGames([570])
        engine.setGames([])
        try await Task.sleep(for:.milliseconds(70))
        guard engine.announced.isEmpty, cm.writes.last == [], !engine.submitting else { return "pause" }
        engine.setGames([570])
        try await Task.sleep(for:.milliseconds(70))
        engine.disable()
        try await Task.sleep(for:.milliseconds(70))
        guard !engine.enabled, cm.writes.last == [] else { return "disable" }
        engine.enable()
        engine.setGames([730])
        cm.onClose?(CMError.occupied)
        try await Task.sleep(for:.milliseconds(70))
        guard !engine.enabled, engine.account == nil, engine.announced.isEmpty, engine.canResume else { return "occupied" }
        engine.forget()
        guard !engine.canResume else { return "forget" }
        return "OK · 9"
    }
}
