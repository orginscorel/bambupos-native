// BAMBUM CUSTOMER DISPLAY — müşteri ekranı görünümü (web Pages/Panel/MusteriEkran/Index.vue birebir).
// İkinci ekranda ayrı bir Flutter motorunda çalışır (Windows: ikinci süreç; Android:
// Presentation). Oturum/durum kurulmaz; veri yalnız ana ekrandan gelir.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app/hareket.dart';
import 'istah_susu.dart';
import '../core/bicim.dart';
import '../core/ekran_bilgisi.dart';
import '../core/kalici_dosya.dart';
import '../core/ozel_gun_temasi.dart';
import '../core/pin_temasi.dart';
import '../core/sadakat_qr.dart' show sadakatMaske;
import 'isletme_logosu.dart';
import 'ozel_gun_katmani.dart';
import 'reklam_video.dart';
import 'urun_gorseli.dart';

/// EN-BOY TELAFİSİ: [oran] (fiziksel genişlik/yükseklik) pencere oranından %3'ten fazla
/// farklıysa [child] fiziksel oranlı mantıksal tuvalde düzenlenir ve pencereye
/// anizotropik (x ≠ y) ölçekle yayılır. Yazı/şekiller vektörel çizildiği için keskin kalır.
class EnBoyTelafisi extends StatelessWidget {
  const EnBoyTelafisi({super.key, required this.oran, required this.child});
  final double? oran;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, k) {
        final t = enBoyTuvali(k.biggest, oran);
        if (t == null) return child;
        final mq = MediaQuery.of(context);
        return SizedBox(
          width: k.maxWidth,
          height: k.maxHeight,
          child: FittedBox(
            fit: BoxFit.fill,
            alignment: Alignment.topLeft,
            child: SizedBox(width: t.width, height: t.height, child: MediaQuery(data: mq.copyWith(size: t), child: child)),
          ),
        );
      });
}

/// Ana sürecin yazdığı açılış önbelleğini okur (Windows ikinci süreç, runApp'ten önce):
/// {durum: bos, marka, logo, ayar, kunye, ekran, ek}. Logo disk önbelleğinden belleğe alınır.
/// Dosya yok / bozuksa null (perde → ilk paket).
Future<Map<String, dynamic>?> musteriEkraniOnbellegi(String yol) async {
  if (yol.isEmpty) return null;
  try {
    final ham = await AtomikDosya.oku(yol, gecerli: AtomikDosya.jsonMu);
    if (ham == null) return null;
    final v = (jsonDecode(ham) as Map).cast<String, dynamic>();
    final logo = v['logo'];
    if (logo is String && logo.isNotEmpty) await IsletmeLogosu.onIsit(logo).timeout(const Duration(seconds: 1), onTimeout: () {});
    return {...v, 'durum': 'bos', 'kalemler': const <Object>[]};
  } catch (_) {
    return null;
  }
}

/// Windows: `--port=N` ile ana sürecin yerel WebSocket'ine bağlanır.
/// Android: presentation_displays motor kanalından ("DataTransfer") dinler.
class MusteriEkraniUygulamasi extends StatelessWidget {
  const MusteriEkraniUygulamasi({super.key, this.port, this.ilkVeri});
  final int? port;

  /// Başlangıç verisi: Windows ikinci süreçte cihaz önbelleğindeki son hal (şablon, marka,
  /// logo, künye; `--onbellek=`), testlerde ekran verisi.
  final Map<String, dynamic>? ilkVeri;

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Müşteri ekranı',
        theme: ThemeData(fontFamily: 'Poppins', brightness: Brightness.light, useMaterial3: true),
        home: _MusteriEkrani(port: port, ilkVeri: ilkVeri),
      );
}

class _MusteriEkrani extends StatefulWidget {
  const _MusteriEkrani({this.port, this.ilkVeri});
  final int? port;
  final Map<String, dynamic>? ilkVeri;
  @override
  State<_MusteriEkrani> createState() => _MusteriEkraniState();
}

class _MusteriEkraniState extends State<_MusteriEkrani> with TickerProviderStateMixin {
  /* v4 görünüm animasyonları (web Index.vue): bulut zemin, nefes alan logo,
     teşekkür tiki + konfeti, yeni kalemde liste en alta kayar. */
  late final AnimationController _bulut = AnimationController(vsync: this, duration: const Duration(seconds: 30));
  late final AnimationController _nefes = AnimationController(vsync: this, duration: const Duration(milliseconds: 2500));
  // Süs döngüleri: zayıf bilgisayarda 20 karede (OrtamDongusu), diğerlerinde aynen 60.
  late final _ortam = [OrtamDongusu(_bulut, gidisDonus: true), OrtamDongusu(_nefes, gidisDonus: true), OrtamDongusu(_sahne)];
  late final AnimationController _tesekkurA = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));
  /* KARŞILAMA v5 "sahne" (2026-12-16, web birebir): parçacıklar + sinyal dalgaları +
     yörüngeler tek CustomPainter'da, süre kronometreden (döngü sınırında sıçrama yok). */
  late final AnimationController _sahne = AnimationController(vsync: this, duration: const Duration(seconds: 1));
  // ÇAPRAZ SATIŞ v2 öneri sahnesi (web .pk): giriş (kademeli), kart parıltısı, logo nefesi.
  late final AnimationController _pkGiris = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
  late final AnimationController _pkParilti = AnimationController(vsync: this, duration: const Duration(milliseconds: 4600));
  late final AnimationController _pkNefes = AnimationController(vsync: this, duration: const Duration(milliseconds: 2100));
  late final _pkOrtam = [OrtamDongusu(_pkParilti), OrtamDongusu(_pkNefes, gidisDonus: true)];
  String? _pkAnahtar;
  final Stopwatch _sahneSaat = Stopwatch()..start();
  Timer? _karsilamaZaman;
  int _karsilamaTik = 0;
  final ScrollController _liste = ScrollController();
  int _kalemSayisi = 0;
  Timer? _saat;
  int _sonDakika = DateTime.now().minute;
  // Reklam tam ekranı örterken arkadaki sahne çizilmez (1.2.185).
  bool _sahneBekliyor = false;
  // Video oynayıp alanı tamamen örttüğünde arkasındaki bulanık kapak çizilmez.
  bool _videoOrttu = false;
  late Map<String, dynamic> _d = widget.ilkVeri ?? const {'durum': 'bos'};
  // İLK KARE PERDESİ (1.2.185): hiç veri (önbellek / ana ekran paketi) yokken şablonsuz
  // varsayılan düzen çizilmez — kavis zemin rengi görünür, ilk paket gelince içerik belirir.
  late bool _veriGeldi = widget.ilkVeri != null;
  Timer? _perdeSure;
  WebSocket? _soket;
  Timer? _yeniden;
  Timer? _tesekkur;
  DateTime _sonBag = DateTime.now();

  /* Reklam + ürün görselleri (2026-12-14): ana ekran 'ek' paketiyle gönderir
     (yalnız değişince); sepet boşken gecikmeden sonra sırayla döner. */
  Map<String, dynamic> _ek = const {};
  Timer? _reklamBekle;
  Timer? _gorselSure;
  bool _reklamda = false;
  int _reklamI = 0;
  int _reklamTur = 0;
  static const _kanal = MethodChannel('presentation_displays_plugin_engine');

  @override
  void initState() {
    super.initState();
    for (final o in _ortam) {
      o.baslat();
    }
    _pkDenetle(_d);
    // Ana ekran hiç yanıt vermezse (eski sürüm vb.) perde en çok 3 sn kalır.
    if (!_veriGeldi) {
      _perdeSure = Timer(const Duration(seconds: 3), () {
        if (mounted && !_veriGeldi) setState(() => _veriGeldi = true);
      });
    }
    // Üst saat dakika gösterir: 15 sn'de bir bakılır, yalnız dakika değişince çizilir (1.2.185).
    _saat = Timer.periodic(const Duration(seconds: 15), (_) {
      final dk = DateTime.now().minute;
      if (!mounted || dk == _sonDakika) return;
      _sonDakika = dk;
      setState(() {});
    });
    _karsilamaZaman = Timer.periodic(const Duration(milliseconds: 4500), (_) {
      if (!mounted || _d['durum'] == 'odendi' || (_d['kalemler'] as List? ?? const []).isNotEmpty) return;
      if (_reklamda || !_goster('nefes')) return;
      setState(() => _karsilamaTik++);
    });
    if (widget.ilkVeri?['durum'] == 'odendi') _tesekkurA.forward(from: 0);
    // İlk açılışta da son kalem görünür olsun (liste en alta).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_liste.hasClients) _liste.jumpTo(_liste.position.maxScrollExtent);
    });
    final ek = widget.ilkVeri?['ek'];
    if (ek is Map) {
      _ek = ek.cast<String, dynamic>();
      WidgetsBinding.instance.addPostFrameCallback((_) => _reklamDenetle());
    }
    if (widget.port != null) {
      _baglan();
    } else {
      _kanal.setMethodCallHandler((c) async {
        if (c.method == 'DataTransfer') _al(c.arguments);
        return null;
      });
    }
  }

  @override
  void dispose() {
    _yeniden?.cancel();
    _perdeSure?.cancel();
    _tesekkur?.cancel();
    _reklamBekle?.cancel();
    _gorselSure?.cancel();
    _soket?.close();
    _saat?.cancel();
    _karsilamaZaman?.cancel();
    for (final o in _ortam) {
      o.durdur();
    }
    for (final o in _pkOrtam) {
      o.durdur();
    }
    _pkGiris.dispose();
    _pkParilti.dispose();
    _pkNefes.dispose();
    _sahne.dispose();
    _sahneSaat.stop();
    _bulut.dispose();
    _nefes.dispose();
    _tesekkurA.dispose();
    _liste.dispose();
    super.dispose();
  }

  Future<void> _baglan() async {
    try {
      final s = await WebSocket.connect('ws://127.0.0.1:${widget.port}');
      if (!mounted) {
        s.close().ignore();
        return;
      }
      _soket = s;
      _sonBag = DateTime.now();
      s.listen(_al, onDone: _koptu, onError: (_) => _koptu());
    } catch (_) {
      _koptu();
    }
  }

  /// Ana uygulama kapandıysa (bağlantı 8 sn dönmüyorsa) müşteri ekranı da kapanır.
  void _koptu() {
    _soket = null;
    if (!mounted) return; // dispose sonrası kapanan soket yeniden bağlanma kurmasın
    if (DateTime.now().difference(_sonBag) > const Duration(seconds: 8)) exit(0);
    _yeniden = Timer(const Duration(seconds: 1), _baglan);
  }

  void _al(dynamic ham) {
    try {
      final m = (ham is String ? jsonDecode(ham) : ham) as Map;
      if (m['kapat'] == true && widget.port != null) exit(0);
      _sonBag = DateTime.now();
      if (!mounted) return;
      // Yeniden yayın (3 sn) aynı içerikse dokunma (teşekkür süresi sıfırlanmasın).
      final ozet = jsonEncode({for (final e in m.entries) if (e.key != 'ts' && e.key != 'ek') '${e.key}': e.value});
      // Ana süreç henüz ek (şablon/reklam) almadıysa boş ek, önbellekten gelen şablonu silmesin.
      if (m['ek'] is Map && (m['ek'] as Map).isEmpty && _ek.isNotEmpty) m.remove('ek');
      final ekVar = m['ek'] is Map;
      if (!_veriGeldi) {
        _veriGeldi = true;
        _perdeSure?.cancel();
        if (ozet == _sonOzet && !ekVar) setState(() {});
      }
      if (ozet == _sonOzet && !ekVar) return;
      _sonOzet = ozet;
      if (m['durum'] == 'odendi' && _d['durum'] != 'odendi') _tesekkurA.forward(from: 0);
      final yeniSayi = (m['kalemler'] as List?)?.length ?? 0;
      if (yeniSayi > _kalemSayisi) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_liste.hasClients) _liste.animateTo(_liste.position.maxScrollExtent, duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
        });
      }
      _kalemSayisi = yeniSayi;
      // Sahne hazırlığı hata verse bile içerik güncellenir (ekran eski halde takılı kalmasın).
      try {
        _pkDenetle(m);
      } catch (e) {
        debugPrint('müşteri ekranı sahne: $e');
      }
      setState(() {
        _d = m.cast<String, dynamic>();
        final ek = m['ek'];
        if (ek is Map) _ek = ek.cast<String, dynamic>();
      });
      _tesekkur?.cancel();
      if (m['durum'] == 'odendi') {
        final sn = _i(_ayar['tesekkur_sn']);
        _tesekkur = Timer(Duration(seconds: sn == 0 ? 6 : sn.clamp(3, 30)), () {
          if (mounted) setState(() => _d = {..._d, 'durum': 'bos'});
          _reklamDenetle();
        });
      }
      _reklamDenetle();
    } catch (e) {
      debugPrint('müşteri ekranı veri: $e');
    }
  }

  /// Öneri sahnesi: yeni ürün için girişi baştan oynat; kalkınca süs döngüleri durur.
  void _pkDenetle(Map m) {
    final pen = m['oneri_pencere'];
    final pk = pen is Map && (pen['oneriler'] as List?)?.isNotEmpty == true ? '${(pen['tetik'] as Map?)?['ad'] ?? ''}' : null;
    if (pk == _pkAnahtar) return;
    _pkAnahtar = pk;
    if (pk != null) {
      _pkGiris.forward(from: 0);
      for (final o in _pkOrtam) {
        o.baslat();
      }
    } else {
      for (final o in _pkOrtam) {
        o.durdur();
      }
    }
  }

  static int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
  String _sonOzet = '';

  /// Seçenek penceresi önerileri (tezgâhta ürün seçilirken canlı; web .pk birebir).
  Map? get _penOneri {
    final p = _d['oneri_pencere'];
    return p is Map && (p['oneriler'] as List?)?.isNotEmpty == true ? p : null;
  }

  Widget _gorselKutu(String ad, String? url, double en, double boy, double r, double harfBoy) {
    final g = (url != null && url.isNotEmpty) ? url : _urunGorseli(ad);
    final harf = Container(
      alignment: Alignment.center,
      color: _renk(ad),
      child: Text(ad.isEmpty ? '?' : ad.characters.first.toUpperCase(), style: TextStyle(fontSize: harfBoy, fontWeight: FontWeight.w800, color: Colors.white)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(r),
      child: SizedBox(
        width: en,
        height: boy,
        child: g == null ? harf : ColoredBox(color: _c('gorsel_zemin', 0xFFF1F0EC), child: UrunGorseli(g, yedek: harf, onbellekGenislik: _cw(math.max(en, boy)))),
      ),
    );
  }

  static const _yildiz = Icons.auto_awesome_rounded;

  Color get _vurgu => _c('vurgu', 0xFFF97316);

  /// Teklif ikram mı (tür ikram ya da yeni fiyat 0)?
  static bool _ikram(Map t) => t['tur'] == 'ikram' || (t['yeni_fiyat_minor'] is num && (t['yeni_fiyat_minor'] as num) == 0);

  /// Kademeli giriş: [bas]..[bas+sure] (sn) aralığında 0→1 (web pkGel / pkKart).
  Widget _pkBelir(double bas, double sure, double em, Widget c, {double kayma = 1.6, double olcek = .97, Curve egri = Curves.easeOutCubic}) {
    final a = CurvedAnimation(parent: _pkGiris, curve: Interval((bas / 1.2).clamp(0, 1), ((bas + sure) / 1.2).clamp(0, 1), curve: egri));
    return AnimatedBuilder(
      animation: a,
      builder: (_, ch) {
        final v = a.value;
        return Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(offset: Offset(0, (1 - v) * kayma * em), child: Transform.scale(scale: olcek + (1 - olcek) * v, child: ch)),
        );
      },
      child: c,
    );
  }

  Widget _pkHarf(String ad, double yazi) => DecoratedBox(
        decoration: BoxDecoration(gradient: LinearGradient(colors: [Color.lerp(_renk(ad), Colors.white, .18)!, _renk(ad)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
        child: Center(child: Text(ad.isEmpty ? '?' : ad.characters.first.toUpperCase(), style: TextStyle(fontSize: yazi, fontWeight: FontWeight.w800, color: Colors.white.withValues(alpha: .95)))),
      );

  Widget _pkGorsel(String ad, String? url, double yazi) {
    final g = (url != null && url.isNotEmpty) ? url : _urunGorseli(ad);
    final harf = _pkHarf(ad, yazi);
    return g == null ? harf : ColoredBox(color: _c('gorsel_zemin', 0xFFF1F0EC), child: UrunGorseli(g, yedek: harf, onbellekGenislik: _cw(18 * yazi)));
  }

  List<BoxShadow> _pkGolge(double em, {double a = .28}) => [BoxShadow(color: Color.fromRGBO(15, 23, 42, a), blurRadius: 2.4 * em, spreadRadius: -1.4 * em, offset: Offset(0, 1.2 * em))];

  /// ÇAPRAZ SATIŞ v2 (web .pk birebir): tam ekran öneri sahnesi — üstte işletme logosu (nefes),
  /// seçilen ürün büyük, öneriler sırayla belirir + parıltı; seçilen kart tik + vurgu.
  /// Yalnız dönüşüm/saydamlık animasyonu; bulanıklık yok. Hareket azaltılmışsa süsler kapalı.
  Widget _oneriKatmani(Map p, double em0, Size alan) {
    final azHareket = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (azHareket && _pkGiris.value < 1) _pkGiris.value = 1;
    final dikey = alan.width <= alan.height;
    final em = dikey ? (math.min(alan.width * .0205, alan.height * .012)).clamp(14.0, 30.0) * _olcek : em0;
    final tetik = (p['tetik'] as Map?) ?? const {};
    final tad = '${tetik['ad'] ?? ''}';
    final tf = _i(tetik['fiyat_minor']);
    final l = (p['oneriler'] as List).whereType<Map>().toList();
    final n = l.length;
    final marka = '${_d['marka'] ?? ''}'.trim();
    final logoVar = '${_d['logo'] ?? ''}'.isNotEmpty;
    // v5 KURUMSAL (2026-12-22, web .pk--kv birebir): kavis şablonunda PIN/müşteri ekranı v5 dili —
    // çivit zemin + kavisli panel, solda logo halkası ve seçilen ürün, sağda beyaz kartta öneriler;
    // vurgular çivit→mor degrade, fiyatlar hap içinde. Klasik şablon eski görünümde kalır.
    final kv = _kavis;
    final kvGrad = LinearGradient(colors: [_c('kavis_1', 0xFF6366F1), _c('kavis_2', 0xFF7C3AED)]);
    final vurguRenk = kv ? _c('kavis_2', 0xFF7C3AED) : _vurgu;
    Widget gradYazi(String y, TextStyle st) => ShaderMask(
          shaderCallback: (b) => kvGrad.createShader(b),
          blendMode: BlendMode.srcIn,
          child: Text(y, style: st.copyWith(color: Colors.white)),
        );
    Widget fiyatYazi(String y, {bool ikramMi = false, double boy = 1.3}) => kv
        ? Container(
            padding: EdgeInsets.symmetric(horizontal: .75 * em, vertical: .22 * em),
            decoration: BoxDecoration(color: ikramMi ? _vurgu.withValues(alpha: .12) : _markaAcik, borderRadius: BorderRadius.circular(999)),
            child: Text(y, style: TextStyle(fontSize: (boy - .1) * em, fontWeight: FontWeight.w800, color: ikramMi ? _vurgu : _marka, fontFeatures: _tab)),
          )
        : Text(y, style: TextStyle(fontSize: boy * em, fontWeight: FontWeight.w800, color: ikramMi ? _vurgu : _marka));

    // Üst: logo (nefes) + işletme adı
    final logoKutu = Container(
      height: 4.4 * em,
      constraints: BoxConstraints(minWidth: 4.4 * em),
      padding: EdgeInsets.all(.5 * em),
      decoration: BoxDecoration(color: _kart, borderRadius: BorderRadius.circular(1.2 * em), border: Border.all(color: _cizgi), boxShadow: _pkGolge(em, a: .18)),
      child: logoVar
          ? _logo(3.4 * em, .8 * em, 1.4 * em, beyazZemin: false)
          : Padding(padding: EdgeInsets.symmetric(horizontal: .6 * em), child: Center(widthFactor: 1, child: Text(marka.isEmpty ? 'BamBumPOS' : marka, style: TextStyle(fontSize: 1.5 * em, fontWeight: FontWeight.w800, letterSpacing: -.02 * 1.5 * em, color: _ink)))),
    );
    // v5: beyaz yuvarlak logo + halkalar (kv-lg), altında işletme adı beyaz.
    final kvLogo = Column(mainAxisSize: MainAxisSize.min, children: [
      AnimatedBuilder(
        animation: _pkNefes,
        builder: (_, c) => Transform.scale(scale: azHareket ? 1 : 1 + .03 * Curves.easeInOut.transform(_pkNefes.value), child: c),
        child: Container(
          width: 6.4 * em,
          height: 6.4 * em,
          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, boxShadow: [
            BoxShadow(color: const Color(0x29FFFFFF), spreadRadius: .5 * em),
            BoxShadow(color: const Color(0x12FFFFFF), spreadRadius: 1.1 * em),
            BoxShadow(color: const Color(0x730A0828), blurRadius: 3 * em, offset: Offset(0, 1.4 * em)),
          ]),
          clipBehavior: Clip.antiAlias,
          child: _logo(6.4 * em, 3.2 * em, 2.7 * em),
        ),
      ),
      if (marka.isNotEmpty) ...[
        SizedBox(height: 1.1 * em),
        Text(marka, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 1.6 * em, fontWeight: FontWeight.w800, letterSpacing: -.02 * 1.6 * em, color: Colors.white)),
      ],
    ]);
    final ust = Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      azHareket
          ? logoKutu
          : AnimatedBuilder(animation: _pkNefes, builder: (_, c) => Transform.scale(scale: 1 + .045 * Curves.easeInOut.transform(_pkNefes.value), child: c), child: logoKutu),
      if (logoVar && marka.isNotEmpty) ...[SizedBox(width: .9 * em), Text(marka, style: TextStyle(fontSize: 1.2 * em, fontWeight: FontWeight.w700, color: _ikinci))],
    ]);

    // Seçilen ürün
    Widget anaMetin(double adBoy) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('SEÇİMİNİZ', style: TextStyle(fontSize: .95 * em, fontWeight: FontWeight.w700, letterSpacing: .08 * em, color: _soluk)),
          Text(tad, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: adBoy * em, fontWeight: FontWeight.w800, letterSpacing: -.025 * adBoy * em, height: 1.1)),
          if (tf > 0) ...[
            if (kv) SizedBox(height: .4 * em),
            kv ? fiyatYazi(para(tf), boy: 1.5) : Text(para(tf), style: TextStyle(fontSize: 1.5 * em, fontWeight: FontWeight.w800, color: _marka)),
          ],
        ]);
    Widget anaKart(double genislik) {
      final g = ClipRRect(borderRadius: BorderRadius.circular(1.4 * em), child: SizedBox.square(dimension: dikey ? 13 * em : genislik - 2.4 * em, child: _pkGorsel(tad, tetik['gorsel'] as String?, 4 * em)));
      return Container(
        width: genislik,
        padding: EdgeInsets.all(1.2 * em),
        decoration: kv
            ? BoxDecoration(color: _kart, borderRadius: BorderRadius.circular(1.6 * em), boxShadow: const [BoxShadow(color: Color(0x590A0828), blurRadius: 40, spreadRadius: -12, offset: Offset(0, 18))])
            : BoxDecoration(color: _kart, borderRadius: BorderRadius.circular(2 * em), border: Border.all(color: _cizgi), boxShadow: _pkGolge(em, a: .3)),
        child: dikey
            ? Row(children: [g, SizedBox(width: 1.6 * em), Expanded(child: anaMetin(2.6))])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [g, SizedBox(height: 1.2 * em), Padding(padding: EdgeInsets.symmetric(horizontal: .4 * em), child: anaMetin(2.1))]),
      );
    }

    // Başlık
    final bas = Column(crossAxisAlignment: dikey ? CrossAxisAlignment.center : CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: EdgeInsets.fromLTRB(.75 * em, .35 * em, .95 * em, .35 * em),
        decoration: BoxDecoration(
          color: kv ? null : _vurgu,
          gradient: kv ? kvGrad : null,
          borderRadius: BorderRadius.circular(999),
          boxShadow: [BoxShadow(color: vurguRenk.withValues(alpha: .45), blurRadius: 1.2 * em, spreadRadius: -.4 * em, offset: Offset(0, .5 * em))],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          azHareket
              ? Icon(Icons.auto_awesome_rounded, size: 1.15 * em, color: Colors.white)
              : AnimatedBuilder(
                  animation: _pkNefes,
                  builder: (_, c) => Transform.rotate(angle: .31 * _pkNefes.value, child: Transform.scale(scale: 1 + .18 * _pkNefes.value, child: c)),
                  child: Icon(Icons.auto_awesome_rounded, size: 1.15 * em, color: Colors.white),
                ),
          SizedBox(width: .45 * em),
          Text(kv ? 'ÖNERİMİZ' : 'Önerimiz', style: TextStyle(fontSize: em * (kv ? .9 : 1), fontWeight: FontWeight.w800, letterSpacing: (kv ? .12 : .02) * em, color: Colors.white)),
        ]),
      ),
      SizedBox(height: .5 * em),
      Text.rich(
        TextSpan(children: [
          const TextSpan(text: 'Bu ürünün yanında '),
          kv
              ? WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: gradYazi('bu da gider', TextStyle(fontSize: (dikey ? 3.3 : 3.4) * em, fontWeight: FontWeight.w800, letterSpacing: -.035 * 3.4 * em, height: 1.04)),
                )
              : TextSpan(text: 'bu da gider', style: TextStyle(color: _marka)),
        ]),
        textAlign: dikey ? TextAlign.center : TextAlign.start,
        style: TextStyle(fontSize: (dikey ? 3.3 : 3.4) * em, fontWeight: FontWeight.w800, letterSpacing: -.035 * 3.4 * em, height: 1.04, color: _ink),
      ),
      SizedBox(height: .3 * em),
      Text('Kasiyerimize söylemeniz yeterli, hemen ekleyelim.', style: TextStyle(fontSize: 1.5 * em, fontWeight: FontWeight.w600, color: _ikinci)),
    ]);

    // Öneri kartı
    Widget kart(Map o, int i, double w) {
      final ad = '${o['ad'] ?? ''}';
      final on = o['secili'] == true;
      final t = o['teklif'] is Map ? o['teklif'] as Map : null;
      // Teklif (web 0.38.86): yeni fiyat yalnız öneriye uygulanan fiyat teklifinde gelir;
      // tetik ikram/fiyatında öneri fiyatı değişmez, rozet "<Tetik> İKRAM" olur.
      final fiyat = _i(o['fiyat_minor']);
      final yeni = t != null && t['yeni_fiyat_minor'] is num ? _i(t['yeni_fiyat_minor']) : fiyat;
      final eski = t != null && t['eski_fiyat_minor'] is num && t['yeni_fiyat_minor'] is num ? _i(t['eski_fiyat_minor']) : 0;
      final ikram = t != null && t['yeni_fiyat_minor'] is num && yeni == 0;
      final rozet = t == null ? '' : ('${t['rozet'] ?? ''}'.trim().isNotEmpty ? '${t['rozet']}' : (_ikram(t) ? 'İKRAM' : 'FIRSAT'));
      final oran = n > 4 ? 9 / 16 : ((dikey && n == 3) ? 1.0 : .75);
      final gw = w - 1.6 * em;
      Widget gorsel = ClipRRect(
        borderRadius: BorderRadius.circular(1.1 * em),
        child: SizedBox(
          width: gw,
          height: gw * oran,
          child: Stack(fit: StackFit.expand, children: [
            _pkGorsel(ad, o['gorsel'] as String?, 3 * em),
            if (!azHareket) IstahSusu(tur: istahTuru(ad), animasyon: _pkParilti, kayma: i * .23),
            if (!azHareket && !on)
              AnimatedBuilder(
                animation: _pkParilti,
                builder: (_, c) {
                  // 4.6 sn döngü, karta göre kaydırılmış; %62–86 arası soldan sağa geçiş (web pkParilti).
                  final v = (_pkParilti.value - i * .076) % 1;
                  final x = v < .62 ? -1.6 : (v > .86 ? 3.3 : -1.6 + (v - .62) / .24 * 4.9);
                  return Transform.translate(offset: Offset(x * gw * .45, 0), child: c);
                },
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Transform(
                    transform: Matrix4.skewX(-.21),
                    child: Container(
                      width: gw * .45,
                      decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0x00FFFFFF), Color(0x8CFFFFFF), Color(0x00FFFFFF)])),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      );
      // Teklif şeridi görselin ALTINDA (2026-12-27): görselin üstüne binip ürünü örtüyordu.
      final Widget? teklifSerit = t == null
          ? null
          : Container(
                  width: gw,
                  padding: EdgeInsets.all(.5 * em),
                  decoration: BoxDecoration(color: const Color(0x0A0F172A), borderRadius: BorderRadius.circular(.9 * em)),
                  child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: .6 * em, runSpacing: .3 * em, children: [
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: .7 * em, vertical: .25 * em),
                      decoration: BoxDecoration(color: kv ? null : _vurgu, gradient: kv ? kvGrad : null, borderRadius: BorderRadius.circular(.6 * em)),
                      child: Text(rozet, style: TextStyle(fontSize: .95 * em, fontWeight: FontWeight.w800, letterSpacing: .06 * em, color: Colors.white)),
                    ),
                    if ('${t['metin'] ?? ''}'.trim().isNotEmpty) Text('${t['metin']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: em, fontWeight: FontWeight.w700, height: 1.2)),
                  ]),
                );
      final govde = Container(
        width: w,
        padding: EdgeInsets.fromLTRB(.8 * em, .8 * em, .8 * em, 1.1 * em),
        decoration: BoxDecoration(
          color: _kart,
          borderRadius: BorderRadius.circular((kv ? 1.3 : 1.6) * em),
          border: Border.all(color: on ? _marka : (kv ? const Color(0xFFE4E7F1) : _cizgi), width: on ? .22 * em : 1),
          boxShadow: on ? [BoxShadow(color: _marka.withValues(alpha: .4), blurRadius: 3 * em, spreadRadius: -1.4 * em, offset: Offset(0, 1.6 * em))] : _pkGolge(em),
        ),
        child: Stack(clipBehavior: Clip.none, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            gorsel,
            if (teklifSerit != null) ...[SizedBox(height: .6 * em), teklifSerit],
            SizedBox(height: .85 * em),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: .35 * em),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Wrap(spacing: .4 * em, runSpacing: .3 * em, children: [
                  IstahCipi(tur: istahTuru(ad), em: em),
                  if (i == 0 && n > 1)
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: .6 * em, vertical: .22 * em),
                      decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(999)),
                      child: Text('EN UYUMLU', style: TextStyle(fontSize: .8 * em, fontWeight: FontWeight.w800, letterSpacing: .1 * em, color: Colors.white)),
                    ),
                ]),
                SizedBox(height: .4 * em),
                Text(ad, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: (n == 4 ? 1.2 : 1.35) * em, fontWeight: FontWeight.w800, letterSpacing: -.015 * 1.35 * em, height: 1.15)),
                SizedBox(height: .25 * em),
                Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: .55 * em, runSpacing: .3 * em, children: [
                  if (t != null && eski > yeni) Text(para(eski), style: TextStyle(fontSize: 1.05 * em, fontWeight: FontWeight.w600, color: _soluk, decoration: TextDecoration.lineThrough)),
                  fiyatYazi(ikram ? 'İkram' : '+${para(yeni)}', ikramMi: ikram),
                  if (t != null && eski > yeni)
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: .6 * em, vertical: .2 * em),
                      decoration: BoxDecoration(color: const Color(0x2416A34A), borderRadius: BorderRadius.circular(999)),
                      child: Text('${para(eski - yeni)} kazanç', style: TextStyle(fontSize: .95 * em, fontWeight: FontWeight.w800, color: const Color(0xFF15803D))),
                    ),
                ]),
              ]),
            ),
            if (!on) ...[
              SizedBox(height: .9 * em),
              Container(
                width: gw,
                padding: EdgeInsets.symmetric(vertical: .55 * em),
                decoration: BoxDecoration(
                  color: i == 0 ? (kv ? null : _marka) : _marka.withValues(alpha: .1),
                  gradient: i == 0 && kv ? kvGrad : null,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.add_rounded, size: 1.3 * em, color: i == 0 ? Colors.white : _marka),
                  SizedBox(width: .3 * em),
                  Text('Yanına ekle', style: TextStyle(fontSize: 1.05 * em, fontWeight: FontWeight.w800, color: i == 0 ? Colors.white : _marka)),
                ]),
              ),
            ],
          ]),
          // Seçildi: etiket + tik (yaylı ölçek) + yayılan halka
          Positioned(
            top: .7 * em,
            left: .7 * em,
            child: AnimatedOpacity(
              duration: Duration(milliseconds: azHareket ? 0 : 200),
              opacity: on ? 1 : 0,
              child: AnimatedSlide(
                duration: Duration(milliseconds: azHareket ? 0 : 250),
                offset: on ? Offset.zero : const Offset(0, -.4),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: .85 * em, vertical: .3 * em),
                  decoration: BoxDecoration(color: kv ? null : _marka, gradient: kv ? kvGrad : null, borderRadius: BorderRadius.circular(999)),
                  child: Text('Seçildi', style: TextStyle(fontSize: .95 * em, fontWeight: FontWeight.w800, letterSpacing: .02 * em, color: Colors.white)),
                ),
              ),
            ),
          ),
          Positioned(
            top: .5 * em,
            right: .5 * em,
            child: SizedBox.square(
              dimension: 2.6 * em,
              child: Stack(clipBehavior: Clip.none, children: [
                if (on && !azHareket)
                  TweenAnimationBuilder<double>(
                    key: ValueKey('halka-${o['urun_id']}'),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOut,
                    builder: (_, v, _) => Opacity(
                      opacity: (.8 * (1 - v)).clamp(0.0, 1.0),
                      child: Transform.scale(scale: 1 + 1.1 * v, child: Container(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _marka, width: .18 * em)))),
                    ),
                  ),
                AnimatedOpacity(
                  duration: Duration(milliseconds: azHareket ? 0 : 180),
                  opacity: on ? 1 : 0,
                  child: AnimatedScale(
                    duration: Duration(milliseconds: azHareket ? 0 : 380),
                    curve: Curves.elasticOut,
                    scale: on ? 1 : .3,
                    child: AnimatedRotation(
                      duration: Duration(milliseconds: azHareket ? 0 : 380),
                      curve: Curves.easeOutBack,
                      turns: on ? 0 : -.11,
                      child: Container(
                        decoration: BoxDecoration(shape: BoxShape.circle, color: kv ? null : _marka, gradient: kv ? kvGrad : null, boxShadow: [BoxShadow(color: _marka.withValues(alpha: .5), blurRadius: em, spreadRadius: -.3 * em, offset: Offset(0, .5 * em))]),
                        child: Center(child: Icon(Icons.check_rounded, size: 1.6 * em, color: Colors.white)),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      );
      return _pkBelir(
        .14 + i * .09,
        .55,
        em,
        AnimatedSlide(duration: Duration(milliseconds: azHareket ? 0 : 300), curve: Curves.easeOutBack, offset: Offset(0, on ? -.5 * em / (w * 1.2) : 0), child: govde),
        kayma: 2,
        olcek: .94,
        egri: Curves.easeOutBack,
      );
    }

    // "Siparişiniz ₺T → <ilk öneri> ile ₺T+X" (web .pk-toplam).
    Widget toplamSerit() {
      // Seçilen ürün (tetik) henüz sepette değil: sepet + tetik (web penTaban birebir).
      final top = _i(_d['toplam_minor']) + tf;
      Map? ilk;
      for (final o in l) {
        if (o['secili'] != true) {
          ilk = o;
          break;
        }
      }
      if (ilk == null || top <= 0) return const SizedBox.shrink();
      final t = ilk['teklif'] is Map ? ilk['teklif'] as Map : null;
      final f = t != null && t['yeni_fiyat_minor'] is num ? _i(t['yeni_fiyat_minor']) : _i(ilk['fiyat_minor']);
      final st = TextStyle(fontSize: 1.2 * em, fontWeight: FontWeight.w600, color: _ikinci);
      final kalin = st.copyWith(fontWeight: FontWeight.w800, color: _ink, fontFeatures: _tab);
      return Padding(
        padding: EdgeInsets.only(top: 1.6 * em),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 1.2 * em, vertical: .7 * em),
          decoration: BoxDecoration(
            color: Color.alphaBlend(_marka.withValues(alpha: .07), _kart),
            borderRadius: BorderRadius.circular(em),
            border: Border.all(color: _marka.withValues(alpha: .18)),
          ),
          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: .7 * em, runSpacing: .3 * em, children: [
            Text.rich(TextSpan(text: 'Siparişiniz ', style: st, children: [TextSpan(text: para(top), style: kalin)])),
            Icon(Icons.arrow_forward_rounded, size: 1.2 * em, color: _soluk),
            Text.rich(TextSpan(style: st, children: [
              TextSpan(text: '${ilk['ad'] ?? ''}', style: kalin),
              const TextSpan(text: ' ile '),
              TextSpan(text: para(top + f), style: kalin.copyWith(color: _marka)),
            ])),
          ]),
        ),
      );
    }

    Widget kartlar(double genislik) {
      // 4 öneri → dört sütun; 5–6 → üç sütun iki sıra (web .pk--dort / .pk--cok).
      final ara = 1.3 * em;
      // Dar ekranda (1024×768 kavis) dört sütun sığmazsa 2×2.
      final dortSigar = (genislik - 3 * ara) / 4 >= 13 * em;
      final sutun = dikey ? (n == 3 ? 3 : (n == 1 ? 1 : 2)) : (n <= 3 ? n : (n == 4 ? (dortSigar ? 4 : 2) : 3));
      final w = math.min((genislik - ara * (sutun - 1)) / sutun, dikey ? 26 * em : 30 * em);
      return Wrap(
        alignment: dikey ? WrapAlignment.center : WrapAlignment.start,
        spacing: ara,
        runSpacing: ara,
        children: [for (var i = 0; i < n; i++) kart(l[i], i, w)],
      );
    }

    final icerik = Padding(
      padding: dikey ? EdgeInsets.fromLTRB(2 * em, 2.4 * em, 2 * em, 2.4 * em) : EdgeInsets.fromLTRB(3 * em, 2 * em, 3 * em, 2.6 * em),
      child: LayoutBuilder(builder: (_, k) {
        if (kv) {
          // Sağdaki beyaz kart: başlık + öneri kartları (kv sağ kartı ile aynı dil).
          Widget beyazKart(double genislik) => Container(
                width: genislik,
                padding: EdgeInsets.fromLTRB(2.4 * em, 2.2 * em, 2.4 * em, 2.4 * em),
                decoration: BoxDecoration(
                  color: _kart,
                  borderRadius: BorderRadius.circular(1.6 * em),
                  boxShadow: [BoxShadow(color: const Color(0x330F0C3C), blurRadius: 4 * em, spreadRadius: -em, offset: Offset(0, 1.5 * em))],
                ),
                child: LayoutBuilder(
                  builder: (_, k2) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: dikey ? CrossAxisAlignment.center : CrossAxisAlignment.start, children: [
                    _pkBelir(.06, .5, em, bas),
                    SizedBox(height: 2 * em),
                    kartlar(k2.maxWidth),
                    toplamSerit(),
                  ]),
                ),
              );
          final kvGovde = dikey
              ? Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  kvLogo,
                  SizedBox(height: 2 * em),
                  _pkBelir(0, .5, em, anaKart(k.maxWidth)),
                  SizedBox(height: 2 * em),
                  beyazKart(k.maxWidth),
                ])
              : Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                  SizedBox(
                    width: k.maxWidth * .27,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      kvLogo,
                      SizedBox(height: 2.2 * em),
                      _pkBelir(0, .5, em, anaKart(math.min(k.maxWidth * .27, 22 * em))),
                    ]),
                  ),
                  SizedBox(width: k.maxWidth * .08),
                  Expanded(child: beyazKart(double.infinity)),
                ]);
          return FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.center, child: SizedBox(width: k.maxWidth, child: kvGovde));
        }
        final govde = dikey
            ? Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _pkBelir(0, .5, em, anaKart(k.maxWidth)),
                SizedBox(height: 2.2 * em),
                _pkBelir(.06, .5, em, bas),
                SizedBox(height: 2.2 * em),
                kartlar(k.maxWidth),
                toplamSerit(),
              ])
            : Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                _pkBelir(0, .5, em, anaKart(math.max(16 * em, k.maxWidth * .3))),
                SizedBox(width: 3 * em),
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, k2) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _pkBelir(.06, .5, em, bas),
                      SizedBox(height: 2 * em),
                      kartlar(k2.maxWidth),
                      toplamSerit(),
                    ]),
                  ),
                ),
              ]);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ust,
          SizedBox(height: 2 * em),
          Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.center, child: SizedBox(width: k.maxWidth, child: govde))),
        ]);
      }),
    );

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _pkGiris,
        builder: (_, c) {
          final v = Curves.easeOutCubic.transform((_pkGiris.value / .37).clamp(0.0, 1.0));
          return Opacity(opacity: v, child: Transform.scale(scale: 1.03 - .03 * v, child: c));
        },
        child: DefaultTextStyle.merge(
          style: TextStyle(fontSize: em, color: _ink),
          child: Stack(fit: StackFit.expand, children: [
            if (kv) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, stops: const [0, .45, 1], colors: [_c('panel_1', 0xFF2E2A8F), _c('panel_2', 0xFF3B30C4), _c('panel_3', 0xFF2A2378)]),
                ),
              ),
              if (!dikey) RepaintBoundary(child: CustomPaint(painter: _KavisBoya(_c('kavis_1', 0xFF6366F1), _c('kavis_2', 0xFF7C3AED), _c('kavis_3', 0xFF4F46E5), _c('parilti', 0xFFA5B4FC), _c('kavis_cizgi', 0xFFC7D2FE), _c('kose', 0xFF1E1B4B)))),
              icerik,
            ] else ...[
            ColoredBox(color: _zemin),
            // Sabit yumuşak vurgu lekeleri (web .pk::before/::after; animasyonsuz).
            Positioned(
              right: -alan.width * .1,
              top: -alan.height * .2,
              width: alan.width * .7,
              height: alan.height * .9,
              child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(colors: [_marka.withValues(alpha: .16), _marka.withValues(alpha: 0)]))),
            ),
            Positioned(
              left: -alan.width * .15,
              bottom: -alan.height * .3,
              width: alan.width * .6,
              height: alan.height * .8,
              child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(colors: [_vurgu.withValues(alpha: .12), _vurgu.withValues(alpha: 0)]))),
            ),
            icerik,
            ],
          ]),
        ),
      ),
    );
  }

  /// Sepet altı tek öneri (web .oneri): son eklenen ürünün yanına.
  Widget _tekOneri(Map o, double em) {
    final ad = '${o['ad'] ?? ''}';
    return Container(
      key: ValueKey('oneri-${o['urun_id'] ?? ad}'),
      margin: EdgeInsets.fromLTRB(.8 * em, 0, .8 * em, .9 * em),
      padding: EdgeInsets.fromLTRB(.8 * em, .8 * em, 1.1 * em, .8 * em),
      decoration: BoxDecoration(color: _markaAcik, borderRadius: BorderRadius.circular(1.1 * em), border: Border.all(color: Color.lerp(_markaAcik, _marka, .3)!)),
      child: Row(children: [
        _gorselKutu(ad, o['gorsel'] as String?, 4.2 * em, 4.2 * em, .9 * em, 1.3 * em),
        SizedBox(width: em),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Icon(_yildiz, size: 1.1 * .85 * em, color: _marka),
              SizedBox(width: .4 * em),
              Text('Bu ürünün yanında bu da gider', style: TextStyle(fontSize: .85 * em, fontWeight: FontWeight.w700, color: _marka)),
            ]),
            Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 1.3 * em, fontWeight: FontWeight.w800)),
            if ('${o['teklif_metin'] ?? ''}'.trim().isNotEmpty)
              Text('${o['teklif_metin']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: .95 * em, fontWeight: FontWeight.w800, color: _vurgu))
            else
              Text('Almak ister misiniz?', style: TextStyle(fontSize: .95 * em, fontWeight: FontWeight.w600, color: _ikinci)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
          if (_i(o['eski_fiyat_minor']) > 0) Text(para(_i(o['eski_fiyat_minor'])), style: TextStyle(fontSize: .95 * em, fontWeight: FontWeight.w600, color: _soluk, decoration: TextDecoration.lineThrough)),
          Text(o['eski_fiyat_minor'] != null && _i(o['fiyat_minor']) == 0 ? 'İkram' : para(_i(o['fiyat_minor'])), style: TextStyle(fontSize: 1.35 * em, fontWeight: FontWeight.w800, color: _marka)),
        ]),
      ]),
    );
  }

  Map get _reklam => (_ek['reklam'] as Map?) ?? const {};

  /* NEREDE YAYINLANIR (2026-12-27, web ile birebir): her öğenin 'yer'i — 'hepsi' | 'bos'
     (yalnız boştayken tam ekran) | 'siparis' (yalnız sipariş sırasında, bölünmüş ekranda solda). */
  List<Map> get _medyaBos => [for (final x in _tumMedya) if (x['yer'] != 'siparis') x];
  List<Map> get _medyaSiparis => [for (final x in _tumMedya) if (x['yer'] != 'bos') x];

  /// Şu an dönen liste: bölünmüş siparişte sipariş listesi, boştayken boş listesi.
  List<Map> get _medya => _bolunmus ? _medyaSiparis : _medyaBos;
  String _medyaTuru = '';

  /// Bugün yayında olan reklamlar (ekran günlerce açık kalır → tarih burada da süzülür).
  List<Map> get _tumMedya {
    if (_reklam['acik'] != true || _ayar['reklam'] == false) return const [];
    final bugun = DateTime.now().toIso8601String().substring(0, 10);
    return [
      for (final x in (_reklam['medya'] as List? ?? const []).whereType<Map>())
        if ('${x['url'] ?? ''}'.isNotEmpty &&
            (x['baslangic'] == null || '${x['baslangic']}'.compareTo(bugun) <= 0) &&
            (x['bitis'] == null || '${x['bitis']}'.compareTo(bugun) >= 0))
          x,
    ];
  }

  bool get _bosta {
    final kalemler = (_d['kalemler'] as List? ?? const []);
    final durum = '${_d['durum'] ?? 'bos'}';
    if (_penOneri != null) return false; // pencere önerileri: reklamdan çık
    return durum == 'bos' || (durum == 'siparis' && kalemler.isEmpty);
  }

  /* BÖLÜNMÜŞ SİPARİŞ (1.2.207, web ile birebir): ayar 'bolunmus' ise sipariş anında ekran
     ikiye bölünür — solda reklamlar dönmeye devam eder, sağda mevcut sipariş ekranı.
     Reklam yoksa ya da ödendi ekranında tam ekran (eski davranış). */
  bool get _bolunmus {
    if (_reklam['siparis'] != 'bolunmus' || _medyaSiparis.isEmpty) return false;
    final durum = '${_d['durum'] ?? 'bos'}';
    if (durum == 'odendi') return false;
    // "Yanında bu da gider" (pencere önerisi ya da sepet altı öneri) varken TAM ekran: öneri görselleri
    // büyük ve dikkat çekici görünsün (işletme isteği 2026-12-27). Öneri kalkınca bölünmüş düzene döner.
    if (_penOneri != null || _d['oneri'] is Map) return false;
    return durum == 'siparis' && (_d['kalemler'] as List? ?? const []).isNotEmpty;
  }

  bool get _oynayabilir => _bosta || _bolunmus;

  /// Sepet boşaldı → gecikmeden sonra reklam; sipariş gelince hemen durur (bölünmüş düzende sürer).
  void _reklamDenetle() {
    if (!mounted) return;
    if (!_oynayabilir || _medya.isEmpty) {
      _reklamBekle?.cancel();
      _reklamBekle = null;
      _gorselSure?.cancel();
      if (_reklamda) setState(() => _reklamda = false);
      return;
    }
    // Boştan siparişe (ya da tersi) geçişte liste değiştiyse yeni listenin başından başla.
    final tur = _bolunmus ? 'siparis' : 'bos';
    if (_reklamda && tur != _medyaTuru) {
      final eski = [for (final x in (_medyaTuru == 'siparis' ? _medyaSiparis : _medyaBos)) x['id']].join(',');
      final yeni = [for (final x in _medya) x['id']].join(',');
      _medyaTuru = tur;
      if (eski != yeni) {
        setState(() {
          _reklamI = 0;
          _reklamTur++;
        });
        _ogeBaslat();
      }
      return;
    }
    if (_reklamda) return;
    // Bölünmüş düzende sipariş gelince boşta gecikmesi beklenmez: reklam hemen sol yarıda başlar.
    if (_reklamBekle != null && !_bolunmus) return;
    _reklamBekle?.cancel();
    final sn = _bolunmus ? 0 : _i(_reklam['gecikme_sn']).clamp(0, 600);
    _reklamBekle = Timer(Duration(seconds: sn), () {
      _reklamBekle = null;
      if (!mounted || !_oynayabilir || _medya.isEmpty) return;
      _medyaTuru = _bolunmus ? 'siparis' : 'bos';
      setState(() {
        _reklamda = true;
        _reklamI = 0;
        _reklamTur++;
      });
      _ogeBaslat();
    });
  }

  /// Video oynamaya başladı: içerik geçişi (700 ms) bitince alan tamamen video.
  void _videoOrtunce(int tur) {
    Timer(const Duration(milliseconds: 900), () {
      if (mounted && tur == _reklamTur && _reklamda && !_videoOrttu) setState(() => _videoOrttu = true);
    });
  }

  void _ogeBaslat() {
    _gorselSure?.cancel();
    _videoOrttu = false;
    final l = _medya;
    if (l.isEmpty) return _reklamDenetle();
    final o = l[_reklamI % l.length];
    if (o['tur'] != 'video') {
      final ms = _i(o['sure_ms']);
      _gorselSure = Timer(Duration(milliseconds: ms <= 0 ? 8000 : ms.clamp(2000, 120000)), _sonraki);
    }
  }

  void _sonraki() {
    if (!mounted || !_reklamda) return;
    final l = _medya;
    if (l.isEmpty || !_oynayabilir) return _reklamDenetle();
    setState(() {
      _reklamI = (_reklamI + 1) % l.length;
      _reklamTur++;
    });
    _ogeBaslat();
  }

  // ───────────────────────── ŞABLON JETONLARI ─────────────────────────
  // Sunucudaki şablon (İşletme yönetimi › Cihazlar › Müşteri ekranı › Şablon) —
  // web müşteri ekranıyla AYNI jetonlar. Bilinmeyen/eksik jeton → v4 varsayılanı.
  Map get _tema => (_ek['tema'] as Map?) ?? const {};

  /* ÖZEL GÜN TEMASI (2026-12-24): ana ekran `ek.ozel_gun` gönderir (sunucu alanı
     musteri_ekrani açıksa); standartken hiçbir katman eklenmez. Reklam oynarken katmanlar
     Offstage içinde kalır (çizilmez). */
  final _tk = MusteriTemaAnahtarlari();
  Object? _ozelGunHam;
  PinTemasi _ozelGunT = PinTemasi.standart;
  PinTemasi get _ozelGun {
    final h = _ek['ozel_gun'];
    if (!identical(h, _ozelGunHam)) {
      _ozelGunHam = h;
      final t = OzelGunTemasi.coz(h).alan('musteri_ekrani');
      _ozelGunT = ozelGunCizilebilir(t) ? t : PinTemasi.standart;
    }
    return _ozelGunT;
  }
  Color _c(String k, int yedek) {
    final v = (_tema['renk'] as Map?)?[k];
    if (v is String && RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$').hasMatch(v)) {
      final h = v.substring(1);
      return Color(int.parse(h.length == 6 ? 'FF$h' : h.substring(6) + h.substring(0, 6), radix: 16));
    }
    return Color(yedek);
  }

  bool _goster(String k) => (_tema['goster'] as Map?)?[k] != false;
  String _tyazi(String k, String yedek) {
    final v = '${(_tema['yazi'] as Map?)?[k] ?? ''}'.trim();
    return v.isEmpty ? yedek : v;
  }

  double get _olcek {
    final o = _tema['olcek'];
    final d = o is num ? o.toDouble() : 1.0;
    return d >= .6 && d <= 1.6 ? d : 1.0;
  }

  double get _ozetEm {
    final o = _tema['ozet_genislik'];
    final d = o is num ? o.toDouble() : 24.0;
    return d >= 16 && d <= 40 ? d : 24.0;
  }

  Color get _zemin => _c('zemin', 0xFFF3F2EF);
  Color get _kart => _c('kart', 0xFFFFFFFF);
  Color get _ink => _c('ink', 0xFF14161F);
  Color get _ikinci => _c('ikinci', 0xFF5B6070);
  Color get _soluk => _c('soluk', 0xFF8B90A0);
  Color get _cizgi => _c('cizgi', 0xFFE6E4DF);
  Color get _marka => _c('marka', 0xFF5B4BDB);
  Color get _markaAcik => _c('marka_acik', 0xFFEEEBFF);
  Color get _yesil => _c('yesil', 0xFF0F9F6E);
  LinearGradient get _harfGrad => LinearGradient(colors: [_c('harf_1', 0xFF6D5EF2), _c('harf_2', 0xFF2563EB)], begin: Alignment.topLeft, end: Alignment.bottomRight);

  static const _tab = [FontFeature.tabularFigures()];
  static const _gunler = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
  static const _aylar = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
  String _iki(int n) => n.toString().padLeft(2, '0');

  // ───────────────────────── REKLAM ─────────────────────────
  Widget _reklamOgesi() {
    final l = _medya;
    final o = l[_reklamI % l.length];
    final url = '${o['url']}';
    final poster = o['poster'] as String?;
    final arka = poster ?? (o['tur'] == 'video' ? null : url);
    final icerik = o['tur'] == 'video'
        ? ReklamVideo(key: ValueKey('rv-$_reklamTur'), url: url, poster: poster, ses: _reklam['ses'] == true, bitti: _sonraki, oynuyor: () => _videoOrtunce(_reklamTur))
        : Image.network(url, key: ValueKey('rg-$_reklamTur'), fit: BoxFit.cover, width: double.infinity, height: double.infinity, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => const SizedBox.expand());
    final sureMs = _i(o['sure_ms']) <= 0 ? 8000 : _i(o['sure_ms']).clamp(2000, 120000);
    final tam = _reklam['yerlesim'] != 'serit';
    final marka = '${_d['marka'] ?? 'BamBumPOS'}';
    return Stack(fit: StackFit.expand, children: [
      const ColoredBox(color: Colors.black),
      // Bulanık zemin (web .rk-zemin): yükleme anında görünür; asıl içerik cover (alanı tam doldurur).
      // Video oynayıp alanı örttükten (geçiş bittikten) sonra bulanık kapak görünmez:
      // her video karesinde tam ekran bulanıklık yeniden birleştirilmez (1.2.185).
      // Kendi katmanında: ilerleme çubuğu / video karesi bulanık zemini yeniden boyatmaz.
      if (arka != null && !(_videoOrttu && o['tur'] == 'video'))
        RepaintBoundary(
          child: ClipRect(
          child: ColorFiltered(
            colorFilter: const ColorFilter.matrix([.45, 0, 0, 0, 0, 0, .45, 0, 0, 0, 0, 0, .45, 0, 0, 0, 0, 0, 1, 0]),
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
              child: Image.network(arka, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.expand()),
            ),
          ),
          ),
        ),
      RepaintBoundary(child: AnimatedSwitcher(duration: const Duration(milliseconds: 700), child: KeyedSubtree(key: ValueKey(_reklamTur), child: icerik))),
      if (tam)
        Positioned(
          right: 28,
          top: 24,
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
            decoration: BoxDecoration(color: const Color(0x8C0B1020), borderRadius: BorderRadius.circular(999)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if ('${_d['logo'] ?? ''}'.isNotEmpty) ...[_logo(36, 10, 18), const SizedBox(width: 10)],
              Text(marka, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
            ]),
          ),
        ),
      // İlerleme çubuğu (görselde süre; web .rk-cubuk).
      if (o['tur'] != 'video')
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 4,
          child: RepaintBoundary(
            child: ColoredBox(
            color: const Color(0x1FFFFFFF),
            child: TweenAnimationBuilder<double>(
              key: ValueKey('rc-$_reklamTur'),
              tween: Tween(begin: 0, end: 1),
              duration: Duration(milliseconds: sureMs),
              builder: (_, v, _) => FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: v, child: const ColoredBox(color: Color(0xBFFFFFFF))),
            ),
          ),
          ),
        ),
    ]);
  }

  Widget _reklamSeridi() {
    final l = _medya;
    final marka = '${_d['marka'] ?? 'BamBumPOS'}';
    return Container(
      height: 128,
      padding: const EdgeInsets.symmetric(horizontal: 40),
      decoration: BoxDecoration(
        gradient: RadialGradient(center: Alignment.topRight, radius: 1.4, colors: [_c('serit_1', 0xFF1E1B4B), _c('serit_2', 0xFF0B1020)], stops: const [0, .65]),
        border: const Border(top: BorderSide(color: Color(0x1AFFFFFF))),
      ),
      child: Row(children: [
        _logo(76, 20, 38),
        const SizedBox(width: 20),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(marka, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: -.3)),
            Text(_yazi('karsilama', 'Hoş geldiniz'), style: const TextStyle(fontSize: 22, color: Color(0xB3FFFFFF))),
          ]),
        ),
        if (l.length > 1)
          Row(children: [
            for (var i = 0; i < l.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                margin: const EdgeInsets.only(left: 8),
                width: i == _reklamI % l.length ? 30 : 10,
                height: 10,
                decoration: BoxDecoration(color: i == _reklamI % l.length ? _c('nokta', 0xFFA78BFA) : const Color(0x40FFFFFF), borderRadius: BorderRadius.circular(99)),
              ),
          ]),
      ]),
    );
  }

  /// Ürün görseli (yönetimde ürüne yüklenen) — ad eşlemesiyle.
  String? _urunGorseli(String ad) {
    if (!_goster('urun_gorseli')) return null;
    final g = _ek['gorseller'];
    if (g is! Map) return null;
    final v = g[ad.trim().toLowerCase()];
    return v is String && v.isNotEmpty ? v : null;
  }

  /// İşletme yönetimi › Cihazlar › Müşteri ekranı (ana ekran paketle gönderir).
  Map get _ayar => (_d['ayar'] as Map?) ?? const {};
  String _yazi(String k, String yedek) {
    final s = '${_ayar[k] ?? ''}'.trim();
    return s.isEmpty ? yedek : s;
  }

  Widget _logo(double boy, double yaricap, double yazi, {List<BoxShadow>? golge, bool beyazZemin = true}) {
    final ad = '${_d['marka'] ?? 'BamBumPOS'}';
    final logo = _d['logo'] as String?;
    final harf = Container(
      width: boy,
      height: boy,
      alignment: Alignment.center,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(yaricap), gradient: _harfGrad, boxShadow: golge),
      child: Text(ad.isEmpty ? 'B' : ad.characters.first.toUpperCase(), style: TextStyle(fontSize: yazi, fontWeight: FontWeight.w800, color: Colors.white)),
    );
    // İşletme adı/logosu yoksa sahte "B" kutusu değil, GERÇEK BamBumPOS işareti (site logosu).
    final markasiz = ad.trim().isEmpty || ad == 'BamBumPOS';
    if ((logo == null || logo.isEmpty) && markasiz) return BambumIsaret(boy: boy);
    if (logo == null || logo.isEmpty) return harf;
    return Container(
      width: boy,
      height: boy,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(yaricap), color: beyazZemin ? Colors.white : null, boxShadow: golge),
      clipBehavior: Clip.antiAlias,
      // macOS'ta görsel önbellek katmanı logoyu yükleyemiyordu (yerine baş harf); tezgâhla aynı indirme yolu.
      child: IsletmeLogosu(yol: logo, yedek: harf, onbellekGenislik: _cw(boy)),
    );
  }

  /// Görsel çözme genişliği: ekrandaki boy × cihaz piksel oranı (4K'da keskin, küçük ekranda hafif).
  int _cw(double px) => (px * (MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1) * 1.25).ceil().clamp(96, 2048);

  /// Ürün baş harfi rozetinin rengi: adın sabit karması (web renk()).
  Color _renk(String ad) {
    var h = 0;
    for (final c in ad.codeUnits) {
      h = (h * 31 + c) % 360;
    }
    return HSLColor.fromAHSL(1, h.toDouble(), .7, .62).toColor();
  }

  // ───────────────────────── GÖVDE ─────────────────────────
  @override
  Widget build(BuildContext context) {
    if (!_veriGeldi) {
      // Perde: kavis panel zemini (şablon gelince aynı renkten içerik belirir).
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, stops: const [0, .45, 1], colors: [_c('panel_1', 0xFF2E2A8F), _c('panel_2', 0xFF3B30C4), _c('panel_3', 0xFF2A2378)]),
        ),
        child: const SizedBox.expand(),
      );
    }
    final durum = '${_d['durum'] ?? 'bos'}';
    final kalemler = (_d['kalemler'] as List? ?? const []).whereType<Map>().toList();
    final siparis = durum == 'siparis' && kalemler.isNotEmpty;

    // EN-BOY TELAFİSİ (2026-12-22): monitör fiziksel olarak farklı oranda (Windows 1024×768'i
    // 16:9 panele geriyor) → fiziksel oranda tuvalde çiz, pencereye x/y ayrı ölçekle yay.
    final ekran = _d['ekran'];
    final oran = ekran is Map ? (ekran['oran'] as num?)?.toDouble() : null;
    return Scaffold(
      backgroundColor: _kavis ? _c('panel_1', 0xFF2E2A8F) : _zemin,
      body: EnBoyTelafisi(oran: oran, child: LayoutBuilder(builder: (_, k) {
        final bol = _bolunmus && _reklamda;
        if (!bol) return _ekranSahnesi(k, durum, kalemler, siparis, bol: false);
        // Sol yarı reklam, sağ yarı mevcut sipariş sahnesi (kendi ölçüsüyle).
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            key: const ValueKey('me-bol-reklam'),
            width: k.maxWidth / 2,
            child: _reklam['yerlesim'] == 'serit'
                ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: _reklamOgesi()), _reklamSeridi()])
                : _reklamOgesi(),
          ),
          Expanded(child: LayoutBuilder(builder: (_, k2) => _ekranSahnesi(k2, durum, kalemler, siparis, bol: true))),
        ]);
      })),
    );
  }

  /// Müşteri ekranı sahnesi (bekleme / sipariş / teşekkür + tam ekran reklam katmanı).
  /// [bol]: bölünmüş düzenin sağ yarısı — reklam katmanı yok, kavis sol paneli yok, ölçü yarım genişliğe göre.
  Widget _ekranSahnesi(BoxConstraints k, String durum, List<Map> kalemler, bool siparis, {required bool bol}) {
        // web: font-size clamp(14px, min(.84vw, 1.5vh), 26px) × şablon ölçeği
        final em = bol
            ? (k.maxWidth * .0112 < k.maxHeight * .012 ? k.maxWidth * .0112 : k.maxHeight * .012).clamp(12.0, 20.0) * _olcek
            : (k.maxWidth * .0084 < k.maxHeight * .015 ? k.maxWidth * .0084 : k.maxHeight * .015).clamp(14.0, 26.0) * _olcek;
        final dikey = k.maxWidth <= k.maxHeight;
        final govde = durum == 'odendi'
            ? _tesekkurEkrani(em)
            : siparis
                ? _siparisEkrani(kalemler, em, dikey)
                : _beklemeEkrani(em);
        final reklamda = !bol && _reklamda && _medya.isNotEmpty && _bosta;
        if (reklamda != _sahneBekliyor) {
          _sahneBekliyor = reklamda;
          for (final o in _ortam) {
            o.beklet = reklamda;
          }
        }
        final kavis = _kavis;
        // v5 birimi (web --u): 16:9'da genişliğin %1'i, dikeyde yükseklikle sınırlı.
        final u = (bol
                ? math.min(k.maxWidth * .016, k.maxHeight * .014)
                : dikey
                    ? math.min(k.maxWidth * .019, k.maxHeight * .011)
                    : math.min(k.maxWidth * .01, k.maxHeight * .017778)) *
            _olcek;
        return DefaultTextStyle(
          style: TextStyle(fontFamily: kavis ? 'Inter' : 'Poppins', color: _ink, fontSize: em, fontFeatures: _tab),
          child: Stack(fit: StackFit.expand, children: [
            // 1.2.185: reklam (opak, tam alan) açıkken alttaki ekran görünmez: çizilmez,
            // süs döngüleri bekler; durum korunur, reklam bitince aynen görünür.
            Offstage(
              offstage: reklamda,
              child: TickerMode(
                enabled: !reklamda,
                child: Stack(fit: StackFit.expand, children: [
                  if (kavis)
                    _kavisEkrani(u, k.biggest, kalemler, durum, siparis, solsuz: bol)
                  else ...[
                    if (_goster('bulut')) _bulutZemin(k.biggest),
                    if (_ozelGun.etkin) MusteriTemaKatmani(tema: _ozelGun, on: false, anahtarlar: _tk, durum: durum, kavis: false),
                    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _ust(em, siparis, dikey),
                      Expanded(child: AnimatedSwitcher(duration: const Duration(milliseconds: 350), child: KeyedSubtree(key: ValueKey(siparis ? 'sip' : durum), child: govde))),
                      if (_goster('imza')) _imza(em),
                    ]),
                    if (_ozelGun.etkin) MusteriTemaKatmani(tema: _ozelGun, on: true, anahtarlar: _tk, durum: durum, kavis: false),
                  ],
                ]),
              ),
            ),
            if (reklamda)
              Positioned.fill(
                child: _reklam['yerlesim'] == 'serit'
                    ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: _reklamOgesi()), _reklamSeridi()])
                    : _reklamOgesi(),
              ),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: _penOneri == null,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: _penOneri == null ? const SizedBox.shrink() : KeyedSubtree(key: const ValueKey('pk'), child: _oneriKatmani(_penOneri!, em, k.biggest)),
                ),
              ),
            ),
          ]),
        );
  }

  // ───────────────────────── v5 KAVİS DÜZENİ (Kurumsal şablon, 2026-12-22; web .kv birebir) ─────────────────────────
  // PIN ekranıyla aynı dil: solda kavisli mor-çivit panel, sağda beyaz kart. Şablon jetonu duzen = 'kavis'.
  // Şablon henüz bilinmiyorsa sunucunun varsayılanı ('pin' = kavis) çizilir: eski v4 düzeni
  // yalnız işletme bilerek klasik şablonu seçtiyse görünür (1.2.185).
  bool get _kavis => _tema.isEmpty || _tema['duzen'] == 'kavis';
  static const _gunKisa = ['PZT', 'SALI', 'ÇAR', 'PER', 'CUMA', 'CMT', 'PAZ'];
  Map get _kunye => (_d['kunye'] as Map?) ?? const {};
  String _kunyeAl(String k) => '${_d[k] ?? _kunye[k] ?? ''}'.trim();
  LinearGradient _harfZemin(String ad) {
    var h = 0;
    for (final c in ad.codeUnits) {
      h = (h * 31 + c) % 360;
    }
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [HSLColor.fromAHSL(1, h.toDouble(), .62, .44).toColor(), HSLColor.fromAHSL(1, h.toDouble(), .68, .28).toColor()],
    );
  }

  String _sayi(int m) => para(m).replaceAll('₺', '').trim();

  Widget _kavisEkrani(double u, Size alan, List<Map> kalemler, String durum, bool siparis, {bool solsuz = false}) {
    final kd = durum == 'odendi' ? 'odendi' : (siparis ? 'siparis' : 'karsilama');
    final kucuk = kd != 'karsilama';
    final dikey = alan.width <= alan.height;
    final sol = solsuz ? null : _kvSol(u, kd, kucuk, dikey: dikey);
    final uyeSag = solsuz && kd == 'siparis' ? _kvSol(u, kd, kucuk, yalnizUye: true) : null;
    final sag = Padding(
      padding: dikey ? EdgeInsets.all(2 * u) : (solsuz ? EdgeInsets.fromLTRB(3 * u, 2.6 * u, 3 * u, 2.6 * u) : EdgeInsets.fromLTRB(4.2 * u, 2.6 * u, 3 * u, 2.6 * u)),
      child: KeyedSubtree(key: _tk.kart, child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        child: KeyedSubtree(
          key: ValueKey(kd),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: _kart,
              borderRadius: BorderRadius.circular(1.6 * u),
              boxShadow: [BoxShadow(color: const Color(0x330F0C3C), blurRadius: 4 * u, spreadRadius: -u, offset: Offset(0, 1.5 * u))],
            ),
            child: kd == 'odendi' ? _kvOdendi(u) : (kd == 'siparis' ? _kvSiparis(u, kalemler) : _kvKarsilama(u)),
          ),
        ),
      )),
    );
    final og = _ozelGun;
    return Stack(fit: StackFit.expand, children: [
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, stops: const [0, .45, 1], colors: [_c('panel_1', 0xFF2E2A8F), _c('panel_2', 0xFF3B30C4), _c('panel_3', 0xFF2A2378)]),
        ),
      ),
      if (!dikey && !solsuz) RepaintBoundary(child: CustomPaint(painter: _KavisBoya(_c('kavis_1', 0xFF6366F1), _c('kavis_2', 0xFF7C3AED), _c('kavis_3', 0xFF4F46E5), _c('parilti', 0xFFA5B4FC), _c('kavis_cizgi', 0xFFC7D2FE), _c('kose', 0xFF1E1B4B)))),
      if (og.etkin) MusteriTemaKatmani(tema: og, on: false, anahtarlar: _tk, durum: kd, dikey: dikey),
      if (solsuz)
        uyeSag == null
            ? sag
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(padding: EdgeInsets.fromLTRB(3 * u, 2.2 * u, 3 * u, 0), child: uyeSag),
                Expanded(child: sag),
              ])
      else if (dikey)
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DecoratedBox(
            decoration: BoxDecoration(gradient: LinearGradient(colors: [_c('kavis_1', 0xFF6366F1), _c('kavis_2', 0xFF7C3AED), _c('kavis_3', 0xFF4F46E5)])),
            child: sol!,
          ),
          Expanded(child: sag),
        ])
      else
        Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(width: alan.width * (alan.width / alan.height < 1.5 ? .31 : .36), child: sol!),
          Expanded(child: sag),
        ]),
      if (og.etkin) MusteriTemaKatmani(tema: og, on: true, anahtarlar: _tk, durum: kd, dikey: dikey),
    ]);
  }

  Widget? _kvSol(double u, String kd, bool kucuk, {bool dikey = false, bool yalnizUye = false}) {
    final simdi = DateTime.now();
    final marka = '${_d['marka'] ?? 'BamBumPOS'}';
    final kasa = _kunyeAl('kasa');
    final sube = _kunyeAl('sube');
    final kasiyer = _kunyeAl('kasiyer');
    final sad = _d['sadakat'] as Map?;
    final lg = (kucuk ? 7.4 : 11) * u;
    const beyaz72 = Color(0xB8FFFFFF);
    final ipuclari = _ipuclari;
    final kartlar = (sad?['kartlar'] as List?)?.whereType<Map>().toList() ?? const <Map>[];
    final kart = kartlar.isEmpty ? null : kartlar.first;
    String uyeAlt() {
      if (kart != null) return '${math.min(_i(kart['hedef']), _i(kart['damga']))} / ${_i(kart['hedef'])} damga';
      final p = sad?['puan'];
      if (p is Map) return '${(_i(p['bakiye_minor']) ~/ 100)} puan';
      return '${sad?['bakiye_metni'] ?? 'Sadakat üyesi'}';
    }

    final uyeAd = sad == null ? '' : sadakatMaske('${sad['uye_adi'] ?? ''}');
    // 4:3 / 16:10 gibi dar ekranda sol panel daralır → damgalar adın altına iner (ad sıkışmasın).
    final ms = MediaQuery.maybeOf(context)?.size;
    final dar = ms != null && ms.height > 0 && ms.width / ms.height < 1.5;
    List<Widget> damgalar() => [
          for (var n = 1; n <= math.min(_i(kart!['hedef']), 12); n++)
            Builder(builder: (_) {
              final s = _damga(kart, n, islendi: kd == 'odendi');
              return Container(
                width: 1.05 * u,
                height: 1.05 * u,
                margin: EdgeInsets.only(left: dar ? 0 : .35 * u, right: dar ? .35 * u : 0),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: s == 'dolu' || s == 'yeni' ? Colors.white : (s == 'bekl' ? const Color(0x59FFFFFF) : null),
                  border: Border.all(color: s.isEmpty ? const Color(0x8CFFFFFF) : Colors.white, width: .15 * u),
                ),
              );
            }),
        ];
    Widget uyeKutu(List<Widget> c) => Container(
          key: _tk.uye,
          padding: EdgeInsets.symmetric(horizontal: 1.2 * u, vertical: u),
          decoration: BoxDecoration(color: const Color(0x1FFFFFFF), borderRadius: BorderRadius.circular(1.2 * u), border: Border.all(color: const Color(0x38FFFFFF))),
          child: Row(children: c),
        );
    final Widget? uye = (sad != null && kd != 'karsilama')
        ?           uyeKutu([
            Container(
              width: 3 * u,
              height: 3 * u,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
              child: Text(uyeAd.isEmpty ? '?' : uyeAd.characters.first.toUpperCase(), style: TextStyle(fontSize: 1.25 * u, fontWeight: FontWeight.w800, color: _marka)),
            ),
            SizedBox(width: u),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(uyeAd, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 1.2 * u, fontWeight: FontWeight.w700, color: Colors.white)),
                Text(uyeAlt(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: .95 * u, color: const Color(0xBFFFFFFF))),
                if (kart != null && dar) Padding(padding: EdgeInsets.only(top: .5 * u), child: Wrap(runSpacing: .3 * u, children: damgalar())),
              ]),
            ),
            if (kart != null && !dar) ...damgalar(),
          ])
        : _qrGecerli
        ?           uyeKutu([
            Container(
              padding: EdgeInsets.all(.3 * u),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(.6 * u)),
              child: QrImageView(data: '${_qr!['url']}', size: 6 * u, padding: EdgeInsets.zero),
            ),
            SizedBox(width: u),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('Sadakat kartınıza ekleyin', style: TextStyle(fontSize: 1.2 * u, fontWeight: FontWeight.w700, color: Colors.white)),
                Text('${_qr!['program'] ?? 'Kameranızla okutun'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: .95 * u, color: const Color(0xBFFFFFFF))),
              ]),
            ),
          ])
        : null;
    // Bölünmüş sipariş ekranı (sol panel yok): üye/QR kutusu sağ tarafta tek başına.
    if (yalnizUye) return uye;
    return Padding(
      key: _tk.sol,
      padding: EdgeInsets.fromLTRB(3 * u, 3 * u, 3 * u, 2.4 * u),
      child: Column(children: [
        Row(children: [
          if (_goster('imza')) ...[
            Container(
              width: 2 * u,
              height: 2 * u,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(.6 * u)),
              child: Icon(Icons.qr_code_2_rounded, size: 1.4 * u, color: _marka),
            ),
            SizedBox(width: .6 * u),
            Text.rich(TextSpan(children: [const TextSpan(text: 'BamBum '), TextSpan(text: 'POS', style: TextStyle(color: _c('kavis_cizgi', 0xFFC7D2FE)))]),
                style: TextStyle(fontSize: 1.25 * u, fontWeight: FontWeight.w800, color: Colors.white)),
          ],
          const Spacer(),
          if (kasa.isNotEmpty) Flexible(child: Text(kasa, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 1.05 * u, fontWeight: FontWeight.w600, color: const Color(0xCCFFFFFF)))),
        ]),
        AnimatedContainer(
          key: _tk.logo,
          duration: const Duration(milliseconds: 350),
          margin: EdgeInsets.only(top: (kucuk ? 2.4 : 3.4) * u),
          width: lg,
          height: lg,
          decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, boxShadow: [
            BoxShadow(color: const Color(0x29FFFFFF), spreadRadius: .5 * u),
            BoxShadow(color: const Color(0x12FFFFFF), spreadRadius: 1.1 * u),
            BoxShadow(color: const Color(0x730A0828), blurRadius: 3 * u, offset: Offset(0, 1.4 * u)),
          ]),
          child: ClipOval(child: _logo(lg, lg / 2, lg * .42)),
        ),
        SizedBox(height: 1.4 * u),
        Text(marka, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: (kucuk || marka.length > 18 ? 2.1 : 2.6) * u, fontWeight: FontWeight.w800, letterSpacing: -.02 * 2.4 * u, height: 1.1, color: Colors.white)),
        if (sube.isNotEmpty) Padding(padding: EdgeInsets.only(top: .3 * u), child: Text(sube, style: TextStyle(fontSize: 1.15 * u, color: beyaz72))),
        if (_goster('saat'))
          Padding(
            padding: EdgeInsets.only(top: (kucuk ? 1.6 : 2.4) * u),
            child: Text('${_iki(simdi.hour)}:${_iki(simdi.minute)}', style: TextStyle(fontSize: (kucuk ? 4.4 : 7.2) * u, fontWeight: FontWeight.w400, height: 1, letterSpacing: -.03 * 6 * u, color: Colors.white)),
          ),
        if (_goster('tarih'))
          Padding(
            padding: EdgeInsets.only(top: u),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                padding: EdgeInsets.symmetric(horizontal: .8 * u, vertical: .25 * u),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
                child: Text(_gunKisa[simdi.weekday - 1], style: TextStyle(fontSize: .95 * u, fontWeight: FontWeight.w800, letterSpacing: .12 * u, color: _marka)),
              ),
              SizedBox(width: .7 * u),
              Text('${simdi.day} ${_aylar[simdi.month - 1]} ${simdi.year}', style: TextStyle(fontSize: 1.25 * u, fontWeight: FontWeight.w500, color: Colors.white)),
            ]),
          ),
        if (_goster('selam') || _goster('ipucu'))
          Container(
            width: 14 * u,
            height: 1,
            margin: EdgeInsets.only(top: 2.2 * u, bottom: 1.6 * u),
            decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0x00FFFFFF), Color(0x59FFFFFF), Color(0x00FFFFFF)])),
          ),
        // Özel gün v3: sunucu `metin.selam` (ör. "Hayırlı Ramazanlar") karşılama satırının yerine; yoksa bugünkü.
        if (_goster('selam') && !kucuk) Text(_ozelGun.metinSelam ?? '$_selam, hoş geldiniz', textAlign: TextAlign.center, style: TextStyle(fontSize: 1.5 * u, fontWeight: FontWeight.w600, color: Colors.white)),
        if (_goster('ipucu'))
          Padding(
            padding: EdgeInsets.only(top: .4 * u),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 400),
              child: Text(ipuclari[_karsilamaTik % ipuclari.length], key: ValueKey(_karsilamaTik), textAlign: TextAlign.center, style: TextStyle(fontSize: 1.1 * u, color: beyaz72)),
            ),
          ),
        // Dikey ekranda sol panel üstte, yüksekliği içeriği kadar (sınırsız yükseklikte Spacer çöker).
        dikey ? SizedBox(height: 1.4 * u) : const Spacer(),
        ?uye,
        SizedBox(height: .8 * u),
        Row(key: _tk.alt, children: [
          Container(
            width: .7 * u,
            height: .7 * u,
            decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF4ADE80), boxShadow: [BoxShadow(color: const Color(0x334ADE80), spreadRadius: .3 * u)]),
          ),
          SizedBox(width: u),
          Text('Bağlı', style: TextStyle(fontSize: u, fontWeight: FontWeight.w500, color: const Color(0xCCFFFFFF))),
          const Spacer(),
          if (kasiyer.isNotEmpty) Flexible(child: Text('Kasiyeriniz: $kasiyer', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: u, fontWeight: FontWeight.w500, color: const Color(0xCCFFFFFF)))),
        ]),
      ]),
    );
  }

  List<String> get _ipuclari {
    final ozel = ((_tema['ipuclari'] as List?) ?? const []).map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList();
    final l = ozel.isNotEmpty ? ozel : [_tyazi('ipucu', 'Siparişiniz bu ekranda anlık görünür'), 'Kampanya ve indirimler sepetinize otomatik yansır', 'Bizi tercih ettiğiniz için teşekkür ederiz'];
    return _goster('ipucu_dongu') ? l : l.sublist(0, 1);
  }

  Widget _kvBaslik(double u, IconData ik, String baslik, String alt, {Widget? sag, bool yesil = false}) => Container(
        padding: EdgeInsets.fromLTRB(2 * u, 1.6 * u, 2 * u, 1.2 * u),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _cizgi))),
        child: Row(children: [
          Container(
            width: 2.8 * u,
            height: 2.8 * u,
            decoration: BoxDecoration(color: yesil ? _c('yesil_acik', 0xFFE8F8EE) : _markaAcik, borderRadius: BorderRadius.circular(.9 * u)),
            child: Icon(ik, size: 1.6 * u, color: yesil ? _yesil : _marka),
          ),
          SizedBox(width: u),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(baslik, style: TextStyle(fontSize: 1.6 * u, fontWeight: FontWeight.w700, height: 1.25, color: _ink)),
              if (alt.isNotEmpty) Text(alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: u, fontWeight: FontWeight.w500, color: _soluk)),
            ]),
          ),
          ?sag,
        ]),
      );

  Widget _kvKarsilama(double u) {
    final azHareket = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final kamp = _tyazi('kampanya', '');
    final kampAlt = _tyazi('kampanya_alt', '');
    Widget cip(IconData ik, String y) => Container(
          margin: EdgeInsets.symmetric(horizontal: .4 * u),
          padding: EdgeInsets.symmetric(horizontal: 1.1 * u, vertical: .6 * u),
          decoration: BoxDecoration(color: _c('alan', 0xFFF1F3F9), borderRadius: BorderRadius.circular(999), border: Border.all(color: _cizgi)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(ik, size: 1.4 * u, color: _marka),
            SizedBox(width: .5 * u),
            Text(y, style: TextStyle(fontSize: 1.05 * u, fontWeight: FontWeight.w600, color: _ikinci)),
          ]),
        );
    final ikon = Container(
      width: 9 * u,
      height: 9 * u,
      decoration: BoxDecoration(color: _markaAcik, shape: BoxShape.circle),
      child: Icon(Icons.coffee_outlined, size: 4.3 * u, color: _marka),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _kvBaslik(u, Icons.shopping_bag_outlined, _tyazi('siparis', 'Siparişiniz'), 'Ürünleriniz eklendikçe burada görünür'),
      Expanded(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(2 * u),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                width: 12 * u,
                height: 12 * u,
                child: Stack(alignment: Alignment.center, children: [
                  if (!azHareket && _goster('nefes'))
                    // Halkalar kendi katmanında: gölgeli beyaz kart her karede yeniden boyanmaz.
                    RepaintBoundary(
                      child: AnimatedBuilder(
                      animation: _sahne,
                      builder: (_, _) {
                        final t = _sahneSaat.elapsedMilliseconds / 3000.0;
                        return Stack(alignment: Alignment.center, children: [
                          for (final f in [t % 1, (t + .5) % 1])
                            Opacity(
                              opacity: (.35 * (1 - f)).clamp(0, 1),
                              child: Container(
                                width: 11.4 * u * (.8 + .55 * f),
                                height: 11.4 * u * (.8 + .55 * f),
                                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _marka, width: 2)),
                              ),
                            ),
                        ]);
                      },
                      ),
                    ),
                  ikon,
                ]),
              ),
              SizedBox(height: 1.2 * u),
              Text(_yazi('karsilama', 'Hoş geldiniz'), textAlign: TextAlign.center, style: TextStyle(fontSize: 2.6 * u, fontWeight: FontWeight.w800, letterSpacing: -.02 * 2.6 * u, color: _ink)),
              SizedBox(height: .4 * u),
              Text('Siparişinizi kasiyerimize söyleyin, tutarı buradan takip edin.', textAlign: TextAlign.center, style: TextStyle(fontSize: 1.3 * u, color: _ikinci)),
              if (_goster('odeme_cipleri')) ...[
                SizedBox(height: 2 * u),
                Wrap(alignment: WrapAlignment.center, runSpacing: .8 * u, children: [
                  cip(Icons.credit_card_rounded, 'Kart'),
                  cip(Icons.contactless_outlined, 'Temassız'),
                  cip(Icons.payments_outlined, 'Nakit'),
                  cip(Icons.qr_code_2_rounded, 'QR'),
                ]),
              ],
            ]),
          ),
        ),
      ),
      if (kamp.isNotEmpty)
        Container(
          padding: EdgeInsets.symmetric(horizontal: 2 * u, vertical: 1.3 * u),
          decoration: BoxDecoration(color: _markaAcik, border: Border(top: BorderSide(color: _cizgi))),
          child: Row(children: [
            Container(
              padding: EdgeInsets.symmetric(horizontal: .8 * u, vertical: .35 * u),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(.5 * u), gradient: LinearGradient(colors: [_c('kavis_1', 0xFF6366F1), _c('kavis_2', 0xFF7C3AED)])),
              child: Text('KAMPANYA', style: TextStyle(fontSize: .9 * u, fontWeight: FontWeight.w800, letterSpacing: .1 * u, color: Colors.white)),
            ),
            SizedBox(width: 1.4 * u),
            Flexible(child: Text(kamp, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 1.25 * u, fontWeight: FontWeight.w700, color: _ink))),
            if (kampAlt.isNotEmpty) ...[SizedBox(width: u), Flexible(child: Text('· $kampAlt', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 1.05 * u, color: _ikinci)))],
          ]),
        ),
    ]);
  }

  Widget _kvSiparis(double u, List<Map> kalemler) {
    final simdi = DateTime.now();
    final saat = '${_iki(simdi.hour)}:${_iki(simdi.minute)}';
    final no = '${_d['siparis_no'] ?? ''}'.trim();
    final baslik = '${_d['baslik'] ?? ''}'.trim();
    final alt = [no.isNotEmpty ? 'Sipariş no $no' : baslik, saat].where((e) => e.isNotEmpty).join(' · ');
    final adetToplam = kalemler.fold<int>(0, (a, k) => a + _i(k['adet']));
    final odenen = _i(_d['odenen_minor']);
    final kalan = _i(_d['kalan_minor']);
    final kismi = odenen > 0 && kalan > 0;
    final tutar = kismi ? kalan : _i(_d['toplam_minor']);
    final indRenk = _c('indirim', 0xFF16A34A);
    Widget ozet(String a, String b, {bool ind = false}) => Padding(
          padding: EdgeInsets.only(bottom: .4 * u),
          child: Row(children: [
            Text(a, style: TextStyle(fontSize: 1.15 * u, color: ind ? indRenk : _ikinci, fontWeight: ind ? FontWeight.w600 : FontWeight.w400)),
            const Spacer(),
            Text(b, style: TextStyle(fontSize: 1.15 * u, color: ind ? indRenk : _ikinci, fontWeight: ind ? FontWeight.w600 : FontWeight.w400)),
          ]),
        );
    Widget satir(int i) {
      final k = kalemler[i];
      final ad = '${k['ad'] ?? ''}';
      final ikram = k['ikram'] == true;
      final adet = _i(k['adet']);
      final son = i == kalemler.length - 1 && kalemler.length > 1;
      final g = _urunGorseli(ad);
      final harf = Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(gradient: _harfZemin(ad)),
        child: Text(ad.isEmpty ? '?' : ad.characters.first.toUpperCase(), style: TextStyle(fontSize: 1.4 * u, fontWeight: FontWeight.w800, color: Colors.white)),
      );
      final se = [
        '${k['varyant'] ?? ''}',
        if (_ayar['birim'] != false && adet > 1 && !ikram) '${para(_i(k['birim_fiyat_minor']))} / adet',
        '${k['not'] ?? ''}',
      ].where((e) => e.trim().isNotEmpty).join(' · ');
      final liste = _i(k['liste_tutar_minor']);
      final etiket = '${k['etiket'] ?? ''}'.trim();
      return Container(
        padding: EdgeInsets.all(.9 * u),
        decoration: BoxDecoration(
          color: son ? _c('son_kalem', 0xFFEEF0FF) : null,
          borderRadius: BorderRadius.circular(1.1 * u),
          border: i == 0 || son || (i > 0 && i - 1 == kalemler.length - 1) ? null : Border(top: BorderSide(color: _c('ayrac', 0xFFE4E6F0))),
        ),
        child: Opacity(
          opacity: ikram ? .85 : 1,
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(u),
              child: SizedBox.square(dimension: 3.6 * u, child: g == null ? harf : ColoredBox(color: _c('gorsel_zemin', 0xFFF1F3F9), child: UrunGorseli(g, yedek: harf, onbellekGenislik: _cw(3.6 * u)))),
            ),
            SizedBox(width: 1.2 * u),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Flexible(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 1.4 * u, fontWeight: FontWeight.w700, height: 1.3, color: _ink))),
                  if (son)
                    Container(
                      margin: EdgeInsets.only(left: .6 * u),
                      padding: EdgeInsets.symmetric(horizontal: .5 * u, vertical: .15 * u),
                      decoration: BoxDecoration(color: _marka, borderRadius: BorderRadius.circular(.4 * u)),
                      child: Text('YENİ', style: TextStyle(fontSize: .8 * u, fontWeight: FontWeight.w800, letterSpacing: .08 * u, color: Colors.white)),
                    ),
                ]),
                if (se.isNotEmpty) Text(se, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 1.02 * u, color: _soluk)),
              ]),
            ),
            SizedBox(width: 1.2 * u),
            Container(
              padding: EdgeInsets.symmetric(horizontal: .7 * u, vertical: .25 * u),
              decoration: BoxDecoration(color: _c('alan', 0xFFF1F3F9), borderRadius: BorderRadius.circular(.6 * u)),
              child: Text('×$adet', style: TextStyle(fontSize: 1.15 * u, fontWeight: FontWeight.w700, color: _ikinci)),
            ),
            SizedBox(width: 1.2 * u),
            ConstrainedBox(
              constraints: BoxConstraints(minWidth: 8 * u),
              child: ikram
                  ? Align(alignment: Alignment.centerRight, widthFactor: 1, child: Text('İkram', style: TextStyle(fontSize: 1.1 * u, fontWeight: FontWeight.w700, color: const Color(0xFF047857))))
                  : Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                      if (liste > _i(k['tutar_minor'])) Text(para(liste), style: TextStyle(fontSize: u, color: _soluk, decoration: TextDecoration.lineThrough)),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        if (etiket.isNotEmpty)
                          Container(
                            margin: EdgeInsets.only(right: .5 * u),
                            padding: EdgeInsets.symmetric(horizontal: .5 * u, vertical: .1 * u),
                            decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(999)),
                            child: Text(etiket, style: TextStyle(fontSize: .75 * u, fontWeight: FontWeight.w800, color: const Color(0xFFB45309))),
                          ),
                        Text(para(_i(k['tutar_minor'])), style: TextStyle(fontSize: 1.4 * u, fontWeight: FontWeight.w700, color: _ink)),
                      ]),
                    ]),
            ),
          ]),
        ),
      );
    }

    final oneri = _d['oneri'] is Map ? _d['oneri'] as Map : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _kvBaslik(u, Icons.shopping_bag_outlined, _tyazi('siparis', 'Siparişiniz'), alt,
          sag: Container(
            padding: EdgeInsets.symmetric(horizontal: u, vertical: .4 * u),
            decoration: BoxDecoration(color: _markaAcik, borderRadius: BorderRadius.circular(999)),
            child: Text('$adetToplam ürün', style: TextStyle(fontSize: u, fontWeight: FontWeight.w700, color: _marka)),
          )),
      Expanded(
        child: ListView.builder(
          controller: _liste,
          padding: EdgeInsets.symmetric(horizontal: 1.2 * u, vertical: .6 * u),
          itemCount: kalemler.length,
          itemBuilder: (_, i) => satir(i),
        ),
      ),
      if (oneri != null) Padding(padding: EdgeInsets.fromLTRB(1.2 * u, 0, 1.2 * u, .8 * u), child: _tekOneri(oneri, 1.05 * u)),
      Container(
        padding: EdgeInsets.fromLTRB(2 * u, 1.1 * u, 2 * u, 0),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: _cizgi))),
        child: Column(children: [
          ozet('Ara toplam', para(_i(_d['ara_toplam_minor']))),
          if (_i(_d['hh_minor']) > 0) ozet('Happy Hour', '−${para(_i(_d['hh_minor']))}', ind: true),
          if (_i(_d['capraz_minor']) > 0) ozet('Kampanya indirimi', '−${para(_i(_d['capraz_minor']))}', ind: true),
          if (_i(_d['indirim_minor']) > 0) ozet('İndirim', '−${para(_i(_d['indirim_minor']))}', ind: true),
          if (kismi) ozet('Ödenen', para(odenen)),
        ]),
      ),
      Container(
        margin: EdgeInsets.fromLTRB(1.2 * u, u, 1.2 * u, 1.2 * u),
        padding: EdgeInsets.symmetric(horizontal: 1.8 * u, vertical: 1.3 * u),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(1.2 * u),
          gradient: LinearGradient(colors: [_c('toplam_zemin', 0xFF4F46E5), _c('toplam_2', 0xFF7C3AED)]),
          boxShadow: [BoxShadow(color: _c('toplam_zemin', 0xFF4F46E5).withValues(alpha: .35), blurRadius: 2 * u, offset: Offset(0, u))],
        ),
        child: Row(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(kismi ? 'KALAN' : 'ÖDENECEK', style: TextStyle(fontSize: u, fontWeight: FontWeight.w600, letterSpacing: .08 * u, color: const Color(0xBFFFFFFF))),
            Text(kismi ? _tyazi('kalan', 'Kalan tutar') : _tyazi('toplam', 'Toplam'), style: TextStyle(fontSize: 1.3 * u, fontWeight: FontWeight.w700, color: Colors.white)),
          ]),
          SizedBox(width: u),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: _sayi(tutar)),
                  WidgetSpan(alignment: PlaceholderAlignment.top, child: Padding(padding: EdgeInsets.only(left: .3 * u), child: Text('₺', style: TextStyle(fontSize: 1.8 * u, fontWeight: FontWeight.w700, color: Colors.white)))),
                ]),
                style: TextStyle(fontSize: 3.6 * u, fontWeight: FontWeight.w800, letterSpacing: -.03 * 3.6 * u, color: Colors.white),
              ),
            ),
          ),
        ]),
      ),
    ]);
  }

  Widget _kvOdendi(double u) {
    final simdi = DateTime.now();
    final no = '${_d['siparis_no'] ?? ''}'.trim();
    final toplam = _i(_d['toplam_minor']);
    final yontem = '${_d['odeme_yontemi'] ?? ''}'.trim();
    final sad = _d['sadakat'] as Map?;
    final kartlar = (sad?['kartlar'] as List?)?.whereType<Map>().toList() ?? const <Map>[];
    String kazanim() {
      if (kartlar.isNotEmpty) {
        final k = kartlar.first;
        final h = _i(k['hedef']);
        final dm = _i(k['damga']);
        if (dm >= h && h > 0) return 'Ödülünüz hazır · kasada isteyebilirsiniz';
        return _i(k['artis']) > 0 ? '+${_i(k['artis'])} damga kazandınız · ${math.min(h, dm)} / $h' : 'Kazanımınız işlendi';
      }
      return 'Puanınız hesabınıza işlendi';
    }

    Widget rozet(String m, Color y, Color z) => Container(
          margin: EdgeInsets.only(top: 1.2 * u),
          padding: EdgeInsets.symmetric(horizontal: 1.1 * u, vertical: .5 * u),
          decoration: BoxDecoration(color: z, borderRadius: BorderRadius.circular(999)),
          child: Text(m, style: TextStyle(fontSize: 1.1 * u, fontWeight: FontWeight.w600, color: y)),
        );
    Widget kutu(String et, Widget d) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(et, style: TextStyle(fontSize: u, fontWeight: FontWeight.w600, letterSpacing: .08 * u, color: _soluk)),
          d,
        ]);
    final yesilAcik = _c('yesil_acik', 0xFFE8F8EE);
    return Stack(fit: StackFit.expand, children: [
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _kvBaslik(u, Icons.check_rounded, _tyazi('odendi_alt', 'Ödemeniz alındı'), [yontem, '${_iki(simdi.hour)}:${_iki(simdi.minute)}'].where((e) => e.isNotEmpty).join(' · '), yesil: true),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(2 * u),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 9 * u,
                  height: 9 * u,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: yesilAcik, boxShadow: [BoxShadow(color: _yesil.withValues(alpha: .08), spreadRadius: 1.2 * u)]),
                  child: AnimatedBuilder(animation: _tesekkurA, builder: (_, _) => CustomPaint(painter: _KvTikBoya(_yesil, (_tesekkurA.value / .25).clamp(0.0, 1.0)))),
                ),
                SizedBox(height: 1.6 * u),
                Text(_yazi('tesekkur', 'Teşekkür ederiz'), textAlign: TextAlign.center, style: TextStyle(fontSize: 3 * u, fontWeight: FontWeight.w800, letterSpacing: -.02 * 3 * u, height: 1.1, color: _ink)),
                SizedBox(height: .3 * u),
                Text(no.isNotEmpty ? 'Siparişiniz hazırlanıyor, numaranız çağrılınca alabilirsiniz.' : _tyazi('yine', 'Yine bekleriz'),
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 1.3 * u, color: _ikinci)),
                if (no.isNotEmpty || toplam > 0)
                  Container(
                    margin: EdgeInsets.only(top: 2 * u),
                    padding: EdgeInsets.symmetric(horizontal: 1.8 * u, vertical: u),
                    decoration: BoxDecoration(color: _c('alan', 0xFFF1F3F9), borderRadius: BorderRadius.circular(1.2 * u), border: Border.all(color: _cizgi)),
                    child: IntrinsicHeight(
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (no.isNotEmpty) kutu('SIRA NO', Text(no, style: TextStyle(fontSize: 2.6 * u, fontWeight: FontWeight.w800, height: 1.2, color: _marka))),
                        if (no.isNotEmpty && toplam > 0) Container(width: 1, margin: EdgeInsets.symmetric(horizontal: 1.2 * u), color: _cizgi),
                        if (toplam > 0) kutu('ÖDENEN', Text(para(toplam), style: TextStyle(fontSize: 1.4 * u, fontWeight: FontWeight.w700, color: _ink))),
                      ]),
                    ),
                  ),
                if (sad != null) rozet(kazanim(), _yesil, yesilAcik),
                if (_tasarruf > 0) rozet('Bu alışverişte ${para(_tasarruf)} kazandınız', _c('kazanc_yazi', 0xFFB45309), _c('kazanc_zemin', 0xFFFEF6E3)),
              ]),
            ),
          ),
        ),
      ]),
      if (_goster('konfeti'))
        IgnorePointer(child: AnimatedBuilder(animation: _tesekkurA, builder: (_, _) => CustomPaint(painter: _KonfetiBoya(_tesekkurA.value)))),
    ]);
  }

  Widget _bulutZemin(Size s) {
    final m = s.longestSide * .5;
    Widget bulut(Color c) => Container(
          width: m * 2,
          height: m * 2,
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [c.withValues(alpha: .5), c.withValues(alpha: 0)])),
        );
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
        animation: _bulut,
        builder: (_, _) {
          final t = Curves.easeInOut.transform(_bulut.value);
          return Stack(children: [
            Positioned(right: -m * .8 + t * m * .08, top: -m * 1.0 + t * m * .06, child: Transform.scale(scale: 1 + t * .08, child: bulut(_c('bulut_1', 0xFFDCD6FF)))),
            Positioned(left: -m * .9 - t * m * .08, bottom: -m * 1.1 + t * m * .06, child: Transform.scale(scale: 1 + t * .08, child: bulut(_c('bulut_2', 0xFFD4F0E6)))),
          ]);
        },
        ),
      ),
    );
  }

  Widget _ust(double em, bool siparis, bool dikey) {
    final simdi = DateTime.now();
    final baslik = _d['baslik'] as String?;
    final marka = '${_d['marka'] ?? 'BamBumPOS'}';
    final logoVar = '${_d['logo'] ?? ''}'.isNotEmpty || marka == 'BamBumPOS';
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: (dikey ? 1 : 2.4) * em, vertical: (dikey ? 1 : 1.3) * em),
      child: Row(children: [
        logoVar
            ? _logo(2.9 * em, .85 * em, 1.4 * em, golge: [BoxShadow(color: const Color(0x4014161F), blurRadius: .9 * em, spreadRadius: -.3 * em, offset: Offset(0, .3 * em))])
            : _logo(2.1 * 1.4 * em * .72, .6 * em, 1.4 * em),
        SizedBox(width: .85 * em),
        Expanded(
            child: Row(children: [
        Flexible(child: Text(marka, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 1.35 * em, fontWeight: FontWeight.w700, letterSpacing: -.02 * em))),
        if (siparis && baslik != null && baslik.isNotEmpty) ...[
          SizedBox(width: .85 * em),
          Container(
            padding: EdgeInsets.symmetric(horizontal: .9 * em, vertical: .3 * em),
            decoration: BoxDecoration(color: _kart, borderRadius: BorderRadius.circular(999), border: Border.all(color: _cizgi)),
            child: Text(baslik, maxLines: 1, style: TextStyle(fontSize: .95 * em, fontWeight: FontWeight.w600, color: _ikinci)),
          ),
        ],
        ])),
        SizedBox(width: em),
        if (_goster('tarih')) Text('${simdi.day} ${_aylar[simdi.month - 1]} ${_gunler[simdi.weekday - 1]}', style: TextStyle(fontSize: .95 * em, color: _soluk)),
        if (_goster('tarih') && _goster('saat')) SizedBox(width: .7 * em),
        if (_goster('saat')) Text('${_iki(simdi.hour)}:${_iki(simdi.minute)}', style: TextStyle(fontSize: 1.7 * em, fontWeight: FontWeight.w700, letterSpacing: -.03 * em)),
      ]),
    );
  }

  Widget _imza(double em) => Padding(
        padding: EdgeInsets.only(top: .2 * em, bottom: .8 * em),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Opacity(opacity: .8, child: BambumIsaret(boy: .9 * em)),
          SizedBox(width: .35 * em),
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'BamBum'),
              TextSpan(text: 'POS', style: TextStyle(color: _c('imza_pos', 0xFFA39AF0))),
            ]),
            style: TextStyle(fontSize: .8 * em, fontWeight: FontWeight.w700, color: _c('imza', 0xFFB3B6C1)),
          ),
        ]),
      );

  String get _selam {
    final h = DateTime.now().hour;
    return h >= 5 && h < 12 ? 'Günaydın' : (h >= 12 && h < 18 ? 'İyi günler' : (h >= 18 && h < 23 ? 'İyi akşamlar' : 'İyi geceler'));
  }

  Widget _beklemeEkrani(double em) {
    Widget cip(IconData ikon, String yazi) => Container(
          margin: EdgeInsets.symmetric(horizontal: .3 * em),
          padding: EdgeInsets.symmetric(horizontal: 1 * em, vertical: .5 * em),
          decoration: BoxDecoration(color: _kart, borderRadius: BorderRadius.circular(999), border: Border.all(color: _cizgi)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(ikon, size: 1.25 * em, color: _ikinci),
            SizedBox(width: .45 * em),
            Text(yazi, style: TextStyle(fontSize: .95 * em, fontWeight: FontWeight.w600, color: _ikinci)),
          ]),
        );
    final halka = Container(
      padding: EdgeInsets.all(.7 * em),
      decoration: BoxDecoration(
        color: _kart,
        borderRadius: BorderRadius.circular(2.6 * em),
        border: Border.all(color: _cizgi),
        boxShadow: [BoxShadow(color: _marka.withValues(alpha: .35), blurRadius: 4 * em, spreadRadius: -1.6 * em, offset: Offset(0, 2.2 * em))],
      ),
      child: _logo(8.5 * em, 2 * em, 4 * em),
    );
    final canli = _goster('nefes');
    final marka = '${_d['marka'] ?? ''}'.trim();
    final ayarMetni = _yazi('karsilama', 'Hoş geldiniz');
    final baslik = canli && _goster('karsilama_dongu') && (_karsilamaTik ~/ 2).isOdd && marka.isNotEmpty ? marka : ayarMetni;
    // 2026-12-16: işletmenin kendi bilgi satırları (tema.ipuclari, konsoldan); dönüş kapatılabilir.
    final ozelIp = [for (final x in (_tema['ipuclari'] as List?) ?? const []) if ('$x'.trim().isNotEmpty) '$x'.trim()];
    final ipuclari = ozelIp.isNotEmpty
        ? ozelIp
        : [_tyazi('ipucu', 'Siparişiniz bu ekranda anlık görünür'), 'Kampanya ve indirimler sepetinize otomatik yansır', 'Bizi tercih ettiğiniz için teşekkür ederiz'];
    final ipucu = canli && _goster('ipucu_dongu') ? ipuclari[_karsilamaTik % ipuclari.length] : ipuclari.first;
    final sahneBoy = 16.5 * em;
    final ikinci = _c('harf_2', 0xFF2563EB);
    final basStil = TextStyle(fontSize: 3.8 * em, fontWeight: FontWeight.w800, letterSpacing: -.035 * 3.8 * em, height: 1.1, color: _ink);
    return Stack(children: [
      if (canli)
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _sahne,
                builder: (_, _) => CustomPaint(painter: _ParcaBoya(_sahneSaat.elapsedMilliseconds / 1000, _marka, em)),
              ),
            ),
          ),
        ),
      Center(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              width: sahneBoy,
              height: sahneBoy,
              child: Stack(alignment: Alignment.center, children: [
                if (canli)
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _sahne,
                        builder: (_, _) => CustomPaint(painter: _SahneBoya(_sahneSaat.elapsedMilliseconds / 1000, _marka, ikinci, em)),
                      ),
                    ),
                  ),
                canli
                    ? RepaintBoundary(
                        child: AnimatedBuilder(
                          animation: _nefes,
                          builder: (_, c) => Transform.translate(offset: Offset(0, -.4 * em * Curves.easeInOut.transform(_nefes.value)), child: c),
                          // Gölgeli logo kutusu bir kez boyanır; her karede yalnız kayar.
                          child: RepaintBoundary(child: halka),
                        ),
                      )
                    : halka,
              ]),
            ),
            SizedBox(height: .6 * em),
            if (_goster('selam'))
              canli
                  ? _Kademeli(
                      key: ValueKey('selam$_selam'),
                      parcalar: _selam.replaceAll('i', 'İ').toUpperCase().split(''),
                      aralik: 45,
                      bulanik: false,
                      stil: TextStyle(fontSize: 1.05 * em, fontWeight: FontWeight.w700, letterSpacing: .2 * em, color: _marka),
                    )
                  : Text(_selam.replaceAll('i', 'İ').toUpperCase(), style: TextStyle(fontSize: 1.05 * em, fontWeight: FontWeight.w700, letterSpacing: .2 * em, color: _marka)),
            SizedBox(height: .15 * em),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 14 * 3.8 * em),
              child: canli
                  ? _Kademeli(key: ValueKey('b$baslik'), parcalar: baslik.split(' '), aralik: 130, bulanik: true, bosluk: true, stil: basStil)
                  : Text(baslik, textAlign: TextAlign.center, style: basStil),
            ),
            SizedBox(height: .55 * em),
            TweenAnimationBuilder<double>(
              key: ValueKey('c$baslik'),
              tween: Tween(begin: canli ? 0 : 1, end: 1),
              duration: const Duration(milliseconds: 1100),
              curve: const Interval(.4, 1, curve: Curves.easeOutCubic),
              builder: (_, v, _) => Opacity(
                opacity: v,
                child: Transform.scale(
                  scaleX: v,
                  child: Container(
                    width: 7 * em,
                    height: .22 * em,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      gradient: LinearGradient(colors: [_marka.withValues(alpha: 0), _marka, ikinci, ikinci.withValues(alpha: 0)]),
                    ),
                  ),
                ),
              ),
            ),
            if (_goster('ipucu')) ...[
              SizedBox(height: .9 * em),
              SizedBox(
                height: 1.6 * em,
                child: ClipRect(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 500),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (c, a) {
                      final girer = c.key == ValueKey(ipucu);
                      return FadeTransition(
                        opacity: a,
                        child: SlideTransition(position: Tween<Offset>(begin: Offset(0, girer ? 1 : -1), end: Offset.zero).animate(a), child: c),
                      );
                    },
                    child: Text(ipucu, key: ValueKey(ipucu), textAlign: TextAlign.center, style: TextStyle(fontSize: 1.15 * em, color: _ikinci)),
                  ),
                ),
              ),
            ],
          ]),
        ),
      ),
      if (_goster('odeme_cipleri'))
        Positioned(
          left: 0,
          right: 0,
          bottom: 2.6 * em,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final (i, (ik, y)) in [(Icons.credit_card_rounded, 'Kart'), (Icons.contactless_outlined, 'Temassız'), (Icons.payments_outlined, 'Nakit')].indexed)
              TweenAnimationBuilder<double>(
                tween: Tween(begin: canli ? 0 : 1, end: 1),
                duration: Duration(milliseconds: 700 + 120 * i),
                curve: Interval(i * .15, 1, curve: Curves.easeOutCubic),
                builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, (1 - v) * em), child: c)),
                child: cip(ik, y),
              ),
          ]),
        ),
    ]);
  }

  int get _tasarruf {
    final kalemler = (_d['kalemler'] as List? ?? const []).whereType<Map>();
    final satir = kalemler.fold<int>(0, (a, k) => a + (_i(k['liste_tutar_minor']) - _i(k['tutar_minor'])).clamp(0, 1 << 40));
    final ikram = kalemler.where((k) => k['ikram'] == true).fold<int>(0, (a, k) => a + _i(k['birim_fiyat_minor']) * (_i(k['adet']) == 0 ? 1 : _i(k['adet'])));
    final hh = _i(_d['hh_minor']);
    return _i(_d['indirim_minor']) + (hh > 0 && satir == 0 ? hh : 0) + satir + ikram;
  }

  Widget _tesekkurEkrani(double em) {
    final toplam = _i(_d['toplam_minor']);
    final kazanc = _tasarruf;
    final sad = _d['sadakat'] as Map?;
    return Stack(children: [
      if (_goster('konfeti'))
        Positioned.fill(child: IgnorePointer(child: AnimatedBuilder(animation: _tesekkurA, builder: (_, _) => CustomPaint(painter: _KonfetiBoya(_tesekkurA.value))))),
      Center(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedBuilder(
              animation: _tesekkurA,
              builder: (_, _) => SizedBox(width: 7.5 * em, height: 7.5 * em, child: CustomPaint(painter: _TikBoya(_tesekkurA.value * 3600 / 1150))),
            ),
            SizedBox(height: 1.3 * em),
            Text(_yazi('tesekkur', 'Teşekkür ederiz'), textAlign: TextAlign.center, style: TextStyle(fontSize: 3.8 * em, fontWeight: FontWeight.w800, letterSpacing: -.035 * 3.8 * em, height: 1.08)),
            SizedBox(height: .35 * em),
            Text(_tyazi('odendi_alt', 'Ödemeniz alındı'), style: TextStyle(fontSize: 1.25 * em, color: _ikinci)),
            if (toplam > 0) ...[
              SizedBox(height: 1.2 * em),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 1.1 * 2.3 * em, vertical: .35 * 2.3 * em),
                decoration: BoxDecoration(
                  color: _kart,
                  borderRadius: BorderRadius.circular(.7 * 2.3 * em),
                  border: Border.all(color: _cizgi),
                  boxShadow: [BoxShadow(color: const Color(0x4D14161F), blurRadius: 2 * em, spreadRadius: -1.2 * em, offset: Offset(0, em))],
                ),
                child: Text(para(toplam), style: TextStyle(fontSize: 2.3 * em, fontWeight: FontWeight.w800, color: _yesil)),
              ),
            ],
            if (kazanc > 0) ...[
              SizedBox(height: .9 * em),
              Text('Bu alışverişte ${para(kazanc)} kazandınız', style: TextStyle(fontSize: 1.15 * em, fontWeight: FontWeight.w600, color: _c('kazanc_yazi', 0xFFB45309))),
            ],
            if (sad != null && ((sad['kartlar'] as List?) ?? const []).isNotEmpty) ...[
              SizedBox(height: 1.1 * em),
              _tesekkurKart(sad, em),
            ] else if (sad != null) ...[
              SizedBox(height: .6 * em),
              Text.rich(TextSpan(children: [
                WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsets.only(right: .35 * em), child: Icon(Icons.credit_card_rounded, size: 1.2 * em, color: _marka))),
                TextSpan(text: '${sadakatMaske('${sad['uye_adi'] ?? ''}')} · puanınız hesabınıza işlendi'),
              ]), style: TextStyle(fontSize: 1.1 * em, color: _ikinci)),
            ],
            SizedBox(height: 2 * em),
            Text(_tyazi('yine', 'Yine bekleriz').toUpperCase(), style: TextStyle(fontSize: .95 * em, fontWeight: FontWeight.w600, letterSpacing: .25 * em, color: _soluk)),
          ]),
        ),
      ),
    ]);
  }

  /* ───────── SADAKAT (2026-12-19, web MusteriEkran v3 birebir: kurumsal kart) ───────── */

  Map? get _qr => _d['sadakat_qr'] as Map?;

  /// Kod süresi dolmadıysa ve sipariş ekranındaysak QR çizilir (kasa yenisini gönderir).
  bool get _qrGecerli {
    final q = _qr;
    if (q == null || '${q['url'] ?? ''}'.isEmpty || _d['durum'] != 'siparis') return false;
    final b = _i(q['bitis']);
    return b == 0 || b > DateTime.now().millisecondsSinceEpoch;
  }

  String _damga(Map k, int n, {bool islendi = false}) {
    final hedef = _i(k['hedef']);
    final dolu = math.min(hedef, _i(k['damga']));
    final artis = _i(k['artis']);
    if (islendi) return n <= dolu ? (n > dolu - artis ? 'yeni' : 'dolu') : '';
    if (n <= dolu) return 'dolu';
    if (n <= dolu + artis) return 'bekl';
    return '';
  }

  Widget _izgara(Map k, double em, {bool islendi = false}) {
    final n = math.min(_i(k['hedef']), 12);
    return Row(children: [
      for (var i = 1; i <= n; i++) ...[
        if (i > 1) SizedBox(width: .3 * em),
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 1.5 * em),
            child: AspectRatio(
              aspectRatio: 1,
              child: () {
                final t = _damga(k, i, islendi: islendi);
                return Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: t == 'dolu' || t == 'yeni' ? _marka : (t == 'bekl' ? _markaAcik : null),
                    border: t == 'dolu' || t == 'yeni' ? null : Border.all(color: t == 'bekl' ? _marka : _cizgi, width: 1.5),
                    boxShadow: t == 'yeni' ? [BoxShadow(color: _markaAcik, spreadRadius: .2 * em)] : null,
                  ),
                );
              }(),
            ),
          ),
        ),
      ],
    ]);
  }

  Widget _rozet(String m, double em) => Container(
        padding: EdgeInsets.symmetric(horizontal: .65 * em, vertical: .2 * em),
        decoration: BoxDecoration(color: _markaAcik, borderRadius: BorderRadius.circular(99)),
        child: Text(m, style: TextStyle(fontSize: .78 * em, fontWeight: FontWeight.w700, color: _marka)),
      );

  Widget _kartSatiri(Map k, double em, {bool islendi = false}) {
    final hedef = _i(k['hedef']);
    final damga = math.min(hedef, _i(k['damga']));
    return Container(
      margin: EdgeInsets.only(top: .75 * em),
      padding: EdgeInsets.only(top: .7 * em),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: _cizgi))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Expanded(child: Text('${k['ad'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: .9 * em, color: _ikinci))),
          Text.rich(TextSpan(children: [
            TextSpan(text: '$damga', style: TextStyle(fontWeight: FontWeight.w700, color: _ink)),
            TextSpan(text: '/$hedef', style: TextStyle(fontWeight: FontWeight.w500, color: _soluk)),
          ]), style: TextStyle(fontSize: .9 * em, fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
        SizedBox(height: .45 * em),
        _izgara(k, em, islendi: islendi),
        if (!islendi && _i(k['artis']) > 0) Padding(padding: EdgeInsets.only(top: .45 * em), child: _rozet('+${_i(k['artis'])} damga · ödeme sonrası', em)),
        if (islendi && hedef > 0 && _i(k['damga']) >= hedef) Padding(padding: EdgeInsets.only(top: .45 * em), child: _rozet('Ödülünüz hazır · kasada isteyebilirsiniz', em)),
      ]),
    );
  }

  Widget _ikonKutu(IconData ik, double em) => Container(
        width: 2.3 * em,
        height: 2.3 * em,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: _markaAcik, borderRadius: BorderRadius.circular(.65 * em)),
        child: Icon(ik, size: 1.25 * em, color: _marka),
      );

  Widget _etiket(String t, double em) =>
      Text(t.toUpperCase(), style: TextStyle(fontSize: .72 * em, fontWeight: FontWeight.w600, letterSpacing: .1 * em, color: _soluk));

  /// Bağlı üye: maskeli ad + damga ızgaraları (+ bu alışverişin bekleyen damgası) + puan.
  Widget _sadakatKart(Map sad, double em) {
    final kartlar = ((sad['kartlar'] as List?) ?? const []).whereType<Map>().toList();
    final kazanim = ((sad['kazanim'] as List?) ?? const []).whereType<Map>().toList();
    final puan = sad['puan'] as Map?;
    final bakiye = '${sad['bakiye_metni'] ?? ''}';
    Widget cizgiSatir(String a, String b) => Container(
          margin: EdgeInsets.only(top: .7 * em),
          padding: EdgeInsets.only(top: .65 * em),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: _cizgi))),
          child: Row(children: [
            Expanded(child: Text(a, style: TextStyle(fontSize: .9 * em, color: _ikinci))),
            Text(b, style: TextStyle(fontSize: .9 * em, fontWeight: FontWeight.w700, color: _marka, fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
        );
    return Container(
      margin: EdgeInsets.only(top: em),
      padding: EdgeInsets.symmetric(horizontal: em, vertical: .85 * em),
      decoration: BoxDecoration(color: _kart, borderRadius: BorderRadius.circular(.9 * em), border: Border.all(color: _cizgi)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _ikonKutu(Icons.credit_card_rounded, em),
          SizedBox(width: .75 * em),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _etiket('Sadakat üyesi', em),
              Text(sadakatMaske('${sad['uye_adi'] ?? ''}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 1.05 * em, fontWeight: FontWeight.w700, color: _ink)),
              if (bakiye.isNotEmpty) Text(bakiye, style: TextStyle(fontSize: .85 * em, color: _ikinci)),
            ]),
          ),
        ]),
        if (kartlar.isNotEmpty)
          for (final k in kartlar) _kartSatiri(k, em)
        else
          for (final z in kazanim) cizgiSatir('${z['kart'] ?? ''}', '${z['metin'] ?? ''}'),
        if (puan != null) cizgiSatir('${puan['ad'] ?? 'Puan'}', '${(_i(puan['bakiye_minor']) ~/ 100)} puan'),
      ]),
    );
  }

  /// Üye yokken: telefonla okutulup sadakat kartına bağlanma kodu.
  Widget _qrKart(double em) {
    final q = _qr!;
    final kalanMs = math.max(0, _i(q['bitis']) - DateTime.now().millisecondsSinceEpoch);
    final dk = (kalanMs / 60000).ceil().clamp(1, 10);
    final oran = (kalanMs / 600000).clamp(0.0, 1.0);
    final program = '${q['program'] ?? ''}';
    return Container(
      margin: EdgeInsets.only(top: em),
      padding: EdgeInsets.all(.9 * em),
      decoration: BoxDecoration(color: _kart, borderRadius: BorderRadius.circular(.9 * em), border: Border.all(color: _cizgi)),
      child: Row(children: [
        Container(
          padding: EdgeInsets.all(.35 * em),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(.6 * em), border: Border.all(color: _cizgi)),
          child: QrImageView(
            data: '${q['url']}',
            size: 6.4 * em,
            padding: EdgeInsets.zero,
            backgroundColor: Colors.white,
            eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Color(0xFF14161F)),
            dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Color(0xFF14161F)),
          ),
        ),
        SizedBox(width: em),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _etiket('Sadakat programı', em),
            SizedBox(height: .25 * em),
            Text('Sadakat kartınıza ekleyin', style: TextStyle(fontSize: 1.05 * em, fontWeight: FontWeight.w700, color: _ink, height: 1.25)),
            SizedBox(height: .25 * em),
            Text(program.isNotEmpty ? '$program.' : 'Bu alışverişin kazanımı hesabınıza işlensin.', style: TextStyle(fontSize: .85 * em, color: _ikinci, height: 1.3)),
            SizedBox(height: .45 * em),
            Row(children: [
              Icon(Icons.qr_code_scanner_rounded, size: 1.05 * em, color: _marka),
              SizedBox(width: .4 * em),
              Flexible(child: Text('Kameranızla okutun', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: .85 * em, fontWeight: FontWeight.w600, color: _marka))),
            ]),
            SizedBox(height: .4 * em),
            Row(children: [
              Container(
                width: 6 * em,
                height: .22 * em,
                decoration: BoxDecoration(color: _markaAcik, borderRadius: BorderRadius.circular(99)),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: oran,
                  heightFactor: 1,
                  child: DecoratedBox(decoration: BoxDecoration(color: _marka, borderRadius: BorderRadius.circular(99))),
                ),
              ),
              SizedBox(width: .5 * em),
              Text('$dk dk', style: TextStyle(fontSize: .72 * em, color: _soluk, fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
          ]),
        ),
      ]),
    );
  }

  /// Teşekkür sahnesi: kazanım işlendikten sonra güncel ızgara.
  Widget _tesekkurKart(Map sad, double em) {
    final kartlar = ((sad['kartlar'] as List?) ?? const []).whereType<Map>();
    return Container(
      width: 26 * em,
      padding: EdgeInsets.symmetric(horizontal: 1.2 * em, vertical: em),
      decoration: BoxDecoration(
        color: _kart,
        borderRadius: BorderRadius.circular(em),
        border: Border.all(color: _cizgi),
        boxShadow: [BoxShadow(color: const Color(0x4D14161F), blurRadius: 2 * em, spreadRadius: -1.2 * em, offset: Offset(0, em))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.credit_card_rounded, size: 1.3 * em, color: _marka),
          SizedBox(width: .5 * em),
          Expanded(child: Text(sadakatMaske('${sad['uye_adi'] ?? ''}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: em, fontWeight: FontWeight.w700, color: _ink))),
          Text('kazanımınız işlendi', style: TextStyle(fontSize: .82 * em, fontWeight: FontWeight.w600, color: _yesil)),
        ]),
        for (final k in kartlar) _kartSatiri(k, em, islendi: true),
      ]),
    );
  }

  BoxDecoration _kartKutu(double em) => BoxDecoration(
        color: _kart,
        borderRadius: BorderRadius.circular(1.4 * em),
        border: Border.all(color: _cizgi),
        boxShadow: [BoxShadow(color: const Color(0x4014161F), blurRadius: 3 * em, spreadRadius: -2 * em, offset: Offset(0, 1.5 * em))],
      );

  Widget _siparisEkrani(List<Map> kalemler, double em, bool dikey) {
    final indirim = _i(_d['indirim_minor']);
    final hhMinor = _i(_d['hh_minor']);
    final caprazMinor = _i(_d['capraz_minor']);
    final odenen = _i(_d['odenen_minor']);
    final kalan = _i(_d['kalan_minor']);
    final adetToplam = kalemler.fold<int>(0, (a, k) => a + _i(k['adet']));
    final kazanc = _tasarruf;
    final sad = _d['sadakat'] as Map?;

    Widget kalemSatir(int i) {
      final k = kalemler[i];
      final ad = '${k['ad'] ?? ''}';
      final ikram = k['ikram'] == true;
      final adet = _i(k['adet']);
      final varyant = '${k['varyant'] ?? ''}';
      final not = '${k['not'] ?? ''}';
      final son = i == kalemler.length - 1;
      final g = _urunGorseli(ad);
      final harf = Container(
        width: 2.57 * 1.4 * em * .72 * 1.4,
        height: 2.57 * 1.4 * em * .72 * 1.4,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: _renk(ad), borderRadius: BorderRadius.circular(.85 * em)),
        child: Text(ad.isEmpty ? '?' : ad.characters.first.toUpperCase(), style: TextStyle(fontSize: 1.4 * em, fontWeight: FontWeight.w800, color: Colors.white)),
      );
      final alt = <Widget>[
        if (varyant.isNotEmpty) Text(varyant, style: TextStyle(fontSize: .9 * em, color: _marka, fontWeight: FontWeight.w600)),
        if (_ayar['birim'] != false && adet > 1 && !ikram) Text('${para(_i(k['birim_fiyat_minor']))} / adet', style: TextStyle(fontSize: .9 * em, color: _soluk)),
        if (not.isNotEmpty) Text(not, style: TextStyle(fontSize: .9 * em, color: _soluk, fontStyle: FontStyle.italic)),
      ];
      return TweenAnimationBuilder<double>(
        key: ValueKey('k-$i-$ad'),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutBack,
        builder: (_, v, c) => Opacity(opacity: v.clamp(0.0, 1.0), child: Transform.translate(offset: Offset(0, (1 - v) * .7 * em), child: c)),
        child: Opacity(
          opacity: ikram ? .85 : 1,
          child: Container(
            padding: EdgeInsets.all(.7 * em),
            decoration: BoxDecoration(
              color: son ? _c('son_kalem', 0xFFF7F6FF) : null,
              borderRadius: BorderRadius.circular(em),
              border: i > 0 && !son ? Border(top: BorderSide(color: _c('ayrac', 0xFFF0EFEB))) : null,
            ),
            child: Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(.85 * em),
                child: SizedBox(
                  width: 3.6 * em,
                  height: 3.6 * em,
                  child: g == null
                      ? Center(child: harf)
                      : ColoredBox(color: _c('gorsel_zemin', 0xFFF1F0EC), child: UrunGorseli(g, yedek: Center(child: harf), onbellekGenislik: 160)),
                ),
              ),
              SizedBox(width: em),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 1.2 * em, fontWeight: FontWeight.w600, height: 1.3)),
                  if (alt.isNotEmpty) Padding(padding: EdgeInsets.only(top: .1 * em), child: Wrap(spacing: .8 * em, runSpacing: .15 * em, children: alt)),
                ]),
              ),
              SizedBox(
                width: 2.6 * em,
                child: Text.rich(
                  TextSpan(children: [TextSpan(text: '$adet'), TextSpan(text: '×', style: TextStyle(fontSize: .88 * em, color: _soluk))]),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 1.1 * em, fontWeight: FontWeight.w700, color: _ikinci),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(minWidth: 7.5 * em),
                child: ikram
                    ? Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          padding: EdgeInsets.symmetric(horizontal: .7 * em, vertical: .25 * em),
                          decoration: BoxDecoration(color: const Color(0xFFD1FAE5), borderRadius: BorderRadius.circular(999)),
                          child: Text('İkram', style: TextStyle(fontSize: .88 * em, fontWeight: FontWeight.w700, color: const Color(0xFF047857))),
                        ),
                      )
                    : Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                        if (_i(k['liste_tutar_minor']) > _i(k['tutar_minor']))
                          Text(para(_i(k['liste_tutar_minor'])), style: TextStyle(fontSize: .875 * em, color: _soluk, decoration: TextDecoration.lineThrough, decorationColor: _soluk)),
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          if ('${k['etiket'] ?? ''}'.isNotEmpty)
                            Container(
                              margin: EdgeInsets.only(right: .5 * em),
                              padding: EdgeInsets.symmetric(horizontal: .5 * em, vertical: .1 * em),
                              decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(999)),
                              child: Text('${k['etiket']}', style: TextStyle(fontSize: .7 * em, fontWeight: FontWeight.w800, color: const Color(0xFFB45309))),
                            ),
                          Text(para(_i(k['tutar_minor'])), style: TextStyle(fontSize: 1.25 * em, fontWeight: FontWeight.w700)),
                        ]),
                      ]),
              ),
            ]),
          ),
        ),
      );
    }

    final sepet = Container(
      decoration: _kartKutu(em),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(1.5 * em, 1.2 * em, 1.5 * em, .9 * em),
          child: Row(children: [
            Expanded(child: Text(_tyazi('siparis', 'Siparişiniz'), style: TextStyle(fontSize: 1.35 * em, fontWeight: FontWeight.w700, letterSpacing: -.02 * em))),
            Container(
              padding: EdgeInsets.symmetric(horizontal: .8 * em, vertical: .25 * em),
              decoration: BoxDecoration(color: _markaAcik, borderRadius: BorderRadius.circular(999)),
              child: Text('$adetToplam ürün', style: TextStyle(fontSize: .9 * em, fontWeight: FontWeight.w600, color: _marka)),
            ),
          ]),
        ),
        Expanded(
          child: ListView.builder(
            controller: _liste,
            padding: EdgeInsets.fromLTRB(.8 * em, 0, .8 * em, .8 * em),
            itemCount: kalemler.length,
            itemBuilder: (_, i) => kalemSatir(i),
          ),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          child: _d['oneri'] is Map ? _tekOneri(_d['oneri'] as Map, em) : const SizedBox.shrink(),
        ),
      ]),
    );

    Widget satir(String a, String b, {bool kirmizi = false, bool turuncu = false}) => Padding(
          padding: EdgeInsets.only(bottom: .55 * em),
          child: Row(children: [
            Expanded(child: Text(a, style: TextStyle(fontSize: 1.05 * em, color: turuncu ? _vurgu : kirmizi ? _c('indirim', 0xFFDC2626) : _ikinci))),
            Text(b, style: TextStyle(fontSize: 1.05 * em, fontWeight: FontWeight.w600, color: turuncu ? _vurgu : kirmizi ? _c('indirim', 0xFFDC2626) : _ink)),
          ]),
        );

    final kalanVar = odenen > 0 && kalan > 0;
    final toplamZemin = _c('toplam_zemin', 0xFF14161F);
    final toplamYazi = _c('toplam_yazi', 0xFFFFFFFF);
    final ozetIcerik = <Widget>[
      Padding(padding: EdgeInsets.only(bottom: .6 * em), child: Text(_tyazi('ozet', 'Özet'), style: TextStyle(fontSize: 1.35 * em, fontWeight: FontWeight.w700, letterSpacing: -.02 * em))),
      satir('Ürün', '$adetToplam adet'),
      if (indirim > 0 || hhMinor > 0 || caprazMinor > 0) satir('Ara toplam', para(_i(_d['ara_toplam_minor']))),
      if (hhMinor > 0) satir('Happy Hour', '− ${para(hhMinor)}', kirmizi: true),
      if (caprazMinor > 0) satir('Kampanya indirimi', '− ${para(caprazMinor)}', turuncu: true),
      if (indirim > 0) satir('İndirim', '− ${para(indirim)}', kirmizi: true),
      if (kalanVar) satir('Ödenen', para(odenen)),
      if (kazanc > 0)
        Container(
          margin: EdgeInsets.only(top: .45 * em),
          padding: EdgeInsets.symmetric(horizontal: .8 * em, vertical: .6 * em),
          decoration: BoxDecoration(color: _c('kazanc_zemin', 0xFFFEF6E3), borderRadius: BorderRadius.circular(.8 * em)),
          child: Row(children: [
            Icon(Icons.sell_outlined, size: 1.2 * em, color: _c('kazanc_yazi', 0xFFB45309)),
            SizedBox(width: .5 * em),
            Expanded(child: Text('${para(kazanc)} kazancınız var', style: TextStyle(fontSize: .95 * em, fontWeight: FontWeight.w700, color: _c('kazanc_yazi', 0xFFB45309)))),
          ]),
        ),
      if (sad != null) _sadakatKart(sad, em),
      if (sad == null && _qrGecerli) _qrKart(em),
    ];
    final toplamKart = Container(
      margin: EdgeInsets.only(top: em),
      padding: EdgeInsets.symmetric(horizontal: 1.2 * em, vertical: 1.1 * em),
      decoration: BoxDecoration(color: toplamZemin, borderRadius: BorderRadius.circular(1.1 * em)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text((kalanVar ? _tyazi('kalan', 'Kalan tutar') : _tyazi('toplam', 'Toplam')).toUpperCase(),
            style: TextStyle(fontSize: .85 * em, fontWeight: FontWeight.w600, letterSpacing: .15 * em, color: toplamYazi.withValues(alpha: .6))),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: TweenAnimationBuilder<double>(
            key: ValueKey(_i(_d['toplam_minor'])),
            tween: Tween(begin: 1.04, end: 1),
            duration: const Duration(milliseconds: 400),
            builder: (_, v, c) => Transform.scale(scale: v, alignment: Alignment.centerLeft, child: c),
            child: Text(para(kalanVar ? kalan : _i(_d['toplam_minor'])), style: TextStyle(fontSize: 3 * em, fontWeight: FontWeight.w800, letterSpacing: -.04 * 3 * em, height: 1.15, color: toplamYazi)),
          ),
        ),
        Text(_tyazi('kdv', 'KDV dahil'), style: TextStyle(fontSize: .8 * em, color: toplamYazi.withValues(alpha: .5))),
      ]),
    );
    final ozet = Container(
      decoration: _kartKutu(em),
      padding: EdgeInsets.fromLTRB(1.4 * em, 1.2 * em, 1.4 * em, 1.4 * em),
      child: dikey
          ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [...ozetIcerik, toplamKart])
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: ozetIcerik))),
              toplamKart,
            ]),
    );

    return Padding(
      padding: dikey ? EdgeInsets.fromLTRB(em, 0, em, em) : EdgeInsets.fromLTRB(2.4 * em, 0, 2.4 * em, em),
      child: dikey
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: sepet), SizedBox(height: 1.4 * em), ozet])
          : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: sepet), SizedBox(width: 1.4 * em), SizedBox(width: _ozetEm * em, child: ozet)]),
    );
  }
}

/// Teşekkür tiki (web .tik): önce halka çizilir, sonra işaret. [t] 0→1+.
class _TikBoya extends CustomPainter {
  _TikBoya(this.t);
  final double t;

  @override
  void paint(Canvas c, Size s) {
    final k = s.width / 120;
    final halkaT = (t / (700 / 1150)).clamp(0.0, 1.0);
    final isaretT = ((t - 550 / 1150) / (450 / 1150)).clamp(0.0, 1.0);
    final merkez = Offset(60 * k, 60 * k);
    c.drawCircle(merkez, 52 * k, Paint()..color = const Color(0xFFE3F7EF));
    c.drawArc(Rect.fromCircle(center: merkez, radius: 52 * k), -1.5708, 6.2832 * Curves.easeOut.transform(halkaT), false,
        Paint()
          ..color = const Color(0xFF10B981)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5 * k);
    if (isaretT > 0) {
      final yol = Path()
        ..moveTo(38 * k, 62 * k)
        ..lineTo(53 * k, 77 * k)
        ..lineTo(83 * k, 45 * k);
      final m = yol.computeMetrics().first;
      c.drawPath(m.extractPath(0, m.length * Curves.easeOut.transform(isaretT)),
          Paint()
            ..color = const Color(0xFF059669)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 9 * k
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round);
    }
  }

  @override
  bool shouldRepaint(_TikBoya o) => o.t != t;
}

/// Konfeti (web .konfeti): 26 parça, sabit sıra ile düşer. [t] 0→1 (3.6 sn).
class _KonfetiBoya extends CustomPainter {
  _KonfetiBoya(this.t);
  final double t;

  @override
  void paint(Canvas c, Size s) {
    if (t <= 0 || t >= 1) return;
    final ms = t * 3600;
    for (var n = 1; n <= 26; n++) {
      final gecikme = ((n * .23) % 1.4) * 1000;
      final sure = (2.6 + (n % 5) * .35) * 1000;
      final p = ((ms - gecikme) / sure).clamp(0.0, 1.0);
      if (p <= 0 || p >= 1) continue;
      final x = s.width * ((n * 53) % 100) / 100;
      final y = -20 + (s.height * 1.05 + 20) * Curves.easeIn.transform(p);
      c.save();
      c.translate(x, y);
      c.rotate(p * n * 70 * 3.14159 / 180);
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-5, -7, 10, 14), const Radius.circular(3)),
          Paint()..color = HSLColor.fromAHSL(1 - p, (n * 47) % 360.0, .8, .6).toColor());
      c.restore();
    }
  }

  @override
  bool shouldRepaint(_KonfetiBoya o) => o.t != t;
}

/// BamBumPOS MARKA İŞARETİ — uygulamanın kendi ikonu (assets/simge/logo.png:
/// mor yuvarlak kare + QR glifi; web favicon.svg ile aynı kimlik).
class BambumIsaret extends StatelessWidget {
  const BambumIsaret({super.key, required this.boy, this.golge});
  final double boy;
  final List<BoxShadow>? golge;

  @override
  Widget build(BuildContext context) => Container(
        width: boy,
        height: boy,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(boy * 14 / 64), boxShadow: golge),
        child: Image.asset('assets/simge/logo.png', width: boy, height: boy, filterQuality: FilterQuality.medium),
      );
}

/// İşaret + "BamBum**POS**" yazısı (sitede koyu zeminde: beyaz + #c3bdfa).
class BambumLogo extends StatelessWidget {
  const BambumLogo({super.key, this.boy = 28, this.yazi = 18, this.soluk = false});
  final double boy;
  final double yazi;
  final bool soluk;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: soluk ? .7 : 1,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          BambumIsaret(boy: boy),
          SizedBox(width: boy * .3),
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'BamBum', style: TextStyle(color: Colors.white)),
              const TextSpan(text: 'POS', style: TextStyle(color: Color(0xFFC3BDFA))),
            ]),
            style: TextStyle(fontFamily: 'Poppins', fontSize: yazi, fontWeight: FontWeight.w700, letterSpacing: -.2),
          ),
        ]),
      );
}


/// Karşılama v5: harf/kelime kademeli açılış (web .bos-selam span / .bos-hos .kl).
/// Her parça kendi gecikmesiyle aşağıdan kayarak (başlıkta bulanıktan nete) gelir.
class _Kademeli extends StatefulWidget {
  const _Kademeli({super.key, required this.parcalar, required this.aralik, required this.stil, this.bulanik = false, this.bosluk = false});
  final List<String> parcalar;
  final int aralik;
  final TextStyle stil;
  final bool bulanik;
  final bool bosluk;
  @override
  State<_Kademeli> createState() => _KademeliState();
}

class _KademeliState extends State<_Kademeli> with SingleTickerProviderStateMixin {
  late final int _bas = widget.bulanik ? 120 : 0;
  late final int _parca = widget.bulanik ? 800 : 600;
  late final AnimationController _a = AnimationController(
      vsync: this, duration: Duration(milliseconds: _bas + widget.aralik * widget.parcalar.length + _parca))
    ..forward();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final toplam = _a.duration!.inMilliseconds.toDouble();
    final fs = widget.stil.fontSize ?? 14;
    return AnimatedBuilder(
      animation: _a,
      builder: (_, _) {
        final ms = _a.value * toplam;
        final ogeler = <Widget>[];
        for (var i = 0; i < widget.parcalar.length; i++) {
          final p = widget.parcalar[i];
          final t = ((ms - _bas - i * widget.aralik) / _parca).clamp(0.0, 1.0);
          final e = Curves.easeOutCubic.transform(t);
          Widget w = Text(p == ' ' ? '\u00a0' : p, style: widget.stil);
          if (widget.bulanik && t < .6) {
            final sigma = 10 * (1 - t / .6);
            if (sigma > .3) w = ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: w);
          }
          ogeler.add(Opacity(
            opacity: e,
            child: Transform.translate(
              offset: Offset(0, (1 - e) * (widget.bulanik ? .45 : .6) * fs),
              child: widget.bulanik ? Transform.scale(scale: .96 + .04 * e, child: w) : w,
            ),
          ));
        }
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: widget.bosluk ? .26 * fs : 0,
          children: ogeler,
        );
      },
    );
  }
}

/// Karşılama v5: yükselen yumuşak parçacıklar (web .bos-parca, sabit yerleşim).
class _ParcaBoya extends CustomPainter {
  _ParcaBoya(this.t, this.renk, this.em);
  final double t;
  final Color renk;
  final double em;

  @override
  void paint(Canvas canvas, Size size) {
    final boya = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1);
    for (var n = 1; n <= 14; n++) {
      final b = (.35 + ((n * 7) % 9) / 10) * em;
      final sure = 11.0 + ((n * 5) % 8);
      final f = ((t + ((n * 13) % 17)) % sure) / sure; // 0..1
      final kay = (n.isOdd ? 1 : -1) * (1 + (n % 4)) * em;
      final x = size.width * (((n * 37) % 100) / 100) + kay * math.sin(f * math.pi);
      final y = size.height + 2 * em - f * (size.height * 1.12 + 2 * em);
      final olcek = f < .5 ? .6 + .8 * f : 1 - .6 * (f - .5);
      final saydam = (.12 + ((n * 3) % 5) / 25) * (f > .5 ? (1 - (f - .5) * 2) : 1);
      boya.color = renk.withValues(alpha: saydam.clamp(0, 1));
      canvas.drawCircle(Offset(x, y), b / 2 * olcek, boya);
    }
  }

  @override
  bool shouldRepaint(_ParcaBoya o) => o.t != t || o.renk != renk;
}

/// Karşılama v5: logo çevresinde sinyal dalgaları + iki ters dönen yörünge ve ışık noktaları.
class _SahneBoya extends CustomPainter {
  _SahneBoya(this.t, this.renk, this.renk2, this.em);
  final double t;
  final Color renk;
  final Color renk2;
  final double em;

  @override
  void paint(Canvas canvas, Size size) {
    final m = size.center(Offset.zero);
    // Dalgalar: 4.5 sn, 1.5 sn arayla üç tane; yuvarlak köşeli kare, büyüyüp söner.
    for (var i = 0; i < 3; i++) {
      final f = ((t - i * 1.5) % 4.5) / 4.5;
      if (t - i * 1.5 < 0) continue;
      final e = Curves.easeOut.transform(f);
      final kenar = 10 * em * (.92 + .83 * e);
      final r = RRect.fromRectAndRadius(Rect.fromCenter(center: m, width: kenar, height: kenar), Radius.circular(2.8 * em * (kenar / (10 * em))));
      canvas.drawRRect(r, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = renk.withValues(alpha: .45 * (1 - f)));
    }
    void yorunge(double cap, double sure, bool ters, Color c, double bas) {
      final aci = (ters ? -1 : 1) * (t / sure) * 2 * math.pi + bas;
      final rect = Rect.fromCircle(center: m, radius: cap / 2);
      final kalem = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round;
      kalem.color = c.withValues(alpha: .55);
      canvas.drawArc(rect, aci - math.pi * .75, math.pi * .5, false, kalem);
      kalem.color = c.withValues(alpha: .18);
      canvas.drawArc(rect, aci - math.pi * .25, math.pi * .5, false, kalem);
      final nokta = m + Offset(math.cos(aci - math.pi * .5), math.sin(aci - math.pi * .5)) * (cap / 2);
      canvas.drawCircle(nokta, .55 * em, Paint()
        ..color = c.withValues(alpha: .45)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, .5 * em));
      canvas.drawCircle(nokta, .3 * em, Paint()..color = c);
    }
    yorunge(13 * em, 14, false, renk, 0);
    yorunge(15.4 * em, 22, true, renk2, math.pi);
  }

  @override
  bool shouldRepaint(_SahneBoya o) => o.t != t || o.renk != renk || o.renk2 != renk2;
}

/// v5 kavis zemini (web .kv-sv birebir; viewBox 1600×900, oran gözetmeden gerilir).
class _KavisBoya extends CustomPainter {
  _KavisBoya(this.k1, this.k2, this.k3, this.parilti, this.cizgi, [this.kose = const Color(0xFF1E1B4B)]);
  final Color k1, k2, k3, parilti, cizgi;

  /// Sağ alt koyu köşe (2026-12-25: sunucu `kose` jetonu — özel gün tonunda tona uyar).
  final Color kose;

  @override
  void paint(Canvas c, Size s) {
    final sx = s.width / 1600, sy = s.height / 900;
    Path kavis(double x0, double a, double b, double c1, double d, double e, double f, double g, double h, double x9) => Path()
      ..moveTo(x0 * sx, 0)
      ..cubicTo(a * sx, 150 * sy, b * sx, 300 * sy, c1 * sx, 450 * sy)
      ..cubicTo(d * sx, 630 * sy, e * sx, 770 * sy, x9 * sx, 900 * sy);
    final ana = kavis(560, 510, 480, 500, 520, 600, 0, 0, 0, 700);
    final dolu = Path()
      ..moveTo(0, 0)
      ..lineTo(560 * sx, 0)
      ..cubicTo(510 * sx, 150 * sy, 480 * sx, 300 * sy, 500 * sx, 450 * sy)
      ..cubicTo(520 * sx, 630 * sy, 600 * sx, 770 * sy, 700 * sx, 900 * sy)
      ..lineTo(0, s.height)
      ..close();
    final alan = Rect.fromLTWH(0, 0, s.width, s.height);
    c.drawPath(dolu, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, stops: const [0, .55, 1], colors: [k1, k2, k3]).createShader(Rect.fromLTWH(0, 0, 700 * sx, s.height)));
    c.drawPath(
      dolu,
      Paint()
        ..shader = RadialGradient(center: const Alignment(-.8, -.9), radius: .7, colors: [parilti.withValues(alpha: .55), parilti.withValues(alpha: 0)]).createShader(Rect.fromLTWH(0, 0, 700 * sx, s.height)),
    );
    c.drawPath(ana, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white.withValues(alpha: .25));
    final ikinci = Path()
      ..moveTo(640 * sx, 0)
      ..cubicTo(590 * sx, 160 * sy, 562 * sx, 310 * sy, 582 * sx, 460 * sy)
      ..cubicTo(602 * sx, 640 * sy, 682 * sx, 775 * sy, 782 * sx, 900 * sy);
    c.drawPath(ikinci, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = cizgi.withValues(alpha: .12));
    final kose = Path()
      ..moveTo(1600 * sx, 700 * sy)
      ..cubicTo(1380 * sx, 760 * sy, 1170 * sx, 810 * sy, 1000 * sx, 900 * sy)
      ..lineTo(1600 * sx, 900 * sy)
      ..close();
    c.drawPath(kose, Paint()..color = this.kose.withValues(alpha: .35));
    c.clipRect(alan);
  }

  @override
  bool shouldRepaint(_KavisBoya o) => o.k1 != k1 || o.k2 != k2 || o.k3 != k3 || o.parilti != parilti || o.cizgi != cizgi || o.kose != kose;
}

/// v5 ödendi tiki: 0→1 çizilir (web .kv-tik path).
class _KvTikBoya extends CustomPainter {
  _KvTikBoya(this.renk, this.t);
  final Color renk;
  final double t;

  @override
  void paint(Canvas c, Size s) {
    final k = s.width / 24 * .52;
    final o = Offset(s.width * .24, s.height * .24);
    final p = Path()
      ..moveTo(o.dx + 5 * k, o.dy + 12.5 * k)
      ..lineTo(o.dx + 9.5 * k, o.dy + 17 * k)
      ..lineTo(o.dx + 19 * k, o.dy + 7.5 * k);
    final m = p.computeMetrics().first;
    c.drawPath(
      m.extractPath(0, m.length * t),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6 * k
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = renk,
    );
  }

  @override
  bool shouldRepaint(_KvTikBoya o) => o.t != t || o.renk != renk;
}
