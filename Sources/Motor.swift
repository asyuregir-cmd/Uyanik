import AppKit
import Combine
import IOKit.ps
import IOKit.pwr_mgt
import ServiceManagement
import UserNotifications

enum Ortam {
    static let env = ProcessInfo.processInfo.environment
    static let testKlasoru = env["UY_DIR"]
    static let kuru = env["UY_KURU"] != nil
    static let goruntuKlasoru = env["UY_SNAPSHOT"]
    static let karanlik = env["UY_KARANLIK"] != nil
    static var testte: Bool { testKlasoru != nil }
    static let klasor: URL = {
        if let t = testKlasoru { return URL(fileURLWithPath: t) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Uyanik")
    }()
}

struct Engelleyen: Identifiable, Equatable {
    let id: String
    let ad: String
    let neden: String
    let ekran: Bool
}

struct UykuIstegi: Equatable {
    let neden: String
    let bitis: Date
    let toplam: Double
    let zorla: Bool // Oturum sonrası: kullanıcı açıkça istedi, otomatik nedenler iptal edemez
}

struct Ertelenen: Equatable {
    let an: Date
    let neden: String
    let zorla: Bool
}

// Uyanık tutan tek IOKit kaydı; yenisi alınmadan eskisi bırakılmaz ki arada boşluk olmasın
private final class Iddia {
    private var kimlik: IOPMAssertionID = 0
    private var mevcut: String?

    func uygula(ekran: Bool, ad: String) {
        let anahtar = "\(ekran)|\(ad)"
        guard anahtar != mevcut else { return }
        let tur = (ekran ? "PreventUserIdleDisplaySleep" : "PreventUserIdleSystemSleep") as CFString
        var yeni: IOPMAssertionID = 0
        guard IOPMAssertionCreateWithName(tur, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Uyanık: \(ad)" as CFString, &yeni) == kIOReturnSuccess else { return }
        if mevcut != nil { IOPMAssertionRelease(kimlik) }
        kimlik = yeni
        mevcut = anahtar
    }

    func birak() {
        if mevcut != nil { IOPMAssertionRelease(kimlik) }
        mevcut = nil
    }
}

final class Motor: ObservableObject {
    @Published var d: Durum {
        didSet {
            kirli = true
            if oldValue.kurallar != d.kurallar {
                let eskiler = Dictionary(uniqueKeysWithValues: oldValue.kurallar.map { ($0.id, $0) })
                let an = Date()
                for k in d.kurallar where eskiler[k.id] != k {
                    kuralDegisimleri[k.id] = an
                }
                let mevcutIdler = Set(d.kurallar.map(\.id))
                kuralDegisimleri = kuralDegisimleri.filter { mevcutIdler.contains($0.key) }
            }
            if basladi { yenilePlanla() }
        }
    }
    @Published private(set) var simdi = Date()
    @Published private(set) var olcum = Olcum()
    @Published private(set) var nedenler: [Neden] = []
    @Published private(set) var kilit: String?
    @Published private(set) var uykuIstegi: UykuIstegi?
    @Published private(set) var bekleyenUyku: String?
    @Published private(set) var agHizi = 0.0
    // En yoğun tek uygulamanın işlemci kullanımı; %100 bir çekirdeğin tamamı
    @Published private(set) var cpuYuzde = 0.0
    @Published private(set) var yogunSurec: String?
    @Published private(set) var ertelenmis: Ertelenen?
    @Published var engelleyenler: [Engelleyen] = []
    @Published var kisayolHatasi = false
    @Published private(set) var bildirimReddedildi = false
    @Published private(set) var gunluk: [String: Double] = [:]
    @Published var secilenSonrasi: Sonrasi = .hicbirSey

    var arayuzAcik = false
    var aktif: Bool { !nedenler.isEmpty }
    // Süresiz bir neden varsa nil: sayaç, süre dolunca uyanıklığın bittiğini söylemesin
    var bitis: Date? { toplamBitis(nedenler) }
    var degisti: (() -> Void)?

    private let iddia = Iddia()
    private var zamanlayici: Timer?
    private var etkinlik: NSObjectProtocol?
    private var kirli = false
    private var istatistikKirli = false
    private var sonKayit = Date.distantPast
    private var sonIstatistikKayit = Date.distantPast
    private var sonTik = Date()
    private var sonTikUptime = ProcessInfo.processInfo.systemUptime
    private var tikSayac = 0
    private var basladi = false
    private var yenileBekliyor = false
    // Elle kapatılan otomatik nedenler; kendiliğinden bitene ya da "sürdür" denene kadar geri gelmez
    @Published private(set) var bastirilan: Set<String> = []
    // Saat ayarlanırken yalnız düzenlenen kuralın şimdiki dakikası tetiklenmesin
    private var kuralDegisimleri: [UUID: Date] = [:]
    // "Bitene kadar" oturumları sessizliği bu andan sayar; açılışta ve uykudan dönüşte yenilenir
    private var izlemeSifir = Date()
    private var agIzleyici = EsikIzleyici()
    private var cpuIzleyici = EsikIzleyici()
    private var oncekiAg: [String: UInt64]?
    private var oncekiAgUptime: TimeInterval = 0
    private var oncekiSurecler: [pid_t: UInt64] = [:]
    private var oncekiSurecUptime: TimeInterval = 0
    private var oncekiMachZaman: UInt64 = 0
    private var bekleyenSonGecerlilik: Date?
    private var disEngelOnbellek: (an: TimeInterval, deger: String?) = (0, nil)

    private var dosya: URL { Ortam.klasor.appendingPathComponent("durum.json") }

    init() {
        d = Durum()
        d = yukle()
        gunluk = d.gunluk
        kirli = false
        // Kayıttan yükleme düzenleme sayılmaz
        kuralDegisimleri = [:]
    }

    // MARK: Yaşam döngüsü

    func baslat() {
        basladi = true
        sonTikUptime = ProcessInfo.processInfo.systemUptime
        // App Nap zamanlayıcıyı geciktirmesin; Mac'in uyumasını engellemez
        etkinlik = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep], reason: "Uyku programı")
        if let o = d.oturum, let b = o.bitis, b <= Date() { d.oturum = nil }
        sensorleriOku()
        // Yeniden açılışta kapanmış uygulamayı bekleyen oturum "bitti" sayılıp Mac'i uyutmasın
        if let o = d.oturum, o.tur == .uygulama, let u = o.uygulama, !olcum.calisanlar.contains(u) {
            d.oturum = nil
            olay("Önceki oturum sürdürülmedi: \(o.uygulamaAdi ?? "uygulama") kapalı")
        }
        if d.acilistaEtkin, d.oturum == nil { oturumBaslat(Oturum(tur: .suresiz, baslangic: Date(), ekran: d.ekranAcik)) }
        let z = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tik() }
        z.tolerance = 0.2
        RunLoop.main.add(z, forMode: .common)
        zamanlayici = z
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.uykuyaGiriyor() }
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.uyandi() }
        nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in self?.uygulamaDegisti() }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in self?.uygulamaDegisti() }
        tik()
    }

    private func uygulamaDegisti() {
        guard !d.uygulamalar.isEmpty || d.oturum?.tur == .uygulama else { return }
        sensorleriOku()
        tik()
    }

    private func yenilePlanla() {
        guard !yenileBekliyor else { return }
        yenileBekliyor = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.yenileBekliyor = false
            self.tik()
        }
    }

    func kapanirken() {
        iddia.birak()
        // Bilerek çıkılınca oturum biter; günler sonra açılışta kendiliğinden geri gelmesin
        if d.oturum != nil { d.oturum = nil }
        kaydet()
    }

    private func uykuyaGiriyor() {
        // Geri sayım uykunun içinde dolarsa Mac uyanır uyanmaz yeniden uyumasın
        uykuIstegi = nil
        ertelenmis = nil
        bekleyenUyku = nil
        bekleyenSonGecerlilik = nil
        kaydet()
        degisti?()
    }

    private func uyandi() {
        sonTik = Date()
        sonTikUptime = ProcessInfo.processInfo.systemUptime
        // Uykuda geçen süre "sessizlik" sayılıp indirme/işlem oturumu uyanır uyanmaz bitmesin
        izlemeSifir = Date()
        disEngelOnbellek = (0, nil)
        sensorleriOku()
        tik()
    }

    // MARK: Komutlar

    func oturumBaslat(_ o: Oturum) {
        sensorleriOku()
        // Koruma devredeyken oturum başlayıp hemen durmasın; neden söylenir
        if let k = korumaNedeni(d, olcum) {
            olay("Açılamadı: \(k)")
            bildir("Uyanık açılamadı", "\(k). Koruma kalkınca açılabilir.")
            tik()
            return
        }
        if uykuIstegi != nil {
            uykuIstegi = nil
            olay("Uyku iptal: yeni oturum başladı")
        }
        d.oturum = o
        olay("Başladı: \(o.metin)")
        tik()
    }

    func baslat(dakika: Double, ekran: Bool? = nil, sonrasi: Sonrasi? = nil) {
        let an = Date()
        oturumBaslat(Oturum(tur: .sureli, baslangic: an, bitis: an.addingTimeInterval(dakika * 60),
                            ekran: ekran ?? d.ekranAcik, sonrasi: sonrasi ?? .hicbirSey))
    }

    func baslat(tur: Oturum.Tur, uygulama: String? = nil, ad: String? = nil, ekran: Bool? = nil, sonrasi: Sonrasi? = nil) {
        oturumBaslat(Oturum(tur: tur, baslangic: Date(), uygulama: uygulama, uygulamaAdi: ad,
                            ekran: ekran ?? d.ekranAcik, sonrasi: sonrasi ?? .hicbirSey))
    }

    func sureEkle(_ dakika: Double) {
        guard var o = d.oturum, o.tur == .sureli, let b = o.bitis else { return }
        o.bitis = b.addingTimeInterval(dakika * 60)
        d.oturum = o
        tik()
    }

    func degistir() {
        if aktif { kapat() } else { oturumBaslat(Oturum(tur: .suresiz, baslangic: Date(), ekran: d.ekranAcik)) }
    }

    // Kullanıcı kapattıysa o an etkin olan otomatik nedenler, kendiliğinden bitene kadar geri gelmez
    func kapat() {
        bastirilan.formUnion(nedenler.map(\.anahtar).filter { $0 != "oturum" })
        if d.oturum != nil { d.oturum = nil }
        olay("Elle kapatıldı")
        tik()
    }

    func surdur() {
        guard !bastirilan.isEmpty else { return }
        bastirilan = []
        olay("Otomatik uyanıklık sürdürüldü")
        tik()
    }

    func uyutSimdi(neden: String = "Elle") {
        uykuIstegi = nil
        ertelenmis = nil
        bekleyenUyku = nil
        bekleyenSonGecerlilik = nil
        if d.oturum != nil { d.oturum = nil }
        iddia.birak()
        olay("Mac uyutuldu: \(neden)")
        kaydet()
        degisti?()
        pmset("sleepnow")
    }

    func ekraniKapat(neden: String = "Elle") {
        olay("Ekran kapatıldı: \(neden)")
        pmset("displaysleepnow")
    }

    func uykuyuErtele(dakika: Double) {
        guard let u = uykuIstegi else { return }
        uykuIstegi = nil
        ertelenmis = Ertelenen(an: Date().addingTimeInterval(dakika * 60), neden: u.neden, zorla: u.zorla)
        olay("Uyku \(sureMetni(dakika * 60)) ertelendi")
        degisti?()
    }

    func ertelemeyiIptal() {
        guard let e = ertelenmis else { return }
        ertelenmis = nil
        olay("Ertelenen uyku iptal: \(e.neden)")
        degisti?()
    }

    func bekleyenUykuyuIptal() {
        guard let b = bekleyenUyku else { return }
        bekleyenUyku = nil
        bekleyenSonGecerlilik = nil
        olay("Bekleyen uyku iptal: \(b)")
        degisti?()
    }

    func uykudanVazgec() {
        guard uykuIstegi != nil else { return }
        uykuIstegi = nil
        olay("Uykudan vazgeçildi")
        degisti?()
    }

    private func uykuIste(neden: String, zorla: Bool) {
        let t = Double(Ortam.env["UY_GERI"].flatMap(Int.init) ?? d.geriSayim)
        uykuIstegi = UykuIstegi(neden: neden, bitis: Date().addingTimeInterval(t), toplam: t, zorla: zorla)
        olay("Uyku geri sayımı: \(neden)")
    }

    private func pmset(_ komut: String) {
        if Ortam.kuru { yerelLog("KURU: pmset \(komut)"); return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = [komut]
        try? p.run()
    }

    // MARK: Ana döngü

    private func tik() {
        let an = Date()
        simdi = an
        tikSayac += 1
        if tikSayac % 5 == 0 { sensorleriOku() }
        if Ortam.testte { testKomutlariniOku() }

        let kilitNedeni = korumaNedeni(d, olcum)
        oturumuDenetle(an, kilitNedeni)

        let oto = otomatikNedenler(d, olcum, an)
        let suren = bastirilan.intersection(oto.map(\.anahtar))
        if suren != bastirilan { bastirilan = suren }
        var yeni: [Neden] = []
        if kilitNedeni == nil {
            if let o = d.oturum { yeni.append(Neden(anahtar: "oturum", metin: o.metin, ekran: o.ekran, bitis: o.bitis)) }
            yeni += oto.filter { !bastirilan.contains($0.anahtar) }
        }
        if kilit != kilitNedeni {
            if let k = kilitNedeni, aktif || !oto.isEmpty { olay("Koruma devrede: \(k)") }
            kilit = kilitNedeni
        }
        if yeni != nedenler { nedenler = yeni }

        let simdiUptime = ProcessInfo.processInfo.systemUptime
        if let ilk = yeni.first {
            iddia.uygula(ekran: yeni.contains(where: \.ekran), ad: ilk.metin)
            let ek = min(max(0, simdiUptime - sonTikUptime), 5)
            if ek > 0 {
                gunluk[gunAnahtari(an), default: 0] += ek
                istatistikKirli = true
            }
        } else {
            iddia.birak()
        }
        sonTik = an
        sonTikUptime = simdiUptime

        uykuProgrami(an)
        if kirli, an.timeIntervalSince(sonKayit) >= 1 {
            kaydet()
        } else if istatistikKirli, an.timeIntervalSince(sonIstatistikKayit) >= 120 {
            kaydet()
        }
        degisti?()
        if Ortam.testte { testDurumunuYaz() }
    }

    private func oturumuDenetle(_ an: Date, _ kilitNedeni: String?) {
        guard let o = d.oturum else { return }
        if let k = kilitNedeni {
            d.oturum = nil
            olay("Durduruldu: \(k)")
            bildir("Uyanık kapandı", k)
            return
        }
        var bitisNedeni: String?
        // Uzun bir uykudan dönülünce "bitince uyut" yeniden uyutmasın
        var gecikmeli = false
        switch o.tur {
        case .suresiz: break
        case .sureli:
            if let b = o.bitis, an >= b {
                bitisNedeni = "Süre doldu"
                gecikmeli = an.timeIntervalSince(b) > 90
            }
        case .uygulama:
            if let u = o.uygulama, !olcum.calisanlar.contains(u) { bitisNedeni = "\(o.uygulamaAdi ?? "Uygulama") kapandı" }
        case .ag:
            if agIzleyici.bitti(baslangic: max(o.baslangic, izlemeSifir), an: an, bekleme: d.bosBekleme) { bitisNedeni = "İndirme bitti" }
        case .islem:
            if cpuIzleyici.bitti(baslangic: max(o.baslangic, izlemeSifir), an: an, bekleme: d.bosBekleme) { bitisNedeni = "İşlem bitti" }
        }
        guard let neden = bitisNedeni else { return }
        d.oturum = nil
        olay("Bitti: \(neden)")
        if gecikmeli { return }
        switch o.sonrasi {
        case .hicbirSey: bildir("Uyanık kapandı", neden)
        case .ekraniKapat: ekraniKapat(neden: neden)
        case .uyut: uykuIste(neden: neden, zorla: true)
        }
    }

    private func uykuProgrami(_ an: Date) {
        for k in d.kurallar where k.tur == .uyut && k.etkin {
            guard let t = k.sonTetik(an), an.timeIntervalSince(t) < 90, t > (kuralDegisimleri[k.id] ?? .distantPast) else { continue }
            let anahtar = k.id.uuidString
            if let s = d.sonTetikler[anahtar], abs(s.timeIntervalSince(t)) < 1 { continue }
            d.sonTetikler[anahtar] = t
            // Uygulama hemen yeniden açılırsa aynı vakit ikinci kez tetiklenmesin
            kaydet()
            let neden = "Program \(saatMetni(k.baslangic))"
            if let engel = uykuEngeli() {
                // Çalışan bir iş ya da film/görüşme yarıda kesilmesin; engel kalkınca uyur, 6 saatte kalkmazsa vazgeçilir
                bekleyenUyku = neden
                bekleyenSonGecerlilik = an.addingTimeInterval(6 * 3600)
                olay("\(neden) bekliyor: \(engel)")
            } else if uykuIstegi == nil {
                uykuIste(neden: neden, zorla: false)
            }
        }
        if let e = ertelenmis, an >= e.an {
            ertelenmis = nil
            if an.timeIntervalSince(e.an) < 90 {
                if e.zorla {
                    if d.oturum == nil { uykuIste(neden: e.neden, zorla: true) }
                } else if let engel = uykuEngeli() {
                    bekleyenUyku = e.neden
                    bekleyenSonGecerlilik = an.addingTimeInterval(6 * 3600)
                    olay("\(e.neden) bekliyor: \(engel)")
                } else {
                    uykuIste(neden: e.neden, zorla: false)
                }
            }
        }
        if let b = bekleyenUyku {
            if let g = bekleyenSonGecerlilik, an >= g {
                bekleyenUyku = nil
                bekleyenSonGecerlilik = nil
                olay("\(b) iptal: engel 6 saatte kalkmadı")
            } else if uykuIstegi == nil, uykuEngeli() == nil {
                bekleyenUyku = nil
                bekleyenSonGecerlilik = nil
                uykuIste(neden: b, zorla: false)
            }
        }
        if let u = uykuIstegi {
            let engel = u.zorla ? nil : uykuEngeli()
            let iptal = u.zorla ? d.oturum != nil : engel != nil
            if iptal {
                uykuIstegi = nil
                if u.zorla {
                    olay("Uyku iptal: Mac yeniden uyanık tutuluyor")
                } else {
                    // Programlı uyku kaybolmasın; geri sayım sırasında çıkan engel bitince yeniden denenir
                    bekleyenUyku = u.neden
                    bekleyenSonGecerlilik = an.addingTimeInterval(6 * 3600)
                    olay("Uyku beklemeye alındı: \(engel ?? "")")
                }
            } else if an >= u.bitis {
                uyutSimdi(neden: u.neden)
            }
        }
    }

    // Programlı uykuyu bekleten ilk şey. "Bitince uyut" bunu dinlemez: kullanıcı film açıkken de uyumayı istemiş olabilir
    private func uykuEngeli() -> String? {
        if let n = nedenler.first(where: uykuyuBekletir) { return n.metin }
        if Ortam.testte {
            // Sınamada gerçek kayıtlar yerine $UY_DIR/dis_engel dosyasındaki ad kullanılır
            let ad = try? String(contentsOf: Ortam.klasor.appendingPathComponent("dis_engel"), encoding: .utf8)
            return ad.map { "\($0.trimmingCharacters(in: .whitespacesAndNewlines)) ekranı açık tutuyor" }
        }
        let simdiUptime = ProcessInfo.processInfo.systemUptime
        if simdiUptime - disEngelOnbellek.an < 2.0 {
            return disEngelOnbellek.deger
        }
        // Film, görüntülü görüşme, sunum: başka bir uygulama ekranı açık tutuyorsa
        let deger = engelleyenListesi().first(where: \.ekran).map { "\($0.ad) ekranı açık tutuyor" }
        disEngelOnbellek = (simdiUptime, deger)
        return deger
    }

    // MARK: Sensörler

    func sensorleriOku() {
        let an = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        var o = Olcum()
        let g = pilDurumu()
        o.pil = g.yuzde
        o.sarjda = g.sarjda
        if let s = Ortam.env["UY_PIL"].flatMap(Int.init) { o.pil = s }
        if let s = Ortam.env["UY_SARJ"] { o.sarjda = s == "1" }
        o.dusukGuc = ProcessInfo.processInfo.isLowPowerModeEnabled || Ortam.env["UY_DUSUK"] != nil
        o.kritikSicak = ProcessInfo.processInfo.thermalState == .critical
        o.hariciEkran = NSScreen.screens.contains { s in
            guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(n.uint32Value) == 0
        }
        o.calisanlar = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))

        if d.agIzle || d.oturum?.tur == .ag || arayuzAcik {
            let ag = agBaytlari()
            if let eski = oncekiAg {
                let sure = max(uptime - oncekiAgUptime, 0.5)
                var toplamDelta: UInt64 = 0
                for (ad, bayt) in ag {
                    if let e = eski[ad], bayt >= e {
                        toplamDelta &+= (bayt - e)
                    }
                }
                agHizi = Double(toplamDelta) / 1024 / sure
                agIzleyici.guncelle(agHizi, esik: d.agEsik, an: an)
            }
            oncekiAg = ag
            oncekiAgUptime = uptime
        } else {
            oncekiAg = nil
            if agHizi != 0 { agHizi = 0 }
        }

        // Bütün çekirdeklerin ortalaması 10 çekirdekte tek iş parçacıklı bir işi %10 gösterir; en yoğun uygulamaya bakılır
        if d.cpuIzle || d.oturum?.tur == .islem || arayuzAcik {
            if let y = enYogunSurec(uptime) {
                cpuYuzde = y.yuzde
                if yogunSurec != y.ad { yogunSurec = y.ad }
                cpuIzleyici.guncelle(y.yuzde, esik: d.surecEsik, an: an)
            }
        } else {
            oncekiSurecler = [:]
            oncekiMachZaman = 0
            if cpuYuzde != 0 { cpuYuzde = 0 }
            if yogunSurec != nil { yogunSurec = nil }
        }

        o.agAktif = agIzleyici.aktif(an, bekleme: d.bosBekleme)
        o.cpuAktif = cpuIzleyici.aktif(an, bekleme: d.bosBekleme)
        if o != olcum { olcum = o }
    }

    private func pilDurumu() -> (yuzde: Int?, sarjda: Bool) {
        guard let bilgi = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let liste = IOPSCopyPowerSourcesList(bilgi)?.takeRetainedValue() as? [CFTypeRef] else { return (nil, true) }
        var yedek: (yuzde: Int?, sarjda: Bool)?
        for k in liste {
            guard let t = IOPSGetPowerSourceDescription(bilgi, k)?.takeUnretainedValue() as? [String: Any],
                  let cur = t[kIOPSCurrentCapacityKey] as? Int,
                  let maxCap = t[kIOPSMaxCapacityKey] as? Int, maxCap > 0 else { continue }
            let yuzde = min(100, max(0, cur * 100 / maxCap))
            let durum = t[kIOPSPowerSourceStateKey] as? String
            let sonuc = (yuzde: Optional(yuzde), sarjda: durum != kIOPSBatteryPowerValue)
            if t[kIOPSTypeKey] as? String == kIOPSInternalBatteryType { return sonuc }
            if yedek == nil { yedek = sonuc }
        }
        return yedek ?? (nil, true)
    }

    private func agBaytlari() -> [String: UInt64] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return [:] }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return [:] }
        var sonuc: [String: UInt64] = [:]
        var i = 0
        buf.withUnsafeBytes { raw in
            while i + 4 <= len {
                let msgLen = Int(raw.loadUnaligned(fromByteOffset: i, as: UInt16.self))
                let msgType = Int32(raw.loadUnaligned(fromByteOffset: i + 3, as: UInt8.self))
                guard msgLen >= 4, i + msgLen <= len else { break }
                if msgType == RTM_IFINFO2, msgLen >= MemoryLayout<if_msghdr2>.size {
                    let m2 = raw.loadUnaligned(fromByteOffset: i, as: if_msghdr2.self)
                    var adBuf = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(m2.ifm_index), &adBuf) != nil {
                        let ad = String(cString: adBuf)
                        if ad.hasPrefix("en") {
                            sonuc[ad] = m2.ifm_data.ifi_ibytes &+ m2.ifm_data.ifi_obytes
                        }
                    }
                }
                i += msgLen
            }
        }
        return sonuc
    }

    private static let zamanTabani: Double = {
        var t = mach_timebase_info_data_t()
        mach_timebase_info(&t)
        return t.denom == 0 ? 1 : Double(t.numer) / Double(t.denom)
    }()

    // Kullanıcının süreçleri arasında son ölçümden beri en çok işlemci harcayan; ilk ölçümde nil.
    // Kısa ömürlü çocuk süreçler ebeveynin ri_child_* ve yeni doğan süreçlerin ri_proc_start_abstime alanıyla yakalanır
    private func enYogunSurec(_ uptime: TimeInterval) -> (ad: String?, yuzde: Double)? {
        let kapasite = proc_listallpids(nil, 0)
        guard kapasite > 0 else { return nil }
        var pidler = [pid_t](repeating: 0, count: Int(kapasite) + 64)
        let sayi = proc_listallpids(&pidler, Int32(pidler.count * MemoryLayout<pid_t>.size))
        guard sayi > 0 else { return nil }
        let benim = ProcessInfo.processInfo.processIdentifier
        let sure = uptime - oncekiSurecUptime
        let ilk = oncekiSurecler.isEmpty
        let simdiMach = mach_absolute_time()
        var yeni: [pid_t: UInt64] = [:]
        var enIyi: (pid: pid_t, yuzde: Double)?
        for pid in pidler.prefix(Int(sayi)) where pid > 0 && pid != benim {
            var r = rusage_info_v2()
            let s = withUnsafeMutablePointer(to: &r) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
            }
            guard s == 0 else { continue }
            let toplam = r.ri_user_time &+ r.ri_system_time &+ r.ri_child_user_time &+ r.ri_child_system_time
            yeni[pid] = toplam
            let delta: UInt64
            if let e = oncekiSurecler[pid], toplam >= e {
                delta = toplam - e
            } else if oncekiMachZaman > 0 && r.ri_proc_start_abstime >= oncekiMachZaman {
                delta = toplam
            } else {
                continue
            }
            guard sure > 0.5 else { continue }
            let y = Double(delta) * Motor.zamanTabani / 1e9 / sure * 100
            if y > (enIyi?.yuzde ?? -1) { enIyi = (pid, y) }
        }
        oncekiSurecler = yeni
        oncekiSurecUptime = uptime
        oncekiMachZaman = simdiMach
        if ilk { return nil }
        guard let e = enIyi else { return (nil, 0) }
        let ad = NSRunningApplication(processIdentifier: e.pid)?.localizedName ?? surecAdi(e.pid)
        return (ad, e.yuzde)
    }

    func engelleyenleriOku() {
        let liste = engelleyenListesi()
        if liste != engelleyenler { engelleyenler = liste }
    }

    private func engelleyenListesi() -> [Engelleyen] {
        var sonuc: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&sonuc) == kIOReturnSuccess,
              let sozluk = sonuc?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        let benim = ProcessInfo.processInfo.processIdentifier
        let turler = ["PreventUserIdleDisplaySleep": true, "NoDisplaySleepAssertion": true,
                      "PreventUserIdleSystemSleep": false, "NoIdleSleepAssertion": false, "PreventSystemSleep": false]
        var liste: [Engelleyen] = []
        var gorulen: Set<String> = []
        for (pid, kayitlar) in sozluk where pid.int32Value != benim {
            let uyg = NSRunningApplication(processIdentifier: pid.int32Value)
            let ad = uyg?.localizedName ?? surecAdi(pid.int32Value)
            for k in kayitlar {
                guard let t = k["AssertType"] as? String, let ekran = turler[t] else { continue }
                let n = k["AssertName"] as? String ?? ""
                // powerd'nin "ekran açıkken" kaydı macOS'un kendi davranışı, gerçek bir engel değil
                if n.hasPrefix("Powerd - ") { continue }
                let id = "\(pid)-\(t)-\(n)"
                guard gorulen.insert(id).inserted else { continue }
                liste.append(Engelleyen(id: id, ad: ad, neden: n, ekran: ekran))
            }
        }
        liste.sort { $0.ad.localizedCaseInsensitiveCompare($1.ad) == .orderedAscending }
        return liste
    }

    private func surecAdi(_ pid: Int32) -> String {
        var yolBuf = [CChar](repeating: 0, count: 4096)
        if proc_pidpath(pid, &yolBuf, UInt32(yolBuf.count)) > 0 {
            let ad = URL(fileURLWithPath: String(cString: yolBuf)).lastPathComponent
            if !ad.isEmpty { return ad }
        }
        var adBuf = [CChar](repeating: 0, count: 256)
        if proc_name(pid, &adBuf, UInt32(adBuf.count)) > 0 {
            let ad = String(cString: adBuf)
            if !ad.isEmpty { return ad }
        }
        // proc_pidpath / proc_name root süreçlerde boş dönebilir; sysctl her süreci okur
        var bilgi = kinfo_proc()
        var boyut = MemoryLayout<kinfo_proc>.stride
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &bilgi, &boyut, nil, 0) == 0, boyut > 0 else { return "Süreç \(pid)" }
        let ad = withUnsafePointer(to: &bilgi.kp_proc.p_comm) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN) + 1) { String(cString: $0) }
        }
        return ad.isEmpty ? "Süreç \(pid)" : ad
    }

    // MARK: Giriş öğesi

    var giristeAcik: Bool { SMAppService.mainApp.status == .enabled }

    func girisAyarla(_ acik: Bool) {
        do {
            if acik { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            olay("Girişte açma ayarlanamadı: \(error.localizedDescription)")
        }
        objectWillChange.send()
    }

    // MARK: Kayıt

    func olay(_ metin: String) {
        d.olaylar.insert(Olay(an: Date(), metin: metin), at: 0)
        if d.olaylar.count > 40 { d.olaylar.removeLast(d.olaylar.count - 40) }
        yerelLog(metin)
    }

    func yerelLog(_ metin: String) {
        guard Ortam.testte else { return }
        let url = Ortam.klasor.appendingPathComponent("olaylar.log")
        let satir = Data((metin + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(satir); try? h.close()
        } else {
            try? satir.write(to: url)
        }
    }

    func bildirimIzniKontrolEt() {
        guard !Ortam.testte, Ortam.goruntuKlasoru == nil else { return }
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] ayar in
            DispatchQueue.main.async {
                let reddedildi = ayar.authorizationStatus == .denied
                if self?.bildirimReddedildi != reddedildi { self?.bildirimReddedildi = reddedildi }
            }
        }
    }

    // İzin ilk bildirim anında değil, açılışta ve ayar açılınca istenir; reddedildiyse Ayarlar'da söylenir
    func bildirimIzniIste() {
        guard d.bildirim, !Ortam.testte, Ortam.goruntuKlasoru == nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] izin, _ in
            DispatchQueue.main.async { [weak self] in
                if self?.bildirimReddedildi != !izin { self?.bildirimReddedildi = !izin }
            }
        }
    }

    func bildir(_ baslik: String, _ govde: String) {
        guard d.bildirim, !Ortam.testte, Ortam.goruntuKlasoru == nil else { return }
        let m = UNUserNotificationCenter.current()
        m.requestAuthorization(options: [.alert, .sound]) { [weak self] izin, _ in
            guard izin else {
                DispatchQueue.main.async {
                    if self?.bildirimReddedildi != true { self?.bildirimReddedildi = true }
                }
                return
            }
            let c = UNMutableNotificationContent()
            c.title = baslik
            c.body = govde
            c.sound = .default
            m.add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
        }
    }

    private func yukle() -> Durum {
        guard let veri = try? Data(contentsOf: dosya) else { return Durum() }
        do {
            return try JSONDecoder.uyanik.decode(Durum.self, from: veri)
        } catch {
            // Okunamayan kayıt üzerine yazılmasın; kenara alınır
            let yedek = dosya.deletingLastPathComponent().appendingPathComponent("durum.bozuk-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: dosya, to: yedek)
            return Durum()
        }
    }

    func kaydet() {
        kirli = false
        istatistikKirli = false
        let an = Date()
        sonKayit = an
        sonIstatistikKayit = an
        // 60 günden eski istatistik tutulmaz
        let sinir = gunAnahtari(an.addingTimeInterval(-60 * 86400))
        gunluk = gunluk.filter { $0.key >= sinir }
        var yazilan = d
        yazilan.gunluk = gunluk
        guard let veri = try? JSONEncoder.uyanik.encode(yazilan) else { return }
        try? FileManager.default.createDirectory(at: Ortam.klasor, withIntermediateDirectories: true)
        try? veri.write(to: dosya, options: .atomic)
    }

    // MARK: Test kancaları (yalnız UY_DIR ile)

    var urlIsleyici: ((URL) -> Void)?

    private func testKomutlariniOku() {
        let url = Ortam.klasor.appendingPathComponent("komut")
        guard let metin = try? String(contentsOf: url, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: url)
        for s in metin.split(separator: "\n") {
            if let u = URL(string: String(s)) { urlIsleyici?(u) }
        }
    }

    func testOlayi(_ ad: String) {
        switch ad {
        case "uyuyor": uykuyaGiriyor()
        case "uyandi": uyandi()
        case "surdur": surdur()
        case "kuralsimdi":
            d.kurallar.append(Kural(tur: .uyut, gunler: Set(1...7), baslangic: dakikaNo(Date()), bitis: 0, ekran: false))
        case "ertele": uykuyuErtele(dakika: 5.0 / 60)
        case "vazgec": uykudanVazgec()
        case "ertelemeiptal": ertelemeyiIptal()
        case "bekleyeniptal": bekleyenUykuyuIptal()
        case "ertele15": uykuyuErtele(dakika: 15)
        case "uykuiste": uykuIste(neden: "Program 23:30", zorla: false)
        case "engel":
            engelleyenleriOku()
            yerelLog("ENGEL: " + engelleyenler.map(\.ad).joined(separator: ","))
        default: break
        }
    }

    private func testDurumunuYaz() {
        let bitisMetni = bitis.map { String(Int($0.timeIntervalSinceNow.rounded())) } ?? "yok"
        let s = "aktif=\(aktif ? 1 : 0) neden=\(nedenler.map(\.metin).joined(separator: ",")) kilit=\(kilit ?? "") uyku=\(uykuIstegi?.neden ?? "") bekleyen=\(bekleyenUyku ?? "") ertelenen=\(ertelenmis?.neden ?? "") bitis=\(bitisMetni) cpu=\(yogunSurec ?? "")\n"
        try? s.write(to: Ortam.klasor.appendingPathComponent("anlik"), atomically: true, encoding: .utf8)
    }
}

extension JSONDecoder {
    static var uyanik: JSONDecoder { let j = JSONDecoder(); j.dateDecodingStrategy = .iso8601; return j }
}

extension JSONEncoder {
    static var uyanik: JSONEncoder {
        let j = JSONEncoder()
        j.dateEncodingStrategy = .iso8601
        j.outputFormatting = [.prettyPrinted, .sortedKeys]
        return j
    }
}
