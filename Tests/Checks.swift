import Foundation

enum Checks {
    static func run(store: Data, directory: Data) throws -> String {
        var errors: [String] = []
        var total = 0
        func check(_ label: String, _ condition: Bool) {
            total += 1
            if !condition { errors.append(label) }
        }
        let game = try SteamData.store(store,id:730)
        check("Store",game.title == "Counter-Strike 2" && game.id == 730)
        check("Invalid App ID",(try? SteamData.store(store,id:440)) == nil)
        let hosts = try SteamData.endpoints(directory)
        check("Directory",!hosts.isEmpty && hosts.allSatisfy { $0.contains(".steamserver.net:") })
        for url in ["other.example:443","bad@host.steamserver.net:443","x.steamserver.net:0","/bad.steamserver.net:443"] {
            check(url, ConnectionDirectory.Endpoint(endpoint:url,type:"websockets").validated == nil)
        }
        let fixture = #"{"response":{"game_count":1,"games":[{"appid":730,"name":"CS2","playtime_forever":9876}]}}"#
        let games = try SteamData.library(Data(fixture.utf8))
        check("Private",(try? SteamData.library(Data(#"{"response":{}}"#.utf8))) == nil)
        var s = Sessions(Tracker())
        s.tracker.merge([game,game,Game(id:440,title:"TF2")])
        s.toggle(730,now:10)
        s.toggle(440,now:11)
        s.tick(15.4,wall:200,monday:100)
        s.tick(15.9,wall:200,monday:100)
        check("Multiple",s.tracker.weeklyTotal == 9)
        s.toggle(440,now:15.9)
        s.tick(16.1,wall:201,monday:100)
        check("Pause",s.tracker.games[1].elapsed == 4 && s.tracker.games[0].elapsed == 6)
        s.tracker.merge(games)
        check("Merge",s.tracker.games.count == 2 && s.tracker.games[0].steamMinutes == 9876 && s.tracker.games[0].elapsed == 6 && s.tracker.games[0].pinned)
        s.tracker.merge([Game(id:730,title:"CS2",steamMinutes:9881,pinned:false)])
        check("Steam change",s.tracker.games[0].previousSteamMinutes == 9876 && s.tracker.games[0].steamMinutes == 9881)
        s.edit(730,goal:60)
        check("Edited deadline",s.nextDeadline == 70)
        s.tick(90,wall:275,monday:100)
        check("Cap",s.anchors.isEmpty && s.tracker.games[0].elapsed == 60 && s.tracker.weeklyTotal == 64)
        s.edit(730,goal:0,reset:true)
        check("Reset",s.tracker.weeklyTotal == 64 && s.tracker.games[0].elapsed == 0)
        s.toggle(730,now:90)
        check("No deadline",s.nextDeadline == nil)
        s.tick(100,wall:604904,monday:604900)
        check("Rollover",s.tracker.weeklyTotal == 4 && s.tracker.games[0].elapsed == 10)
        s.tick(101,wall:200,monday:100)
        check("Clock rollback",s.tracker.weeklyTotal == 4 && s.tracker.games[0].elapsed == 11)
        s.edit(730,pinned:false)
        check("Unpin",s.anchors.isEmpty)
        let snapshot = try JSONDecoder().decode(Tracker.self,from:JSONEncoder().encode(s.tracker))
        check("Storage",snapshot.games == s.tracker.games && snapshot.weekly == s.tracker.weekly)
        check("Format",clockTime(360061) == "100:01:01")
        return errors.isEmpty ? "OK · \(total)" : errors.joined(separator:", ")
    }
}
