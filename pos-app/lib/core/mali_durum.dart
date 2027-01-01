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

  /// "Satışları mali cihaza gönder" anahtarını değiştirme yetkisi (İşletme Yönetimi › POS terminalleri yazma).
  bool get gonderimYetki => veri['gonderim_yetki'] == true;
  bool get connectCanli => veri['connect_canli'] == true;
  bool get cihazCanli => veri['cihaz_canli'] == true;
  Map<String, dynamic> _m(String k) => (veri[k] is Map) ? (veri[k] as Map).cast<String, dynamic>() : const {};
  Map<String, dynamic> get cihaz => _m('cihaz');
  Map<String, dynamic> get connect => _m('connect');
  Map<String, dynamic> get sonFis => _m('son_fis');
  Map<String, dynamic> get bugun => _m('bugun');
  // BAĞLAR (2027-01-01): ÖKC'yi yöneten bilgisayar, kasa → ÖKC, kısa kopma toleransı.
  Map<String, dynamic> get baglar => _m('yoneten');
  List<Map<String, dynamic>> _l(Map<String, dynamic> m, String k) =>
      (m[k] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  List<Map<String, dynamic>> get okcler => _l(baglar, 'okcler');
  List<Map<String, dynamic>> get bilgisayarlar => _l(baglar, 'bilgisayarlar');
  List<Map<String, dynamic>> get kasalar => _l(baglar, 'kasalar');
  int? get buKasa => (baglar['bu_kasa'] as num?)?.toInt();
  bool get kisaKopma => baglar['kisa_kopma'] == true;

  /// ÖKC'yi yöneten bilgisayarın adı (yoksa null).
  String? yonetenAdi([Map<String, dynamic>? okc]) {
    final o = okc ?? (okcler.isEmpty ? null : okcler.first);
    final id = (o?['yoneten'] as num?)?.toInt();
    if (id == null) return null;
    for (final b in bilgisayarlar) {
      if ((b['id'] as num?)?.toInt() == id) return '${b['ad']}';
    }
    return null;
  }

  /// Bağları kaydeder; girdi: {okc: {id: 'otomatik'|pcId}, kasa: {id: 'otomatik'|'yok'|okcId}, kisa_kopma: bool}.
  /// Hata metni döner (başarıda null).
  Future<String?> baglarKaydet(Map<String, dynamic> girdi) async {
    try {
      await _api.post('/api/v1/fiscal/yoneten', girdi);
      await _yenile();
      notifyListeners();
      return null;
    } on ApiHata catch (e) {
      return e.mesaj;
    } catch (_) {
      return 'Kaydedilemedi; bağlantıyı kontrol edin.';
    }
  }

  List<Map<String, dynamic>> get kisimlar =>
      (veri['kisimlar'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();

  void baslat() {
    unawaited(_yenile());
  }

  Future<void> yenile() => _yenile();

  /// "Bağlantıyı yenile" (Connect SDK oturumunu sıfırlar; cihazı yeniden başlatmaya gerek kalmaz).
  /// Yenilenirken [yenileniyor] true; sonuç metni [yenilemeSonucu].
  bool yenileniyor = false;
  String? yenilemeSonucu;
  Future<void> baglantiyiYenile() async {
    if (yenileniyor) return;
    yenileniyor = true;
    yenilemeSonucu = 'Bağlantı yenileniyor…';
    notifyListeners();
    try {
      final r = await _api.post('/api/v1/fiscal/yeniden-baglan', const {});
      final id = ((r as Map)['is_id'] as num).toInt();
      final bitis = DateTime.now().add(const Duration(seconds: 45));
      yenilemeSonucu = 'Yanıt gelmedi; biraz sonra tekrar deneyin.';
      while (DateTime.now().isBefore(bitis) && !_kapandi) {
        await Future<void>.delayed(const Duration(seconds: 2));
        final j = (await _api.get('/api/v1/fiscal/is/$id')) as Map;
        final d = '${j['durum']}';
        if (d == 'done') {
          yenilemeSonucu = 'Cihaz yeniden bağlandı.';
          break;
        }
        if (d == 'failed' || d == 'expired') {
          yenilemeSonucu = d == 'expired' ? 'Windows\'taki BamBumPOS yanıt vermedi.' : '${j['hata'] ?? 'Cihaz bağlanmadı.'}';
          break;
        }
      }
    } catch (e) {
      yenilemeSonucu = 'Bağlantı yenilenemedi.';
    } finally {
      yenileniyor = false;
      await _yenile();
      notifyListeners();
    }
  }

  /// Uygulamadan "Satışları mali cihaza gönder" aç/kapa (2026-12-07 saha: cihaz ağdan
  /// çekilince İşletme Yönetimi'ne gitmeden kasadan kapatılabilsin). Sonuç [gonderimSonucu].
  bool gonderimDegisiyor = false;
  String? gonderimSonucu;
  Future<void> gonderimAyarla(bool acik) async {
    if (gonderimDegisiyor) return;
    gonderimDegisiyor = true;
    notifyListeners();
    try {
      final r = await _api.post('/api/v1/fiscal/gonderim', {'acik': acik});
      gonderimSonucu = r is Map ? '${r['mesaj'] ?? ''}' : null;
    } on ApiHata catch (e) {
      gonderimSonucu = e.mesaj;
    } catch (_) {
      gonderimSonucu = 'Ayar değiştirilemedi; bağlantıyı kontrol edin.';
    } finally {
      gonderimDegisiyor = false;
      await _yenile();
      notifyListeners();
    }
  }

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
