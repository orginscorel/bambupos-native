// HIZLI SATIŞ — paylaşılan modeller ve saf hesaplar (web Panel/HizliSatis/Index.vue,
// indirim.ts, etiket.ts ile birebir). Flutter'a bağlı değildir; birim testleri
// test/hizli_satis_test.dart'ta.
import 'dart:convert';
import 'dart:math' as math;

import '../../core/bicim.dart';

Map<String, dynamic> hsJ(Object? v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
List<Map<String, dynamic>> hsL(Object? v) => (v is List ? v : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
int hsI(Object? v, [int y = 0]) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? y;
int? hsIn(Object? v) => v == null ? null : (v is num ? v.toInt() : int.tryParse('$v'));

/* ───────── metin ↔ tutar ───────── */

/// Metin → kuruş; boş / geçersiz / negatif → null.
/// "1.250,50" → 125050 · "12,5" → 1250 · "12.5" → 1250 · "1.250" → 125000 · "₺ 40" → 4000.
int? hsKurusOku(String metin) {
  var s = metin.trim().replaceAll(RegExp(r'\s|₺'), '');
  if (s.isEmpty) return null;
  if (s.contains(',')) {
    s = s.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(s)) {
    s = s.replaceAll('.', '');
  }
  final n = double.tryParse(s);
  if (n == null || n.isNaN || n.isInfinite || n < 0) return null;
  return (n * 100).round();
}

/// Metin → kuruş (web parcaliMinor gibi; geçersiz/boş = 0).
int hsKurus(String metin) => hsKurusOku(metin) ?? 0;

/// Kuruş → tuş takımı metni: 12550 → "125,50", 12500 → "125,00".
String hsTutarYaz(int minor) => (minor / 100).toStringAsFixed(2).replaceAll('.', ',');

/// Gram → "1,250" (kg, 3 hane).
String hsKgSayi(int gram) => (gram / 1000).toStringAsFixed(3).replaceAll('.', ',');

/// Gram → "1,250 kg".
String hsKg(int gram) => '${hsKgSayi(gram)} kg';

/// Gram → kısa: 250 → "250 g", 1500 → "1,5 kg".
String hsGramKisa(int gram) {
  if (gram < 1000) return '$gram g';
  final s = (gram / 1000).toString();
  return '${(s.endsWith('.0') ? s.substring(0, s.length - 2) : s).replaceAll('.', ',')} kg';
}

/// Ağırlık metni (kg ya da g birimiyle) → gram; geçersiz = 0.
int hsGramOku(String metin, {String birim = 'kg'}) {
  final v = double.tryParse(metin.trim().replaceAll(',', '.'));
  if (v == null || !v.isFinite || v <= 0) return 0;
  return birim == 'g' ? v.round() : (v * 1000).round();
}

/// Tartılı satır tutarı (sunucu OrderService ile aynı yuvarlama).
int hsGramTutar(int kgFiyat, int gram) => (kgFiyat * gram / 1000).round();

/// "50 liralık" → satılacak gram (web hedefGram): min(99999, round(tl×1000/kgFiyat)).
int hsTutardanGram(int tutarMinor, int kgFiyat) =>
    kgFiyat > 0 && tutarMinor > 0 ? math.min(99999, (tutarMinor * 1000 / kgFiyat).round()) : 0;

/// Kuruyemişçi kart satırı: 100 g fiyatı = round(kgFiyat / 10).
int hsYuzGramFiyat(int kgFiyat) => (kgFiyat / 10).round();

/* ───────── çarpan: "5*" + barkod = 5 adet ───────── */

final _carpanDesen = RegExp(r'^(\d{1,3})\s*[*xX×]\s*');

/// Web CARPAN: "5*8690…" → (n: 5, q: "8690…"); önek yoksa n = 1.
({int n, String q}) hsCarpanAyir(String metin) {
  final t = metin.trim();
  final m = _carpanDesen.firstMatch(t);
  if (m == null) return (n: 1, q: t);
  return (n: int.parse(m.group(1)!).clamp(1, 999), q: t.substring(m.end).trim());
}

/* ───────── sepet indirimi (indirim.ts) ───────── */

class HsIndirim {
  const HsIndirim({required this.tip, required this.deger, this.sebep = ''});

  /// 'percent' | 'amount'
  final String tip;

  /// Yüzdede 2 ondalıklı oran, tutarda kuruş.
  final num deger;
  final String sebep;

  bool get yuzde => tip == 'percent';

  Map<String, dynamic> json() => {'tip': tip, 'deger': deger, 'sebep': sebep};
  static HsIndirim? jsondan(Object? v) {
    final j = hsJ(v);
    if (j['tip'] == null || j['deger'] is! num) return null;
    return HsIndirim(tip: '${j['tip']}', deger: j['deger'] as num, sebep: '${j['sebep'] ?? ''}');
  }
}

/// Sunucu Money::percent ile aynı (yarım yukarı).
int indirimTutari(int ara, HsIndirim? i) {
  if (i == null || ara <= 0) return 0;
  if (i.yuzde) return math.min(ara, (ara * i.deger / 100 + 0.5).floor());
  return math.min(ara, i.deger.round());
}

/* ───────── katalog ───────── */

typedef HsEkBarkod = ({String barkod, int carpan, String? etiket});

class HsDara {
  const HsDara({required this.ad, required this.gram, this.urunId});
  final String ad;
  final int gram;
  final int? urunId;

  Map<String, dynamic> json() => {'ad': ad, 'gram': gram, 'urun_id': urunId};
  static HsDara jsondan(Map<String, dynamic> j) => HsDara(ad: '${j['ad'] ?? ''}', gram: hsI(j['gram']), urunId: hsIn(j['urun_id']));

  @override
  bool operator ==(Object other) => other is HsDara && other.ad == ad && other.gram == gram && other.urunId == urunId;
  @override
  int get hashCode => Object.hash(ad, gram, urunId);
}

/// Katalog ürünü (sunucu urunSatiri birebir).
class HsUrun {
  HsUrun(this.ham);
  final Map<String, dynamic> ham;

  /// Barkodsuz (çeşitli) satır için sahte ürün (web id -1).
  factory HsUrun.cesitli({required String ad, required int fiyat, required String kdv}) => HsUrun({
        'id': -1, 'ad': ad.isEmpty ? 'Çeşitli ürün' : ad, 'kategori_id': null, 'fiyat_minor': fiyat, 'barkod': null, 'kod': null,
        'birim': null, 'tartili': false, 'kdv': num.tryParse(kdv) ?? 20, 'gorsel': null, 'stok_takip': false, 'stok': null, 'satista': true,
      });

  int get id => hsI(ham['id']);
  String get ad => '${ham['ad'] ?? ''}';
  int? get kategoriId => hsIn(ham['kategori_id']);
  int get fiyat => hsI(ham['fiyat_minor']);
  String? get barkod => _bos(ham['barkod']);
  String? get kod => _bos(ham['kod']);
  String get birim => '${ham['birim'] ?? 'adet'}';
  bool get tartili => ham['tartili'] == true;
  num get kdv => ham['kdv'] is num ? ham['kdv'] as num : num.tryParse('${ham['kdv']}') ?? 1;
  String? get gorsel => _bos(ham['gorsel']);
  bool get stokTakip => ham['stok_takip'] == true;
  num? get stok => ham['stok'] is num ? ham['stok'] as num : num.tryParse('${ham['stok'] ?? ''}');
  bool get satista => ham['satista'] != false;
  int? get alis => hsIn(ham['alis_minor']);
  int? get maliyet => hsIn(ham['maliyet_minor']);
  bool get hizli => ham['hizli'] == true;

  /// +18 işaretleri (sunucu alanı yoksa false).
  bool get tutun => ham['tutun'] == true || ham['tutun'] == 1;
  bool get alkol => ham['alkol'] == true || ham['alkol'] == 1;
  bool get yas18 => tutun || alkol;

  /// "+18" rozetinin ipucu.
  String get yas18Ipucu => tutun && alkol ? 'Tütün ürünü · Alkollü içecek' : (tutun ? 'Tütün ürünü' : 'Alkollü içecek');
  /// Börekçi: porsiyon / tabak fiyatı (yalnız tartılı üründe ve türde açıksa dolu; 0 = yok).
  int? get porsiyonMinor {
    final v = hsIn(ham['porsiyon_minor']);
    return v != null && v > 0 ? v : null;
  }

  /// Bir porsiyonun gramı (sunucu varsayılanı 250); alan yoksa null.
  int? get porsiyonGram {
    final v = hsIn(ham['porsiyon_gram']);
    return v != null && v > 0 ? v : null;
  }

  /// Porsiyonla da satılabilir mi (tartılı + porsiyon fiyatı var). Türün açık
  /// olduğu ayrıca [HsAyarlar.porsiyonlu] ile denetlenir.
  bool get porsiyonVar => tartili && porsiyonMinor != null;

  List<HsEkBarkod> get ekBarkodlar => [
        for (final b in hsL(ham['ek_barkodlar'])) (barkod: '${b['barkod'] ?? ''}', carpan: math.max(1, hsI(b['carpan'], 1)), etiket: _bos(b['etiket'])),
      ];

  /// Stok takipli ve stoğu bitmiş (kart gri, yine de satılabilir — web stokBitti).
  bool get stokBitti => stokTakip && (stok ?? 0) <= 0;

  /// Fiyat eki: tartılı "/kg", litre "/lt".
  String get birimEki => tartili ? '/kg' : (birim.toLowerCase() == 'lt' ? '/lt' : '');

  /// Web stokYazi: "Stok 12" / "Stok 1,5 kg" / "Stok yok".
  String get stokYazi {
    final n = stok ?? 0;
    if (n <= 0) return 'Stok yok';
    if (tartili) {
      final s = (n * 100).round() / 100;
      final t = s == s.roundToDouble() ? '${s.toInt()}' : s.toString().replaceAll('.', ',');
      return 'Stok $t kg';
    }
    return 'Stok ${n.round()}';
  }

  late final String arama = aramaAnahtari('$ad ${barkod ?? ''} ${kod ?? ''}');

  static String? _bos(Object? v) {
    final s = v?.toString().trim();
    return s == null || s.isEmpty ? null : s;
  }
}

typedef HsSkt = ({int urunId, int gun, String skt, String kalan, String? lot});

HsSkt hsSktJson(Map<String, dynamic> j) => (
      urunId: hsI(j['urun_id']),
      gun: hsI(j['gun']),
      skt: '${j['skt'] ?? ''}',
      kalan: '${j['kalan'] ?? ''}',
      lot: (j['lot'] == null || '${j['lot']}'.isEmpty) ? null : '${j['lot']}',
    );

/// Web sktYazi.
String hsSktYazi(HsSkt x) => x.gun < 0 ? 'SKT geçti' : (x.gun == 0 ? 'SKT bugün' : 'SKT ${x.gun} gün');

/* ───────── sepet satırı ───────── */

class HsSatir {
  HsSatir({required this.uid, required this.urun, this.qty = 1, this.gram, this.birimMinor, this.cesitli, this.dara, this.tutarMinor, this.ozel, this.porsiyon = false});
  final String uid;
  HsUrun urun;
  int qty;

  /// Tartılı satırda net gram (yeniden tartılabilir).
  int? gram;

  /// Özel birim fiyat (kasada değiştirildi); tartılı satırda satır tutarı.
  int? birimMinor;

  /// Barkodsuz (çeşitli) satır: fişteki ad + KDV ('0' | '1' | '10' | '20').
  ({String ad, String kdv})? cesitli;
  HsDara? dara;

  /// "50 liralık" (₺ ile tartı): müşterinin istediği tutar (sunucu ±1 g toleransla kabul eder).
  int? tutarMinor;

  /// Özel sipariş (pastane) ödemesi: satış tamamlanınca POST ozel-siparisler/{id}/odeme
  /// (tur: 'kapora' | 'kalan'). Satır silinir / sepet temizlenirse bağ da gider.
  ({int id, String tur})? ozel;

  /// Börekçi porsiyon satırı: [qty] = porsiyon adedi (1..[hsEnCokPorsiyon]), birim
  /// fiyat porsiyon fiyatı; sunucuya `{qty: 1, porsiyon: N}` gider (gram gönderilmez).
  bool porsiyon;

  /// Porsiyon satırında porsiyon adedi; değilse null.
  int? get porsiyonAdedi => porsiyon ? qty : null;

  /// Porsiyon satırında toplam gram (porsiyon gramı × adet; gram yoksa 250).
  int get porsiyonToplamGram => porsiyon ? (urun.porsiyonGram ?? 250) * qty : 0;

  /// "2 porsiyon (500 g)" — sepet, müşteri ekranı.
  String? get porsiyonYazi => porsiyon ? '$qty porsiyon (${hsGramKisa(porsiyonToplamGram)})' : null;

  /// Sepette görünen ad: "Su Böreği · 2 porsiyon (500 g)".
  String get gorunenAd => porsiyon ? '$ad · $porsiyonYazi' : ad;

  /// Ürünün liste birim fiyatı (porsiyonda porsiyon fiyatı).
  int get listeFiyat => porsiyon ? (urun.porsiyonMinor ?? 0) : urun.fiyat;

  bool get tartili => gram != null;
  String get ad => (cesitli?.ad.isNotEmpty ?? false) ? cesitli!.ad : urun.ad;
  int get birimFiyat => birimMinor ?? listeFiyat;
  bool get ozelFiyat => birimMinor != null && cesitli == null;

  /// Web satirTutar.
  int get tutar {
    if (gram != null) return birimMinor ?? tutarMinor ?? hsGramTutar(urun.fiyat, gram!);
    return birimFiyat * qty;
  }

  /// Web zararMi: birim fiyat (tartılıda kg fiyatı) alış maliyetinin altında / eşit.
  bool get zararina {
    final kg = urun.maliyet ?? urun.alis ?? 0;
    // Porsiyonda maliyet kilo başına: bir porsiyonun maliyetine çevrilir.
    final a = porsiyon ? (kg * (urun.porsiyonGram ?? 250) / 1000).round() : kg;
    return cesitli == null && a > 0 && birimFiyat <= a;
  }

  /// POST hizli-satis/tamamla kalemi.
  Map<String, dynamic> tamamlaJson() {
    if (cesitli != null) {
      return {'product_id': null, 'cesitli': {'ad': cesitli!.ad, 'kdv': cesitli!.kdv}, 'qty': qty, 'birim_minor': birimMinor ?? urun.fiyat};
    }
    if (porsiyon) {
      // birim_minor = porsiyon başı fiyat (yalnız kasada değiştirildiyse).
      return {'product_id': urun.id, 'qty': 1, 'porsiyon': qty, 'birim_minor': birimMinor};
    }
    return {
      'product_id': urun.id,
      'qty': gram != null ? 1 : qty,
      'gram': gram,
      'birim_minor': birimMinor,
      if (gram != null && birimMinor == null && tutarMinor != null) 'tutar_minor': tutarMinor,
      if (gram != null && dara != null && dara!.gram > 0) ...{'dara': dara!.gram, 'dara_ad': dara!.ad, 'dara_urun': dara!.urunId},
    };
  }

  /// POST hizli-satis/hesapla kalemi.
  Map<String, dynamic> hesaplaJson() => {
        'product_id': cesitli != null ? null : urun.id,
        'qty': gram != null ? 1 : qty,
        'gram': gram,
        'birim_minor': gram != null ? tutar : birimFiyat,
      };

  Map<String, dynamic> json() => {
        'uid': uid, 'urun': urun.ham, 'qty': qty, 'gram': gram, 'birim_minor': birimMinor,
        'cesitli': cesitli == null ? null : {'ad': cesitli!.ad, 'kdv': cesitli!.kdv},
        'dara': dara?.json(), 'tutar_minor': tutarMinor,
        'ozel': ozel == null ? null : {'id': ozel!.id, 'tur': ozel!.tur},
        if (porsiyon) 'porsiyon': true,
      };

  static HsSatir jsondan(Map<String, dynamic> j) {
    final c = j['cesitli'] is Map ? hsJ(j['cesitli']) : null;
    final oz = j['ozel'] is Map ? hsJ(j['ozel']) : null;
    return HsSatir(
      uid: '${j['uid']}',
      urun: HsUrun(hsJ(j['urun'])),
      qty: hsI(j['qty'], 1),
      gram: hsIn(j['gram']),
      birimMinor: hsIn(j['birim_minor']),
      cesitli: c == null ? null : (ad: '${c['ad'] ?? ''}', kdv: '${c['kdv'] ?? '20'}'),
      dara: j['dara'] is Map ? HsDara.jsondan(hsJ(j['dara'])) : null,
      tutarMinor: hsIn(j['tutar_minor']),
      ozel: oz == null || hsI(oz['id']) <= 0 ? null : (id: hsI(oz['id']), tur: oz['tur'] == 'kalan' ? 'kalan' : 'kapora'),
      // Eski kayıtlarda alan yok → adetli/tartılı satır.
      porsiyon: j['porsiyon'] == true && j['gram'] == null && j['cesitli'] == null,
    );
  }
}

/// Porsiyon satırında en çok porsiyon (sunucu sınırı 1..99).
const hsEnCokPorsiyon = 99;

class HsSepet {
  HsSepet(this.id, {this.ad = 'Sepet'});
  final int id;
  String ad;
  final List<HsSatir> satirlar = [];
  HsIndirim? indirim;
  String? kupon;

  int get araToplam => satirlar.fold(0, (t, s) => t + s.tutar);

  /// Web sepetAdet: tartılı satır 1 sayılır.
  int get adet => satirlar.fold(0, (t, s) => t + (s.gram != null ? 1 : s.qty));

  /// Web sepetImza: kampanya sonucunun geçerliliği.
  String get imza => jsonEncode([
        kupon ?? '',
        [for (final s in satirlar) [s.urun.id, s.qty, s.gram, s.birimMinor ?? s.tutar / (s.gram != null ? 1 : s.qty)]],
      ]);

  Map<String, dynamic> json() => {
        'id': id, 'ad': ad, 'satirlar': [for (final x in satirlar) x.json()], 'indirim': indirim?.json(), 'kupon': kupon,
      };

  static HsSepet jsondan(Map<String, dynamic> j) => HsSepet(hsI(j['id'], 1), ad: '${j['ad'] ?? 'Sepet'}')
    ..satirlar.addAll(hsL(j['satirlar']).map(HsSatir.jsondan))
    ..indirim = HsIndirim.jsondan(j['indirim'])
    ..kupon = (j['kupon'] is String && (j['kupon'] as String).isNotEmpty) ? j['kupon'] as String : null;
}

/// Web sepetleriNumarala: tek sepet "Sepet", çoksa "Sepet 1..n".
void hsSepetleriNumarala(List<HsSepet> l) {
  for (var i = 0; i < l.length; i++) {
    l[i].ad = l.length == 1 ? 'Sepet' : 'Sepet ${i + 1}';
  }
}

/* ───────── ayarlar (GET hizli-satis/ayarlar) ───────── */

class HsAyarlar {
  HsAyarlar(this.ham);
  final Map<String, dynamic> ham;

  static final bos = HsAyarlar(const {});

  List<({String k, String ad})> get yontemler => [for (final y in hsL(ham['yontemler'])) (k: '${y['k']}', ad: '${y['ad']}')];
  bool get veresiye => ham['veresiye'] == true;
  bool get veresiyeListe => ham['veresiye_liste'] != false;
  bool get veresiyeEkle => ham['veresiye_ekle'] == true;
  bool get fiyatDegistir => ham['fiyat_degistir'] == true;
  List<HsDara> get daralar => [for (final d in hsL(ham['daralar'])) HsDara.jsondan(d)];
  bool get kampanyaVar => ham['kampanya_var'] == true;
  bool get urunEkle => ham['urun_ekle'] == true;
  bool get urunDuzenle => ham['urun_duzenle'] == true;
  bool get fiyatYetki => ham['fiyat_yetki'] == true;
  bool get daraDuzenle => ham['dara_duzenle'] == true;
  bool get iade => ham['iade'] == true;
  String get isletmeTuru => '${ham['isletme_turu'] ?? 'market'}';
  Map<String, dynamic> get _yet => hsJ(ham['yetenekler']);

  /// Web: `tur.yetenekler.terazi !== false` (alan yoksa açık).
  bool get terazi => _yet['terazi'] != false;
  bool get sonKullanma => _yet['son_kullanma'] != false;
  List<int> get gramajlar {
    final l = [for (final g in (ham['gramajlar'] is List ? ham['gramajlar'] as List : const [])) hsI(g)]..removeWhere((g) => g <= 0);
    return l.isEmpty ? const [50, 100, 150, 200, 250, 500, 750, 1000] : l;
  }

  /// 'g' (kuruyemişçi, tatlıcı) | 'kg'.
  String get tartiBirim => ham['tarti_birim'] == 'g' ? 'g' : 'kg';

  /// Kartta "100 g ₺X" satırı (K2).
  /// Ürün formunda gösterilecek +18 işaretleri ('tutun', 'alkol'); alan yoksa boş.
  List<String> get urunIsaretleri => [
        for (final x in (ham['urun_isaretleri'] is List ? ham['urun_isaretleri'] as List : const []))
          if (x == 'tutun' || x == 'alkol') '$x',
      ];

  bool get yuzGramGoster => isletmeTuru == 'kuruyemisci' || isletmeTuru == 'tatlici' || isletmeTuru == 'borekci';

  /// Börekçi: tartılı ürünler porsiyon / tabak olarak da satılır.
  bool get porsiyon => ham['porsiyon'] == true;

  /// Bu ürüne dokununca "Kilo / Porsiyon" seçimi sorulur mu.
  bool porsiyonlu(HsUrun u) => porsiyon && u.porsiyonVar;
}

/* ───────── terazi etiket barkodu (etiket.ts + sunucu barkod()) ───────── */

/// EAN-13 kontrol hanesi (12 haneli gövde için).
int ean13Kontrol(String on2) {
  var t = 0;
  for (var i = 0; i < 12; i++) {
    t += int.parse(on2[i]) * (i.isEven ? 1 : 3);
  }
  return (10 - t % 10) % 10;
}

/// etiket.ts teraziBarkodu: '27' + PLU(5) + gram(5) + kontrol; PLU ^\d{1,5}$ ve 0 < gram ≤ 99999.
String? teraziBarkodu(String? plu, int gram) {
  if (plu == null || !RegExp(r'^\d{1,5}$').hasMatch(plu) || gram <= 0 || gram > 99999) return null;
  final g = '27${plu.padLeft(5, '0')}${gram.toString().padLeft(5, '0')}';
  return '$g${ean13Kontrol(g)}';
}

/// Sunucu barkod(): /^(2[789])(\d{5})(\d{5})\d$/ — kontrol hanesi doğrulanmaz, son 5 hane gram.
({String onek, String plu, int gram})? hsTeraziBarkoduAyir(String kod) {
  final m = RegExp(r'^(2[789])(\d{5})(\d{5})\d$').firstMatch(kod.trim());
  if (m == null) return null;
  return (onek: m.group(1)!, plu: m.group(2)!, gram: int.parse(m.group(3)!));
}

/// Terazi barkodunun ürününü eldeki katalogda bulur (sunucuyla aynı sıra:
/// barkod ∈ {PLU, PLU sıfırsız, önek+PLU}, sonra kod ∈ {PLU, PLU sıfırsız}).
HsUrun? hsTeraziUrunu(Iterable<HsUrun> urunler, ({String onek, String plu, int gram}) a) {
  final kisa = a.plu.replaceFirst(RegExp(r'^0+'), '');
  final barkodlar = {a.plu, if (kisa.isNotEmpty) kisa, '${a.onek}${a.plu}'};
  final kodlar = {a.plu, if (kisa.isNotEmpty) kisa};
  return urunler.where((u) => u.barkod != null && barkodlar.contains(u.barkod)).firstOrNull ??
      urunler.where((u) => u.kod != null && kodlar.contains(u.kod)).firstOrNull;
}

/// Eldeki katalogda barkod çözümü (web barkodCoz 1–2 + terazi barkodu).
/// null = yerelde yok (sunucuya sorulmalı).
({HsUrun urun, int? gram, int adet, int carpan})? hsYerelBarkod(List<HsUrun> urunler, String kod, int n) {
  final u = urunler.where((u) => u.barkod == kod || u.kod == kod).firstOrNull;
  if (u != null) return (urun: u, gram: null, adet: n, carpan: 1);
  for (final u in urunler) {
    final ek = u.ekBarkodlar.where((b) => b.barkod == kod).firstOrNull;
    if (ek != null) return (urun: u, gram: null, adet: ek.carpan * n, carpan: ek.carpan);
  }
  final a = hsTeraziBarkoduAyir(kod);
  if (a != null) {
    final t = hsTeraziUrunu(urunler, a);
    if (t != null) return (urun: t, gram: a.gram > 0 ? a.gram : null, adet: a.gram > 0 ? 1 : n, carpan: 1);
  }
  return null;
}

/// Görünen ürünler (web gorunenUrunler; sınır yok — ızgara tembel çizer).
/// [kat]: null = Tümü, 'hizli', 'skt', int = kategori.
List<HsUrun> hsGorunen(List<HsUrun> urunler, String arama, Object? kat, {List<int> hizli = const [], List<int> sktSira = const []}) {
  final q = aramaAnahtari(hsCarpanAyir(arama).q);
  if (q.isNotEmpty) return urunler.where((u) => u.arama.contains(q)).toList();
  if (kat == 'skt' || kat == 'hizli') {
    final m = {for (final u in urunler) u.id: u};
    return [for (final id in (kat == 'skt' ? sktSira : hizli)) ?m[id]];
  }
  if (kat is int) return urunler.where((u) => u.kategoriId == kat).toList();
  return urunler;
}

/* ───────── nakit penceresi yardımcıları (OdemePenceresi.vue) ───────── */

const hsKupurler = [20000, 10000, 5000, 2000, 1000, 500, 100, 50, 25, 10, 5, 1];

/// Para üstü dökümü: hangi küpürden kaç adet.
List<({int kupur, int adet})> hsParaUstuDokum(int ustu) {
  var k = ustu;
  final l = <({int kupur, int adet})>[];
  for (final d in hsKupurler) {
    final n = k ~/ d;
    if (n > 0) {
      l.add((kupur: d, adet: n));
      k -= n * d;
    }
  }
  return l;
}

/// Toplamın 10/20/50/100/200/500/1000 katına yukarı yuvarlamaları (₺, ilk 4).
List<int> hsBanknotOnerileri(int toplam) {
  final t = toplam / 100;
  final s = <int>{};
  for (final b in const [10, 20, 50, 100, 200, 500, 1000]) {
    final v = (t / b).ceil() * b;
    if (v > t) s.add(v);
  }
  return (s.toList()..sort()).take(4).toList();
}

/* ───────── parçalı ödeme ───────── */

typedef HsOdeme = ({String method, int amount, int? tendered});

const hsEnCokOdeme = 6;

/// ParcaliPenceresi ekle(): tutar = min(girilen, kalan); nakitte fazlası para üstü;
/// aynı yöntem (para üstüsüz) birleşir; en çok 6 ödeme (sunucu sınırı).
/// Eklenemezse aynı liste döner.
List<HsOdeme> hsParcaEkle(List<HsOdeme> l, {required int toplam, required String yontem, required int girilen}) {
  final kalan = math.max(0, toplam - l.fold<int>(0, (t, o) => t + o.amount));
  if (girilen <= 0 || kalan <= 0) return l;
  final tutar = math.min(girilen, kalan);
  final tendered = yontem == 'cash' && girilen > kalan ? girilen : null;
  final i = tendered == null ? l.indexWhere((o) => o.method == yontem && o.tendered == null) : -1;
  if (i >= 0) {
    return [for (var j = 0; j < l.length; j++) j == i ? (method: l[j].method, amount: l[j].amount + tutar, tendered: null) : l[j]];
  }
  if (l.length >= hsEnCokOdeme) return l;
  return [...l, (method: yontem, amount: tutar, tendered: tendered)];
}
