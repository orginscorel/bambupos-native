import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:ota_update/ota_update.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/hareket.dart';
import '../app/tema.dart';
import '../core/api.dart';
import '../core/eski_windows.dart';
import 'ortak.dart';

/// UYGULAMA İÇİ GÜNCELLEME (mağaza dışı dağıtım).
///
/// Yeni sürüm bambumpos.com/indir/pos/surum.json'da ilan edilir (GitHub
/// sürümü yayımlanınca aynı dosya güncellenir). Uygulama açılışta, öne her
/// gelişte ve açık kaldıkça 20 dakikada bir bakar (kasalar gün boyu açık
/// kalıyor; eskiden 6 saatte bir ve yalnız açılışta bakıyordu — Android ve
/// masaüstüne güncelleme geç düşüyordu, 2026-10-27). Yeni sürüm varsa şerit çıkar:
///   • Android: APK uygulamanın içinde iner ve AYNI İMZAYLA mevcut kurulumun
///     üstüne kurulur — silip yeniden kurmak gerekmez, cihaz eşlemesi ve
///     oturum korunur.
///   • Windows / macOS: kurulum dosyası iner ve açılır (üzerine kurulur).
///   • iOS: indirme sayfası açılır.
///
/// MAĞAZA KURULUMU (App Store / Mac App Store): surum.json'a bakılmaz, mağaza
/// dışı indirme YOK (Apple 2.4.5 / 2.5.2). Bunun yerine /indir/pos/magaza.json
/// (sunucu, App Store Connect'te SATIŞTAKİ sürüm) okunur; yüklüden yenisi
/// satıştaysa "App Store'da yeni sürüm var" şeridi çıkar, Güncelle mağaza
/// sayfasını açar (2026-12-14: kullanıcılar mağaza güncellemesini fark etmiyordu).
/// TestFlight kurulumunda şerit çıkmaz (TestFlight kendisi bildirir).
///
/// iOS mağaza kurulumu önce Apple'a doğrudan sorar (itunes.apple.com/lookup,
/// cron'la dolan magaza.json gecikebiliyordu); ulaşılamazsa magaza.json'a düşer.
/// macOS'ta lookup Mac kaydını vermiyor (iOS kaydı döner) → magaza.json.
///
/// GOOGLE PLAY DERLEMESİ (`--dart-define=MAGAZA=play`, .aab): surum.json'a
/// bakılmaz, APK indirme YOK (Play "Device and Network Abuse"). Play'in kendi
/// uygulama içi güncelleme API'si (in_app_update) sorulur; güncelleme varsa
/// şerit + pencere çıkar, "Şimdi güncelle" Play akışını başlatır (esnek; olmazsa
/// anında; o da olmazsa Play mağaza sayfası). Siteden kurulan APK bu bayrak
/// olmadan derlenir, davranışı değişmez.
///
/// YENİ SÜRÜM PENCERESİ (2026-12-21): şerit gözden kaçıyordu. Açılış bitip ilk
/// gerçek ekran (PIN / kabuk) gelince güncelleme bulunursa ortada bir pencere
/// çıkar — uygulama oturumu başına, bulunan sürüm başına BİR KEZ. Şerit kalır.
class GuncellemeSeridi extends StatefulWidget {
  const GuncellemeSeridi({super.key});

  /// Testler: bakış/pencere durumunu sıfırla (statik, oturum başına tutulur).
  @visibleForTesting
  static void testSifirla() => _GuncellemeSeridiState.testSifirla();

  /// a, b'den yeni mi (ilk üç sayı; "+derleme" ve 4. hane yok sayılır).
  @visibleForTesting
  static bool dahaYeni(String a, String b) => _GuncellemeSeridiState.dahaYeni(a, b);

  @override
  State<GuncellemeSeridi> createState() => _GuncellemeSeridiState();
}

class _GuncellemeSeridiState extends State<GuncellemeSeridi> with WidgetsBindingObserver {
  /// Google Play derlemesi mi (derleme anı bayrağı)?
  static const bool playMagaza = String.fromEnvironment('MAGAZA') == 'play';

  static ({String surum, String adres, String? notlar, _Kaynak kaynak})? _bulunan;
  static DateTime? _sonBakis;

  /// Bu uygulama oturumunda penceresi gösterilmiş sürüm (yalnız bir kez).
  static String? _pencereGosterilen;

  static void testSifirla() {
    _bulunan = null;
    _sonBakis = null;
    _pencereGosterilen = null;
  }

  bool _gizli = false;
  double? _ilerleme;
  String? _mesaj;
  StreamSubscription<OtaEvent>? _ota;
  Timer? _saat;

  @override
  void initState() {
    super.initState();
    if (playMagaza && !Platform.isAndroid) return;
    WidgetsBinding.instance.addObserver(this);
    _saat = Timer.periodic(const Duration(minutes: 20), (_) => _bak());
    _bak();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _bak();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saat?.cancel();
    _ota?.cancel();
    super.dispose();
  }

  static String get _platform => switch (defaultTargetPlatform) {
        TargetPlatform.android => 'android',
        TargetPlatform.iOS => 'ios',
        // Windows 7 / 8.1: ayrı paket (uyumluluk katmanlı).
        TargetPlatform.windows => eskiWindows ? 'windows7' : 'windows',
        TargetPlatform.macOS => 'macos',
        _ => 'diger',
      };

  /// Uygulama Apple mağazasından mı kuruldu?
  ///   • iOS: siteden (Ad Hoc) kurulumda paket içinde embedded.mobileprovision
  ///     bulunur; TestFlight / App Store kurulumunda Apple bu dosyayı kaldırır.
  ///   • macOS: Mac App Store kurulumunda Contents/_MASReceipt/receipt bulunur;
  ///     DMG ile kurulan uygulamada yoktur.
  static final bool magazaKurulumu = _magazaKurulumuMu();

  static bool _magazaKurulumuMu() {
    try {
      final exe = File(Platform.resolvedExecutable);
      if (Platform.isIOS) return !File('${exe.parent.path}/embedded.mobileprovision').existsSync();
      if (Platform.isMacOS) return File('${exe.parent.parent.path}/_MASReceipt/receipt').existsSync();
    } catch (_) {}
    return false;
  }

  /// TestFlight kurulumu (iOS: sandboxReceipt; macOS: TestFlight makbuzu yok → ayırt edilemez, sorun değil).
  static final bool testFlight = _testFlightMi();

  static bool _testFlightMi() {
    try {
      if (!Platform.isIOS) return false;
      final exe = File(Platform.resolvedExecutable);
      return File('${exe.parent.path}/StoreKit/sandboxReceipt').existsSync();
    } catch (_) {}
    return false;
  }

  bool get _magaza => _bulunan?.kaynak == _Kaynak.apple;

  /// Bulunanı kaydet; şeridi çiz ve (ilk kez) pencereyi aç.
  void _bulundu(String surum, String adres, String? notlar, _Kaynak kaynak) {
    if (!mounted) return;
    setState(() => _bulunan = (surum: surum, adres: adres, notlar: (notlar ?? '').trim().isEmpty ? null : notlar!.trim(), kaynak: kaynak));
    _pencereyiPlanla();
  }

  /// App Store (iOS): Apple'ın arama ucundan satıştaki sürüm. null → ulaşılamadı.
  static Future<({String surum, String adres, String? notlar})?> _appleSor() async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final u = Uri.https('itunes.apple.com', '/lookup', {
        'bundleId': 'com.bambumpos.pos',
        'country': 'tr',
        't': '${DateTime.now().millisecondsSinceEpoch ~/ 60000}',
      });
      final y = await (await c.getUrl(u)).close().timeout(const Duration(seconds: 12));
      if (y.statusCode != 200) return null;
      final j = jsonDecode(await y.transform(utf8.decoder).join());
      final r = (j is Map && j['results'] is List && (j['results'] as List).isNotEmpty) ? (j['results'] as List).first : null;
      if (r is! Map) return null;
      final surum = r['version']?.toString() ?? '';
      final adres = r['trackViewUrl']?.toString() ?? '';
      if (surum.isEmpty || adres.isEmpty) return null;
      return (surum: surum, adres: adres, notlar: r['releaseNotes']?.toString());
    } catch (_) {
      return null;
    } finally {
      c.close(force: true);
    }
  }

  Future<void> _magazaBak() async {
    if (testFlight) return;
    if (Platform.isIOS) {
      final a = await _appleSor();
      if (a != null) {
        if (mounted && dahaYeni(a.surum, context.durum.surum)) _bulundu(a.surum, a.adres, a.notlar, _Kaynak.apple);
        return;
      }
    }
    if (!mounted) return;
    try {
      final r = await context.api.get('/indir/pos/magaza.json', sorgu: {'t': DateTime.now().millisecondsSinceEpoch ~/ 60000});
      if (r is! Map) return;
      final p = Platform.isIOS ? 'ios' : 'macos';
      final yeni = r[p]?.toString() ?? '';
      final adres = r['${p}_adres']?.toString() ?? '';
      if (!mounted || yeni.isEmpty || adres.isEmpty) return;
      if (dahaYeni(yeni, context.durum.surum)) _bulundu(yeni, adres, null, _Kaynak.apple);
    } on ApiHata {
      // Dosyaya ulaşılamazsa sessiz geç.
    }
  }

  static const _playAdres = 'https://play.google.com/store/apps/details?id=com.bambumpos.pos';

  /// Google Play derlemesi: Play'in uygulama içi güncelleme API'si.
  Future<void> _playBak() async {
    try {
      final i = await InAppUpdate.checkForUpdate();
      if (i.updateAvailability != UpdateAvailability.updateAvailable) return;
      final kod = i.availableVersionCode;
      _bulundu(kod != null ? 'derleme $kod' : '', _playAdres, null, _Kaynak.play);
    } catch (_) {
      // Play'den kurulmamış / Play Hizmetleri yok → sessiz geç.
    }
  }

  Future<void> _bak() async {
    if (_sonBakis != null && DateTime.now().difference(_sonBakis!) < const Duration(minutes: 15)) {
      // Yeni ekran (PIN → kabuk) önceki bakışın bulduğunu gösterir; pencere henüz çıkmadıysa çıksın.
      if (_bulunan != null) _pencereyiPlanla();
      return;
    }
    if (playMagaza) {
      if (!Platform.isAndroid) return;
      _sonBakis = DateTime.now();
      return _playBak();
    }
    if (magazaKurulumu) {
      _sonBakis = DateTime.now();
      return _magazaBak();
    }
    if (_sonBakis != null && DateTime.now().difference(_sonBakis!) < const Duration(minutes: 15)) return;
    _sonBakis = DateTime.now();
    try {
      final r = await context.api.get('/indir/pos/surum.json', sorgu: {'t': DateTime.now().millisecondsSinceEpoch ~/ 60000});
      if (r is! Map) return;
      final yeni = r['surum']?.toString() ?? '';
      final adres = (r['indir'] is Map ? (r['indir'] as Map)[_platform] : null)?.toString();
      if (!mounted || adres == null || adres.isEmpty) return;
      if (dahaYeni(yeni, context.durum.surum)) _bulundu(yeni, adres, r['notlar']?.toString(), _Kaynak.dogrudan);
    } on ApiHata {
      // Sürüm dosyasına ulaşılamazsa sessiz geç.
    }
  }

  @visibleForTesting
  static bool dahaYeni(String a, String b) {
    List<int> p(String s) => s.split(RegExp(r'[.+-]')).take(3).map((e) => int.tryParse(e) ?? 0).toList();
    final x = p(a), y = p(b);
    for (var i = 0; i < 3; i++) {
      final xi = i < x.length ? x[i] : 0, yi = i < y.length ? y[i] : 0;
      if (xi != yi) return xi > yi;
    }
    return false;
  }

  bool _planli = false;

  /// Pencere: ilk kare çizildikten ve ekran geçişi oturduktan sonra; üstte başka
  /// pencere varsa biraz bekleyip yeniden dener.
  void _pencereyiPlanla([int deneme = 0]) {
    final b = _bulunan;
    if (b == null || _pencereGosterilen == b.surum || _planli || deneme > 20) return;
    _planli = true;
    Future<void>.delayed(Duration(milliseconds: deneme == 0 ? 700 : 3000), () {
      _planli = false;
      if (!mounted || _bulunan == null || _pencereGosterilen == _bulunan!.surum || _ilerleme != null) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) return _pencereyiPlanla(deneme + 1);
      _pencereGosterilen = _bulunan!.surum;
      _pencereAc();
    });
  }

  Future<void> _pencereAc() async {
    final b = _bulunan!;
    final simdi = await pencereAc<bool>(
      context: context,
      builder: (_) => GuncellemePenceresi(
        yeni: b.surum,
        yerel: context.durum.surum,
        notlar: b.notlar,
        kaynak: switch (b.kaynak) {
          _Kaynak.apple => Platform.isMacOS ? 'Mac App Store' : 'App Store',
          _Kaynak.play => 'Google Play',
          _Kaynak.dogrudan => null,
        },
      ),
    );
    if (simdi == true && mounted) await _guncelle();
  }

  Future<void> _guncelle() async {
    final b = _bulunan!;
    if (b.kaynak == _Kaynak.play) return _play();
    if (_magaza) {
      // Mağaza sayfası (iOS: App Store, macOS: Mac App Store); indirme yok.
      await launchUrl(Uri.parse(b.adres), mode: LaunchMode.externalApplication);
      return;
    }
    if (Platform.isAndroid) return _android(b.adres, b.surum);
    if (Platform.isWindows || Platform.isMacOS) return _masaustu(b.adres);
    await launchUrl(Uri.parse(b.adres), mode: LaunchMode.externalApplication);
  }

  /// Play uygulama içi güncelleme: esnek (arka planda iner, bitince kurulup
  /// yeniden açılır) → izin yoksa anında (tam ekran Play akışı) → hata olursa
  /// Play mağaza sayfası.
  Future<void> _play() async {
    try {
      final i = await InAppUpdate.checkForUpdate();
      if (i.updateAvailability == UpdateAvailability.updateAvailable && i.flexibleUpdateAllowed) {
        if (mounted) setState(() => _mesaj = 'Google Play güncellemeyi indiriyor…');
        final r = await InAppUpdate.startFlexibleUpdate();
        if (r == AppUpdateResult.success) {
          if (mounted) setState(() => _mesaj = 'Güncelleme kuruluyor — uygulama yeniden açılacak');
          await InAppUpdate.completeFlexibleUpdate();
          return;
        }
        if (mounted) setState(() => _mesaj = null);
        if (r == AppUpdateResult.userDeniedUpdate) return;
      } else if (i.updateAvailability == UpdateAvailability.updateAvailable && i.immediateUpdateAllowed) {
        final r = await InAppUpdate.performImmediateUpdate();
        if (r != AppUpdateResult.inAppUpdateFailed) return;
      }
    } catch (_) {
      if (mounted) setState(() => _mesaj = null);
    }
    // Akış başlamadı → Play mağaza sayfası (önce Play uygulaması, olmazsa tarayıcı).
    try {
      if (await launchUrl(Uri.parse('market://details?id=com.bambumpos.pos'), mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    await launchUrl(Uri.parse(_playAdres), mode: LaunchMode.externalApplication);
  }

  void _android(String adres, String surum) {
    setState(() {
      _ilerleme = 0;
      _mesaj = 'İndiriliyor…';
    });
    _ota?.cancel();
    _ota = OtaUpdate().execute(adres, destinationFilename: 'BamBumPOS-$surum.apk').listen(
      (e) {
        if (!mounted) return;
        setState(() {
          switch (e.status) {
            case OtaStatus.DOWNLOADING:
              _ilerleme = (double.tryParse(e.value ?? '') ?? 0) / 100;
              _mesaj = 'İndiriliyor… %${e.value ?? 0}';
            case OtaStatus.INSTALLING:
            case OtaStatus.INSTALLATION_DONE:
              _ilerleme = 1;
              _mesaj = 'Kurulum ekranı açılıyor — “Güncelle”ye dokunun';
            case OtaStatus.INSTALLATION_ERROR:
            case OtaStatus.DOWNLOAD_ERROR:
            case OtaStatus.CHECKSUM_ERROR:
            case OtaStatus.INTERNAL_ERROR:
              _ilerleme = null;
              _mesaj = 'Güncelleme tamamlanamadı (${e.value ?? e.status.name}). Tekrar deneyin.';
            case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
              _ilerleme = null;
              _mesaj = 'Bu uygulamaya “bilinmeyen uygulamaları yükleme” izni verin, sonra tekrar deneyin.';
            case OtaStatus.ALREADY_RUNNING_ERROR:
              _mesaj = 'Güncelleme zaten sürüyor…';
            case OtaStatus.CANCELED:
              _ilerleme = null;
              _mesaj = 'Güncelleme iptal edildi.';
          }
        });
      },
      onError: (Object e) {
        if (mounted) {
          setState(() {
            _ilerleme = null;
            _mesaj = 'Güncelleme tamamlanamadı: $e';
          });
        }
      },
    );
  }

  /// MAC KENDİ KENDİNE GÜNCELLEME (2026-10-27 işletme talebi: "her güncellemede
  /// Applications'a tekrar sürüklemek zorunda kalıyoruz").
  /// DMG arka planda bağlanır, içindeki .app bulunur; küçük bir betik bu uygulama
  /// kapanınca eski .app'i yenisiyle değiştirir (başarısızsa eskisini geri koyar),
  /// karantina işaretini temizler, DMG'yi ayırır ve uygulamayı yeniden açar.
  /// Uygulama klasörüne yazma izni yoksa macOS bir kez yönetici parolası sorar.
  Future<void> _macKendiniGuncelle(File dmg) async {
    final exe = File(Platform.resolvedExecutable); // …/BamBumPOS.app/Contents/MacOS/BamBumPOS
    final app = exe.parent.parent.parent.path;
    if (!app.endsWith('.app')) throw 'uygulama yolu bulunamadı';
    final gecici = await Directory.systemTemp.createTemp('bbp-guncelle');
    final mnt = '${gecici.path}/mnt';
    final bagla = await Process.run('hdiutil', ['attach', '-nobrowse', '-noautoopen', '-noverify', '-mountpoint', mnt, dmg.path]);
    if (bagla.exitCode != 0) throw 'DMG bağlanamadı';
    final yeni = Directory(mnt)
        .listSync(followLinks: false)
        .whereType<Directory>()
        .firstWhere((d) => d.path.endsWith('.app'), orElse: () => throw 'DMG içinde uygulama yok');
    String q(String v) => "'${v.replaceAll("'", "'\\''")}'";
    final betik = File('${gecici.path}/kur.sh');
    await betik.writeAsString([
      '#!/bin/bash',
      '# BamBumPOS Mac güncelleyici — uygulama kapanınca çalışır.',
      'APP=${q(app)}; YENI=${q(yeni.path)}; MNT=${q(mnt)}; GECICI=${q(gecici.path)}',
      'while kill -0 $pid 2>/dev/null; do sleep 0.3; done',
      r'rm -rf "$APP.eski"',
      r'if mv "$APP" "$APP.eski" && ditto "$YENI" "$APP"; then',
      r'  rm -rf "$APP.eski"',
      'else',
      r'  rm -rf "$APP"; mv "$APP.eski" "$APP"',
      'fi',
      r'xattr -dr com.apple.quarantine "$APP" 2>/dev/null',
      r'hdiutil detach "$MNT" -quiet -force',
      r'open "$APP"',
      r'rm -rf "$GECICI"',
      '',
    ].join('\n'));
    final yazilabilir = (await Process.run('test', ['-w', File(app).parent.path])).exitCode == 0 &&
        (await Process.run('test', ['-w', app])).exitCode == 0;
    if (mounted) setState(() => _mesaj = 'Güncelleme kuruluyor — uygulama birkaç saniye içinde yeniden açılacak');
    if (yazilabilir) {
      await Process.start('/bin/bash', [betik.path], mode: ProcessStartMode.detached);
    } else {
      await Process.start(
        'osascript',
        ['-e', 'do shell script "/bin/bash ${betik.path}" with administrator privileges with prompt "BamBumPOS güncellemesi kurulacak."'],
        mode: ProcessStartMode.detached,
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 900));
    exit(0);
  }

  Future<void> _masaustu(String adres) async {
    setState(() {
      _ilerleme = 0;
      _mesaj = 'İndiriliyor…';
    });
    try {
      // macOS'ta ~/Library/Caches/<paket> klasörü ilk kurulumda YOK olabiliyor
      // (PathNotFoundException) → önce oluştur; olmazsa İndirilenler'e düş.
      var dizin = await getTemporaryDirectory();
      try {
        await dizin.create(recursive: true);
      } catch (_) {
        dizin = (await getDownloadsDirectory()) ?? dizin;
      }
      final dosya = File('${dizin.path}${Platform.pathSeparator}${Uri.parse(adres).pathSegments.last}');
      final istemci = HttpClient();
      final yanit = await (await istemci.getUrl(Uri.parse(adres))).close();
      if (yanit.statusCode != 200) throw 'HTTP ${yanit.statusCode}';
      final toplam = yanit.contentLength;
      var inen = 0;
      final yaz = dosya.openWrite();
      await for (final parca in yanit) {
        yaz.add(parca);
        inen += parca.length;
        if (toplam > 0 && mounted) {
          setState(() {
            _ilerleme = inen / toplam;
            _mesaj = 'İndiriliyor… %${(inen * 100 / toplam).round()}';
          });
        }
      }
      await yaz.close();
      istemci.close();
      if (!mounted) return;
      setState(() => _mesaj = 'Kurulum açılıyor — bitince uygulamayı yeniden başlatın');
      if (Platform.isWindows) {
        await Process.start(dosya.path, const [], mode: ProcessStartMode.detached);
      } else {
        // Mac: DMG'yi elle sürüklemek YOK — uygulama kendini değiştirip yeniden açılır.
        // Olmazsa (beklenmedik DMG yapısı vb.) eski yol: DMG açılır.
        try {
          await _macKendiniGuncelle(dosya);
        } catch (_) {
          if (mounted) setState(() => _mesaj = 'Kurulum açılıyor — BamBumPOS\'u Uygulamalar klasörüne sürükleyin');
          await Process.run('open', [dosya.path]);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _ilerleme = null;
          _mesaj = 'İndirilemedi: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = _bulunan;
    if (b == null || _gizli) return const SizedBox.shrink();
    return Material(
      color: Renk.markaAcik,
      child: Container(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.markaKenar))),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Icon(Icons.system_update_rounded, color: Renk.marka, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _mesaj ??
                    switch (b.kaynak) {
                      _Kaynak.apple => '${Platform.isIOS ? 'App Store' : 'Mac App Store'}\'da yeni sürüm var: ${b.surum} — güncellemek için dokunun',
                      _Kaynak.play => 'Google Play\'de yeni sürüm var — güncellemek için dokunun',
                      _Kaynak.dogrudan => 'Yeni sürüm hazır: ${b.surum}${b.notlar != null ? ' — ${b.notlar}' : ''}',
                    },
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
            if (_ilerleme == null)
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 34)),
                onPressed: _guncelle,
                child: const Text('Güncelle'),
              ),
            if (_ilerleme == null)
              IconButton(onPressed: () => setState(() => _gizli = true), icon: const Icon(Icons.close_rounded, size: 18)),
          ]),
          if (_ilerleme != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(value: _ilerleme, minHeight: 4, backgroundColor: Colors.white),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Güncellemenin kaynağı: Apple mağazası, Google Play ya da doğrudan (surum.json).
enum _Kaynak { apple, play, dogrudan }

/// "Yeni sürüm hazır" penceresi. `true` → Şimdi güncelle, `false`/null → Sonra.
class GuncellemePenceresi extends StatelessWidget {
  const GuncellemePenceresi({super.key, required this.yeni, required this.yerel, this.notlar, this.kaynak});

  /// Bulunan sürüm ("1.2.176"; Play'de "derleme 179" ya da boş).
  final String yeni;
  final String yerel;
  final String? notlar;

  /// Mağaza adı (App Store / Mac App Store / Google Play); doğrudan dağıtımda null.
  final String? kaynak;

  @override
  Widget build(BuildContext context) {
    final dar = MediaQuery.sizeOf(context).width < 420;
    final surumMetni = yeni.isEmpty ? null : (RegExp(r'^\d').hasMatch(yeni) ? 'v$yeni' : yeni);
    final notMetni = notlar?.trim();
    return Dialog(
      insetPadding: EdgeInsets.symmetric(horizontal: dar ? 16 : 40, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(color: Renk.markaAcik, shape: BoxShape.circle, border: Border.all(color: Renk.markaKenar)),
                child: Icon(Icons.system_update_rounded, color: Renk.marka, size: 32),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Yeni sürüm hazır',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Renk.yazi),
            ),
            const SizedBox(height: 10),
            Center(
              child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 6, children: [
                if (surumMetni != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Renk.marka, borderRadius: BorderRadius.circular(99)),
                    child: Text('BamBumPOS $surumMetni', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.durumUstu)),
                  ),
                Text('Bu cihazda v$yerel', style: TextStyle(fontSize: 13, color: Renk.ikinci)),
              ]),
            ),
            const SizedBox(height: 14),
            Text(
              kaynak != null
                  ? 'Yeni özellikler ve düzeltmeler $kaynak\'da sizi bekliyor. Güncellemek birkaç dakika sürer; verileriniz ve cihaz eşlemeniz korunur.'
                  : 'Yeni özellikler ve düzeltmeler hazır. Güncelleme bu cihaza iner ve mevcut kurulumun üstüne kurulur; verileriniz ve cihaz eşlemeniz korunur.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, height: 1.4, color: Renk.ikinci),
            ),
            if (notMetni != null && notMetni.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                constraints: const BoxConstraints(maxHeight: 160),
                decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.cizgi)),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Bu sürümde', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.soluk, letterSpacing: .3)),
                    const SizedBox(height: 4),
                    Text(notMetni, style: TextStyle(fontSize: 13.5, height: 1.4, color: Renk.yazi)),
                  ]),
                ),
              ),
            ],
            const SizedBox(height: 20),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Sonra'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                  onPressed: () => Navigator.pop(context, true),
                  icon: const Icon(Icons.download_rounded, size: 20),
                  label: const Text('Şimdi güncelle'),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
