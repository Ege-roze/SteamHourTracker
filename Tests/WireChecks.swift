import Foundation

enum WireChecks {
    static func run() throws -> String {
        var errors: [String] = []
        var count = 0
        func check(_ label: String, _ condition: Bool) {
            count += 1
            if !condition { errors.append(label) }
        }
        func hex(_ bytes: Data) -> String {
            bytes.map { ($0 < 16 ? "0" : "") + String($0,radix:16) }.joined()
        }
        func unpack(_ raw: Data) throws -> [CM] {
            try CM.decode(raw) { _,_ in throw CMError.unsupported }
        }
        check("Hello",hex(CM.hello()) == "4d2600800000000008ad8004")
        let qr = CM.rpc("Authentication.BeginAuthSessionViaQR",job:1,body:CM.qr())
        check("BeginQR",hex(qr) == "4c26008031000000510100000000000000622641757468656e7469636174696f6e2e426567696e4175746853657373696f6e566961515223311a260a17537465616d486f7572547261636b6572206950686f6e65100118a8fbffffffffffffff012206436c69656e74")
        var h = PB()
        h.fixed(1,CM.individual+10)
        h.number(2,UInt64.max)
        var ok = PB()
        ok.number(1,1)
        ok.number(3,12)
        let packet = CM.frame(751,header:h,ok)
        let p = try unpack(packet)[0]
        let id = try p.identity(expected:String(CM.individual+10))
        check("Account",id.interval == 12 && id.steamID == CM.individual+10)
        check("Reject switch",(try? p.identity(expected:String(CM.individual+1))) == nil)
        var failed = PB()
        failed.number(1,5)
        check("Login failure",(try? CM(id:751,header:h,body:failed.data).identity(expected:nil)) == nil)
        var multi = PB()
        multi.bytes(2,CM.word(UInt32(packet.count))+packet+CM.word(UInt32(qr.count))+qr)
        let msgs = try unpack(CM.frame(1,multi))
        check("Multi",msgs.map(\.id) == [751,9804])
        let login = try unpack(CM.login(user:"sample",refresh:"test-only",instance:123))[0]
        let loginBody = try PB(login.body)
        check("No password",login.id == 5514 && loginBody.string(108) == "test-only" && loginBody.string(51) == nil)
        var game = PB()
        game.number(1,730)
        game.text(2,"CS2")
        game.number(4,100)
        var library = PB()
        library.bytes(2,game.data)
        let owned = try CM.library(PB(library.data))
        check("Library",owned.first?.id == 730 && owned.first?.steamMinutes == 100)
        let active = try unpack(CM.games([730,570],owned:[570,730],header:h))[0]
        let games = try PB(active.body).all(1).map { try PB($0).value(2) }
        check("Presence",active.id == 742 && games == [570,730])
        let empty = try unpack(CM.games([],owned:[730],header:h))[0]
        let stopped = try PB(empty.body)
        check("Pause",stopped.all(1).isEmpty)
        check("Unowned",(try? CM.games([1],owned:[730],header:h)) == nil)
        let many = Set<UInt32>(1...33)
        check("Limit",(try? CM.games(many,owned:many,header:h)) == nil)
        check("Truncated",(try? unpack(Data(packet.prefix(5)))) == nil)
        check("Bad varint",(try? PB(Data(repeating:255,count:11))) == nil)
        check("Length",(try? PB(Data([10,9,1]))) == nil)
        var bomb = PB()
        bomb.number(1,UInt64(CM.limit+1))
        bomb.bytes(2,Data())
        check("Expansion limit",(try? unpack(CM.frame(1,bomb))) == nil)
        return errors.isEmpty ? "OK · \(count)" : errors.joined(separator:", ")
    }
}
