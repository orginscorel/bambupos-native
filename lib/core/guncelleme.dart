import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, kDebugMode;

import 'package:flutter/material.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/hareket.dart';
import '../ortak/ortak.dart';
import 'api.dart';
import 'demo_veri.dart';
import 'durum.dart';
import 'tema.dart';

/// UYGULAMA İÇİ GÜNCELLEME (personel uygulamasıyla aynı mantık).
/// bambumpos.com/indir/patron/surum.json → { surum, notlar, indir: {android, ios, ios_testflight} }.
/// Açılışta + uygulamaya her dönüşte (30 dk'da bir) bakılır; yeni sürüm varsa
/// alt menünün üstünde kalıcı kart çıkar (kapatılsa da Daha fazla › Uygulama güncellemesi'nden güncellenebilir).
///   • Android: APK uygulama içinde iner, aynı imzayla üstüne kurulur (eşleme korunur).
///   • iPhone (siteden kurulum): kurulum doğrudan başlar (itms-services).
///   • iPhone (TestFlight): TestFlight açılır.
///   • App Store (iPhone): Apple'ın kendi sürüm sorgusu (itunes lookup), yedek magaza.json.
///   • Mac App Store: magaza.json (macos).
///   • Google Play: Play'in uygulama içi güncelleme API'si (in_app_update).
/// İLK GİRİŞ PENCERESİ (2026-12-21): açılış bitip ilk gerçek ekran (kabuk ya da
/// eşleme) gelince bakılır; yeni sürüm varsa ortada "Yeni sürüm hazır" penceresi
/// çıkar — her oturumda her sürüm için bir kez. Kart da yerinde kalır.
class GuncellemeBilgi {
  const GuncellemeBilgi(this.surum, this.adres, this.notlar);
  final String surum;
  final String adres;
  final String? notlar;

  /// Sürüm adı biliniyor mu (Play'de ad gelmeyebilir → "Google Play").
  bool get adli => RegExp(r'^\d').hasMatch(surum);
}

class Guncelleme {
  /// GOOGLE PLAY DERLEMESİ (`--dart-define=MAGAZA=play`, .aab): güncellemeyi Play yapar.
  /// surum.json'a bakılmaz, kart çıkmaz, APK indirme YOK (Play "Device and Network
  /// Abuse"); "Uygulama güncellemesi" satırı Play sayfasını açar. Siteden kurulan APK
  /// bu bayrak olmadan derlenir, davranışı değişmez.
  static const bool playMagaza = String.fromEnvironment('MAGAZA') == 'play';
  static const playAdres = 'https://play.google.com/store/apps/details?id=com.bambumpos.patron';
  static const _playMarket = 'market://details?id=com.bambumpos.patron';
  static const _appStoreAdres = 'https://apps.apple.com/tr/app/id6827567967';

  /// Play'in son yanıtı (güncelleme başlatırken hangi akış izinli, ona bakılır).
  static AppUpdateInfo? _play;

  /// Play sorgusu hata verdi (uygulama Play'den kurulmamış vb.) → satır Play sayfasını açar.
  static bool _playHata = false;

  static const _adres = 'https://bambumpos.com/indir/patron/surum.json';
  static final bulunan = ValueNotifier<GuncellemeBilgi?>(null);
  static final ilerleme = ValueNotifier<double?>(null);
  static final mesaj = ValueNotifier<String?>(null);
  static final kartGizli = ValueNotifier<bool>(false);
  static DateTime? _sonBakis;
  static StreamSubscription<OtaEvent>? _ota;

  /// Açılış bitti, ilk gerçek ekran (kabuk / eşleme) çizildi → pencere çıkabilir.
  static bool _hazir = false;

  /// Bu oturumda pencere gösterilen sürümler (her sürüm için bir kez).
  static final _gosterilen = <String>{};

  /// İlk gerçek ekran çizilince çağrılır: denetler, yeni sürüm varsa pencere açar.
  /// Sonraki denetimlerde (uygulamaya dönüş, 20 dk döngü) yeni bir sürüm çıkarsa
  /// pencere yine o sürüm için bir kez açılır.
  static void ekranHazir() {
    if (kIsWeb || demoKipi) return;
    if (!_hazir) {
      _hazir = true;
      bulunan.addListener(_pencereBak);
    }
    bak().then((_) => _pencereBak());
  }

  static void _pencereBak() {
    final b = bulunan.value;
    if (!_hazir || b == null || _gosterilen.contains(b.surum)) return;
    final ctx = Uyg.navigator.currentState?.overlay?.context;
    if (ctx == null || !ctx.mounted) return;
    _gosterilen.add(b.surum);
    pencereAc<void>(context: ctx, builder: (_) => GuncellemePenceresi(b: b));
  }

  static bool dahaYeni(String a, String b) {
    List<int> p(String s) => s.split(RegExp(r'[.+-]')).take(3).map((e) => int.tryParse(e) ?? 0).toList();
    final x = p(a), y = p(b);
    for (var i = 0; i < 3; i++) {
      final xi = i < x.length ? x[i] : 0, yi = i < y.length ? y[i] : 0;
      if (xi != yi) return xi > yi;
    }
    return false;
  }

  /// Siteden (Ad Hoc) kurulan iPhone uygulamasında embedded.mobileprovision bulunur;
  /// TestFlight / App Store kurulumunda Apple bu dosyayı kaldırır.
  static bool get _iosSitedenKurulu {
    try {
      return File('${File(Platform.resolvedExecutable).parent.path}/embedded.mobileprovision').existsSync();
    } catch (_) {
      return false;
    }
  }

  /// App Store / TestFlight kurulumu (iPhone, embedded.mobileprovision yok): mağaza dışı
  /// indirme YOK (Apple 2.4.5/2.5.2). Bunun yerine /indir/patron/magaza.json (sunucu, App Store
  /// Connect'te SATIŞTAKİ sürüm) okunur; yüklüden yenisi satıştaysa kart "App Store'da
  /// güncelle" der ve App Store sayfasını açar (2026-12-14). TestFlight'ta kart çıkmaz.
  static final bool magazaKurulumu = !kIsWeb && ((Platform.isIOS && !_iosSitedenKurulu) || _macMagaza);

  /// Mac yalnız Mac App Store'dan dağıtılır (sürüm magaza.json › macos).
  static final bool _macMagaza = !kIsWeb && !kDebugMode && Platform.isMacOS;

  /// TestFlight kurulumu: makbuz adı sandboxReceipt.
  static bool get _testFlight {
    try {
      return File('${File(Platform.resolvedExecutable).parent.path}/StoreKit/sandboxReceipt').existsSync();
    } catch (_) {
      return false;
    }
  }

  /// Bulunan sürüm App Store'dan mı (kart mağaza sayfasını açar)?
  static final magazadan = ValueNotifier<bool>(false);

  /// Ham JSON (oturum çerezi/başlığı GİTMEZ: Apple'a yalnız adres gider).
  static Future<dynamic> _jsonAl(String adres) async {
    final h = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final q = await h.getUrl(Uri.parse(adres)).timeout(const Duration(seconds: 8));
      final c = await q.close().timeout(const Duration(seconds: 10));
      if (c.statusCode != 200) return null;
      return jsonDecode(await c.transform(utf8.decoder).join());
    } catch (_) {
      return null;
    } finally {
      h.close(force: true);
    }
  }

  static void _yaz(String yeni, String adres, String? notlar, {required bool magaza}) {
    if (bulunan.value?.surum != yeni) kartGizli.value = false;
    magazadan.value = magaza;
    bulunan.value = GuncellemeBilgi(yeni, adres, notlar);
  }

  static Future<bool> _magazaBak() async {
    if (!_macMagaza && _testFlight) return false;
    final dk = DateTime.now().millisecondsSinceEpoch ~/ 60000;
    final bu = (await PackageInfo.fromPlatform()).version;
    String yeni = '', adres = '';
    String? notlar;
    // 1) iPhone: doğrudan Apple (satıştaki sürüm; cron'a bağlı değil).
    if (!_macMagaza) {
      final r = await _jsonAl('https://itunes.apple.com/lookup?bundleId=com.bambumpos.patron&country=tr&t=$dk');
      final l = r is Map ? r['results'] : null;
      if (l is List && l.isNotEmpty && l.first is Map) {
        final x = l.first as Map;
        yeni = x['version']?.toString() ?? '';
        adres = x['trackViewUrl']?.toString() ?? _appStoreAdres;
        final n = x['releaseNotes']?.toString().trim();
        notlar = (n == null || n.isEmpty) ? null : n;
      }
    }
    // 2) Yedek / Mac: sunucudaki magaza.json (App Store Connect'ten cron yazar).
    if (yeni.isEmpty) {
      final r = await _jsonAl('https://bambumpos.com/indir/patron/magaza.json?t=$dk');
      if (r is! Map) return bulunan.value != null;
      yeni = r[_macMagaza ? 'macos' : 'ios']?.toString() ?? '';
      adres = r[_macMagaza ? 'macos_adres' : 'ios_adres']?.toString() ?? '';
    }
    if (yeni.isEmpty || adres.isEmpty || !dahaYeni(yeni, bu)) {
      bulunan.value = null;
      return false;
    }
    _yaz(yeni, adres, notlar, magaza: true);
    return true;
  }

  /// Google Play: Play'in kendi güncelleme bilgisi. Sürüm adı Play'den gelmez;
  /// sitedeki surum.json yüklüden yeniyse ad + not ondan alınır.
  static Future<bool> _playBak() async {
    if (!Platform.isAndroid) return false;
    try {
      final i = await InAppUpdate.checkForUpdate();
      _play = i;
      _playHata = false;
      final var_ = i.updateAvailability == UpdateAvailability.updateAvailable ||
          i.updateAvailability == UpdateAvailability.developerTriggeredUpdateInProgress ||
          i.installStatus == InstallStatus.downloaded;
      if (!var_) {
        bulunan.value = null;
        return false;
      }
      final bu = (await PackageInfo.fromPlatform()).version;
      var ad = '';
      String? notlar;
      final r = await _jsonAl('$_adres?t=${DateTime.now().millisecondsSinceEpoch ~/ 60000}');
      if (r is Map) {
        final s = r['surum']?.toString() ?? '';
        if (s.isNotEmpty && dahaYeni(s, bu)) {
          ad = s;
          notlar = r['notlar']?.toString();
        }
      }
      if (ad.isEmpty) ad = 'Google Play'; // sürüm adı bilinmiyor
      _yaz(ad, playAdres, notlar, magaza: false);
      return true;
    } catch (_) {
      _playHata = true; // Play'den kurulmamış / Play hizmetleri yok
      return bulunan.value != null;
    }
  }

  static Future<void> _playBaslat() async {
    mesaj.value = null;
    try {
      final i = _play ?? await InAppUpdate.checkForUpdate();
      if (i.installStatus == InstallStatus.downloaded) {
        await InAppUpdate.completeFlexibleUpdate();
        return;
      }
      if (i.immediateUpdateAllowed) {
        final s = await InAppUpdate.performImmediateUpdate();
        if (s != AppUpdateResult.inAppUpdateFailed) return;
      } else if (i.flexibleUpdateAllowed) {
        ilerleme.value = null;
        mesaj.value = 'Google Play\'den indiriliyor…';
        final s = await InAppUpdate.startFlexibleUpdate();
        if (s == AppUpdateResult.success) {
          mesaj.value = 'Kuruluyor…';
          await InAppUpdate.completeFlexibleUpdate();
          return;
        }
        mesaj.value = null;
        if (s == AppUpdateResult.userDeniedUpdate) return;
      }
    } catch (_) {
      // aşağıda Play sayfası açılır
    }
    mesaj.value = null;
    await _playSayfasi();
  }

  static Future<void> _playSayfasi() async {
    try {
      if (await launchUrl(Uri.parse(_playMarket), mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    await launchUrl(Uri.parse(playAdres), mode: LaunchMode.externalApplication);
  }

  /// Yeni sürüm varsa true. [zorla] = 5 dk sınırını yok say (Daha fazla'daki düğme).
  static Future<bool> bak({bool zorla = false}) async {
    if (kIsWeb || demoKipi) return false;
    if (playMagaza) {
      if (!zorla && _sonBakis != null && DateTime.now().difference(_sonBakis!) < const Duration(minutes: 15)) {
        return bulunan.value != null;
      }
      _sonBakis = DateTime.now();
      return _playBak();
    }
    if (!zorla && magazaKurulumu && _sonBakis != null && DateTime.now().difference(_sonBakis!) < const Duration(minutes: 15)) {
      return bulunan.value != null;
    }
    if (magazaKurulumu) {
      _sonBakis = DateTime.now();
      return _magazaBak();
    }
    if (!zorla && _sonBakis != null && DateTime.now().difference(_sonBakis!) < const Duration(minutes: 5)) {
      return bulunan.value != null;
    }
    _sonBakis = DateTime.now();
    try {
      final r = await Uyg.api.get('$_adres?t=${DateTime.now().millisecondsSinceEpoch ~/ 60000}');
      if (r is! Map) return false;
      final yeni = r['surum']?.toString() ?? '';
      final indir = r['indir'] is Map ? r['indir'] as Map : const {};
      String? adres;
      if (Platform.isAndroid) {
        adres = indir['android']?.toString();
      } else if (Platform.isIOS) {
        adres = (_iosSitedenKurulu ? indir['ios'] : (indir['ios_testflight'] ?? indir['ios']))?.toString();
      }
      final bu = (await PackageInfo.fromPlatform()).version;
      if (adres == null || adres.isEmpty || !dahaYeni(yeni, bu)) {
        bulunan.value = null;
        return false;
      }
      if (bulunan.value?.surum != yeni) kartGizli.value = false;
      bulunan.value = GuncellemeBilgi(yeni, adres, r['notlar']?.toString());
      return true;
    } on ApiHata {
      return bulunan.value != null; // sürüm dosyasına ulaşılamazsa sessiz geç
    }
  }

  static Future<void> baslat() async {
    if (playMagaza) return _playBaslat();
    final b = bulunan.value;
    if (b == null || ilerleme.value != null) return;
    if (magazadan.value) {
      // App Store sayfası; indirme yok.
      mesaj.value = null;
      final ok = await launchUrl(Uri.parse(b.adres), mode: LaunchMode.externalApplication);
      if (!ok) mesaj.value = 'App Store açılamadı. Tekrar deneyin.';
      return;
    }
    if (magazaKurulumu) return;
    if (!Platform.isAndroid) {
      mesaj.value = null;
      final ok = await launchUrl(Uri.parse(b.adres), mode: LaunchMode.externalApplication);
      if (!ok) mesaj.value = 'Kurulum açılamadı. Tekrar deneyin.';
      return;
    }
    ilerleme.value = 0;
    mesaj.value = 'İndiriliyor…';
    await _ota?.cancel();
    _ota = OtaUpdate().execute(b.adres, destinationFilename: 'BamBumPOS-Patron-${b.surum}.apk').listen(
      (e) {
        switch (e.status) {
          case OtaStatus.DOWNLOADING:
            final y = double.tryParse(e.value ?? '') ?? 0;
            ilerleme.value = y / 100;
            mesaj.value = 'İndiriliyor… %${y.round()}';
          case OtaStatus.INSTALLING:
          case OtaStatus.INSTALLATION_DONE:
            ilerleme.value = null;
            mesaj.value = 'Kurulum ekranı açıldı — “Güncelle”ye dokunun';
          case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
            ilerleme.value = null;
            mesaj.value = 'Bu uygulamaya “bilinmeyen uygulamaları yükleme” izni verin, sonra tekrar deneyin.';
          case OtaStatus.ALREADY_RUNNING_ERROR:
            mesaj.value = 'Güncelleme zaten sürüyor…';
          case OtaStatus.CANCELED:
            ilerleme.value = null;
            mesaj.value = 'Güncelleme iptal edildi.';
          default:
            ilerleme.value = null;
            mesaj.value = 'Güncelleme tamamlanamadı. Tekrar deneyin.';
        }
      },
      onError: (Object _) {
        ilerleme.value = null;
        mesaj.value = 'İndirme başarısız. İnternet bağlantısını kontrol edin.';
      },
    );
  }
}

/// Alt menünün üstünde duran güncelleme kartı.
class GuncellemeKarti extends StatelessWidget {
  const GuncellemeKarti({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<GuncellemeBilgi?>(
      valueListenable: Guncelleme.bulunan,
      builder: (_, b, _) => ValueListenableBuilder<bool>(
        valueListenable: Guncelleme.kartGizli,
        builder: (_, gizli, _) {
          final goster = b != null && !gizli;
          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            transitionBuilder: (c, a) => SlideTransition(
              position: Tween(begin: const Offset(0, .4), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
              child: FadeTransition(opacity: a, child: c),
            ),
            child: goster ? _Kart(key: ValueKey(b.surum), b: b) : const SizedBox.shrink(),
          );
        },
      ),
    );
  }
}

class _Kart extends StatelessWidget {
  const _Kart({super.key, required this.b});
  final GuncellemeBilgi b;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        decoration: BoxDecoration(
          color: r.kart,
          borderRadius: Marka.yaricap,
          border: Border.all(color: Marka.mor.withValues(alpha: .35)),
          boxShadow: const [BoxShadow(color: Color(0x332A1F8A), blurRadius: 24, offset: Offset(0, 10), spreadRadius: -8)],
        ),
        child: ValueListenableBuilder<double?>(
          valueListenable: Guncelleme.ilerleme,
          builder: (_, ilerleme, _) => ValueListenableBuilder<String?>(
            valueListenable: Guncelleme.mesaj,
            builder: (_, mesaj, _) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(gradient: Marka.grad, borderRadius: Marka.yaricap),
                  child: const Icon(Icons.system_update_rounded, color: Colors.white, size: 21),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(
                        Guncelleme.magazadan.value
                            ? 'App Store\'da yeni sürüm: ${b.surum}'
                            : b.adli
                            ? 'Yeni sürüm: ${b.surum}'
                            : 'Google Play\'de yeni sürüm',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: r.metin)),
                    const SizedBox(height: 2),
                    Text(
                      mesaj ??
                          (b.notlar?.isNotEmpty == true
                              ? b.notlar!
                              : Guncelleme.magazadan.value
                                  ? 'Güncellemek için App Store\'u açın'
                                  : Guncelleme.playMagaza
                                  ? 'Google Play üzerinden güncellenir'
                                  : Platform.isIOS
                                  ? 'App Store / TestFlight üzerinden kurulur'
                                  : 'İyileştirmeler ve düzeltmeler'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, height: 1.3, color: r.soluk),
                    ),
                  ]),
                ),
                const SizedBox(width: 8),
                if (ilerleme == null) ...[
                  Basilir(
                    onTap: Guncelleme.baslat,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(gradient: Marka.grad, borderRadius: Marka.yaricap),
                      child: const Text('Güncelle', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Sonra',
                    onPressed: () => Guncelleme.kartGizli.value = true,
                    icon: Icon(Icons.close_rounded, size: 19, color: r.silik),
                  ),
                ] else
                  const Padding(padding: EdgeInsets.only(right: 10), child: Yukleyici(boyut: 22)),
              ]),
              if (ilerleme != null) ...[
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(value: ilerleme, minHeight: 6, backgroundColor: r.ic, color: Marka.mor),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// İLK GİRİŞ PENCERESİ: "Yeni sürüm hazır" — ortada, tema renkleriyle.
/// "Şimdi güncelle" kanala göre: App Store sayfası / Play uygulama içi
/// güncelleme / APK indirme (ilerleme alttaki kartta görünür). "Sonra" kapatır.
class GuncellemePenceresi extends StatelessWidget {
  const GuncellemePenceresi({super.key, required this.b});
  final GuncellemeBilgi b;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final kanal = Guncelleme.magazadan.value
        ? 'App Store'
        : Guncelleme.playMagaza
        ? 'Google Play'
        : null;
    final notlar = b.notlar?.trim();
    return Dialog(
      backgroundColor: r.kart,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
            decoration: const BoxDecoration(gradient: Marka.grad),
            child: Column(children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .16),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white.withValues(alpha: .28)),
                ),
                child: const Icon(Icons.system_update_rounded, color: Colors.white, size: 30),
              ),
              const SizedBox(height: 14),
              const Text('Yeni sürüm hazır', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .18), borderRadius: BorderRadius.circular(20)),
                child: Text(
                  [if (b.adli) 'Sürüm ${b.surum}', ?kanal].join(' · '),
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  'BamBumPOS Patron\'un yeni sürümü yayında. Güncelleyerek yeni özellikleri ve düzeltmeleri hemen kullanabilirsiniz.',
                  style: TextStyle(fontSize: 14, height: 1.4, color: r.metin),
                ),
                if (notlar != null && notlar.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text('Yenilikler', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: r.soluk, letterSpacing: .3)),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: r.ic, borderRadius: Marka.yaricap),
                    child: Text(notlar, style: TextStyle(fontSize: 13, height: 1.4, color: r.soluk)),
                  ),
                ],
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Basilir(
                onTap: () {
                  Navigator.of(context).pop();
                  Guncelleme.baslat();
                },
                child: Container(
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(gradient: Marka.grad, borderRadius: BorderRadius.circular(12)),
                  child: const Text('Şimdi güncelle', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(foregroundColor: r.soluk, minimumSize: const Size.fromHeight(44)),
                child: const Text('Sonra', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Daha fazla'daki "Uygulama güncellemesi" satırının sağ tarafı + dokununca denetleme.
class GuncellemeSatiriDurum extends StatelessWidget {
  const GuncellemeSatiriDurum({super.key});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<GuncellemeBilgi?>(
      valueListenable: Guncelleme.bulunan,
      builder: (_, b, _) => b == null
          ? Text('Güncel', style: TextStyle(color: context.pa.silik, fontSize: 13, fontWeight: FontWeight.w600))
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(gradient: Marka.grad, borderRadius: BorderRadius.circular(8)),
              child: Text(b.adli ? '${b.surum} hazır' : 'Güncelleme hazır', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
    );
  }
}

Future<void> guncellemeDenetle() async {
  if (Guncelleme.playMagaza) {
    final var_ = Guncelleme.bulunan.value != null || await Guncelleme.bak(zorla: true);
    if (var_) {
      Guncelleme.kartGizli.value = false;
      return Guncelleme.baslat();
    }
    if (Guncelleme._playHata) return Guncelleme._playSayfasi();
    bildir('Uygulama güncel', mesaj: 'En son sürümü kullanıyorsunuz.');
    return;
  }
  if (Guncelleme.bulunan.value != null) {
    Guncelleme.kartGizli.value = false;
    return Guncelleme.baslat();
  }
  final var_ = await Guncelleme.bak(zorla: true);
  if (var_) {
    Guncelleme.kartGizli.value = false;
  } else {
    bildir('Uygulama güncel', mesaj: 'En son sürümü kullanıyorsunuz.');
  }
}
