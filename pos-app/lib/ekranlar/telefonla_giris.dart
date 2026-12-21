import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app/tema.dart';
import '../core/api.dart';
import 'ortak.dart';

/// "Telefonla oturum aç" — web PIN ekranındaki QR kartının birebiri
/// (TerminalOperatorGate.vue). Cihaz bir giriş anahtarı alır, adresini kare
/// olarak çizer; personel telefonuyla okutup onaylar, cihaz 3 sn'de bir
/// sorar ve "açıldı" gelince o personel olarak devam eder. Kare ömrü dolmadan
/// (~110 sn) yenilenir.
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
        _kare = RepaintBoundary(child: QrImageView(data: adres, padding: EdgeInsets.zero, gapless: true));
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
    if (kalan <= 0) return 'Kare yenileniyor…';
    if (kalan < 60) return 'Kare $kalan sn sonra yenilenir';
    return 'Kare ${kalan ~/ 60}:${(kalan % 60).toString().padLeft(2, '0')} sonra yenilenir';
  }

  @override
  Widget build(BuildContext context) {
    // PIN ekranında yeni cihaz bağlama kodu gösterilmez (2026-12-21); yerine bu cihazın adı + işletme/şube.
    final cihaz = context.durum.oturum;
    final altSatir = [cihaz?.isletme ?? '', cihaz?.sube ?? ''].where((e) => e.trim().isNotEmpty).toSet().join(' · ');
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(8)),
          child: Icon(Icons.qr_code_scanner_rounded, size: 17, color: Renk.marka),
        ),
        const SizedBox(width: 10),
        const Text('Telefonla oturum aç', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
      ]),
      const SizedBox(height: 12),
      Center(
        child: Container(
          width: 150,
          height: 150,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Renk.cizgi),
            boxShadow: const [BoxShadow(color: Color(0x141C1917), blurRadius: 14, offset: Offset(0, 4))],
          ),
          child: _kare ?? Center(child: Text(_mesaj, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Renk.soluk))),
        ),
      ),
      ValueListenableBuilder<int>(
        valueListenable: _kalan,
        builder: (context, kalan, _) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 8),
          Text(_sureMetni(kalan), textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Renk.ikinci)),
          const SizedBox(height: 4),
          Center(
            child: SizedBox(
              width: 140,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: _toplam > 0 ? kalan / _toplam : 0,
                  minHeight: 3,
                  backgroundColor: Renk.ic,
                  color: Renk.ikinci,
                ),
              ),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      Text.rich(
        TextSpan(children: [
          TextSpan(text: 'Telefonunuzun kamerasıyla kareyi okutun. Telefonda '),
          TextSpan(text: 'hangi hesapla giriş yaptıysanız', style: TextStyle(fontWeight: FontWeight.w700, color: Renk.yazi)),
          TextSpan(text: ' bu cihazda o personel olarak devam edersiniz. Kare iki dakikada bir yenilenir.'),
        ]),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: Renk.ikinci, height: 1.45),
      ),
      if (cihaz != null) ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(10)),
          child: Column(children: [
            Text('BU CİHAZ', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Renk.soluk, letterSpacing: .8)),
            const SizedBox(height: 4),
            Text(cihaz.cihazAd,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            if (altSatir.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(altSatir,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: Renk.ikinci)),
            ],
          ]),
        ),
      ],
    ]);
  }
}
