// HIZLI SATIŞ — sunucu uçları (/api/v1/hizli-satis/*). Alan adları web ile aynı.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart' show FormData, MultipartFile;

import '../../core/api.dart';
import 'hs_modeller.dart';

/// Yetkisiz fiyat değişimi / indirim / iade: yönetici PIN'i gerekir.
/// Sunucu 422 `onay_gerekli` | `approver` | (PIN gönderildiyse) `onay_pin` döndürür.
class HsOnayGerekli implements Exception {
  HsOnayGerekli(this.mesaj);
  final String mesaj;
  @override
  String toString() => mesaj;
}

/// 422 hata gövdesinden onay mesajını çıkarır (web gonder catch).
String? hsOnayMesaji(ApiHata e, {required bool pinVardi}) {
  final h = hsJ(e.govde?['errors']);
  String? ilk(String k) => (h[k] is List && (h[k] as List).isNotEmpty) ? '${(h[k] as List).first}' : null;
  return ilk('onay_gerekli') ?? ilk('approver') ?? (pinVardi ? ilk('onay_pin') : null);
}

/// İlk alan hatası ya da genel mesaj.
String hsHataMetni(ApiHata e) {
  final h = e.govde?['errors'];
  if (h is Map && h.isNotEmpty) {
    final v = h.values.first;
    if (v is List && v.isNotEmpty) return '${v.first}';
  }
  return e.mesaj;
}

typedef HsSatisSonuc = ({int id, int toplam, int odenen, int veresiye, int paraUstu, List<int> maliBekleyen});
typedef HsCari = ({int id, String ad, String? tel, int bakiye});

HsCari _cari(Map<String, dynamic> j) =>
    (id: hsI(j['id']), ad: '${j['name'] ?? ''}', tel: (j['phone'] == null || '${j['phone']}'.isEmpty) ? null : '${j['phone']}', bakiye: hsI(j['balance_minor']));

class HsKatalog {
  HsKatalog(Map<String, dynamic> v)
      : urunler = [for (final u in hsL(v['urunler'])) HsUrun(u)],
        kategoriler = hsL(v['kategoriler']),
        reyonlar = [for (final r in hsL(v['reyonlar'])) (id: hsI(r['id']), ad: '${r['ad'] ?? ''}')],
        hizli = [for (final x in (v['hizli'] is List ? v['hizli'] as List : const [])) hsI(x)],
        skt = [for (final s in hsL(v['skt'])) hsSktJson(s)];
  final List<HsUrun> urunler;
  final List<Map<String, dynamic>> kategoriler;
  final List<({int id, String ad})> reyonlar;
  final List<int> hizli;
  final List<HsSkt> skt;
}

/// Ürün formu gövdesi (multipart; web UrunFormu.vue kaydet()).
class HsUrunFormu {
  HsUrunFormu({
    required this.ad,
    required this.fiyat,
    this.alis,
    this.barkod = '',
    this.kod = '',
    this.kategoriId,
    this.yeniReyon,
    this.tartili = false,
    this.kdv = '1',
    this.satista = true,
    this.stok,
    this.hizli = false,
    this.ekBarkodlar = const [],
    this.gorsel,
    this.gorselSil = false,
    this.isaretler = const {},
    this.porsiyonMinor,
    this.porsiyonGram,
  });
  final String ad;
  final int fiyat;
  final int? alis;
  final String barkod;
  final String kod;
  final int? kategoriId;
  final String? yeniReyon;
  final bool tartili;
  final String kdv;
  final bool satista;
  final String? stok;
  final bool hizli;
  final List<({String barkod, int carpan})> ekBarkodlar;
  final Uint8List? gorsel;
  final bool gorselSil;

  /// +18 işaretleri ('tutun' / 'alkol' → açık mı); yalnız türün desteklediği anahtarlar gönderilir.
  final Map<String, bool> isaretler;

  /// Börekçi: porsiyon fiyatı (kuruş; 0 = porsiyon satışı yok) ve gramı. null = gönderilmez
  /// (tür kapalı ya da ürün tartılı değil).
  final int? porsiyonMinor;
  final int? porsiyonGram;

  Map<String, dynamic> alanlar() => {
        'ad': ad,
        'fiyat_minor': '$fiyat',
        if (alis != null) 'alis_minor': '$alis',
        'barkod': barkod,
        'kod': kod,
        if (yeniReyon != null) 'yeni_reyon': yeniReyon else if (kategoriId != null) 'kategori_id': '$kategoriId',
        'tartili': tartili ? '1' : '0',
        'kdv': kdv,
        'satista': satista ? '1' : '0',
        if (stok != null && stok!.trim().isNotEmpty) 'stok': stok!.trim().replaceAll(',', '.'),
        'hizli': hizli ? '1' : '0',
        'ek_barkodlar': jsonEncode([
          for (final e in ekBarkodlar)
            if (e.barkod.trim().isNotEmpty) {'barkod': e.barkod.trim(), 'carpan': e.carpan < 1 ? 1 : e.carpan},
        ]),
        if (gorsel == null && gorselSil) 'gorsel_sil': '1',
        for (final e in isaretler.entries) e.key: e.value ? '1' : '0',
        if (porsiyonMinor != null) 'porsiyon_minor': '$porsiyonMinor',
        if (porsiyonMinor != null && porsiyonMinor! > 0 && porsiyonGram != null) 'porsiyon_gram': '$porsiyonGram',
      };
}

class HsApi {
  HsApi(this.api);
  final Api api;

  static const _k = '/api/v1/hizli-satis';

  Future<HsAyarlar> ayarlar() async => HsAyarlar(hsJ(await api.get('$_k/ayarlar')));

  Future<HsKatalog> katalog() async => HsKatalog(await katalogHam());

  Future<Map<String, dynamic>> katalogHam() async => hsJ(await api.get('$_k/katalog'));

  /// GET barkod: 404 → null.
  Future<({HsUrun urun, int? gram, int adet})?> barkod(String kod) async {
    try {
      final v = hsJ(await api.get('$_k/barkod', sorgu: {'kod': kod}));
      if (v['urun'] is! Map) return null;
      return (urun: HsUrun(hsJ(v['urun'])), gram: hsIn(v['gram']), adet: hsI(v['adet'], 1));
    } on ApiHata catch (e) {
      if (e.kod == 404) return null;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> hesapla(List<HsSatir> satirlar, String? kupon) async => hsJ(await api.post('$_k/hesapla', {
        'kalemler': [for (final s in satirlar) s.hesaplaJson()],
        'kupon': kupon,
      }));

  /// POST tamamla. Onay gerekirse [HsOnayGerekli] fırlatır.
  Future<HsSatisSonuc> tamamla({required HsSepet sepet, required List<HsOdeme> odemeler, int? cariId, String? onayPin, required String anahtar}) async {
    try {
      final v = hsJ(await api.post('$_k/tamamla', {
        'anahtar': anahtar,
        'kalemler': [for (final s in sepet.satirlar) s.tamamlaJson()],
        'odemeler': [
          for (final o in odemeler) {'method': o.method, 'amount_minor': o.amount, if (o.tendered != null && o.tendered! > 0) 'tendered_minor': o.tendered},
        ],
        'veresiye_cari_id': cariId,
        if (sepet.indirim != null) 'indirim': sepet.indirim!.json(),
        'onay_pin': ?onayPin,
        if (sepet.kupon != null) 'kupon': sepet.kupon,
      }));
      return (
        id: hsI(v['id']),
        toplam: hsI(v['toplam_minor']),
        odenen: hsI(v['odenen_minor']),
        veresiye: hsI(v['veresiye_minor']),
        paraUstu: hsI(v['para_ustu_minor']),
        maliBekleyen: [for (final x in (v['mali_bekleyen'] is List ? v['mali_bekleyen'] as List : const [])) hsI(x)],
      );
    } on ApiHata catch (e) {
      final m = hsOnayMesaji(e, pinVardi: onayPin != null);
      if (m != null) throw HsOnayGerekli(m);
      rethrow;
    }
  }

  /// POST onay → onaylayanın adı (hatalı PIN: ApiHata 422 onay_pin).
  Future<String> onay(String pin, String islem) async => '${hsJ(await api.post('$_k/onay', {'pin': pin, 'islem': islem}))['ad'] ?? ''}';

  Future<List<Map<String, dynamic>>> son() async => hsL(hsJ(await api.get('$_k/son'))['satislar']);

  Future<Map<String, dynamic>> satis(int id) async => hsJ(await api.get('$_k/satis/$id'));

  /// POST iade → iade_minor. PIN gerekirse [HsOnayGerekli].
  Future<int> iade(int id, List<({int itemId, int qty})> kalemler, String sebep, {String? onayPin}) async {
    try {
      final v = hsJ(await api.post('$_k/satis/$id/iade', {
        'kalemler': [for (final k in kalemler) {'item_id': k.itemId, 'qty': k.qty}],
        'sebep': sebep,
        'onay_pin': ?onayPin,
      }));
      return hsI(v['iade_minor']);
    } on ApiHata catch (e) {
      final m = hsOnayMesaji(e, pinVardi: onayPin != null);
      if (m != null) throw HsOnayGerekli(m);
      rethrow;
    }
  }

  Future<List<HsDara>> daralarKaydet(List<HsDara> l) async =>
      [for (final d in hsL(hsJ(await api.post('$_k/daralar', {'daralar': [for (final d in l) d.json()]}))['daralar'])) HsDara.jsondan(d)];

  Future<HsUrun> urunKaydet(HsUrunFormu f, {int? id}) async {
    final veri = f.alanlar();
    if (f.gorsel != null) veri['gorsel'] = MultipartFile.fromBytes(f.gorsel!, filename: 'urun.jpg');
    final v = hsJ(await api.post('$_k/urun${id == null ? '' : '/$id'}', FormData.fromMap(veri)));
    return HsUrun(hsJ(v['urun']));
  }

  Future<void> okuyucu(String anahtar, int okutma) async => api.post('$_k/okuyucu', {'anahtar': anahtar, 'okutma': okutma});

  Future<List<HsCari>> cariAra(String q) async {
    final v = hsJ(await api.get('/api/v1/receivables', sorgu: {'per_page': 50, 'q': q}));
    final r = v['receivables'] is Map ? hsJ(v['receivables'])['data'] : v['data'];
    return [for (final c in hsL(r)) _cari(c)];
  }

  Future<HsCari> cariOlustur(String ad, String? tel) async {
    final v = hsJ(await api.post('/api/v1/receivables', {'name': ad, 'phone': tel}));
    return _cari(v['receivable'] is Map ? hsJ(v['receivable']) : (v['data'] is Map ? hsJ(v['data']) : v));
  }

  /// POST payments/{id}/query → (status, mesaj).
  Future<({String durum, String? mesaj})> odemeSorgu(int id) async {
    final r = hsJ(await api.post('/api/v1/payments/$id/query', const {}));
    final m = hsJ(r['provider_result'])['message'];
    return (durum: '${hsJ(r['payment'])['status'] ?? ''}', mesaj: m == null ? null : '$m');
  }

  Future<void> maliIptal(int siparisId) async => api.post('$_k/$siparisId/mali-iptal', const {});
}
