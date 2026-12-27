import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    _Is.testSifirla();
    _bulunan = null;
    _sonBakis = null;
    _pencereGosterilen = null;
  }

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
      if (!mounted || _bulunan == null || _pencereGosterilen == _bulunan!.surum || _Is.ilerleme.value != null) return;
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
    // 2026-12-27: pencere PIN ekranından açılıp kullanıcı bu arada giriş
    // yaptıysa bu şerit kapanmış olur (mounted=false) — eskiden "Şimdi
    // güncelle" hiçbir şey yapmıyordu. Güncelleme artık şeritten bağımsız
    // (statik _Is) yürür; açık olan şerit ilerlemeyi gösterir.
    if (simdi == true) await _Is.baslat(b);
  }

  void _guncelle() {
    final b = _bulunan;
    if (b != null) _Is.baslat(b);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_Is.ilerleme, _Is.mesaj, _Is.yedek, _Is.gizli]),
      builder: (context, _) {
        final b = _bulunan;
        if (b == null || _Is.gizli.value) return const SizedBox.shrink();
        final ilerleme = _Is.ilerleme.value;
        final mesaj = _Is.mesaj.value;
        final yedek = _Is.yedek.value && ilerleme == null && b.kaynak == _Kaynak.dogrudan;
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
                    mesaj ??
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
                if (yedek)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 34)),
                      onPressed: () => _Is.tarayicidan(b.adres),
                      child: const Text('Tarayıcıdan indir'),
                    ),
                  ),
                if (ilerleme == null) ...[
                  const SizedBox(width: 6),
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 34)),
                    onPressed: _guncelle,
                    child: Text(mesaj != null ? 'Tekrar dene' : 'Güncelle'),
                  ),
                  IconButton(onPressed: () => _Is.gizli.value = true, icon: const Icon(Icons.close_rounded, size: 18)),
                ],
              ]),
              if (ilerleme != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(value: ilerleme > 0 ? ilerleme : null, minHeight: 4, backgroundColor: Colors.white),
                  ),
                ),
            ]),
          ),
        );
      },
    );
  }
}

/// GÜNCELLEME İŞİ (2026-12-27) — şerit örneğinden BAĞIMSIZ, uygulama başına tek.
///
/// Eskiden indirme/kurulum düğmeye basılan şeridin State'inde yürüyordu:
///   • Windows: PIN ekranındaki şeritten başlayıp giriş yapılınca şerit kapanıyor,
///     indirme bitince `if (!mounted) return` kurulumu HİÇ açmıyordu; pencereden
///     "Şimdi güncelle" de aynı nedenle tepkisiz kalıyordu.
///   • Android: kurulum ekranı açılınca ilerleme 1'de kalıp düğme bir daha
///     çıkmıyordu (kurulum iptal edilir / izin ekranına gidilirse takılı kalırdı);
///     "bilinmeyen uygulama" izni sorulmuyordu; eklenti takılınca "zaten sürüyor"
///     yazısında kalıyordu.
/// Şimdi: durum ValueNotifier'larda, açık olan her şerit dinler; hata/takılmada
/// "Tekrar dene" + "Tarayıcıdan indir" çıkar.
class _Is {
  static final ilerleme = ValueNotifier<double?>(null);
  static final mesaj = ValueNotifier<String?>(null);
  static final yedek = ValueNotifier<bool>(false);
  static final gizli = ValueNotifier<bool>(false);

  static const _kurulum = MethodChannel('bambumpos/kurulum');
  static StreamSubscription<OtaEvent>? _ota;
  static Timer? _bekci;
  static ({String surum, String adres, String? notlar, _Kaynak kaynak})? _izinBekleyen;
  static AppLifecycleListener? _dinleyici;

  static void testSifirla() {
    ilerleme.value = null;
    mesaj.value = null;
    yedek.value = false;
    gizli.value = false;
    _izinBekleyen = null;
  }

  static void _hata(String m) {
    _bekci?.cancel();
    ilerleme.value = null;
    mesaj.value = m;
    yedek.value = true;
  }

  static Future<void> baslat(({String surum, String adres, String? notlar, _Kaynak kaynak}) b) async {
    if (ilerleme.value != null) return; // sürüyor
    gizli.value = false;
    yedek.value = false;
    mesaj.value = null;
    try {
      if (b.kaynak == _Kaynak.play) return await _play();
      if (b.kaynak == _Kaynak.apple) {
        await launchUrl(Uri.parse(b.adres), mode: LaunchMode.externalApplication);
        return;
      }
      if (Platform.isAndroid) return await _android(b);
      if (Platform.isWindows || Platform.isMacOS) return await _masaustu(b.adres);
      await launchUrl(Uri.parse(b.adres), mode: LaunchMode.externalApplication);
    } catch (e) {
      _hata('Güncelleme başlatılamadı: $e');
    }
  }

  /// İndirme adresini tarayıcıda aç (her durumda çalışan yedek yol).
  static Future<void> tarayicidan(String adres) async {
    try {
      await launchUrl(Uri.parse(adres), mode: LaunchMode.externalApplication);
      mesaj.value = Platform.isAndroid
          ? 'Tarayıcıda iniyor — bitince bildirimdeki dosyaya dokunup “Güncelle”yi seçin'
          : 'Tarayıcıda iniyor — bitince dosyayı açıp kurun';
    } catch (_) {
      mesaj.value = 'Tarayıcı açılamadı. Adres: $adres';
    }
  }

  static const _playAdres = 'https://play.google.com/store/apps/details?id=com.bambumpos.pos';

  /// Play uygulama içi güncelleme: esnek (arka planda iner, bitince kurulup
  /// yeniden açılır) → izin yoksa anında (tam ekran Play akışı) → hata olursa
  /// Play mağaza sayfası.
  static Future<void> _play() async {
    try {
      final i = await InAppUpdate.checkForUpdate();
      if (i.updateAvailability == UpdateAvailability.updateAvailable && i.flexibleUpdateAllowed) {
        mesaj.value = 'Google Play güncellemeyi indiriyor…';
        final r = await InAppUpdate.startFlexibleUpdate();
        if (r == AppUpdateResult.success) {
          mesaj.value = 'Güncelleme kuruluyor — uygulama yeniden açılacak';
          await InAppUpdate.completeFlexibleUpdate();
          return;
        }
        mesaj.value = null;
        if (r == AppUpdateResult.userDeniedUpdate) return;
      } else if (i.updateAvailability == UpdateAvailability.updateAvailable && i.immediateUpdateAllowed) {
        final r = await InAppUpdate.performImmediateUpdate();
        if (r != AppUpdateResult.inAppUpdateFailed) return;
      }
    } catch (_) {
      mesaj.value = null;
    }
    // Akış başlamadı → Play mağaza sayfası (önce Play uygulaması, olmazsa tarayıcı).
    try {
      if (await launchUrl(Uri.parse('market://details?id=com.bambumpos.pos'), mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    await launchUrl(Uri.parse(_playAdres), mode: LaunchMode.externalApplication);
  }

  /// Android 8+: "bilinmeyen uygulamaları yükle" izni. Kanal yoksa (eski
  /// derleme / test) izin var sayılır — eski davranış.
  static Future<bool> _izinVar() async {
    try {
      return await _kurulum.invokeMethod<bool>('izin') ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> _android(({String surum, String adres, String? notlar, _Kaynak kaynak}) b) async {
    if (!await _izinVar()) {
      // İzin ekranı açılır; kullanıcı izni verip uygulamaya dönünce kendiliğinden sürer.
      _izinBekleyen = b;
      _dinleyici ??= AppLifecycleListener(onResume: _izindenDonus);
      bool acildi = false;
      try {
        acildi = await _kurulum.invokeMethod<bool>('izinAc') ?? false;
      } catch (_) {}
      mesaj.value = acildi
          ? 'Açılan ayarda “Bu kaynaktan izin ver”i açın, sonra geri dönün — güncelleme kendiliğinden başlar'
          : 'Ayarlar › Uygulamalar › BamBumPOS › “Bilinmeyen uygulamaları yükle” iznini açıp tekrar deneyin';
      yedek.value = !acildi;
      return;
    }
    _izinBekleyen = null;
    _indirKur(b.adres, b.surum);
  }

  static Future<void> _izindenDonus() async {
    final b = _izinBekleyen;
    if (b == null || ilerleme.value != null) return;
    if (await _izinVar()) {
      _izinBekleyen = null;
      _indirKur(b.adres, b.surum);
    } else {
      mesaj.value = 'Kurulum izni verilmedi. “Tekrar dene”ye dokunup izni açın.';
      yedek.value = true;
    }
  }

  /// İndirme bekçisi: 90 sn hiç olay gelmezse (eklenti/ağ takıldı) bırak.
  static void _bekciKur() {
    _bekci?.cancel();
    _bekci = Timer(const Duration(seconds: 90), () {
      _ota?.cancel();
      _ota = null;
      _hata('İndirme yanıt vermiyor. Tekrar deneyin ya da tarayıcıdan indirin.');
    });
  }

  static void _indirKur(String adres, String surum) {
    ilerleme.value = 0;
    mesaj.value = 'İndiriliyor…';
    yedek.value = false;
    _ota?.cancel();
    _bekciKur();
    _ota = OtaUpdate().execute(adres, destinationFilename: 'BamBumPOS-$surum.apk').listen(
      (e) {
        switch (e.status) {
          case OtaStatus.DOWNLOADING:
            _bekciKur();
            final y = double.tryParse(e.value ?? '') ?? 0;
            ilerleme.value = y / 100;
            mesaj.value = 'İndiriliyor… %${y.round()}';
          case OtaStatus.INSTALLING:
          case OtaStatus.INSTALLATION_DONE:
            // Kurulum ekranı sistemde; iptal edilirse geri haber gelmez →
            // düğme geri gelsin (eskiden ilerleme 1'de kalıp düğme kayboluyordu).
            _bekci?.cancel();
            ilerleme.value = null;
            mesaj.value = 'Kurulum ekranı açıldı — “Güncelle”ye dokunun. Açılmadıysa “Tekrar dene”.';
            yedek.value = true;
          case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
            _hata('Bu uygulamaya “bilinmeyen uygulamaları yükleme” izni verin, sonra tekrar deneyin.');
          case OtaStatus.ALREADY_RUNNING_ERROR:
            _hata('Önceki indirme takılı kaldı. Uygulamayı kapatıp açın ya da tarayıcıdan indirin.');
          case OtaStatus.CANCELED:
            _hata('Güncelleme iptal edildi.');
          case OtaStatus.INSTALLATION_ERROR:
          case OtaStatus.DOWNLOAD_ERROR:
          case OtaStatus.CHECKSUM_ERROR:
          case OtaStatus.INTERNAL_ERROR:
            _hata('Güncelleme tamamlanamadı (${e.value ?? e.status.name}). Tekrar deneyin.');
        }
      },
      onError: (Object e) => _hata('Güncelleme tamamlanamadı: $e'),
      onDone: () => _bekci?.cancel(),
    );
  }

  static Future<void> _macKendiniGuncelle(File dmg) async {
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
    mesaj.value = 'Güncelleme kuruluyor — uygulama birkaç saniye içinde yeniden açılacak';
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

  static Future<void> _masaustu(String adres) async {
    ilerleme.value = 0;
    mesaj.value = 'İndiriliyor…';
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
      final istemci = HttpClient()..connectionTimeout = const Duration(seconds: 20);
      try {
        final yanit = await (await istemci.getUrl(Uri.parse(adres))).close().timeout(const Duration(seconds: 60));
        if (yanit.statusCode != 200) throw 'HTTP ${yanit.statusCode}';
        final toplam = yanit.contentLength;
        var inen = 0;
        final yaz = dosya.openWrite();
        try {
          // Parça gelmeden 60 sn geçerse (ağ takıldı) hata → "Tekrar dene".
          await for (final parca in yanit.timeout(const Duration(seconds: 60))) {
            yaz.add(parca);
            inen += parca.length;
            if (toplam > 0) {
              ilerleme.value = inen / toplam;
              mesaj.value = 'İndiriliyor… %${(inen * 100 / toplam).round()}';
            } else {
              mesaj.value = 'İndiriliyor… ${(inen / 1048576).toStringAsFixed(1)} MB';
            }
          }
        } finally {
          await yaz.close();
        }
        if (toplam > 0 && inen < toplam) throw 'indirme yarım kaldı';
      } finally {
        istemci.close(force: true);
      }
      if (Platform.isWindows) {
        // Kurulum sihirbazı açılır (UAC sorabilir). Uygulama açık kalır; kurulum
        // dosyaları değiştirmek için uygulamayı kendisi kapatır (Restart Manager).
        // Doğrudan başlatma olmazsa (yetki / ilke) kabuk üzerinden aç.
        try {
          await Process.start(dosya.path, const [], mode: ProcessStartMode.detached);
        } catch (_) {
          if (!await launchUrl(Uri.file(dosya.path))) rethrow;
        }
        ilerleme.value = null;
        mesaj.value = 'Kurulum penceresi açıldı — adımları tamamlayın. Görünmüyorsa görev çubuğuna bakın ya da “Tekrar dene”.';
        yedek.value = true;
      } else {
        // Mac: DMG'yi elle sürüklemek YOK — uygulama kendini değiştirip yeniden açılır.
        // Olmazsa (beklenmedik DMG yapısı vb.) eski yol: DMG açılır.
        try {
          await _macKendiniGuncelle(dosya);
        } catch (_) {
          ilerleme.value = null;
          mesaj.value = 'Kurulum açılıyor — BamBumPOS\'u Uygulamalar klasörüne sürükleyin';
          await Process.run('open', [dosya.path]);
        }
      }
    } catch (e) {
      _hata('İndirilemedi: $e');
    }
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
