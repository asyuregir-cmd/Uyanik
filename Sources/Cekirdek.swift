import Foundation

// Arayüzden ve sistemden bağımsız mantık; --selftest bunları sınar.

enum Sonrasi: String, Codable, CaseIterable, Identifiable {
    case hicbirSey, ekraniKapat, uyut
    var id: String { rawValue }
    var ad: String {
        switch self {
        case .hicbirSey: return "Hiçbir şey"
        case .ekraniKapat: return "Ekranı kapat"
        case .uyut: return "Mac'i uyut"
        }
    }
}

// Günler: 1 = Pazartesi … 7 = Pazar
func gunNo(_ an: Date, _ cal: Calendar = .current) -> Int {
    (cal.component(.weekday, from: an) + 5) % 7 + 1
}

func dakikaNo(_ an: Date, _ cal: Calendar = .current) -> Int {
    let c = cal.dateComponents([.hour, .minute], from: an)
    return c.hour! * 60 + c.minute!
}

func saatMetni(_ dakika: Int) -> String {
    String(format: "%02d:%02d", dakika / 60 % 24, dakika % 60)
}

// Yaz saati geçişinde var olmayan saat istenirse günün başından sayılır; uygulama çökmesin
private func anTarih(_ gun: Date, _ dakika: Int, _ cal: Calendar) -> Date {
    cal.date(bySettingHour: dakika / 60, minute: dakika % 60, second: 0, of: gun)
        ?? cal.startOfDay(for: gun).addingTimeInterval(Double(dakika) * 60)
}

private func gunEkle(_ an: Date, _ gun: Int, _ cal: Calendar) -> Date {
    cal.date(byAdding: .day, value: gun, to: an) ?? an.addingTimeInterval(Double(gun) * 86400)
}

struct Kural: Codable, Identifiable, Equatable {
    enum Tur: String, Codable { case uyanik, uyut }
    var id = UUID()
    var tur: Tur
    var gunler: Set<Int>
    var baslangic: Int
    var bitis: Int
    var ekran: Bool
    var etkin = true

    var geceyiAsar: Bool { baslangic >= bitis }

    var ozet: String {
        tur == .uyut ? "Uyut \(saatMetni(baslangic))" : "Uyanık \(saatMetni(baslangic))–\(saatMetni(bitis))"
    }

    // Uyanık aralığı gece yarısını aşıyorsa ertesi günün sabahını da kapsar; başı ve sonu eşitse 24 saattir
    func kapsar(_ an: Date, _ cal: Calendar = .current) -> Bool {
        guard etkin, tur == .uyanik else { return false }
        let g = gunNo(an, cal), m = dakikaNo(an, cal)
        if !geceyiAsar { return gunler.contains(g) && m >= baslangic && m < bitis }
        let dun = g == 1 ? 7 : g - 1
        return (gunler.contains(g) && m >= baslangic) || (gunler.contains(dun) && m < bitis)
    }

    func kapsamBaslangici(_ an: Date, _ cal: Calendar = .current) -> Date? {
        guard kapsar(an, cal) else { return nil }
        if !geceyiAsar || dakikaNo(an, cal) >= baslangic { return anTarih(an, baslangic, cal) }
        return anTarih(gunEkle(an, -1, cal), baslangic, cal)
    }

    func kapsamBitisi(_ an: Date, _ cal: Calendar = .current) -> Date? {
        guard kapsar(an, cal) else { return nil }
        if baslangic == bitis {
            if gunler.count == 7 { return nil }
            let baslangicGunu = dakikaNo(an, cal) >= baslangic ? an : gunEkle(an, -1, cal)
            var gun = gunEkle(baslangicGunu, 1, cal)
            var adim = 1
            while adim < 7 && gunler.contains(gunNo(gun, cal)) {
                gun = gunEkle(gun, 1, cal)
                adim += 1
            }
            return anTarih(gun, bitis, cal)
        }
        if !geceyiAsar || dakikaNo(an, cal) < bitis { return anTarih(an, bitis, cal) }
        return anTarih(gunEkle(an, 1, cal), bitis, cal)
    }

    // Uyku kuralının an'dan önceki son tetiklenme zamanı
    func sonTetik(_ an: Date, _ cal: Calendar = .current) -> Date? {
        guard etkin, tur == .uyut else { return nil }
        for geri in 0...1 {
            let gun = gunEkle(an, -geri, cal)
            guard gunler.contains(gunNo(gun, cal)) else { continue }
            let t = anTarih(gun, baslangic, cal)
            if t <= an { return t }
        }
        return nil
    }

    func sonrakiBaslangic(_ an: Date, _ cal: Calendar = .current) -> Date? {
        guard etkin else { return nil }
        for ileri in 0...7 {
            let gun = gunEkle(an, ileri, cal)
            guard gunler.contains(gunNo(gun, cal)) else { continue }
            let t = anTarih(gun, baslangic, cal)
            if t > an { return t }
        }
        return nil
    }
}

struct Oturum: Codable, Equatable {
    enum Tur: String, Codable { case suresiz, sureli, uygulama, ag, islem }
    var tur: Tur
    var baslangic: Date
    var bitis: Date?
    var uygulama: String?
    var uygulamaAdi: String?
    var ekran: Bool
    var sonrasi: Sonrasi = .hicbirSey

    var metin: String {
        switch tur {
        case .suresiz: return "Süresiz"
        case .sureli: return "Süreli"
        case .uygulama: return "\(uygulamaAdi ?? "Uygulama") kapanana kadar"
        case .ag: return "İndirme bitene kadar"
        case .islem: return "İşlem bitene kadar"
        }
    }
}

struct IzlenenUygulama: Codable, Identifiable, Equatable {
    var bundle: String
    var ad: String
    var id: String { bundle }
}

struct Olay: Codable, Identifiable, Equatable {
    var id = UUID()
    var an: Date
    var metin: String
}

struct Durum: Codable, Equatable {
    var kurallar: [Kural] = []
    var oturum: Oturum?
    // Otomatik tetikleyiciler
    var sarjda = false
    var hariciEkran = false
    var agIzle = false
    var cpuIzle = false
    var uygulamalar: [IzlenenUygulama] = []
    var otoEkran = true
    // Varsayılanlar
    var ekranAcik = true
    var acilistaEtkin = false
    var menudeSure = true
    var kisayol = true
    var bildirim = true
    var geriSayim = 60
    // Koruma
    var pilKoruma = true
    var pilEsik = 20
    var dusukGucKoruma = true
    var sicaklikKoruma = true
    // Hassasiyet
    var agEsik = 200.0   // KB/sn
    var surecEsik = 50.0 // en yoğun tek uygulamanın kullanımı; %100 bir çekirdeğin tamamı
    var bosBekleme = 120.0 // saniye
    // Kayıtlar
    var gunluk: [String: Double] = [:]
    var olaylar: [Olay] = []
    var sonTetikler: [String: Date] = [:]

    init() {}

    // Eksik alanlar varsayılana düşer ki yeni sürümler eski kayıtları kaybetmesin.
    // Var olup okunamayan alan hata verir; dosya kenara alınır, sessizce boşaltılıp üzerine yazılmaz
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func al<T: Decodable>(_ k: CodingKeys, _ v: T) throws -> T { try c.decodeIfPresent(T.self, forKey: k) ?? v }
        let v = Durum()
        kurallar = try al(.kurallar, v.kurallar)
        oturum = try? c.decode(Oturum.self, forKey: .oturum)
        sarjda = try al(.sarjda, v.sarjda)
        hariciEkran = try al(.hariciEkran, v.hariciEkran)
        agIzle = try al(.agIzle, v.agIzle)
        cpuIzle = try al(.cpuIzle, v.cpuIzle)
        uygulamalar = try al(.uygulamalar, v.uygulamalar)
        otoEkran = try al(.otoEkran, v.otoEkran)
        ekranAcik = try al(.ekranAcik, v.ekranAcik)
        acilistaEtkin = try al(.acilistaEtkin, v.acilistaEtkin)
        menudeSure = try al(.menudeSure, v.menudeSure)
        kisayol = try al(.kisayol, v.kisayol)
        bildirim = try al(.bildirim, v.bildirim)
        geriSayim = try al(.geriSayim, v.geriSayim)
        pilKoruma = try al(.pilKoruma, v.pilKoruma)
        pilEsik = try al(.pilEsik, v.pilEsik)
        dusukGucKoruma = try al(.dusukGucKoruma, v.dusukGucKoruma)
        sicaklikKoruma = try al(.sicaklikKoruma, v.sicaklikKoruma)
        agEsik = try al(.agEsik, v.agEsik)
        surecEsik = try al(.surecEsik, v.surecEsik)
        bosBekleme = try al(.bosBekleme, v.bosBekleme)
        gunluk = try al(.gunluk, v.gunluk)
        olaylar = try al(.olaylar, v.olaylar)
        sonTetikler = try al(.sonTetikler, v.sonTetikler)
    }
}

struct Olcum: Equatable {
    var pil: Int?
    var sarjda = true
    var dusukGuc = false
    var kritikSicak = false
    var hariciEkran = false
    var calisanlar: Set<String> = []
    var agAktif = false
    var cpuAktif = false
}

struct Neden: Equatable {
    let anahtar: String
    let metin: String
    let ekran: Bool
    let bitis: Date?
}

// Eşiği son aşan anı tutar; etkinlik kısa süre düşse de hemen "bitti" denmez
struct EsikIzleyici: Equatable {
    var sonAsim: Date?

    mutating func guncelle(_ deger: Double, esik: Double, an: Date) {
        if deger > esik { sonAsim = an }
    }
    func aktif(_ an: Date, bekleme: Double) -> Bool {
        guard let s = sonAsim else { return false }
        return an.timeIntervalSince(s) < bekleme
    }
    func bitti(baslangic: Date, an: Date, bekleme: Double) -> Bool {
        an.timeIntervalSince(max(sonAsim ?? .distantPast, baslangic)) >= bekleme
    }
}

func korumaNedeni(_ d: Durum, _ o: Olcum) -> String? {
    if d.pilKoruma, !o.sarjda, let p = o.pil, p <= d.pilEsik { return "Pil %\(p), eşik %\(d.pilEsik)" }
    if d.dusukGucKoruma, o.dusukGuc { return "Düşük Güç Modu açık" }
    if d.sicaklikKoruma, o.kritikSicak { return "Mac çok ısındı" }
    return nil
}

func otomatikNedenler(_ d: Durum, _ o: Olcum, _ an: Date, _ cal: Calendar = .current) -> [Neden] {
    var n: [Neden] = []
    for k in d.kurallar where k.kapsar(an, cal) {
        n.append(Neden(anahtar: "kural:\(k.id)", metin: "Program \(saatMetni(k.baslangic))–\(saatMetni(k.bitis))",
                       ekran: k.ekran, bitis: k.kapsamBitisi(an, cal)))
    }
    if d.sarjda, o.sarjda { n.append(Neden(anahtar: "sarj", metin: "Şarjda", ekran: d.otoEkran, bitis: nil)) }
    if d.hariciEkran, o.hariciEkran { n.append(Neden(anahtar: "ekran", metin: "Harici ekran bağlı", ekran: d.otoEkran, bitis: nil)) }
    if d.agIzle, o.agAktif { n.append(Neden(anahtar: "ag", metin: "Ağ etkinliği", ekran: d.otoEkran, bitis: nil)) }
    if d.cpuIzle, o.cpuAktif { n.append(Neden(anahtar: "cpu", metin: "İşlemci yoğun", ekran: d.otoEkran, bitis: nil)) }
    for u in d.uygulamalar where o.calisanlar.contains(u.bundle) {
        n.append(Neden(anahtar: "app:\(u.bundle)", metin: "\(u.ad) açık", ekran: d.otoEkran, bitis: nil))
    }
    return n
}

// Şarj ve harici ekran bir iş değil, durumdur; programlı uykuyu bekletmez, yoksa Mac prizdeyken hiç uyumaz
func uykuyuBekletir(_ n: Neden) -> Bool {
    n.anahtar != "sarj" && n.anahtar != "ekran"
}

// Mac'in uyanıklığı ne zaman biter: nedenlerden biri süresizse bilinmez, değilse en geç biten
func toplamBitis(_ n: [Neden]) -> Date? {
    guard !n.isEmpty else { return nil }
    var son = Date.distantPast
    for x in n {
        guard let b = x.bitis else { return nil }
        son = max(son, b)
    }
    return son
}

func sureMetni(_ sn: Double) -> String {
    guard sn.isFinite, sn > 0 else { return "0 sn" }
    let t = Int(min(sn, 365 * 86400 * 10).rounded(.up))
    if t < 60 { return "\(t) sn" }
    let dk = (t + 59) / 60
    if dk < 60 { return "\(dk) dk" }
    return dk % 60 == 0 ? "\(dk / 60) sa" : "\(dk / 60) sa \(dk % 60) dk"
}

func menuSureMetni(_ sn: Double) -> String {
    guard sn.isFinite, sn > 0 else { return "0 sn" }
    let t = Int(min(sn, 365 * 86400 * 10).rounded(.up))
    if t < 60 { return "\(t) sn" }
    let dk = (t + 59) / 60
    if dk < 60 { return "\(dk) dk" }
    return String(format: "%d:%02d", dk / 60, dk % 60)
}

func gunAnahtari(_ an: Date, _ cal: Calendar = .current) -> String {
    let c = cal.dateComponents([.year, .month, .day], from: an)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
}

// "23:30" → bugün ya da geçtiyse yarın o saat
func saateKadar(_ dakika: Int, _ an: Date, _ cal: Calendar = .current) -> Date {
    let t = anTarih(an, dakika, cal)
    return t > an ? t : anTarih(gunEkle(an, 1, cal), dakika, cal)
}
