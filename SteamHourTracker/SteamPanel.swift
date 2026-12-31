#if NATIVE_IOS
import SwiftUI

struct SteamPanel: View {
    let profile: String?
    let save: ([Game], String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var appID = ""
    @State private var steamID = ""
    @State private var key = ""
    @State private var message = ""
    @State private var task: Task<Void,Never>?

    enum Request { case game, library, diagnosis }

    var body: some View {
        NavigationStack {
            Form {
                if !message.isEmpty || task != nil {
                    Section {
                        if task != nil { ProgressView("Steam’e bağlanılıyor…") }
                        else { Text(message) }
                    }
                }
                Section {
                    TextField("App ID · Ör. 730", text:$appID).keyboardType(.numberPad)
                    Button("Oyunu bul ve ekle") { run(.game) }
                        .disabled(appID.isEmpty || task != nil)
                } header: { Text("Tek oyun") } footer: {
                    Text("Steam mağazasından adı alınır ve yerel sayaç oluşturulur. Giriş gerekmez.")
                }

                Section {
                    if let profile {
                        Text("SteamID64 · " + profile)
                    } else {
                        TextField("SteamID64 · 17 hane",text:$steamID).keyboardType(.numberPad)
                    }
                    SecureField("Kişisel Web API anahtarı",text:$key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(profile == nil ? "Kütüphaneyi içe aktar" : "Steam sürelerini güncelle") { run(.library) }
                        .disabled(key.isEmpty || (profile == nil && steamID.isEmpty) || task != nil)
                } header: { Text("Kendi hesabım · isteğe bağlı") } footer: {
                    Text("Anahtar yalnızca api.steampowered.com adresine gönderilir ve kaydedilmez. Steam şifreni girme. Bu sürüm tek profil destekler. İçe aktarılan oyunları Kütüphane’den seçebilirsin.")
                }

                Section {
                    Button("Bağlantıyı test et") { run(.diagnosis) }.disabled(task != nil)
                } footer: {
                    Text("Steam bağlantı dizinini ve WebSocket yanıtını sınar. Oturum açmaz, oyun durumunu değiştirmez.")
                }
            }
            .navigationTitle("Steam")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Kapat") { dismiss() } }
            }
        }
        .onDisappear { task?.cancel(); key = "" }
    }

    private func run(_ request: Request) {
        let account = profile ?? steamID.trimmingCharacters(in:.whitespacesAndNewlines)
        let token = request == .library ? key.trimmingCharacters(in:.whitespacesAndNewlines) : ""
        if request == .library { key = "" }
        task = Task { @MainActor in
            defer { task = nil }
            do {
                switch request {
                case .game:
                    let game = try await SteamClient.lookup(appID.trimmingCharacters(in:.whitespacesAndNewlines))
                    try Task.checkCancellation()
                    save([game],nil)
                case .library:
                    let games = try await SteamClient.library(id:account,key:token)
                    try Task.checkCancellation()
                    guard !games.isEmpty else { message = "Bu profilde görünen oyun yok."; return }
                    save(games,account)
                case .diagnosis:
                    message = try await SteamClient.diagnose()
                }
            } catch SteamDataError.invalidID { message = "Kimlik numarasını kontrol et." }
            catch SteamDataError.noGame { message = "Mağazada bu App ID için bir oyun bulunamadı." }
            catch SteamDataError.privateLibrary { message = "Kütüphane görünmüyor. Profilin oyun gizliliğini kontrol et." }
            catch SteamDataError.invalidKey { message = "Steam Web API anahtarını ve erişim iznini kontrol et." }
            catch SteamDataError.noEndpoint { message = "Uygun Steam sunucusu bulunamadı." }
            catch { message = "Steam yanıtı alınamadı. Bağlantını kontrol edip tekrar dene." }
        }
    }
}
#endif
