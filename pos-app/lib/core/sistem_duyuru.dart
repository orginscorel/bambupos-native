// SİSTEM (BAKIM) DUYURUSU — 1.2.180 (2026-12-22).
//
// BamBumPOS yönetiminden eklenen planlı bakım / kesinti duyurusu PIN ve cihaz
// tanımlama ekranlarında, PIN panelinin üstünde gösterilir. Uç herkese açıktır:
//   GET /api/v1/sistem-duyuru?hedef=pos
//   → {"sunucu_zamani": "...", "duyurular": [{id, seviye: bilgi|bakim|kritik,
//       baslik, mesaj, baslangic, bitis}]}
// Uç yoksa (404) / ağ yoksa sessizce hiçbir şey gösterilmez.
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';

class SistemDuyurusu {
  const SistemDuyurusu({required this.id, required this.seviye, required this.baslik, required this.mesaj, this.baslangic, this.bitis});

  final int id;

  /// bilgi | bakim | kritik
  final String seviye;
  final String baslik;
  final String mesaj;
  final DateTime? baslangic;
  final DateTime? bitis;

  bool get kritik => seviye == 'kritik';

  static SistemDuyurusu? coz(Object? v) {
    if (v is! Map) return null;
    final baslik = '${v['baslik'] ?? ''}'.trim();
    final mesaj = '${v['mesaj'] ?? ''}'.trim();
    if (baslik.isEmpty && mesaj.isEmpty) return null;
    DateTime? t(Object? x) => x == null ? null : DateTime.tryParse('$x');
    return SistemDuyurusu(
      id: v['id'] is num ? (v['id'] as num).toInt() : int.tryParse('${v['id']}') ?? 0,
      seviye: '${v['seviye'] ?? 'bilgi'}',
      baslik: baslik,
      mesaj: mesaj,
      baslangic: t(v['baslangic']),
      bitis: t(v['bitis']),
    );
  }

  /// [an] anında hâlâ gösterilmeli mi (bitiş geçmediyse).
  bool gecerli(DateTime an) => bitis == null || bitis!.isAfter(an);

  /// Sağdaki çip: başlangıç ilerideyse "5 saat sonra" / "12 dk sonra", yoksa "Şimdi".
  String cip(DateTime an) {
    final b = baslangic;
    if (b == null || !b.isAfter(an)) return 'Şimdi';
    final f = b.difference(an);
    if (f.inMinutes < 1) return '1 dk sonra';
    if (f.inMinutes < 60) return '${f.inMinutes} dk sonra';
    if (f.inHours < 24) return '${(f.inMinutes / 60).round().clamp(1, 23)} saat sonra';
    return '${(f.inHours / 24).round()} gün sonra';
  }
}

/// Yanıtı çözer; gösterilecek İLK etkin duyuruyu döner (yoksa null).
/// [an] sunucu zamanına göre düzeltilmiş "şimdi".
@visibleForTesting
SistemDuyurusu? ilkEtkinDuyuru(Object? yanit, DateTime an) {
  if (yanit is! Map) return null;
  final l = yanit['duyurular'];
  if (l is! List) return null;
  for (final x in l) {
    final d = SistemDuyurusu.coz(x);
    if (d != null && d.gecerli(an)) return d;
  }
  return null;
}

/// Uygulama genelinde tek yoklayıcı: PIN / tanımlama ekranı açıkken dinlenir
/// (dinleyici yokken yoklama durur). 60 sn'de bir + uygulama öne gelince.
class SistemDuyuruMerkezi extends ChangeNotifier {
  SistemDuyuruMerkezi(this._api);
  final Api _api;

  static const aralik = Duration(seconds: 60);

  SistemDuyurusu? _duyuru;
  Duration _saatFarki = Duration.zero;
  Timer? _zaman;
  Timer? _saniye;
  bool _yukleniyor = false;
  int _abone = 0;

  /// Cihaz saatine göre değil, sunucu saatine göre "şimdi".
  DateTime get simdi => DateTime.now().add(_saatFarki);

  /// Şu an gösterilecek duyuru (bitişi geçtiyse null).
  SistemDuyurusu? get duyuru {
    final d = _duyuru;
    return d != null && d.gecerli(simdi) ? d : null;
  }

  void abone() {
    if (_abone++ == 0) {
      unawaited(yokla());
      _zaman = Timer.periodic(aralik, (_) {
        if (uygulamaOnde()) unawaited(yokla());
      });
      // Çipteki "x dk sonra" ve bitiş anı yoklamayı beklemeden güncellensin.
      _saniye = Timer.periodic(const Duration(seconds: 30), (_) {
        if (_duyuru != null) notifyListeners();
      });
    }
  }

  void birak() {
    if (_abone == 0) return;
    if (--_abone == 0) {
      _zaman?.cancel();
      _saniye?.cancel();
      _zaman = null;
      _saniye = null;
    }
  }

  /// Uygulama öne gelince (ekranlar çağırır).
  void oneGeldi() {
    if (_abone > 0) unawaited(yokla());
  }

  Future<void> yokla() async {
    if (_yukleniyor) return;
    _yukleniyor = true;
    try {
      final r = await _api.get('/api/v1/sistem-duyuru', sorgu: const {'hedef': 'pos'}, zamanAsimi: const Duration(seconds: 15));
      final sz = r is Map ? DateTime.tryParse('${r['sunucu_zamani'] ?? ''}') : null;
      if (sz != null) {
        final f = sz.difference(DateTime.now());
        // Küçük farklar (ağ gecikmesi) yok sayılır.
        _saatFarki = f.abs() > const Duration(seconds: 20) ? f : Duration.zero;
      }
      _ayarla(ilkEtkinDuyuru(r, simdi));
    } on ApiHata catch (e) {
      // 404 (uç henüz yok) / sunucu hatası: sessizce hiçbir şey gösterme.
      // Ağ koptuysa son bilinen duyuru (bitişi geçmedikçe) kalır — bakım sırasında kopma olağandır.
      if (!e.baglantiYok) _ayarla(null);
    } catch (_) {
      _ayarla(null);
    } finally {
      _yukleniyor = false;
    }
  }

  void _ayarla(SistemDuyurusu? d) {
    final eski = _duyuru;
    _duyuru = d;
    if (eski?.id != d?.id || eski?.baslik != d?.baslik || eski?.mesaj != d?.mesaj || eski?.baslangic != d?.baslangic || eski?.bitis != d?.bitis || eski?.seviye != d?.seviye) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _zaman?.cancel();
    _saniye?.cancel();
    super.dispose();
  }
}
