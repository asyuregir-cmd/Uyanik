import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI
import UserNotifications

@main
enum Giris {
    static func main() {
        if CommandLine.arguments.contains("--selftest") { exit(ozSinama()) }
        // İkinci kopya iki ayrı uyanık tutma kaydı ve aynı dosyaya iki yazıcı demek; sınama ve görüntü alma hariç
        if !Ortam.testte, Ortam.goruntuKlasoru == nil, let b = Bundle.main.bundleIdentifier {
            let ben = ProcessInfo.processInfo.processIdentifier
            if let diger = NSRunningApplication.runningApplications(withBundleIdentifier: b).first(where: { $0.processIdentifier != ben }) {
                DistributedNotificationCenter.default().postNotificationName(
                    Notification.Name("com.serkanyuregir.uyanik.ac"),
                    object: nil, userInfo: nil, deliverImmediately: true)
                diger.activate()
                exit(0)
            }
        }
        let uygulama = NSApplication.shared
        let temsilci = Temsilci()
        uygulama.delegate = temsilci
        uygulama.setActivationPolicy(.accessory)
        withExtendedLifetime(temsilci) { uygulama.run() }
    }
}

final class Temsilci: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate, NSPopoverDelegate {
    let m = Motor()
    private var oge: NSStatusItem?
    private let acilir = NSPopover()
    private var panel: NSPanel?
    private var abonelik: [AnyCancellable] = []
    private var kisayol: EventHotKeyRef?
    private var kisayolIsleyici: EventHandlerRef?
    private var sonSimge: String?
    private var hazir = false
    private var bekleyenUrller: [URL] = []
    private var sigtermKaynak: DispatchSourceSignal?
    private static let saatBicim: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    func applicationDidFinishLaunching(_ n: Notification) {
        if Ortam.karanlik { NSApp.appearance = NSAppearance(named: .darkAqua) }
        m.urlIsleyici = { [weak self] in self?.urlIsle($0) }
        m.baslat()
        if let k = Ortam.goruntuKlasoru {
            goruntule(k)
            return
        }
        ogeKur()
        m.degisti = { [weak self] in self?.ogeGuncelle() }
        m.$uykuIstegi
            .map { $0 != nil }
            .removeDuplicates()
            .sink { [weak self] var_ in self?.paneliAyarla(var_) }
            .store(in: &abonelik)
        m.$d
            .map(\.kisayol)
            .removeDuplicates()
            // $d yayını değer yazılmadan önce gelir; kayıt (olay) d'yi değiştirdiği için bir sonraki tura bırakılır
            .sink { [weak self] v in DispatchQueue.main.async { self?.kisayolAyarla(v) } }
            .store(in: &abonelik)
        if !Ortam.testte {
            UNUserNotificationCenter.current().delegate = self
            // İzin açılışta ve ayar her açıldığında istenir; sistem yalnız ilk seferde sorar
            m.$d
                .map(\.bildirim)
                .removeDuplicates()
                .filter { $0 }
                .sink { [weak self] _ in DispatchQueue.main.async { self?.m.bildirimIzniIste() } }
                .store(in: &abonelik)
        }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.serkanyuregir.uyanik.ac"),
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, !self.acilir.isShown, let b = self.oge?.button else { return }
            self.ogeTiklandi(b)
        }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.m.d.kisayol else { return }
            self.kisayolAyarla(true)
        }
        signal(SIGTERM, SIG_IGN)
        let sig = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        sig.setEventHandler { [weak self] in
            self?.m.kapanirken()
            exit(0)
        }
        sig.resume()
        sigtermKaynak = sig

        hazir = true
        let bekleyen = bekleyenUrller
        bekleyenUrller = []
        bekleyen.forEach(urlIsle)
        ogeGuncelle()
    }

    // Menü penceresi açıkken (uygulama öndeyken) de bildirim görünsün
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func applicationWillTerminate(_ n: Notification) {
        m.kapanirken()
    }

    // uyanik://ac?dk=30&ekran=0&sonra=uyut · uyanik://ac?saat=23:30 · uyanik://kapat · uyanik://degistir
    func application(_ application: NSApplication, open urls: [URL]) {
        if !hazir {
            bekleyenUrller.append(contentsOf: urls)
            return
        }
        urls.forEach(urlIsle)
    }

    private func urlIsle(_ url: URL) {
        guard url.scheme == "uyanik" else { return }
        let ogeler = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func deger(_ ad: String) -> String? { ogeler.first { $0.name == ad }?.value }
        let ekran = deger("ekran").map { $0 != "0" }
        let sonra = deger("sonra").flatMap { s -> Sonrasi? in
            switch s {
            case "uyut": return .uyut
            case "ekran": return .ekraniKapat
            case "yok", "hicbirSey": return .hicbirSey
            default: return nil
            }
        }
        switch url.host ?? "" {
        case "ac":
            if let ham = deger("dk") {
                guard let t = Double(ham), t.isFinite, t > 0, t <= 60 * 24 * 30 else {
                    m.olay("Geçersiz URL süresi: \(ham)")
                    return
                }
                m.baslat(dakika: t, ekran: ekran, sonrasi: sonra)
            } else if Ortam.testte, let ham = deger("sn") {
                guard let t = Double(ham), t.isFinite, t > 0, t <= 86400 * 30 else { return }
                m.baslat(dakika: t / 60, ekran: ekran, sonrasi: sonra)
            } else if let s = deger("saat") {
                guard let dakika = saatCoz(s) else {
                    m.olay("Geçersiz URL saati: \(s)")
                    return
                }
                let an = Date()
                m.baslat(dakika: saateKadar(dakika, an).timeIntervalSince(an) / 60, ekran: ekran, sonrasi: sonra)
            } else if let u = deger("uygulama"), Ortam.testte {
                m.baslat(tur: .uygulama, uygulama: u, ad: u, ekran: ekran, sonrasi: sonra)
            } else if let is_ = deger("is") {
                switch is_ {
                case "ag": m.baslat(tur: .ag, ekran: ekran, sonrasi: sonra)
                case "islem": m.baslat(tur: .islem, ekran: ekran, sonrasi: sonra)
                default: m.olay("Geçersiz URL işi: \(is_)")
                }
            } else {
                m.baslat(tur: .suresiz, ekran: ekran, sonrasi: sonra)
            }
        case "kapat": if m.aktif { m.kapat() }
        case "degistir": m.degistir()
        case "_test" where Ortam.testte:
            if deger("olay") == "pencere" {
                if let b = oge?.button { ogeTiklandi(b) }
                let boyut = acilir.contentViewController?.view.frame.size ?? .zero
                m.yerelLog("PENCERE: acik=\(acilir.isShown) \(Int(boyut.width))x\(Int(boyut.height)) simge=\(oge?.button?.image != nil)")
            } else {
                m.testOlayi(deger("olay") ?? "")
                DispatchQueue.main.async { [self] in
                    if let p = panel { m.yerelLog("PANEL: gorunur=\(p.isVisible) \(Int(p.frame.width))x\(Int(p.frame.height))") }
                }
            }
        default: break
        }
    }

    private func saatCoz(_ s: String) -> Int? {
        let p = s.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2, (0..<24).contains(p[0]), (0..<60).contains(p[1]) else { return nil }
        return p[0] * 60 + p[1]
    }

    // MARK: Menü çubuğu

    private func ogeKur() {
        let o = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        o.button?.target = self
        o.button?.action = #selector(ogeTiklandi(_:))
        o.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        oge = o
        acilir.behavior = .transient
        acilir.animates = false
        acilir.delegate = self
        let k = NSHostingController(rootView: AnaGorunum(m: m))
        k.sizingOptions = [.preferredContentSize]
        acilir.contentViewController = k
    }

    func popoverWillShow(_ notification: Notification) {
        m.arayuzAcik = true
        m.sensorleriOku()
    }

    func popoverDidClose(_ notification: Notification) {
        m.arayuzAcik = false
    }

    @objc private func ogeTiklandi(_ s: NSStatusBarButton) {
        let sagTik = NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true
        if sagTik {
            m.degistir()
        } else if acilir.isShown {
            acilir.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            acilir.show(relativeTo: s.bounds, of: s, preferredEdge: .minY)
        }
    }

    private func ogeGuncelle() {
        guard let b = oge?.button else { return }
        let simge: String
        let etiket: String
        if m.uykuIstegi != nil {
            simge = "moon.fill"
            etiket = "Uyanık: uyku geri sayımı"
        } else if m.kilit != nil {
            simge = "shield.lefthalf.filled"
            etiket = "Uyanık: koruma devrede"
        } else if m.aktif {
            simge = m.nedenler.contains(where: \.ekran) ? "sun.max.fill" : "sun.haze.fill"
            etiket = "Uyanık: açık"
        } else {
            simge = "moon.zzz"
            etiket = "Uyanık: kapalı"
        }
        if sonSimge != simge || b.image == nil {
            let g = NSImage(systemSymbolName: simge, accessibilityDescription: etiket)
            g?.isTemplate = true
            b.image = g
            sonSimge = simge
            b.setAccessibilityLabel(etiket)
        }
        var parcalar = [etiket] + m.nedenler.prefix(2).map(\.metin)
        if let k = m.kilit { parcalar.append(k) }
        if let bk = m.bekleyenUyku { parcalar.append("\(bk) bekliyor") }
        if let e = m.ertelenmis {
            parcalar.append("uyku ertelendi: \(Self.saatBicim.string(from: e.an))")
        }
        let ipucu = parcalar.joined(separator: " · ")
        if b.toolTip != ipucu { b.toolTip = ipucu }
        var metin = ""
        // Süresiz bir neden de varsa süre gösterilmez; süre dolunca Mac uyanık kalmaya devam edecek
        if m.d.menudeSure, let u = m.bitis {
            metin = " " + menuSureMetni(u.timeIntervalSinceNow)
        }
        if b.title != metin {
            b.title = metin
            b.imagePosition = metin.isEmpty ? .imageOnly : .imageLeading
            b.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        }
    }

    // MARK: Uyku penceresi

    private func paneliAyarla(_ goster: Bool) {
        guard goster else {
            panel?.orderOut(nil)
            panel = nil
            ogeGuncelle()
            return
        }
        let k = NSHostingController(rootView: UykuPaneli(m: m))
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 240),
                        styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        p.contentViewController = k
        p.titlebarAppearsTransparent = true
        p.titleVisibility = .hidden
        p.isMovableByWindowBackground = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        for d in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { p.standardWindowButton(d)?.isHidden = true }
        p.center()
        p.orderFrontRegardless()
        panel = p
        ogeGuncelle()
    }

    // MARK: Kısayol

    private func kisayolAyarla(_ acik: Bool) {
        if let k = kisayol {
            UnregisterEventHotKey(k)
            kisayol = nil
        }
        guard acik, !Ortam.testte else {
            if m.kisayolHatasi { m.kisayolHatasi = false }
            return
        }
        if kisayolIsleyici == nil {
            var tur = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let ben = Unmanaged.passUnretained(self).toOpaque()
            InstallEventHandler(GetApplicationEventTarget(), { _, _, veri in
                guard let veri else { return noErr }
                let t = Unmanaged<Temsilci>.fromOpaque(veri).takeUnretainedValue()
                DispatchQueue.main.async { t.m.degistir() }
                return noErr
            }, 1, &tur, ben, &kisayolIsleyici)
        }
        let kimlik = EventHotKeyID(signature: OSType(0x55594E4B), id: 1) // "UYNK"
        let durum = RegisterEventHotKey(tusKodu("u"), UInt32(controlKey | optionKey), kimlik, GetApplicationEventTarget(), 0, &kisayol)
        // Başarısızlık sessiz kalmasın; Ayarlar'da gösterilir
        let hata = durum != noErr || kisayol == nil
        if hata { m.olay("Kısayol ⌃⌥U kaydedilemedi (\(durum))") }
        if m.kisayolHatasi != hata { m.kisayolHatasi = hata }
    }

    private func tusKodu(_ hedef: String) -> UInt32 {
        guard let kaynak = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(kaynak, kTISPropertyUnicodeKeyLayoutData) else { return UInt32(kVK_ANSI_U) }
        let veri = unsafeBitCast(ptr, to: CFData.self)
        guard let bytePtr = CFDataGetBytePtr(veri) else { return UInt32(kVK_ANSI_U) }
        let layout = UnsafeRawPointer(bytePtr).assumingMemoryBound(to: UCKeyboardLayout.self)
        for kod in UInt16(0)..<128 {
            var dead: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var len = 0
            if UCKeyTranslate(layout, kod, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                              OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &len, &chars) == noErr,
               len > 0, String(utf16CodeUnits: chars, count: len).lowercased() == hedef {
                return UInt32(kod)
            }
        }
        return UInt32(kVK_ANSI_U)
    }

    // MARK: Görüntü alma (yalnız UY_SNAPSHOT)

    private func goruntule(_ klasor: String) {
        try? FileManager.default.createDirectory(atPath: klasor, withIntermediateDirectories: true)
        m.engelleyenleriOku()
        let son = Ortam.karanlik ? "-karanlik" : ""
        func yaz<V: View>(_ gorunum: V, _ ad: String, _ boyut: NSSize) {
            let v = NSHostingView(rootView: gorunum.background(Color(nsColor: .windowBackgroundColor)))
            v.frame = NSRect(origin: .zero, size: boyut)
            let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.contentView = v
            w.orderBack(nil)
            w.alphaValue = 0.01
            v.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(klasor)/\(ad)\(son).png"))
            w.orderOut(nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            for s in Sekme.allCases {
                yaz(AnaGorunum(m: m, sekme: s), s.rawValue, NSSize(width: 380, height: 600))
            }
            yaz(GenisAna(m: m), "Program-acik", NSSize(width: 380, height: 760))
            m.testOlayi("uykuiste")
            yaz(UykuPaneli(m: m), "Uyku-paneli", NSSize(width: 340, height: 240))
            exit(0)
        }
    }
}

// Program sekmesi kaydırılmadan bütün görünsün diye yalnız görüntü almada kullanılır
private struct GenisAna: View {
    @ObservedObject var m: Motor
    var body: some View {
        VStack(spacing: 0) {
            Kahraman(m: m).padding(12)
            ProgramSekmesi(m: m).padding(12)
            Spacer(minLength: 0)
        }
        .frame(width: 380, height: 760)
        .environment(\.locale, Locale(identifier: "tr_TR"))
    }
}

// MARK: - Öz sınama

private func ozSinama() -> Int32 {
    var hata = 0
    func bekle(_ kosul: Bool, _ ad: String) {
        if kosul { print("tamam: \(ad)") } else { print("HATA: \(ad)"); hata += 1 }
    }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Europe/Istanbul")!
    func tarih(_ y: Int, _ a: Int, _ g: Int, _ s: Int, _ d: Int, _ sn: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: a, day: g, hour: s, minute: d, second: sn))!
    }
    // 2 Kasım 2026 Pazartesi
    let pzt = tarih(2026, 11, 2, 12, 0)
    bekle(gunNo(pzt, cal) == 1, "Pazartesi = 1")
    bekle(gunNo(tarih(2026, 11, 8, 12, 0), cal) == 7, "Pazar = 7")

    let is1 = Kural(tur: .uyanik, gunler: [1, 2, 3, 4, 5], baslangic: 480, bitis: 1020, ekran: true)
    bekle(is1.kapsar(pzt, cal), "hafta içi aralığın içinde")
    bekle(!is1.kapsar(tarih(2026, 11, 2, 7, 59), cal), "başlangıçtan önce değil")
    bekle(!is1.kapsar(tarih(2026, 11, 2, 17, 0), cal), "bitiş anı dışarıda")
    bekle(!is1.kapsar(tarih(2026, 11, 7, 12, 0), cal), "cumartesi dışarıda")
    bekle(is1.kapsamBitisi(pzt, cal) == tarih(2026, 11, 2, 17, 0), "aralık bitişi")

    let gece = Kural(tur: .uyanik, gunler: [5], baslangic: 1320, bitis: 360, ekran: false)
    bekle(gece.kapsar(tarih(2026, 11, 6, 23, 0), cal), "cuma gecesi")
    bekle(gece.kapsar(tarih(2026, 11, 7, 5, 0), cal), "gece aşımı cumartesi sabahı")
    bekle(!gece.kapsar(tarih(2026, 11, 7, 7, 0), cal), "aşım sonrası dışarıda")
    bekle(!gece.kapsar(tarih(2026, 11, 8, 5, 0), cal), "pazar sabahı dışarıda")
    bekle(gece.kapsamBitisi(tarih(2026, 11, 6, 23, 0), cal) == tarih(2026, 11, 7, 6, 0), "gece bitişi ertesi gün")
    bekle(gece.kapsamBitisi(tarih(2026, 11, 7, 5, 0), cal) == tarih(2026, 11, 7, 6, 0), "sabah bitişi aynı gün")

    let pazarGecesi = Kural(tur: .uyanik, gunler: [7], baslangic: 1380, bitis: 60, ekran: false)
    bekle(pazarGecesi.kapsar(tarih(2026, 11, 9, 0, 30), cal), "pazar gecesi pazartesiye taşar")

    let tumGun = Kural(tur: .uyanik, gunler: [1], baslangic: 600, bitis: 600, ekran: false)
    bekle(tumGun.kapsar(tarih(2026, 11, 2, 11, 0), cal) && tumGun.kapsar(tarih(2026, 11, 3, 9, 0), cal), "başı sonu eşit 24 saat")

    var uyu = Kural(tur: .uyut, gunler: [1], baslangic: 1410, bitis: 0, ekran: false)
    bekle(uyu.sonTetik(tarih(2026, 11, 2, 23, 30), cal) == tarih(2026, 11, 2, 23, 30), "uyku tam vaktinde")
    bekle(uyu.sonTetik(tarih(2026, 11, 2, 23, 29), cal) == nil, "uyku vakti gelmeden yok")
    bekle(uyu.sonTetik(tarih(2026, 11, 3, 0, 10), cal) == tarih(2026, 11, 2, 23, 30), "gece yarısından sonra dünkü vakit")
    bekle(uyu.sonrakiBaslangic(tarih(2026, 11, 2, 23, 30), cal) == tarih(2026, 11, 9, 23, 30), "sonraki uyku haftaya")
    bekle(!uyu.kapsar(tarih(2026, 11, 2, 23, 40), cal), "uyku kuralı uyanık tutmaz")
    uyu.etkin = false
    bekle(uyu.sonTetik(tarih(2026, 11, 2, 23, 40), cal) == nil, "kapalı kural tetiklenmez")

    bekle(saateKadar(600, tarih(2026, 11, 2, 9, 0), cal) == tarih(2026, 11, 2, 10, 0), "saate kadar bugün")
    bekle(saateKadar(480, tarih(2026, 11, 2, 9, 0), cal) == tarih(2026, 11, 3, 8, 0), "saat geçtiyse yarın")

    var iz = EsikIzleyici()
    let t0 = tarih(2026, 11, 2, 12, 0)
    bekle(!iz.aktif(t0, bekleme: 60), "hiç aşılmadıysa etkin değil")
    bekle(!iz.bitti(baslangic: t0, an: t0.addingTimeInterval(59), bekleme: 60), "bekleme dolmadan bitmez")
    bekle(iz.bitti(baslangic: t0, an: t0.addingTimeInterval(60), bekleme: 60), "hiç etkinlik yoksa bekleme sonunda biter")
    iz.guncelle(500, esik: 200, an: t0.addingTimeInterval(30))
    iz.guncelle(100, esik: 200, an: t0.addingTimeInterval(40))
    bekle(iz.aktif(t0.addingTimeInterval(80), bekleme: 60), "kısa düşüşte etkin kalır")
    bekle(!iz.bitti(baslangic: t0, an: t0.addingTimeInterval(80), bekleme: 60), "son aşımdan sayılır")
    bekle(iz.bitti(baslangic: t0, an: t0.addingTimeInterval(90), bekleme: 60), "son aşımdan sonra biter")

    var d = Durum()
    var o = Olcum(pil: 15, sarjda: false)
    bekle(korumaNedeni(d, o) != nil, "pil eşiğinde durur")
    o.sarjda = true
    bekle(korumaNedeni(d, o) == nil, "şarjdayken pil koruması yok")
    d.pilKoruma = false
    o.sarjda = false
    bekle(korumaNedeni(d, o) == nil, "koruma kapalıysa durmaz")
    bekle(korumaNedeni(Durum(), Olcum(pil: nil, sarjda: true, dusukGuc: true)) != nil, "düşük güç modu")

    var d2 = Durum()
    d2.kurallar = [is1]
    d2.sarjda = true
    d2.uygulamalar = [IzlenenUygulama(bundle: "com.a", ad: "A"), IzlenenUygulama(bundle: "com.b", ad: "B")]
    let nd = otomatikNedenler(d2, Olcum(sarjda: true, calisanlar: ["com.a"]), pzt, cal)
    bekle(Set(nd.map(\.anahtar)) == ["kural:\(is1.id)", "sarj", "app:com.a"], "otomatik nedenler")

    bekle(sureMetni(45) == "45 sn" && sureMetni(60) == "1 dk" && sureMetni(61) == "2 dk", "kısa süre metni")
    bekle(sureMetni(3600) == "1 sa" && sureMetni(5400) == "1 sa 30 dk", "uzun süre metni")
    bekle(menuSureMetni(5400) == "1:30" && menuSureMetni(600) == "10 dk", "menü süresi")

    let eski = #"{"sarjda": true, "kurallar": [], "bilinmeyen": 5}"#
    let cozulen = try? JSONDecoder.uyanik.decode(Durum.self, from: Data(eski.utf8))
    bekle(cozulen?.sarjda == true && cozulen?.pilEsik == 20, "eski kayıt eksik alanlarla okunur")
    let bozukKural = #"{"kurallar": [{"tur": "uyanik"}], "pilEsik": 35}"#
    bekle((try? JSONDecoder.uyanik.decode(Durum.self, from: Data(bozukKural.utf8))) == nil, "okunamayan kural sessizce silinmez")

    var tam = Durum()
    tam.kurallar = [is1, gece]
    tam.oturum = Oturum(tur: .sureli, baslangic: t0, bitis: t0.addingTimeInterval(60), ekran: true, sonrasi: .uyut)
    tam.sonTetikler["x"] = t0
    let geri = (try? JSONEncoder.uyanik.encode(tam)).flatMap { try? JSONDecoder.uyanik.decode(Durum.self, from: $0) }
    bekle(geri == tam, "kayıt gidiş dönüş")

    let n15 = Neden(anahtar: "oturum", metin: "Süreli", ekran: true, bitis: t0.addingTimeInterval(900))
    let n60 = Neden(anahtar: "kural:x", metin: "Program", ekran: true, bitis: t0.addingTimeInterval(3600))
    let sarj = Neden(anahtar: "sarj", metin: "Şarjda", ekran: true, bitis: nil)
    bekle(toplamBitis([]) == nil, "neden yoksa bitiş yok")
    bekle(toplamBitis([n15, n60]) == t0.addingTimeInterval(3600), "bitiş en geç biten neden")
    bekle(toplamBitis([n15, sarj]) == nil, "süresiz neden varsa sayaç yok")
    bekle(!uykuyuBekletir(sarj) && !uykuyuBekletir(Neden(anahtar: "ekran", metin: "", ekran: true, bitis: nil)), "şarj ve harici ekran uykuyu bekletmez")
    bekle(uykuyuBekletir(n15) && uykuyuBekletir(Neden(anahtar: "app:x", metin: "", ekran: true, bitis: nil)), "oturum ve uygulama bekletir")

    // Yaz saati geçişi: Berlin'de 29 Mart 2026 02:30 yok; hesap çökmeden bir an döndürmeli
    var berlin = Calendar(identifier: .gregorian)
    berlin.timeZone = TimeZone(identifier: "Europe/Berlin")!
    let yazSaati = Kural(tur: .uyut, gunler: [7], baslangic: 150, bitis: 0, ekran: false)
    let sabah = berlin.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 5, minute: 0))!
    bekle(yazSaati.sonTetik(sabah, berlin) != nil, "yaz saati geçişinde uyku vakti çökmez")
    bekle(saateKadar(150, berlin.date(from: DateComponents(year: 2026, month: 3, day: 29, hour: 1, minute: 0))!, berlin) > sabah.addingTimeInterval(-4 * 3600), "yaz saati geçişinde saate kadar")

    bekle(sureMetni(.infinity) == "0 sn" && sureMetni(.nan) == "0 sn" && menuSureMetni(.infinity) == "0 sn", "geçersiz süre çökmez")
    bekle(!sureMetni(1e20).isEmpty, "çok büyük süre taşmaz")
    let yediGun = Kural(tur: .uyanik, gunler: Set(1...7), baslangic: 0, bitis: 0, ekran: false)
    bekle(yediGun.kapsamBitisi(pzt, cal) == nil, "7 gün 24 saat kural bitmez")
    let ikiGun = Kural(tur: .uyanik, gunler: [1, 2], baslangic: 600, bitis: 600, ekran: false)
    bekle(ikiGun.kapsamBitisi(pzt, cal) == tarih(2026, 11, 4, 10, 0), "ardışık 24 saat kural son günü aşar")
    bekle(gece.kapsamBaslangici(tarih(2026, 11, 7, 5, 0), cal) == tarih(2026, 11, 6, 22, 0), "gece kuralının başlangıcı dün")

    print(hata == 0 ? "ÖZ SINAMA GEÇTİ" : "ÖZ SINAMA: \(hata) HATA")
    return hata == 0 ? 0 : 1
}
