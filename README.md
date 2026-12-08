# Uyanık

macOS 14+ için menü çubuğunda çalışan, Mac'inizi ne zaman uyanık tutacağınıza ve ne zaman uyutacağınıza karar veren hafif Swift/SwiftUI uygulaması.

## Özellikler

- **Esnek oturumlar:** Süreli (`15 dk`–`8 sa`), belirli bir saate kadar, süresiz veya bir indirme, yoğun CPU işlemi ya da seçilen uygulama bitene kadar uyanık tutma; bitişte hiçbir şey yapmama, ekranı kapatma veya Mac'i uyutma seçenekleri.
- **Haftalık program:** Gün ve saat bazlı uyanık kalma aralıkları (gece yarısını aşan aralıklar dahil) ve geri sayımlı programlı uyku vakitleri. Uyku vaktinde süren bir iş, açık bir oturum veya ekranı açık tutan bir uygulama varsa uyku beklemeye alınır.
- **Otomatik tetikleyiciler:** Şarja takılıyken, harici ekran bağlıyken, ağ etkinliği veya işlemci yoğunluğu eşiği aşıldığında ya da belirlenen uygulamalar açıkken otomatik uyanık kalma.
- **Koruma kuralları:** Pil belirlenen eşiğin altına düştüğünde (pildeyken), Düşük Güç Modu açıldığında veya kritik sıcaklıkta oturumları ve kuralları otomatik durdurma.
- **Durum ve izleme:** Son 7 günün uyanık kalma istatistikleri, uykuyu engelleyen diğer süreçlerin listesi ve olay günlüğü.
- **Kısayol ve URL şeması:** `⌃⌥U` ile hızlı aç/kapat ve `uyanik://ac?dk=30&ekran=0&sonra=uyut`, `uyanik://ac?saat=23:30`, `uyanik://ac?is=ag`, `uyanik://kapat`, `uyanik://degistir` URL desteği.

## Kurulum ve Derleme

```zsh
# Derler, simgeyi üretir, imzalar ve /Applications/Uyanık.app konumuna kurar
./build.sh

# Yalnızca belirtilen konuma paketler (kurmaz)
./build.sh --no-install /tmp/Uyanik.app
```

## Sınama

```zsh
# Çekirdek mantık birim testleri
/Applications/Uyanık.app/Contents/MacOS/uyanik --selftest

# Geçici kayıt klasörü ve kuru pmset moduyla uçtan uca test paketi
./test.sh /Applications/Uyanık.app
```
