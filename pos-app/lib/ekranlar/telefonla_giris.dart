import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/api.dart';
import 'cerceve.dart' show platformAdi;
import 'giris_sahnesi.dart';
import 'ortak.dart';

/// "Telefonla oturum aç" — web PIN ekranındaki QR kartının birebiri
/// (TerminalOperatorGate.vue). Cihaz bir giriş anahtarı alır, adresini kare
/// olarak çizer; personel telefonuyla okutup onaylar, cihaz 3 sn'de bir
/// sorar ve "açıldı" gelince o personel olarak devam eder. Kare ömrü dolmadan
/// (~110 sn) yenilenir. 1.2.180: PIN ile aynı beyaz panelin sağ bölmesi.
class TelefonlaGiris extends StatefulWidget {
  const TelefonlaGiris({super.key});

  @override
  State<TelefonlaGiris> createState() => _TelefonlaGirisState();
}

class _TelefonlaGirisState extends State<TelefonlaGiris> {
  String? _adres;

  /// Kare bir kez kodlanıp çizilir: geri sayım her saniye yalnız kendi
  /// satırını yeniler (önceden QR her saniye baştan kodlanıp boyanıyordu).
  Widget? _kare;
  String _mesaj = 'Kare hazırlanıyor…';
  final _kalan = ValueNotifier<int>(0);
  int _toplam = 110;
  int _onayliTur = 0;
  Timer? _sayac;
  Timer? _yoklama;
  Timer? _tazele;
  late final Api _api = context.api;

  @override
  void initState() {
    super.initState();
    _anahtarAl();
    _yoklama = Timer.periodic(const Duration(seconds: 3), (_) => _yokla());
  }

  @override
  void dispose() {
    _kalan.dispose();
    _sayac?.cancel();
    _yoklama?.cancel();
    _tazele?.cancel();
    super.dispose();
  }

  Future<void> _anahtarAl() async {
    _onayliTur = 0;
    try {
      final d = (await _api.post('/api/v1/auth/qr-giris') as Map);
      final adres = d['adres']?.toString();
      final omur = (d['omur'] as num?)?.toInt() ?? 120;
      if (!mounted || adres == null) return;
      setState(() {
        _adres = adres;
        _kare = RepaintBoundary(child: QrImageView(data: adres, padding: EdgeInsets.zero, gapless: true, errorCorrectionLevel: QrErrorCorrectLevel.H));
        _toplam = (omur - 10).clamp(5, 600);
        _kalan.value = _toplam;
      });
      _sayac?.cancel();
      _sayac = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) _kalan.value = (_kalan.value - 1).clamp(0, _toplam);
      });
      _tazele?.cancel();
      _tazele = Timer(Duration(seconds: (omur - 10).clamp(30, 600)), _anahtarAl);
    } on ApiHata {
      if (mounted) {
        setState(() {
          _adres = null;
          _kare = null;
          _mesaj = 'Kare alınamadı';
        });
      }
      _tazele?.cancel();
      _tazele = Timer(const Duration(seconds: 10), _anahtarAl);
    }
  }

  Future<void> _yokla() async {
    // Uygulama arka plandayken kimse kareyi okutamaz: yoklama yok.
    if (_adres == null || !uygulamaOnde()) return;
    try {
      final d = (await _api.get('/api/v1/auth/qr-giris/durum') as Map);
      final durum = d['durum']?.toString();
      if (!mounted) return;
      if (durum == 'acildi') {
        context.bildir('Hoş geldin ${d['ad'] ?? ''}'.trim());
        await context.durum.oturumuYenile();
      } else if (durum == 'onaylandi') {
        if (++_onayliTur >= 3) _anahtarAl();
      } else if (durum != null && durum != 'bekliyor') {
        if (d['mesaj'] != null) context.bildir(d['mesaj'].toString(), hata: true);
        _anahtarAl();
      }
    } on ApiHata {
      // Ağ koptu: sonraki yoklamada tekrar dener.
    }
  }

  static String _sureMetni(int kalan) {
    if (kalan <= 0) return 'Yenileniyor…';
    return '${kalan ~/ 60}:${(kalan % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    // PIN ekranında yeni cihaz bağlama kodu gösterilmez (2026-12-21); yerine bu cihazın adı + işletme · şube · platform.
    final cihaz = context.durum.oturum;
    final altSatir = [cihaz?.isletme ?? '', cihaz?.sube ?? '', platformAdi()].where((e) => e.trim().isNotEmpty).toSet().join(' · ');
    return Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PanelBasligi(ikon: Icons.qr_code_scanner_rounded, baslik: 'Telefonla oturum aç', ortali: true),
      const SizedBox(height: 14),
      Center(
        child: Container(
          width: 154,
          height: 154,
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: GirisRenk.cizgi),
            boxShadow: const [BoxShadow(color: GirisRenk.cizgi, offset: Offset(0, 3))],
          ),
          child: _kare == null
              ? Center(child: Text(_mesaj, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: GirisRenk.yazi3)))
              : Stack(alignment: Alignment.center, children: [
                  Positioned.fill(child: _kare!),
                  // Ortadaki marka karosu: kare H düzeyi hata düzeltmeli (%30), okutmayı bozmaz.
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: GirisRenk.marka,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white, width: 3),
                    ),
                    child: const Icon(Icons.qr_code_2_rounded, size: 15, color: Colors.white),
                  ),
                ]),
        ),
      ),
      const SizedBox(height: 10),
      Center(
        child: ValueListenableBuilder<int>(
          valueListenable: _kalan,
          builder: (context, kalan, _) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: GirisRenk.alan, borderRadius: BorderRadius.circular(99)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.autorenew_rounded, size: 14, color: GirisRenk.marka),
              const SizedBox(width: 5),
              Text(
                _adres == null ? 'Bekleniyor' : _sureMetni(kalan),
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: GirisRenk.yazi2, fontFeatures: [FontFeature.tabularFigures()]),
              ),
            ]),
          ),
        ),
      ),
      if (cihaz != null) ...[
        const SizedBox(height: 12),
        Text(cihaz.cihazAd,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: GirisRenk.yazi, letterSpacing: -.2)),
        if (altSatir.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(altSatir,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: GirisRenk.yazi3)),
        ],
      ],
      const SizedBox(height: 12),
      const Text.rich(
        TextSpan(children: [
          TextSpan(text: 'Telefonunuzun kamerasıyla kareyi okutun. Telefonda '),
          TextSpan(text: 'hangi hesapla giriş yaptıysanız', style: TextStyle(fontWeight: FontWeight.w700, color: GirisRenk.yazi)),
          TextSpan(text: ' bu cihazda o personel olarak devam edersiniz.'),
        ]),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: GirisRenk.yazi2, height: 1.5),
      ),
    ]);
  }
}
