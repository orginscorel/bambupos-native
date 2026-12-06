// ÖZEL SİPARİŞ (pastane) — model + sunucu uçları (/api/v1/ozel-siparisler*).
// Flutter'a bağlı değildir; birim testleri test/ozel_siparis_test.dart'ta.
import 'dart:math' as math;

import '../../core/api.dart';
import '../hizli_satis/hs_modeller.dart' show hsI, hsJ, hsL;

/// Sunucu `durumlar` gelmezse kullanılan adlar.
const osDurumAdlari = {'alindi': 'Alındı', 'hazirlaniyor': 'Hazırlanıyor', 'hazir': 'Hazır', 'teslim': 'Teslim edildi', 'iptal': 'İptal'};

/// Durum ilerletme sırası (iptal ayrı).
const osDurumSirasi = ['alindi', 'hazirlaniyor', 'hazir', 'teslim'];

/// Sunucu S nesnesi.
class OzelSiparis {
  OzelSiparis(this.ham);
  final Map<String, dynamic> ham;

  int get id => hsI(ham['id']);
  int get no => hsI(ham['no'], id);
  String get musteriAd => _m('musteri_ad');
  String get telefon => _m('telefon');
  String get teslimTarih => _m('teslim_tarih');
  String get teslimSaat => _m('teslim_saat');
  int get teslimGunFark => hsI(ham['teslim_gun_fark']);
  String get teslimYazi {
    final y = _m('teslim_yazi');
    return y.isNotEmpty ? y : '$teslimTarih $teslimSaat'.trim();
  }

  int? get kisiSayisi {
    final n = hsI(ham['kisi_sayisi']);
    return n > 0 ? n : null;
  }

  String get urun => _m('urun');
  String get pastaYazisi => _m('pasta_yazisi');
  String get not => _m('not');

  /// 'gel_al' | 'adres'
  String get teslimSekli => ham['teslim_sekli'] == 'adres' ? 'adres' : 'gel_al';
  String get adres => _m('adres');
  int get tutar => hsI(ham['tutar_minor']);
  int get odenen => hsI(ham['odenen_minor']);
  int get kalan {
    final k = ham['kalan_minor'];
    return k == null ? math.max(0, tutar - odenen) : hsI(k);
  }

  List<Map<String, dynamic>> get odemeler => hsL(ham['odemeler']);
  String get durum => osDurumAdlari.containsKey(ham['durum']) ? '${ham['durum']}' : 'alindi';
  String get durumAd {
    final a = _m('durum_ad');
    return a.isNotEmpty ? a : osDurumAdlari[durum]!;
  }

  bool get gecikti => ham['gecikti'] == true;
  String get kalemAdi {
    final a = _m('kalem_adi');
    return a.isNotEmpty ? a : 'Özel sipariş #$no';
  }

  /// Teslim edildi / iptal: artık işlem yapılmaz.
  bool get kapali => durum == 'teslim' || durum == 'iptal';

  /// Sıradaki durum (Alındı → Hazırlanıyor → Hazır → Teslim); kapalıysa null.
  String? get sonrakiDurum {
    if (kapali) return null;
    final i = osDurumSirasi.indexOf(durum);
    return i < 0 || i >= osDurumSirasi.length - 1 ? null : osDurumSirasi[i + 1];
  }

  String _m(String k) => ham[k] == null ? '' : '${ham[k]}'.trim();
}

typedef OsOzet = ({int geciken, int bugun, int yarin, int hazir, int aktif});

OsOzet osOzetJson(Object? v) {
  final j = hsJ(v);
  return (geciken: hsI(j['geciken']), bugun: hsI(j['bugun']), yarin: hsI(j['yarin']), hazir: hsI(j['hazir']), aktif: hsI(j['aktif']));
}

const OsOzet osBosOzet = (geciken: 0, bugun: 0, yarin: 0, hazir: 0, aktif: 0);

class OsListe {
  OsListe(Map<String, dynamic> v)
      : siparisler = [for (final s in hsL(v['siparisler'])) OzelSiparis(s)],
        ozet = osOzetJson(v['ozet']),
        yazabilir = v['yazabilir'] != false,
        durumlar = {...osDurumAdlari, for (final e in hsJ(v['durumlar']).entries) e.key: '${e.value}'};
  final List<OzelSiparis> siparisler;
  final OsOzet ozet;
  final bool yazabilir;
  final Map<String, String> durumlar;
}

/// Form gövdesi (POST ozel-siparisler[/{id}]).
class OsForm {
  OsForm({
    required this.musteriAd,
    this.telefon = '',
    required this.teslimTarih,
    required this.teslimSaat,
    this.kisiSayisi,
    required this.urun,
    this.pastaYazisi = '',
    this.not = '',
    this.teslimSekli = 'gel_al',
    this.adres = '',
    required this.tutar,
  });
  final String musteriAd;
  final String telefon;

  /// Y-m-d
  final String teslimTarih;

  /// H:i
  final String teslimSaat;
  final int? kisiSayisi;
  final String urun;
  final String pastaYazisi;
  final String not;
  final String teslimSekli;
  final String adres;
  final int tutar;

  Map<String, dynamic> json() => {
        'musteri_ad': musteriAd,
        'telefon': telefon,
        'teslim_tarih': teslimTarih,
        'teslim_saat': teslimSaat,
        'kisi_sayisi': kisiSayisi,
        'urun': urun,
        'pasta_yazisi': pastaYazisi,
        'not': not,
        'teslim_sekli': teslimSekli,
        'adres': teslimSekli == 'adres' ? adres : '',
        'tutar_minor': tutar,
      };
}

/// DateTime → "2026-12-06".
String osTarihYaz(DateTime t) => '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

/// "2026-12-06" → DateTime (geçersiz → null).
DateTime? osTarihOku(String s) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s.trim());
  return m == null ? null : DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
}

/// "2026-12-06" → "6 Aralık Pazar" (kısa, Türkçe).
String osTarihGoster(String ymd) {
  final t = osTarihOku(ymd);
  if (t == null) return ymd;
  const aylar = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
  const gunler = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
  return '${t.day} ${aylar[t.month - 1]} ${gunler[t.weekday - 1]}';
}

/// İlk alan hatası ya da genel mesaj (422 {message, errors}).
String osHataMetni(ApiHata e) {
  final h = e.govde?['errors'];
  if (h is Map && h.isNotEmpty) {
    final v = h.values.first;
    if (v is List && v.isNotEmpty) return '${v.first}';
  }
  return e.mesaj;
}

/// Alan adı → ilk hata (forma yazmak için).
Map<String, String> osAlanHatalari(ApiHata e) {
  final h = e.govde?['errors'];
  if (h is! Map) return const {};
  return {
    for (final x in h.entries)
      if (x.value is List && (x.value as List).isNotEmpty) '${x.key}': '${(x.value as List).first}',
  };
}

class OsApi {
  OsApi(this.api);
  final Api api;

  static const _k = '/api/v1/ozel-siparisler';

  /// [kapsam]: aktif | bugun | yarin | gecmis | tumu.
  Future<OsListe> liste({String kapsam = 'aktif', String q = ''}) async =>
      OsListe(hsJ(await api.get(_k, sorgu: {'kapsam': kapsam, if (q.trim().isNotEmpty) 'q': q.trim()})));

  /// Hızlı satış rozeti + yakın siparişler (yarın sonuna kadar açık olanlar + gecikenler).
  Future<({OsOzet ozet, List<OzelSiparis> yakin})> ozet() async {
    final v = hsJ(await api.get('$_k/ozet'));
    return (ozet: osOzetJson(v['ozet']), yakin: [for (final s in hsL(v['yakin'])) OzelSiparis(s)]);
  }

  Future<OzelSiparis> kaydet(OsForm f, {int? id}) async => OzelSiparis(hsJ(hsJ(await api.post(id == null ? _k : '$_k/$id', f.json()))['siparis']));

  Future<OzelSiparis> durum(int id, String durum) async => OzelSiparis(hsJ(hsJ(await api.post('$_k/$id/durum', {'durum': durum}))['siparis']));

  /// [tur]: kapora | kalan (kalan siparişi teslim edildi yapar).
  Future<OzelSiparis> odeme(int id, {required int orderId, required int tutar, required String tur}) async =>
      OzelSiparis(hsJ(hsJ(await api.post('$_k/$id/odeme', {'order_id': orderId, 'tutar_minor': tutar, 'tur': tur}))['siparis']));
}
