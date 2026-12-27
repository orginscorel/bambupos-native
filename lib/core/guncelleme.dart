import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ortak/ortak.dart';
import 'api.dart';
import 'durum.dart';
import 'tema.dart';

/// UYGULAMA İÇİ GÜNCELLEME (POS uygulamasıyla aynı mantık).
/// bambumpos.com/indir/personel/surum.json → { surum, notlar, indir: {android, ios, ios_testflight} }.
/// Açılışta + uygulamaya her dönüşte (30 dk'da bir) bakılır; yeni sürüm varsa
/// alt menünün üstünde kalıcı kart çıkar (kapatılsa da Profil'den güncellenebilir).
///   • Android: APK uygulama içinde iner, aynı imzayla üstüne kurulur (eşleme korunur).
///   • iPhone (siteden kurulum): kurulum doğrudan başlar (itms-services).
///   • iPhone (TestFlight): TestFlight açılır.
class GuncellemeBilgi {
  const GuncellemeBilgi(this.surum, this.adres, this.notlar);
  final String surum;
  final String adres;
  final String? notlar;
}

class Guncelleme {
  /// GOOGLE PLAY DERLEMESİ (`--dart-define=MAGAZA=play`, .aab): güncellemeyi Play yapar.
  /// surum.json'a bakılmaz, APK indirme YOK (Play "Device and Network Abuse").
  /// 2026-12-21: Play'in kendi uygulama içi güncelleme API'si (in_app_update) sorulur;
  /// varsa kart + açılış penceresi çıkar, "Güncelle" Play'in yerel güncelleme ekranını
  /// açar (esnek, olmazsa anında); hata olursa Play sayfası (market://) açılır.
  /// Siteden kurulan APK bu bayrak olmadan derlenir, davranışı değişmez.
  static const bool playMagaza = String.fromEnvironment('MAGAZA') == 'play';
  static const playAdres = 'https://play.google.com/store/apps/details?id=com.bambumpos.personel';
  static const _playMarket = 'market://details?id=com.bambumpos.personel';
  static const _iosPaket = 'com.bambumpos.personel';
  static AppUpdateInfo? _playBilgi;
  /// Play güncelleme API'si hata verdi (ör. uygulama Play'den kurulmamış) → Profil satırı Play sayfasını açar.
  static bool _playHata = false;

  static const _adres = 'https://bambumpos.com/indir/personel/surum.json';
  static final bulunan = ValueNotifier<GuncellemeBilgi?>(null);
  static final ilerleme = ValueNotifier<double?>(null);
  static final mesaj = ValueNotifier<String?>(null);
  static final kartGizli = ValueNotifier<bool>(false);
  static DateTime? _sonBakis;
  static StreamSubscription<OtaEvent>? _ota;
  static Future<PackageInfo>? _paket; // sürüm bilgisi bir kez okunur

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
  /// indirme YOK (Apple 2.4.5/2.5.2). Bunun yerine /indir/personel/magaza.json (sunucu, App Store
  /// Connect'te SATIŞTAKİ sürüm) okunur; yüklüden yenisi satıştaysa kart "App Store'da
  /// güncelle" der ve App Store sayfasını açar (2026-12-14). TestFlight'ta kart çıkmaz.
  static final bool magazaKurulumu = Platform.isIOS && !_iosSitedenKurulu;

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

  /// App Store'da SATIŞTAKİ sürüm: önce doğrudan Apple (iTunes lookup, dakikalık
  /// önbellek kırıcıyla), olmazsa sunucudaki magaza.json (30 dk'lık cron, gecikebilir).
  static Future<({String surum, String adres, String? notlar})?> _magazaSurumu() async {
    final t = DateTime.now().millisecondsSinceEpoch ~/ 60000;
    try {
      final r = await Dio(BaseOptions(connectTimeout: const Duration(seconds: 8), receiveTimeout: const Duration(seconds: 8)))
          .get<String>('https://itunes.apple.com/lookup', queryParameters: {'bundleId': _iosPaket, 'country': 'tr', 't': '$t'}, options: Options(responseType: ResponseType.plain));
      final j = jsonDecode(r.data ?? '');
      final l = j is Map ? j['results'] : null;
      if (l is List && l.isNotEmpty && l.first is Map) {
        final x = l.first as Map;
        final v = x['version']?.toString() ?? '';
        final a = x['trackViewUrl']?.toString() ?? '';
        if (v.isNotEmpty && a.isNotEmpty) {
          final n = x['releaseNotes']?.toString().trim();
          return (surum: v, adres: a, notlar: n == null || n.isEmpty ? null : n);
        }
      }
    } catch (_) {
      // Apple'a ulaşılamadı: sunucu dosyasına düş.
    }
    try {
      final r = await Uyg.api.get('https://bambumpos.com/indir/personel/magaza.json?t=$t');
      if (r is! Map) return null;
      final v = r['ios']?.toString() ?? '';
      final a = r['ios_adres']?.toString() ?? '';
      if (v.isEmpty || a.isEmpty) return null;
      return (surum: v, adres: a, notlar: null);
    } on ApiHata {
      return null;
    }
  }

  static Future<bool> _magazaBak() async {
    if (_testFlight) return false;
    final m = await _magazaSurumu();
    if (m == null) return bulunan.value != null;
    final bu = (await (_paket ??= PackageInfo.fromPlatform())).version;
    if (!dahaYeni(m.surum, bu)) {
      bulunan.value = null;
      return false;
    }
    if (bulunan.value?.surum != m.surum) kartGizli.value = false;
    magazadan.value = true;
    bulunan.value = GuncellemeBilgi(m.surum, m.adres, m.notlar);
    return true;
  }

  /// Google Play: Play'in uygulama içi güncelleme API'si. Sürüm adını vermez
  /// (yalnız sürüm kodu) → kartta/pencerede numara yerine "Google Play" yazılır.
  static Future<bool> _playBak() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final i = await InAppUpdate.checkForUpdate();
      _playHata = false;
      _playBilgi = i;
      final var_ = i.updateAvailability == UpdateAvailability.updateAvailable ||
          i.updateAvailability == UpdateAvailability.developerTriggeredUpdateInProgress;
      if (!var_) {
        bulunan.value = null;
        return false;
      }
      final kod = '${i.availableVersionCode ?? ''}';
      if (bulunan.value?.adres != kod) kartGizli.value = false;
      bulunan.value = GuncellemeBilgi('', kod, null);
      return true;
    } catch (_) {
      _playHata = true; // Play'den kurulmamış / Play Hizmetleri yok: sessiz geç
      return bulunan.value != null;
    }
  }

  /// Yeni sürüm varsa true. [zorla] = 30 dk sınırını yok say (Profil'deki düğme).
  static Future<bool> bak({bool zorla = false}) async {
    if (kIsWeb) return false;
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
    if (!zorla && _sonBakis != null && DateTime.now().difference(_sonBakis!) < const Duration(minutes: 15)) {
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
      final bu = (await (_paket ??= PackageInfo.fromPlatform())).version;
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
    yedek.value = false;
    if (!await _izinVar()) {
      // 2026-12-27: Android 8+ "bilinmeyen uygulamaları yükle" izni yoksa APK indikten
      // sonra kurulum açılmıyordu. Önce izin ekranı; izin verilip dönülünce kendiliğinden sürer.
      _izinBekleyen = b;
      _dinleyici ??= AppLifecycleListener(onResume: _izindenDonus);
      var acildi = false;
      try {
        acildi = await _kurulum.invokeMethod<bool>('izinAc') ?? false;
      } catch (_) {}
      mesaj.value = acildi
          ? 'Açılan ayarda “Bu kaynaktan izin ver”i aç, sonra geri dön — güncelleme kendiliğinden başlar'
          : 'Ayarlar › Uygulamalar › BamBumPOS Personel › “Bilinmeyen uygulamaları yükle” iznini açıp tekrar dene';
      yedek.value = !acildi;
      return;
    }
    _izinBekleyen = null;
    await _indirKur(b);
  }

  static const _kurulum = MethodChannel('bambumpos/kurulum');
  static GuncellemeBilgi? _izinBekleyen;
  static AppLifecycleListener? _dinleyici;
  static Timer? _bekci;

  /// Hata/takılmada kartta "Tarayıcıdan indir" çıkar (her durumda çalışan yol).
  static final yedek = ValueNotifier<bool>(false);

  static Future<bool> _izinVar() async {
    try {
      return await _kurulum.invokeMethod<bool>('izin') ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> _izindenDonus() async {
    final b = _izinBekleyen;
    if (b == null || ilerleme.value != null) return;
    if (await _izinVar()) {
      _izinBekleyen = null;
      await _indirKur(b);
    } else {
      mesaj.value = 'Kurulum izni verilmedi. “Güncelle”ye dokunup izni aç.';
      yedek.value = true;
    }
  }

  static void _hata(String m) {
    _bekci?.cancel();
    ilerleme.value = null;
    mesaj.value = m;
    yedek.value = true;
  }

  /// 90 sn hiç olay gelmezse (eklenti/ağ takıldı) bırak → "Güncelle" geri gelir.
  static void _bekciKur() {
    _bekci?.cancel();
    _bekci = Timer(const Duration(seconds: 90), () {
      _ota?.cancel();
      _ota = null;
      _hata('İndirme yanıt vermiyor. Tekrar dene ya da tarayıcıdan indir.');
    });
  }

  static Future<void> tarayicidan() async {
    final b = bulunan.value;
    if (b == null) return;
    try {
      await launchUrl(Uri.parse(b.adres), mode: LaunchMode.externalApplication);
      mesaj.value = 'Tarayıcıda iniyor — bitince bildirimdeki dosyaya dokunup “Güncelle”yi seç';
    } catch (_) {
      mesaj.value = 'Tarayıcı açılamadı.';
    }
  }

  static Future<void> _indirKur(GuncellemeBilgi b) async {
    ilerleme.value = 0;
    mesaj.value = 'İndiriliyor…';
    await _ota?.cancel();
    _bekciKur();
    _ota = OtaUpdate().execute(b.adres, destinationFilename: 'BamBumPOS-Personel-${b.surum}.apk').listen(
      (e) {
        switch (e.status) {
          case OtaStatus.DOWNLOADING:
            _bekciKur();
            final y = double.tryParse(e.value ?? '') ?? 0;
            ilerleme.value = y / 100;
            mesaj.value = 'İndiriliyor… %${y.round()}';
          case OtaStatus.INSTALLING:
          case OtaStatus.INSTALLATION_DONE:
            _bekci?.cancel();
            ilerleme.value = null;
            mesaj.value = 'Kurulum ekranı açıldı — “Güncelle”ye dokun. Açılmadıysa tekrar dene.';
            yedek.value = true;
          case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
            _hata('Bu uygulamaya “bilinmeyen uygulamaları yükleme” izni ver, sonra tekrar dene.');
          case OtaStatus.ALREADY_RUNNING_ERROR:
            // Eskiden bu yazıda kalıyordu; önceki indirme takılmış demektir.
            _hata('Önceki indirme takılı kaldı. Uygulamayı kapatıp aç ya da tarayıcıdan indir.');
          case OtaStatus.CANCELED:
            _hata('Güncelleme iptal edildi.');
          default:
            _hata('Güncelleme tamamlanamadı. Tekrar dene.');
        }
      },
      onError: (Object _) => _hata('İndirme başarısız. İnternet bağlantısını kontrol et.'),
      onDone: () => _bekci?.cancel(),
    );
  }

  static StreamSubscription<InstallStatus>? _playDinle;

  /// Play güncellemesi: esnek (arkada iner, bitince yeniden başlatılır) olmazsa
  /// anında (tam ekran Play akışı); ikisi de olmazsa Play sayfası.
  static Future<void> _playBaslat() async {
    if (ilerleme.value != null) return;
    mesaj.value = null;
    try {
      final i = _playBilgi ?? await InAppUpdate.checkForUpdate();
      if (i.installStatus == InstallStatus.downloaded) {
        await InAppUpdate.completeFlexibleUpdate();
        return;
      }
      if (i.flexibleUpdateAllowed) {
        await _playDinle?.cancel();
        _playDinle = InAppUpdate.installUpdateListener.listen((d) async {
          switch (d) {
            case InstallStatus.pending:
            case InstallStatus.downloading:
              ilerleme.value = null;
              mesaj.value = 'Google Play indiriyor…';
            case InstallStatus.downloaded:
              mesaj.value = 'Kuruluyor… uygulama yeniden açılacak';
              try {
                await InAppUpdate.completeFlexibleUpdate();
              } catch (_) {
                mesaj.value = 'İndirildi — kurmak için tekrar dokunun';
              }
            case InstallStatus.failed:
              mesaj.value = 'Güncelleme tamamlanamadı. Tekrar deneyin.';
            case InstallStatus.canceled:
              mesaj.value = null;
            default:
          }
        });
        final r = await InAppUpdate.startFlexibleUpdate();
        if (r == AppUpdateResult.userDeniedUpdate) mesaj.value = null;
        if (r == AppUpdateResult.inAppUpdateFailed) throw StateError('esnek');
        return;
      }
      if (i.immediateUpdateAllowed) {
        final r = await InAppUpdate.performImmediateUpdate();
        if (r == AppUpdateResult.inAppUpdateFailed) throw StateError('anında');
        return;
      }
      await _playSayfasi();
    } catch (_) {
      await _playSayfasi();
    }
  }

  static Future<void> _playSayfasi() async {
    try {
      if (await launchUrl(Uri.parse(_playMarket), mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Play Store uygulaması yok: web sayfası.
    }
    await launchUrl(Uri.parse(playAdres), mode: LaunchMode.externalApplication);
  }

  /// Demo (mağaza incelemesi) oturumunda açılış penceresi çıkmaz.
  static bool get _demo => Uyg.tercih.getBool('demo_oturum') == true || Uyg.hesap.value?['demo'] == true;
  static final _gosterilen = <String>{};

  /// AÇILIŞ PENCERESİ (2026-12-21): açılış animasyonu bitip ilk gerçek ekran
  /// (kabuk ya da eşleme) gelince çağrılır. Yeni sürüm varsa ortada pencere çıkar;
  /// her sürüm için uygulama oturumu başına BİR kez. Kart yerinde kalır.
  static Future<void> acilistaDenetle() async {
    if (kIsWeb || _demo) return;
    await bak();
    final b = bulunan.value;
    if (b == null) return;
    final anahtar = b.surum.isEmpty ? 'play:${b.adres}' : b.surum;
    if (!_gosterilen.add(anahtar)) return;
    final c = Uyg.navigator.currentContext;
    if (c == null || !c.mounted) return;
    final simdi = await guncellemePenceresi(c, b);
    if (simdi == true) {
      kartGizli.value = false;
      await baslat();
    }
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
          borderRadius: BorderRadius.circular(18),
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
                  decoration: BoxDecoration(gradient: Marka.grad, borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.system_update_rounded, color: Colors.white, size: 21),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(_baslik(b), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: r.metin)),
                    const SizedBox(height: 2),
                    Text(
                      mesaj ??
                          (b.notlar?.isNotEmpty == true
                              ? b.notlar!
                              : Guncelleme.magazadan.value
                                  ? 'Güncellemek için App Store\'u açın'
                                  : Guncelleme.playMagaza
                                      ? 'Google Play üzerinden güncellenir'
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
                      decoration: BoxDecoration(gradient: Marka.grad, borderRadius: BorderRadius.circular(12)),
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
              ValueListenableBuilder<bool>(
                valueListenable: Guncelleme.yedek,
                builder: (_, yedek, _) => yedek && ilerleme == null && Platform.isAndroid && !Guncelleme.playMagaza
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 49, top: 4),
                          child: PaMetinDugme(yazi: 'Tarayıcıdan indir', onTap: Guncelleme.tarayicidan),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              if (ilerleme != null) ...[
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(value: ilerleme > 0 ? ilerleme : null, minHeight: 6, backgroundColor: r.ic, color: Marka.mor),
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

/// Profil'deki "Uygulama güncellemesi" satırının sağ tarafı + dokununca denetleme.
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
              child: Text(b.surum.isEmpty ? 'Güncelleme hazır' : '${b.surum} hazır', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
    );
  }
}

String _baslik(GuncellemeBilgi b) => b.surum.isEmpty
    ? 'Google Play\'de yeni sürüm'
    : Guncelleme.magazadan.value
        ? 'App Store\'da yeni sürüm: ${b.surum}'
        : 'Yeni sürüm: ${b.surum}';

Future<void> guncellemeDenetle() async {
  if (Guncelleme.bulunan.value != null) {
    Guncelleme.kartGizli.value = false;
    return Guncelleme.baslat();
  }
  final var_ = await Guncelleme.bak(zorla: true);
  if (var_) {
    Guncelleme.kartGizli.value = false;
  } else if (Guncelleme.playMagaza && Guncelleme._playHata) {
    await Guncelleme._playSayfasi();
  } else {
    bildir('Uygulama güncel', mesaj: 'En son sürümü kullanıyorsun.');
  }
}

/// "Yeni sürüm hazır" penceresi (ortada). true = Şimdi güncelle.
Future<bool?> guncellemePenceresi(BuildContext context, GuncellemeBilgi b) {
  return showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Sonra',
    barrierColor: Colors.black.withValues(alpha: .55),
    transitionDuration: Duration(milliseconds: hareketAzalt(context) ? 0 : 260),
    pageBuilder: (ctx, _, _) => GuncellemePenceresi(b: b),
    transitionBuilder: (_, a, _, child) {
      final e = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
      return FadeTransition(opacity: e, child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(e), child: child));
    },
  );
}

class GuncellemePenceresi extends StatelessWidget {
  const GuncellemePenceresi({super.key, required this.b});
  final GuncellemeBilgi b;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final koyu = Theme.of(context).brightness == Brightness.dark;
    final notlar = b.notlar?.trim();
    final kaynak = b.surum.isEmpty
        ? 'Google Play'
        : Guncelleme.magazadan.value
            ? 'App Store'
            : null;
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Material(
              color: r.kart,
              borderRadius: BorderRadius.circular(26),
              clipBehavior: Clip.antiAlias,
              elevation: 0,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: koyu ? r.kenar : Marka.mor.withValues(alpha: .18)),
                ),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // Üst: marka geçişli şerit + simge
                  Container(
                    height: 112,
                    decoration: const BoxDecoration(gradient: Marka.hero),
                    alignment: Alignment.center,
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .14),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withValues(alpha: .28)),
                      ),
                      child: const Icon(Icons.system_update_rounded, color: Colors.white, size: 32),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 20, 22, 0),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('Yeni sürüm hazır', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: r.metin)),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(color: r.birincilYumusak, borderRadius: BorderRadius.circular(999)),
                        child: Text(
                          [if (b.surum.isNotEmpty) 'Sürüm ${b.surum}', ?kaynak].join(' · '),
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: r.birincil),
                        ),
                      ),
                      const SizedBox(height: 14),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 180),
                        child: SingleChildScrollView(
                          child: Text(
                            notlar?.isNotEmpty == true
                                ? notlar!
                                : 'Yeni özellikler, iyileştirmeler ve düzeltmeler içeriyor. Kesintisiz kullanım için güncellemeni öneririz.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 14, height: 1.45, color: r.soluk),
                          ),
                        ),
                      ),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
                    child: GradDugme(yazi: 'Şimdi güncelle', ikon: Icons.download_rounded, yukseklik: 52, onTap: () => Navigator.of(context).pop(true)),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Center(child: PaMetinDugme(yazi: 'Sonra', onTap: () => Navigator.of(context).pop(false))),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
