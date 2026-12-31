import SwiftUI
import Foundation

extension Dashboard {
    func action(_ name: String, icon: String, primary: Bool = false, run: @escaping () -> Void) -> some View {
        Button(action:run) {
            HStack(spacing:8) {
                if icon == "moon.stars.fill" { NightIcon() } else { Image(systemName:icon) }
                Text(name)
            }.font(.system(size:15,weight:.semibold))
            .foregroundStyle(primary ? Color.screen : Color.ice)
            .frame(maxWidth:.infinity).frame(height:48)
            .background(RoundedRectangle(cornerRadius:14).fill(primary ? Color.ice : Color.panel))
        }
    }

    func library(_ state: Sessions) -> some View {
        let results = state.tracker.games.filter {
            query.isEmpty || $0.title.lowercased().contains(query.lowercased()) || String($0.id).contains(query)
        }
        return VStack(alignment:.leading,spacing:14) {
            Text("Kütüphane").font(.system(size:26,weight:.bold))
            #if NATIVE_IOS
            action("Steam’den oyun ekle", icon:"plus", primary:true) { nativeSheet = true }
            #else
            Text("Örnek kütüphane · Steam bağlantısı için iPhone sürümü gerekir.").font(.subheadline).foregroundStyle(Color.muted)
            #endif
            HStack {
                Image(systemName:"magnifyingglass")
                ZStack(alignment:.leading) {
                    if query.isEmpty { Text("Oyun adı veya App ID").foregroundStyle(Color.muted).allowsHitTesting(false) }
                    TextField("", text:$query).accessibilityLabel("Oyun adı veya App ID")
                }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName:"xmark.circle.fill") }
                }
            }.padding(14).background(RoundedRectangle(cornerRadius:14).fill(Color.panel))
            if results.isEmpty {
                Text("Oyun bulunamadı.").foregroundStyle(Color.muted)
            }
            LazyVStack(spacing:10) {
                ForEach(results) { game in
                    HStack(spacing:10) {
                        Button { detail = game.id } label: {
                            HStack(spacing:12) {
                                Cover(id:game.id)
                                VStack(alignment:.leading,spacing:5) {
                                    Text(game.title).font(.system(size:16,weight:.semibold)).lineLimit(1)
                                    Text(game.steamMinutes.map { "Steam · " + duration($0 * 60) } ?? "App ID " + String(game.id))
                                        .font(.caption).foregroundStyle(Color.muted)
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }
                        }
                        Button {
                            if game.pinned { detail = game.id }
                            else {
                                update { $0.edit(game.id,pinned:true) }
                                navigate(0)
                            }
                        } label: {
                            Image(systemName:game.pinned ? "checkmark" : "plus")
                                .foregroundStyle(game.pinned ? Color.muted : Color.ice)
                                .frame(width:42,height:42).background(Circle().fill(Color.insetPanel))
                        }.accessibilityLabel(game.pinned ? "Hedefi düzenle" : "Ana sayfaya ekle")
                    }.padding(12).background(RoundedRectangle(cornerRadius:16).fill(Color.panel))
                }
            }
        }
    }

    func editor(_ game: Game, _ playing: Bool, _ weekly: Int) -> some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:14) {
                Cover(id:game.id)
                VStack(alignment:.leading,spacing:5) {
                    Text(game.title).font(.system(size:20,weight:.bold))
                    Text("App ID " + String(game.id)).font(.subheadline).foregroundStyle(Color.muted)
                }
            }
            VStack(alignment:.leading,spacing:10) {
                Text(game.finished ? "Hedef tamamlandı" : "Yerel sayaç").foregroundStyle(Color.ice)
                Text(clockTime(game.elapsed)).font(.system(size:36,weight:.bold))
                bar(game)
                Text("Bu hafta · " + duration(weekly)).foregroundStyle(Color.muted)
                if let minutes = game.steamMinutes {
                    Text("Steam toplamı · " + duration(minutes * 60)).foregroundStyle(Color.muted)
                    if let old = game.previousSteamMinutes {
                        let difference = minutes - old
                        Text("Son iki Steam okuması · " + (difference > 0 ? "+" : "") + String(difference) + " dk")
                            .font(.caption).foregroundStyle(Color.muted)
                    }
                }
            }.padding(18).background(RoundedRectangle(cornerRadius:16).fill(Color.panel))
            HStack {
                Text("Hedef").font(.headline)
                Spacer()
                Text(game.goal == 0 ? "Sınırsız" : duration(game.goal)).foregroundStyle(Color.ice)
            }
            HStack {
                ForEach([0,5,30,60,300], id:\.self) { value in
                    Button { update { $0.edit(game.id,goal:value * 60) } } label: {
                        Text(value == 0 ? "∞" : duration(value * 60)).font(.system(size:13,weight:.semibold))
                            .frame(maxWidth:.infinity).frame(height:40)
                            .background(RoundedRectangle(cornerRadius:10).fill(value * 60 == game.goal ? Color.ice.opacity(0.23) : Color.panel))
                    }
                }
            }
            HStack {
                ForEach([-60,-1,1,60], id:\.self) { delta in
                    Button { update { $0.edit(game.id,goal:max(0,min(604800,game.goal + delta * 60))) } } label: {
                        Text((delta < 0 ? "−" : "+") + duration(abs(delta) * 60))
                            .font(.subheadline).foregroundStyle(Color.ice)
                            .frame(maxWidth:.infinity).frame(height:38)
                    }
                }
            }
            #if NATIVE_IOS
            Text(steam.enabled ? "Steam modu · " + steam.message : "Yerel mod · Steam’e oyun bildirilmez.")
                .font(.caption).foregroundStyle(Color.muted)
            #endif
            if !game.pinned {
                action("Ana sayfaya ekle",icon:"plus",primary:true) {
                    update { $0.edit(game.id,pinned:true) }
                    navigate(0)
                }
            } else {
                if !game.finished {
                    action(playing ? "Duraklat" : "Başlat",icon:playing ? "pause.fill" : "play.fill",primary:true) { toggle(game.id) }
                }
                action("Ana sayfadan kaldır",icon:"minus.circle") {
                    update { $0.edit(game.id,pinned:false) }
                    navigate(tab)
                }
            }
            if game.elapsed > 0 {
                if confirmReset {
                    Text("Haftalık süre korunur. Sayacı sıfırla?").font(.subheadline)
                    HStack {
                        action("Vazgeç",icon:"xmark") { confirmReset = false }
                        action("Sıfırla",icon:"arrow.counterclockwise") {
                            update { $0.edit(game.id,reset:true) }
                            confirmReset = false
                        }
                    }
                } else {
                    action("Sayacı sıfırla",icon:"arrow.counterclockwise") { confirmReset = true }
                }
            }
        }
    }

    var settings: some View {
        VStack(alignment:.leading,spacing:18) {
            Text("Ayarlar").font(.system(size:26,weight:.bold))
            Text("Gece modu").font(.headline)
            Text("iPhone’da sayaç çalışırken ekran açık kalır. Gece modunda parlaklık düşer ve süre dakikada bir yenilenir. Uygulama arka plana geçince sayaçlar duraklar.")
                .font(.subheadline).foregroundStyle(Color.muted)
            action("Gece modunu aç",icon:"moon.stars.fill") { setNight(true) }
            Text("Steam bağlantısı").font(.headline)
            #if NATIVE_IOS
            action("Bağlantı ve kütüphane",icon:"network") { nativeSheet = true }
            #else
            Text("Önizleme örnek verileri kullanır. Yenilediğinde değişiklikler silinir. Ağ ve ekran parlaklığı testleri yalnızca iPhone’da çalışır.")
                .font(.subheadline).foregroundStyle(Color.muted)
            action("Örnekleri geri yükle",icon:"arrow.counterclockwise") {
                sessions = Sessions(.example)
                navigate(0)
            }
            #endif
            #if NATIVE_IOS
            Link("Steam Abonelik Sözleşmesi · 4.C", destination: URL(string:"https://store.steampowered.com/subscriber_agreement/#4")!)
                .foregroundStyle(Color.ice)
            #endif
            Text("Yerel süreler").font(.headline)
            Text("Haftalık toplam pazartesi yenilenir. Aynı anda çalışan sayaçların süreleri toplanır. Steam’in gösterdiği toplam süre ayrı tutulur.")
                .font(.subheadline).foregroundStyle(Color.muted)
        }
    }

    func sleepView(_ state: Sessions) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing:20) {
                NightIcon()
                Text("Gece modu").font(.title2).bold()
                Text(state.anchors.isEmpty ? "Çalışan sayaç yok" : "\(state.anchors.count) sayaç çalışıyor")
                    .foregroundStyle(Color.muted)
                ForEach(Array(state.tracker.games.filter { state.anchors[$0.id] != nil }.prefix(4))) { game in
                    Text(game.title + "  ·  " + duration(game.elapsed)).foregroundStyle(Color.ice)
                }
                Button { setNight(false) } label: {
                    Text("Gece modundan çık").padding(16).foregroundStyle(Color.muted)
                }
            }.padding(16)
        }
    }
}
