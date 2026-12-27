import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../ortak/ortak.dart';
import 'api.dart';
import 'bicim.dart';
import 'dogum_gunu.dart';
import 'durum.dart';

/// BİLDİRİMLER (yalın): uygulama açıkken 60 sn'de bir /api/v1/notifications
/// yoklanır; yeni okunmamışlar üstte kısa bildirim + titreşim olarak çıkar,
/// "Daha fazla" sekmesinde sayaç görünür. Arka plan / sistem bildirimi YOK
/// (sunucunun patron uygulaması için APNs/FCM gönderimi yok).
class BildirimMerkezi {
  static final okunmamis = ValueNotifier<int>(0);
  static final liste = ValueNotifier<List<Map<String, dynamic>>>(const []);
  static Timer? _zaman;
  static bool _mesgul = false;

  /// Bildirimi ilgili ekranda açan işlev (kabukta bağlanır; katman ayrımı için
  /// burada ekran bilgisi yok). Kısa bildirimdeki "Aç" bunu çağırır.
  static void Function(Map<String, dynamic> n)? acici;

  static void basla() {
    unawaited(yokla(ilk: true));
    _zaman?.cancel();
    _zaman = Timer.periodic(const Duration(seconds: 60), (_) => yokla());
  }

  static void durdur() {
    _zaman?.cancel();
    _zaman = null;
  }

  /// İşletme değişince eski işletmenin bildirimleri kalmasın.
  static void sifirla() {
    durdur();
    okunmamis.value = 0;
    liste.value = const [];
    _mesgul = false;
  }

  static Future<void> yokla({bool ilk = false}) async {
    if (_mesgul) return;
    _mesgul = true;
    try {
      final r = await Uyg.api.get('/api/v1/notifications');
      if (r is! Map) return;
      final items = r.l('items');
      okunmamis.value = r.i('unread_count');
      liste.value = items;
      final p = Uyg.tercih;
      final sonId = p.getInt('son_bildirim_id') ?? 0;
      if (items.isNotEmpty) {
        await p.setInt('son_bildirim_id', items.map((n) => n.i('id')).reduce((a, b) => a > b ? a : b));
      }
      if (!ilk && sonId > 0) {
        final yeniler = items.where((n) => n.i('id') > sonId && !n.b('read')).take(2);
        for (final n in yeniler) {
          // Doğum günü bildirimi (12:00): kısa bildirim yerine kutlama penceresi
          // (bugün zaten gösterildiyse DogumGunu.bak hiçbir şey yapmaz → kısa bildirim).
          if (DogumGunu.bildirimMi(n) && !DogumGunu.bugunGosterildi) {
            unawaited(DogumGunu.bak());
            continue;
          }
          final ac = acici;
          bildir(
            n.s('title', 'Bildirim'),
            mesaj: n.s('body'),
            tur: BildirimTur.bilgi,
            eylem: ac == null ? null : 'Aç',
            eylemde: ac == null
                ? null
                : () {
                    unawaited(okundu(n.i('id')));
                    ac(n);
                  },
          );
          HapticFeedback.mediumImpact();
        }
      }
    } on ApiHata {
      // Sessiz: sonraki turda.
    } finally {
      _mesgul = false;
    }
  }

  static Future<void> okundu(int id) async {
    final once = liste.value.where((n) => n.i('id') == id && !n.b('read')).length;
    if (once > 0) {
      liste.value = [for (final n in liste.value) n.i('id') == id ? {...n, 'read': true} : n];
      okunmamis.value = (okunmamis.value - once).clamp(0, 1 << 30);
    }
    try {
      await Uyg.api.post('/api/v1/notifications/$id/read');
    } on ApiHata {
      return;
    }
    await _tazele();
  }

  static Future<void> hepsiOkundu() async {
    liste.value = [for (final n in liste.value) n.b('read') ? n : {...n, 'read': true}];
    okunmamis.value = 0;
    try {
      await Uyg.api.post('/api/v1/notifications/read-all');
    } on ApiHata {
      return;
    }
    await _tazele();
  }

  /// Süren bir yoklama varsa bitmesini bekleyip yeniden çek (eskiden atlanıyor,
  /// sayaç 60 sn eski kalıyordu).
  static Future<void> _tazele() async {
    for (var i = 0; i < 20 && _mesgul; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    await yokla(ilk: true);
  }
}
