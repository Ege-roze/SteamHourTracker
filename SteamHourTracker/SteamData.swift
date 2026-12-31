import Foundation

struct StoreEntry: Decodable {
    let success: Bool
    let data: Details?
    struct Details: Decodable {
        let name: String
        let steam_appid: UInt32
        let type: String
    }
}

struct OwnedGames: Decodable {
    let response: Library
    struct Library: Decodable {
        let game_count: Int?
        let games: [Entry]?
    }
    struct Entry: Decodable {
        let appid: UInt32
        let name: String?
        let playtime_forever: UInt32?
    }
}

struct ConnectionDirectory: Decodable {
    let response: Servers
    struct Servers: Decodable {
        let serverlist: [Endpoint]
    }
    struct Endpoint: Decodable {
        let endpoint: String
        let type: String

        var validated: String? {
            let parts = endpoint.split(separator: ":", omittingEmptySubsequences: false)
            guard type == "websockets", parts.count == 2,
                  let port = UInt16(parts[1]), port > 0,
                  parts[0].hasSuffix(".steamserver.net"),
                  parts[0].utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 }) else { return nil }
            return endpoint
        }
    }
}

enum SteamDataError: Error {
    case invalidID, noGame, privateLibrary, noEndpoint, unavailable, invalidKey
}

enum SteamData {
    static func store(_ data: Data, id: UInt32) throws -> Game {
        let results = try JSONDecoder().decode([String:StoreEntry].self, from: data)
        guard id > 0, let entry = results[String(id)], entry.success,
              let game = entry.data, game.steam_appid == id, game.type == "game",
              !game.name.isEmpty else { throw SteamDataError.noGame }
        return Game(id:id, title:String(game.name.prefix(256)))
    }

    static func library(_ data: Data) throws -> [Game] {
        let response = try JSONDecoder().decode(OwnedGames.self, from:data).response
        guard let games = response.games else {
            if response.game_count == 0 { return [] }
            throw SteamDataError.privateLibrary
        }
        return games.filter { $0.appid != 0 }.map {
            Game(id:$0.appid, title:String(($0.name ?? "App ID \($0.appid)").prefix(256)),
                 steamMinutes:$0.playtime_forever.map { Int($0) }, pinned:false)
        }
    }

    static func endpoints(_ data: Data) throws -> [String] {
        let list = try JSONDecoder().decode(ConnectionDirectory.self, from:data)
        let hosts = list.response.serverlist.compactMap(\.validated)
        guard !hosts.isEmpty else { throw SteamDataError.noEndpoint }
        return hosts
    }
}

extension Tracker {
    mutating func merge(_ gamesToAdd: [Game]) {
        var indices: [UInt32:Int] = [:]
        for i in games.indices { indices[games[i].id] = i }
        for game in gamesToAdd where game.id > 0 {
            if let index = indices[game.id] {
                games[index].title = game.title
                if let minutes = game.steamMinutes {
                    games[index].previousSteamMinutes = games[index].steamMinutes
                    games[index].steamMinutes = minutes
                }
                if game.pinned { games[index].pinned = true }
            } else {
                indices[game.id] = games.count
                games.append(game)
            }
        }
    }
}
