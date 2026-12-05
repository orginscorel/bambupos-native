# BamBumPOS Connect — İnPOS m530 ÖKC mali iş köprüsü

Kasadaki Windows bilgisayarında arka planda çalışan **32 bit (x86)** yardımcı program.
Sunucudaki mali iş kuyruğunu (`fiscal_jobs`) yoklar, işi İnPOS .NET SDK ile m530
yazarkasada çalıştırır, sonucu (fiş no / Z no) **yalnız cihazdan kanıtlanınca** sunucuya bildirir.

```
Kasa "Öde" → sunucu fiscal_jobs (pending)
  → Connect GET /api/v1/fiscal/agent/jobs (claim)
  → EcrState → (Login) → StartSale → AddSaleItem× → EndSale / AddPayment×
  → kart: InposSaleWaitingForTransactionCompleted bitene kadar bekle
  → ana menü + ReceiptData(fiş) = beklenen toplam & ödenen  ⇒ KANIT
  → POST /api/v1/fiscal/agent/jobs/{id}/ack  {ok, result:{receipt_no, z_no, ...}}
Sunucu queryPayment → settle → adisyon kapanır
```

## Derleme

- .NET Framework 4.8, `PlatformTarget=x86`, `OutputType=WinExe` (konsol penceresi yok), çıktı `bambumpos-connect.exe`.
- **NuGet yok.** `System.Net.Http` + `System.Web.Extensions` (JavaScriptSerializer).
- **InposExt.Net.dll'e derleme anında referans YOK.** SDK çalışma anında exe dizininden
  `Assembly.LoadFrom` ile yüklenir; tüm tip/metot/alanlar adla (reflection) çözülür (`InposSdk.cs`).
  Bu sayede açık depodaki CI lisanslı üretici dosyalarına ihtiyaç duymaz.

```bat
msbuild connect\BamBumPosConnect\BamBumPosConnect.csproj /p:Configuration=Release /p:Platform=x86
:: çıktı: connect\BamBumPosConnect\bin\x86\Release\bambumpos-connect.exe (+ .exe.config)
```
GitHub Actions: `windows-latest` + `microsoft/setup-msbuild` yeterli.

## Çalışma anında exe'nin YANINDA olması gereken dosyalar

Ev sahibi uygulama bunları `%LOCALAPPDATA%\BamBumPOS\connect\` altına indirir
(`GET /api/v1/fiscal/agent/paket` + `/paket/dosya`). Connect kendisi hiçbir şey indirmez.

| Dosya | Neden |
|---|---|
| `InposExt.Net.dll` | .NET sarmalayıcı (reflection ile yüklenir) |
| `inposext.dll` | İnPOS yerel kitaplık (32 bit) |
| `libeay32.dll` | OpenSSL (inposext bağımlılığı) |
| `QtCore4.dll`, `QtNetwork4.dll` | Qt 4.8.7 VC++2010 (inposext bağımlılığı) |
| `QtGui4.dll`, `inposgmp3.exe` | yalnız **eşleme** aracı için (Connect kullanmaz) |

**Visual C++ yeniden dağıtılabilir paketleri (x86, hepsi):** 2010, 2012, 2013, 2015-2022.
Eksikse `inposext.dll` yüklenemez → `durum.json` içinde `sdk:false` ve
"İnPOS dosyaları eksik / 32 bit Visual C++ paketleri kurulu değil" mesajı; Connect yine de
heartbeat göndermeye devam eder (sunucu ajanı canlı ama cihazı kullanılamaz görür) ve
dakikada bir SDK'yı yeniden yüklemeyi dener (dosyalar sonradan inebilir).

## Komut satırı

```
bambumpos-connect.exe --server https://bambumpos.com --token <ajan jetonu> [--data-dir <dizin>]
    [--sdk-dir <dizin>]       SDK dosyaları dizini (varsayılan: exe dizini)
    [--serial <12 hane>]      cihaz sicil no (varsayılan: sunucudaki fiscal_terminals)
    [--port <n>]              eşleme portu (varsayılan: sunucu listen_port, yoksa 59000)
    [--listen-ip <ip>]        PC'nin dinlediği IP (varsayılan 0.0.0.0)
    [--app-no <n>]            GMP3 uygulama no (varsayılan: sunucu, yoksa 1 = test)
    [--card-wait <sn>]        kart bekleme süresi (varsayılan 120)
    [--poll <sn>]             iş yoklama aralığı (varsayılan 3)
    [--no-key-block]          cihaz tuşlarını kilitleme (ÖNERİLMEZ)
bambumpos-connect.exe --self-test [--sdk-dir <dizin>]   SDK öz sınaması (cihaz gerekmez), çıkış 0/1
bambumpos-connect.exe --stop                             çalışan örneği temiz kapat (tuş kilidi açılır)
bambumpos-connect.exe --version
```
- Varsayılan veri dizini: `%LOCALAPPDATA%\BamBumPOS\connect`.
- Tek örnek (adlandırılmış mutex). Kapatmak için `--stop` kullanın (process öldürmek de güvenlidir:
  defter sayesinde yarım iş açılışta "belirsiz" bildirilir, asla tekrar çalıştırılmaz).
- `--self-test` her tip/metot/alan için `OK` / `MISSING` yazar ve `InposExt.Version()` çağırarak yerel
  DLL + VC++ zincirini sınar; çıktı ayrıca `<data-dir>\self-test.txt`'ye yazılır.

## Veri dizini dosyaları

- `durum.json` — 3 sn'de bir; ev sahibi uygulama gösterir:
  `surum, zaman (ISO UTC), pid, sdk, sdk_surum, sdk_mesaj, bagli, ecr_state{kod,ad,aciklama},
  sale_state{kod,ad}, cihaz_seri, ip, port, ayar_kaynak, ayar_not, son_hata, son_hata_zaman,
  son_is{id,sonuc(basarili|basarisiz|belirsiz),mesaj,fis_no,z_no}, islenen_is, asama,
  tuslar_kilitli, kisimlar[{section_no,vat_rate,name,ham}], sunucu{son_heartbeat,hata,belirsiz_ack}`
- `connect.log` — ~5 MB'de döner (`connect.1..3.log`). Üreticinin `libinposext_*.txt` günlükleri
  20 MB'yi aşınca silinir/boşaltılır.
- `defter.json` — iş defteri (iş id + idempotency_key). Defterdeki iş **asla yeniden çalıştırılmaz**.
- `cihaz-ayar.json` — sunucudan gelen son cihaz ayarı (sunucuya ulaşılamazsa açılışta kullanılır).

## Bir kerelik GMP3 eşleme (Connect'ten önce, zorunlu)

1. PC'ye **sabit IP** verin (cihaz hep aynı ip:port'a bağlanır).
2. Cihazda: Servis (şifre test cihazında 4321) › 0.Diğer › 3.Harici Uygulamalar › 3.Uygulama Kapat (1 no).
3. PC'de `inposgmp3.exe`: IP seçin, port (öneri **59000**), uygulama olarak **bambumpos-connect.exe**'yi
   seçin, cihaz sicil no'su, uygulama no (test: 1; üretimde İnPOS'un verdiği no).
4. Cihazda: Servis › 0.Diğer › 3.Harici Uygulamalar › 1.Uygulama Eşle → uygulama no, PC IP, port.
5. Önce PC'de **Eşle**, sonra cihazda **Giriş**. Başarılıysa uygulamayı etkinleştirin.
6. İşletme panelinde İnPOS ayarına sicil no, port, uygulama no girin (sunucu heartbeat ile Connect'e iletir).
   `device_ip` bu PC'nin adresi değilse Connect `0.0.0.0` dinler (inposext PC'de sunucu rolündedir).

Exe yolu değişirse (ör. güncelleme başka dizine kurulursa) eşleme yenilenmelidir (uygulama hash'i).

## Davranış özeti

- **Bağlantı:** `Initialize(appNo, sicil, ip, port, 700)`; bağlantı hatasında ExtTest `reconnect()` gibi
  ≤10 deneme, sonra `Close()+Initialize()`; boştayken 30 sn'de bir `EcrSaleState(1000)` ile kontrol.
- **Tuş kilidi:** bağlanınca `BlockEcrKeys`; insan gereken durumlarda (Z gerekli, işyeri slibi, kart iptali,
  hata, yemek kartı seçimi) geçici `UnblockEcrKeys`; temiz kapanışta `UnblockEcrKeys` + `CloseAll`.
- **Kasiyer:** `InposEcrLogin` ise `Login()`. **Z gerekli ise otomatik Z ALINMAZ** → iş net Türkçe mesajla reddedilir.
- **Yarım satış:** ödemesiz ise `CancelSale`; ödemesi alınmışsa dokunulmaz, iş reddedilir.
- **Kalem:** birim kuruş, `multiplier = adet×1000`, kısım = işteki `section` → cihaz KDV haritası →
  (KDV bilinmiyorsa) 1; satır indirimi `discountAmount = brüt − satır toplamı`; ikram (0 TL) satır yazılmaz.
- **Ödeme:** tek ödeme `EndSale(tip)`; çoklu (`payload.payments`) ya da kuruluşlu ödeme `AddPayment` +
  ExtTest 0.19.2 `CheckPayment/CompareTotals/checkSaleEnd`. Desteklenen tipler: Nakit, Kart, Yemek kartı.
- **Başarı yalnız kanıtla:** ana menü/boşta + `ReceiptData(fiş)` toplam = beklenen, ödenen ≥ toplam, kalem sayısı.
- **Belirsiz** (bağlantı koptu, kart 120 sn'de bitmedi, kısmi ödeme, fiş verisi okunamadı):
  `ok=false, belirsiz=true` → sunucu `uncertain` (ödeme PENDING kalır). Connect 24 saat boyunca cihazdan
  kanıt arar; bulursa aynı işe `ok=true` gönderir. Sunucu `belirsiz_ack` bildirmiyorsa belirsiz ack hiç
  gönderilmez (iş `claimed` kalır → PENDING).
- **İptal (`cancel`):** hedef satış cihazda açıksa (fiş no eşleşmeli) `CancelSale` (kısmi kart ödemesi varsa
  cihaz kart okutup iade eder); hedef satış işine "iptal edildi" kesin sonucu da gönderilir.

## Saha test listesi (BENİ OKU'dan)

1. **Ethernet sökme:** satıştan önce, kalem eklerken, kart beklerken ve fiş basılırken kabloyu sökün/takın.
   Beklenen: önce/kalemde → iş reddi + açık satış iptali; ödeme sırasında/sonrasında → `belirsiz`,
   bağlantı dönünce kanıt bulunursa otomatik `ok`. Asla iki fiş, asla sahte başarı.
2. **Kısmi kart ödemesiyle iptal:** çoklu ödemede 1. kart ödemesi alındıktan sonra 2. ödemeyi reddettirin →
   `belirsiz` (kısmi). Kasadan iptal → cihaz kart okutup iade etmeli (`InposEcrSaleWithCardPaymentCanceled`),
   ardından ana menü; hedef satış "iptal edildi" olmalı.
3. **Art arda komutlar:** aynı anda birkaç ödeme/iptal gönderin; işler sırayla, birer birer işlenmeli.
4. Kart reddi, kart zaman aşımı (120 sn), kağıt bitmesi (fiş basımında), işyeri slibi (Giriş tuşu),
   cihaz Z istiyor, cihaz kasiyer girişinde, cihazda elle açılmış yarım satış.
5. Connect'i satış ortasında öldürüp yeniden açın → iş tekrar çalışmamalı, `belirsiz` bildirilmeli.
6. Testleri hem ExtTest.Net demo uygulamasında hem Connect'te yapın; her komuttan sonra cihaz ekranına bakın.
7. `--self-test` ile dosya/VC++ kurulumunu doğrulayın (cihaz gerekmez).
