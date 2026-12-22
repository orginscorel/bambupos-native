// GİRİŞ EKRANI BİLDİRİMLERİ (1.2.181, 2026-12-22): PIN ekranının sol sütunundaki
// "Bildirimler" — işletmede şu an bekleyen olaylar (QR menü siparişi onayı, masa
// çağrısı, online sipariş, kritik stok). Sunucu ucu (cihaz oturumuyla, web ile aynı):
//   GET /api/v1/pos/giris-bildirimleri
//   → {toplam, bildirimler: [{tur: bilgi|uyari, ikon: qr|bell|bike|box, baslik, alt, saat, zaman}],
//      sunucu_zamani, yoklama_sn}
// Kişisel veri yoktur. Yalnız PIN ekranı açıkken yoklanır (yoklama_sn, varsayılan 45 sn)
// + uygulama öne gelince. Uç yoksa / hata verirse liste boş kalır, bölüm çizilmez.
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';

class GirisBildirimi {
  const GirisBildirimi({required this.tur, required this.ikon, required this.baslik, required this.alt, required this.saat});

  /// bilgi | uyari
  final String tur;

  /// qr | bell | bike | box
  final String ikon;
  final String baslik;
  final String alt;

  /// "13:42" (Türkiye saati, sunucudan); zamansız satırda boş.
  final String saat;

  bool get uyari => tur == 'uyari';

  static GirisBildirimi? coz(Object? v) {
    if (v is! Map) return null;
    final baslik = '${v['baslik'] ?? ''}'.trim();
    if (baslik.isEmpty) return null;
    return GirisBildirimi(
      tur: '${v['tur'] ?? 'bilgi'}',
      ikon: '${v['ikon'] ?? ''}',
      baslik: baslik,
      alt: '${v['alt'] ?? ''}'.trim(),
      saat: '${v['saat'] ?? ''}'.trim(),
    );
  }
}

/// Yanıtı çözer: (toplam, satırlar, yoklama aralığı sn).
@visibleForTesting
({int toplam, List<GirisBildirimi> liste, int yoklamaSn}) girisBildirimleriniCoz(Object? r) {
  if (r is! Map) return (toplam: 0, liste: const [], yoklamaSn: 45);
  final l = <GirisBildirimi>[
    for (final x in (r['bildirimler'] is List ? r['bildirimler'] as List : const [])) ?GirisBildirimi.coz(x),
  ];
  final t = r['toplam'] is num ? (r['toplam'] as num).toInt() : int.tryParse('${r['toplam']}') ?? l.length;
  final y = r['yoklama_sn'] is num ? (r['yoklama_sn'] as num).toInt() : 45;
  return (toplam: l.isEmpty ? 0 : (t < l.length ? l.length : t), liste: l, yoklamaSn: y.clamp(15, 600));
}

class GirisBildirimMerkezi extends ChangeNotifier {
  GirisBildirimMerkezi(this._api);
  final Api _api;

  List<GirisBildirimi> _liste = const [];
  int _toplam = 0;
  Duration _aralik = const Duration(seconds: 45);
  Timer? _zaman;
  bool _yukleniyor = false;
  int _abone = 0;

  List<GirisBildirimi> get liste => _liste;
  int get toplam => _toplam;

  void abone() {
    if (_abone++ == 0) unawaited(yokla());
  }

  void birak() {
    if (_abone == 0) return;
    if (--_abone == 0) {
      _zaman?.cancel();
      _zaman = null;
    }
  }

  void oneGeldi() {
    if (_abone > 0) unawaited(yokla());
  }

  void _planla() {
    _zaman?.cancel();
    if (_abone == 0) return;
    _zaman = Timer(_aralik, () {
      if (uygulamaOnde()) {
        unawaited(yokla());
      } else {
        _planla();
      }
    });
  }

  Future<void> yokla() async {
    if (_yukleniyor || _abone == 0) return;
    _yukleniyor = true;
    try {
      final r = await _api.get('/api/v1/pos/giris-bildirimleri', zamanAsimi: const Duration(seconds: 15));
      final c = girisBildirimleriniCoz(r);
      _aralik = Duration(seconds: c.yoklamaSn);
      _ayarla(c.liste, c.toplam);
    } on ApiHata catch (e) {
      // Uç yok (eski sunucu) / yetki: liste boş, bölüm gizli. Ağ koptuysa son liste kalır.
      if (!e.baglantiYok) _ayarla(const [], 0);
    } catch (_) {
      _ayarla(const [], 0);
    } finally {
      _yukleniyor = false;
      _planla();
    }
  }

  void _ayarla(List<GirisBildirimi> l, int toplam) {
    String imza(List<GirisBildirimi> x) => x.map((b) => '${b.tur}|${b.ikon}|${b.baslik}|${b.alt}|${b.saat}').join('§');
    if (toplam == _toplam && imza(l) == imza(_liste)) return;
    _liste = l;
    _toplam = toplam;
    notifyListeners();
  }

  @override
  void dispose() {
    _zaman?.cancel();
    super.dispose();
  }
}
