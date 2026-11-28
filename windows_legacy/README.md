# BamBumPOS POS — Windows Legacy (Windows 7 SP1 / 8.1 x64)

Windows 7 ve 8.1 kasalarında çalışan, **ana uygulamayla aynı kaynaktan** üretilen
ayrı bir derleme. Ana uygulamanın (`pos-app/`) hiçbir dosyası değiştirilmez.

## Neden böyle

- Ana uygulama Flutter 3.47 ile derlenir. Flutter 3.22'den beri Windows 7/8
  desteklenmiyor; Windows 7'yi resmen destekleyen son sürüm **Flutter 3.19.6
  (Dart 3.3)**.
- Ekranları WPF/Qt ile baştan yazmak 35 000 satırlık uygulamanın ikinci bir
  kopyasını üretir: her yeni özellik iki kez yazılır, ekranlar zamanla ayrışır.
  Bunun yerine **aynı Dart kodu** Flutter 3.19'da derlenir. Ekranlar, menüler,
  kısayollar, iş akışları ve API çağrıları birebir aynıdır.
- Ana daldaki eski yöntem (Flutter 3.47 paketini `BBW7.dll` ile yamalamak) motoru
  Windows 7'nin bilmediği işlevlere bağlı bıraktığı için sahada sorun çıkarıyordu.
  Bu derleme motoru yamalamaz; Windows 7'yi destekleyen motoru kullanır.

## Klasör yapısı

```
windows_legacy/
  config/
    surum.yaml            legacy sürümü (temel = pos-app sürümü, paket = legacy düzeltme no)
    pubspec.legacy.yaml   3.19 ile çözülen, SABİTLENMİŞ paket sürümleri
  scripts/
    hazirla.py            pos-app → yapi/ kopyalar ve 3.19'a çevirir
    w7_denetim.py         paketteki EXE/DLL içe aktarma denetimi (Windows 7'de olmayan işlev/DLL)
    legacy-yayinla.sh     sunucu: GitHub Release → bambumpos.com/indir/pos-legacy/
  overlay/lib/            yalnız legacy'de olan Dart dosyaları
    bb_uyum.dart          3.19'da olmayan Flutter API'leri (aynı adla)
    bb_legacy.dart        sürüm, güncelleme kanalı, SHA-256 doğrulama
    main_legacy.dart      giriş noktası: açılış günlüğü + ana main()
    core/baslangic_log.dart
  paketler/               Windows 7'de karşılığı olmayan eklentilerin yerel yedekleri
  windows/                Flutter 3.19 Windows çalıştırıcısı (açılış günlüğü, çökme dökümü,
                          DLL ön denetimi, Windows 7 manifesti)
  installer/              Inno Setup 6.2.2 betiği, baslat.bat, OKU-BENI
  tests/                  dönüşüm testleri, Windows 7 sınama aracı ve kontrol listesi
  docs/                   özellik ve uyumluluk matrisi
  yapi/                   (git dışı) hazırlanan derleme kaynağı ve çıktılar
```

## Derleme

GitHub Actions: `.github/workflows/windows-legacy-build.yml`

| Tetikleyici | Ne olur |
|---|---|
| `windows_legacy/**` değişikliği (main / windows-legacy dalı) | analiz + test + Windows paketi (artifact) |
| Elle (Run workflow) | aynı; "sürüm uyarısı" ile pos-app sürüm farkında durmadan deneme |
| `pos-legacy-v<temel>.<paket>` etiketi | aynı + ayrı GitHub Release |

Çıktılar: `Windows-Legacy-x64-Setup.exe`, `Windows-Legacy-x64-Portable.zip`, her
birinin `.sha256` dosyası; tanı için derleme günlüğü, `w7-denetim.txt`,
`ci-baslangic.log`, bellek ölçümü.

Yerelde yalnız hazırlık (Flutter gerekmez):

```
python3 windows_legacy/scripts/hazirla.py
python3 -m unittest discover windows_legacy/tests
```

## Yeni ana sürümü legacy'ye almak

1. `config/surum.yaml` → `temel: <yeni pos-app sürümü>`, `paket: 1`.
2. Push → iş akışı `hazirla.py` ile çevirir; analiz geçmezse hata hangi dosyada,
   hangi 3.19 farkı olduğunu gösterir. Yeni bir API ise `bb_uyum.dart`'a, yeni bir
   sözdizimi ise `hazirla.py`'ye (testiyle) eklenir. **Ana koda dokunulmaz.**
3. Gerçek Windows 7'de `tests/WIN7-TEST.md` kontrol listesi.
4. Etiket `pos-legacy-v<temel>.1` → Release → sunucuda `legacy-yayinla.sh`.

`hazirla.py`'deki çapalı yamaların çapası ana kodda değişirse hazırlık **durur**
(sessizce eksik özellikli paket çıkmaz).

## Güncelleme kanalı

- Legacy uygulama yalnız `bambumpos.com/indir/pos-legacy/surum.json`'a bakar; ana
  `indir/pos/surum.json`'ı okumaz. Windows 7'ye Windows 10/11 paketi **gidemez**;
  Windows 10/11 kurulumlarının güncellemesi değişmez.
- Sürüm karşılaştırması 4 parçalıdır (`1.2.53.2` > `1.2.53.1`).
- İndirilen kurulum `<adres>.sha256` ile doğrulanır; tutmazsa silinir, çalıştırılmaz.
- Kurulum, çalışan uygulamayı kapatıp dosyaları değiştirir. Değiştirmeden önce
  mevcut sürümü `<kurulum klasörü>.onceki`'ye kopyalar; kurulum hata ya da iptalle
  yarıda kalırsa önceki sürümü geri yükler. Ayarlar ve oturum
  `%APPDATA%` / `%LOCALAPPDATA%` altındadır; kurulum ve kaldırma onlara dokunmaz.
