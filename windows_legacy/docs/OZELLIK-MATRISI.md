# Özellik ve uyumluluk matrisi — Windows Legacy

Sütunlar:
- **Kod**: Legacy derlemede bu özelliğin kodu var mı (ana uygulamayla aynı Dart kodu = "aynı").
- **CI**: GitHub Actions'ta otomatik doğrulanan (analiz/test/derleme/Windows Server'da açılış).
- **Windows 7**: gerçek Windows 7 SP1'de sınandı mı. Sınanmayan hiçbir satır "çalışıyor" sayılmaz.

Windows 7 sütunu `tests/WIN7-TEST.md` doldurulunca güncellenir.

## Ekranlar ve iş akışları

Kaynak `pos-app/lib/ekranlar/` (37 dosya) değiştirilmeden derlenir; ekran düzeni,
menüler, düğmeler, geçişler, kısayollar ve yetki denetimleri ana uygulamayla aynıdır.

| Özellik | Kod | CI | Windows 7 |
|---|---|---|---|
| Açılış, cihaz aktivasyonu, telefonla giriş | aynı | analiz + test | sınanmadı |
| PIN ekranı, personel değiştirme, kilit | aynı | analiz + test | sınanmadı |
| Masalar, masa panosu, adisyon, ürün seçimi, porsiyon/seçenek | aynı (RadioGroup → uyumluluk katmanı) | analiz + test | sınanmadı |
| Kasa, ödeme, bölme, indirim, ikram, iade | aynı | analiz + test | sınanmadı |
| Kasa kapanışı, gün sonu, kasa hatırlatma | aynı | analiz + test | sınanmadı |
| Mutfak / barista / nargile (KDS), komi | aynı | analiz | sınanmadı |
| Self satış, teslimat, borçlar, giderler, görevler, mesailer, mesai QR | aynı | analiz | sınanmadı |
| Raporlar, geçmiş | aynı | analiz | sınanmadı |
| Ekran klavyesi (dokunmatik kasa) | aynı | analiz | sınanmadı |
| Açık / koyu tema, marka renkleri, Poppins yazı tipi | aynı | analiz | sınanmadı |
| Sayfa geçiş animasyonu | aynı görünüm; süre 240 ms yerine Flutter 3.19 varsayılanı (300 ms) | analiz | sınanmadı |

## Altyapı

| Özellik | Kod | CI | Windows 7 | Not |
|---|---|---|---|---|
| API (aynı uçlar, aynı oturum/çerez, aynı hesaplar) | aynı | test | sınanmadı | Backend değişmedi |
| HTTPS / TLS 1.2+ | aynı | — | sınanmadı | Dart'ın kendi TLS'i (BoringSSL) kullanılır; Windows 7'nin SChannel ayarı etkilemez. Kök sertifikalar uygulamayla gelir (`assets/kok-sertifikalar.pem`). Doğrulama KAPATILMADI. |
| Gerçek zamanlı akış (uzun sorgu / senkron merkezi) | aynı | test | sınanmadı | WebSocket kullanılmıyor; ana uygulamayla aynı mekanizma |
| Çevrimdışı önbellek, katalog deposu, kalıcı dosya | aynı | test | sınanmadı | |
| Bildirim baloncukları, bip, görev çubuğu yanıp sönmesi | aynı | — | sınanmadı | winmm / user32 (Windows 7'de var) |
| Sistem bildirimi (toast) | YOK | — | — | Windows 7'de WinRT toast yok. Ana uygulama da Windows 7'de göstermiyordu. |
| Otomatik güncelleme | ayrı kanal | — | sınanmadı | `/indir/pos-legacy/surum.json`, SHA-256 doğrulama, önceki sürüme dönüş (kurulum) |
| Açılış günlüğü, çökme dökümü, DLL ön denetimi | yalnız legacy | CI'da açılış günlüğü alınır | sınanmadı | `%LOCALAPPDATA%\BamBumPOS\logs` |
| Lisans / abonelik | aynı | — | sınanmadı | Sunucu tarafında; istemci aynı |

## Donanım

| Donanım | Ana uygulamada | Legacy | Windows 7 | Not |
|---|---|---|---|---|
| Ağ (Ethernet/Wi-Fi) termal yazıcı, ESC/POS, port 9100 | var | aynı | sınanmadı | TCP soket |
| Yazıcı keşfi (IP tarama, kimlik okuma, kayıt, yeniden bağlanma) | var | aynı | sınanmadı | |
| USB yazıcı (Windows yazıcı kuyruğu, ham ESC/POS) | var | aynı | sınanmadı | winspool.drv — Windows 7'de var |
| USB cihaz listesi | var | aynı | sınanmadı | setupapi.dll, advapi32 — Windows 7'de var |
| Mutfak yazıcısı, oto-fiş, yazdırma ajanı | var | aynı | sınanmadı | |
| Para çekmecesi | var (sunucu fişe ESC/POS çekmece komutu ekler) | aynı | sınanmadı | Uygulama gelen baytı yazıcıya iletir; ayrı Windows kodu yok |
| EFT-POS / ödeme terminali (ağ) | var | aynı | sınanmadı | `pos_cihaz.dart`, TCP. Üreticinin Windows 7 şartı cihaz yazılımına bağlıdır, uygulamaya değil. |
| Barkod okuyucu | POS uygulamasında ayrı barkod desteği yok (web hızlı satışta var) | aynı | — | Klavye kipindeki okuyucu, odaklı metin alanına yazar |
| Seri port (COM) yazıcı | yok | yok | — | Ana uygulamada da yok |
| Bluetooth | yok | yok | — | Ana uygulamada da yok |
| Müşteri ekranı | yok (Windows) | yok | — | Ana uygulamada Windows için yok |

## İşletim sistemi

| Sistem | Durum |
|---|---|
| Windows 7 SP1 x64 | Hedef. Gerçek cihazda sınanmadı. |
| Windows 7 SP1 x86 (32 bit) | **Desteklenemiyor.** Flutter'ın 32 bit Windows motoru hiç yayımlanmadı (3.19 dahil). 32 bit paket ancak uygulamanın başka bir teknolojiyle baştan yazılmasıyla mümkün. |
| Windows Embedded POSReady 7 / Standard 7 (x64) | Windows 7 SP1 çekirdeği; aynı paket çalışmalı. Sınanmadı. Bu sürümlerin çoğu 32 bit kurulu gelir → o durumda desteklenmez. |
| Windows 8.1 x64 | Flutter 3.19 resmen destekler. Sınanmadı. |
| Windows 10 / 11 | Çalışır, ama normal Windows paketi kullanılmalı (kurulum uyarır). |

Gerekli Windows güncellemeleri: SP1 (zorunlu), KB2670838 Platform Update (önerilir;
yoksa ekran çizimi yazılımla yapılır, yavaşlar). VC++ çalışma kütüphaneleri,
Universal CRT ve d3dcompiler_47 uygulama klasöründedir; ayrıca kurulmaz.
