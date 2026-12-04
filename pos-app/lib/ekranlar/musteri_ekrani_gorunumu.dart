// BAMBUM CUSTOMER DISPLAY — müşteri ekranı görünümü (web Pages/Panel/MusteriEkran/Index.vue birebir).
// İkinci ekranda ayrı bir Flutter motorunda çalışır (Windows: ikinci süreç; Android:
// Presentation). Oturum/durum kurulmaz; veri yalnız ana ekrandan gelir.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/bicim.dart';
import 'urun_gorseli.dart';

/// Windows: `--port=N` ile ana sürecin yerel WebSocket'ine bağlanır.
/// Android: presentation_displays motor kanalından ("DataTransfer") dinler.
class MusteriEkraniUygulamasi extends StatelessWidget {
  const MusteriEkraniUygulamasi({super.key, this.port, this.ilkVeri});
  final int? port;

  /// Ekran görüntüsü testi için başlangıç verisi.
  @visibleForTesting
  final Map<String, dynamic>? ilkVeri;

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Müşteri ekranı',
        theme: ThemeData(fontFamily: 'Poppins', brightness: Brightness.dark, useMaterial3: true),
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

class _MusteriEkraniState extends State<_MusteriEkrani> {
  late Map<String, dynamic> _d = widget.ilkVeri ?? const {'durum': 'bos'};
  WebSocket? _soket;
  Timer? _yeniden;
  Timer? _tesekkur;
  DateTime _sonBag = DateTime.now();
  static const _kanal = MethodChannel('presentation_displays_plugin_engine');

  @override
  void initState() {
    super.initState();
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
    _tesekkur?.cancel();
    _soket?.close();
    super.dispose();
  }

  Future<void> _baglan() async {
    try {
      final s = await WebSocket.connect('ws://127.0.0.1:${widget.port}');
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
    if (DateTime.now().difference(_sonBag) > const Duration(seconds: 8)) exit(0);
    _yeniden = Timer(const Duration(seconds: 1), _baglan);
  }

  void _al(dynamic ham) {
    try {
      final m = (ham is String ? jsonDecode(ham) : ham) as Map;
      if (m['kapat'] == true && widget.port != null) exit(0);
      _sonBag = DateTime.now();
      if (!mounted) return;
      setState(() => _d = m.cast<String, dynamic>());
      _tesekkur?.cancel();
      if (m['durum'] == 'odendi') {
        final sn = _i(_ayar['tesekkur_sn']);
        _tesekkur = Timer(Duration(seconds: sn == 0 ? 6 : sn.clamp(3, 30)), () {
          if (mounted) setState(() => _d = {..._d, 'durum': 'bos'});
        });
      }
    } catch (_) {}
  }

  static int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  /// İşletme yönetimi › Cihaz ayarları › Müşteri ekranı (ana ekran paketle gönderir).
  Map get _ayar => (_d['ayar'] as Map?) ?? const {};
  String _yazi(String k, String yedek) {
    final s = '${_ayar[k] ?? ''}'.trim();
    return s.isEmpty ? yedek : s;
  }

  Widget _logo(double boy, double yaricap, double yazi, {List<BoxShadow>? golge}) {
    final ad = '${_d['marka'] ?? 'BamBumPOS'}';
    final logo = _d['logo'] as String?;
    final harf = Container(
      width: boy,
      height: boy,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(yaricap),
        gradient: const LinearGradient(colors: [Color(0xFF6D5EF2), Color(0xFF2563EB)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: golge,
      ),
      child: Text(ad.isEmpty ? 'B' : ad.characters.first.toUpperCase(), style: TextStyle(fontSize: yazi, fontWeight: FontWeight.w800, color: Colors.white)),
    );
    // İşletme adı/logosu yoksa sahte "B" kutusu değil, GERÇEK BamBumPOS işareti (site logosu).
    final markasiz = ad.trim().isEmpty || ad == 'BamBumPOS';
    if ((logo == null || logo.isEmpty) && markasiz) return BambumIsaret(boy: boy);
    if (logo == null || logo.isEmpty) return harf;
    return Container(
      width: boy,
      height: boy,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(yaricap), color: const Color(0x1AFFFFFF), boxShadow: golge),
      clipBehavior: Clip.antiAlias,
      child: UrunGorseli(logo, yedek: harf),
    );
  }

  @override
  Widget build(BuildContext context) {
    final durum = '${_d['durum'] ?? 'bos'}';
    final kalemler = (_d['kalemler'] as List? ?? const []).whereType<Map>().toList();
    final siparis = durum == 'siparis' && kalemler.isNotEmpty;
    final baslik = _d['baslik'] as String?;
    final marka = '${_d['marka'] ?? 'BamBumPOS'}';

    final govde = durum == 'odendi'
        ? _tesekkurEkrani()
        : siparis
            ? _siparisEkrani(kalemler)
            : _beklemeEkrani(marka);

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(center: Alignment.topRight, radius: 1.6, colors: [Color(0xFF1E1B4B), Color(0xFF0B1020)], stops: [0, .6]),
        ),
        child: DefaultTextStyle(
          style: const TextStyle(fontFamily: 'Poppins', color: Colors.white),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
              decoration: const BoxDecoration(color: Color(0x08FFFFFF), border: Border(bottom: BorderSide(color: Color(0x1AFFFFFF)))),
              child: Row(children: [
                _logo(52, 14, 26),
                const SizedBox(width: 16),
                Expanded(child: Text(marka, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700))),
                if (siparis && baslik != null && baslik.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    decoration: BoxDecoration(color: const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(999)),
                    child: Text(baslik, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Color(0xB3FFFFFF))),
                  ),
              ]),
            ),
            Expanded(child: govde),
            // İmza: BamBumPOS ikonu + yazı (sitedeki logo, koyu zemin sürümü).
            const Padding(
              padding: EdgeInsets.only(bottom: 14, top: 6),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [BambumLogo(boy: 22, yazi: 15, soluk: true)]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _beklemeEkrani(String marka) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _logo(150, 36, 72, golge: const [BoxShadow(color: Color(0x996D5EF2), blurRadius: 60, spreadRadius: -20, offset: Offset(0, 30))]),
          const SizedBox(height: 18),
          Text(_yazi('karsilama', 'Hoş geldiniz'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w800, letterSpacing: .5)),
          const SizedBox(height: 18),
          Text(marka, style: const TextStyle(fontSize: 22, color: Color(0x99FFFFFF))),
        ]),
      );

  Widget _tesekkurEkrani() {
    final toplam = _i(_d['toplam_minor']);
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 160,
          height: 160,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(colors: [Color(0xFF16A34A), Color(0xFF0F9F6E)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            boxShadow: [BoxShadow(color: Color(0xB316A34A), blurRadius: 60, spreadRadius: -20, offset: Offset(0, 30))],
          ),
          child: const Icon(Icons.check_rounded, size: 100, color: Colors.white),
        ),
        const SizedBox(height: 20),
        Text(_yazi('tesekkur', 'Teşekkür ederiz'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w800)),
        if (toplam > 0) ...[
          const SizedBox(height: 10),
          Text(para(toplam), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: Color(0xFF4ADE80))),
        ],
      ]),
    );
  }

  Widget _siparisEkrani(List<Map> kalemler) {
    final indirim = _i(_d['indirim_minor']);
    final hhMinor = _i(_d['hh_minor']);
    final odenen = _i(_d['odenen_minor']);
    final kalan = _i(_d['kalan_minor']);
    const tabular = [FontFeature.tabularFigures()];

    final liste = ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      itemCount: kalemler.length,
      itemBuilder: (_, i) {
        final k = kalemler[i];
        final ikram = k['ikram'] == true;
        final adet = _i(k['adet']);
        final varyant = k['varyant'] as String?;
        final not = k['not'] as String?;
        return Opacity(
          opacity: ikram ? .85 : 1,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0x12FFFFFF)))),
            child: Row(children: [
              SizedBox(width: 72, child: Text('$adet×', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Color(0xFFA78BFA)))),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    TextSpan(text: '${k['ad'] ?? ''}'),
                    if (varyant != null && varyant.isNotEmpty) TextSpan(text: ' · $varyant', style: const TextStyle(fontWeight: FontWeight.w400, color: Color(0x8CFFFFFF))),
                  ]), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
                  if (not != null && not.isNotEmpty) Text('» $not', style: const TextStyle(fontSize: 16, color: Color(0x80FFFFFF))),
                  if (_ayar['birim'] != false && adet > 1 && !ikram) Text('${para(_i(k['birim_fiyat_minor']))} / adet', style: const TextStyle(fontSize: 15, color: Color(0x73FFFFFF))),
                ]),
              ),
              const SizedBox(width: 16),
              ikram
                  ? Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(color: const Color(0xFF34D399), borderRadius: BorderRadius.circular(999)),
                      child: const Text('İkram', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Color(0xFF0B1020))),
                    )
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      if ('${k['etiket'] ?? ''}'.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(right: 10),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(color: const Color(0xFFF59E0B), borderRadius: BorderRadius.circular(999)),
                          child: Text('${k['etiket']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white)),
                        ),
                      if (_i(k['liste_tutar_minor']) > _i(k['tutar_minor']))
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: Text(para(_i(k['liste_tutar_minor'])),
                              style: const TextStyle(fontSize: 18, color: Color(0x73FFFFFF), decoration: TextDecoration.lineThrough, decorationColor: Color(0x73FFFFFF), fontFeatures: tabular)),
                        ),
                      Text(para(_i(k['tutar_minor'])), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, fontFeatures: tabular)),
                    ]),
            ]),
          ),
        );
      },
    );

    Widget satir(String a, String b, Color renk, {FontWeight w = FontWeight.w400}) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(children: [
            Expanded(child: Text(a, style: TextStyle(fontSize: 20, color: renk, fontWeight: w))),
            Text(b, style: TextStyle(fontSize: 20, color: renk, fontWeight: w, fontFeatures: tabular)),
          ]),
        );

    final ozet = Container(
      padding: const EdgeInsets.all(24),
      decoration: const BoxDecoration(color: Color(0x0AFFFFFF), border: Border(left: BorderSide(color: Color(0x1AFFFFFF)))),
      child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (indirim > 0 || hhMinor > 0) satir('Ara toplam', para(_i(_d['ara_toplam_minor'])), const Color(0xB3FFFFFF)),
        if (hhMinor > 0) satir('Happy Hour', '− ${para(hhMinor)}', const Color(0xFFFBBF24)),
        if (indirim > 0) satir('İndirim', '− ${para(indirim)}', const Color(0xFFFB7185)),
        Container(
          margin: const EdgeInsets.only(top: 20),
          padding: const EdgeInsets.only(top: 16),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0x26FFFFFF), width: 2))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            const Expanded(child: Text('TOPLAM', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800))),
            FittedBox(child: Text(para(_i(_d['toplam_minor'])), style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, fontFeatures: tabular))),
          ]),
        ),
        if (odenen > 0 && kalan > 0) satir('Kalan', para(kalan), const Color(0xFFFBBF24), w: FontWeight.w600),
      ]),
    );

    return LayoutBuilder(
      builder: (_, k) => k.maxWidth < 760
          ? Column(children: [Expanded(child: liste), ozet])
          : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: liste), SizedBox(width: 400, child: ozet)]),
    );
  }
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
