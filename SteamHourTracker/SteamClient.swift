#if NATIVE_IOS
import Foundation

/// Each request goes directly to Valve. No proxy service, persistent cookies or key storage.
private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum SteamClient {
    static func ephemeral() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 18
        config.httpShouldSetCookies = false
        config.urlCache = nil
        return URLSession(configuration:config, delegate:NoRedirect(), delegateQueue:nil)
    }

    private static func fetch(_ url: String, key: String? = nil) async throws -> Data {
        guard let url = URL(string:url) else { throw SteamDataError.unavailable }
        var request = URLRequest(url:url)
        if let key { request.setValue(key, forHTTPHeaderField:"x-webapi-key") }
        let session = ephemeral()
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for:request)
        guard let http = response as? HTTPURLResponse else { throw SteamDataError.unavailable }
        if http.statusCode == 403 { throw SteamDataError.invalidKey }
        guard http.statusCode == 200 else { throw SteamDataError.unavailable }
        return data
    }

    static func lookup(_ raw: String) async throws -> Game {
        guard let id = UInt32(raw), id > 0 else { throw SteamDataError.invalidID }
        let data = try await fetch("https://store.steampowered.com/api/appdetails?appids=\(id)&filters=basic&l=turkish")
        return try SteamData.store(data,id:id)
    }

    static func library(id: String, key: String) async throws -> [Game] {
        guard id.utf8.count == 17, let account = UInt64(id),
              (76561197960265729...76561202255233023).contains(account) else { throw SteamDataError.invalidID }
        guard key.utf8.count == 32, key.allSatisfy({ $0.isHexDigit && $0.isASCII }) else {
            throw SteamDataError.invalidKey
        }
        let data = try await fetch("https://api.steampowered.com/IPlayerService/GetOwnedGames/v1/?steamid=\(account)&include_appinfo=1&include_played_free_games=1&format=json", key:key)
        return try SteamData.library(data)
    }

    static func diagnose() async throws -> String {
        let data = try await fetch("https://api.steampowered.com/ISteamDirectory/GetCMListForConnect/v1/?cellid=0&cmtype=websockets&realm=steamglobal&maxcount=3")
        let endpoints = try SteamData.endpoints(data)
        for host in endpoints.prefix(2) {
            try Task.checkCancellation()
            guard let url = URL(string:"wss://\(host)/cmsocket/") else { continue }
            let session = ephemeral()
            let socket = session.webSocketTask(with:url)
            defer {
                socket.cancel(with:.normalClosure, reason:nil)
                session.invalidateAndCancel()
            }
            socket.resume()
            do {
                try await withThrowingTaskGroup(of:Void.self) { group in
                    group.addTask {
                        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                            socket.sendPing { error in
                                if let error { continuation.resume(throwing: error) }
                                else { continuation.resume() }
                            }
                        }
                    }
                    group.addTask {
                        try await Task.sleep(for:.seconds(8))
                        socket.cancel()
                        throw SteamDataError.unavailable
                    }
                    defer { group.cancelAll() }
                    _ = try await group.next()
                }
                return "WebSocket yanıt verdi · \(host)\nHesap oturumu açılmadı."
            } catch { continue }
        }
        return "Steam dizini erişilebilir. WebSocket yanıtı alınamadı."
    }
}
#endif
