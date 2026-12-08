import AppKit
import SwiftUI

extension Color {
    static let gunes = Color(red: 0.76, green: 0.38, blue: 0.05)
    static let gece = Color(red: 0.31, green: 0.27, blue: 0.90)
    static func uyanikRenk(_ sema: ColorScheme) -> Color {
        sema == .dark ? Color(red: 0.94, green: 0.64, blue: 0.24) : .gunes
    }
    static func uykuRenk(_ sema: ColorScheme) -> Color {
        sema == .dark ? Color(red: 0.55, green: 0.52, blue: 0.96) : .gece
    }
}

let gunHarfleri = ["P", "S", "Ç", "P", "C", "C", "P"]
let gunAdlari = ["Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar"]
let gunKisa = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]

private enum Bicim {
    private static func yap(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = format
        return f
    }
    static let saat = yap("HH:mm")
    static let bugunSaat = yap("'Bugün' HH:mm")
    static let yarinSaat = yap("'Yarın' HH:mm")
    static let gunSaat = yap("EEEE HH:mm")
    static let tarihSaat = yap("d MMM HH:mm")
}

func calisanUygulamalar() -> [IzlenenUygulama] {
    let benim = Bundle.main.bundleIdentifier
    var gorulen: Set<String> = []
    return NSWorkspace.shared.runningApplications
        .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != benim && $0.bundleIdentifier != nil }
        .compactMap { u -> IzlenenUygulama? in
            guard let b = u.bundleIdentifier, gorulen.insert(b).inserted else { return nil }
            return IzlenenUygulama(bundle: b, ad: u.localizedName ?? b)
        }
        .sorted { $0.ad.localizedCaseInsensitiveCompare($1.ad) == .orderedAscending }
}

enum Sekme: String, CaseIterable, Identifiable {
    case simdi = "Şimdi", program = "Program", otomatik = "Otomatik", durum = "Durum", ayarlar = "Ayarlar"
    var id: String { rawValue }
    var simge: String {
        switch self {
        case .simdi: return "power"
        case .program: return "calendar"
        case .otomatik: return "wand.and.stars"
        case .durum: return "chart.bar.fill"
        case .ayarlar: return "gearshape.fill"
        }
    }
}

struct AnaGorunum: View {
    @ObservedObject var m: Motor
    @State var sekme: Sekme = .simdi

    var body: some View {
        VStack(spacing: 0) {
            Kahraman(m: m)
                .padding(.horizontal, 12)
                .padding(.top, 12)
            SekmeCubugu(secili: $sekme)
                .padding(.horizontal, 12)
                .padding(.top, 10)
            ScrollView {
                Group {
                    switch sekme {
                    case .simdi: SimdiSekmesi(m: m)
                    case .program: ProgramSekmesi(m: m)
                    case .otomatik: OtomatikSekmesi(m: m)
                    case .durum: DurumSekmesi(m: m)
                    case .ayarlar: AyarlarSekmesi(m: m)
                    }
                }
                .padding(12)
            }
        }
        .frame(width: 380, height: 600)
        .environment(\.locale, Locale(identifier: "tr_TR"))
    }
}

// MARK: - Üst kart

struct Kahraman: View {
    @ObservedObject var m: Motor

    // Sayaç yalnız uyanıklığın gerçekten biteceği anı gösterir; şarj gibi süresiz bir neden varsa sayaç yoktur
    private var kalan: Double? { m.bitis.map { $0.timeIntervalSince(m.simdi) } }

    private var ilerleme: Double {
        guard kalan != nil, let b = m.bitis else { return m.aktif ? 1 : 0 }
        if let o = m.d.oturum, o.bitis == b {
            let toplam = b.timeIntervalSince(o.baslangic)
            return toplam > 0 ? min(1, max(0, b.timeIntervalSince(m.simdi) / toplam)) : 0
        }
        if let k = m.d.kurallar.first(where: { $0.kapsar(m.simdi) && $0.kapsamBitisi(m.simdi) == b }),
           let bas = k.kapsamBaslangici(m.simdi) {
            let toplam = b.timeIntervalSince(bas)
            return toplam > 0 ? min(1, max(0, b.timeIntervalSince(m.simdi) / toplam)) : 1
        }
        return 1
    }

    private var baslik: String {
        if m.kilit != nil { return "Koruma devrede" }
        if !m.aktif { return "Uyku serbest" }
        if let k = kalan { return sureMetni(k) }
        return "Uyanık"
    }

    private var altMetin: String {
        if let k = m.kilit { return "\(k) · kalkınca açılabilir" }
        if !m.aktif { return m.bastirilan.isEmpty ? "Mac kendi ayarlarına göre uyur" : "Otomatik uyanıklık duraklatıldı" }
        var parcalar: [String] = []
        if let b = m.bitis {
            parcalar.append("Bitiş \(saat(b))")
        } else if let b = m.d.oturum?.bitis {
            // Süre dolsa da başka bir neden Mac'i uyanık tutacak; bunu açıkça söyle
            parcalar.append("Süre sonu \(saat(b)), sonra da sürer")
        }
        parcalar += m.nedenler.map(\.metin).filter { $0 != "Süreli" }.prefix(2)
        return parcalar.joined(separator: " · ")
    }

    private func saat(_ an: Date) -> String {
        Bicim.saat.string(from: an)
    }

    private var renkler: [Color] {
        if m.kilit != nil { return [Color(red: 0.32, green: 0.33, blue: 0.38), Color(red: 0.18, green: 0.19, blue: 0.23)] }
        if m.aktif { return [Color(red: 0.86, green: 0.36, blue: 0.08), Color(red: 0.70, green: 0.14, blue: 0.32)] }
        return [Color(red: 0.20, green: 0.19, blue: 0.48), Color(red: 0.08, green: 0.08, blue: 0.24)]
    }

    private var simge: String {
        if m.kilit != nil { return "shield.lefthalf.filled" }
        if !m.aktif { return "moon.zzz.fill" }
        return m.nedenler.contains(where: \.ekran) ? "sun.max.fill" : "sun.haze.fill"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(.white.opacity(0.22), lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: ilerleme)
                        .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.9), value: ilerleme)
                    Image(systemName: simge)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white)
                }
                .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(baslik)
                        .font(.system(size: 23, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(altMetin)
                        .font(.system(size: 12))
                        .opacity(0.88)
                        .lineLimit(2)
                }
                .foregroundStyle(.white)
                Spacer(minLength: 4)
                Button(m.aktif ? "Kapat" : "Aç") { m.degistir() }
                    .buttonStyle(BeyazDugme())
                    .disabled(m.kilit != nil && !m.aktif)
                    .opacity(m.kilit != nil && !m.aktif ? 0.45 : 1)
                    .help(m.kilit != nil ? "Koruma devredeyken açılamaz" : "")
            }
            if let b = m.bekleyenUyku {
                UykuSatiri(metin: "\(b): engel kalkınca uyuyacak") { m.bekleyenUykuyuIptal() }
            }
            if let e = m.ertelenmis {
                UykuSatiri(metin: "Uyku ertelendi: \(saat(e.an)) · \(e.neden)") { m.ertelemeyiIptal() }
            }
            if !m.aktif, m.kilit == nil, !m.bastirilan.isEmpty {
                Button("Otomatiği sürdür") { m.surdur() }
                    .buttonStyle(CamDugme())
            }
            if m.d.oturum?.tur == .sureli {
                HStack(spacing: 6) {
                    ForEach([15.0, 30, 60], id: \.self) { dk in
                        Button("+\(dk == 60 ? "1 sa" : "\(Int(dk)) dk")") { m.sureEkle(dk) }
                            .buttonStyle(CamDugme())
                    }
                }
            }
        }
        .padding(14)
        .background(LinearGradient(colors: renkler, startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .animation(.easeInOut(duration: 0.35), value: m.aktif)
    }
}

struct UykuSatiri: View {
    let metin: String
    let iptal: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Label(metin, systemImage: "moon.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Button("İptal", action: iptal)
                .buttonStyle(CamDugme())
                .help("Bu uykuyu iptal et; program bir sonraki vakitte yine çalışır")
        }
    }
}

struct BeyazDugme: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color(white: 0.12))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(.white.opacity(c.isPressed ? 0.75 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}

struct CamDugme: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.white.opacity(c.isPressed ? 0.32 : 0.2), in: Capsule())
            .contentShape(Capsule())
    }
}

// MARK: - Sekme çubuğu

struct SekmeCubugu: View {
    @Binding var secili: Sekme
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Sekme.allCases) { s in
                Button { secili = s } label: {
                    VStack(spacing: 2) {
                        Image(systemName: s.simge).font(.system(size: 14))
                            .frame(height: 16)
                        Text(s.rawValue).font(.system(size: 10, weight: secili == s ? .semibold : .regular))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .foregroundStyle(secili == s ? Color.primary : Color.secondary)
                    .background(secili == s ? Color.primary.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(s.rawValue)
            }
        }
    }
}

// MARK: - Ortak parçalar

struct Bolum<Icerik: View>: View {
    let baslik: String
    var dipnot: String?
    @ViewBuilder let icerik: Icerik

    init(_ baslik: String, dipnot: String? = nil, @ViewBuilder icerik: () -> Icerik) {
        self.baslik = baslik
        self.dipnot = dipnot
        self.icerik = icerik()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(baslik)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 2)
            VStack(alignment: .leading, spacing: 8) { icerik }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            if let d = dipnot {
                Text(d)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 2)
            }
        }
    }
}

struct Anahtar: View {
    let baslik: String
    var ayrinti: String?
    var simge: String?
    @Binding var acik: Bool

    var body: some View {
        HStack(spacing: 8) {
            if let s = simge {
                Image(systemName: s)
                    .frame(width: 18)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(baslik).font(.system(size: 12.5))
                if let a = ayrinti {
                    Text(a).font(.system(size: 10.5)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            Spacer(minLength: 8)
            Toggle(baslik, isOn: $acik)
                .toggleStyle(KucukAnahtar())
                .accessibilityLabel(baslik)
        }
    }
}

struct KucukAnahtar: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        Button { c.isOn.toggle() } label: {
            ZStack(alignment: c.isOn ? .trailing : .leading) {
                Capsule()
                    .fill(c.isOn ? Color.accentColor : Color.primary.opacity(0.2))
                    .frame(width: 32, height: 19)
                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                    .frame(width: 15, height: 15)
                    .padding(2)
            }
            .contentShape(Capsule())
            .animation(.easeOut(duration: 0.14), value: c.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityValue(c.isOn ? "Açık" : "Kapalı")
        .accessibilityAddTraits(.isToggle)
    }
}

// En yoğun uygulama ve kullanımı; %100 bir çekirdeğin tamamı
func islemciMetni(_ m: Motor) -> String {
    guard let ad = m.yogunSurec, m.cpuYuzde >= 1 else { return "İşlemci boşta" }
    return "\(ad) %\(Int(m.cpuYuzde))"
}

func dakikaBaglama(_ b: Binding<Int>) -> Binding<Date> {
    Binding(
        get: {
            Calendar.current.date(bySettingHour: b.wrappedValue / 60, minute: b.wrappedValue % 60, second: 0, of: Date())
                ?? Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(b.wrappedValue) * 60)
        },
        set: { b.wrappedValue = dakikaNo($0) }
    )
}

// MARK: - Şimdi

struct SimdiSekmesi: View {
    @ObservedObject var m: Motor
    @State private var hedefSaat = 23 * 60
    @State private var saatAcik = false

    // Açık oturum varsa seçicide görünen değer odur; yoksa sekme değişse de korunan son seçim
    private var secilenSonrasi: Sonrasi { m.d.oturum?.sonrasi ?? m.secilenSonrasi }

    private let sureler: [(String, Double)] = [("15 dk", 15), ("30 dk", 30), ("1 sa", 60), ("2 sa", 120), ("4 sa", 240), ("8 sa", 480)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Bolum("Ne kadar?") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(sureler, id: \.0) { s in
                        Button(s.0) { m.baslat(dakika: s.1, sonrasi: secilenSonrasi) }.buttonStyle(CipDugme())
                    }
                    Button("Süresiz") { m.baslat(tur: .suresiz, sonrasi: secilenSonrasi) }.buttonStyle(CipDugme())
                    Button("Saate…") { saatAcik.toggle() }.buttonStyle(CipDugme(secili: saatAcik))
                }
                if saatAcik {
                    HStack {
                        Text("Şu saate kadar").font(.system(size: 12.5))
                        Spacer()
                        DatePicker("", selection: dakikaBaglama($hedefSaat), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                        Button("Başlat") {
                            let an = Date()
                            m.baslat(dakika: saateKadar(hedefSaat, an).timeIntervalSince(an) / 60, sonrasi: secilenSonrasi)
                            saatAcik = false
                        }
                        .controlSize(.small)
                    }
                }
            }
            .disabled(m.kilit != nil)
            .opacity(m.kilit != nil ? 0.5 : 1)
            Bolum("Şu bitene kadar", dipnot: "Etkinlik \(sureMetni(m.d.bosBekleme)) boyunca eşiğin altında kalınca biter.") {
                IsSatiri(ad: "İndirme bitene kadar", ayrinti: hizMetni(m.agHizi), simge: "arrow.down.circle") {
                    m.baslat(tur: .ag, sonrasi: secilenSonrasi)
                }
                Divider()
                IsSatiri(ad: "İşlem bitene kadar", ayrinti: islemciMetni(m), simge: "cpu") {
                    m.baslat(tur: .islem, sonrasi: secilenSonrasi)
                }
                Divider()
                Menu {
                    let liste = calisanUygulamalar()
                    if liste.isEmpty {
                        Text("Açık uygulama yok")
                    } else {
                        ForEach(liste) { u in
                            Button(u.ad) { m.baslat(tur: .uygulama, uygulama: u.bundle, ad: u.ad, sonrasi: secilenSonrasi) }
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "app.badge.checkmark").frame(width: 18).foregroundStyle(.secondary)
                        Text("Uygulama kapanana kadar").font(.system(size: 12.5))
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
            }
            .disabled(m.kilit != nil)
            .opacity(m.kilit != nil ? 0.5 : 1)
            Bolum("Seçenekler") {
                Anahtar(baslik: "Ekran da açık kalsın", simge: "display", acik: Binding(
                    get: { m.d.oturum?.ekran ?? m.d.ekranAcik },
                    set: { v in
                        m.d.ekranAcik = v
                        if m.d.oturum != nil { m.d.oturum?.ekran = v }
                    }))
                HStack(spacing: 8) {
                    Image(systemName: "flag.checkered").frame(width: 18).foregroundStyle(.secondary)
                    Text("Bitince").font(.system(size: 12.5))
                    Spacer()
                    Picker("", selection: Binding(
                        get: { m.d.oturum?.sonrasi ?? m.secilenSonrasi },
                        set: { v in
                            m.secilenSonrasi = v
                            if m.d.oturum != nil { m.d.oturum?.sonrasi = v }
                        })) {
                        ForEach(Sonrasi.allCases) { Text($0.ad).tag($0) }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                    .disabled(m.d.oturum?.tur == .suresiz)
                    .help(m.d.oturum?.tur == .suresiz ? "Süresiz oturum kendiliğinden bitmez" : "")
                }
            }
            HStack(spacing: 8) {
                Button { m.ekraniKapat() } label: {
                    Label("Ekranı kapat", systemImage: "display").frame(maxWidth: .infinity)
                }
                Button { m.uyutSimdi() } label: {
                    Label("Şimdi uyut", systemImage: "moon.fill").frame(maxWidth: .infinity)
                }
            }
            .controlSize(.regular)
        }
    }

    private func hizMetni(_ kb: Double) -> String {
        kb >= 1024 ? String(format: "%.1f MB/sn", kb / 1024) : "\(Int(kb)) KB/sn"
    }
}

struct IsSatiri: View {
    let ad: String
    let ayrinti: String
    let simge: String
    let eylem: () -> Void

    var body: some View {
        Button(action: eylem) {
            HStack(spacing: 8) {
                Image(systemName: simge).frame(width: 18).foregroundStyle(.secondary)
                Text(ad).font(.system(size: 12.5))
                Spacer()
                Text(ayrinti).font(.system(size: 10.5)).foregroundStyle(.secondary).monospacedDigit()
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct CipDugme: ButtonStyle {
    var secili = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.system(size: 12, weight: .medium))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(c.isPressed || secili ? 0.16 : 0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - Program

struct ProgramSekmesi: View {
    @ObservedObject var m: Motor
    @State private var duzenlenen: UUID?

    private var siradaki: String {
        let an = m.simdi
        let adaylar = m.d.kurallar.compactMap { k in k.sonrakiBaslangic(an).map { (k, $0) } }.sorted { $0.1 < $1.1 }
        guard let (k, t) = adaylar.first else { return "Henüz program yok" }
        let f = Calendar.current.isDateInToday(t) ? Bicim.bugunSaat
            : Calendar.current.isDateInTomorrow(t) ? Bicim.yarinSaat
            : Bicim.gunSaat
        return "Sırada: \(f.string(from: t)), \(k.tur == .uyut ? "uyku" : "uyanık kalma")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Bolum("Bu hafta") {
                HaftaSeridi(kurallar: m.d.kurallar, an: m.simdi)
                Text(siradaki).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Bolum("Kurallar", dipnot: "Süren bir iş, açık bir oturum ya da film/görüşme varsa uyku o bitene kadar bekler; şarj ve harici ekran bekletmez. Uyumadan önce geri sayım penceresi çıkar.") {
                if m.d.kurallar.isEmpty {
                    Text("Örneğin hafta içi 08:00–17:00 uyanık kalsın, her gece 23:30'da uyusun.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach($m.d.kurallar) { $k in
                    KuralSatiri(k: $k, acik: duzenlenen == k.id,
                                dokun: { duzenlenen = duzenlenen == k.id ? nil : k.id },
                                sil: {
                                    let id = k.id
                                    duzenlenen = nil
                                    DispatchQueue.main.async {
                                        m.d.kurallar.removeAll { $0.id == id }
                                        m.d.sonTetikler[id.uuidString] = nil
                                    }
                                })
                    if k.id != m.d.kurallar.last?.id { Divider() }
                }
                HStack(spacing: 8) {
                    Button { ekle(Kural(tur: .uyanik, gunler: [1, 2, 3, 4, 5], baslangic: 8 * 60, bitis: 17 * 60, ekran: true)) } label: {
                        Label("Uyanık aralığı", systemImage: "sun.max").frame(maxWidth: .infinity)
                    }
                    Button { ekle(Kural(tur: .uyut, gunler: Set(1...7), baslangic: 23 * 60 + 30, bitis: 0, ekran: false)) } label: {
                        Label("Uyku vakti", systemImage: "moon").frame(maxWidth: .infinity)
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private func ekle(_ k: Kural) {
        m.d.kurallar.append(k)
        duzenlenen = k.id
    }
}

struct KuralSatiri: View {
    @Binding var k: Kural
    let acik: Bool
    let dokun: () -> Void
    let sil: () -> Void
    @Environment(\.colorScheme) private var sema

    private var gunMetni: String {
        let g = k.gunler
        if g.count == 7 { return "Her gün" }
        if g == [1, 2, 3, 4, 5] { return "Hafta içi" }
        if g == [6, 7] { return "Hafta sonu" }
        if g.isEmpty { return "Gün seçilmedi" }
        return g.sorted().map { gunKisa[$0 - 1] }.joined(separator: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button(action: dokun) {
                    HStack(spacing: 8) {
                        Image(systemName: k.tur == .uyut ? "moon.fill" : "sun.max.fill")
                            .foregroundStyle(k.tur == .uyut ? Color.uykuRenk(sema) : Color.uyanikRenk(sema))
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(k.ozet).font(.system(size: 12.5, weight: .medium)).monospacedDigit()
                            Text(gunMetni + (k.tur == .uyanik && !k.ekran ? " · ekran kapanabilir" : ""))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Toggle(k.ozet, isOn: $k.etkin).toggleStyle(KucukAnahtar()).accessibilityLabel(k.ozet)
            }
            .opacity(k.etkin ? 1 : 0.55)
            if acik {
                HStack(spacing: 4) {
                    ForEach(1...7, id: \.self) { g in
                        Button(gunHarfleri[g - 1]) {
                            if k.gunler.contains(g) { k.gunler.remove(g) } else { k.gunler.insert(g) }
                        }
                        .buttonStyle(GunDugme(secili: k.gunler.contains(g), renk: k.tur == .uyut ? Color.uykuRenk(sema) : Color.uyanikRenk(sema)))
                        .help(gunAdlari[g - 1])
                    }
                }
                HStack(spacing: 6) {
                    Text(k.tur == .uyut ? "Saat" : "Başlangıç").font(.system(size: 12))
                    DatePicker("", selection: dakikaBaglama($k.baslangic), displayedComponents: .hourAndMinute).labelsHidden()
                    if k.tur == .uyanik {
                        Text("Bitiş").font(.system(size: 12)).padding(.leading, 4)
                        DatePicker("", selection: dakikaBaglama($k.bitis), displayedComponents: .hourAndMinute).labelsHidden()
                    }
                    Spacer(minLength: 0)
                }
                if k.tur == .uyanik {
                    if k.geceyiAsar {
                        Text(k.baslangic == k.bitis ? "24 saat kapsar." : "Gece yarısını aşar, ertesi sabah biter.")
                            .font(.system(size: 10.5)).foregroundStyle(.secondary)
                    }
                    Anahtar(baslik: "Ekran da açık kalsın", acik: $k.ekran)
                }
                Button(role: .destructive, action: sil) { Label("Kuralı sil", systemImage: "trash") }
                    .controlSize(.small)
            }
        }
    }
}

struct GunDugme: ButtonStyle {
    let secili: Bool
    let renk: Color
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(secili ? Color.white : Color.secondary)
            .frame(width: 26, height: 26)
            .background(secili ? renk : Color.primary.opacity(0.07), in: Circle())
            .contentShape(Circle())
    }
}

// Bir haftanın uyanık aralıkları (şerit) ve uyku vakitleri (ay işareti); günün şimdiki anı dikey çizgi
struct HaftaSeridi: View {
    let kurallar: [Kural]
    let an: Date
    @Environment(\.colorScheme) private var sema

    private func araliklar(gun: Int) -> [(Int, Int)] {
        var sonuc: [(Int, Int)] = []
        for k in kurallar where k.etkin && k.tur == .uyanik {
            if !k.geceyiAsar {
                if k.gunler.contains(gun) { sonuc.append((k.baslangic, k.bitis)) }
            } else {
                if k.gunler.contains(gun) { sonuc.append((k.baslangic, 1440)) }
                if k.gunler.contains(gun == 1 ? 7 : gun - 1), k.bitis > 0 { sonuc.append((0, k.bitis)) }
            }
        }
        return sonuc
    }

    private func uykular(gun: Int) -> [Int] {
        kurallar.filter { $0.etkin && $0.tur == .uyut && $0.gunler.contains(gun) }.map(\.baslangic)
    }

    private func ipucu(gun: Int) -> String {
        var p = araliklar(gun: gun).map { "Uyanık \(saatMetni($0.0))–\(saatMetni($0.1))" }
        p += uykular(gun: gun).map { "Uyut \(saatMetni($0))" }
        return gunAdlari[gun - 1] + ": " + (p.isEmpty ? "program yok" : p.joined(separator: ", "))
    }

    var body: some View {
        let bugun = gunNo(an)
        let uyanik = Color.uyanikRenk(sema)
        let uyku = Color.uykuRenk(sema)
        VStack(alignment: .leading, spacing: 3) {
            ForEach(1...7, id: \.self) { g in
                HStack(spacing: 6) {
                    Text(gunKisa[g - 1])
                        .font(.system(size: 10, weight: g == bugun ? .semibold : .regular))
                        .foregroundStyle(g == bugun ? .primary : .secondary)
                        .frame(width: 24, alignment: .leading)
                    GeometryReader { geo in
                        let w = geo.size.width
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.06))
                            ForEach(Array(araliklar(gun: g).enumerated()), id: \.offset) { _, a in
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(uyanik)
                                    .frame(width: max(2, w * CGFloat(a.1 - a.0) / 1440))
                                    .offset(x: w * CGFloat(a.0) / 1440)
                            }
                            ForEach(Array(Set(uykular(gun: g))).sorted(), id: \.self) { d in
                                Image(systemName: "moon.fill")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(uyku)
                                    .background(Circle().fill(Color(nsColor: .windowBackgroundColor)).frame(width: 12, height: 12))
                                    .position(x: min(w - 6, max(6, w * CGFloat(d) / 1440)), y: 6.5)
                            }
                            if g == bugun {
                                Rectangle()
                                    .fill(Color.primary)
                                    .frame(width: 1.5)
                                    .offset(x: w * CGFloat(dakikaNo(an)) / 1440)
                            }
                        }
                    }
                    .frame(height: 13)
                }
                .contentShape(Rectangle())
                .help(ipucu(gun: g))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ipucu(gun: g))
            }
            HStack(spacing: 0) {
                Spacer().frame(width: 30)
                ForEach(["00", "06", "12", "18"], id: \.self) { s in
                    Text(s).font(.system(size: 9)).foregroundStyle(.tertiary).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack(spacing: 10) {
                Label { Text("Uyanık") } icon: { RoundedRectangle(cornerRadius: 2).fill(uyanik).frame(width: 12, height: 7) }
                Label { Text("Uyku vakti") } icon: { Image(systemName: "moon.fill").foregroundStyle(uyku) }
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .labelStyle(SikiEtiket())
            .padding(.top, 2)
        }
    }
}

struct SikiEtiket: LabelStyle {
    func makeBody(configuration c: Configuration) -> some View {
        HStack(spacing: 4) { c.icon; c.title }
    }
}

// MARK: - Otomatik

struct OtomatikSekmesi: View {
    @ObservedObject var m: Motor

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Bolum("Şu durumlarda uyanık kal") {
                Anahtar(baslik: "Şarja takılıyken", ayrinti: m.olcum.pil.map { "Pil %\($0)\(m.olcum.sarjda ? ", şarjda" : ", pilde")" },
                        simge: "powerplug", acik: $m.d.sarjda)
                Anahtar(baslik: "Harici ekran bağlıyken", ayrinti: m.olcum.hariciEkran ? "Şu an bağlı" : "Şu an bağlı değil",
                        simge: "display.2", acik: $m.d.hariciEkran)
                Anahtar(baslik: "Ağ etkinliği varken", ayrinti: "İndirme, yükleme, yedekleme · şu an \(Int(m.agHizi)) KB/sn",
                        simge: "arrow.up.arrow.down", acik: $m.d.agIzle)
                Anahtar(baslik: "İşlemci yoğunken", ayrinti: "Derleme, video işleme · \(islemciMetni(m))",
                        simge: "cpu", acik: $m.d.cpuIzle)
            }
            Bolum("Bu uygulamalar açıkken") {
                if m.d.uygulamalar.isEmpty {
                    Text("Sunum, görüşme veya uzun süren işler için uygulama ekleyin.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                ForEach(m.d.uygulamalar) { u in
                    HStack(spacing: 8) {
                        UygulamaSimgesi(bundle: u.bundle)
                        Text(u.ad).font(.system(size: 12.5))
                        if m.olcum.calisanlar.contains(u.bundle) {
                            Text("açık").font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            m.d.uygulamalar.removeAll { $0.bundle == u.bundle }
                        } label: {
                            Image(systemName: "minus.circle").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Listeden çıkar")
                        .accessibilityLabel("\(u.ad) listeden çıkar")
                    }
                }
                Menu {
                    let liste = calisanUygulamalar().filter { a in !m.d.uygulamalar.contains { $0.bundle == a.bundle } }
                    if !liste.isEmpty {
                        ForEach(liste) { u in
                            Button(u.ad) { m.d.uygulamalar.append(u) }
                        }
                        Divider()
                    }
                    Button("Diğer…") { sec() }
                } label: {
                    Label("Uygulama ekle", systemImage: "plus")
                }
                .controlSize(.small)
                .fixedSize()
            }
            Bolum("Görünüm") {
                Anahtar(baslik: "Otomatik uyanıkken ekran da açık kalsın", simge: "display", acik: $m.d.otoEkran)
            }
        }
    }

    private func sec() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        p.begin { yanit in
            if yanit == .OK, let u = p.url, let b = Bundle(url: u)?.bundleIdentifier,
               !m.d.uygulamalar.contains(where: { $0.bundle == b }) {
                m.d.uygulamalar.append(IzlenenUygulama(bundle: b, ad: u.deletingPathExtension().lastPathComponent))
            }
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("com.serkanyuregir.uyanik.ac"),
                object: nil, userInfo: nil, deliverImmediately: true)
        }
    }
}

struct UygulamaSimgesi: View {
    let bundle: String
    private static var onbellek: [String: NSImage] = [:]

    private func simge() -> NSImage? {
        if let cached = Self.onbellek[bundle] { return cached }
        guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: u.path)
        Self.onbellek[bundle] = img
        return img
    }

    var body: some View {
        if let img = simge() {
            Image(nsImage: img)
                .resizable()
                .frame(width: 18, height: 18)
        } else {
            Image(systemName: "app").frame(width: 18, height: 18)
        }
    }
}

// MARK: - Durum

struct DurumSekmesi: View {
    @ObservedObject var m: Motor

    private func saniye(geri: Int) -> Double {
        let g = Calendar.current.date(byAdding: .day, value: -geri, to: m.simdi) ?? m.simdi.addingTimeInterval(Double(-geri) * 86400)
        return m.gunluk[gunAnahtari(g)] ?? 0
    }

    var body: some View {
        let bugun = saniye(geri: 0)
        let hafta = (0..<7).reduce(0.0) { $0 + saniye(geri: $1) }
        VStack(alignment: .leading, spacing: 12) {
            Bolum("Uyanık kalınan süre") {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(bugun < 60 ? "0 dk" : sureMetni(bugun))
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("bugün").font(.system(size: 12)).foregroundStyle(.secondary)
                    Spacer()
                    Text("7 günde \(hafta < 60 ? "0 dk" : sureMetni(hafta))")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                GunlukCubuklar(degerler: (0..<7).reversed().map { geri in
                    let g = Calendar.current.date(byAdding: .day, value: -geri, to: m.simdi) ?? m.simdi.addingTimeInterval(Double(-geri) * 86400)
                    return (gunKisa[gunNo(g) - 1], saniye(geri: geri), gunAdlari[gunNo(g) - 1])
                })
            }
            Bolum("Uykuyu kim engelliyor?", dipnot: "Bunlar Uyanık kapalıyken de Mac'in uyumasını geciktirebilir.") {
                if m.engelleyenler.isEmpty {
                    Label("Başka hiçbir uygulama engellemiyor", systemImage: "checkmark.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                ForEach(m.engelleyenler) { e in
                    HStack(spacing: 8) {
                        Image(systemName: e.ekran ? "display" : "cpu").frame(width: 18).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.ad).font(.system(size: 12.5, weight: .medium))
                            Text((e.ekran ? "Ekranı açık tutuyor" : "Sistemi uyanık tutuyor") + (e.neden.isEmpty ? "" : " · \(e.neden)"))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .help(e.neden)
                        }
                    }
                }
            }
            .onAppear { m.engelleyenleriOku() }
            .onChange(of: Int(m.simdi.timeIntervalSince1970) / 5) { _, _ in m.engelleyenleriOku() }
            Bolum("Son olaylar") {
                if m.d.olaylar.isEmpty {
                    Text("Henüz olay yok").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                ForEach(m.d.olaylar.prefix(12)) { o in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(zaman(o.an)).font(.system(size: 10.5)).foregroundStyle(.secondary).monospacedDigit()
                            .frame(width: 66, alignment: .leading)
                        Text(o.metin).font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func zaman(_ an: Date) -> String {
        (Calendar.current.isDateInToday(an) ? Bicim.saat : Bicim.tarihSaat).string(from: an)
    }
}

struct GunlukCubuklar: View {
    let degerler: [(kisa: String, sn: Double, ad: String)]
    @Environment(\.colorScheme) private var sema
    @State private var uzerinde: Int?

    var body: some View {
        let enBuyuk = max(degerler.map(\.sn).max() ?? 0, 3600)
        let renk = Color.uyanikRenk(sema)
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(degerler.enumerated()), id: \.offset) { i, v in
                VStack(spacing: 3) {
                    Text(uzerinde == i ? kisaSure(v.sn) : " ")
                        .font(.system(size: 9.5, weight: .medium))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                    ZStack(alignment: .bottom) {
                        Color.clear
                        UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
                            .fill(renk.opacity(uzerinde == nil || uzerinde == i ? 1 : 0.5))
                            .frame(width: 18, height: v.sn > 0 ? max(3, 54 * v.sn / enBuyuk) : 0)
                    }
                    .frame(height: 54)
                    Rectangle().fill(Color.primary.opacity(0.15)).frame(height: 1)
                    Text(v.kisa)
                        .font(.system(size: 10, weight: i == degerler.count - 1 ? .semibold : .regular))
                        .foregroundStyle(i == degerler.count - 1 ? .primary : .secondary)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onHover { uzerinde = $0 ? i : (uzerinde == i ? nil : uzerinde) }
                .help("\(v.ad): \(kisaSure(v.sn))")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(v.ad): \(kisaSure(v.sn))")
            }
        }
    }

    private func kisaSure(_ sn: Double) -> String { sn < 60 ? "0 dk" : sureMetni(sn) }
}

// MARK: - Ayarlar

struct AyarlarSekmesi: View {
    @ObservedObject var m: Motor

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Bolum("Genel", dipnot: "Menü çubuğu simgesi: sol tık bu pencereyi açar, sağ tık hemen açıp kapatır.") {
                Anahtar(baslik: "Oturum açınca başlat", acik: Binding(get: { m.giristeAcik }, set: { m.girisAyarla($0) }))
                Anahtar(baslik: "Başlar başlamaz uyanık kal", acik: $m.d.acilistaEtkin)
                Anahtar(baslik: "Kalan süreyi menü çubuğunda göster", acik: $m.d.menudeSure)
                Anahtar(baslik: "Kısayol: ⌃⌥U ile aç/kapat",
                        ayrinti: m.d.kisayol && m.kisayolHatasi ? "Kaydedilemedi: başka bir uygulama kullanıyor olabilir" : nil,
                        acik: $m.d.kisayol)
                Anahtar(baslik: "Bitince bildirim gönder",
                        ayrinti: m.d.bildirim && m.bildirimReddedildi ? "İzin kapalı: Sistem Ayarları › Bildirimler › Uyanık" : nil,
                        acik: $m.d.bildirim)
            }
            Bolum("Koruma", dipnot: "Bunlar devreye girince hem oturum hem otomatik kurallar durur.") {
                Anahtar(baslik: "Pil azalınca durdur", ayrinti: "%\(m.d.pilEsik) ve altında", acik: $m.d.pilKoruma)
                if m.d.pilKoruma {
                    Slider(value: Binding(get: { Double(m.d.pilEsik) }, set: { m.d.pilEsik = Int($0) }), in: 5...50, step: 5)
                        .controlSize(.small)
                        .accessibilityLabel("Pil eşiği")
                }
                Anahtar(baslik: "Düşük Güç Modu'nda durdur", acik: $m.d.dusukGucKoruma)
                Anahtar(baslik: "Mac çok ısınırsa durdur", acik: $m.d.sicaklikKoruma)
            }
            Bolum("Uyku geri sayımı") {
                Picker("Uyumadan önce bekle", selection: $m.d.geriSayim) {
                    Text("15 sn").tag(15)
                    Text("30 sn").tag(30)
                    Text("1 dk").tag(60)
                    Text("2 dk").tag(120)
                    Text("5 dk").tag(300)
                }
                .font(.system(size: 12.5))
                .controlSize(.small)
            }
            Bolum("Etkinlik hassasiyeti", dipnot: "İşlemci eşiği en yoğun tek uygulamaya bakar; %100 bir çekirdeğin tamamıdır, Etkinlik İzleyicisi'ndeki gibi.") {
                Olcek(ad: "Ağ eşiği", deger: "\(Int(m.d.agEsik)) KB/sn", baglama: $m.d.agEsik, aralik: 50...2000, adim: 50)
                Olcek(ad: "İşlemci eşiği", deger: "%\(Int(m.d.surecEsik))", baglama: $m.d.surecEsik, aralik: 20...300, adim: 10)
                Olcek(ad: "Bitti saymak için bekle", deger: sureMetni(m.d.bosBekleme), baglama: $m.d.bosBekleme, aralik: 30...600, adim: 30)
            }
            Button(role: .destructive) { NSApp.terminate(nil) } label: {
                Text("Uyanık'tan çık").frame(maxWidth: .infinity)
            }
        }
        .onAppear { m.bildirimIzniKontrolEt() }
    }
}

struct Olcek: View {
    let ad: String
    let deger: String
    @Binding var baglama: Double
    let aralik: ClosedRange<Double>
    let adim: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(ad).font(.system(size: 12.5))
                Spacer()
                Text(deger).font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: $baglama, in: aralik, step: adim)
                .controlSize(.small)
                .accessibilityLabel(ad)
        }
    }
}

// MARK: - Uyku penceresi

struct UykuPaneli: View {
    @ObservedObject var m: Motor
    @Environment(\.colorScheme) private var sema

    var body: some View {
        let u = m.uykuIstegi
        let kalan = u.map { min($0.toplam, max(0, $0.bitis.timeIntervalSince(m.simdi))) } ?? 0
        VStack(spacing: 14) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.12), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: u.map { kalan / max($0.toplam, 1) } ?? 0)
                    .stroke(Color.uykuRenk(sema), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.9), value: kalan)
                Text("\(Int(kalan.rounded(.up)))")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 76, height: 76)
            VStack(spacing: 3) {
                Text("Mac uyumak üzere").font(.system(size: 16, weight: .semibold))
                Text(u?.neden ?? "").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button("Vazgeç") { m.uykudanVazgec() }.keyboardShortcut(.cancelAction)
                Button("15 dk ertele") { m.uykuyuErtele(dakika: 15) }
                Button("Şimdi uyut") { m.uyutSimdi(neden: u?.neden ?? "Elle") }
            }
            .controlSize(.regular)
        }
        .padding(22)
        .frame(width: 340)
        .background(.regularMaterial)
    }
}
