import SwiftUI
import Foundation
#if NATIVE_IOS
import UIKit
#endif

@main
struct SteamHourTrackerApp: App {
    var body: some Scene { WindowGroup { Dashboard() } }
}

struct Dashboard: View {
    #if NATIVE_IOS
    @Environment(\.scenePhase) var phase
    @State var sessions = Sessions(Device.restore())
    @State var savedBrightness: CGFloat?
    @State var nativeSheet = false
    @State var steam = SteamEngine()
    @State var diskError = false
    #else
    @State var sessions = Sessions(.example)
    #endif
    @State var tab = 0
    @State var detail: UInt32 = 0
    @State var night = false
    @State var query = ""
    @State var confirmReset = false

    var body: some View {
        #if NATIVE_IOS
        live.preferredColorScheme(.dark)
            .sheet(isPresented: $nativeSheet, onDismiss: {
                if steam.signingIn { steam.disconnect("Giriş iptal edildi.") }
            }) {
                SteamPanel(steam:steam,profile:sessions.tracker.profile) { game in
                    update { $0.tracker.merge([game]) }
                }
            }
            .onChange(of: steam.revision) { _,_ in
                if let account = steam.account {
                    update {
                        $0.tracker.profile = account
                        $0.tracker.merge(steam.library)
                    }
                }
            }
            .onChange(of: steam.enabled) { _,_ in
                update { $0.pauseAll() }
            }
            .task(id: sessions.nextDeadline) {
                // Stop at the new deadline even if a running goal is edited during a session.
                if let next = sessions.nextDeadline {
                    do { try await Task.sleep(for:.seconds(max(0.01,next - Device.uptime))) }
                    catch { return }
                    if !Task.isCancelled { update { _ in } }
                }
            }
            .onChange(of: phase) { _, next in
                if next != .inactive || steam.signingIn {
                    steam.setForeground(next == .active)
                }
                if next != .active {
                    update { $0.pauseAll() }
                    setNight(false)
                } else { update { _ in } }
            }
            .onChange(of: sessions.anchors.isEmpty) { _, empty in
                UIApplication.shared.isIdleTimerDisabled = !empty && phase == .active
                if empty && night { setNight(false) }
            }
            .onDisappear {
                if !steam.signingIn { steam.disconnect() }
                update { $0.pauseAll() }
                setNight(false)
                UIApplication.shared.isIdleTimerDisabled = false
            }
            .alert("Değişiklikler kaydedilemedi", isPresented: $diskError) {
                Button("Tamam") {}
            }
        #else
        live
        #endif
    }

    var live: some View {
        Group {
            if sessions.anchors.isEmpty {
                content(sessions)
            } else {
                TimelineView(.periodic(from: .now, by: night ? 60 : 1)) { timeline in
                    let current = projected(timeline.date)
                    #if NATIVE_IOS
                    content(current)
                        .onChange(of: timeline.date) { _, date in
                            if current.anchors.count != sessions.anchors.count ||
                                Int(date.timeIntervalSince1970) / 60 != lastMinute {
                                lastMinute = Int(date.timeIntervalSince1970) / 60
                                update { _ in }
                            }
                        }
                    #else
                    content(current)
                    #endif
                }
            }
        }
    }

    #if NATIVE_IOS
    @State private var lastMinute = 0
    #endif

    func projected(_ date: Date) -> Sessions {
        var copy = sessions
        let wall = Int(date.timeIntervalSince1970)
        #if NATIVE_IOS
        copy.tick(Device.uptime, wall: wall, monday: Device.monday(date))
        #else
        copy.tick(date.timeIntervalSince1970, wall: wall, monday: 0)
        #endif
        return copy
    }

    func update(_ change: (inout Sessions) -> Void) {
        var copy = projected(.now)
        change(&copy)
        sessions = copy
        #if NATIVE_IOS
        if steam.enabled { steam.setGames(Set(copy.anchors.keys)) }
        do { try Device.save(copy.tracker) } catch { diskError = true }
        #endif
    }

    func toggle(_ id: UInt32) {
        #if NATIVE_IOS
        if steam.enabled && sessions.anchors[id] == nil && !steam.accepts(id) { return }
        let now = Device.uptime
        #else
        let now = Date.now.timeIntervalSince1970
        #endif
        update { $0.toggle(id, now: now) }
    }

    func setNight(_ value: Bool) {
        #if NATIVE_IOS
        if let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen {
            if value && savedBrightness == nil {
                savedBrightness = screen.brightness
                screen.brightness = 0.04
            } else if !value, let old = savedBrightness {
                screen.brightness = old
                savedBrightness = nil
            }
        }
        #endif
        night = value
    }

    func navigate(_ next: Int) {
        tab = next
        detail = 0
        confirmReset = false
        query = ""
    }

    func content(_ state: Sessions) -> some View {
        ZStack {
            Color.screen.ignoresSafeArea()
            if night {
                sleepView(state)
            } else {
                VStack(spacing:0) {
                    header
                    ScrollView {
                        VStack(alignment:.leading,spacing:16) {
                            if let game = state.tracker.games.first(where: { $0.id == detail }) {
                                editor(game, state.anchors[game.id] != nil, state.tracker.weekly[game.id] ?? 0)
                            } else if tab == 0 {
                                home(state)
                            } else if tab == 1 {
                                library(state)
                            } else {
                                settings
                            }
                        }.padding(.horizontal,18).padding(.top,6).padding(.bottom,24)
                    }.id(detail == 0 ? tab : Int(detail) + 3)
                    navigation
                }.frame(maxWidth:570)
            }
        }.foregroundStyle(Color.white).buttonStyle(.plain)
    }

    var header: some View {
        HStack(spacing:10) {
            if detail != 0 {
                Button { navigate(tab) } label: {
                    Image(systemName:"chevron.left").frame(width:38,height:42)
                }.accessibilityLabel("Geri")
                Text("Oyun hedefi").font(.system(size:21,weight:.bold))
            } else {
                Image(systemName:"gamecontroller.fill").font(.system(size:25,weight:.bold)).foregroundStyle(Color.ice)
                HStack(spacing:0) {
                    Text("SteamHour").font(.system(size:21,weight:.bold))
                    Text("Tracker").font(.system(size:21,weight:.bold)).foregroundStyle(Color.ice)
                }
            }
            Spacer()
            Button { setNight(true) } label: {
                NightIcon()
                    .foregroundStyle(Color.lilac).frame(width:40,height:40).background(Circle().fill(Color.panel))
            }.accessibilityLabel("Gece modu")
        }.padding(.horizontal,18).frame(height:72)
    }

    func home(_ state: Sessions) -> some View {
        let shown = state.tracker.games.filter { $0.pinned }
        return VStack(alignment:.leading,spacing:16) {
            ZStack(alignment:.leading) {
                Scenery()
                VStack(alignment:.leading,spacing:10) {
                    HStack(spacing:6) {
                        Image(systemName:"clock")
                        Text("Bu hafta").font(.system(size:15,weight:.medium))
                    }.foregroundStyle(Color.white.opacity(0.88))
                    Text(duration(state.tracker.weeklyTotal)).font(.system(size:32,weight:.bold))
                    HStack(spacing:6) {
                        Circle().fill(Color.ice).frame(width:6,height:6)
                        #if NATIVE_IOS
                        Text("Yerel süre").font(.system(size:12,weight:.medium))
                        #else
                        Text("Örnek veriler").font(.system(size:12,weight:.medium))
                        #endif
                    }.padding(.horizontal,10).padding(.vertical,6).background(Capsule().fill(Color.screen.opacity(0.55)))
                }.padding(.leading,20)
            }.frame(height:166).clipShape(RoundedRectangle(cornerRadius:21))

            #if NATIVE_IOS
            Button {
                nativeSheet = true
            } label: {
                HStack(spacing:10) {
                    Image(systemName:steam.account == nil ? "person.crop.circle" : "network")
                    VStack(alignment:.leading,spacing:4) {
                        Text(steam.enabled ? "Steam modu" : (steam.account == nil ? "Steam’e bağlan" : "Yerel mod"))
                            .font(.headline)
                        Text(steam.submitting ? "Steam’e gönderiliyor…" : steam.message)
                            .font(.caption).foregroundStyle(Color.muted)
                    }
                    Spacer()
                    Image(systemName:"chevron.right")
                }.padding(14).foregroundStyle(Color.ice)
                    .background(RoundedRectangle(cornerRadius:16).fill(Color.panel))
            }
            #endif

            HStack(spacing:9) {
                Text("Oyunlarım").font(.system(size:21,weight:.bold))
                Text("\(shown.count)").font(.system(size:12,weight:.bold)).foregroundStyle(Color.muted)
                    .frame(width:24,height:24).background(Circle().fill(Color.panel))
                Spacer()
                Button { navigate(1) } label: {
                    HStack(spacing:4) {
                        Image(systemName:"plus")
                        Text("Oyun ekle")
                    }.font(.system(size:14,weight:.semibold)).foregroundStyle(Color.ice).frame(height:40)
                }
            }.padding(.top,4)
            if shown.isEmpty {
                Text("Kütüphaneden bir oyun seçerek ilk yerel sayacını oluştur.").foregroundStyle(Color.muted)
            }
            VStack(spacing:12) {
                ForEach(shown) { game in
                    gameRow(game, state.anchors[game.id] != nil)
                }
            }
            if !state.anchors.isEmpty {
                action("Tümünü duraklat", icon:"pause.fill") { update { $0.pauseAll() } }
            }
            HStack(spacing:7) {
                Image(systemName:"info.circle")
                #if NATIVE_IOS
                Text(steam.enabled ? "Sayaç yerel ölçümdür. Steam toplamını kütüphaneden kontrol et." : "Yerel sayaç Steam’e oyun bildirmez.")
                #else
                Text("Sayaçlar yalnızca bu cihazda çalışır.")
                #endif
            }.font(.system(size:12)).foregroundStyle(Color.muted)
            .frame(maxWidth:.infinity)
        }
    }

    func gameRow(_ game: Game, _ playing: Bool) -> some View {
        HStack(spacing:10) {
            Button { detail = game.id } label: {
                HStack(spacing:12) {
                    Cover(id:game.id)
                    VStack(alignment:.leading,spacing:7) {
                        Text(game.title).font(.system(size:16,weight:.semibold)).lineLimit(1)
                        let amount = playing || game.elapsed % 60 != 0 ? clockTime(game.elapsed) : duration(game.elapsed)
                        Text(amount + (game.goal == 0 ? "  ·  Sınırsız" : " / " + duration(game.goal)))
                            .font(.system(size:13,weight:.medium)).foregroundStyle(playing ? Color.ice : Color.muted)
                        bar(game)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.contentShape(Rectangle())
            }
            Button {
                if game.finished { detail = game.id } else { toggle(game.id) }
            } label: {
                Image(systemName:game.finished ? "checkmark" : (playing ? "pause.fill" : "play.fill"))
                    .font(.system(size:16,weight:.bold)).foregroundStyle(playing ? Color.screen : Color.ice)
                    .frame(width:42,height:42).background(Circle().fill(playing ? Color.ice : Color.ice.opacity(0.12)))
            }.accessibilityLabel(game.finished ? "Hedef tamamlandı" : (playing ? "Duraklat" : "Başlat"))
        }.padding(15).background(RoundedRectangle(cornerRadius:18).fill(Color.panel))
    }

    func bar(_ game: Game) -> some View {
        GeometryReader { r in
            ZStack(alignment:.leading) {
                Capsule().fill(Color.insetPanel)
                Capsule().fill(Color.ice).frame(width:r.size.width * game.fraction)
            }
        }.frame(height:5)
    }

    var navigation: some View {
        VStack(spacing:0) {
            Rectangle().fill(Color.insetPanel).frame(height:1)
            HStack(spacing:0) {
                navItem(0,"house.fill","Ana sayfa")
                navItem(1,"books.vertical.fill","Kütüphane")
                navItem(2,"gearshape.fill","Ayarlar")
            }.padding(.vertical,12)
        }.background(Color.panel.ignoresSafeArea())
    }

    func navItem(_ index: Int, _ icon: String, _ title: String) -> some View {
        Button { navigate(index) } label: {
            VStack(spacing:6) {
                Image(systemName:icon).font(.system(size:21,weight:.medium))
                Text(title).font(.system(size:12,weight:.medium))
            }.foregroundStyle(index == tab ? Color.ice : Color.muted)
                .frame(maxWidth:.infinity).contentShape(Rectangle())
        }
    }
}
