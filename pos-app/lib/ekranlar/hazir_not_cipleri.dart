import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api.dart';
import 'ortak.dart';

/// HAZIR NOTLAR (2026-12-20): Konsol › Ürün yönetimi › Hazır notlar'da
/// tanımlanan metinler, not alanının altında dokunulabilir çip olarak çıkar.
/// Dokununca metne eklenir; yeniden dokununca çıkarılır. İşletme not
/// tanımlamadıysa (ya da sunucu eskiyse → 404) HİÇBİR ŞEY çizilmez.
///
/// Uç: GET /api/v1/hazir-notlar → {hazir_notlar:[{id, metin, kapsam}]}
/// kapsam: adisyon | urun | genel. Liste bellekte tutulur, en çok 2 dk'da
/// bir ETag ile tazelenir (değişmediyse 304).
class HazirNot {
  const HazirNot(this.metin, this.kapsam);
  final String metin;
  final String kapsam;
}

class HazirNotlar {
  HazirNotlar._();

  static final ValueNotifier<List<HazirNot>> liste = ValueNotifier(const []);
  static String? _etag;
  static Object? _api;
  static DateTime? _son;
  static Future<void>? _ucusta;

  /// Gerekiyorsa sunucudan tazeler (sessiz; hata = elindeki liste kalır).
  static Future<void> tazele(Api api, {bool zorla = false}) {
    // Farklı oturum/işletme (yeni Api) → önbelleği at.
    if (!identical(_api, api)) {
      _api = api;
      _etag = null;
      _son = null;
      liste.value = const [];
    }
    final son = _son;
    if (!zorla && son != null && DateTime.now().difference(son) < const Duration(minutes: 2)) return Future.value();
    return _ucusta ??= _getir(api).whenComplete(() => _ucusta = null);
  }

  static Future<void> _getir(Api api) async {
    try {
      final r = await api.getEtagli('/api/v1/hazir-notlar', _etag);
      _son = DateTime.now();
      if (r == null) return; // 304
      _etag = r.etag;
      final ham = r.veri is Map ? (r.veri as Map)['hazir_notlar'] : null;
      final yeni = <HazirNot>[
        if (ham is List)
          for (final n in ham)
            if (n is Map && '${n['metin'] ?? ''}'.trim().isNotEmpty) HazirNot('${n['metin']}'.trim(), '${n['kapsam'] ?? 'genel'}'),
      ];
      liste.value = yeni;
    } catch (_) {
      // Eski sunucu (404) / ağ yok: çip gösterilmez, akış değişmez.
      _son = DateTime.now();
    }
  }

  /// [kapsam] için gösterilecek notlar ('genel' her yerde çıkar).
  static List<HazirNot> icin(String kapsam) => [
        for (final n in liste.value)
          if (n.kapsam == kapsam || n.kapsam == 'genel') n,
      ];
}

/// Metinde [parca] ayrı bir öğe olarak geçiyor mu ("Acele, Soğansız" → Soğansız ✓).
bool notIceriyor(String metin, String parca) =>
    metin.split(RegExp(r'[,\n]')).map((e) => e.trim().toLowerCase()).contains(parca.trim().toLowerCase());

/// Çipe dokununca: yoksa ", " ile ekler, varsa çıkarır. [enCok] aşılırsa eklemez.
String notCipUygula(String metin, String parca, {int? enCok}) {
  final t = metin.trim();
  if (notIceriyor(t, parca)) {
    final kalan = t
        .split(RegExp(r',\s*'))
        .where((e) => e.trim().toLowerCase() != parca.trim().toLowerCase())
        .join(', ');
    return kalan.trim();
  }
  final yeni = t.isEmpty ? parca : '$t, $parca';
  if (enCok != null && yeni.length > enCok) return metin;
  return yeni;
}

/// Not alanının altına konan çip sırası. Liste boşsa [SizedBox.shrink].
class HazirNotCipleri extends StatefulWidget {
  const HazirNotCipleri({super.key, required this.controller, required this.kapsam, this.enCok, this.ust = 8, this.degisti});

  final TextEditingController controller;

  /// 'urun' (kalem notu) ya da 'adisyon' (sipariş notu).
  final String kapsam;
  final int? enCok;
  final double ust;
  final VoidCallback? degisti;

  @override
  State<HazirNotCipleri> createState() => _HazirNotCipleriState();
}

class _HazirNotCipleriState extends State<HazirNotCipleri> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_yenile);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        unawaited(HazirNotlar.tazele(context.api));
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_yenile);
    super.dispose();
  }

  void _yenile() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<HazirNot>>(
      valueListenable: HazirNotlar.liste,
      builder: (context, _, _) {
        final notlar = HazirNotlar.icin(widget.kapsam);
        if (notlar.isEmpty) return const SizedBox.shrink();
        final metin = widget.controller.text;
        return Padding(
          padding: EdgeInsets.only(top: widget.ust),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final n in notlar)
              SecimHapi(
                key: ValueKey('hazir-not-${n.metin}'),
                etiket: n.metin,
                secili: notIceriyor(metin, n.metin),
                ikon: notIceriyor(metin, n.metin) ? Icons.check_rounded : Icons.add_rounded,
                bas: () {
                  final c = widget.controller;
                  final yeni = notCipUygula(c.text, n.metin, enCok: widget.enCok);
                  if (yeni == c.text) return;
                  c.value = TextEditingValue(text: yeni, selection: TextSelection.collapsed(offset: yeni.length));
                  widget.degisti?.call();
                },
              ),
          ]),
        );
      },
    );
  }
}

/// Ekran açılırken önceden ısıtma (ilk pencerede çipler gecikmeden çıksın).
void hazirNotlariIsit(BuildContext context) {
  try {
    unawaited(HazirNotlar.tazele(context.api));
  } catch (_) {}
}
