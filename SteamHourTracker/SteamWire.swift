import Foundation

enum CMError: Error, Equatable {
    case malformed, expired, cancelled, mismatch, occupied, unsupported, unavailable
    case result(UInt64)
}

/// Only the four wire types used by the CM protocol. Limit allocations before reading lengths.
struct PB {
    private(set) var data = Data()
    init() {}

    private mutating func varint(_ n: UInt64) {
        var value = n
        while value >= 128 {
            data.append(UInt8(value & 127) | 128)
            value >>= 7
        }
        data.append(UInt8(value))
    }

    mutating func number(_ key: Int, _ value: UInt64) {
        varint(UInt64(key << 3))
        varint(value)
    }

    mutating func fixed(_ key: Int, _ value: UInt64, width: Int = 8) {
        varint(UInt64((key << 3) | (width == 8 ? 1 : 5)))
        for i in 0..<width { data.append(UInt8(truncatingIfNeeded: value >> (8 * i))) }
    }

    mutating func bytes(_ key: Int, _ value: Data) {
        varint(UInt64((key << 3) | 2))
        varint(UInt64(value.count))
        data.append(value)
    }

    mutating func text(_ key: Int, _ value: String) { bytes(key,Data(value.utf8)) }

    struct Reader {
        let input: Data
        var position = 0
        var remaining: Int { input.count - position }

        mutating func take(_ count: Int) throws -> Data {
            guard count >= 0 && count <= remaining else { throw CMError.malformed }
            let start = input.startIndex + position
            position += count
            return input.subdata(in:start..<(start+count))
        }

        mutating func little(_ count: Int) throws -> UInt64 {
            guard remaining >= count else { throw CMError.malformed }
            var value: UInt64 = 0
            for i in 0..<count {
                value |= UInt64(input[input.startIndex+position]) << (8*i)
                position += 1
            }
            return value
        }

        mutating func varint() throws -> UInt64 {
            var result: UInt64 = 0
            for index in 0..<10 {
                let byte = try little(1)
                if index == 9 && byte > 1 { throw CMError.malformed }
                result |= (byte & 127) << (7*index)
                if byte < 128 { return result }
            }
            throw CMError.malformed
        }
    }

    private var numbers: [Int:UInt64] = [:]
    private var blobs: [Int:[Data]] = [:]
    func value(_ key: Int) -> UInt64? { numbers[key] }
    func all(_ key: Int) -> [Data] { blobs[key] ?? [] }
    func blob(_ key: Int) -> Data? { blobs[key]?.last }
    func string(_ key: Int) -> String? { blob(key).flatMap { String(data:$0,encoding:.utf8) } }

    init(_ input: Data) throws {
        guard input.count <= CM.limit else { throw CMError.malformed }
        data = input
        var r = Reader(input:input)
        var count = 0
        while r.remaining > 0 {
            let tag = try r.varint()
            count += 1
            guard tag >= 8, tag <= UInt32.max, count <= 100_000 else { throw CMError.malformed }
            let key = Int(tag >> 3)
            switch tag & 7 {
            case 0: numbers[key] = try r.varint()
            case 1: numbers[key] = try r.little(8)
            case 2:
                let length = try r.varint()
                guard length <= UInt64(r.remaining) else { throw CMError.malformed }
                blobs[key, default:[]].append(try r.take(Int(length)))
            case 5: numbers[key] = try r.little(4)
            default: throw CMError.malformed
            }
        }
    }
}

struct CM {
    static let limit = 16 * 1024 * 1024
    static let version: UInt64 = 65581
    static let os = UInt64(UInt32(bitPattern:-600)) // EOSType.IOSUnknown
    static let name = "SteamHourTracker iPhone"
    static let individual: UInt64 = 76561197960265728
    static let maxGames = 32
    let id: UInt32
    let header: PB
    let body: Data

    static func word(_ value: UInt32) -> Data {
        var v = value.littleEndian
        return withUnsafeBytes(of:&v) { Data($0) }
    }

    static func frame(_ id: UInt32, header: PB = PB(), _ body: PB) -> Data {
        word(id | 0x80000000) + word(UInt32(header.data.count)) + header.data + body.data
    }

    static func decode(_ raw: Data, inflate: (Data,Int) throws -> Data) throws -> [CM] {
        var packets: [CM] = []
        var allowance = limit
        func unpack(_ input: Data, depth: Int) throws {
            guard depth <= 2, input.count <= limit, packets.count < 4096 else { throw CMError.malformed }
            var reader = PB.Reader(input:input)
            let tag = try reader.little(4)
            guard tag & 0x80000000 != 0 else { return } // legacy binary messages
            let id = UInt32(tag & 0x7fffffff)
            let size = try reader.little(4)
            guard size <= 65536 else { throw CMError.malformed }
            let header = try PB(reader.take(Int(size)))
            let payload = try reader.take(reader.remaining)
            if id != 1 {
                packets.append(CM(id:id,header:header,body:payload))
                return
            }
            let multi = try PB(payload)
            guard let blob = multi.blob(2) else { throw CMError.malformed }
            let count = multi.value(1) ?? 0
            guard count <= UInt64(allowance) else { throw CMError.malformed }
            let bytes = count == 0 ? blob : try inflate(blob, Int(count))
            guard bytes.count <= allowance, count == 0 || bytes.count == Int(count) else { throw CMError.malformed }
            allowance -= bytes.count
            var nested = PB.Reader(input:bytes)
            while nested.remaining > 0 {
                let n = try nested.little(4)
                guard n >= 4, n <= UInt64(nested.remaining) else { throw CMError.malformed }
                try unpack(nested.take(Int(n)),depth:depth+1)
            }
        }
        try unpack(raw,depth:0)
        return packets
    }

    static func hello() -> Data {
        var b = PB()
        b.number(1,version)
        return frame(9805,b)
    }

    static func device() -> Data {
        var d = PB()
        d.text(1,name)
        d.number(2,1)
        d.number(3,UInt64(bitPattern:-600))
        return d.data
    }

    static func qr() -> PB {
        var q = PB()
        q.bytes(3,device())
        q.text(4,"Client")
        return q
    }

    static func rpc(_ name: String, job: UInt64, auth: PB? = nil, body: PB) -> Data {
        var h = auth ?? PB()
        h.fixed(10,job)
        h.text(12,name + "#1")
        return frame(auth == nil ? 9804 : 151,header:h,body)
    }

    static func login(user: String, refresh: String, instance: UInt32) -> Data {
        var h = PB()
        h.fixed(1,individual)
        h.number(2,0)
        var address = PB()
        address.fixed(1,UInt64(instance),width:4)
        var b = PB()
        b.number(1,version)
        b.number(2,UInt64(instance))
        b.number(5,1771)
        b.text(6,"turkish")
        b.number(7,os)
        b.number(8,1)
        b.bytes(11,address.data)
        b.text(50,user)
        b.text(96,name)
        b.number(102,1)
        b.text(108,refresh)
        return frame(5514,header:h,b)
    }

    func identity(expected: String?) throws -> (steamID:UInt64, header:PB, interval:Int) {
        let response = try PB(body)
        let result = response.value(1) ?? 2
        guard result == 1 else { throw CMError.result(result) }
        guard let steam = header.value(1), steam > Self.individual,
              steam <= Self.individual + UInt64(UInt32.max),
              let session = header.value(2), session != 0 else { throw CMError.malformed }
        if let expected, expected != String(steam) { throw CMError.mismatch }
        var h = PB()
        h.fixed(1,steam)
        h.number(2,session)
        let heartbeat = response.value(3) ?? response.value(2) ?? 15
        return (steam,h,Int(min(60,max(3,heartbeat))))
    }

    static func library(_ body: PB) throws -> [Game] {
        guard body.value(1) != nil || !body.all(2).isEmpty else { throw SteamDataError.privateLibrary }
        return try body.all(2).compactMap { data -> Game? in
            let g = try PB(data)
            guard let value = g.value(1), let id = UInt32(exactly:value), id > 0 else { return nil }
            let name = g.string(2) ?? "App ID \(id)"
            return Game(id:id,title:String(name.prefix(256)),steamMinutes:g.value(4).map { Int(min($0, 2_147_483_647)) },pinned:false)
        }
    }

    static func games(_ ids: Set<UInt32>, owned: Set<UInt32>, header: PB) throws -> Data {
        guard ids.count <= maxGames, !ids.contains(0), ids.isSubset(of:owned) else { throw CMError.unsupported }
        var b = PB()
        for id in ids.sorted() {
            var game = PB()
            game.fixed(2,UInt64(id))
            b.bytes(1,game.data)
        }
        b.number(2,os)
        return frame(742,header:header,b)
    }
}
