import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'ekranlar/ekran_klavyesi.dart';
import 'ekranlar/mali_bekleme.dart' show maliBeklemeAc, maliBeklemeAcik;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'app/hareket.dart';
import 'app/tema.dart';
import 'core/animasyonsuz.dart';
import 'core/ozel_gun_temasi.dart';
import 'core/pin_temasi.dart';
import 'core/uygulama_simgesi.dart';
import 'core/cizim_modu.dart';
import 'core/durum.dart';
import 'core/eski_windows.dart';
import 'core/gezgin_temizleyici.dart';
import 'ekranlar/acilis.dart';
import 'ekranlar/aktivasyon_ekrani.dart';
import 'ekranlar/bildirim_baloncuklari.dart';
import 'ekranlar/dogum_gunu.dart';
import 'ekranlar/kabuk.dart';
import 'ekranlar/kasa_hatirlatma.dart';
import 'ekranlar/musteri_ekrani_gorunumu.dart';
import 'core/gorsel_onbellek.dart';
import 'ekranlar/pin_ekrani.dart';
import 'ekranlar/ortak.dart';
import 'ekranlar/performans_gostergesi.dart';
import 'ekranlar/ust_bildirim.dart';

Future<void> main([List<String> args = const []]) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Zayıf / ekran kartsız Windows algılaması (müşteri ekranı süreci de kullanır).
  await CizimModu.kur();

  // MÜŞTERİ EKRANI (Windows): ana uygulama kendini `--musteri-ekrani --port=N` ile
  // ikinci kez açar; çalıştırıcı bu pencereyi ikinci monitöre tam ekran koyar.
  if (args.contains('--musteri-ekrani')) {
    OrtamDongusu.musteriEkrani = true;
    GorselOnbellek.ikinciEkran = true; // ayrı süreç: kendi görsel önbellek klasörü
    final port = int.tryParse(args.firstWhere((a) => a.startsWith('--port='), orElse: () => '').replaceFirst('--port=', ''));
    // 1.2.185: son şablon/marka/logo cihaz önbelleğinden — ilk kare doğru şablonla çizilir.
    final ilk = await musteriEkraniOnbellegi(args.firstWhere((a) => a.startsWith('--onbellek='), orElse: () => '').replaceFirst('--onbellek=', ''));
    runApp(MusteriEkraniUygulamasi(port: port, ilkVeri: ilk));
    return;
  }

  if (defaultTargetPlatform == TargetPlatform.android) {
    // POS tableti: sistem çubukları gizli, kaydırınca geçici görünür.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }
  // Kasa/mutfak ekranı uykuya geçmesin.
  WakelockPlus.enable().ignore();

  // "Tüm animasyonlar kapalı" (yalnız ana uygulama; müşteri ekranı süreci yukarıda döndü).
  await Animasyonsuz.kur();
  await OzelGunTemasi.kur(); // üst/alt bölüm teması: son bilinen
  await PinTemasi.kur(); // PIN ekranı teması: son bilinen (çevrimdışı / ilk kare)
  await UygulamaSimgesi.kur(); // özel gün simgesi + açılış logosu: son bilinen yanıt
  await eskiWindowsHazirla();
  // Tema tercihi ve durum kurulumu birbirini beklemez (açılış süresi).
  final tema = temaYukle();
  final durum = await UygulamaDurumu.kur();
  await tema;
  runApp(BamBumPosUygulamasi(durum: durum));
  EkranKlavyesi.kurGenel(); // dokunmatik kasada her yazı alanında ekran klavyesi
  durum.baslat();
}

class BamBumPosUygulamasi extends StatefulWidget {
  const BamBumPosUygulamasi({super.key, required this.durum});
  final UygulamaDurumu durum;

  @override
  State<BamBumPosUygulamasi> createState() => _BamBumPosUygulamasiState();
}

class _BamBumPosUygulamasiState extends State<BamBumPosUygulamasi> {
  late final AppLifecycleListener _yasam;
  final _gezgin = GlobalKey<NavigatorState>();
  late final GezginTemizleyici _temizleyici;

  @override
  void initState() {
    super.initState();
    _temizleyici = GezginTemizleyici(
      dinle: widget.durum,
      calismada: () => widget.durum.asama == Asama.calisma,
      gezgin: _gezgin,
    );
    _yasam = AppLifecycleListener(
      onResume: widget.durum.onPlanaGeldi,
      // ÇEREZLER DİSKE (2026-10-30): arka plana geçerken / kapanırken bekleyen
      // çerez yazmaları bitirilir (yazma zaten atomik; bu son durumu da korur).
      onHide: _diskeYaz,
      onPause: _diskeYaz,
      onDetach: _diskeYaz,
      // Masaüstü: pencere kapatılınca önce yazmalar biter, sonra çıkılır (en çok 2 sn).
      onExitRequested: () async {
        try {
          await widget.durum.api.diskeYaz().timeout(const Duration(seconds: 2));
        } catch (_) {}
        return AppExitResponse.exit;
      },
    );
    HardwareKeyboard.instance.addHandler(_tus);
    widget.durum.api.maliOdemeSuruyor = _surenOdemeyiGoster;
  }

  /// DEVAM EDEN ÖDEME (2026-12-09): adisyonda mali cihazda süren ödeme varken yeni ödeme
  /// denenince (bu ya da başka cihazdan başlatılmış) o ödemenin canlı penceresi açılır.
  void _surenOdemeyiGoster(Map<String, dynamic> a) {
    final id = (a['id'] as num?)?.toInt();
    if (id == null || maliBeklemeAcik) return;
    // Hata bildirimi çağıran ekranda gösterilir; pencere bir sonraki karede üstüne açılır.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _gezgin.currentState?.overlay?.context;
      if (c == null || !c.mounted || maliBeklemeAcik) return;
      unawaited(maliBeklemeAc(
        c,
        odemeIdleri: [id],
        tutarMinor: (a['amount_minor'] as num?)?.toInt(),
        yontem: a['yontem']?.toString(),
        altBaslik: 'Bu adisyonda süren ödeme',
        aciklama: 'Bu adisyonda mali cihazda süren bir ödeme var. Sonucu gelince yeni ödeme alabilirsiniz.',
      ));
    });
  }

  void _diskeYaz() => widget.durum.api.diskeYaz().ignore();

  bool _tus(KeyEvent _) {
    widget.durum.etkinlik();
    return false;
  }

  @override
  void dispose() {
    _yasam.dispose();
    _temizleyici.dispose();
    HardwareKeyboard.instance.removeHandler(_tus);
    super.dispose();
  }

  Widget _kok(Widget? child) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          widget.durum.etkinlik();
          OrtamDongusu.etkilesim();
        },
        onPointerMove: (_) {
          widget.durum.etkinlik();
          OrtamDongusu.etkilesim();
        },
        onPointerHover: (_) => widget.durum.etkinlik(),
        onPointerSignal: (_) {
          widget.durum.etkinlik();
          OrtamDongusu.etkilesim();
        },
        child: Stack(children: [
          ?child,
          BildirimBaloncuklari(merkez: widget.durum.bildirim),
          KasaHatirlatma(durum: widget.durum),
          UstBildirim(durum: widget.durum),
          // Doğum günü kutlaması: her şeyin üstünde (PIN girişinden hemen sonra).
          DogumGunuKatmani(durum: widget.durum),
          // Gizli tanı: kare/sn ve etkin süs döngüsü (Akıcılık › Performans göstergesi).
          const PerformansGostergesi(),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return DurumKapsami(
      durum: widget.durum,
      child: ListenableBuilder(
        listenable: Listenable.merge([koyuTema, Animasyonsuz.etkin]),
        builder: (context, _) => MaterialApp(
          navigatorKey: _gezgin,
          title: 'BamBumPOS',
          debugShowCheckedModeBanner: false,
          themeAnimationDuration: Hareket.sure(kThemeAnimationDuration),
          theme: Animasyonsuz.acik ? Animasyonsuz.temaUyarla(temaKur()).copyWith(pageTransitionsTheme: posSayfaGecisleri(aninda: true)) : temaKur(),
          locale: const Locale('tr', 'TR'),
          supportedLocales: const [Locale('tr', 'TR')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          // Bildirim baloncukları her ekranın (adisyon dahil) üstünde.
          // Dinleyici her dokunuşu "etkinlik" sayar (boşta kilit sayacı).
          // ANİMASYONSUZ (2026-12-23): kapsam + disableAnimations; ağaç açık/kapalı aynı.
          builder: (context, child) => ValueListenableBuilder<bool>(
            valueListenable: CizimModu.hafif,
            builder: (context, hafif, _) => AnimasyonsuzKapsami.sar(context, acik: Animasyonsuz.acik, hafif: hafif, child: _kok(child)),
          ),
          // Açılış perdesi bütün aşamaların üstünde oynar, oturum denetimi
          // bitince açılır; aşamalar arası geçiş asamaGecisi ile.
          home: ListenableBuilder(
            listenable: widget.durum,
            builder: (context, _) => AcilisKatmani(
              hazir: widget.durum.asama != Asama.acilis,
              surum: widget.durum.surum,
              child: AnimatedSwitcher(
              duration: Hareket.sure(Hareket.uzun),
              reverseDuration: Hareket.sure(Hareket.uzun),
              switchInCurve: Curves.linear,
              transitionBuilder: asamaGecisi,
              child: switch (widget.durum.asama) {
                Asama.acilis => ColoredBox(key: const ValueKey('acilis'), color: Renk.zemin, child: const SizedBox.expand()),
                Asama.baglantiYok => BaglantiBekleniyor(key: const ValueKey('baglanti'), mesaj: widget.durum.sonHata),
                Asama.aktivasyon => const AktivasyonEkrani(key: ValueKey('aktivasyon')),
                Asama.pin => const PinEkrani(key: ValueKey('pin')),
                // Cihaz/istasyon değişirse kabuk sıfırdan kurulsun.
                Asama.calisma => Kabuk(key: ValueKey('kabuk-${widget.durum.oturum?.cihazId}-${widget.durum.oturum?.istasyon}')),
              },
            ),
            ),
          ),
        ),
      ),
    );
  }
}

/// MÜŞTERİ EKRANI (Android çift ekranlı POS): presentation_displays ikinci ekranda
/// bu girişi çalıştırır. Oturum kurulmaz; veri ana ekrandan kanal ile gelir.
@pragma('vm:entry-point')
void secondaryDisplayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  GorselOnbellek.ikinciEkran = true;
  runApp(const MusteriEkraniUygulamasi());
}
