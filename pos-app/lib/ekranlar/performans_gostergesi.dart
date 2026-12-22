// PERFORMANS GÖSTERGESİ (2026-12-22, 1.2.185).
//
// İşletme: "Windows'ta uygulama açıkken CPU %40–50." Flutter masaüstünde boştayken
// kare istenmezse işlemci ~%0–2'dir; sürekli yüksek kullanım bir şeyin sürekli kare
// istediği demektir. Bu gizli gösterge (kişi menüsü › Akıcılık › Performans göstergesi,
// yalnız Windows) sahada bunu ölçer:
//   • kare/sn (son 2 sn) ve son 10 sn ortalaması — SchedulerBinding.addTimingsCallback
//     (motor kareleri toplu bildirir: sürüm derlemesinde ~1 sn'de bir);
//   • etkin süs döngüsü (OrtamDongusu, paylaşılan saat) ve o an kare bekleyen Ticker sayısı
//     (SchedulerBinding.transientCallbackCount; sürüm derlemesinde de çalışır).
// Boşta, süs animasyonu olmayan ekranda kare/sn 0'a yakın olmalı. Gösterge yalnız
// değer değişince yeniden çizilir (kendisi ölçümü bozmasın).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../app/hareket.dart';

abstract final class Performans {
  /// Gösterge açık mı (oturumluk; yeniden açılınca kapalı).
  static final acik = ValueNotifier<bool>(false);

  static final List<int> _anlar = []; // her karenin geliş anı (ms)
  static bool _dinliyor = false;

  static void _al(List<FrameTiming> t) {
    final simdi = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < t.length; i++) {
      _anlar.add(simdi);
    }
    _buda(simdi);
  }

  static void _buda(int simdi) {
    final sinir = simdi - 11000;
    var i = 0;
    while (i < _anlar.length && _anlar[i] < sinir) {
      i++;
    }
    if (i > 0) _anlar.removeRange(0, i);
  }

  static void baslat() {
    if (_dinliyor) return;
    _dinliyor = true;
    _anlar.clear();
    SchedulerBinding.instance.addTimingsCallback(_al);
  }

  static void durdur() {
    if (!_dinliyor) return;
    _dinliyor = false;
    SchedulerBinding.instance.removeTimingsCallback(_al);
    _anlar.clear();
  }

  /// Son [sn] saniyedeki ortalama kare/sn.
  static double kareSn(int sn) {
    final simdi = DateTime.now().millisecondsSinceEpoch;
    _buda(simdi);
    final sinir = simdi - sn * 1000;
    var n = 0;
    for (final a in _anlar) {
      if (a >= sinir) n++;
    }
    return n / sn;
  }
}

/// Sağ altta küçük yarı saydam kutu; dokunulmaz (IgnorePointer).
class PerformansGostergesi extends StatelessWidget {
  const PerformansGostergesi({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: Performans.acik,
        builder: (_, acik, _) => acik ? const _Kutu() : const SizedBox.shrink(),
      );
}

class _Kutu extends StatefulWidget {
  const _Kutu();

  @override
  State<_Kutu> createState() => _KutuState();
}

class _KutuState extends State<_Kutu> {
  Timer? _t;
  String _metin = '…';

  @override
  void initState() {
    super.initState();
    Performans.baslat();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => _guncelle());
  }

  void _guncelle() {
    if (!mounted) return;
    final m = 'kare/sn ${Performans.kareSn(2).toStringAsFixed(1)} · 10 sn ort. ${Performans.kareSn(10).toStringAsFixed(1)}\n'
        'süs döngüsü ${OrtamDongusu.etkinSayisi.value}/${OrtamDongusu.kayitliSayisi} · ticker ${SchedulerBinding.instance.transientCallbackCount}';
    if (m != _metin) setState(() => _metin = m);
  }

  @override
  void dispose() {
    _t?.cancel();
    Performans.durdur();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Positioned(
        right: 10,
        bottom: 10,
        child: IgnorePointer(
          child: RepaintBoundary(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: const Color(0xCC0B1020), borderRadius: BorderRadius.circular(8)),
              child: Text(
                _metin,
                style: const TextStyle(fontSize: 11.5, height: 1.35, color: Colors.white, fontFeatures: [FontFeature.tabularFigures()], decoration: TextDecoration.none),
              ),
            ),
          ),
        ),
      );
}
