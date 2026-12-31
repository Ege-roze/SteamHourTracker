# SteamHourTracker iOS · 0.1

Kişisel kullanım için Türkçe SwiftUI prototipi. Hedef cihaz iOS 26 çalıştıran iPhone SE (2022). Uygulama için kiralık sunucu veya açık bir PC gerekmez. Valve verilerine erişmek için internet gerekir.

**Sayaç cihazda çalışır.** Uygulama Steam hesabına oyun etkinliği bildirmez. Sayaç başlatmak Steam’de süre veya kart kazandırmaz. Steam istemci girişi, Steam Guard, otomatik kart toplama ve kilit ekranında sürekli çalışma bu sürümde yoktur. [Steam Abonelik Sözleşmesi, bölüm 4.C](https://store.steampowered.com/subscriber_agreement/#4) sahte oynama süresini açıkça kapsar.

## Deneme

- Tarayıcı önizlemesi aynı Swift dosyalarının SwiftUI alt kümesiyle hazırlanan WebAssembly derlemesidir. Örnek veriler içerir. Yenileme değişiklikleri siler. Ağ istekleri, disk, parlaklık ve otomatik kilit denetimi yalnızca Xcode hedefinde etkinleşir.
- Oyun kartının sağındaki düğme yerel sayacı başlatır veya duraklatır. Oyunun adına dokunarak hedefi değiştir veya sayacı sıfırla. Hedef 0 ise sayaç sınırsız çalışır. Diğer hedefler 1–10.080 dakika arasındadır.
- Haftalık toplam pazartesi yerel saatle başlar. İki oyun beş dakika birlikte çalışırsa toplam on oyun dakikasıdır. Hedef sayacını sıfırlamak haftalık geçmişi değiştirmez.
- Ay simgesi gece modunu açar. iPhone’da bu mod parlaklığı %4 seviyesine indirir ve ekranı dakikada bir yeniler. Çıkışta eski parlaklık geri yüklenir. En az bir sayaç çalışırken otomatik kilit engellenir. Odak kaybı veya ekran kilidi bütün sayaçları duraklatır. Devam etmek için yeniden başlat düğmesine dokun.
- iOS sürümü boş açılır. Kütüphane → Steam’den oyun ekle altında App ID olarak 730 ile başla. Güncel Steam mağazası kullanılamazsa veya oyun kaldırılmışsa sorgu başarısız olabilir.

## Steam bağlantısı

Ayarlar → Bağlantı ve kütüphane → Bağlantıyı test et, Valve sunucu dizinini okur ve en fazla iki WebSocket adresine sırayla ping gönderir. Yanıt alınması yalnızca ağ düzeyinde erişimi doğrular.

İsteğe bağlı tek profil aktarımı [GetOwnedGames](https://partner.steamgames.com/doc/webapi/IPlayerService#GetOwnedGames) kullanır. Yalnızca kendi SteamID64 bilgin ve kişisel Web API anahtarınla, doğrudan iPhone’da kullan. Steam şifreni girme. Anahtar URL’ye yazılmaz, HTTP üst bilgisinde Valve’a iletilir ve diske kaydedilmez. Her güncellemede tekrar gerekir. Steam’in döndürdüğü toplam dakikalar son içe aktarma anına aittir. Gizlilik ayarları sonucu etkileyebilir. İlk başarılı içe aktarma o profili seçer. Birden fazla profil ve profil değiştirme desteği henüz yoktur.

Profil numarası, oyun listesi ve sayaçlar uygulama dizininde korumalı JSON dosyasında tutulur. Yazma işlemleri durum değişimlerinde ve etkin sayaç varken yaklaşık dakikada bir yapılır. Beklenmedik kapanış son kayıttan sonraki süreyi kaybettirebilir. Yeniden açılışta sayaçlar duraklatılmıştır.

## Derleme ve kontroller

Xcode 26 veya yenisiyle SteamHourTracker.xcodeproj dosyasını aç. SteamHourTracker hedefinde kendi imzalama ekibini ve benzersiz Bundle Identifier değerini seç. NATIVE_IOS koşulu Debug ve Release için tanımlıdır. Aygıtı seçip Run ile kur. Bağımlılık yoktur.

Tam geliştirme deposunda Swift 6 ile `sh Tests/test.sh` çalıştırılabilir. GitHub Actions iş akışı yalnızca elle tetiklenir. macOS üzerinde kontrolleri çalıştırır, iPhone için imzasız bir IPA üretmeyi dener. Cihaza kurmak için imza gerekir. Dar kapsamlı Xcode ZIP’inde yalnızca uygulama kaynakları, proje ve lisans bulunur.

Bu aşamada SwiftUI önizlemesi, süre kontrolleri ve yanıt ayrıştırma denendi. Xcode derlemesi, gerçek hesap içe aktarma, parlaklık geri yükleme, bellek ve pil ölçümü iPhone’da doğrulanmalıdır. Denemede bir dakikalık hedef, iki eşzamanlı oyun, arka plana geçiş, uygulamayı yeniden açma ve gece modunda hedefe ulaşma senaryolarını kullan.

## Windows sürümüyle ilişki

[Ege-roze/SteamHourTracker](https://github.com/Ege-roze/SteamHourTracker/tree/fa7f44ca97d0b53de6d6652348b07f823df33c49) projesinin SteamWorker, Form1.Progress ve WeeklyPlaytime davranışları referans alındı. Windows sürümündeki alt işlemler, yerel DLL ve kayıt defteri erişimi iPhone’a taşınamaz. iOS prototipi geçen süreyi cihazın monotonik saatinden ölçer. Masaüstü uygulamasındaki Steam bağlantısı bu ölçümün parçası değildir.
