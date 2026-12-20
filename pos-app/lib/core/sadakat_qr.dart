import 'dart:async';
import 'dart:math';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'api.dart';

/// Müşteri telefonuyla bağlanan sadakat üyesi.
class SadakatQrBag {
  SadakatQrBag(this.uye, this.maske, this.telSon, this.yeniUye, this.anahtar);
  final Map<String, dynamic> uye;
  final String maske;
  final String telSon;
  final bool yeniUye;

  /// Kod üretildiğindeki bağlam (sepet id / adisyon id): sonuç doğru sepete yazılsın.
  final String anahtar;
}

/// Ekranda gösterilen bekleyen kod.
class SadakatQrKod {
  SadakatQrKod(this.id, this.url, this.bitis, this.program);
  final int id;
  final String url;
  final DateTime bitis;
  final String? program;

  /// Müşteri ekranı yayını (web `sadakat_qr` ile aynı alanlar).
  Map<String, dynamic> yayin() => {'url': url, 'bitis': bitis.millisecondsSinceEpoch, 'program': program};
}

/// MÜŞTERİ EKRANI SADAKAT QR'I — kasa tarafı (2026-12-19, web composables/sadakatQr.ts birebir).
///
/// [guncelle] her sepet/hesap değişiminde çağrılır. Koşul sağlanınca (müşteri ekranı
/// açık, sepet dolu, üye yok, kısmi ödeme yok) sunucudan 10 dk'lık tek kullanımlık kod
/// alınır, 2 sn'de bir yoklanır. Müşteri bağlanınca [bagli] çalışır. Koşul bozulunca
/// bekleyen kod iptal edilir (DELETE). Sunucu 404/403 derse (işletmede kapalı) oturum
/// boyunca bir daha denenmez; ağ yoksa QR hiç gösterilmez — kasa akışı asla bekletilmez.
class SadakatQrDenetci {
  SadakatQrDenetci(this._api, {required this.bagli});

  final Api _api;
  final void Function(SadakatQrBag b) bagli;

  /// İstemci kimliği (2026-12-20): sunucu yalnız AYNI istemcinin bekleyen eski kodunu iptal eder.
  /// Aynı kullanıcı web + uygulamada açıkken kodlar birbirini iptal edip müşteri ekranları
  /// 2 sn'de bir yeniden yayınlanıyordu (QR ping-pong).
  static final String _istemci = 'pos-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${Random().nextInt(1 << 30).toRadixString(36)}';

  /// Geçerli kod (null = ekranda QR yok). Değişince müşteri ekranı yeniden yayınlanır.
  final kod = ValueNotifier<SadakatQrKod?>(null);

  bool _kapali = false;
  bool _istekte = false;
  bool _kosul = false;
  bool _bitti = false;
  String _anahtar = '';
  String _kodAnahtar = '';
  int? _orderId;
  Map<String, dynamic>? _sepet;
  String _sepetImza = '';
  int? _sonId;
  Timer? _zaman;
  Timer? _sepetZaman;

  void _durdur() {
    _zaman?.cancel();
    _zaman = null;
  }

  /// Koşulları bildir. [sepet] adisyonsuz satışta {kalemler:[{product_id,qty}], toplam_minor}.
  void guncelle({required bool kosul, required String anahtar, int? orderId, Map<String, dynamic>? sepet}) {
    if (_bitti) return;
    _kosul = kosul && !_kapali;
    _anahtar = anahtar;
    _orderId = orderId;
    if (sepet != null) _sepetBildir(sepet);
    _sepet = sepet;
    if (!_kosul) {
      unawaited(iptal());
      return;
    }
    if (kod.value != null && anahtar != _kodAnahtar) {
      unawaited(iptal().then((_) => _al()));
      return;
    }
    if (kod.value == null && _zaman == null) unawaited(_al());
  }

  Future<void> iptal() async {
    _durdur();
    final q = kod.value;
    kod.value = null;
    if (q != null) {
      try {
        await _api.delete('/api/v1/sadakat/qr/${q.id}');
      } catch (_) {}
    }
  }

  Future<void> _al() async {
    if (_kapali || _istekte || !_kosul || _bitti) return;
    _istekte = true;
    try {
      final o = _orderId;
      final sp = o == null ? _sepet : null;
      final r = (await _api.post('/api/v1/sadakat/qr', {...(o != null ? {'order_id': o} : (sp != null ? {'sepet': sp['kalemler'], 'toplam_minor': sp['toplam_minor']} : const <String, dynamic>{})), 'istemci': _istemci}) as Map)
          .cast<String, dynamic>();
      if (_bitti) return;
      _kodAnahtar = _anahtar;
      final sure = (r['sure_sn'] as num?)?.toInt() ?? 600;
      final k = SadakatQrKod((r['id'] as num).toInt(), '${r['url']}', DateTime.now().add(Duration(seconds: sure)), r['program'] as String?);
      _sonId = k.id;
      _sepetImza = sp == null ? '' : jsonEncode(sp);
      if (!_kosul) {
        // İstek sürerken koşul bozuldu: kodu hemen geri çek.
        kod.value = k;
        await iptal();
        return;
      }
      kod.value = k;
      _yokla(const Duration(seconds: 2));
    } on ApiHata catch (e) {
      if (_bitti) return;
      kod.value = null;
      if (e.kod == 404 || e.kod == 403) {
        _kapali = true; // işletmede kapalı / yetki yok — oturum boyunca denenmez
      } else if (e.kod != 409) {
        _yokla(Duration(seconds: e.baglantiYok ? 10 : 15), yeniden: true);
      }
    } catch (_) {
      if (_bitti) return;
      kod.value = null;
      _yokla(const Duration(seconds: 15), yeniden: true);
    } finally {
      _istekte = false;
    }
  }

  void _yokla(Duration ms, {bool yeniden = false}) {
    _durdur();
    _zaman = Timer(ms, () async {
      _zaman = null;
      if (!_kosul || _bitti) return;
      final q = kod.value;
      if (yeniden || q == null) {
        await _al();
        return;
      }
      try {
        final d = (await _api.get('/api/v1/sadakat/qr/${q.id}') as Map).cast<String, dynamic>();
        if (_bitti || kod.value?.id != q.id) return;
        final durum = '${d['durum'] ?? ''}';
        if (durum == 'baglandi' && d['uye'] is Map) {
          kod.value = null;
          bagli(SadakatQrBag((d['uye'] as Map).cast<String, dynamic>(), '${d['maske'] ?? ''}', '${d['tel_son'] ?? ''}', d['yeni_uye'] == true, _kodAnahtar));
          return;
        }
        if (durum == 'bekliyor') {
          _yokla(const Duration(seconds: 2));
          return;
        }
        // süre doldu / iptal / çakışma → yeni kod
        kod.value = null;
        await _al();
      } on ApiHata catch (e) {
        if (_bitti) return;
        if (e.baglantiYok) kod.value = null; // çevrimdışı: QR gizlenir
        _yokla(const Duration(seconds: 4), yeniden: e.baglantiYok);
      } catch (_) {
        if (!_bitti) _yokla(const Duration(seconds: 4));
      }
    });
  }

  /// Sepet değişince (kod beklerken ya da bağlandıktan hemen sonra) sunucuya bildir;
  /// müşteri telefonundaki "bekleyen kazanım" doğru kalsın. 600 ms süzgeç.
  void _sepetBildir(Map<String, dynamic> sp) {
    final id = kod.value?.id ?? _sonId;
    if (id == null || _orderId != null) return;
    final imza = jsonEncode(sp);
    if (imza == _sepetImza) return;
    _sepetZaman?.cancel();
    _sepetZaman = Timer(const Duration(milliseconds: 600), () {
      _sepetImza = imza;
      _api.put('/api/v1/sadakat/qr/$id/sepet', {'sepet': sp['kalemler'], 'toplam_minor': sp['toplam_minor']}).then((_) {}, onError: (_) {});
    });
  }

  void kapat() {
    final q = kod.value;
    _bitti = true;
    _durdur();
    if (q != null) _api.delete('/api/v1/sadakat/qr/${q.id}').then((_) {}, onError: (_) {});
    _sepetZaman?.cancel();
    kod.dispose();
  }
}

/// "Ayşe Yılmaz" → "A**** Y." (sunucudaki SadakatQr::maske ile aynı kural).
String sadakatMaske(String? ad) {
  final p = (ad ?? '').trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  if (p.isEmpty) return 'Üye';
  var s = '${p.first.characters1}****';
  if (p.length > 1) s += ' ${p.last.characters1}.';
  return s;
}

extension on String {
  String get characters1 => runes.isEmpty ? '' : String.fromCharCode(runes.first);
}
