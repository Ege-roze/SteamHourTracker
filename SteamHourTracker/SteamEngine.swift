#if NATIVE_IOS
import Foundation
import Observation

@MainActor @Observable
final class SteamEngine {
    enum Login {
        case qr
        case password(String, String)
        case saved
    }
    private(set) var message = "Steam bağlantısı kapalı"
    private(set) var qr: String?
    private(set) var codeType: UInt64?
    private(set) var busy = false
    private(set) var account: String?
    private(set) var enabled = false
    private(set) var library: [Game] = []
    private(set) var revision = 0
    private(set) var hasSaved = SteamSecurity.load() != nil
    private(set) var submitting = false
    private(set) var announced: Set<UInt32> = []
    @ObservationIgnored private var connection: CMConnection?
    @ObservationIgnored private var operation: Task<Void,Never>?
    @ObservationIgnored private var writer: Task<Void,Never>?
    @ObservationIgnored private var submittedCode: String?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var desired: Set<UInt32> = []
    private var inMemory: AccountTicket?

    var canResume: Bool { hasSaved || inMemory != nil }

    func disconnect(_ reason: String = "Bağlantı kapatıldı.") {
        generation += 1
        operation?.cancel()
        operation = nil
        writer?.cancel()
        writer = nil
        connection?.onClose = nil
        connection?.close()
        connection = nil
        account = nil
        enabled = false
        library = []
        busy = false
        submitting = false
        submittedCode = nil
        codeType = nil
        qr = nil
        desired = []
        announced = []
        message = reason
    }

    func forget() {
        disconnect("Çıkış yapıldı. Yerel hedefler korundu.")
        inMemory = nil
        do { try SteamSecurity.erase(); hasSaved = false }
        catch { message = "Keychain kaydı silinemedi. Cihaz kilidini kontrol et." }
    }

    func submit(_ code: String) {
        guard codeType != nil else { return }
        let value = code.trimmingCharacters(in:.whitespacesAndNewlines).uppercased()
        guard value.count == 5, value.allSatisfy({ $0.isASCII && ($0.isNumber || $0.isLetter) })
        else { message = "Steam Guard’ın 5 karakterli kodunu gir."; return }
        codeType = nil
        submittedCode = value
    }

    func connect(_ login: Login, expected: String?, remember: Bool) {
        guard !busy, account == nil else { return }
        disconnect("Steam’e bağlanılıyor…")
        let attempt = generation
        busy = true
        operation = Task { [weak self] in
            guard let self else { return }
            do {
                let cm = try await CMConnection.open()
                guard attempt == generation else { cm.close(); return }
                connection = cm
                cm.onClose = { [weak self] error in
                    guard let self, self.generation == attempt else { return }
                    self.fail(error)
                }
                let ticket: AccountTicket
                switch login {
                case .saved:
                    guard let stored = inMemory ?? SteamSecurity.load() else { throw CMError.expired }
                    ticket = stored
                case .qr:
                    let start = try await cm.call("Authentication.BeginAuthSessionViaQR", CM.qr())
                    ticket = try await authorize(cm,start,qrMode:true)
                case .password(let name, let password):
                    var keyRequest = PB()
                    keyRequest.text(1,name)
                    let key = try await cm.call("Authentication.GetPasswordRSAPublicKey",keyRequest)
                    guard let timestamp = key.value(3) else { throw CMError.malformed }
                    var q = PB()
                    q.text(2,name)
                    q.text(3,try SteamSecurity.encrypt(password,key:key))
                    q.number(4,timestamp)
                    q.number(7,remember ? 1 : 0)
                    q.text(8,"Client")
                    q.bytes(9,CM.device())
                    let start = try await cm.call("Authentication.BeginAuthSessionViaCredentials",q)
                    ticket = try await authorize(cm,start,qrMode:false)
                }
                guard attempt == generation else { return }
                qr = nil
                codeType = nil
                message = "Steam hesabı doğrulanıyor…"
                let required = ticket.steamID.isEmpty ? expected : ticket.steamID
                if let expected, expected != required { throw CMError.mismatch }
                let id = try await cm.logOn(user:ticket.name,token:ticket.refresh,expected:required)
                guard attempt == generation else { return }
                let confirmed = AccountTicket(name:ticket.name,refresh:ticket.refresh,steamID:id)
                inMemory = confirmed
                var note = ""
                if remember {
                    do { try SteamSecurity.save(confirmed); hasSaved = true }
                    catch { hasSaved = false; note = " Keychain kaydı başarısız." }
                }
                message = "Oyunlar alınıyor…"
                let games = try await cm.library()
                guard attempt == generation else { return }
                library = games
                account = id
                revision += 1
                message = "Steam bağlı · \(games.count) oyun." + note
                busy = false
                operation = nil
            } catch {
                if generation == attempt { fail(error) }
            }
        }
    }

    private func authorize(_ cm: CMConnection, _ start: PB, qrMode: Bool) async throws -> AccountTicket {
        guard var client = start.value(1), let request = start.blob(qrMode ? 3 : 2),
              !request.isEmpty else { throw CMError.malformed }
        let interval = Float(bitPattern:UInt32(truncatingIfNeeded:start.value(qrMode ? 4 : 3) ?? 0))
        guard interval.isFinite, interval > 0, interval <= 60 else { throw CMError.malformed }
        let end = ContinuousClock.now + .seconds(180)
        let steam = qrMode ? nil : start.value(5)
        if qrMode {
            try showQR(start.string(2))
        } else {
            let options = try start.all(4).compactMap { try PB($0).value(1) }
            if options.contains(4) {
                message = "Steam uygulamasında bu cihazdan gelen giriş isteğini onayla ve geri dön."
            } else if let type = options.first(where:{ $0 == 2 || $0 == 3 }), let steam {
                codeType = type
                message = type == 2 ? "E-postana gelen Steam Guard kodunu gir." : "Steam Guard kodunu gir."
                while submittedCode == nil {
                    try await Task.sleep(for:.milliseconds(300))
                    guard ContinuousClock.now < end else { throw CMError.expired }
                }
                var code = PB()
                code.number(1,client)
                code.fixed(2,steam)
                code.text(3,submittedCode ?? "")
                submittedCode = nil
                code.number(4,type)
                _ = try await cm.call("Authentication.UpdateAuthSessionWithSteamGuardCode",code)
            } else if options.contains(5) {
                message = "E-postandaki giriş isteğini onayla ve geri dön."
            } else if !options.contains(1) { throw CMError.unsupported }
        }
        while ContinuousClock.now < end {
            try await Task.sleep(for:.seconds(max(1,Double(interval))))
            guard ContinuousClock.now < end else { break }
            var poll = PB()
            poll.number(1,client)
            poll.bytes(2,request)
            let status = try await cm.call("Authentication.PollAuthSessionStatus",poll)
            if let newID = status.value(1), newID != 0 { client = newID }
            if qrMode, let url = status.string(2), !url.isEmpty { try showQR(url) }
            if let refresh = status.string(3), !refresh.isEmpty,
               let name = status.string(6), !name.isEmpty {
                return AccountTicket(name:name,refresh:refresh,steamID:steam.map { String($0) } ?? "")
            }
        }
        throw CMError.expired
    }

    private func showQR(_ url: String?) throws {
        guard let url, url.hasPrefix("https://s.team/q/"), url.utf8.count < 512 else { throw CMError.malformed }
        qr = url
        message = "Kendi Steam Guard uygulamanla tara. Kodu paylaşma."
    }

    func refresh() {
        guard let cm = connection, !busy, account != nil, !enabled else { return }
        let attempt = generation
        busy = true
        message = "Steam süreleri güncelleniyor…"
        operation = Task {
            do {
                let games = try await cm.library()
                guard generation == attempt else { return }
                library = games
                revision += 1
                busy = false
                message = "Steam güncellendi · \(games.count) oyun."
                operation = nil
            } catch { if generation == attempt { fail(error) } }
        }
    }

    func enable() {
        guard account != nil, !busy, !submitting else { return }
        enabled = true
        message = "Steam modu açık · Başlatmak için oyun seç."
    }

    func disable() {
        guard enabled else { return }
        setGames([])
        enabled = false
        message = "Steam modu kapalı."
    }

    func accepts(_ id: UInt32) -> Bool {
        guard enabled, let cm = connection, cm.owned.contains(id) else {
            message = "Bu oyun bağlı hesabın kütüphanesinde bulunamadı."
            return false
        }
        guard desired.count < CM.maxGames else {
            message = "En fazla \(CM.maxGames) oyun seçebilirsin."
            return false
        }
        return true
    }

    // Only the latest desired set matters. Never let two WebSocket writes race.
    func setGames(_ ids: Set<UInt32>) {
        guard enabled, let cm = connection else { return }
        desired = ids
        guard writer == nil, desired != announced else { return }
        let attempt = generation
        submitting = true
        writer = Task {
            do {
                while desired != announced {
                    let snapshot = desired
                    try await cm.play(snapshot)
                    guard attempt == generation else { return }
                    announced = snapshot
                }
                submitting = false
                writer = nil
                if enabled {
                    message = announced.isEmpty ? "Steam bağlı · Duraklatıldı." : "Steam’e bildirildi · \(announced.count) oyun."
                }
            } catch { if generation == attempt { fail(error) } }
        }
    }

    private func fail(_ error: Error) {
        let reason: String
        switch error {
        case CMError.mismatch: reason = "Farklı hesap algılandı. Yerel profil değiştirilmedi."
        case CMError.expired: reason = "Steam yanıt süresi doldu. Yeniden bağlan."
        case CMError.occupied: reason = "Başka cihazda oyun açık. Bu oturum durdu."
        case CMError.unsupported: reason = "Bu işlem desteklenmiyor. Steam Guard veya QR yöntemini kontrol et."
        case CMError.malformed: reason = "Beklenmeyen Steam yanıtı. Bağlantı durdu."
        case CMError.result(let n): reason = "Steam işlemi reddetti (\(n)). Giriş ve Steam Guard durumunu kontrol et."
        case SteamDataError.privateLibrary: reason = "Steam kütüphanesi okunamadı."
        default: reason = "Bağlantı kesildi. Yeniden bağlan."
        }
        disconnect(reason)
    }
}
#endif
