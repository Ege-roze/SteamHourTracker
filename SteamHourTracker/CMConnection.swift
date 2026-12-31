#if NATIVE_IOS
import Foundation

/// One WebSocket per attempt. Only one RPC is outstanding. The receive loop also
/// handles unsolicited blocked-session notifications while the UI is idle.
@MainActor
final class CMConnection {
    private let network: URLSession
    private let socket: URLSessionWebSocketTask
    private var reader: Task<Void,Never>?
    private var heartbeat: Task<Void,Never>?
    private var timeout: Task<Void,Never>?
    private var job: UInt64 = 0
    private var pending: CheckedContinuation<CM,Error>?
    private var expectingLogin = false
    private var awaitingHeartbeat = false
    private var closed = false
    private var session: PB?
    private(set) var steamID: UInt64?
    private(set) var owned: Set<UInt32> = []
    var onClose: ((Error) -> Void)?

    private init(_ url: URL) {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = 7 * 86400
        network = URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        socket = network.webSocketTask(with:url)
        socket.maximumMessageSize = CM.limit
    }

    static func open() async throws -> CMConnection {
        let data = try await SteamClient.fetch("https://api.steampowered.com/ISteamDirectory/GetCMListForConnect/v1/?cellid=0&cmtype=websockets&realm=steamglobal&maxcount=3")
        let hosts = try SteamData.endpoints(data)
        for host in hosts.prefix(2) {
            try Task.checkCancellation()
            guard let url = URL(string:"wss://\(host)/cmsocket/") else { continue }
            let cm = CMConnection(url)
            cm.socket.resume()
            cm.watchdog(12)
            do {
                try await cm.send(CM.hello())
                cm.timeout?.cancel()
                try Task.checkCancellation()
                guard !cm.closed else { throw CMError.expired }
                cm.listen()
                return cm
            } catch { cm.close() }
        }
        throw CMError.unavailable
    }

    private func listen() {
        reader = Task { [weak self, socket] in
            do {
                while !Task.isCancelled {
                    let message = try await socket.receive()
                    guard case .data(let data) = message else { throw CMError.malformed }
                    let packets = try CM.decode(data,inflate:SteamSecurity.decompress)
                    for packet in packets { try self?.receive(packet) }
                }
            } catch { self?.close(error) }
        }
    }

    private func receive(_ packet: CM) throws {
        switch packet.id {
        case 703: awaitingHeartbeat = false
        case 757: throw CMError.result(try PB(packet.body).value(1) ?? 2)
        case 9600:
            if try PB(packet.body).value(2) == 1 { throw CMError.occupied }
        case 751,147:
            guard let wait = pending else { return }
            guard expectingLogin ? packet.id == 751 : (packet.id == 147 && packet.header.value(11) == job) else { return }
            pending = nil
            timeout?.cancel()
            wait.resume(returning:packet)
        default: break
        }
    }

    func close(_ error: Error = CMError.cancelled) {
        guard !closed else { return }
        closed = true
        heartbeat?.cancel()
        reader?.cancel()
        timeout?.cancel()
        pending?.resume(throwing:error)
        pending = nil
        socket.cancel(with:.normalClosure,reason:nil)
        network.invalidateAndCancel()
        onClose?(error)
        onClose = nil
    }

    private func watchdog(_ seconds: Int) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(seconds)) } catch { return }
            self?.close(CMError.expired)
        }
    }

    private func send(_ frame: Data) async throws {
        guard !closed else { throw CMError.cancelled }
        try await socket.send(.data(frame))
    }

    private func response(_ frame: Data, login: Bool = false) async throws -> CM {
        try Task.checkCancellation()
        guard pending == nil && !closed else { throw CMError.cancelled }
        expectingLogin = login
        watchdog(25)
        let packet: CM = try await withCheckedThrowingContinuation { waiter in
            pending = waiter
            Task { [weak self] in
                do { try await self?.send(frame) } catch { self?.close(error) }
            }
        }
        guard !closed else { throw CMError.cancelled }
        try Task.checkCancellation()
        return packet
    }

    func call(_ method: String, _ request: PB) async throws -> PB {
        guard pending == nil else { throw CMError.unavailable }
        job += 1
        let frame = CM.rpc(method,job:job,auth:session,body:request)
        let reply = try await response(frame)
        let result = reply.header.value(13) ?? 2
        guard result == 1 else { throw CMError.result(result) }
        return try PB(reply.body)
    }

    func logOn(user: String, token: String, expected: String?) async throws -> String {
        let request = CM.login(user:user,refresh:token,instance:UInt32.random(in:1...UInt32.max))
        let response = try await self.response(request,login:true)
        let id = try response.identity(expected:expected)
        session = id.header
        steamID = id.steamID
        heartbeat = Task { [weak self] in
            do {
                var beat = PB()
                beat.number(1,1)
                let data = CM.frame(703,header:id.header,beat)
                while !Task.isCancelled {
                    try await Task.sleep(for:.seconds(id.interval))
                    guard let self else { return }
                    guard !self.awaitingHeartbeat else { throw CMError.expired }
                    self.awaitingHeartbeat = true
                    try await self.send(data)
                }
            } catch { self?.close(error) }
        }
        return String(id.steamID)
    }

    func library() async throws -> [Game] {
        guard let steamID else { throw CMError.cancelled }
        var q = PB()
        q.number(1,steamID)
        q.number(2,1)
        q.number(3,1)
        q.number(6,0)
        q.text(7,"turkish")
        let response = try await call("Player.GetOwnedGames",q)
        let games = try CM.library(response)
        owned = Set(games.map(\.id))
        return games
    }

    func play(_ games: Set<UInt32>) async throws {
        guard let session else { throw CMError.cancelled }
        try await send(CM.games(games,owned:owned,header:session))
    }
}
#endif
