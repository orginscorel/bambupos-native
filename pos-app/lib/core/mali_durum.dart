import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';

/// MALİ CİHAZ DURUMU — sunucudan (GET /api/v1/fiscal/durum), TÜM platformlar (2026-12-06).
///
/// Cihazı Windows'taki BamBumPOS Connect sürer; Mac, iPad ve telefon durumu buradan
/// görür: cihaz bağlı mı, hangi bilgisayar yönetiyor, son fiş, bugünkü fişler, KDV kısımları.
/// İşletmede İnPOS kapalıysa 5 dakikada bir sorar, açıksa 15 sn'de bir.
class MaliDurum extends ChangeNotifier {
  MaliDurum(this._api);

  final Api _api;
  Map<String, dynamic> veri = const {};
  bool _kapandi = false;
  Timer? _saat;

  bool get aktif => veri['aktif'] == true;
  bool get hazir => veri['hazir'] == true;
  bool get gonderim => veri['gonderim'] != false;
  bool get connectCanli => veri['connect_canli'] == true;
  bool get cihazCanli => veri['cihaz_canli'] == true;
  Map<String, dynamic> _m(String k) => (veri[k] is Map) ? (veri[k] as Map).cast<String, dynamic>() : const {};
  Map<String, dynamic> get cihaz => _m('cihaz');
  Map<String, dynamic> get connect => _m('connect');
  Map<String, dynamic> get sonFis => _m('son_fis');
  Map<String, dynamic> get bugun => _m('bugun');
  List<Map<String, dynamic>> get kisimlar =>
      (veri['kisimlar'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

  void baslat() {
    unawaited(_yenile());
  }

  Future<void> yenile() => _yenile();

  Future<void> _yenile() async {
    if (_kapandi) return;
    _saat?.cancel();
    try {
      final r = await _api.get('/api/v1/fiscal/durum');
      if (r is Map) {
        final yeni = r.cast<String, dynamic>();
        if (!mapEquals(yeni, veri)) {
          veri = yeni;
          notifyListeners();
        }
      }
    } on ApiHata catch (_) {
      // yetki/bağlantı → sessiz; sonraki turda yeniden
    } catch (_) {}
    if (_kapandi) return;
    _saat = Timer(Duration(seconds: aktif ? 15 : 300), _yenile);
  }

  @override
  void dispose() {
    _kapandi = true;
    _saat?.cancel();
    super.dispose();
  }
}
