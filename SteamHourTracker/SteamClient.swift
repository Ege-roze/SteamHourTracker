#if NATIVE_IOS
import Foundation

/// Each request goes directly to Valve. No proxy service, persistent cookies or key storage.
final class NoRedirect: NSObject, URLSessionTaskDelegate {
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

    static func fetch(_ url: String) async throws -> Data {
        guard let url = URL(string:url) else { throw SteamDataError.unavailable }
        let request = URLRequest(url:url)
        let session = ephemeral()
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for:request)
        guard let http = response as? HTTPURLResponse else { throw SteamDataError.unavailable }
        guard http.statusCode == 200 else { throw SteamDataError.unavailable }
        return data
    }

    static func lookup(_ raw: String) async throws -> Game {
        guard let id = UInt32(raw), id > 0 else { throw SteamDataError.invalidID }
        let data = try await fetch("https://store.steampowered.com/api/appdetails?appids=\(id)&filters=basic&l=turkish")
        return try SteamData.store(data,id:id)
    }

}
#endif
