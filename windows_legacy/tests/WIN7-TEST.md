# Windows 7 SP1 test kontrol listesi

GitHub Actions'taki derleme Windows Server 2022'de yapılır; **Windows 7'de
çalıştığının kanıtı değildir**. Bir sürümü Windows 7 kasalara göndermeden önce
bu liste gerçek bir Windows 7 SP1 x64 bilgisayarda (ya da sanal makinede) doldurulur.

## 1. Otomatik sınama (10–60 dk)

Kurulum dosyası ve yanındaki `.sha256` aynı klasörde olmalı:

```
powershell -ExecutionPolicy Bypass -File win7-sinama.ps1 -Kurulum .\Windows-Legacy-x64-Setup.exe -Dakika 60 -Kaldir
```

Araç sistemi, güncellemeleri, SHA-256'yı, sessiz kurulumu, açılışı, dakika dakika
bellek / tutamak / CPU kullanımını, açılış günlüğünü ve kaldırmayı denetler. Rapor
masaüstüne yazılır. Bellek ve tutamak sayısı dakikalar içinde sürekli artıyorsa
bellek sızıntısı vardır.

Önerilen ortamlar:
- [ ] Windows 7 SP1 x64, güncellemeleri tam (KB2670838 kurulu)
- [ ] Windows 7 SP1 x64, KB2670838 YOK (yazılım çizimine düşmeli, açılmalı)
- [ ] Düşük donanım: Celeron/Atom, 2–4 GB RAM, mekanik disk
- [ ] Windows 8.1 x64
- [ ] Windows Embedded POSReady 7 x64 (varsa)

## 2. Elle sınanacaklar

Her satıra: tarih, bilgisayar, sonuç (Geçti / Kaldı + not).

| # | Adım | Sonuç |
|---|---|---|
| 1 | Kurulum sihirbazı açılıyor, Türkçe, kısayollar oluşuyor | |
| 2 | Önceki BamBumPOS kurulumunun üstüne kurulum: aynı klasör, ayarlar ve oturum duruyor | |
| 3 | İlk açılış: aktivasyon / işletme kodu | |
| 4 | PIN ile giriş, personel değiştirme, ekran kilidi | |
| 5 | Masalar → adisyon açma → ürün ekleme (porsiyon/seçenek, not) | |
| 6 | Aynı adisyon başka cihazda (Android/web) anında görünüyor; tersi de | |
| 7 | Kasa: nakit, kart, bölerek ödeme, indirim, ikram | |
| 8 | Ağ yazıcısından fiş ve mutfak fişi (ESC/POS), Türkçe karakterler | |
| 9 | USB yazıcıdan fiş (Windows yazıcı kuyruğu) | |
| 10 | Para çekmecesi açılıyor | |
| 11 | Yazıcı keşfi (IP tarama), yazıcı kaydetme, kapat-aç sonrası yeniden bağlanma | |
| 12 | EFT-POS cihazına tutar gönderme (varsa) | |
| 13 | Mutfak/nargile ekranı: yeni sipariş geliyor, sesli uyarı, hazır | |
| 14 | Gün sonu, kasa kapanışı, raporlar | |
| 15 | Ağ kablosunu çek → uygulama çökmez, uyarı verir; tak → kendiliğinden toparlanır | |
| 16 | 8 saat açık bırak (kasa günü): donma, yavaşlama yok | |
| 17 | 1024×768, 1366×768, 1920×1080 ekranlarda düzen taşmıyor | |
| 18 | %125 ve %150 DPI ölçekleme | |
| 19 | Dokunmatik ekranda dokunma, kaydırma, ekran klavyesi | |
| 20 | Güncelleme: legacy kanalında yeni sürüm → indir → doğrula → kur → yeniden aç | |
| 21 | Güncelleme sırasında kurulumu iptal et → önceki sürüm çalışmaya devam ediyor | |
| 22 | Kaldırma: program kalkıyor, ayarlar (`%APPDATA%\BamBumPOS`) duruyor | |

Sonuçlar `docs/OZELLIK-MATRISI.md`'deki "Windows 7" sütununa işlenir.
