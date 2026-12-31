#if NATIVE_IOS
import SwiftUI
import SafariServices
import CoreImage
import CoreImage.CIFilterBuiltins

struct SteamPanel: View {
    let steam: SteamEngine
    let profile: String?
    let save: (Game) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var appID = ""
    @State private var user = ""
    @State private var password = ""
    @State private var code = ""
    @State private var remember = false
    @State private var message = ""
    @State private var task: Task<Void,Never>?
    @State private var warning = false
    @State private var webLogin = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(steam.message)
                    if let account = steam.account {
                        Text("SteamID64 · " + account).font(.caption).textSelection(.enabled)
                        if steam.enabled {
                            Button("Steam modunu kapat") { steam.disable() }
                        } else {
                            Button("Steam modunu aç") { warning = true }
                                .disabled(steam.busy || steam.submitting || steam.library.isEmpty)
                            Button("Oyun ve süreleri yenile") { steam.refresh() }.disabled(steam.busy)
                        }
                        Button("Bağlantıyı kes") { steam.disconnect() }
                    } else if steam.busy {
                        if let url = steam.qr {
                            QRCode(value:url).privacySensitive()
                        }
                        if let type = steam.codeType {
                            SecureField(type == 2 ? "E-posta kodu" : "Steam Guard kodu",text:$code)
                                .textContentType(.oneTimeCode).autocorrectionDisabled()
                            Button("Kodu gönder") { steam.submit(code); code = "" }.disabled(code.isEmpty)
                        }
                        ProgressView("Steam yanıtı bekleniyor…")
                        Button("İptal",role:.cancel) { steam.disconnect(); code = "" }
                    } else if steam.canResume {
                        Button("Kayıtlı oturuma bağlan") {
                            steam.connect(.saved,expected:profile,remember:steam.hasSaved)
                        }
                        webButton
                    } else {
                        credentials
                    }
                    if steam.canResume && !steam.busy {
                        Button("Çıkış yap ve oturumu unut",role:.destructive) { steam.forget() }
                    }
                } header: { Text("Steam hesabı") } footer: {
                    if steam.account != nil {
                        Text("Oyunlarını Kütüphane’den ana ekrana ekle. Steam modu yalnızca ön planda çalışır. Oyun süresini Steam belirler.")
                    } else {
                        Text("QR için kodu Steam Guard ile başka bir ekrandan tara. Tek telefonda hesap adını ve şifreni kullan. Giriş doğrudan Valve sunucularına yapılır. Steam Guard onayından sonra buraya dön.")
                    }
                }
                if !steam.busy {
                    Section {
                        TextField("App ID · Ör. 730", text:$appID).keyboardType(.numberPad)
                        Button("Mağazada bul ve ekle") { lookup() }
                            .disabled(appID.isEmpty || task != nil)
                        if task != nil { ProgressView() }
                        if !message.isEmpty { Text(message) }
                    } header: { Text("Tek oyun") } footer: {
                        Text("Mağazadan eklenen oyunlar için yerel sayaç kullanılabilir. Steam modunda yalnızca giriş yapılan hesabın kütüphanesi geçerlidir.")
                    }
                }
            }
            .navigationTitle("Steam")
            .sheet(isPresented:$webLogin) {
                SteamWebLogin().ignoresSafeArea()
            }
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button("Kapat") { dismiss() }
                }
            }
            .alert("Steam modunu aç?",isPresented:$warning) {
                Button("Vazgeç",role:.cancel) {}
                Button("Aç",role:.destructive) { steam.enable(); dismiss() }
            } message: {
                Text("Başlattığın oyunlar çalıştırılmadan Steam’e bildirilir. Bu işlem Steam Abonelik Sözleşmesi 4.C ile çelişebilir ve hesap kısıtlamasına yol açabilir. Steam süre yazmayı garanti etmez.")
            }
        }
        .overlay {
            if phase != .active { Color.black.ignoresSafeArea() }
        }
        .onDisappear {
            task?.cancel()
            password = ""
            code = ""
        }
    }

    private var webButton: some View {
        Button {
            password = ""
            webLogin = true
        } label: {
            Label("Steam web girişi",systemImage:"safari")
        }
        .accessibilityHint("Resmî Steam giriş sayfasını Safari’de açar.")
    }

    private var credentials: some View {
        Group {
            Toggle("Oturumu bu iPhone’da hatırla",isOn:$remember)
            Text("Hatırlamayı seçersen oturum anahtarı ve hesap bilgisi yalnızca bu cihazın Keychain’inde saklanır. Parola ve doğrulama kodu kaydedilmez.")
                .font(.caption).foregroundStyle(.secondary)
            Button("QR kodu oluştur") {
                password = ""
                steam.connect(.qr,expected:profile,remember:remember)
            }
            webButton
            Text("Web girişi Steam mağazasını açar. Uygulamanın oyun bağlantısı için QR veya aşağıdaki hesap girişi gerekir.")
                .font(.caption).foregroundStyle(.secondary)
            TextField("Steam hesap adı",text:$user).textContentType(.username)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField("Şifre",text:$password).textContentType(.password)
            Button("Steam ile giriş yap") {
                let name = user.trimmingCharacters(in:.whitespacesAndNewlines)
                steam.connect(.password(name,password),expected:profile,remember:remember)
                password = ""
            }.disabled(user.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || password.isEmpty)
        }
    }

    private func lookup() {
        task = Task { @MainActor in
            defer { task = nil }
            do {
                let game = try await SteamClient.lookup(appID.trimmingCharacters(in:.whitespacesAndNewlines))
                try Task.checkCancellation()
                save(game)
                dismiss()
            } catch { message = "Oyun alınamadı. App ID ve bağlantını kontrol et." }
        }
    }
}

// Safari owns sign-in, cookies and navigation. The app cannot read the web session.
private struct SteamWebLogin: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url:URL(string:"https://store.steampowered.com/login/")!)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

private struct QRCode: View {
    let value: String
    private var image: CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output,from:output.extent)
    }
    var body: some View {
        if let image {
            Image(decorative:image,scale:1).interpolation(.none).resizable()
                .scaledToFit().frame(maxWidth:240).padding(22).background(.white)
                .frame(maxWidth:.infinity).accessibilityLabel("Steam Guard giriş QR kodu")
        } else { Text("QR kodu oluşturulamadı.") }
    }
}
#endif
