#!/bin/zsh
# Uygulamayı geçici kayıt klasörüyle çalıştırıp macOS'un gördüğü uyanık tutma kaydını pmset ile denetler.
# UY_KURU sayesinde Mac gerçekten uyutulmaz, kullanıcının kayıtlarına dokunulmaz.
# Kullanım: ./test.sh <Uyanık.app yolu> [görüntü klasörü]
APP="$1"
SHOTS="$2"
BIN="$APP/Contents/MacOS/uyanik"
HATA=0
PID=""
TEMPLER=()

iyi() { echo "tamam: $1"; }
kotu() { echo "HATA: $1"; HATA=1; }
bekle() { [[ "$2" == "$3" ]] && iyi "$1" || kotu "$1 (beklenen '$3', gelen '$2')"; }

yeni() { D="$(mktemp -d)"; TEMPLER+=("$D"); [[ -n "$1" ]] && print -r -- "$1" > "$D/durum.json"; }
ac() { env UY_DIR="$D" UY_KURU=1 UY_GERI=2 "$@" "$BIN" >/dev/null 2>&1 & PID=$!; sleep 1.5; }
kapat() { [[ -n "$PID" ]] && kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null; PID=""
TEMPLER=(); }
komut() { print -r -- "$1" > "$D/komut"; sleep 1.6; }
iddia() { pmset -g assertions | grep "pid $PID(" | grep -oE 'PreventUserIdle(Display|System)Sleep' | head -1; }
logda() { grep -q "$1" "$D/olaylar.log" 2>/dev/null; }
# Sayaçlar saniyelik çalışır; olumlu sonuçlar için en çok 8 sn beklenir
logVar() {
  local i
  for i in {1..40}; do logda "$2" && { iyi "$1"; return; }; sleep 0.2; done
  kotu "$1 (günlükte yok: $2)"; cat "$D/olaylar.log" 2>/dev/null
}
logYok() { logda "$2" && kotu "$1 (günlükte olmamalı: $2)" || iyi "$1"; }
kural() { print -r -- "{\"id\":\"$1\",\"tur\":\"$2\",\"gunler\":[1,2,3,4,5,6,7],\"baslangic\":$3,\"bitis\":$4,\"ekran\":$5,\"etkin\":true}"; }

SAAT=$(( $(date +%H | sed 's/^0//') * 60 + $(date +%M | sed 's/^0//') ))
trap 'kapat; rm -rf "${TEMPLER[@]}"' EXIT

echo "1) Mantık"
"$BIN" --selftest | tail -1 | grep -q GEÇTİ && iyi "öz sınama" || kotu "öz sınama"

echo "2) Elle aç/kapat"
yeni; ac
bekle "boştayken kayıt yok" "$(iddia)" ""
komut "uyanik://ac"
bekle "süresiz: ekran kaydı" "$(iddia)" "PreventUserIdleDisplaySleep"
komut "uyanik://kapat"
bekle "kapatınca kayıt kalkar" "$(iddia)" ""
komut "uyanik://ac?ekran=0"
bekle "ekran kapanabilir: sistem kaydı" "$(iddia)" "PreventUserIdleSystemSleep"
komut "uyanik://degistir"
bekle "değiştir kapatır" "$(iddia)" ""
komut "uyanik://degistir"
bekle "değiştir açar" "$(iddia)" "PreventUserIdleDisplaySleep"
ESKI=$PID
kapat
sleep 0.5
bekle "süreç ölünce kayıt kalkar" "$(pmset -g assertions | grep -c "pid $ESKI(")" "0"

echo "3) Süre ve bitiş eylemleri"
yeni; ac
komut "uyanik://ac?sn=3"
bekle "süreliyken kayıt var" "$(iddia)" "PreventUserIdleDisplaySleep"
sleep 4.5
bekle "süre dolunca kayıt kalkar" "$(iddia)" ""
logVar "süre doldu günlüğe yazıldı" "Bitti: Süre doldu"
logYok "bitiş eylemi yokken uyumaz" "pmset sleepnow"
komut "uyanik://ac?sn=1&sonra=ekran"
logVar "bitince ekranı kapatır" "pmset displaysleepnow"
kapat
yeni; ac UY_GERI=3
komut "uyanik://ac?sn=1&sonra=uyut"
logVar "bitince geri sayım başlar" "Uyku geri sayımı: Süre doldu"
logYok "geri sayım dolmadan uyumaz" "pmset sleepnow"
logVar "geri sayım dolunca uyur" "pmset sleepnow"
kapat

echo "4) Geri sayım iptalleri"
yeni; ac UY_GERI=4
komut "uyanik://ac?sn=1&sonra=uyut"
logVar "geri sayım başladı" "Uyku geri sayımı"
komut "uyanik://_test?olay=vazgec"
sleep 4
logVar "vazgeç" "Uykudan vazgeçildi"
logYok "vazgeçince uyumaz" "pmset sleepnow"
kapat
yeni; ac UY_GERI=4
komut "uyanik://ac?sn=1&sonra=uyut"
logVar "geri sayım başladı" "Uyku geri sayımı"
komut "uyanik://_test?olay=uyuyor"
sleep 4
logYok "Mac kendi uyuduysa uyanınca yeniden uyutmaz" "pmset sleepnow"
kapat
yeni; ac UY_GERI=4
komut "uyanik://ac?sn=1&sonra=uyut"
logVar "geri sayım başladı" "Uyku geri sayımı"
komut "uyanik://ac"
sleep 4
logVar "yeni oturum geri sayımı iptal eder" "Uyku iptal"
logYok "iptal sonrası uyumaz" "pmset sleepnow"
kapat
yeni; ac UY_GERI=3
komut "uyanik://ac?sn=1&sonra=uyut"
logVar "geri sayım başladı" "Uyku geri sayımı"
komut "uyanik://_test?olay=ertele"
logVar "ertelendi" "ertelendi"
sleep 2
logYok "erteleyince hemen uyumaz" "pmset sleepnow"
logVar "erteleme bitince geri sayım döner, sonra uyur" "pmset sleepnow"
kapat

echo "5) Otomatik tetikleyiciler"
yeni '{"uygulamalar":[{"bundle":"com.apple.finder","ad":"Finder"}]}'; ac
bekle "izlenen uygulama açıkken kayıt var" "$(iddia)" "PreventUserIdleDisplaySleep"
pmset -g assertions | LC_ALL=C grep "pid $PID(" | LC_ALL=C grep -q 'Finder a' && iyi "kayıt adı nedeni söylüyor" || { kotu "kayıt adı"; pmset -g assertions | grep "pid $PID("; }
komut "uyanik://kapat"
sleep 2
bekle "elle kapatınca geri gelmez" "$(iddia)" ""
kapat
yeni '{"uygulamalar":[{"bundle":"com.olmayan.uygulama","ad":"Yok"}]}'; ac
bekle "izlenen uygulama kapalıyken kayıt yok" "$(iddia)" ""
kapat
yeni '{"sarjda":true,"otoEkran":false}'; ac UY_SARJ=1
sleep 5
bekle "şarjda ve ekran kapanabilir" "$(iddia)" "PreventUserIdleSystemSleep"
kapat
yeni '{"sarjda":true}'; ac UY_SARJ=0
sleep 5
bekle "pildeyken şarj tetiklemez" "$(iddia)" ""
kapat
yeni '{"cpuIzle":true,"surecEsik":-1,"bosBekleme":60}'; ac
sleep 11
bekle "işlemci eşiği aşılınca tetikler" "$(iddia)" "PreventUserIdleDisplaySleep"
kapat

echo "6) Koruma"
yeni; ac UY_PIL=10 UY_SARJ=0
komut "uyanik://ac"
bekle "pil düşükken oturum tutulmaz" "$(iddia)" ""
logVar "pil düşükken açılamadığı söylenir" "Açılamadı: Pil %10"
logYok "koruma varken oturum hiç başlamaz" "Başladı"
kapat
yeni '{"uygulamalar":[{"bundle":"com.apple.finder","ad":"Finder"}]}'; ac UY_PIL=10 UY_SARJ=0
sleep 5
bekle "pil düşükken otomatik de tutmaz" "$(iddia)" ""
kapat
yeni; ac UY_PIL=10 UY_SARJ=1
komut "uyanik://ac"
bekle "şarjdayken pil koruması engellemez" "$(iddia)" "PreventUserIdleDisplaySleep"
kapat
yeni; ac UY_DUSUK=1
komut "uyanik://ac"
bekle "düşük güç modunda tutmaz" "$(iddia)" ""
kapat

echo "7) Program"
K1=11111111-1111-1111-1111-111111111111
yeni "{\"kurallar\":[$(kural $K1 uyanik 0 0 false)]}"; ac
bekle "kapsayan aralıkta kayıt var" "$(iddia)" "PreventUserIdleSystemSleep"
kapat
yeni "{\"kurallar\":[$(kural $K1 uyanik $(( (SAAT + 120) % 1440 )) $(( (SAAT + 180) % 1440 )) true)]}"; ac
bekle "aralık dışında kayıt yok" "$(iddia)" ""
kapat
# Saat, testin çalıştığı dakikaya kurulur; 90 sn içindeki vakit tetiklenir
SAAT=$(( $(date +%H | sed 's/^0//') * 60 + $(date +%M | sed 's/^0//') ))
yeni "{\"kurallar\":[$(kural $K1 uyut $SAAT 0 false)]}"; ac
logVar "uyku vakti geri sayım başlatır" "Uyku geri sayımı: Program"
sleep 2
logVar "uyku vakti uyutur" "pmset sleepnow"
kapat
: > "$D/olaylar.log"
ac
sleep 3
logYok "yeniden açılınca aynı vakit tekrarlanmaz" "Uyku geri sayımı"
kapat
SAAT=$(( $(date +%H | sed 's/^0//') * 60 + $(date +%M | sed 's/^0//') ))
yeni "{\"kurallar\":[$(kural $K1 uyut $(( (SAAT + 1440 - 10) % 1440 )) 0 false)]}"; ac
sleep 2
logYok "çoktan geçmiş vakit (Mac uykudaydı) tetiklenmez" "Uyku geri sayımı"
kapat
SAAT=$(( $(date +%H | sed 's/^0//') * 60 + $(date +%M | sed 's/^0//') ))
yeni "{\"kurallar\":[$(kural $K1 uyut $SAAT 0 false)],\"uygulamalar\":[{\"bundle\":\"com.apple.finder\",\"ad\":\"Finder\"}]}"; ac
sleep 3
logVar "uyanık tutan neden varken uyku bekler" "bekliyor: Finder"
logYok "beklerken uyumaz" "pmset sleepnow"
komut "uyanik://kapat"
sleep 2.5
logVar "neden kalkınca uyur" "pmset sleepnow"
kapat

echo "8) İş bitene kadar"
yeni; ac
komut "uyanik://ac?uygulama=com.olmayan.uygulama"
sleep 5
bekle "uygulama kapalıysa oturum biter" "$(iddia)" ""
logVar "uygulama nedeni" "kapandı"
kapat
yeni '{"agEsik":100000000,"bosBekleme":3}'; ac
komut "uyanik://ac?is=ag"
bekle "indirme oturumu başlar" "$(iddia)" "PreventUserIdleDisplaySleep"
sleep 4
bekle "ağ sessizleşince biter" "$(iddia)" ""
logVar "indirme nedeni" "İndirme bitti"
kapat
# Sensörler 5 sn'de bir okunur; bekleme bundan uzun olmalı (arayüzde en az 30 sn)
yeni '{"surecEsik":-1,"bosBekleme":8}'; ac
komut "uyanik://ac?is=islem"
sleep 12
bekle "işlem sürerken devam eder" "$(iddia)" "PreventUserIdleDisplaySleep"
kapat

echo "8b) Yeniden açılış ve uykudan dönüş"
ESKI_AN=$(date -u -v-2H +%Y-%m-%dT%H:%M:%SZ)
yeni "{\"agEsik\":100000000,\"bosBekleme\":60,\"oturum\":{\"tur\":\"ag\",\"baslangic\":\"$ESKI_AN\",\"ekran\":true,\"sonrasi\":\"uyut\"}}"; ac
sleep 2
bekle "eski indirme oturumu açılışta hemen bitmez" "$(iddia)" "PreventUserIdleDisplaySleep"
logYok "açılışta uyutmaz" "Uyku geri sayımı"
kapat
yeni "{\"oturum\":{\"tur\":\"uygulama\",\"baslangic\":\"$ESKI_AN\",\"uygulama\":\"com.olmayan.uygulama\",\"uygulamaAdi\":\"Yok\",\"ekran\":true,\"sonrasi\":\"uyut\"}}"; ac
sleep 2
bekle "kapalı uygulamayı bekleyen oturum sürdürülmez" "$(iddia)" ""
logYok "kapalı uygulama yüzünden uyutmaz" "Uyku geri sayımı"
kapat
yeni '{"agEsik":100000000,"bosBekleme":6}'; ac
komut "uyanik://ac?is=ag&sonra=uyut"
sleep 2.5
komut "uyanik://_test?olay=uyandi"
sleep 1.5
bekle "uykudan dönünce sessizlik baştan sayılır" "$(iddia)" "PreventUserIdleDisplaySleep"
logVar "sonra yine biter" "İndirme bitti"
kapat

echo "8c) Kural düzenleme ve duraklatma"
yeni; ac
komut "uyanik://_test?olay=kuralsimdi"
sleep 2
logYok "şimdiki dakikaya kurulan kural hemen uyutmaz" "Uyku geri sayımı"
kapat
SAAT=$(( $(date +%H | sed 's/^0//') * 60 + $(date +%M | sed 's/^0//') ))
yeni "{\"kurallar\":[$(kural $K1 uyut $SAAT 0 false)],\"uygulamalar\":[{\"bundle\":\"com.apple.finder\",\"ad\":\"Finder\"}]}"; ac UY_GERI=8
logVar "engel varken bekler" "bekliyor: Finder"
komut "uyanik://kapat"
logVar "kapatınca geri sayım" "Uyku geri sayımı"
komut "uyanik://_test?olay=surdur"
logVar "sürdür otomatiği geri getirir" "Otomatik uyanıklık sürdürüldü"
logVar "geri sayımda çıkan engel uykuyu bekletir" "Uyku beklemeye alındı"
bekle "sürdürünce yeniden uyanık" "$(iddia)" "PreventUserIdleDisplaySleep"
logYok "beklerken uyumaz" "pmset sleepnow"
komut "uyanik://kapat"
sleep 8
logVar "engel kalkınca yine uyur" "pmset sleepnow"
kapat

echo "9) Kayıt güvenliği"
yeni '{bozuk json'; ac
ls "$D"/durum.bozuk-*.json >/dev/null 2>&1 && iyi "bozuk kayıt kenara alındı" || kotu "bozuk kayıt kayboldu"
kapat
yeni '{"kurallar":[{"tur":"uyanik"}],"pilEsik":35}'; ac
ls "$D"/durum.bozuk-*.json >/dev/null 2>&1 && iyi "okunamayan kural kenara alındı" || kotu "okunamayan kural sessizce silindi"
kapat
KURALLI="{\"kurallar\":[$(kural $K1 uyanik 0 0 true)],\"pilEsik\":35}"
yeni "$KURALLI"; ac
komut "uyanik://kapat"
sleep 21
grep -q '"pilEsik" : 35' "$D/durum.json" && grep -q "$K1" "$D/durum.json" && iyi "kurallar ve ayarlar korunur" || kotu "kayıt kayboldu"
kapat

echo "10) Başka uygulamaların engeli"
yeni; ac
caffeinate -i -t 20 & CAF=$!
sleep 1
komut "uyanik://_test?olay=engel"
kill $CAF 2>/dev/null
logVar "caffeinate engelleyen olarak görünür" "ENGEL:.*caffeinate"
logYok "macOS'un kendi kaydı listelenmez" "ENGEL:.*powerd"
logYok "süreç adları çözülür" "ENGEL:.*Süreç"
kapat

echo "11) Pencereler"
yeni; ac
komut "uyanik://_test?olay=pencere"
logVar "menü çubuğu penceresi açılır" "PENCERE: acik=true 380x600 simge=true"
kapat
yeni; ac UY_GERI=5
komut "uyanik://_test?olay=uykuiste"
logVar "uyku penceresi görünür" "PANEL: gorunur=true"
grep PANEL "$D/olaylar.log" | head -1
kapat

echo "12) Kaynak kullanımı"
yeni; ac
sleep 12
CPU=$(ps -o %cpu= -p $PID | tr -d ' ')
RSS=$(ps -o rss= -p $PID | tr -d ' ')
echo "bilgi: işlemci %$CPU, bellek $((RSS / 1024)) MB"
(( ${CPU%.*} < 3 )) && iyi "boşta hafif" || kotu "boşta işlemci yüksek: %$CPU"
bekle "boşta Mac'i uyanık tutmaz" "$(iddia)" ""
kapat

echo "14) 27 Kasım düzeltmeleri"
anlik() { cat "$D/anlik" 2>/dev/null; }
SAAT=$(( $(date +%H | sed 's/^0//') * 60 + $(date +%M | sed 's/^0//') ))
yeni "{\"sarjda\":true,\"kurallar\":[$(kural $K1 uyut $SAAT 0 false)]}"; ac UY_SARJ=1
logVar "şarjdayken de uyku vakti geri sayım başlatır" "Uyku geri sayımı: Program"
logVar "şarjdayken uyku vakti uyutur" "pmset sleepnow"
kapat
SAAT=$(( $(date +%H | sed 's/^0//') * 60 + $(date +%M | sed 's/^0//') ))
yeni "{\"kurallar\":[$(kural $K1 uyut $SAAT 0 false)]}"; print Safari > "$D/dis_engel"; ac UY_GERI=3
logVar "film/görüşme varken uyku bekler" "bekliyor: Safari ekranı açık tutuyor"
sleep 2
logYok "film sürerken uyumaz" "pmset sleepnow"
rm -f "$D/dis_engel"
logVar "film bitince uyur" "pmset sleepnow"
kapat
yeni; print Safari > "$D/dis_engel"; ac
komut "uyanik://ac?sn=1&sonra=uyut"
logVar "bitince uyut film açıkken de uyutur" "pmset sleepnow"
kapat
yeni '{"sarjda":true}'; ac UY_SARJ=1
komut "uyanik://ac?dk=15"
sleep 1
grep -q "bitis=yok" "$D/anlik" && iyi "süresiz neden varken sayaç gösterilmez" || kotu "sayaç yanıltıyor: $(anlik)"
kapat
yeni; ac
komut "uyanik://ac?dk=15"
sleep 1
grep -qE "bitis=(89[0-9]|900)" "$D/anlik" && iyi "yalnız süreliyken sayaç var" || kotu "sayaç yok: $(anlik)"
kapat
yeni; ac UY_GERI=5
komut "uyanik://_test?olay=uykuiste"
logVar "geri sayım başladı" "Uyku geri sayımı"
komut "uyanik://_test?olay=ertele15"
sleep 1
grep -q "ertelenen=Program 23:30" "$D/anlik" && iyi "ertelenen uyku görünür" || kotu "ertelenen görünmüyor: $(anlik)"
komut "uyanik://_test?olay=ertelemeiptal"
logVar "ertelenen uyku iptal edilir" "Ertelenen uyku iptal"
grep -q "ertelenen= " "$D/anlik" && iyi "iptal sonrası ertelenen yok" || kotu "ertelenen kaldı: $(anlik)"
kapat
SAAT=$(( $(date +%H | sed 's/^0//') * 60 + $(date +%M | sed 's/^0//') ))
yeni "{\"kurallar\":[$(kural $K1 uyut $SAAT 0 false)],\"uygulamalar\":[{\"bundle\":\"com.apple.finder\",\"ad\":\"Finder\"}]}"; ac
logVar "engel varken bekler" "bekliyor: Finder"
komut "uyanik://_test?olay=bekleyeniptal"
logVar "bekleyen uyku iptal edilir" "Bekleyen uyku iptal"
komut "uyanik://kapat"
sleep 3
logYok "iptal edilen uyku engel kalkınca gelmez" "pmset sleepnow"
kapat
# Tek çekirdeği dolduran iş: eski ortalama ölçüm 10 çekirdekte bunu %10 görüp kaçırıyordu
yeni '{"cpuIzle":true,"surecEsik":60,"bosBekleme":60}'; ac
yes > /dev/null & YES=$!
sleep 12
bekle "tek çekirdeklik iş işlemci tetikleyicisini açar" "$(iddia)" "PreventUserIdleDisplaySleep"
grep -q "cpu=yes" "$D/anlik" && iyi "en yoğun süreç adıyla bulunur" || kotu "en yoğun süreç: $(anlik)"
kill $YES 2>/dev/null; wait $YES 2>/dev/null
kapat
if pgrep -fq "/Applications/Uyanık.app/Contents/MacOS/uyanik"; then
  "$BIN" >/dev/null 2>&1 & IKINCI=$!
  sleep 3
  if kill -0 $IKINCI 2>/dev/null; then kill -9 $IKINCI; kotu "ikinci kopya açık kaldı"; else iyi "ikinci kopya kendini kapatır"; fi
else
  echo "bilgi: kurulu Uyanık çalışmıyor, ikinci kopya sınaması atlandı"
fi

echo "15) Hata düzeltmeleri"
yeni; ac
komut "uyanik://ac?dk=inf"
komut "uyanik://ac?dk=abc"
komut "uyanik://ac?saat=99:99"
kill -0 $PID 2>/dev/null && iyi "geçersiz URL'ler uygulamayı çökertmez" || kotu "geçersiz URL ile çöktü"
bekle "geçersiz URL'ler uyanık tutmaz" "$(iddia)" ""
kapat
yeni '{"sarjda":true}'; ac UY_SARJ=1
sleep 2
komut "uyanik://kapat"
bekle "şarjda bastırıldı" "$(iddia)" ""
komut "uyanik://ac?sn=2"
sleep 3.5
bekle "süreli oturum bitince bastırılan şarjda geri gelmez" "$(iddia)" ""
kapat
yeni; print Safari > "$D/dis_engel"; ac UY_GERI=2
komut "uyanik://ac?sn=1&sonra=uyut"
logVar "geri sayım başladı" "Uyku geri sayımı"
komut "uyanik://_test?olay=ertele"
logVar "ertelendi" "ertelendi"
logVar "bitince uyut ertelemesi dış engele takılmadan uyutur" "pmset sleepnow"
kapat
yeni; ac
komut "uyanik://ac?sn=10&sonra=uyut"
komut "uyanik://ac?sn=2"
sleep 3.5
logVar "yeni oturum sona erdi" "Bitti: Süre doldu"
logYok "önceki oturumun uyut eylemini devralmaz" "Uyku geri sayımı"
kapat

if [[ -n "$SHOTS" ]]; then
  echo "13) Görüntüler"
  gun() { date -v-"$1"d +%Y-%m-%d; }
  BITIS=$(date -u -v+84M +%Y-%m-%dT%H:%M:%SZ)
  BAS=$(date -u -v-36M +%Y-%m-%dT%H:%M:%SZ)
  ORNEK="{\"kurallar\":[$(kural 11111111-1111-1111-1111-111111111111 uyanik 480 1020 true | sed 's/\[1,2,3,4,5,6,7\]/[1,2,3,4,5]/'),$(kural 22222222-2222-2222-2222-222222222222 uyut 1410 0 false),$(kural 33333333-3333-3333-3333-333333333333 uyanik 1320 120 false | sed 's/\[1,2,3,4,5,6,7\]/[5,6]/')],
  \"uygulamalar\":[{\"bundle\":\"com.apple.finder\",\"ad\":\"Finder\"},{\"bundle\":\"com.apple.Safari\",\"ad\":\"Safari\"}],
  \"gunluk\":{\"$(gun 0)\":11400,\"$(gun 1)\":27000,\"$(gun 2)\":18000,\"$(gun 3)\":0,\"$(gun 4)\":32400,\"$(gun 5)\":7200,\"$(gun 6)\":14400},
  \"sarjda\":true,\"agIzle\":true}"
  yeni "$ORNEK"
  UY_DIR="$D" UY_KURU=1 UY_SNAPSHOT="$SHOTS/bos" "$BIN"
  yeni "$ORNEK"
  UY_DIR="$D" UY_KURU=1 UY_KARANLIK=1 UY_SNAPSHOT="$SHOTS/bos" "$BIN"
  OTURUM="${ORNEK%\}},\"oturum\":{\"tur\":\"sureli\",\"baslangic\":\"$BAS\",\"bitis\":\"$BITIS\",\"ekran\":true,\"sonrasi\":\"hicbirSey\"}}"
  yeni "$OTURUM"
  UY_DIR="$D" UY_KURU=1 UY_SNAPSHOT="$SHOTS/aktif" "$BIN"
  yeni "$OTURUM"
  UY_DIR="$D" UY_KURU=1 UY_KARANLIK=1 UY_SNAPSHOT="$SHOTS/aktif" "$BIN"
  ls "$SHOTS"/bos "$SHOTS"/aktif
fi

[[ $HATA == 0 ]] && echo "HEPSİ GEÇTİ" || { echo "BAŞARISIZ"; exit 1; }
