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
    @ObservationIgnored private var foreground = true
    @ObservationIgnored private var resumeWaiter: CheckedContinuation<Void,Never>?
    @ObservationIgnored private var waitingForGuard = false
    @ObservationIgnored private var guardRPC = false

    var signingIn: Bool { busy && account == nil }

    // Pausing the transport must not destroy the server-side approval request.
    func setForeground(_ active: Bool) {
        foreground = active
        if active {
            resumeLogin()
        } else if account != nil {
            disconnect("Ön plan oturumu durdu. Yeniden bağlan.")
        } else if waitingForGuard && !guardRPC {
            releaseTransport()
        }
    }

    private func releaseTransport() {
        connection?.onClose = nil
        connection?.close()
        connection = nil
    }

    private func resumeLogin() {
        let waiter = resumeWaiter
        resumeWaiter = nil
        waiter?.resume()
    }

    private func waitUntilActive(_ deadline: ContinuousClock.Instant? = nil) async throws {
        try Task.checkCancellation()
        while !foreground {
            await withCheckedContinuation { resumeWaiter = $0 }
            try Task.checkCancellation()
        }
        if let deadline, ContinuousClock.now >= deadline { throw CMError.expired }
    }

    private func transport() async throws -> CMConnection {
        while true {
            try await waitUntilActive()
            if let connection { return connection }
            let attempt = generation
            let cm = try await CMConnection.open()
            guard generation == attempt, !Task.isCancelled else {
                cm.close()
                throw CancellationError()
            }
            if !foreground { cm.close(); continue }
            connection = cm
            cm.onClose = { [weak self, weak cm] error in
                guard let self, let cm, self.generation == attempt, self.connection === cm else { return }
                self.connection = nil
                // During sign-in the operation owns errors and resumes polling on a fresh CM.
                if !self.signingIn { self.fail(error) }
            }
            return cm
        }
    }

    private func retryable(_ error: Error) -> Bool {
        if error is URLError { return true }
        if let cm = error as? CMError {
            return cm == .expired || cm == .unavailable || cm == .cancelled
        }
        return !(error is CancellationError) && connection == nil
    }

    // Retry a status query only. Never replay a password, code or new challenge.
    private func poll(_ body: PB, until deadline: ContinuousClock.Instant) async throws -> PB {
        for retry in 0...1 {
            do {
                let cm = try await transport()
                try await waitUntilActive(deadline)
                guard connection === cm else { throw CMError.cancelled }
                let attempt = generation
                guardRPC = true
                defer { if generation == attempt { guardRPC = false } }
                return try await cm.call("Authentication.PollAuthSessionStatus",body)
            } catch {
                try Task.checkCancellation()
                guard retry == 0, retryable(error), ContinuousClock.now < deadline else { throw error }
                releaseTransport()
                try await waitUntilActive(deadline)
                try await Task.sleep(for:.seconds(1))
            }
        }
        throw CMError.unavailable
    }

    var canResume: Bool { hasSaved || inMemory != nil }

    func disconnect(_ reason: String = "Bağlantı kapatıldı.") {
        generation += 1
        operation?.cancel()
        operation = nil
        writer?.cancel()
        writer = nil
        resumeLogin()
        waitingForGuard = false
        guardRPC = false
        releaseTransport()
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
                let ticket: AccountTicket
                switch login {
                case .saved:
                    guard let stored = inMemory ?? SteamSecurity.load() else { throw CMError.expired }
                    ticket = stored
                case .qr:
                    let cm = try await transport()
                    let start = try await cm.call("Authentication.BeginAuthSessionViaQR", CM.qr())
                    ticket = try await authorize(start,qrMode:true)
                case .password(let name, let password):
                    let cm = try await transport()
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
                    ticket = try await authorize(start,qrMode:false,fallbackName:name)
                }
                guard attempt == generation else { return }
                qr = nil
                codeType = nil
                message = "Steam hesabı doğrulanıyor…"
                let required = ticket.steamID.isEmpty ? expected : ticket.steamID
                if let expected, expected != required { throw CMError.mismatch }
                let (id,games) = try await finishSignIn(ticket, expected:required)
                guard attempt == generation else { return }
                let confirmed = AccountTicket(name:ticket.name,refresh:ticket.refresh,steamID:id)
                inMemory = confirmed
                var note = ""
                if remember {
                    do { try SteamSecurity.save(confirmed); hasSaved = true }
                    catch { hasSaved = false; note = " Keychain kaydı başarısız." }
                }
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

    private func finishSignIn(_ ticket: AccountTicket, expected: String?) async throws -> (String, [Game]) {
        for retry in 0...1 {
            do {
                let cm = try await transport()
                let id = try await cm.logOn(user:ticket.name,token:ticket.refresh,expected:expected)
                try await waitUntilActive()
                guard connection === cm else { throw CMError.cancelled }
                message = "Oyunlar alınıyor…"
                let games = try await cm.library()
                try await waitUntilActive()
                guard connection === cm else { throw CMError.cancelled }
                return (id,games)
            } catch {
                try Task.checkCancellation()
                guard retry == 0, retryable(error) else { throw error }
                releaseTransport()
                message = "Onay alındı. Steam bağlantısı yenileniyor…"
            }
        }
        throw CMError.unavailable
    }

    private func authorize(_ start: PB, qrMode: Bool, fallbackName: String = "") async throws -> AccountTicket {
        try Task.checkCancellation()
        waitingForGuard = true
        let attempt = generation
        defer { if generation == attempt { waitingForGuard = false } }
        if !foreground { releaseTransport() }
        guard var client = start.value(1), let request = start.blob(qrMode ? 3 : 2),
              !request.isEmpty else { throw CMError.malformed }
        let interval = Float(bitPattern:UInt32(truncatingIfNeeded:start.value(qrMode ? 4 : 3) ?? 0))
        guard interval.isFinite, interval > 0, interval <= 60 else { throw CMError.malformed }
        let end = ContinuousClock.now + .seconds(180)
        let steam = qrMode ? nil : start.value(5)
        var guardType: UInt64?
        if qrMode {
            try showQR(start.string(2))
        } else {
            let options = try start.all(4).compactMap { try PB($0).value(1) }
            let codeOption = options.first(where:{ $0 == 2 || $0 == 3 })
            guardType = codeOption
            if options.contains(1) {
                message = "Oturum doğrulanıyor…"
            } else if options.contains(4) || options.contains(5) {
                message = options.contains(4)
                    ? "Girişi Steam Guard’da onayla ve buraya dön. Onay otomatik kontrol edilecek."
                    : "E-postandaki giriş isteğini onayla ve buraya dön."
                if steam != nil { codeType = codeOption }
            } else if let type = codeOption, steam != nil {
                codeType = type
                message = type == 2 ? "E-postana gelen Steam Guard kodunu gir." : "Steam Guard kodunu gir."
                while submittedCode == nil {
                    try await waitUntilActive(end)
                    try await Task.sleep(for:.milliseconds(300))
                }
            } else { throw CMError.unsupported }
        }
        while ContinuousClock.now < end {
            try await waitUntilActive(end)
            if let value = submittedCode, let steam, let type = guardType {
                submittedCode = nil
                var code = PB()
                code.number(1,client)
                code.fixed(2,steam)
                code.text(3,value)
                code.number(4,type)
                let cm = try await transport()
                try await waitUntilActive(end)
                guardRPC = true
                defer { if generation == attempt { guardRPC = false } }
                _ = try await cm.call("Authentication.UpdateAuthSessionWithSteamGuardCode",code)
                message = "Kod gönderildi. Steam onayı bekleniyor…"
            }
            try await Task.sleep(for:.seconds(max(1,Double(interval))))
            try await waitUntilActive(end)
            if submittedCode != nil { continue }
            var requestBody = PB()
            requestBody.number(1,client)
            requestBody.bytes(2,request)
            let status = try await poll(requestBody,until:end)
            try Task.checkCancellation()
            if !foreground { releaseTransport() }
            if let newID = status.value(1), newID != 0 { client = newID }
            if qrMode, let url = status.string(2), !url.isEmpty { try showQR(url) }
            if let refresh = status.string(3), !refresh.isEmpty {
                let returned = status.string(6) ?? ""
                let name = returned.isEmpty ? fallbackName : returned
                guard !name.isEmpty else { throw CMError.malformed }
                submittedCode = nil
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
