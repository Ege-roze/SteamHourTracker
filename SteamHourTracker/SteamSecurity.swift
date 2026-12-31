#if NATIVE_IOS
import Foundation
import Security
import zlib

struct AccountTicket: Codable {
    let name: String
    let refresh: String
    let steamID: String
}

enum SteamSecurity {
    private static var query: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:(Bundle.main.bundleIdentifier ?? "SteamHourTracker") + ".session.v1",
         kSecAttrAccount as String:"steam-client"]
    }

    static func erase() throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound { throw CMError.unavailable }
    }

    static func load() -> AccountTicket? {
        var q = query
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(AccountTicket.self,from:data)
    }

    static func save(_ ticket: AccountTicket) throws {
        var q = query
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        q[kSecValueData as String] = try JSONEncoder().encode(ticket)
        try erase()
        guard SecItemAdd(q as CFDictionary,nil) == errSecSuccess else { throw CMError.unavailable }
    }

    // Convert the public components supplied by Steam to the PKCS#1 key format SecKey imports.
    static func encrypt(_ password: String, key: PB) throws -> String {
        func der(_ tag: UInt8, _ data: Data) -> Data {
            var encoded = Data([tag])
            if data.count < 128 { encoded.append(UInt8(data.count)) }
            else if data.count < 256 { encoded.append(contentsOf:[0x81,UInt8(data.count)]) }
            else { encoded.append(contentsOf:[0x82,UInt8(data.count >> 8),UInt8(data.count & 255)]) }
            encoded.append(data)
            return encoded
        }
        func integer(_ field: Int) throws -> Data {
            guard var hex = key.string(field), !hex.isEmpty, hex.count <= 1024 else { throw CMError.malformed }
            if hex.count % 2 != 0 { hex = "0" + hex }
            var bytes = Data()
            while !hex.isEmpty {
                guard let value = UInt8(hex.prefix(2),radix:16) else { throw CMError.malformed }
                bytes.append(value)
                hex.removeFirst(2)
            }
            if let first = bytes.first, first >= 128 { bytes.insert(0,at:0) }
            return der(2,bytes)
        }
        let encoded = try der(0x30, integer(1) + integer(2))
        let options: [String:Any] = [kSecAttrKeyType as String:kSecAttrKeyTypeRSA,
                                     kSecAttrKeyClass as String:kSecAttrKeyClassPublic]
        guard let rsa = SecKeyCreateWithData(encoded as CFData, options as CFDictionary, nil),
              SecKeyGetBlockSize(rsa) >= 256,
              let result = SecKeyCreateEncryptedData(rsa,.rsaEncryptionPKCS1,Data(password.utf8) as CFData,nil)
        else { throw CMError.malformed }
        return (result as Data).base64EncodedString()
    }

    static func decompress(_ data: Data, _ size: Int) throws -> Data {
        guard size > 0, size <= CM.limit, !data.isEmpty else { throw CMError.malformed }
        var output = Data(count:size)
        var stream = z_stream()
        let result = inflateInit2_(&stream, MAX_WBITS + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard result == Z_OK else { throw CMError.malformed }
        defer { inflateEnd(&stream) }
        let code = data.withUnsafeBytes { (source:UnsafeRawBufferPointer) -> Int32 in
            output.withUnsafeMutableBytes { (target:UnsafeMutableRawBufferPointer) -> Int32 in
                stream.next_in = UnsafeMutablePointer(mutating:source.bindMemory(to:UInt8.self).baseAddress)
                stream.avail_in = UInt32(data.count)
                stream.next_out = target.bindMemory(to:UInt8.self).baseAddress
                stream.avail_out = UInt32(size)
                return inflate(&stream,Z_FINISH)
            }
        }
        guard code == Z_STREAM_END, stream.avail_out == 0, stream.avail_in == 0 else { throw CMError.malformed }
        return output
    }
}
#endif
