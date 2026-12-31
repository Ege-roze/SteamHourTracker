# SteamHourTracker iOS · 0.2.1

Türkçe SwiftUI istemcisi, iOS 26 ve iPhone SE (2022) için tasarlandı. iPhone, Valve sunucularına doğrudan bağlanır. Ayrı bir uygulama sunucusu gerekmez. Bu, gerçek cihazda ve kişisel hesapla henüz sınanmamış deneysel bir istemcidir.

**Hesap riski var.** [Steam Abonelik Sözleşmesi 4.C](https://store.steampowered.com/subscriber_agreement/#4), otomasyonla sahte oynama sürelerini yasaklar. Oyun çalıştırmadan etkinlik bildirmek hesap kısıtlamasına yol açabilir. Varsayılan yerel mod Steam’e oyun bildirmez. Steam modu her bağlantı sonrasında ayrıca onay ister. İstemcinin iletimi tamamlaması Steam’in etkinliği kabul ettiğini veya süre yazdığını kanıtlamaz.

## Giriş ve kullanım

1. iPhone sürümünde ana sayfada **Steam’e bağlan** seçeneğini aç. 0.1 sürümündeki kişisel API anahtarına artık gerek yok.
2. Tek telefonda hesap adı ve parola girişini kullan. Steam Guard bildirimini onaylayıp uygulamaya dön veya istenen e-posta ya da mobil kodu gir. Steam Guard için uygulama değiştirdiğinde bekleyen istek bellekte korunur. Üç dakika içinde geri döndüğünde uygulama aynı onayı kontrol eder. Uygulamayı zorla kapatmak isteği sonlandırır. Steam web girişi resmî mağazayı Safari görünümünde açar. Tarayıcıdaki oturum uygulamaya aktarılmaz. QR girişinde kodu kendi Steam Guard uygulamanla başka bir ekrandan tarayabilmen gerekir. QR kodunu, parolanı ve oturum bilgilerini başkalarıyla paylaşma.
3. Hesap numaranı ve kütüphane sayısını doğrula. Kütüphane sekmesindeki artı işaretiyle oyun seç. Oyun adına dokunarak 1–10.080 dakika arası hedef belirle. Sıfır hedef sınırsızdır.
4. Yerel sayaç ile Steam modu ayrıdır. Mod değişikliği sayaçları duraklatır. Steam modunda sadece bağlı hesabın kütüphanesinden gelen oyunlar seçilebilir. Duraklatma, hedef tamamlama ve listeden çıkarma etkin listeyi günceller. Başka cihazda oynama engeli gelirse bağlantı kapanır. Uygulama diğer cihazın oturumunu zorla sonlandırmaz.
5. Sayacı durdurduktan sonra **Steam modunu kapat** ve **Oyun ve süreleri yenile** ile Valve’dan güncel değerleri iste. Oyun ayrıntılarında yerel sayaç, Steam toplamı ve varsa son iki okuma arasındaki dakika farkı ayrı görünür. Steam gecikmeli güncelleyebilir. Fark başka cihazlardaki süreleri de kapsayabilir.
6. **Bağlantıyı kes** yeniden bağlantı için bellekteki oturum anahtarını korur. **Çıkış yap ve oturumu unut** bellekteki ve Keychain’deki yerel oturum bilgisini siler. Valve tarafındaki tüm cihaz oturumlarını iptal etmez. Yerel oyun ve hedef geçmişi korunur. Bu sürüm tek profil içindir ve farklı SteamID ile verileri birleştirmez.

## Veri güvenliği ve sınırlar

- Giriş ekranı yalnızca NATIVE_IOS derlemesinde vardır. WebAssembly önizlemesi örnek verilerle çalışır. Önizlemeye kimlik bilgisi girilmez.
- Parola, Steam’in verdiği açık anahtarla Apple Security üzerinden şifrelenir. WebSocket bağlantısı TLS kullanır. Parola ve kod diske yazılmaz. Hatırlama seçeneği açıkken hesap adı, SteamID ve yenileme anahtarı cihaz kilidi açıkken erişilebilir, bu cihaza özel Keychain kaydına yazılır. Bu uygulama Valve tarafından yayımlanmamıştır.
- Kütüphane, SteamID, hedefler ve süreler uygulama dizininde dosya korumalı JSON biçiminde saklanır. Haftalık süre yerel pazartesi başlar ve eşzamanlı oyunları ayrı ayrı toplar. Etkin sayacın durumu yaklaşık dakikada bir kaydedilir. Beklenmedik kapanışta son kayıt sonrası süre kaybolabilir.
- Sayaç etkin olduğunda otomatik kilit engellenir. Ay simgesi parlaklığı düşürür. Gece modunda ekran her dakika yenilenir, süre hedefi için ayrı bir zamanlayıcı kullanılır. Odak kaybı, kilit veya arka plana geçiş aktif oyun oturumunu sonlandırır. Sürekli arka plan çalışması ve otomatik yeniden giriş yoktur.
- Hesap açıkken bağlantı kesilirse Steam modunun kapanması ve sayacın duraklaması beklenir. Ağ kopması sunucu yanıt süresi dolana kadar fark edilmeyebilir.

## Derleme

Xcode 26 veya daha güncel bir sürümle SteamHourTracker.xcodeproj dosyasını aç. Hedefte kişisel imzalama ekibi ve benzersiz Bundle Identifier seç. Debug ve Release için NATIVE_IOS tanımlıdır. iPhone’u seçip Run ile kur. Harici Swift paketi yoktur.

Tam kaynak paketinde Swift 6 ile `sh Tests/test.sh` çalıştırılır. GitHub Actions iş akışı ios-build dalına gönderimde otomatik tetiklenir. Ana dalda mevcutsa elle de başlatılabilir. macOS üzerinde kontrolleri çalıştırır, Xcode ile iPhone için imzasız bir IPA oluşturmayı dener. Kurulum için imza gerekir. Dar kapsamlı Xcode ZIP’i uygulama kaynaklarını, projeyi ve lisansı içerir.

## Doğrulama

- GitHub Actions üzerinde 21 veri ve sayaç kontrolü, 16 protokol kontrolü ve 15 sahte bağlantı kontrolü çalışır. Uygulama geçişi, bağlantının yenilenmesi, isteğin iptali ve kod tekrarının önlenmesi sahte bağlantı ile test edilir.
- Kimlik bilgisi içermeyen bir ağ kontrolünde gerçek Steam sunucusu ClientHello ve QR giriş başlangıcını kabul etti. Swift’in ürettiği iki istek bayt düzeyinde bu kontrolle karşılaştırıldı. Hiçbir QR kodu kaydedilmedi veya onaylanmadı.
- Xcode derlemesi, Apple Keychain, Apple Security ile giriş, Steam Guard, hesaba özel kütüphane, gerçek oyun bildirimi, süre değişimi, parlaklık ve pil tüketimi cihazda doğrulanmadı.

## Başvurular

Windows projesi [SteamHourTracker](https://github.com/Ege-roze/SteamHourTracker/tree/fa7f44ca97d0b53de6d6652348b07f823df33c49). Protokol için [SteamDatabase mesaj tanımları](https://github.com/SteamDatabase/Protobufs/tree/b0fca8f/steam) ve [SteamKit istemci akışı](https://github.com/SteamRE/SteamKit/tree/2695acd/SteamKit2/SteamKit2/Steam) incelendi. Swift kodu kendi sınırlı ileti kodlayıcısını kullanır. Valve bu protokolü değiştirebilir.
