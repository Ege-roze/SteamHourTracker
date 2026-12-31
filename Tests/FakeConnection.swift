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
    static var starts = 0
    static var polls = 0
    static var codes = 0
    static var dropNextPoll = false
    private(set) var closed = false
    let owned: Set<UInt32> = [730,570]
    var onClose: ((Error)->Void)?
    var writes: [Set<UInt32>] = []
    static func open() async throws -> CMConnection {
        let instance = CMConnection()
        current = instance
        return instance
    }
    func call(_ method: String, _ request: PB) async throws -> PB {
        guard !closed else { throw CMError.cancelled }
        let fields = try PB(request.data)
        var result = PB()
        switch method {
        case "Authentication.GetPasswordRSAPublicKey":
            result.number(3,123)
        case "Authentication.BeginAuthSessionViaCredentials":
            Self.starts += 1
            result.number(1,12345)
            result.bytes(2,Data([10,20]))
            result.fixed(3,UInt64(Float(1).bitPattern),width:4)
            for option: UInt64 in [4,3] {
                var guardOption = PB()
                guardOption.number(1,option)
                result.bytes(4,guardOption.data)
            }
            result.number(5,76561197960265729)
        case "Authentication.BeginAuthSessionViaQR":
            Self.starts += 1
            result.number(1,12345)
            result.text(2,"https://s.team/q/test")
            result.bytes(3,Data([10,20]))
            result.fixed(4,UInt64(Float(1).bitPattern),width:4)
        case "Authentication.UpdateAuthSessionWithSteamGuardCode":
            guard fields.value(1) == 12345, fields.string(3) == "ABCDE", fields.value(4) == 3 else { throw CMError.malformed }
            Self.codes += 1
        case "Authentication.PollAuthSessionStatus":
            guard fields.value(1) == 12345, fields.blob(2) == Data([10,20]) else { throw CMError.malformed }
            Self.polls += 1
            if Self.dropNextPoll {
                Self.dropNextPoll = false
                close()
                throw URLError(.networkConnectionLost)
            }
            result.text(3,"test-only")
            result.text(6,"test")
        default: throw CMError.unsupported
        }
        return try PB(result.data)
    }
    func logOn(user:String,token:String,expected:String?) async throws -> String {
        guard expected == "76561197960265729" else { throw CMError.mismatch }
        return "76561197960265729"
    }
    func library() async throws -> [Game] { [Game(id:730,title:"CS2"),Game(id:570,title:"Dota 2")] }
    func close() { closed = true; onClose?(CMError.cancelled) }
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
        // App switch before the first poll. No new challenge and no poll while inactive.
        engine.connect(.password("test","fixture"),expected:account,remember:false)
        try await wait { engine.codeType == 3 }
        let old = CMConnection.current
        engine.setForeground(false)
        try await Task.sleep(for:.milliseconds(1200))
        guard old?.closed == true, engine.signingIn, CMConnection.polls == 0 else { return "background" }
        engine.setForeground(true)
        try await wait { !engine.busy }
        guard engine.account == account, CMConnection.current !== old, CMConnection.starts == 1,
              CMConnection.polls == 1, CMConnection.codes == 0 else { return "resume approval" }
        engine.setForeground(false)
        guard engine.account == nil, !engine.enabled else { return "stop signed session" }
        engine.setForeground(true)
        engine.forget()

        // Approve by code after leaving to read Steam Guard. A lost poll is retried only once.
        CMConnection.dropNextPoll = true
        engine.connect(.password("test","fixture"),expected:account,remember:false)
        try await wait { engine.codeType == 3 }
        engine.setForeground(false)
        engine.setForeground(true)
        engine.submit("abcde")
        try await wait { !engine.busy }
        guard engine.account == account, CMConnection.starts == 2, CMConnection.codes == 1,
              CMConnection.polls == 3 else { return "retry without replay" }
        engine.forget()

        // A stale connection can also close before iOS delivers a phase change.
        engine.connect(.qr,expected:account,remember:false)
        try await wait { engine.qr != nil }
        CMConnection.current?.close()
        try await wait { !engine.busy }
        guard engine.account == account, CMConnection.starts == 3 else { return "qr resume" }
        engine.forget()

        engine.connect(.qr,expected:account,remember:false)
        try await wait { engine.qr != nil }
        engine.setForeground(false)
        try await Task.sleep(for:.milliseconds(1100))
        engine.disconnect()
        engine.setForeground(true)
        try await Task.sleep(for:.milliseconds(50))
        guard !engine.busy, engine.qr == nil, engine.account == nil, CMConnection.polls == 4 else { return "cancel pending" }
        return "OK · 15"
    }

    private static func wait(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !condition() {
            if ContinuousClock.now > deadline { throw CMError.expired }
            try await Task.sleep(for:.milliseconds(30))
        }
    }
}
