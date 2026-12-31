import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:flutter/services.dart';

import '../app/hareket.dart';
import '../app/tema.dart';
import '../core/api.dart';
import 'isletme_logosu.dart';
import 'alerjen.dart';
import 'capraz_satis.dart';
import 'cerceve.dart' show kabukTumuAc;
import 'ekran_klavyesi.dart';
import 'urun_gorseli.dart';
import 'urun_izgarasi.dart';
import 'tezgah_pencereleri.dart';
import 'tezgah_secim.dart';
import 'tezgah_indirim.dart';
import 'tezgah/odeme_al_penceresi.dart';
import '../core/musteri_ekrani.dart';
import '../core/sadakat_qr.dart';
import '../core/bicim.dart';
import '../core/ses.dart';
import '../core/durum.dart';
import '../core/katalog_deposu.dart';
import '../core/kategori_simgeleri.dart';
import '../core/modeller.dart';
import 'fire_ekrani.dart' show fireGirisiAc;
import 'mali_bekleme.dart';
import 'ortak.dart';
import 'ust_bildirim.dart';
import 'ozel_gun_katmani.dart';
import '../app/dokun.dart';

/// KAFE TEZGÂHI (web Panel/Tezgah/Index.vue) — yalnız işletme türü
/// self servis kafe olan işletmede (oturum isletme_turu.tezgah == true).
///  - Çoklu sepet (sekme), cihazda saklanır.
///  - Tek dokunuş: boy düğmesi (K / O / B) varsayılan seçeneklerle ekler;
///    kart seçenek penceresini açar.
///  - Ödeme: Nakit (para üstü) / Kart / diğer açık yöntemler → sipariş
///    barista ekranına düşer, sıra no verilir.
///  - Siparişler çekmecesi: Hazır · Teslim edildi · etiket / fiş.
/// Uçlar: /api/v1/tezgah/{ayarlar,tamamla,aktif,{id}/durum,{id}/etiket,{id}/fis,{id}/hazirlik}.
class TezgahEkrani extends StatefulWidget {
  const TezgahEkrani({super.key});

  /// Ölçüm (akıcılık testi): ürün kartı kaç kez kuruldu.
  @visibleForTesting
  static int kartKurulum = 0;

  /// Ölçüm (kategori biçimi testi): sepet paneli kaç kez kuruldu.
  @visibleForTesting
  static int sepetKurulum = 0;

  @override
  State<TezgahEkrani> createState() => _TezgahEkraniState();
}

class _Satir {
  _Satir({
    required this.anahtar,
    required this.urunId,
    required this.ad,
    this.gorsel,
    this.varyantId,
    required this.secenekler,
    required this.detay,
    required this.adet,
    required this.not,
    required this.birim,
    this.kisi,
    this.ikram,
    Map<String, dynamic>? ekstra,
  }) : ekstra = ekstra ?? {};

  /// Web Satir biçimi (sunucudaki ortak sepet). Eski cihaz kaydındaki 'secenekler' de okunur.
  factory _Satir.jsondan(Map<String, dynamic> j) => _Satir(
        anahtar: '${j['anahtar']}',
        urunId: (j['urunId'] as num).toInt(),
        ad: '${j['ad'] ?? ''}',
        gorsel: j['gorsel'] as String?,
        varyantId: (j['varyantId'] as num?)?.toInt(),
        secenekler: [for (final x in (j['secenekIdler'] as List? ?? j['secenekler'] as List? ?? const [])) (x as num).toInt()],
        detay: '${j['detay'] ?? ''}',
        adet: (j['adet'] as num?)?.toInt() ?? 1,
        not: '${j['not'] ?? ''}',
        birim: (j['birim'] as num?)?.toInt() ?? 0,
        kisi: (j['kisi'] as String?)?.trim().isNotEmpty == true ? '${j['kisi']}'.trim() : null,
        ikram: (j['ikram'] is String && (j['ikram'] as String).isNotEmpty) ? j['ikram'] as String : null,
        ekstra: {for (final e in j.entries) if (!_satirAlanlari.contains(e.key)) e.key: e.value},
      );

  static const _satirAlanlari = {'anahtar', 'urunId', 'ad', 'gorsel', 'varyantId', 'secenekIdler', 'secenekler', 'detay', 'adet', 'not', 'birim', 'kisi', 'ikram'};

  final String anahtar;
  final int urunId;
  final String ad;
  final String? gorsel;
  final int? varyantId;
  final List<int> secenekler;
  final String detay;
  int adet;
  final String not;
  final int birim;
  /// Ürün bazında kişi adı (web Satir.kisi, 2026-12-13): bardağa/etikete ve TV anonsuna gider.
  String? kisi;
  /// İkram sebebi (web Satir.ikram, 2026-12-17/20): satır 0 ₺; hesapla/tamamla'ya aynen gider.
  String? ikram;
  /// Bu sürümün tanımadığı alanlar (web ya da yeni sürüm yazdıysa) kaybolmadan geri yazılır.
  final Map<String, dynamic> ekstra;

  Map<String, dynamic> json() => {
        ...ekstra,
        'anahtar': anahtar,
        'urunId': urunId,
        'ad': ad,
        'gorsel': gorsel,
        'varyantId': varyantId,
        'secenekIdler': secenekler,
        'detay': detay,
        'adet': adet,
        'not': not,
        'birim': birim,
        'kisi': kisi,
        if (ikram != null) 'ikram': ikram,
      };
}

class _Sepet {
  _Sepet(this.id);
  /// [ayir]: eski (adetli) cihaz kaydı tek adetlik satırlara bölünür. Sunucudaki ortak sepet zaten
  /// bölünmüştür — orada anahtarlar YENİDEN ÜRETİLMEZ (eşitleme satır anahtarıyla birleştirir).
  factory _Sepet.jsondan(Map<String, dynamic> j, {bool ayir = true}) => _Sepet((j['id'] as num).toInt())
    ..musteri = '${j['musteri'] ?? ''}'
    ..nerede = j['nerede'] == 'paket' && (j['satirlar'] as List?)?.isNotEmpty == true ? 'paket' : 'burada'
    ..satirlar.addAll(() {
      final l = [for (final s in (j['satirlar'] as List? ?? const [])) _Satir.jsondan((s as Map).cast<String, dynamic>())];
      return ayir ? _ayriSatirlar(l, (j['odenen'] as List?)?.isNotEmpty == true) : l;
    }())
    ..ekstra.addAll({for (final e in j.entries) if (!_sepetAlanlari.contains(e.key)) e.key: e.value})
    ..indirim = (j['indirim'] as Map?)?.cast<String, dynamic>()
    ..uye = (j['uye'] as Map?)?.cast<String, dynamic>()
    ..odulId = (j['odulId'] as num?)?.toInt()
    ..puan = (j['puan'] as num?)?.toInt() ?? 0
    ..odenen.addAll([for (final o in (j['odenen'] as List? ?? const [])) (o as Map).cast<String, dynamic>()]);

  static const _sepetAlanlari = {'id', 'musteri', 'nerede', 'satirlar', 'indirim', 'uye', 'odulId', 'puan', 'odenen'};

  final int id;
  /// Web'in bu sürümde karşılığı olmayan sepet alanları (ikramPin, kisiler, kisi…) korunur.
  final Map<String, dynamic> ekstra = {};
  /// Seçerek ödeme: alınan ödemeler {method, amount_minor, tendered_minor, adet{anahtar:n}};
  /// hesap kapanınca hepsi TEK siparişle gider (web Sepet.odenen birebir).
  final List<Map<String, dynamic>> odenen = [];
  int odenenAdet(String k) => odenen.fold(0, (t, o) => t + (((o['adet'] as Map?)?[k] as num?)?.toInt() ?? 0));
  int get alinan => odenen.fold(0, (t, o) => t + ((o['amount_minor'] as num?)?.toInt() ?? 0));
  String musteri = '';
  // 2026-12-16 (işletme): self kafede varsayılan BURADA — al-götür nadiren seçilir.
  String nerede = 'burada';
  final List<_Satir> satirlar = [];
  // SADAKAT · İNDİRİM (2026-12-04): seçim burada, tutar sunucuda (/tezgah/hesapla).
  Map<String, dynamic>? indirim;
  Map<String, dynamic>? uye;
  int? odulId;
  int puan = 0;

  void ekleriTemizle() {
    indirim = null;
    uye = null;
    odulId = null;
    puan = 0;
  }

  /* ARA ÖDEME (2026-12-24, mali cihaz; web Sepet.siparisId/siparisToplam/kalemIds birebir):
     ilk ara parçada sunucuda kurulan siparişin id'si — ekstra alanında, sunucu sepetiyle eşitlenir. */
  int? get siparisId => (ekstra['siparisId'] as num?)?.toInt();
  int? get siparisToplam => (ekstra['siparisToplam'] as num?)?.toInt();
  List<List<int>> get kalemIds => [
        for (final l in (ekstra['kalemIds'] as List? ?? const []))
          [for (final x in (l as List? ?? const [])) (x as num).toInt()],
      ];
  void araTemizle() {
    ekstra
      ..remove('siparisId')
      ..remove('siparisToplam')
      ..remove('kalemIds');
  }

  /// /tezgah/hesapla ve /tezgah/tamamla ortak gövdesi.
  Map<String, dynamic> govde() => {
        'kalemler': [
          for (final x in satirlar)
            {'product_id': x.urunId, 'variant_id': x.varyantId, 'option_ids': x.secenekler, 'qty': x.adet, 'note': x.not.isEmpty ? null : x.not, 'kisi': x.kisi, if (x.ikram != null) 'ikram': x.ikram},
        ],
        'nerede': nerede,
        if (satirlar.any((x) => x.ikram != null) && ekstra['ikramPin'] is String) 'ikram_pin': ekstra['ikramPin'],
        'indirim': indirim == null ? null : {for (final e in indirim!.entries) if (e.key != 'ad') e.key: e.value},
        'sadakat': uye == null ? null : {'uye_id': uye!['id'], 'odul_id': odulId, 'puan_minor': puan > 0 ? puan : null},
      };

  int get adet => satirlar.fold(0, (t, x) => t + x.adet);
  int get toplam => satirlar.fold(0, (t, x) => t + x.birim * x.adet);

  /// Sunucudaki ortak sepet verisi (web Sepet biçimi, id hariç).
  Map<String, dynamic> veri() => {...json()}..remove('id');

  /// Başka sepetin içeriğini YERİNDE alır (açık pencerelerin tuttuğu başvuru geçerli kalır).
  void uygula(_Sepet o) {
    musteri = o.musteri;
    nerede = o.nerede;
    satirlar
      ..clear()
      ..addAll(o.satirlar);
    indirim = o.indirim;
    uye = o.uye;
    odulId = o.odulId;
    puan = o.puan;
    odenen
      ..clear()
      ..addAll(o.odenen);
    ekstra
      ..clear()
      ..addAll(o.ekstra);
  }

  Map<String, dynamic> json() => {
        ...ekstra,
        'id': id,
        'musteri': musteri,
        'nerede': nerede,
        'satirlar': [for (final s in satirlar) s.json()],
        'indirim': indirim,
        'uye': uye,
        'odulId': odulId,
        'puan': puan,
        'odenen': odenen,
      };
}

/* SELF KAFE (2026-12-14): her adet AYRI satır (ayrı etiket, ayrı iptal; web birebir).
   Anahtarın 6. parçası satırı tekil kılar; aynı ürün tekrar eklenince birleşmez. */
int _tekilSayac = 0;
String _tekil() => DateTime.now().microsecondsSinceEpoch.toRadixString(36) + (++_tekilSayac).toRadixString(36);

/// Eski (adetli) kayıtlı sepeti tek adetlik satırlara ayırır; ödemesi alınmış sepete dokunmaz.
List<_Satir> _ayriSatirlar(List<_Satir> l, bool odenmis) {
  if (odenmis) return l;
  return [
    for (final x in l)
      for (var i = 0; i < x.adet.clamp(1, 30); i++)
        _Satir(
            anahtar: [...x.anahtar.split('|').take(5), _tekil()].join('|'),
            urunId: x.urunId, ad: x.ad, gorsel: x.gorsel, varyantId: x.varyantId, secenekler: x.secenekler,
            detay: x.detay, adet: 1, not: x.not, birim: x.birim, kisi: x.kisi, ikram: x.ikram, ekstra: {...x.ekstra}),
  ];
}

const _iptalSebepleriVarsayilan = [
  'Müşteri vazgeçti',
  'Yanlış ürün girildi',
  'Fazla girildi',
  'Müşteri ürünü değiştirdi',
  'Ürün tükendi / hazırlanamadı',
  'Ödeme yapılamadı',
  'Deneme / eğitim',
];

/// Boy adı servis biçimiyse (çayda Bardak / Fincan) simgesi; K/O/B'de null.
String? _boySimgesi(String ad) {
  final a = ad.toLowerCase();
  if (a.startsWith('fincan')) return 'fincan';
  if (a.startsWith('bardak')) return 'cam-bardak';
  if (a.startsWith('karton')) return 'karton-bardak';
  return null;
}

String _kisaBoy(String ad) {
  final a = ad.toLowerCase();
  if (a.startsWith('küç') || a.startsWith('kuc')) return 'K';
  if (a.startsWith('ort')) return 'O';
  if (a.startsWith('büy') || a.startsWith('buy')) return 'B';
  if (a.startsWith('tek')) return 'Tek';
  if (a.startsWith('dub')) return 'Duble';
  return ad.length > 4 ? ad.substring(0, 4) : ad;
}

class _TezgahEkraniState extends State<TezgahEkrani> with WidgetsBindingObserver {
  late final UygulamaDurumu _d = context.durum;
  Api get _api => _d.api;

  Katalog? _katalog;
  bool _yukleniyor = true;
  Object _kat = 'sik';
  final _ara = TextEditingController();
  /// Alt kategori (web secAlt, tasarım C): seçili bölüm çipi; null = Tümü.
  int? _secAlt;
  final _izKay = ScrollController();
  final Map<int, GlobalKey> _bolumAnahtari = {};
  DateTime _altKaydirma = DateTime(2000);
  static const double _altSeritY = 46; // web .tz-altkat (38 + 6 alt boşluk + 2)

  /* KATEGORİ BİÇİMİ (2026-12-23): işletme ayarı ayarlar.tezgah_kategori_bicimi
     "sol" (varsayılan, sol kenar menü — aşağıdaki çizim AYNEN) | "ust" (üstte kategori +
     alt kategori şeridi, ürünler masa sipariş ekranının ortak ızgarasıyla) | "yok" (kategori
     sütunu yok, tüm ürünler sık satılana göre tek ızgarada). Kategori/alt seçimi yalnız ürün
     alanını ([_urunAlani]) yeniden kurar; sepet paneli ve üst çubuk kurulmaz. */
  String get _bicim => _d.tezgahKategoriBicimi.value;
  final _urunAlani = ValueNotifier<int>(0);
  int _ustAna = 0;
  int _ustAlt = 0;

  /// Yalnız ürün alanını tazele; arama kutusu doluyken (temizlenecekse) bütün ekran.
  void _urunTazele(VoidCallback f, {bool araTemizle = false}) {
    final araDolu = araTemizle && _ara.text.isNotEmpty;
    f();
    if (araTemizle) _ara.clear();
    araDolu ? setState(() {}) : _urunAlani.value++;
  }

  void _bicimDegisti() {
    if (mounted) setState(() {});
  }

  List<({String k, String ad})> _yontemler = const [];
  bool _odemeYetkisi = false;
  bool _hazirlamaYetkisi = false;
  int _siradaki = 1;

  final List<_Sepet> _sepetler = [_Sepet(1)];
  int _aktifId = 1;
  String? _sonEklenen;
  Timer? _sonZaman;

  List<Map<String, dynamic>> _siparisler = const [];
  Timer? _yoklama;
  int _tik = 0;
  bool _gonderiliyor = false;
  String? _maliMesaj;

  // Sadakat / indirim (sunucu /tezgah/ayarlar).
  bool _sadakatVar = false;
  bool _indirimYetkisi = false;
  bool _manuelIndirim = false;
  List<Map<String, dynamic>> _indirimler = const [];
  double _onayEsigi = 10;
  // TEZGÂHTA İKRAM (web 0.38.71, özellik tezgah_ikram): satırdaki hediye → sebep (işletmenin
  // kendi sebepleri önce) → yetkisi yoksa yönetici PIN'i. Satır 0 ₺; sunucu kalemi ikram yazar.
  bool _ikramAcik = false;
  bool _ikramYetkisi = false;
  /// ayarlar.mali_disi: Ödeme al › Diğer'de "cihazsız" kapatma (web tzAyar.mali_disi).
  bool _maliDisi = false;

  /// ayarlar.mali_ara: mali cihazlı işletmede Ödeme al'daki ara parça HEMEN siparişe/cihaza gider.
  bool _maliAra = false;
  List<String> _ikramSebepleri = const [];
  bool get _indirimVar => _indirimYetkisi && (_indirimler.isNotEmpty || _manuelIndirim);

  // SUNUCU HESABI: ekran fiyat uydurmaz; gösterilen toplam = ödenecek tutar.
  Map<String, dynamic>? _hesap;
  String? _hesapAnahtar;
  String? _hesapHata;
  Timer? _hesapZaman;
  int _hesapNo = 0;
  final _hesapBildirim = ValueNotifier<int>(0);
  String _anahtarOf(_Sepet s) => '${s.id}:${jsonEncode(s.govde())}';
  Map<String, dynamic>? get _hesapGecerli => _hesap != null && _hesapAnahtar == _anahtarOf(_aktif) ? _hesap : null;
  bool get _hesaplaniyor => _aktif.satirlar.isNotEmpty && _hesapGecerli == null && _hesapHata == null;
  int _toplamOf(_Sepet s) {
    // Ara ödemeli sepet: toplam SİPARİŞİN toplamıdır (sepet kilitli; HH saati geçse de değişmez).
    if (s.siparisId != null && s.siparisToplam != null) return s.siparisToplam!;
    final k = _anahtarOf(s);
    final o = _hesapOnbellek[k];
    if (s.id == _aktifId && _hesapGecerli != null) return (_hesapGecerli!['toplam_minor'] as num?)?.toInt() ?? _yerelToplam(s);
    if (o != null) return (o.h['toplam_minor'] as num?)?.toInt() ?? _yerelToplam(s);
    return _yerelToplam(s);
  }

  /* HH GECİKMESİZ (web yerelKalem birebir): sunucu yanıtına kadar happy hour fiyatı
     katalogdan anında; yanıtlar 60 sn önbellekte (sekme geçişinde liste fiyatı yanıp sönmez). */
  final Map<String, ({Map<String, dynamic> h, DateTime z})> _hesapOnbellek = {};
  Map<String, dynamic>? _yerelKalem(_Satir x, int i) {
    if (x.ikram != null) return {'i': i, 'birim_minor': x.birim, 'liste_birim_minor': x.birim, 'toplam_minor': 0, 'ikram': true, 'hh': null};
    final u = _katalog?.urun(x.urunId);
    final h = u == null ? null : _katalog!.hhFiyat(u, varyantId: x.varyantId);
    if (h == null) return null;
    final b = math.max(0, x.birim - (h.l - h.f));
    return {'i': i, 'birim_minor': b, 'liste_birim_minor': x.birim, 'toplam_minor': b * x.adet, 'ikram': false, 'hh': 'Happy Hour'};
  }

  int _yerelToplam(_Sepet s) {
    var t = 0;
    for (var i = 0; i < s.satirlar.length; i++) {
      final x = s.satirlar[i];
      final y = _yerelKalem(x, i);
      t += y?['ikram'] == true ? 0 : ((y?['birim_minor'] as int?) ?? x.birim) * x.adet;
    }
    return t;
  }

  Map<String, dynamic>? _satirHesap(int i) {
    final h = _hesapGecerli;
    if (h != null) {
      final l = h['kalemler'];
      return l is List && i < l.length ? (l[i] as Map).cast<String, dynamic>() : null;
    }
    final s = _aktif;
    return i < s.satirlar.length ? _yerelKalem(s.satirlar[i], i) : null;
  }

  String get _kazanim => [
        for (final k in ((_hesapGecerli?['sadakat_onizleme'] as List?) ?? const []).whereType<Map>())
          if (((k['damga'] as num?) ?? 0) > 0) '${k['kart']} +${k['damga']}',
      ].join(' · ');

  void _hesapIste() {
    _hesapZaman?.cancel();
    final s = _aktif;
    if (s.satirlar.isEmpty) {
      _hesap = null;
      _hesapHata = null;
      return;
    }
    final anahtar = _anahtarOf(s);
    if (anahtar == _hesapAnahtar && _hesap != null) return;
    final o = _hesapOnbellek[anahtar];
    if (o != null && DateTime.now().difference(o.z).inSeconds < 60) {
      _hesap = o.h;
      _hesapAnahtar = anahtar;
      _hesapHata = null;
      return;
    }
    _hesapZaman = Timer(const Duration(milliseconds: 90), () async {
      final n = ++_hesapNo;
      try {
        final v = (await _api.post('/api/v1/tezgah/hesapla', s.govde()) as Map).cast<String, dynamic>();
        _hesapOnbellek[anahtar] = (h: v, z: DateTime.now());
        if (_hesapOnbellek.length > 60) _hesapOnbellek.remove(_hesapOnbellek.keys.first);
        if (!mounted || n != _hesapNo) return;
        setState(() {
          _hesap = v;
          _hesapAnahtar = anahtar;
          _hesapHata = null;
        });
      } on ApiHata catch (e) {
        if (!mounted || n != _hesapNo) return;
        setState(() {
          _hesap = null;
          _hesapAnahtar = null;
          _hesapHata = e.mesaj;
        });
        // Yanlış ikram PIN'i (sunucu 422): PIN silinir, ikramlar kalır; tekrar sorulur (web birebir).
        if (e.mesaj.contains('PIN') && RegExp('[İi]kram').hasMatch(e.mesaj) && s.ekstra.containsKey('ikramPin')) {
          _degis(() => s.ekstra.remove('ikramPin'));
        }
      }
      _hesapBildirim.value++;
      _musteriYayinla();
    });
  }

  Future<void> _sadakatAc(void Function(VoidCallback) tazele) async {
    if (_aktif.satirlar.isEmpty) {
      context.bildir2('Önce ürün ekleyin', 'Sadakat boş sepete uygulanamaz.', hata: true);
      return;
    }
    if (_kismiVar) {
      context.bildir2('Ödeme alınmaya başlandı', 'İndirim/sadakat artık değiştirilemez. Önce hesabı kapatın.', hata: true);
      return;
    }
    final s = _aktif;
    final r = await tezgahSadakatPenceresi(context, _api,
        sepet: _etiket(s), musteri: s.musteri.trim(), uye: s.uye, odulId: s.odulId, puan: s.puan, kazanim: _kazanim);
    if (r == null || !mounted) return;
    tazele(() {
      s.uye = r.uye;
      s.odulId = r.odulId;
      s.puan = r.puan;
      if (r.uye != null && s.musteri.trim().isEmpty) s.musteri = '${r.uye!['ad'] ?? ''}'.split(' ').first;
    });
  }

  /* ───────── SEÇEREK ÖDEME (web sec/secimSepeti birebir) ─────────
     Seçim yoksa Nakit/Kart TÜM hesabı öder; satır seçilince yalnız seçilenler
     (ayrı sipariş/fiş), kalanlar sepette kalır. İndirim aynı oranda gider: yüzde
     aynen, tutar indirimi oranlı pay (kalan pay sepette, kuruş kaybolmaz). */
  final Map<String, int> _sec = {};
  int _secSepetId = -1;
  Map<String, int> get _secim {
    if (_secSepetId != _aktifId) {
      _sec.clear();
      _secSepetId = _aktifId;
    }
    _sec.removeWhere((k, n) => !_aktif.satirlar.any((x) => x.anahtar == k));
    for (final x in _aktif.satirlar) {
      final k = _kalanAdet(x);
      if ((_sec[x.anahtar] ?? 0) > k) {
        if (k > 0) {
          _sec[x.anahtar] = k;
        } else {
          _sec.remove(x.anahtar);
        }
      }
    }
    return _sec;
  }

  int get _secAdedi => _secim.values.fold(0, (a, b) => a + b);
  bool get _tumuSecili => _aktif.satirlar.every((x) => (_secim[x.anahtar] ?? 0) >= _kalanAdet(x));
  int _kalanAdet(_Satir x) => math.max(0, x.adet - _aktif.odenenAdet(x.anahtar));
  bool get _kismiVar => _aktif.odenen.isNotEmpty;
  int get _kalanTutar => _toplamOf(_aktif) - _aktif.alinan;

  int _tutarIndirimi(_Sepet s) {
    final i = s.indirim;
    if (i == null) return 0;
    if (i['type'] == 'amount') return (i['value'] as num?)?.toInt() ?? 0;
    final p = i['preset_id'] == null ? null : _indirimler.where((x) => x['id'] == i['preset_id']).firstOrNull;
    return p?['tur'] == 'amount' ? ((i['pay_minor'] as num?)?.toInt() ?? (p?['tutar_minor'] as num?)?.toInt() ?? 0) : 0;
  }

  _Sepet? get _secimSepeti {
    final s = _aktif;
    if (_secAdedi == 0 || _tumuSecili) return null;
    final y = _Sepet(-s.id)
      ..musteri = s.musteri
      ..nerede = s.nerede
      ..uye = s.uye;
    var secT = 0, tumT = 0;
    for (var i = 0; i < s.satirlar.length; i++) {
      final x = s.satirlar[i];
      final b = (_satirHesap(i)?['birim_minor'] as num?)?.toInt() ?? x.birim;
      tumT += b * x.adet;
      final n = _secim[x.anahtar] ?? 0;
      if (n == 0) continue;
      y.satirlar.add(_Satir(
          anahtar: x.anahtar, urunId: x.urunId, ad: x.ad, gorsel: x.gorsel, varyantId: x.varyantId, secenekler: [...x.secenekler], detay: x.detay, adet: n, not: x.not, birim: x.birim, kisi: x.kisi, ikram: x.ikram));
      secT += b * n;
    }
    final ind = s.indirim == null ? null : Map<String, dynamic>.of(s.indirim!);
    final ti = _tutarIndirimi(s);
    if (ind != null && ti > 0) {
      final pay = tumT > 0 ? ti * secT ~/ tumT : 0;
      if (pay > 0) {
        ind[ind['type'] == 'amount' ? 'value' : 'pay_minor'] = pay;
        y.indirim = ind;
      }
    } else {
      y.indirim = ind;
    }
    return y;
  }

  ({String k, int t})? _seciliHesap;
  String? _seciliHata;
  Timer? _secZaman;
  int _secNo = 0;
  String _seciliAnahtarOf(_Sepet? y) => y == null ? '' : jsonEncode(y.govde());
  bool get _seciliHesaplaniyor {
    final y = _secimSepeti;
    return y != null && _seciliHesap?.k != _seciliAnahtarOf(y) && _seciliHata == null;
  }

  int get _odenecek {
    final y = _secimSepeti;
    if (y == null) return _kalanTutar;
    final k = _seciliAnahtarOf(y);
    return _seciliHesap?.k == k ? _seciliHesap!.t : 0;
  }

  void _seciliIste() {
    _secZaman?.cancel();
    final y = _secimSepeti;
    if (y == null) {
      _seciliHesap = null;
      _seciliHata = null;
      return;
    }
    final k = _seciliAnahtarOf(y);
    if (_seciliHesap?.k == k) return;
    _secZaman = Timer(const Duration(milliseconds: 220), () async {
      final n = ++_secNo;
      try {
        final v = (await _api.post('/api/v1/tezgah/hesapla', y.govde()) as Map).cast<String, dynamic>();
        if (!mounted || n != _secNo) return;
        setState(() {
          _seciliHesap = (k: k, t: (v['toplam_minor'] as num?)?.toInt() ?? 0);
          _seciliHata = null;
        });
      } on ApiHata catch (e) {
        if (!mounted || n != _secNo) return;
        setState(() {
          _seciliHesap = null;
          _seciliHata = e.mesaj;
        });
      }
      _hesapBildirim.value++;
    });
  }

  void _secDegis(_Satir x, void Function(VoidCallback) tazele) {
    if ((_secim[x.anahtar] ?? 0) > 0) {
      tazele(() => _sec.remove(x.anahtar));
      return;
    }
    if (_kalanAdet(x) <= 0) {
      context.bildir2('Bu ürünün ödemesi zaten alındı', '', hata: true);
      return;
    }
    tazele(() => _sec[x.anahtar] = _kalanAdet(x));
  }

  void _secAdet(_Satir x, int d, void Function(VoidCallback) tazele) => tazele(() {
        final n = (_secim[x.anahtar] ?? 0) + d;
        if (n <= 0) {
          _sec.remove(x.anahtar);
        } else {
          _sec[x.anahtar] = math.min(_kalanAdet(x), n);
        }
      });

  /// Satırı ikram et / ikramı kaldır (web ikramAc + ikramOnayla).
  Future<void> _ikramAc(_Sepet s, _Satir x, void Function(VoidCallback) tazele) async {
    if (s.odenen.isNotEmpty) {
      context.bildir2('Ödeme alınmaya başlandı', 'İkram artık değiştirilemez.', hata: true);
      return;
    }
    if (x.ikram != null) {
      _degis(() {
        x.ikram = null;
        if (!s.satirlar.any((y) => y.ikram != null)) s.ekstra.remove('ikramPin');
      });
      tazele(() {});
      return;
    }
    final pinGerek = !_ikramYetkisi && s.ekstra['ikramPin'] is! String;
    final sebepler = [..._ikramSebepleri, 'Diğer'];
    var sebep = _ikramSebepleri.isNotEmpty ? _ikramSebepleri.first : 'Diğer';
    final diger = TextEditingController();
    final pin = TextEditingController();
    String? hata;
    final sonuc = await pencereAc<({String sebep, String? pin})>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, yaz) {
        void onayla() {
          final sb = sebep == 'Diğer' ? diger.text.trim() : sebep;
          if (sb.isEmpty) return yaz(() => hata = 'İkram sebebini seçin ya da yazın.');
          if (pinGerek && pin.text.trim().isEmpty) return yaz(() => hata = "İkram için yönetici PIN'i gerekir.");
          Navigator.pop(ctx, (sebep: sb.length > 80 ? sb.substring(0, 80) : sb, pin: pinGerek ? pin.text.trim() : null));
        }

        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('İkram', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text('${x.ad}${x.detay.isEmpty ? '' : ' · ${x.detay}'} · ${para(x.birim * x.adet)}', style: TextStyle(fontSize: 13, color: Renk.soluk)),
          ]),
          content: SizedBox(
            width: 440,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Sebep', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.soluk)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final sb in sebepler)
                  ChoiceChip(
                    label: Text(sb),
                    selected: sebep == sb,
                    showCheckmark: false,
                    labelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: sebep == sb ? Renk.marka : Renk.yazi),
                    selectedColor: Renk.markaAcik,
                    backgroundColor: Renk.yuzey,
                    side: BorderSide(color: sebep == sb ? Renk.marka : Renk.cizgi),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    onSelected: (_) => yaz(() {
                      sebep = sb;
                      hata = null;
                    }),
                  ),
              ]),
              if (sebep == 'Diğer') ...[
                const SizedBox(height: 10),
                TextField(controller: diger, autofocus: true, maxLength: 80, decoration: const InputDecoration(labelText: 'Sebep yazın', counterText: '')),
              ],
              if (pinGerek) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: pin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 10,
                  decoration: const InputDecoration(labelText: "Yönetici onay PIN'i", counterText: ''),
                  onSubmitted: (_) => onayla(),
                ),
                const SizedBox(height: 4),
                Text("İkram yetkiniz yok — yönetici PIN'ini girsin. Bu sepetteki diğer ikramlar için tekrar sorulmaz.", style: TextStyle(fontSize: 12, color: Renk.soluk)),
              ],
              if (hata != null) ...[
                const SizedBox(height: 10),
                Text(hata!, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.hata)),
              ],
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
            FilledButton.icon(onPressed: onayla, icon: const Icon(Icons.card_giftcard_rounded, size: 18), label: const Text('İkram et')),
          ],
        );
      }),
    );
    diger.dispose();
    pin.dispose();
    if (sonuc == null || !mounted || !s.satirlar.contains(x)) return;
    _degis(() {
      if (sonuc.pin != null && sonuc.pin!.isNotEmpty) s.ekstra['ikramPin'] = sonuc.pin;
      x.ikram = sonuc.sebep;
    });
    tazele(() {});
  }

  Future<void> _indirimAc(void Function(VoidCallback) tazele) async {
    if (_aktif.satirlar.isEmpty) {
      context.bildir2('Önce ürün ekleyin', 'İndirim boş sepete uygulanamaz.', hata: true);
      return;
    }
    if (_kismiVar) {
      context.bildir2('Ödeme alınmaya başlandı', 'İndirim/sadakat artık değiştirilemez. Önce hesabı kapatın.', hata: true);
      return;
    }
    final s = _aktif;
    final r = await tezgahIndirimPenceresi(context,
        sepet: _etiket(s), indirimler: _indirimler, manuel: _manuelIndirim, onayEsigi: _onayEsigi, mevcut: s.indirim);
    if (r == null || !mounted) return;
    tazele(() => s.indirim = r.isEmpty ? null : r);
  }

  _Sepet get _aktif => _sepetler.firstWhere((s) => s.id == _aktifId, orElse: () => _sepetler.first);
  String get _depo => 'tz_sepet_${_d.oturum?.operatorId ?? 0}';

  @override
  void initState() {
    super.initState();
    _sqr = SadakatQrDenetci(_api, bagli: _sqrBagli);
    _sqr.kod.addListener(_musteriYayinla);
    _d.tezgahKategoriBicimi.addListener(_bicimDegisti);
    _musteri.acik.addListener(_musteriYayinla);
    _geriYukle();
    _esBaslat();
    _yukle();
    _yoklama = Timer.periodic(const Duration(seconds: 8), (_) {
      // 1.2.185: uygulama arka plandayken / üstte tam sayfa ekran açıkken yoklama yok.
      if (!mounted || !context.yoklamaUygun) return;
      _siparisYukle();
      // Konsolda ürün/boy/ek ürün/servis ayarı değişince açık tezgâh da görsün: ~16 sn'de bir
      // katalog sürümü sorulur (ETag); değişmediyse sunucu 304 döner, gövde inmez.
      // (2026-12-19: web 20 sn + ekrana dönüş; sunucu sürümü her ayar kaydında değişir.)
      if (++_tik % 2 == 0) unawaited(_katalogYokla());
    });
    WidgetsBinding.instance.addObserver(this);
    unawaited(_stokYukle());
    unawaited(_yaziciYukle());
    WidgetsBinding.instance.addPostFrameCallback((_) => _musteriBaslat());
  }

  @override
  void dispose() {
    _musteri.acik.removeListener(_musteriYayinla);
    _d.tezgahKategoriBicimi.removeListener(_bicimDegisti);
    _urunAlani.dispose();
    _sqr.kapat();
    _musteri.bosalt();
    _siparisSurum.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _yoklama?.cancel();
    _esZaman?.cancel();
    _esYoklama?.cancel();
    _sonZaman?.cancel();
    _hesapZaman?.cancel();
    _secZaman?.cancel();
    _hesapBildirim.dispose();
    _ara.dispose();
    _izKay.dispose();
    super.dispose();
  }

  /* ───────── yükleme ───────── */

  void _katalogKoy(Katalog? k) {
    if (!mounted) return;
    setState(() {
      final once = _katalog;
      _katalog = k ?? once;
      _yukleniyor = false;
      if (once == null && k != null && k.sikKullanilan.isEmpty && _anaKategoriler(k).isNotEmpty) _kat = _anaKategoriler(k).first.id;
      // Menü tazelenince (web watch): alt kategori id'si ana yerine kaldıysa köküne çıkar; geçersiz alt seçimi düşer.
      if (k != null) {
        if (!_altVar(k)) {
          _secAlt = null;
        } else {
          if (_kat is int && _kokOf(k, _kat as int) != _kat) _kat = _kokOf(k, _kat as int);
          if (_secAlt != null && !_seciliAltlar(k).any((c) => c.id == _secAlt)) _secAlt = null;
        }
        if (_ustAna != 0 && !_anaKategoriler(k).any((c) => c.id == _ustAna)) _ustAna = 0;
        if (_ustAlt != 0 && (_ustAna == 0 || !_seciliAltlar(k, _ustAna).any((c) => c.id == _ustAlt))) _ustAlt = 0;
      }
    });
  }

  /* HIZLI AÇILIŞ (2026-12-16, işletme: "sağ taraf hemen, sol kategori/ürün bekliyor"):
     katalog önce diskten anında çizilir; sunucu tazelemesi, ayarlar ve açık siparişler
     AYNI ANDA istenir (eskiden sırayla: katalog ağ → ayarlar → siparişler). */
  Future<void> _yukle() async {
    final ayarF = _api.get('/api/v1/tezgah/ayarlar');
    unawaited(_siparisYukle());
    final yerel = await KatalogDeposu.ornek.yerel(_d);
    if (yerel != null) _katalogKoy(yerel);
    unawaited(KatalogDeposu.ornek.yukle(_d).then((k) => _katalogKoy(k), onError: (_) => _katalogKoy(null)));
    try {
      final r = (await ayarF as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _yontemler = [
          for (final y in (r['yontemler'] as List? ?? const []).whereType<Map>()) (k: '${y['k']}', ad: '${y['ad']}'),
        ];
        _odemeYetkisi = r['odeme_yetkisi'] == true;
        _hazirlamaYetkisi = r['hazirlama_yetkisi'] == true;
        _siradaki = (r['siradaki_no'] as num?)?.toInt() ?? 1;
        _sadakatVar = r['sadakat'] == true;
        _indirimYetkisi = r['indirim_yetkisi'] == true;
        _manuelIndirim = r['manuel_indirim'] == true;
        _indirimler = [for (final p in (r['indirimler'] as List? ?? const []).whereType<Map>()) p.cast<String, dynamic>()];
        _onayEsigi = (r['onay_esigi'] as num?)?.toDouble() ?? 10;
        _ikramAcik = r['ikram'] == true;
        _ikramYetkisi = r['ikram_yetkisi'] == true;
        _ikramSebepleri = [for (final x in (r['ikram_sebepleri'] as List? ?? const [])) '$x'];
        _maliDisi = r['mali_disi'] == true;
        _maliAra = r['mali_ara'] == true;
        final ips = [for (final x in (r['iptal_sebepleri'] as List? ?? const [])) '$x'];
        if (ips.isNotEmpty) _iptalSebepleri = ips;
      });
      unawaited(_iptalGonder());
      _hesapIste();
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Tezgâh ayarları alınamadı', e.mesaj, hata: true);
    }
  }

  /// Uygulama öne gelince (başka pencereden dönüş) katalog sürümü hemen sorulur.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    _onde = s == AppLifecycleState.resumed;
    if (s == AppLifecycleState.resumed) {
      unawaited(_katalogYokla());
      unawaited(_esCek());
      _esYoklamaKur();
    }
  }

  Future<void> _katalogYokla() async {
    try {
      final k = await KatalogDeposu.ornek.yukle(_d);
      if (mounted && k != null && !identical(k, _katalog)) setState(() => _katalog = k);
    } catch (_) {}
  }

  /// Açık çekmece (ve başka dinleyiciler) liste değişince yeniden çizilir.
  final _siparisSurum = ValueNotifier<int>(0);
  bool _siparisIlk = false;
  String? _siparisHam;

  Future<void> _siparisYukle() async {
    try {
      final r = (await _api.get('/api/v1/tezgah/aktif') as Map).cast<String, dynamic>();
      if (!mounted) return;
      // AKICILIK (2026-12-16): 8 sn'lik turların çoğunda liste aynıdır; o zaman bütün
      // tezgâh (ürün ızgarası + sepet) yeniden kurulmaz. Açık çekmece yine tazelenir
      // ("… dk" süreleri ilerlesin).
      final ham = jsonEncode(r);
      if (_siparisIlk && ham == _siparisHam) {
        _siparisSurum.value++;
        return;
      }
      _siparisHam = ham;
      setState(() {
        _siparisler = (r['siparisler'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        _siradaki = (r['siradaki_no'] as num?)?.toInt() ?? _siradaki;
        _siparisIlk = true;
      });
      _siparisSurum.value++;
    } catch (_) {}
  }

  /* ───────── sepetler (cihazda saklı) ───────── */

  void _geriYukle() {
    try {
      final ham = _d.tercihOku(_depo);
      if (ham == null) return;
      final v = (jsonDecode(ham) as Map).cast<String, dynamic>();
      // Sunucu eşitlemesi (2026-12-20): son eşitlenen sürüm/taban da saklı; yeni biçimde satırlar bölünmez.
      final meta = v['m'];
      if (meta is Map) {
        for (final e in meta.entries) {
          final no = int.tryParse('${e.key}');
          final x = e.value;
          if (no != null && x is Map && x['surum'] is num && x['taban'] is String) _esMeta[no] = (surum: (x['surum'] as num).toInt(), taban: x['taban'] as String);
        }
      }
      final l = [for (final s in (v['s'] as List? ?? const [])) _Sepet.jsondan((s as Map).cast<String, dynamic>(), ayir: meta is! Map)];
      if (l.isEmpty) return;
      _sepetler
        ..clear()
        ..addAll(l);
      final a = (v['a'] as num?)?.toInt();
      _aktifId = l.any((s) => s.id == a) ? a! : l.first.id;
    } catch (_) {}
  }

  void _sakla() {
    // Boş sepette indirim/sadakat/alınan ödeme TAKILI KALMAZ (yeni müşteriye geçmesin).
    for (final s in _sepetler) {
      if (s.satirlar.isEmpty) {
        s.ekleriTemizle();
        s.odenen.clear();
      }
    }
    unawaited(_d.tercihYaz(_depo, jsonEncode({
      's': [for (final s in _sepetler) s.json()],
      'a': _aktifId,
      'm': {for (final e in _esMeta.entries) '${e.key}': {'surum': e.value.surum, 'taban': e.value.taban}},
    })));
    _esPlanla();
    _musteriYayinla();
    _hesapIste();
    _seciliIste();
  }

  /* ───────── SEPETLER SUNUCUDA — CANLI EŞİTLEME (2026-12-20, web Tezgah birebir) ─────────
     Açık sepetler api/v1/tezgah/sepetler'de; aynı şubedeki tüm tezgâhlar (web + uygulama) aynı
     sepetleri görür. Yazım ~300 ms biriktirilip PUT {veri, surum}; okuma 2 sn'de bir ETag'li GET
     (arka plandayken 15 sn). Sürüm tutmazsa (409) yerel değişiklik sunucudaki yeni halin üzerine
     satır anahtarıyla yeniden uygulanır — ürün sessizce kaybolmaz. Cihaz kaydı yedek olarak sürer
     (çevrimdışı açılış; bağlantı gelince eşitlenir). Aktif sepet seçimi cihaza özeldir. */
  final Map<int, ({int surum, String taban})> _esMeta = {};
  bool _esHazir = false;
  String? _esEtag;
  bool _esMesgul = false;
  bool _esTekrar = false;
  bool _onde = true;
  Timer? _esZaman;
  Timer? _esYoklama;
  final Set<int> _esRed = {};

  String _veriJson(_Sepet s) => jsonEncode(s.veri());
  bool _esKirli(_Sepet s) {
    final m = _esMeta[s.id];
    return m == null || m.taban != _veriJson(s);
  }

  bool _sepetBos(_Sepet s) => s.satirlar.isEmpty && s.musteri.trim().isEmpty && s.odenen.isEmpty;
  _Sepet _sunucudan(int no, Object? veri) =>
      _Sepet.jsondan({if (veri is Map) ...veri.cast<String, dynamic>(), 'id': no}, ayir: false);

  void _esBaslat() {
    unawaited(_esCek().then((_) => _esPlanla(10)));
    _esYoklamaKur();
  }

  void _esYoklamaKur() {
    _esYoklama?.cancel();
    _esYoklama = Timer(Duration(seconds: _onde ? 2 : 15), () async {
      if (!mounted) return;
      if (!_esMesgul) await _esCek();
      if (mounted) _esYoklamaKur();
    });
  }

  void _esPlanla([int ms = 300]) {
    if (!_esHazir || !mounted) return;
    _esZaman?.cancel();
    _esZaman = Timer(Duration(milliseconds: ms), () => unawaited(_esGonder()));
  }

  /// Sepeti yerinde günceller ya da ekler (numara sırasıyla).
  void _sepetiDegistir(int no, _Sepet yeni) {
    final m = _sepetler.where((x) => x.id == no).firstOrNull;
    if (m != null) {
      m.uygula(yeni);
    } else {
      _sepetler
        ..add(yeni)
        ..sort((a, b) => a.id.compareTo(b.id));
    }
  }

  void _yerelKaldir(int no) {
    _esMeta.remove(no);
    _esRed.remove(no);
    _sepetler.removeWhere((x) => x.id == no);
    if (_sepetler.isEmpty) _sepetler.add(_Sepet(1));
    if (!_sepetler.any((x) => x.id == _aktifId)) _aktifId = _sepetler.first.id;
  }

  /// Üç yönlü birleştirme: t = son eşitlenen, y = yerel, u = sunucudaki yeni hal.
  _Sepet _birlestir(_Sepet t, _Sepet y, _Sepet u) {
    final tj = t.veri(), yj = y.veri();
    final sonuc = _sunucudan(u.id, u.veri());
    final sj = sonuc.veri();
    var degisti = false;
    for (final k in {...tj.keys, ...yj.keys}) {
      if (k == 'satirlar') continue;
      if (jsonEncode(yj[k]) != jsonEncode(tj[k])) {
        sj[k] = yj[k];
        degisti = true;
      }
    }
    final birlesik = degisti ? _sunucudan(u.id, sj) : sonuc;
    final tm = {for (final x in t.satirlar) x.anahtar: x};
    final ya = {for (final x in y.satirlar) x.anahtar};
    birlesik.satirlar.removeWhere((x) => tm.containsKey(x.anahtar) && !ya.contains(x.anahtar)); // yerelde silinen
    for (final x in y.satirlar) {
      final b = tm[x.anahtar];
      final i = birlesik.satirlar.indexWhere((z) => z.anahtar == x.anahtar);
      if (b == null) {
        if (i < 0) birlesik.satirlar.add(x); // yerelde eklenen
        continue;
      }
      if (jsonEncode(x.json()) == jsonEncode(b.json())) continue; // yerelde dokunulmamış
      if (i < 0) {
        birlesik.satirlar.add(x); // sunucuda silinmiş ama yerelde değişmiş → kaybolmasın
        continue;
      }
      final yeni = _Satir.jsondan(x.json())..adet = math.max(1, birlesik.satirlar[i].adet + (x.adet - b.adet));
      birlesik.satirlar[i] = yeni;
    }
    return birlesik;
  }

  void _esBildir(String baslik, String metin, {bool hata = false}) {
    if (mounted) context.bildir2(baslik, metin, hata: hata);
  }

  Future<void> _esGonder() async {
    if (!_esHazir || !mounted) return;
    if (_esMesgul) {
      _esTekrar = true;
      return;
    }
    _esMesgul = true;
    var yeniden = 0;
    var degisti = false;
    try {
      // 1) Yerelde kapatılan (ödenen/iptal edilen) sepetler sunucudan silinir.
      for (final no in [..._esMeta.keys]) {
        if (_sepetler.any((s) => s.id == no)) continue;
        try {
          await _api.delete('/api/v1/tezgah/sepetler/$no?surum=${_esMeta[no]!.surum}');
          _esMeta.remove(no);
        } on ApiHata catch (e) {
          if (e.kod == 409) {
            _esMeta.remove(no);
            final u = e.govde?['sepet'];
            if (u is Map) {
              final ns = _sunucudan((u['no'] as num).toInt(), u['veri']);
              _esMeta[no] = (surum: (u['surum'] as num).toInt(), taban: _veriJson(ns));
              if (ns.satirlar.isNotEmpty) {
                _sepetiDegistir(no, ns);
                degisti = true;
                _esBildir('Sepet başka tezgâhta değişmişti', '${ns.musteri.trim().isEmpty ? 'Sepet' : ns.musteri.trim()} kapatılmadı; eklenen ürünlerle geri getirildi.');
              } else {
                yeniden = 50;
              }
            }
          } else if (e.baglantiYok) {
            yeniden = 4000;
            break;
          } else {
            _esMeta.remove(no);
          }
        }
      }
      // 2) Değişen sepetler yazılır.
      for (final s in [..._sepetler]) {
        if (!_esKirli(s) || _esRed.contains(s.id)) continue;
        final m = _esMeta[s.id];
        final j = _veriJson(s);
        try {
          final r = (await _api.put('/api/v1/tezgah/sepetler/${s.id}', {'veri': jsonDecode(j), 'surum': m?.surum ?? 0, 'cihaz': 'pos'}) as Map).cast<String, dynamic>();
          _esMeta[s.id] = (surum: ((r['sepet'] as Map)['surum'] as num).toInt(), taban: j);
        } on ApiHata catch (e) {
          if (e.baglantiYok) {
            yeniden = 4000;
            break;
          }
          final simdiki = _sepetler.where((x) => x.id == s.id).firstOrNull;
          if (simdiki == null) continue;
          if (e.kod == 409) {
            final u = e.govde?['sepet'];
            if (u is! Map) {
              // Sunucuda yok (başka tezgâh ödedi/kapattı): yerelde değişiklik varsa yeniden açılır.
              _esMeta.remove(s.id);
              final t = m == null ? null : _sunucudan(s.id, jsonDecode(m.taban));
              final fark = t == null || jsonEncode(t.veri()) != jsonEncode(simdiki.veri());
              if (simdiki.satirlar.isNotEmpty && fark) {
                _esBildir('Sepet başka tezgâhta kapatılmıştı', 'Sizdeki değişikliklerle yeniden açıldı.');
                yeniden = 50;
              } else {
                _yerelKaldir(s.id);
                degisti = true;
              }
              continue;
            }
            final uno = (u['no'] as num).toInt();
            final us = _sunucudan(uno, u['veri']);
            final usurum = (u['surum'] as num).toInt();
            if (m == null) {
              // Aynı numarada başka tezgâhın sepeti var: boş yerel sepet onu benimser; doluysa boş numaraya taşınır.
              if (_sepetBos(simdiki)) {
                _esMeta[uno] = (surum: usurum, taban: _veriJson(us));
                _sepetiDegistir(uno, us);
                degisti = true;
                continue;
              }
              final dolu = {..._sepetler.map((x) => x.id), ..._esMeta.keys, uno};
              var n = 1;
              while (dolu.contains(n)) {
                n++;
              }
              final tasinan = _Sepet.jsondan({...simdiki.json(), 'id': n}, ayir: false);
              _sepetler
                ..remove(simdiki)
                ..add(tasinan)
                ..sort((a, b) => a.id.compareTo(b.id));
              if (_aktifId == s.id) _aktifId = n;
              _esMeta[uno] = (surum: usurum, taban: _veriJson(us));
              _sepetiDegistir(uno, us);
              degisti = true;
              yeniden = 50;
              continue;
            }
            final birlesik = _birlestir(_sunucudan(s.id, jsonDecode(m.taban)), simdiki, us);
            _esMeta[s.id] = (surum: usurum, taban: _veriJson(us));
            simdiki.uygula(birlesik);
            degisti = true;
            _esBildir('Sepet başka tezgâhta da değişti', 'İki taraftaki değişiklikler birleştirildi — sepeti kontrol edin.');
            yeniden = 50;
            continue;
          }
          if (e.kod == 422 && e.govde?['kod'] == 'sinir') {
            if (_sepetBos(simdiki) && _sepetler.length > 1) {
              _yerelKaldir(s.id);
              degisti = true;
              continue;
            }
            _esRed.add(s.id);
            _esBildir('Sepet yalnız bu cihazda', '${_etiket(simdiki)}: sunucudaki sepet sınırı dolu. Diğer tezgâhta bir sepeti tamamlayınca eşitlenir.', hata: true);
            continue;
          }
          yeniden = 4000;
          break;
        } catch (_) {
          yeniden = 4000;
          break;
        }
      }
    } finally {
      _esMesgul = false;
      if (mounted) {
        if (degisti) {
          _degis(() {}); // çizim + kayıt (+ yeniden planlama; kirli değilse istek atılmaz)
        } else {
          unawaited(_d.tercihYaz(_depo, jsonEncode({
            's': [for (final s in _sepetler) s.json()],
            'a': _aktifId,
            'm': {for (final e in _esMeta.entries) '${e.key}': {'surum': e.value.surum, 'taban': e.value.taban}},
          })));
        }
        if (_esTekrar) {
          _esTekrar = false;
          _esPlanla(50);
        } else if (yeniden > 0) {
          _esPlanla(yeniden);
        }
      }
    }
  }

  /// Sunucudaki hal yerele alınır (yerelde bekleyen değişikliği olan sepete dokunulmaz — yazımda birleşir).
  bool _esUygula(List<Map> liste) {
    var degisti = false;
    final uzak = {for (final x in liste) (x['no'] as num).toInt(): x};
    for (final s in [..._sepetler]) {
      final m = _esMeta[s.id];
      final u = uzak[s.id];
      if (u != null) {
        final surum = (u['surum'] as num).toInt();
        if (m == null) {
          if (_sepetBos(s)) {
            final ns = _sunucudan(s.id, u['veri']);
            _esMeta[s.id] = (surum: surum, taban: _veriJson(ns));
            s.uygula(ns);
            degisti = true;
          }
          continue;
        }
        if (surum == m.surum || _esKirli(s)) continue;
        final ns = _sunucudan(s.id, u['veri']);
        _esMeta[s.id] = (surum: surum, taban: _veriJson(ns));
        s.uygula(ns);
        degisti = true;
      } else if (m != null && !_esKirli(s)) {
        // Başka tezgâhta ödendi / kapatıldı.
        _esMeta.remove(s.id);
        _sepetler.remove(s);
        degisti = true;
      }
    }
    for (final u in liste) {
      final no = (u['no'] as num).toInt();
      if (_sepetler.any((s) => s.id == no) || _esMeta.containsKey(no)) continue; // yerelde silinmeyi bekleyen
      final ns = _sunucudan(no, u['veri']);
      _esMeta[no] = (surum: (u['surum'] as num).toInt(), taban: _veriJson(ns));
      _sepetiDegistir(no, ns);
      degisti = true;
    }
    // Sunucuda sepet varken bu cihazdaki eşitlenmemiş BOŞ sepet fazlalıktır (sınırı doldurmasın).
    if (liste.isNotEmpty) {
      final once = _sepetler.length;
      _sepetler.removeWhere((x) => !_esMeta.containsKey(x.id) && _sepetBos(x) && !uzak.containsKey(x.id));
      if (_sepetler.length != once) degisti = true;
    }
    if (_sepetler.isEmpty) {
      _sepetler.add(_Sepet(1));
      degisti = true;
    }
    if (!_sepetler.any((x) => x.id == _aktifId)) {
      _aktifId = _sepetler.first.id;
      degisti = true;
    }
    return degisti;
  }

  Future<void> _esCek() async {
    ({dynamic veri, String? etag})? r;
    try {
      r = await _api.getEtagli('/api/v1/tezgah/sepetler', _esEtag);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (r == null) {
      // 304: değişmedi. İlk açılışta ETag yoksa buraya düşmez.
      return;
    }
    if (_esMesgul) return; // yazım sürüyor: sonraki yoklamada
    final v = r.veri;
    final liste = v is Map && v['sepetler'] is List ? (v['sepetler'] as List).whereType<Map>().toList() : null;
    if (liste == null) return;
    /* İLK AÇILIŞ: cihazda olup sunucuda olmayan DOLU sepetler sunucuya taşınır; aynı numara
       sunucuda doluysa yerel sepet boş bir numaraya kaydırılır (_esGonder). */
    _esHazir = true;
    final degisti = _esUygula(liste);
    final bekleyen = _sepetler.any(_esKirli) || _esMeta.keys.any((k) => !_sepetler.any((s) => s.id == k));
    _esEtag = bekleyen ? null : r.etag;
    if (degisti) _degis(() {});
    if (bekleyen) _esPlanla(50);
  }

  /* ───────── müşteri ekranı (web musteriEkranTezgah) ───────── */

  final _musteri = MusteriEkrani.ornek;

  /* SADAKAT QR (2026-12-19, web Tezgah sqrKosul birebir): sepet doluyken ve üye
     yokken müşteri ekranında QR çıkar. Müşteri bağlanınca üye KODUN ÜRETİLDİĞİ
     sepete yazılır; kasiyere "Kaldır" eylemli bildirim düşer. İşletmede kapalıysa
     sunucu 404 der, oturum boyunca bir daha denenmez. */
  late final SadakatQrDenetci _sqr;

  /// Ödeme sonrası teşekkür sahnesi (yalnız üyeli satış) ekranda kalsın; boş sepet yayını onu silmesin.
  DateTime? _tesekkurBitis;

  void _sqrGuncelle(_Sepet? s) {
    final kosul = s != null && _sadakatVar && _musteri.acik.value && s.satirlar.isNotEmpty && s.uye == null && s.odenen.isEmpty;
    _sqr.guncelle(
      kosul: kosul,
      anahtar: 'sepet:${s?.id}',
      sepet: s == null
          ? null
          : {
              'kalemler': [
                for (var i = 0; i < s.satirlar.length; i++)
                  if (_satirHesap(i)?['ikram'] != true) {'product_id': s.satirlar[i].urunId, 'qty': s.satirlar[i].adet},
              ],
              'toplam_minor': (_hesapGecerli?['toplam_minor'] as num?)?.toInt() ?? s.satirlar.fold<int>(0, (t, x) => t + x.birim * x.adet),
            },
    );
  }

  void _sqrBagli(SadakatQrBag b) {
    if (!mounted) return;
    final s = _sepetler.where((x) => 'sepet:${x.id}' == b.anahtar).firstOrNull;
    if (s == null || s.uye != null) return;
    // Sepet adı doldurulmaz: müşteri ekranında maskesiz ad çıkmasın.
    _degis(() {
      s.uye = b.uye;
      s.odulId = null;
      s.puan = 0;
    });
    UstBildirim.goster(
      b.yeniUye ? 'Yeni sadakat üyesi bağlandı' : 'Sadakat üyesi bağlandı',
      metin: '${b.maske}${b.telSon.isEmpty ? '' : ' · ${b.telSon}'} · QR ile. Puan bu hesaba işlenecek.',
      sure: const Duration(seconds: 12),
      eylem: (
        ad: 'Kaldır',
        calis: () {
          if (!mounted || s.uye?['id'] != b.uye['id']) return;
          _degis(() {
            s.uye = null;
            s.odulId = null;
            s.puan = 0;
          });
        },
      ),
    );
  }

  /// Müşteri ekranına giden sadakat özeti (web musteriSadakat): damga kartları mini ızgara + bu alışverişin artışı.
  Map<String, dynamic> _musteriSadakat(Map<String, dynamic> u, List<Map> onizleme, {bool islendi = false}) {
    int artis(Map k) =>
        ((onizleme.where((o) => o['kart_id'] != null ? o['kart_id'] == k['id'] : o['kart'] == k['ad']).firstOrNull?['damga'] as num?) ?? 0).toInt();
    final kartlar = ((u['kartlar'] as List?) ?? const []).whereType<Map>().toList();
    final puanKarti = kartlar.where((k) => k['tur'] == 'puan').firstOrNull;
    return {
      'uye_adi': '${u['ad'] ?? ''}',
      'kazanim': [
        for (final k in onizleme)
          if (((k['damga'] as num?) ?? 0) > 0) {'kart': '${k['kart']}', 'metin': '+${k['damga']} damga'},
      ],
      'bakiye_metni': null,
      'kartlar': [
        for (final k in kartlar)
          if (k['tur'] != 'puan' && ((k['hedef'] as num?) ?? 0) > 0) {'ad': '${k['ad']}', 'damga': (k['damga'] as num?)?.toInt() ?? 0, 'hedef': (k['hedef'] as num).toInt(), 'artis': artis(k)},
      ],
      'puan': puanKarti == null ? null : {'ad': '${puanKarti['ad']}', 'bakiye_minor': (u['puan_minor'] as num?)?.toInt() ?? 0, 'artis_minor': 0},
      'islendi': islendi,
    };
  }

  /// Aktif sepet ikinci ekrana yansır (sepet aşamasında indirim/sadakat yok).
  void _musteriYayinla() {
    if (!mounted) return;
    final s = _sepetler.where((x) => x.id == _aktifId).firstOrNull;
    _sqrGuncelle(s);
    final pen = _musteriOneriPencere();
    if (s == null || s.satirlar.isEmpty) {
      if (pen != null) {
        // Sepet boşken de pencere önerileri ikinci ekranda (karşılama/reklam üstünde).
        _tesekkurBitis = null;
        _musteri.yayinla(kalemler: const [], oneriPencere: pen);
        return;
      }
      final t = _tesekkurBitis;
      if (t != null && DateTime.now().isBefore(t)) return;
      _musteri.bosalt();
      return;
    }
    _tesekkurBitis = null;
    final h = _hesapGecerli;
    final kalemler = [
      for (var i = 0; i < s.satirlar.length; i++)
        () {
          final x = s.satirlar[i];
          final sh = _satirHesap(i);
          final birim = (sh?['birim_minor'] as num?)?.toInt() ?? x.birim;
          final hh = sh?['hh'] != null && sh?['ikram'] != true;
          final cp = _satirCapraz(i);
          final kmp = cp != null && cp['islem'] == 'indirim' && sh?['ikram'] != true;
          return MusteriEkranKalem(
              ad: x.ad,
              varyant: x.detay.isEmpty ? null : x.detay,
              adet: x.adet,
              birim: birim,
              tutar: kmp ? _satirTutari(i, x) : birim * x.adet,
              ikram: sh?['ikram'] == true,
              not: x.not.isEmpty ? null : x.not,
              liste: hh ? ((sh?['liste_birim_minor'] as num?)?.toInt() ?? birim) * x.adet : (kmp ? birim * x.adet : null),
              etiket: hh ? 'Happy Hour' : (cp != null ? (sh?['ikram'] == true ? 'İkram · kampanya' : 'Kampanya') : null),
              alerjen: _alerjenBirles(_katalog?.urun(x.urunId), x.secenekler),
              kalori: AlerjenSeridi.kaloriOku(_katalog?.urun(x.urunId)?.ham['calories']),
              gram: AlerjenSeridi.kaloriOku(_katalog?.urun(x.urunId)?.ham['weight_grams']),
              gramBirim: _katalog?.urun(x.urunId)?.ham['weight_unit']?.toString());
        }(),
    ];
    final ara = kalemler.where((k) => !k.ikram).fold<int>(0, (t, k) => t + k.tutar);
    _musteri.yayinla(
      baslik: s.musteri.trim().isEmpty ? null : s.musteri.trim(),
      kalemler: kalemler,
      indirim: h == null ? 0 : math.max(0, ara - ((h['toplam_minor'] as num?)?.toInt() ?? ara)),
      sadakat: s.uye == null ? null : _musteriSadakat(s.uye!, ((h?['sadakat_onizleme'] as List?) ?? const []).whereType<Map>().toList()),
      sadakatQr: s.uye == null ? _sqr.kod.value?.yayin() : null,
      oneri: pen != null ? null : _musteriOneri(),
      oneriPencere: pen,
      capraz: _kampanyaIndirim,
    );
  }

  Future<void> _musteriBaslat() async {
    if (!_musteri.destekli) return;
    // İkinci ekran izlenir: geç açılan / sonradan takılan monitörde de kendiliğinden açılır (2026-12-15).
    // Oturum henüz yoksa da izleme başlar; marka oturum tazelenince (durum.dart) gelir.
    _musteri.izle(() => _d.tercihOku(MusteriEkrani.otomatikTercih));
    final o = _d.oturum;
    if (o == null) return;
    final logo = o.isletmeLogo;
    _musteri.marka(o.isletme, logo == null ? null : _adres(logo), o.musteriEkrani);
    _musteriYayinla();
  }

  /// Üst çubuk "Müşteri ekranı": aç/kapat. Elle kapatılırsa bu cihazda otomatik açılmaz.
  Future<void> _musteriDegistir() async {
    if (_musteri.acik.value) {
      await _musteri.kapat();
      unawaited(_d.tercihYaz(MusteriEkrani.otomatikTercih, '0'));
      return;
    }
    if (Platform.isAndroid && !await _musteri.ikinciEkranVar()) {
      if (mounted) context.bildir2('İkinci ekran bulunamadı', 'Müşteri ekranı çift ekranlı cihazlarda açılır.', hata: true);
      return;
    }
    await _musteri.ac();
    unawaited(_d.tercihYaz(MusteriEkrani.otomatikTercih, '1'));
    _musteriYayinla();
  }

  void _degis(VoidCallback f) {
    setState(f);
    _sakla();
  }

  /// En çok 3 sepet (web SEPET_MAX 2026-12-19 işletme isteği; sunucu TezgahSepetController::SEPET_MAX).
  static const _sepetMax = 3;

  void _yeniSepet() {
    if (_sepetler.length >= _sepetMax) {
      context.bildir2('Sepet sınırı', 'En çok $_sepetMax sepet açılabilir — önce birini tamamlayın ya da kapatın.', hata: true);
      return;
    }
    _degis(() {
        final id = [..._sepetler.map((s) => s.id), ..._esMeta.keys].fold(0, math.max) + 1;
        _sepetler.add(_Sepet(id));
        _aktifId = id;
      });
  }

  Future<void> _sepetiKapat(_Sepet s, {bool sor = true}) async {
    // Dolu sepet kapatılırken ürünler iptal sebebiyle kaydedilir.
    if (sor && s.satirlar.isNotEmpty) {
      if (s.alinan > 0) {
        if (!await onayla(context, '${_etiket(s)} kapatılsın mı?', _odemeUyarisi(s), onay: 'Devam', tehlikeli: true)) return;
        _degis(s.odenen.clear);
      }
      if (!mounted || !await _iptalEt(s, [...s.satirlar], sepet: true)) return;
    }
    _degis(() {
      _sepetler.remove(s);
      if (_sepetler.isEmpty) _sepetler.add(_Sepet(1));
      if (!_sepetler.any((x) => x.id == _aktifId)) _aktifId = _sepetler.last.id;
    });
  }

  String _etiket(_Sepet s) => s.musteri.trim().isNotEmpty ? s.musteri.trim() : 'Sepet ${_sepetler.indexOf(s) + 1}';

  /* ───────── ekleme ───────── */

  List<Kategori> _gorunurKategoriler(Katalog k) => k.doluKategoriler.where((c) => _posUrunleri(k.kategoriUrunleri(c.id)).isNotEmpty).toList();

  List<Urun> _posUrunleri(List<Urun> l) => l.where((u) {
        final ch = u.ham['channels'];
        return ch is! List || ch.isEmpty || ch.contains('pos');
      }).toList();

  List<Urun> get _gorunen {
    final k = _katalog;
    if (k == null) return const [];
    final q = aramaAnahtari(_ara.text.trim());
    if (q.isNotEmpty) return _posUrunleri(k.urunler).where((u) => u.arama.contains(q)).toList();
    if (_bicim == 'yok') return _sikSirali(k);
    if (_kat == 'sik') return _posUrunleri(k.sikKullanilan).take(24).toList();
    if (_altVar(k)) return [for (final b in _bolumler(k, _kat as int)) ...b.urunler];
    return _posUrunleri(k.kategoriUrunleri(_kat as int));
  }

  /* ───────── ALT KATEGORİLER (web 0.38.77 tasarım C, birebir) ─────────
     categories.parent_id ile iki seviye: solda ANA kategoriler; seçili ananın alt kategorileri
     ürünlerin üstünde çip şeridi. Ürünler başlıklı bölümlerle (yapışkan başlık) gelir, ananın kendi
     ürünleri en üstte; çip ilgili bölüme kaydırır, kaydırdıkça görünen bölümün çipi seçilir.
     Hiçbir kategorisi üst kategoriye bağlı OLMAYAN işletmede eski düz görünüm AYNEN sürer.
     Arama her zaman tüm menüde arar. */
  Katalog? _yolKatalog;
  Map<int, ({int kok, int? alt})> _yol = const {};
  List<Urun> _posTum = const [];

  /// Web katYol: her kategorinin kökü (ana) ve ananın altındaki 1. seviye atası. Pasif/eksik üst = kök.
  Map<int, ({int kok, int? alt})> _katYol(Katalog k) {
    if (identical(_yolKatalog, k)) return _yol;
    final byId = {for (final c in k.kategoriler) c.id: c};
    final yol = <int, ({int kok, int? alt})>{};
    for (final c in k.kategoriler) {
      final p = <int>[c.id];
      var x = c;
      while (x.ustId != null && byId.containsKey(x.ustId) && p.length < 8 && !p.contains(x.ustId)) {
        x = byId[x.ustId]!;
        p.insert(0, x.id);
      }
      yol[c.id] = (kok: p[0], alt: p.length > 1 ? p[1] : null);
    }
    _yolKatalog = k;
    _yol = yol;
    _posTum = _posUrunleri(k.urunler);
    return yol;
  }

  int _kokOf(Katalog k, int id) => _katYol(k)[id]?.kok ?? id;
  int? _altOf(Katalog k, int? id) => id == null ? null : _katYol(k)[id]?.alt;
  List<Urun> _posTumu(Katalog k) {
    _katYol(k);
    return _posTum;
  }

  bool _altVar(Katalog k) => _posTumu(k).any((u) => u.kategoriId != null && _altOf(k, u.kategoriId) != null);

  /// Soldaki ana kategoriler; alt kategorisiz işletmede eski liste aynen.
  List<Kategori> _anaKategoriler(Katalog k) {
    if (!_altVar(k)) return _gorunurKategoriler(k);
    final dolu = {for (final u in _posTumu(k)) if (u.kategoriId != null) _kokOf(k, u.kategoriId!)};
    return k.kategoriler.where((c) => _kokOf(k, c.id) == c.id && dolu.contains(c.id)).toList();
  }

  List<Kategori> _seciliAltlar(Katalog k, [int? ana]) {
    final kok = ana ?? (_kat is int ? _kat as int : null);
    if (!_altVar(k) || kok == null) return const [];
    final dolu = {for (final u in _posTumu(k)) if (u.kategoriId != null && _kokOf(k, u.kategoriId!) == kok) _altOf(k, u.kategoriId)};
    return k.kategoriler.where((c) => c.id != kok && dolu.contains(c.id)).toList();
  }

  int _anaAdet(Katalog k, int id) => _altVar(k)
      ? _posTumu(k).where((u) => u.kategoriId != null && _kokOf(k, u.kategoriId!) == id).length
      : _posUrunleri(k.kategoriUrunleri(id)).length;

  /// Web anaSimge: ananın simgesi genelse ("diger") ilk özel simgeli dolu alt kategorininki.
  String _anaSimge(Katalog k, Kategori c) {
    if (_altVar(k) && c.simge == 'diger') {
      for (final x in k.kategoriler) {
        if (x.id != c.id && _kokOf(k, x.id) == c.id && x.simge != 'diger' && _posTumu(k).any((u) => _altOf(k, u.kategoriId) == _altOf(k, x.id))) return x.simge;
      }
    }
    return c.simge;
  }

  /// Web izgaraBolumleri: ananın kendi ürünleri (başlık = ana adı) sonra alt kategoriler kendi sırasıyla.
  /// Tüm POS ürünleri sık satılana göre: sunucu `sik_sira` (1 = en çok; null sonda), alan
  /// yoksa yerel "Sık satılan" sırası ([Katalog.sikKullanilan]); ikisi de yoksa / eşitse ada göre.
  List<Urun> _sikSirali(Katalog k) {
    if (identical(_sikKatalog, k)) return _sikListe;
    final tum = _posTumu(k);
    final sunucu = tum.any((u) => u.ham.containsKey('sik_sira'));
    final yerel = {for (final (i, u) in k.sikKullanilan.indexed) u.id: i};
    int? sira(Urun u) => sunucu ? u.sikSira : yerel[u.id];
    final ad = {for (final u in tum) u.id: aramaAnahtari(u.ad)};
    _sikKatalog = k;
    return _sikListe = [...tum]..sort((a, b) {
        final x = sira(a), y = sira(b);
        if (x != y) {
          if (x == null) return 1;
          if (y == null) return -1;
          return x.compareTo(y);
        }
        return ad[a.id]!.compareTo(ad[b.id]!);
      });
  }

  Katalog? _sikKatalog;
  List<Urun> _sikListe = const [];

  /// "Üstte kategori" biçimi ürünleri: Tümü = sık satılana göre; ana = bölüm sırası; alt = o dal.
  List<Urun> _ustUrunler(Katalog k) {
    final q = aramaAnahtari(_ara.text.trim());
    if (q.isNotEmpty) return _posUrunleri(k.urunler).where((u) => u.arama.contains(q)).toList();
    if (_ustAna == 0) return _sikSirali(k);
    if (!_altVar(k)) return _posUrunleri(k.kategoriUrunleri(_ustAna));
    final b = _bolumler(k, _ustAna);
    if (_ustAlt != 0) return b.where((x) => x.id == _ustAlt).expand((x) => x.urunler).toList();
    return [for (final x in b) ...x.urunler];
  }

  List<({int id, String ad, List<Urun> urunler})> _bolumler(Katalog k, int kok) {
    final ur = _posTumu(k).where((u) => u.kategoriId != null && _kokOf(k, u.kategoriId!) == kok).toList();
    final b = <({int id, String ad, List<Urun> urunler})>[];
    final kendi = ur.where((u) => _altOf(k, u.kategoriId) == null).toList();
    if (kendi.isNotEmpty) b.add((id: kok, ad: k.kategoriler.where((c) => c.id == kok).firstOrNull?.ad ?? '', urunler: kendi));
    for (final a in _seciliAltlar(k, kok)) {
      final l = ur.where((u) => _altOf(k, u.kategoriId) == a.id).toList();
      if (l.isNotEmpty) b.add((id: a.id, ad: a.ad, urunler: l));
    }
    return b;
  }

  double? _bolumOfseti(int id) {
    // Bölüm işaretinin kaydırma ofseti = önündeki tüm sliver'ların kapladığı uzunluk (şerit dahil).
    // getOffsetToReveal sürüme göre yapışkan başlığı düşüp düşmediği için kullanılmaz.
    final ro = _bolumAnahtari[id]?.currentContext?.findRenderObject();
    final sl = ro?.parent;
    if (ro == null || !ro.attached || sl is! RenderSliver) return null;
    return sl.constraints.precedingScrollExtent;
  }

  void _altSec(int? id) {
    _urunTazele(() => _secAlt = id, araTemizle: true);
    if (!_izKay.hasClients) return;
    _altKaydirma = DateTime.now();
    final p = _izKay.position;
    if (id == null) {
      Hareket.kaydir(_izKay, 0);
      return;
    }
    final o = _bolumOfseti(id);
    if (o == null) return;
    Hareket.kaydir(_izKay, (o - _altSeritY).clamp(0.0, p.maxScrollExtent));
  }

  /// Web izgaraKaydi: kaydırdıkça görünen bölümün çipi seçili olur.
  bool _izgaraKaydi(ScrollNotification n) {
    if (n.depth != 0 || n is! ScrollUpdateNotification || DateTime.now().difference(_altKaydirma).inMilliseconds < 600) return false;
    final k = _katalog;
    if (k == null || _kat is! int) return false;
    final y = n.metrics.pixels;
    int? akt;
    for (final b in _bolumler(k, _kat as int)) {
      final o = _bolumOfseti(b.id);
      if (o != null && o - _altSeritY - 8 <= y) akt = b.id;
    }
    if (y < 4 || akt == _kat) akt = null;
    if (akt != _secAlt) _urunTazele(() => _secAlt = akt);
    return false;
  }

  List<int> _varsayilanlar(Urun u) => [for (final g in u.gruplar) ...g.secenekler.where((s) => s.varsayilan).map((s) => s.id)];

  /// Zorunlu grupların varsayılanı varsa tek dokunuşla eklenebilir.
  bool _hizliEklenir(Urun u) => u.gruplar.every((g) {
        final n = g.secenekler.where((s) => s.varsayilan).length;
        return n >= g.enAz && (!g.zorunlu || n >= math.max(1, g.enAz));
      });

  int _grupFiyati(SecenekGrubu g, List<int> ids) {
    final f = g.secenekler.where((s) => ids.contains(s.id)).map((s) => s.fiyat).toList()..sort((a, b) => b - a);
    return f.skip(math.max(0, g.ucretsizLimit)).fold(0, (t, x) => t + x);
  }

  int _birim(Urun u, int? varyantId, List<int> ids) {
    final v = u.varyantlar.where((x) => x.id == varyantId).firstOrNull;
    return (v != null ? v.fiyat : u.fiyat) + u.gruplar.fold(0, (t, g) => t + _grupFiyati(g, ids));
  }

  /// Ses/haptic geri bildirim — eklendi (kısa onay) / bulunamadı-tükendi (çift bip).
  /// Hızlı satışla aynı; market/manav/bakkal taramasında sesli onay verir.
  void _bip(bool iyi) {
    if (iyi) {
      HapticFeedback.selectionClick();
      if (Platform.isWindows) BildirimSesi.onay();
    } else {
      HapticFeedback.heavyImpact();
      if (Platform.isWindows) {
        BildirimSesi.bip();
      } else {
        SystemSound.play(SystemSoundType.alert);
      }
    }
  }

  void _koy(Urun u, int? varyantId, List<int> ids, int adet, String not, {int? birim, String? kisi, List<String?>? kisiler}) {
    if (_araKilit()) return;
    _bip(true);
    final v = u.varyantlar.where((x) => x.id == varyantId).firstOrNull;
    final sirali = [...ids]..sort();
    final sec = [for (final g in u.gruplar) ...g.secenekler.where((s) => ids.contains(s.id) && !s.varsayilan).map((s) => s.ad)];
    var anahtar = '';
    _degis(() {
      final s = _aktif;
      // Her adet ayrı satır: birleşme / adet artırma yok (5. parça kişi, 6. parça tekil).
      for (var i = 0; i < adet.clamp(1, 30); i++) {
        // Seçim penceresinde adet > 1: her bardak kendi adıyla (2026-12-17).
        final kisi_ = kisiler != null && i < kisiler.length ? kisiler[i] : kisi;
        anahtar = [u.id, v?.id ?? 0, sirali.join('-'), not, kisi_ ?? '', _tekil()].join('|');
        s.satirlar.add(_Satir(
          anahtar: anahtar,
          urunId: u.id,
          ad: u.ad,
          gorsel: u.gorsel,
          varyantId: v?.id,
          secenekler: sirali,
          detay: [?v?.ad, ...sec].join(' · '),
          adet: 1,
          not: not,
          birim: birim ?? _birim(u, v?.id, ids),
          kisi: kisi_,
        ));
      }
      _sonEklenen = anahtar;
    });
    HapticFeedback.selectionClick();
    _sonZaman?.cancel();
    _sonZaman = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _sonEklenen = null);
    });
    _caprazSonra(u);
  }

  /* ───────── ÇAPRAZ SATIŞ (2026-12-20, eklenti capraz_satis — web 0.38.81 birebir) ─────────
     Katalog ürününde `capraz` (önerilen ürün id'leri) gelirse: seçenek penceresinde "Çapraz satış
     önerileri"; ürün sepete düşünce sepetin altında öneri şeridi ve müşteri ekranında ilk öneri
     ("Bu ürünün yanında bu da gider"). Önerilen ürün ya da başka ürün eklenince, sepet değişince
     ya da 30 sn sonra kalkar. Eklenti kapalıysa alan gelmez → hiçbir şey görünmez.
     Ölçüm: gösterildi / eklendi → POST /api/v1/capraz-satis/olay (arkadan, hata yutulur). */
  static const _caprazSure = Duration(seconds: 30);
  ({Urun tetik, List<Urun> oneriler, int sepetId})? _caprazSerit;
  Timer? _caprazZaman;
  bool _caprazIcten = false;
  bool _caprazSeritYok = false;
  ({Urun tetik, List<Urun> oneriler, ValueNotifier<Set<int>> secili})? _caprazPen;
  int _caprazOturum = 0;
  final Set<String> _caprazGosterilen = {};
  final List<({Urun tetik, Urun oneri})> _caprazBekleyen = [];
  ({Urun tetik, Urun oneri})? _caprazPencere;

  List<Urun> _caprazListe(Urun u) {
    final k = _katalog;
    if (k == null || u.capraz.isEmpty) return const [];
    final l = <Urun>[];
    for (final id in u.capraz) {
      final o = k.urun(id);
      if (o != null && o.id != u.id && o.mevcut && _posUrunleri([o]).isNotEmpty && !l.contains(o)) l.add(o);
      if (l.length >= 6) break;
    }
    return l;
  }

  bool _caprazHizli(Urun o) => o.varyantlar.length <= 1 && _hizliEklenir(o);

  void _caprazOlay(Urun tetik, List<Urun> oneriler, String olay, String kanal) {
    var l = oneriler;
    if (olay == 'gosterildi') {
      l = [
        for (final o in oneriler)
          if (_caprazGosterilen.add('$_caprazOturum:${tetik.id}:${o.id}:$kanal')) o,
      ];
    }
    if (l.isEmpty) return;
    final govde = <String, dynamic>{'tetikleyici_product_id': tetik.id, 'olay': olay, 'kanal': kanal};
    if (l.length == 1) {
      govde['onerilen_product_id'] = l.first.id;
    } else {
      govde['onerilen_product_ids'] = [for (final o in l.take(6)) o.id];
    }
    unawaited(_api.post('/api/v1/capraz-satis/olay', govde).then((_) {}, onError: (_) {}));
  }

  void _caprazKapat() {
    _caprazZaman?.cancel();
    _caprazZaman = null;
    if (_caprazSerit == null) return;
    if (mounted) setState(() => _caprazSerit = null);
    _musteriYayinla();
  }

  void _caprazSonra(Urun u) {
    final s = _caprazSerit;
    if (s != null && s.sepetId == _aktifId && s.oneriler.any((o) => o.id == u.id)) {
      // Önerilen ürün (şeritten, pencereden ya da ızgaradan) eklendi: öneri kalkar.
      if (!_caprazIcten) _caprazOlay(s.tetik, [u], 'eklendi', 'tezgah');
      _caprazKapat();
      return;
    }
    if (_caprazIcten) return;
    if (_caprazSeritYok) {
      _caprazKapat();
      return;
    }
    final aktif = _aktif;
    final l = _caprazListe(u).where((o) => !aktif.satirlar.any((x) => x.urunId == o.id)).toList();
    _caprazZaman?.cancel();
    setState(() => _caprazSerit = l.isEmpty ? null : (tetik: u, oneriler: l, sepetId: _aktifId));
    if (l.isNotEmpty) {
      _caprazOturum++;
      _caprazOlay(u, l, 'gosterildi', 'tezgah');
      _caprazZaman = Timer(_caprazSure, _caprazKapat);
    }
    _musteriYayinla();
  }

  void _caprazHizliKoy(Urun o) {
    _caprazIcten = true;
    try {
      final v = o.varyantlar.where((x) => x.varsayilan).firstOrNull ?? o.varyantlar.firstOrNull;
      _koy(o, v?.id, _varsayilanlar(o), 1, '');
    } finally {
      _caprazIcten = false;
    }
  }

  /// Şeritten: tek dokunuşla eklenebiliyorsa doğrudan, değilse kendi seçenek penceresi.
  void _caprazEkle(Urun o, Urun tetik) {
    _caprazKapat();
    if (_caprazHizli(o)) {
      _caprazOlay(tetik, [o], 'eklendi', 'tezgah');
      _caprazHizliKoy(o);
      return;
    }
    _caprazPencere = (tetik: tetik, oneri: o);
    unawaited(_pencere(o));
  }

  /// ALERJEN (2026-12-30): ürün + seçilen seçeneklerin `allergens` listesi (kod tekil, katalog biçimi).
  List<Map<String, dynamic>> _alerjenBirles(Urun? u, List<int> secenekIdler) {
    if (u == null) return const [];
    final m = <String, Map<String, dynamic>>{};
    void ekle(Object? l) {
      if (l is! List) return;
      for (final a in l) {
        if (a is Map && a['code'] != null) m['${a['code']}'] = Map<String, dynamic>.from(a);
      }
    }
    ekle(u.ham['allergens']);
    for (final g in u.gruplar) {
      for (final o in g.secenekler) {
        if (secenekIdler.contains(o.id)) ekle(o.ham['allergens']);
      }
    }
    return m.values.toList();
  }

  List<Map<String, dynamic>> _alerjenUrun(Urun u) => _alerjenBirles(u, const []);

  /// Seçenek penceresi açıkken müşteri ekranına giden öneriler (seçilenler işaretli).
  Map<String, dynamic>? _musteriOneriPencere() {
    final p = _caprazPen;
    if (p == null) return null;
    if (_musteri.acik.value) _caprazOlay(p.tetik, p.oneriler, 'gosterildi', 'musteri_ekrani');
    String? g(Urun x) => x.gorsel == null ? null : _adres(x.gorsel!);
    return {
      'tetik': {'ad': p.tetik.ad, 'gorsel': g(p.tetik), 'fiyat_minor': caprazFiyat(p.tetik)},
      'oneriler': [
        for (final o in p.oneriler) {'urun_id': o.id, 'ad': o.ad, 'gorsel': g(o), 'fiyat_minor': caprazFiyat(o), 'secili': p.secili.value.contains(o.id), 'teklif': caprazTeklif(p.tetik, o)?.me(), 'allergens': _alerjenUrun(o), 'kalori': AlerjenSeridi.kaloriOku(o.ham['calories'])},
      ],
    };
  }

  /// Web .tz-cs.cs-serit: sepet altında öneri şeridi; ilk öneri müşteri ekranında da görünür.
  Widget _caprazSeridi(VoidCallback? yenile) {
    final c = _caprazSerit!;
    final me = _musteri.acik.value;
    return Container(
      key: ValueKey('tz-capraz-serit-${c.tetik.id}'),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: Renk.markaAcik,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Color.lerp(Renk.cizgi, Renk.marka, .28)!),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        CaprazBaslik(
          vurgu: c.tetik.ad,
          baslik: ' yanına önerin',
          aciklamaIkon: me ? Icons.desktop_windows_outlined : null,
          aciklama: me && MediaQuery.sizeOf(context).width >= 1100 ? 'müşteri ekranında' : null,
          kapat: () {
            _caprazKapat();
            yenile?.call();
          },
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (var i = 0; i < c.oneriler.length; i++) ...[
              CaprazKarti(
                key: ValueKey('tz-capraz-serit-k-${c.oneriler[i].id}'),
                urun: c.oneriler[i],
                ilk: i == 0 && me,
                adres: _adres,
                teklif: caprazTeklif(c.tetik, c.oneriler[i]),
                bas: () {
                  _caprazEkle(c.oneriler[i], c.tetik);
                  yenile?.call();
                },
              ),
              const SizedBox(width: 8),
            ],
          ]),
        ),
      ]),
    );
  }

  /// Müşteri ekranındaki öneri = şeridin ilk ürünü.
  Map<String, dynamic>? _musteriOneri() {
    final c = _caprazSerit;
    if (c == null || c.sepetId != _aktifId || c.oneriler.isEmpty) return null;
    final o = c.oneriler.first;
    if (_musteri.acik.value) _caprazOlay(c.tetik, [o], 'gosterildi', 'musteri_ekrani');
    final g = o.gorsel;
    final t = caprazTeklif(c.tetik, o);
    return {'ad': o.ad, 'gorsel': g == null ? null : _adres(g), 'fiyat_minor': t?.yeni ?? caprazFiyat(o), 'urun_id': o.id, 'eski_fiyat_minor': t?.eski, 'teklif_metin': t == null ? null : (t.metin ?? t.rozet), 'allergens': _alerjenUrun(o), 'kalori': AlerjenSeridi.kaloriOku(o.ham['calories'])};
  }

  // DÜZENLE MODU (web duzenleModu): kalem ikonu açıkken ürüne dokununca satış yerine
  // ürün düzenleme formu açılır (ad/fiyat/satışta/kategori/hızlı).
  bool _duzenleModu = false;
  bool get _duzenYetkisi => context.durum.oturum?.yetki('catalog.update') ?? false;
  // Fire (web fireYetkisi): stok eklentisi açık + stock.waste ya da stock.adjust.
  bool get _fireYetkisi =>
      _stokAcik && ((context.durum.oturum?.yetki('stock.waste') ?? false) || (context.durum.oturum?.yetki('stock.adjust') ?? false));
  bool get _fiyatYetkisi => context.durum.oturum?.yetki('catalog.change_price') ?? false;
  // web duzenleYetki = fiyatYetkisi || duzenYetkisi
  /// 2026-12-22 geçici kapalı (kullanıcı isteği): Düzenle (kalem) düğmesi gizli.
  static final bool _duzenleAcik = false;
  bool get _duzenleYetki => _duzenleAcik && (_duzenYetkisi || _fiyatYetkisi);

  Future<void> _urunDokun(Urun u) async {
    if (_duzenleModu) {
      await _urunDuzenle(u);
      return;
    }
    if (!u.mevcut) {
      _bip(false);
      return;
    }
    if (u.varyantlar.isEmpty && u.gruplar.isEmpty) {
      _koy(u, null, const [], 1, '');
      return;
    }
    await _pencere(u);
  }

  /// Ürünü düzenle (web uf-p): görsel, satışta, ad, kategori, boy fiyatları, ek ürünleri.
  Future<void> _urunDuzenle(Urun u) async {
    final k = _katalog;
    final ok = await urunDuzenlePenceresi(
      context,
      api: _api,
      urun: u,
      kategoriler: k == null ? const [] : k.kategoriler,
      duzenYetkisi: _duzenYetkisi,
      fiyatYetkisi: _fiyatYetkisi,
      adres: _adres,
      ekAc: (g) => _ekAc(g),
    );
    if (ok == true && mounted) {
      _bip(true);
      await _katalogTazele();
    }
  }

  /// Ek ürünler (web ek-p): şurup/süt/shot fiyatı + satışta; [odak] grup süzgeci.
  Future<void> _ekAc([int? odak]) async {
    var degisti = false;
    await ekUrunlerPenceresi(context, api: _api, odak: odak, fiyatYetkisi: _fiyatYetkisi, duzenYetkisi: _duzenYetkisi, degisti: () => degisti = true);
    if (degisti && mounted) await _katalogTazele();
  }

  Future<void> _katalogTazele() async {
    await _yukle(); // sunucu katalog sürümü değişti → ETag yeni katalog getirir
  }

  /// Sunucu göreli adresi ('/storage/…') tam adrese çevirir.
  String _adres(String yol) => yol.startsWith('http') ? yol : _api.taban.resolve(yol).toString();

  /// Stok paneli (web /api/v1/tezgah/stok — kritik/azalan hammaddeler, salt-okunur).
  Future<void> _stokAc() async {
    await cekmeceAc<void>(context, baslik: 'Stok', genislik: 520, icerik: (_) => const _StokPaneli());
  }

  Future<void> _boyDokun(Urun u, Varyant v) async {
    if (!u.mevcut) return;
    if (!_hizliEklenir(u)) {
      await _pencere(u);
      return;
    }
    _koy(u, v.id, _varsayilanlar(u), 1, '');
  }

  Future<void> _pencere(Urun u, {_Satir? duzenle}) async {
    if (_araKilit()) return;
    // Web tezgâh seçim penceresi (tzp) birebir: boy kartları, özel istek, iki sütunlu gruplar.
    final kat = _katalog?.kategoriler.where((c) => c.id == u.kategoriId).firstOrNull;
    // Çapraz satış: pencere açıkken öneriler müşteri ekranında canlı (sepet boşken de).
    final oneriler = duzenle != null ? const <Urun>[] : _caprazListe(u);
    final secili = ValueNotifier<Set<int>>(<int>{});
    if (oneriler.isNotEmpty) {
      _caprazOturum++;
      _caprazOlay(u, oneriler, 'gosterildi', 'tezgah');
      _caprazPen = (tetik: u, oneriler: oneriler, secili: secili);
      secili.addListener(_musteriYayinla);
      _musteriYayinla();
    }
    final s = await tezgahSecimiAc(
      context,
      u,
      kategori: kat == null ? null : (simge: kat.simge, ad: kat.ad),
      varyantId: duzenle?.varyantId,
      secili: duzenle?.secenekler,
      adet: duzenle?.adet ?? 1,
      not: duzenle?.not,
      kisi: duzenle?.kisi,
      duzenle: duzenle != null,
      capraz: oneriler,
      caprazSecili: secili,
      caprazHizli: _caprazHizli,
      caprazMusteri: _musteri.acik.value,
      adres: _adres,
    );
    secili.removeListener(_musteriYayinla);
    _caprazPen = null;
    final cp = _caprazPencere != null && _caprazPencere!.oneri.id == u.id ? _caprazPencere : null;
    _caprazPencere = null;
    if (s != null && mounted) {
      if (duzenle != null) _degis(() => _aktif.satirlar.remove(duzenle));
      if (cp != null) _caprazOlay(cp.tetik, [u], 'eklendi', 'tezgah');
      _caprazIcten = cp != null;
      // Pencerede öneri gösterildiyse ürün eklenince şerit açılmaz (öneriler zaten soruldu).
      _caprazSeritYok = oneriler.isNotEmpty;
      try {
        _koy(u, s.varyantId, s.secenekler, s.adet, (s.not ?? '').trim(), birim: s.birimFiyat, kisi: s.kisi, kisiler: s.kisiler);
      } finally {
        _caprazIcten = false;
        _caprazSeritYok = false;
      }
      // Seçilen öneriler ana ürünün ardından (1'er adet); seçeneklinin penceresi sonra açılır.
      for (final o in oneriler.where((o) => secili.value.contains(o.id))) {
        if (_caprazHizli(o)) {
          _caprazOlay(u, [o], 'eklendi', 'tezgah');
          _caprazHizliKoy(o);
        } else if (!_caprazBekleyen.any((x) => x.oneri.id == o.id)) {
          _caprazBekleyen.add((tetik: u, oneri: o));
        }
      }
    }
    secili.dispose();
    _musteriYayinla();
    // Pencerede seçilen seçenekli öneriler: sırayla kendi pencereleri.
    if (!mounted || _caprazBekleyen.isEmpty) return;
    final sira = _caprazBekleyen.removeAt(0);
    _caprazPencere = sira;
    await _pencere(sira.oneri);
  }

  /* ───────── İPTAL PENCERESİ (2026-12-14): sepetten çıkarma sebebiyle ─────────
     Satır sil, sepeti boşalt ve dolu sepeti kapat buradan geçer; sebep sunucuya
     yazılır (İşletme yönetimi › Raporlar › İptal edilen ürünler). Web birebir. */
  List<String> _iptalSebepleri = _iptalSebepleriVarsayilan;
  static const _iptalSira = 'tz_iptal_sira';

  /// true → ürünler çıkarıldı.
  Future<bool> _iptalEt(_Sepet s, List<_Satir> satirlar, {bool sepet = false}) async {
    if (satirlar.isEmpty) return true;
    if (!sepet && s.siparisId != null) {
      context.bildir2('Ödeme alınmaya başlandı', 'Ürün çıkarılamaz — kalanı alın ya da sepeti boşaltın.', hata: true);
      return false;
    }
    if (s.siparisId == null && satirlar.any((x) => s.odenenAdet(x.anahtar) > 0)) {
      context.bildir2('Ödemesi alınmış ürün çıkarılamaz', '', hata: true);
      return false;
    }
    final sebep = await pencereAc<String>(
      context: context,
      builder: (_) => _IptalPenceresi(satirlar: satirlar, sebepler: _iptalSebepleri, sepet: sepet),
    );
    EkranKlavyesi.kapat();
    if (sebep == null || sebep.trim().length < 2 || !mounted) return false;
    /* ARA ÖDEMELİ SEPET (mali cihaz): sipariş sunucuda açık — kasiyerin sebebiyle iptal edilir
       (fişsiz parçalar geri alınır). Fişi kesilmiş ödeme varsa iptal edilmez, sepet kalır. */
    final araId = s.siparisId;
    if (sepet && araId != null) {
      try {
        await _api.post('/api/v1/tezgah/$araId/mali-iptal', {'sebep': sebep.trim()});
      } on ApiHata catch (e) {
        if (mounted) context.bildir2('Sipariş iptal edilemedi', e.mesaj, hata: true);
        unawaited(_araEsitle(s));
        return false;
      }
      _degis(s.araTemizle);
    }
    final kayit = {
      'sebep': sebep.trim(),
      'tur': sepet ? 'sepet' : 'satir',
      'musteri': s.musteri.trim().isEmpty ? null : s.musteri.trim(),
      'kalemler': [
        for (final x in satirlar)
          {'product_id': x.urunId, 'ad': x.ad, 'detay': x.detay.isEmpty ? null : x.detay, 'kisi': x.kisi, 'adet': x.adet, 'tutar_minor': x.birim * x.adet},
      ],
    };
    final giden = satirlar.toSet();
    _degis(() {
      s.satirlar.removeWhere(giden.contains);
      for (final x in giden) {
        _sec.remove(x.anahtar);
      }
      if (sepet) s.odenen.clear();
    });
    unawaited(_iptalGonder(kayit));
    return true;
  }

  /// Kayıt arkadan gider; bağlantı yoksa cihazda sırada bekler, sonraki gönderimde yollanır.
  Future<void> _iptalGonder([Map<String, dynamic>? kayit]) async {
    var sira = <Map<String, dynamic>>[];
    try {
      sira = [for (final k in (jsonDecode(_d.tercihOku(_iptalSira) ?? '[]') as List).whereType<Map>()) k.cast<String, dynamic>()];
    } catch (_) {}
    if (kayit != null) sira.add(kayit);
    if (sira.isEmpty) return;
    final kalan = <Map<String, dynamic>>[];
    for (final k in sira.length > 50 ? sira.sublist(sira.length - 50) : sira) {
      try {
        await _api.post('/api/v1/tezgah/iptal', k);
      } on ApiHata catch (e) {
        if (e.kod != 422) kalan.add(k);
      } catch (_) {
        kalan.add(k);
      }
    }
    await _d.tercihYaz(_iptalSira, jsonEncode(kalan));
  }

  String _odemeUyarisi(_Sepet s) =>
      s.alinan > 0 ? 'DİKKAT: bu sepetten ${para(s.alinan)} ödeme alındı ama sipariş gönderilmedi — müşteriye iade edin.' : '';

  /* ───────── ödeme ───────── */

  ({String k, String ad})? get _kart =>
      _yontemler.where((y) => y.k == 'credit_card').firstOrNull ?? _yontemler.where((y) => y.k != 'cash').firstOrNull;

  /// "Ödeme al" penceresi (tezgah/odeme_al_penceresi.dart). Ara ödemeler sepette birikir;
  /// kalan kapanınca TEK sipariş: önceki ödemeler + son ödeme [_ode] ile gider (mali cihaz dahil).
  Future<void> _odemeAlAc() async {
    final s = _aktif;
    if (s.satirlar.isEmpty || !_odemeYetkisi || _gonderiliyor) return;
    if (s.siparisId != null && !await _araEsitle(s)) return;
    if (!mounted || !identical(s, _aktif) || s.satirlar.isEmpty) return;
    // HIZ (2026-12-22, 1.2.183, Cofil "ödeme ekranı geç açılıyor"): pencere AĞ BEKLEMEDEN
    // açılır. Toplam 10 sn'den eskiyse tazeleme arkada sürer; bu arada pencere "hesaplanıyor"
    // sayar ve ödeme tuşu yanıtı bekleyip yeni tutarla devam eder (happy hour sınırı korunur).
    if (_taze == null) {
      final f = _hesapTaze();
      _taze = f;
      unawaited(f.whenComplete(() {
        if (identical(_taze, f)) _taze = null;
        if (mounted) _hesapBildirim.value++;
      }));
    }
    void uyar(String m) => context.bildir2(m, '', hata: true);
    if (_hesaplaniyor) return uyar('Tutar hesaplanıyor, bir saniye…');
    if (_hesapHata != null) return uyar(_hesapHata!);
    if (_kalanTutar <= 0 && s.odenen.isEmpty) return uyar('Ödenecek tutar yok.');
    var urun = false;
    if (_secimSepeti != null) {
      if (_seciliHesaplaniyor) return uyar('Seçilenlerin tutarı hesaplanıyor, bir saniye…');
      if (_seciliHata != null) return uyar(_seciliHata!);
      urun = _odenecek > 0 && _odenecek < _kalanTutar;
    }
    final r = await odemeAlAc(context, _OdemeAlKopru(this), urunModu: urun);
    if (r == null || !mounted || !identical(s, _aktif)) return;
    _degis(_sec.clear);
    // Ara ödemeli sepette önceki parçalar zaten siparişte: yalnız son parça gider.
    final parcalar = [if (s.siparisId == null) for (final o in s.odenen) OdemeAlParca.map(o).gonderim(), if (r.son != null) r.son!.gonderim()];
    if (parcalar.isEmpty) return;
    await _ode('${parcalar.last['method']}', parcalar: parcalar);
  }

  /// Arkada süren ödeme öncesi tazeleme (pencere açıkken "hesaplanıyor").
  Future<void>? _taze;

  /// Pencere açılırken sepet toplamı en çok 10 sn eski olsun (web hesapTaze, happy hour sınırı).
  Future<void> _hesapTaze() async {
    final s = _aktif;
    if (s.satirlar.isEmpty) return;
    final k = _anahtarOf(s);
    final o = _hesapOnbellek[k];
    if (o == null || DateTime.now().difference(o.z).inSeconds < 10) return;
    try {
      final v = (await _api.post('/api/v1/tezgah/hesapla', s.govde()) as Map).cast<String, dynamic>();
      if (!mounted || k != _anahtarOf(_aktif)) return;
      _hesapOnbellek[k] = (h: v, z: DateTime.now());
      setState(() {
        _hesap = v;
        _hesapAnahtar = k;
        _hesapHata = null;
      });
      _hesapBildirim.value++;
    } catch (_) {
      // eski toplamla devam
    }
  }

  /// Tamamı ikram (toplam 0 ₺): ödeme alınmadan baristaya gider (web ikramGonder).
  void _ikramGonder() {
    final s = _aktif;
    if (s.satirlar.isEmpty || _gonderiliyor || _hesaplaniyor || _toplamOf(s) != 0) return;
    if (_hesapHata != null) {
      context.bildir2(_hesapHata!, '', hata: true);
      return;
    }
    _degis(_sec.clear);
    final y = _yontemler.any((y) => y.k == 'cash') ? 'cash' : (_kart?.k ?? 'cash');
    unawaited(_ode(y, parcalar: [
      {'method': y, 'amount_minor': 0, 'tendered_minor': null},
    ]));
  }

  Future<void> _ode(String yontem, {List<Map<String, dynamic>>? parcalar}) async {
    final s = _aktif;
    if (s.satirlar.isEmpty || !_odemeYetkisi || _gonderiliyor || _hesaplaniyor || _seciliHesaplaniyor) return;
    if (_hesapHata != null) {
      context.bildir2('Tutar hesaplanamadı', _hesapHata!, hata: true);
      return;
    }
    final kismi = _secimSepeti;
    if (kismi != null && _seciliHata != null) {
      context.bildir2('Seçilenlerin tutarı hesaplanamadı', _seciliHata!, hata: true);
      return;
    }
    final toplam = _odenecek;
    int? alinan;
    if (!mounted) return;
    if (yontem == 'cash' && parcalar == null) {
      final r = await nakitPenceresi(context, toplam);
      if (r == null) return;
      alinan = r > 0 ? r : null;
    }
    final bu = {'method': yontem, 'amount_minor': toplam, 'tendered_minor': alinan};
    if (kismi != null && parcalar == null && _maliAra) {
      // MALİ CİHAZ: seçilenlerin parası HEMEN siparişe/cihaza (ayrı fiş, seçilen kalemler).
      final adet = {for (final k in kismi.satirlar) k.anahtar: k.adet};
      final tamam = await _araAl(s, OdemeAlParca(method: yontem, tutar: toplam, verilen: alinan, adet: adet));
      _degis(_sec.clear);
      if (tamam && mounted) context.bildir2('${para(toplam)} ${yontem == 'cash' ? 'nakit' : 'kart'} alındı', 'Kalan ${para(math.max(0, _kalanTutar))}');
      return;
    }
    if (kismi != null && parcalar == null) {
      // Seçilenlerin parası alındı → yalnız işaretle; sipariş kalan da ödenince TEK olarak gider.
      _degis(() {
        s.odenen.add({...bu, 'adet': {for (final k in kismi.satirlar) k.anahtar: k.adet}});
        _sec.clear();
      });
      final ustu = alinan != null ? alinan - toplam : 0;
      if (!mounted) return;
      context.bildir2('${para(toplam)} ${yontem == 'cash' ? 'nakit' : 'kart'} alındı',
          [if (ustu > 0) 'Para üstü ${para(ustu)}', 'Kalan ${para(math.max(0, _kalanTutar))} — kalan ödenince sipariş tek fişle gider.'].join(' · '));
      return;
    }
    final araId = s.siparisId;
    final onceki = araId != null ? <Map<String, dynamic>>[] : [for (final o in s.odenen) {'method': o['method'], 'amount_minor': o['amount_minor'], 'tendered_minor': o['tendered_minor']}];
    if (araId != null && (parcalar ?? [bu]).isEmpty) {
      unawaited(_araEsitle(s));
      return;
    }
    if (onceki.isNotEmpty && parcalar == null && toplam <= 0) {
      if (!mounted) return;
      context.bildir2('Toplam değişti', 'Toplam, alınan ödemelerin altına düştü — sepeti kontrol edin.', hata: true);
      return;
    }
    final anahtar = '${DateTime.now().microsecondsSinceEpoch}-${math.Random().nextInt(1 << 30)}';
    final odenenToplam = toplam + s.alinan;
    final asilUye = s.uye;
    final onceOnizleme = ((_hesapGecerli?['sadakat_onizleme'] as List?) ?? const []).whereType<Map>().toList();
    final g = s.govde();
    setState(() => _gonderiliyor = true);
    try {
      final v = (await _api.post('/api/v1/tezgah/tamamla', {
        'kalemler': g['kalemler'],
        if (g['ikram_pin'] != null) 'ikram_pin': g['ikram_pin'],
        'indirim': g['indirim'],
        'sadakat': g['sadakat'],
        'odemeler': parcalar ?? [...onceki, bu],
        'musteri': s.musteri.trim().isEmpty ? null : s.musteri.trim(),
        'nerede': s.nerede,
        'anahtar': anahtar,
        ...(araId == null ? const <String, dynamic>{} : {'siparis_id': araId}),
      }) as Map)
          .cast<String, dynamic>();
      // MALİ CİHAZ (İnPOS GMP3): ödeme cihaza gittiyse sonucu bekle; red → sipariş iptal, sepet kalır.
      final bekleyen = [for (final x in (v['mali_bekleyen'] as List?) ?? const []) (x as num).toInt()];
      // Ara ödemeli siparişte red → sipariş AÇIK kalır (alınmış parçalar korunur), yeniden denenir.
      if (bekleyen.isNotEmpty && !await _maliBekle((v['id'] as num?)?.toInt() ?? 0, bekleyen, acikKalsin: araId != null)) {
        if (araId != null) unawaited(_araEsitle(s));
        return;
      }
      final sadYanit = (v['sadakat'] as Map?)?.cast<String, dynamic>();
      // Üyeli satış: teşekkür sahnesi (güncel damga ızgarası) ~8 sn ekranda kalsın.
      final tesekkurSad = asilUye != null && ((sadYanit?['kartlar'] as List?) ?? const []).isNotEmpty
          ? _musteriSadakat({...asilUye, 'kartlar': sadYanit!['kartlar'], 'puan_minor': sadYanit['puan_minor'] ?? asilUye['puan_minor']}, onceOnizleme, islendi: true)
          : null;
      if (tesekkurSad != null) _tesekkurBitis = DateTime.now().add(const Duration(seconds: 8));
      if (_sepetler.length > 1) {
        await _sepetiKapat(s, sor: false);
      } else {
        _degis(() {
          s.satirlar.clear();
          s.musteri = '';
          s.nerede = 'burada';
          s.ekleriTemizle();
          s.odenen.clear();
          s.araTemizle();
        });
      }
      final sad = (v['sadakat'] as Map?)?.cast<String, dynamic>();
      final kartMetni = [
        for (final k in ((sad?['kartlar'] as List?) ?? const []).whereType<Map>())
          if (((k['hedef'] as num?) ?? 0) > 0) '${k['ad']} ${k['damga']}/${k['hedef']}',
      ].join(' · ');
      final ustu = (v['para_ustu_minor'] as num?)?.toInt() ?? 0;
      _musteri.odendi(odenenToplam, sadakat: tesekkurSad);
      if (mounted) setState(() => _sonSiparis = (id: (v['id'] as num?)?.toInt() ?? 0, baslik: '${v['baslik'] ?? 'Sipariş'}', ustu: ustu));
      if (_stokAcik) unawaited(_stokYukle());
      if (mounted) context.bildir2('${v['baslik']} barista ekranına gönderildi', [if (ustu > 0) 'Para üstü ${para(ustu)}', if (kartMetni.isNotEmpty) 'Sadakat: $kartMetni'].join(' · '));
      unawaited(_siparisYukle());
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Sipariş tamamlanamadı', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _gonderiliyor = false);
    }
  }

  /* ───────── ARA ÖDEME — MALİ CİHAZDA PARÇA HEMEN CİHAZA (2026-12-24, web birebir) ─────────
     İşletme: "1. kişi kart diyince posa gitmiyor, en son gidiyor". Mali cihazlı işletmede
     (ayarlar.mali_ara) ilk ara parçada sipariş sunucuda kurulur (/tezgah/ara-odeme); id sepete
     yazılır (sunucu sepet satırına da yazar). Her ara parça HEMEN cihaza gider (kendi fişi;
     seçilen ürünler o fişte). Red/iptal → parça alınmamış, sipariş açık. Son ödeme
     tamamla(siparis_id) — barista/etiket yalnız orada. Sepet artık kilitli. */
  bool _araKilit() {
    if (_aktif.siparisId == null) return false;
    context.bildir2('Ödeme alınmaya başlandı', 'Sepet artık değiştirilemez. Kalanı alın ya da sepeti boşaltın.', hata: true);
    return true;
  }

  /// Ara parça hatası (Ödeme al penceresi gösterir).
  String? _araHata;

  /// Sunucudaki ara siparişle sepeti eşitle (yenileme / başka tezgâh / gecikmiş cihaz sonucu).
  /// false → pencere açılmasın.
  Future<bool> _araEsitle(_Sepet s) async {
    final id = s.siparisId;
    if (id == null) return true;
    Map<String, dynamic> r;
    try {
      r = (await _api.get('/api/v1/tezgah/$id/ara') as Map).cast<String, dynamic>();
    } on ApiHata catch (e) {
      if (e.kod == 404) {
        _degis(() {
          s.araTemizle();
          s.odenen.clear();
        });
        return true;
      }
      if (mounted) context.bildir2('Sipariş durumu okunamadı', e.mesaj, hata: true);
      return false;
    }
    final durum = '${r['durum']}';
    if (durum == 'cancelled') {
      _degis(() {
        s.araTemizle();
        s.odenen.clear();
      });
      return true;
    }
    if (durum == 'paid' || durum == 'debt_transferred') {
      if (mounted) context.bildir2('Ödeme tamamlanmış', 'Bu sepetin siparişi barista ekranında.');
      if (_sepetler.length > 1) {
        await _sepetiKapat(s, sor: false);
      } else {
        _degis(() {
          s.satirlar.clear();
          s.musteri = '';
          s.nerede = 'burada';
          s.ekleriTemizle();
          s.odenen.clear();
          s.araTemizle();
        });
      }
      unawaited(_siparisYukle());
      return false;
    }
    final odemeler = [for (final o in (r['odemeler'] as List? ?? const []).whereType<Map>()) o.cast<String, dynamic>()];
    final ids = s.kalemIds;
    String? anahtarOf(int kid) {
      for (var i = 0; i < ids.length && i < s.satirlar.length; i++) {
        if (ids[i].contains(kid)) return s.satirlar[i].anahtar;
      }
      return null;
    }

    final eski = {for (final o in s.odenen) if (o['odeme_id'] is num) (o['odeme_id'] as num).toInt(): o};
    _degis(() {
      s.ekstra['siparisToplam'] = (r['toplam_minor'] as num?)?.toInt();
      final yeni = <Map<String, dynamic>>[];
      for (final o in odemeler.where((o) => o['status'] == 'succeeded')) {
        final oid = (o['id'] as num).toInt();
        final e = eski[oid];
        if (e != null) {
          yeni.add(e);
          continue;
        }
        final adet = <String, int>{};
        for (final k in (o['item_ids'] as List? ?? const [])) {
          final a = anahtarOf((k as num).toInt());
          if (a != null) adet[a] = (adet[a] ?? 0) + 1;
        }
        yeni.add({'method': o['method'], 'amount_minor': o['amount_minor'], 'tendered_minor': null, 'adet': adet, 'odeme_id': oid, if (o['mali_yok'] == true) 'mali_yok': true});
      }
      s.odenen
        ..clear()
        ..addAll(yeni);
    });
    final bekleyen = [for (final o in odemeler.where((o) => o['status'] == 'pending')) (o['id'] as num).toInt()];
    if (bekleyen.isNotEmpty && mounted) {
      // Cihazda süren parça (uygulama yeniden açıldı / başka tezgâh): sonucu bekle, yeniden eşitle.
      await maliBeklemeAc(context, odemeIdleri: bekleyen, tutarMinor: (odemeler.firstWhere((o) => o['status'] == 'pending')['amount_minor'] as num?)?.toInt());
      if (!mounted) return false;
      return _araEsitle(s);
    }
    return true;
  }

  /// Ara parçayı sunucuda al (gerekirse siparişi kurar); cihaz sonucu beklenir. true = alındı.
  Future<bool> _araAl(_Sepet s, OdemeAlParca p) async {
    if (_gonderiliyor) return false;
    _araHata = null;
    final g = s.govde();
    final secim = [
      for (final e in p.adet.entries)
        if (e.value > 0 && s.satirlar.indexWhere((x) => x.anahtar == e.key) >= 0) {'i': s.satirlar.indexWhere((x) => x.anahtar == e.key), 'adet': e.value},
    ];
    setState(() => _gonderiliyor = true);
    Map<String, dynamic> r;
    try {
      r = (await _api.post('/api/v1/tezgah/ara-odeme', {
        'kalemler': g['kalemler'],
        if (g['ikram_pin'] != null) 'ikram_pin': g['ikram_pin'],
        'indirim': g['indirim'],
        'sadakat': g['sadakat'],
        'musteri': s.musteri.trim().isEmpty ? null : s.musteri.trim(),
        'nerede': s.nerede,
        'siparis_id': s.siparisId,
        'sepet_no': s.id,
        'anahtar': '${DateTime.now().microsecondsSinceEpoch}-${math.Random().nextInt(1 << 30)}',
        'odeme': {
          'method': p.method,
          'amount_minor': p.tutar,
          'tendered_minor': p.verilen,
          if (p.maliYok) 'mali_yok': true,
          if (secim.isNotEmpty) 'secim': secim,
        },
      }) as Map)
          .cast<String, dynamic>();
    } on ApiHata catch (e) {
      _araHata = e.mesaj;
      if (s.siparisId != null) unawaited(_araEsitle(s));
      return false;
    } finally {
      if (mounted) setState(() => _gonderiliyor = false);
    }
    _degis(() {
      s.ekstra['siparisId'] = (r['siparis_id'] as num).toInt();
      s.ekstra['siparisToplam'] = (r['toplam_minor'] as num?)?.toInt();
      s.ekstra['kalemIds'] = r['kalem_ids'];
    });
    final bekleyen = [for (final x in (r['mali_bekleyen'] as List?) ?? const []) (x as num).toInt()];
    if (bekleyen.isNotEmpty) {
      if (!mounted) return false;
      final m = await maliBeklemeAc(context, odemeIdleri: bekleyen, tutarMinor: p.tutar, yontem: p.method == 'cash' ? 'Nakit' : 'Kart');
      if (m.sonuc != MaliSonuc.basarili) {
        _araHata = m.sonuc == MaliSonuc.red
            ? 'Ödeme alınmadı — yeniden deneyin ya da başka yöntem seçin.'
            : 'Cihaz sonucu bekleniyor — Ödeme al penceresini yeniden açınca sonuç yansır.';
        unawaited(_araEsitle(s));
        return false;
      }
    }
    final oid = ((r['odeme'] as Map?)?['id'] as num?)?.toInt();
    final kayit = p.sepetMap();
    if (oid != null) kayit['odeme_id'] = oid;
    _degis(() => s.odenen.add(kayit));
    return true;
  }

  /// Alınmış ara parçayı sunucuda geri al (yalnız fişe girmemiş parça). true = geri alındı.
  Future<bool> _araGeri(_Sepet s, int odemeId) async {
    final id = s.siparisId;
    if (id == null) return true;
    try {
      await _api.post('/api/v1/tezgah/$id/ara-geri', {'odeme_id': odemeId});
      return true;
    } on ApiHata catch (e) {
      _araHata = e.mesaj;
      return false;
    }
  }

  /// Mali cihaz bekleme penceresi (bekleniyor → başarılı / hata). Red → sipariş iptal, sepet kalır.
  Future<bool> _maliBekle(int siparisId, List<int> idler, {bool acikKalsin = false}) async {
    final r = await maliBeklemeAc(context, odemeIdleri: idler);
    if (r.sonuc == MaliSonuc.red && acikKalsin) return false;
    if (r.sonuc == MaliSonuc.red) {
      try {
        await _api.post('/api/v1/tezgah/$siparisId/mali-iptal', const {});
      } on ApiHata catch (_) {}
      unawaited(_siparisYukle());
      return false;
    }
    return true;
  }

  /* ───────── çizim — web Panel/Tezgah/Index.vue (toparlı görünüm 2026-11-15) birebir ─────────
     Ölçüler web CSS'inden: üst çubuk 42px sade düğmeler, kategori paneli 204px (≥1100) /
     yatay haplar (<1100), ürün ızgarası auto-fill minmax(128px) gap 8, kart görseli 74px,
     sağ panel 420px (≥1100) / 360px; ≤760px tek sütun (uygulamada alt sepet çubuğu). */

  static const _turuncu = Color(0xFFD97706); // web .ub.uyari / stok kritik simgesi
  static const _turuncuKoyu = Color(0xFFB45309); // web .tz-yuy
  static const List<BoxShadow> _golge = [BoxShadow(color: Color(0x0F0F172A), blurRadius: 2, offset: Offset(0, 1))];

  // Stok (web stok.eklenti + stokUyari/stokKritik): üst çubuk düğmesi ve rozeti.
  bool _stokAcik = false;
  int _stokUyari = 0;
  int _stokKritik = 0;

  Future<void> _stokYukle() async {
    try {
      final r = (await _api.get('/api/v1/tezgah/stok') as Map).cast<String, dynamic>();
      final l = (r['kalemler'] as List? ?? const []).whereType<Map>();
      if (!mounted) return;
      setState(() {
        _stokAcik = r['acik'] == true;
        _stokUyari = l.where((k) => k['durum'] != 'iyi').length;
        _stokKritik = l.where((k) => k['durum'] == 'kritik' || k['durum'] == 'bitti').length;
      });
    } catch (_) {}
  }

  // Yazıcılar (web yazici.liste): fiş yazıcısı yoksa üst çubukta turuncu nokta + sepette uyarı.
  bool _yaziciYuklendi = false;
  List<Map<String, dynamic>> _yazicilar = const [];
  /// Fiş yazıcısı da etiket yazıcısı da yoksa uyar (yalnız etiket basan self kafe uyarı görmez).
  bool get _fisUyari =>
      _yaziciYuklendi && !_yazicilar.any((y) => y['fis'] == true || ((y['etiket'] as num?) ?? 0) > 0);

  Future<void> _yaziciYukle() async {
    try {
      final r = (await _api.get('/api/v1/tezgah/yazici') as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _yazicilar = (r['yazicilar'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        _yaziciYuklendi = true;
      });
    } catch (_) {}
  }

  Future<void> _yaziciPaneliAc() async {
    await cekmeceAc<void>(context, baslik: 'Fiş ve etiket', genislik: 680, icerik: (_) => _YaziciPaneli(api: _api, siradaki: _siradaki));
    unawaited(_yaziciYukle());
  }

  // Son gönderilen sipariş (web sonSiparis): sepetin altında "… gönderildi · para üstü" satırı.
  ({int id, String baslik, int ustu})? _sonSiparis;

  Future<void> _sonFisEtiket() async {
    final s = _sonSiparis;
    if (s == null) return;
    await _onizlemeAc(s.id, s.baslik);
  }

  /// Web onizlemeAc: siparişin fişi, barista fişi ve bardak etiketleri + bas düğmeleri.
  Future<void> _onizlemeAc(int id, String baslik) async {
    if (!_yaziciYuklendi) await _yaziciYukle();
    if (!mounted) return;
    await siparisOnizlemePenceresi(context, api: _api, id: id, baslik: baslik, yaziciOzeti: _yaziciOzeti);
  }

  /// Web on-alt .dr: "Fiş: X · Barista: Y · Etiket: Z".
  String get _yaziciOzeti {
    Map<String, dynamic>? ilk(bool Function(Map<String, dynamic>) f) => _yazicilar.where(f).firstOrNull;
    final fis = ilk((y) => y['fis'] == true);
    final haz = ilk((y) => y['hazirlik'] == true);
    final etk = ilk((y) => ((y['etiket'] as num?) ?? 0) > 0);
    return [
      fis != null ? 'Fiş: ${fis['ad']}' : 'Fiş yazıcısı yok',
      haz != null ? 'Barista: ${haz['ad']}' : 'Barista yazıcısı yok (ekranda görünür)',
      etk != null ? 'Etiket: ${etk['ad']}' : 'Etiket: kasa yazıcısı',
    ].join(' · ');
  }

  void _katSec(Object id) => _urunTazele(() {
        _kat = id;
        _secAlt = null;
      }, araTemizle: true);

  /// Kategori düğmesi simgesi: sabit öğe IconData, kategori ise sunucunun `simge`
  /// anahtarı (İşletme yönetimi › Kategoriler'de seçilir, 2026-12-15).
  Widget _katSimge(Object ikon, double boyut, Color renk) =>
      ikon is IconData
          ? Icon(ikon, size: boyut, color: renk)
          // Center ŞART: kutu (40×40) sıkı ölçü verir; SVG ortalanmazsa kutuyu doldurup dev görünüyordu.
          : Center(child: KategoriSimgesi('$ikon', boyut: boyut + 1, renk: renk));

  /// [ikon]: IconData (sabit öğeler) ya da kategori simge anahtarı (String, web ile aynı çizim).
  List<({String ad, Object id, Object ikon, int? adet})> _katOgeleri() {
    final k = _katalog;
    if (k == null) return const [];
    return [
      (ad: 'Sık satılan', id: 'sik', ikon: Icons.trending_up_rounded, adet: null),
      for (final c in _anaKategoriler(k)) (ad: c.ad, id: c.id, ikon: _anaSimge(k, c), adet: _anaAdet(k, c.id)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final g = MediaQuery.sizeOf(context);
    final dar = g.width <= 760; // web @media (max-width: 760px)
    final orta = g.width < 1100; // web @media (max-width: 1100px)
    final alcak = !dar && g.height <= 760; // web (max-height: 760px) and (min-width: 761px)

    // Kategori seçimi yalnız bu alanı kurar (sepet paneli / üst çubuk yeniden kurulmaz).
    final Widget govde = ValueListenableBuilder<int>(
      valueListenable: _urunAlani,
      builder: (_, _, _) => switch (_bicim) {
        'ust' => _ustGovde(g.width),
        'yok' => _izgara(alcak),
        _ => orta
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _katYatay(),
                const SizedBox(height: 10),
                Expanded(child: _izgara(alcak)),
              ])
            : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(width: 236, child: _katDikey()),
                const SizedBox(width: 10),
                Expanded(child: _izgara(alcak)),
              ]),
      },
    );

    final sol = ColoredBox(
      color: Renk.ic,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          OzelGunSerit(tur: SeritTuru.ekranUst, child: _ustCubuk(g.width, dar)),
          const SizedBox(height: 10),
          Expanded(child: govde),
        ]),
      ),
    );

    if (!dar) {
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: sol),
        Container(
          width: orta ? 360 : 420,
          decoration: BoxDecoration(color: Renk.yuzey, border: Border(left: BorderSide(color: Renk.cizgi))),
          child: _sepetPaneli(alcak: alcak),
        ),
      ]);
    }
    // Dar ekran: web sepeti ürünlerin altına koyar; uygulamada alt çubuktan açılır.
    final s = _aktif;
    return Column(children: [
      Expanded(child: sol),
      Material(
        color: Renk.yuzey,
        child: Dokun(
          onTap: () => cekmeceAc<void>(context, baslik: _etiket(s), icerik: (_) => ValueListenableBuilder<int>(valueListenable: _hesapBildirim, builder: (_, _, _) => StatefulBuilder(builder: (_, yen) => _sepetPaneli(yenile: () => yen(() {}))))),
          child: Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
            child: Row(children: [
              Icon(Icons.shopping_bag_outlined, color: Renk.marka),
              const SizedBox(width: 10),
              Text(s.satirlar.isEmpty ? 'Sepet boş' : '${s.adet} ürün', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const Spacer(),
              Text(para(_toplamOf(s)), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(width: 6),
              const Icon(Icons.keyboard_arrow_up_rounded),
            ]),
          ),
        ),
      ),
    ]);
  }

  /* ── üst çubuk (web .tz-ust) ── */

  Widget _ustCubuk(double w, bool dar) {
    final yazili = w >= 1280; // web: .yz etiketleri 1280px altında gizli
    final menu = _ub(ikon: Icons.dashboard_outlined, ipucu: 'Menü — diğer ekranlar', bas: kabukTumuAc);
    final dugmeler = <Widget>[
      if (!dar)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: 'Sıradaki ', style: TextStyle(fontSize: 13, color: Renk.soluk)),
              TextSpan(text: '#$_siradaki', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Renk.yazi)),
            ]),
          ),
        ),
      // Siparişler düğmesi sepet sekmelerinin 4. bölmesine taşındı (web 2026-12-13).
      // Telefonda (≤760px) sepet alt çekmecede kaldığı için üst çubukta da durur.
      if (dar)
        _ub(
          ikon: Icons.assignment_outlined,
          ipucu: 'Hazırlanan siparişler',
          koyu: true,
          vurgu: _siparisler.any((x) => x['durum'] == 'hazir'),
          rozet: _siparisler.where((x) => x['durum'] != 'teslim').length,
          bas: _siparislerCekmecesi,
        ),
      if (_stokAcik)
        _ub(
          ikon: Icons.inventory_2_outlined,
          ipucu: 'Stok — kritik ve azalan hammaddeler',
          ikonRengi: _stokKritik > 0 ? _turuncu : null,
          rozet: _stokUyari,
          bas: () async {
            await _stokAc();
            unawaited(_stokYukle());
          },
        ),
      if (_fireYetkisi)
        _ub(
          ikon: Icons.delete_outline_rounded,
          ipucu: 'Fire — hatalı yapılan ürün, düşen bardak',
          etiket: yazili ? 'Fire' : null,
          bas: () async {
            if (await fireGirisiAc(context)) unawaited(_stokYukle());
          },
        ),
      if (_duzenleYetki)
        _ub(
          ikon: _duzenleModu ? Icons.check_rounded : Icons.edit_outlined,
          ipucu: _duzenleModu ? 'Düzenlemeyi bitir' : 'Ürün, fiyat ve ek ürünleri düzenle',
          etiket: yazili ? (_duzenleModu ? 'Bitti' : 'Düzenle') : null,
          dolu: _duzenleModu,
          bas: () => setState(() => _duzenleModu = !_duzenleModu),
        ),
      _ub(
        ikon: Icons.print_outlined,
        ipucu: 'Fiş ve etiket — yazıcı, önizleme',
        ikonRengi: _fisUyari ? _turuncu : null,
        nokta: _fisUyari,
        bas: _yaziciPaneliAc,
      ),
      // Web: "Müşteri ekranı — ikinci ekranda sepet, fiyat ve toplam" (Windows ikinci
      // monitör / Android çift ekranlı POS). Açıkken vurgulu.
      if (_musteri.destekli)
        ValueListenableBuilder<bool>(
          valueListenable: _musteri.acik,
          // 2026-12-16 (web ile aynı): açıkken simge yeşil, kapalıyken mevcut renk.
          builder: (_, acik, _) => _ub(
            ikon: Icons.desktop_windows_outlined,
            ipucu: acik ? 'Müşteri ekranı açık — kapatmak için dokunun' : 'Müşteri ekranı kapalı — açmak için dokunun',
            ikonRengi: acik ? Renk.basari : null,
            bas: _musteriDegistir,
          ),
        ),
      if (_d.oturum?.operatorVar == true) _ub(ikon: Icons.lock_outline_rounded, ipucu: 'Ekranı kilitle — geri dönmek için PIN gerekir', ikonRengi: Renk.hata, bas: _d.kilitle),
    ];
    final aralikli = <Widget>[
      for (var i = 0; i < dugmeler.length; i++) ...[if (i > 0) const SizedBox(width: 6), dugmeler[i]],
    ];
    if (dar) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [menu, const SizedBox(width: 6), Expanded(child: _araKutusu())]),
        const SizedBox(height: 8),
        SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.only(top: 6, right: 6), child: Row(children: aralikli)),
      ]);
    }
    return Padding(
      padding: const EdgeInsets.only(top: 5, right: 5), // rozetler (-5px) kırpılmasın
      child: Row(children: [
        menu,
        const SizedBox(width: 6),
        Expanded(child: _araKutusu()),
        const SizedBox(width: 6),
        ...aralikli,
      ]),
    );
  }

  /// Web .tz-ust .ub: 42px, köşe 12, sade (kenarsız, hafif gölge), simge 19.
  Widget _ub({
    required IconData ikon,
    required String ipucu,
    String? etiket,
    int rozet = 0,
    bool vurgu = false,
    bool dolu = false,
    bool koyu = false,
    bool nokta = false,
    Color? ikonRengi,
    VoidCallback? bas,
  }) {
    final zemin = dolu ? Renk.marka : (vurgu ? Renk.markaAcik : Renk.yuzey);
    final renk = dolu ? Colors.white : (vurgu ? Renk.marka : (koyu ? Renk.yazi : Renk.soluk));
    final yuvarlak = BorderRadius.circular(12);
    return Tooltip(
      message: ipucu,
      child: Stack(clipBehavior: Clip.none, children: [
        DecoratedBox(
          decoration: BoxDecoration(borderRadius: yuvarlak, boxShadow: _golge),
          child: Material(
            color: zemin,
            borderRadius: yuvarlak,
            child: Dokun(
              borderRadius: yuvarlak,
              onTap: bas,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 42, minHeight: 42, maxHeight: 42),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(ikon, size: 19, color: ikonRengi ?? renk),
                    if (etiket != null) ...[
                      const SizedBox(width: 6),
                      Text(etiket, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: renk)),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        ),
        if (rozet > 0)
          Positioned(
            top: -5,
            right: -5,
            child: Container(
              constraints: const BoxConstraints(minWidth: 18),
              height: 18,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: vurgu ? Renk.marka : Renk.yazi, borderRadius: BorderRadius.circular(999)),
              child: Text('$rozet', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: vurgu ? Colors.white : Renk.yuzey)),
            ),
          ),
        if (nokta)
          Positioned(
            top: 7,
            right: 7,
            child: Container(width: 7, height: 7, decoration: const BoxDecoration(color: _turuncu, shape: BoxShape.circle)),
          ),
      ]),
    );
  }

  /// Web .tz-ara: 42px, kenarsız, hafif gölge; odakta marka kenarı.
  Widget _araKutusu() {
    final dolu = _ara.text.trim().isNotEmpty;
    final kenar = OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.transparent));
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), boxShadow: _golge),
      child: SizedBox(
        height: 42,
        child: TextField(
          controller: _ara,
          onChanged: (_) => setState(() {}),
          style: TextStyle(fontSize: 15, color: Renk.yazi),
          textAlignVertical: TextAlignVertical.center,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: Renk.yuzey,
            hintText: 'Ürün ara (latte, mocha…)',
            hintStyle: TextStyle(fontSize: 15, color: Renk.soluk),
            prefixIcon: Icon(Icons.search_rounded, size: 18, color: Renk.soluk),
            prefixIconConstraints: const BoxConstraints(minWidth: 40),
            suffixIcon: dolu ? IconButton(onPressed: () => setState(_ara.clear), icon: Icon(Icons.close_rounded, size: 16, color: Renk.soluk)) : null,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            border: kenar,
            enabledBorder: kenar,
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.marka)),
          ),
        ),
      ),
    );
  }

  /* ── kategoriler (web .tz-kat) ── */

  Widget _katDikey() {
    final l = _katOgeleri();
    // ALÇAK EKRAN (2026-12-16, Cofil 1366×768): kategoriler sığmıyorsa satırlar
    // 62 px'ten en çok 44 px'e kadar sıkışır (simge/yazı orantılı); yine sığmazsa kayar.
    return LayoutBuilder(builder: (_, k) {
    final n = l.length;
    final bosluk = n > 1 && k.maxHeight.isFinite && (k.maxHeight - 7 * (n - 1)) / n < 62 ? 5.0 : 7.0;
    final pay = k.maxHeight.isFinite && n > 0 ? ((k.maxHeight - bosluk * (n - 1)) / n).floorToDouble() : 62.0;
    final boy = pay.clamp(44.0, 62.0);
    final sik = boy < 62;
    final kutu = sik ? (boy - 16).clamp(28.0, 40.0) : 40.0;
    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: l.length,
      separatorBuilder: (_, _) => SizedBox(height: bosluk),
      itemBuilder: (_, i) {
        final o = l[i];
        final on = _kat == o.id && _ara.text.trim().isEmpty;
        final sekil = RoundedRectangleBorder(borderRadius: BorderRadius.circular(15), side: BorderSide(color: on ? Renk.marka : Renk.cizgi));
        return Material(
          color: on ? Renk.markaAcik : Renk.yuzey,
          shape: sekil,
          child: Dokun(
            customBorder: sekil,
            onTap: () => _katSec(o.id),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: boy),
              child: Padding(
                padding: EdgeInsets.fromLTRB(8, sik ? 6 : 8, 9, sik ? 6 : 8),
                child: Row(children: [
                  Container(
                    width: kutu,
                    height: kutu,
                    decoration: BoxDecoration(color: on ? Renk.marka : Renk.ic, borderRadius: BorderRadius.circular(sik ? 9 : 11)),
                    child: _katSimge(o.ikon, sik ? kutu * .52 : 21, on ? Colors.white : Renk.soluk),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(o.ad, maxLines: sik && boy < 52 ? 1 : 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: sik ? 14 : 14.5, height: 1.2, fontWeight: FontWeight.w700, color: Renk.yazi)),
                  ),
                  const SizedBox(width: 6),
                  if (o.adet != null)
                    Container(
                      constraints: const BoxConstraints(minWidth: 20),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(999)),
                      child: Text('${o.adet}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.soluk)),
                    ),
                ]),
              ),
            ),
          ),
        );
      },
    );
    });
  }

  /// <1100px: yatay haplar (web .tz-kat flex-direction: row; sayı gizli).
  Widget _katYatay() {
    final l = _katOgeleri();
    return SizedBox(
      height: 42,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: l.length,
        separatorBuilder: (_, _) => const SizedBox(width: 7),
        itemBuilder: (_, i) {
          final o = l[i];
          final on = _kat == o.id && _ara.text.trim().isEmpty;
          final sekil = StadiumBorder(side: BorderSide(color: on ? Renk.marka : Renk.cizgi));
          return Material(
            color: on ? Renk.markaAcik : Renk.yuzey,
            shape: sekil,
            child: Dokun(
              customBorder: sekil,
              onTap: () => _katSec(o.id),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(color: on ? Renk.marka : Renk.ic, shape: BoxShape.circle),
                    child: _katSimge(o.ikon, 19, on ? Colors.white : Renk.soluk),
                  ),
                  const SizedBox(width: 11),
                  Text(o.ad, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Renk.yazi)),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }

  /* ── ürün ızgarası (web .tz-izgara / .tz-urun) ── */

  Widget _izgara(bool alcak) {
    if (_yukleniyor) return Center(child: Text('Menü yükleniyor…', style: TextStyle(color: Renk.soluk)));
    final l = _gorunen;
    final bos = _ara.text.trim().isNotEmpty
        ? 'Eşleşen ürün yok.'
        : _katalog == null
            ? 'Menü yüklenemedi.'
            : _bicim == 'yok'
                ? 'Menüde ürün yok.'
                : _kat == 'sik'
                ? 'Henüz satış yok — bir kategori seçin.'
                : 'Bu kategoride ürün yok.';
    // Ekran yönetimi (İşletme yönetimi): bu ekran türünde sütun sayısı seçildiyse o geçer.
    final tur = _ekranTuru;
    return LayoutBuilder(builder: (_, kutu) {
      const bosluk = 8.0;
      // Otomatik = türün SABİT sayısı (konsolda yazan); kart boyutu sayıyı değiştirmez.
      final n = (tur != null && tur.etkinSutun > 0) ? tur.etkinSutun : math.max(1, ((kutu.maxWidth + bosluk) / (128 + bosluk)).floor());
      final satirlar = [for (var i = 0; i < l.length; i += n) l.sublist(i, math.min(i + n, l.length))];
      final kartG = (kutu.maxWidth - (n - 1) * bosluk) / n;
      final hhA = _katalog?.hhAktif ?? const [];
      final ust = <Widget>[if (_duzenleModu) _duzenBandi(), if (hhA.isNotEmpty) _hhBandi(hhA)];
      final kt = _katalog;
      if (kt != null && _bicim == 'sol' && _kat is int && _ara.text.trim().isEmpty && _altVar(kt)) {
        final altlar = _seciliAltlar(kt);
        if (altlar.isNotEmpty) return _izgaraBolumlu(kt, altlar, [hhA.isNotEmpty ? _hhBandi(hhA) : null, _duzenleModu ? _duzenBandi() : null].whereType<Widget>().toList(), n, bosluk, alcak, kartG);
      }
      return ListView.builder(
        padding: const EdgeInsets.only(bottom: 12),
        itemCount: ust.length + (l.isEmpty ? 1 : satirlar.length),
        itemBuilder: (_, i) {
          if (i < ust.length) return Padding(padding: const EdgeInsets.only(bottom: bosluk), child: ust[i]);
          if (l.isEmpty) {
            return Padding(padding: const EdgeInsets.symmetric(vertical: 30), child: Text(bos, textAlign: TextAlign.center, style: TextStyle(color: Renk.soluk)));
          }
          final s = satirlar[i - ust.length];
          return Padding(
            padding: const EdgeInsets.only(bottom: bosluk),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var j = 0; j < n; j++) ...[
                  if (j > 0) const SizedBox(width: bosluk),
                  Expanded(child: j < s.length ? _urunKarti(s[j], alcak, kartG) : const SizedBox.shrink()),
                ],
              ]),
            ),
          );
        },
      );
    });
  }

  /// "Üstte kategori" biçimi: masa sipariş ekranının ORTAK kategori şeritleri + ürün ızgarası
  /// (urun_izgarasi.dart). Arama, Happy Hour ve düzenleme bandı tezgâhınki.
  Widget _ustGovde(double ekranG) {
    if (_yukleniyor) return Center(child: Text('Menü yükleniyor…', style: TextStyle(color: Renk.soluk)));
    final k = _katalog;
    final ara = _ara.text.trim().isNotEmpty;
    final tur = _ekranTuru;
    final hhA = k?.hhAktif ?? const [];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (k != null)
        KategoriSeritleri(
          anaKategoriler: _anaKategoriler(k),
          altKategoriler: ara || _ustAna == 0 ? const [] : _seciliAltlar(k, _ustAna),
          ana: ara ? -1 : _ustAna,
          alt: _ustAlt,
          yatay: 0,
          tekSatir: true,
          simge: (c, r) => KategoriSimgesi(_anaSimge(k, c), boyut: 18, renk: r),
          anaSec: (id) => _urunTazele(() {
            _ustAna = id;
            _ustAlt = 0;
          }, araTemizle: true),
          altSec: (id) => _urunTazele(() => _ustAlt = id),
        ),
      const SizedBox(height: 8),
      Expanded(
        child: UrunIzgarasi(
          key: ValueKey('ust-$_ustAna-$_ustAlt'),
          urunler: k == null ? const [] : _ustUrunler(k),
          katalogVar: k != null,
          ekranGenisligi: ekranG,
          sutun: tur?.sutun ?? 0,
          kanal: 'pickup',
          gorselli: tur?.gorsel != 'gizle',
          boyut: (tur == null || tur.boyut == 'oto') ? null : tur.boyut,
          renkler: {for (final c in k?.kategoriler ?? const <Kategori>[]) c.id: c.renk},
          hepEtkin: _duzenleModu,
          yatay: 0,
          ust: [if (_duzenleModu) _duzenBandi(), if (hhA.isNotEmpty) _hhBandi(hhA, ince: true)],
          bas: _urunDokun,
        ),
      ),
    ]);
  }

  /// Web tasarım C: yapışkan alt kategori çip şeridi + başlıklı bölümler (yapışkan başlıklar).
  Widget _izgaraBolumlu(Katalog k, List<Kategori> altlar, List<Widget> ust, int n, double bosluk, bool alcak, double kartG) {
    final bolumler = _bolumler(k, _kat as int);
    Widget satir(List<Urun> s) => Padding(
          padding: EdgeInsets.only(bottom: bosluk),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var j = 0; j < n; j++) ...[
                if (j > 0) SizedBox(width: bosluk),
                Expanded(child: j < s.length ? _urunKarti(s[j], alcak, kartG) : const SizedBox.shrink()),
              ],
            ]),
          ),
        );
    return NotificationListener<ScrollNotification>(
      onNotification: _izgaraKaydi,
      child: CustomScrollView(
        key: ValueKey('altc-$_kat'),
        controller: _izKay,
        slivers: [
          SliverPersistentHeader(pinned: true, delegate: _SabitBaslik(_altSeritY, _altSerit(k, altlar))),
          for (final w in ust) SliverToBoxAdapter(child: Padding(padding: EdgeInsets.only(bottom: bosluk), child: w)),
          for (final b in bolumler) ...[
            SliverToBoxAdapter(child: SizedBox(key: _bolumAnahtari.putIfAbsent(b.id, GlobalKey.new), height: 0)),
            SliverMainAxisGroup(slivers: [
              SliverPersistentHeader(pinned: true, delegate: _SabitBaslik(38, _bolumBasligi(b.ad, b.urunler.length))),
              SliverToBoxAdapter(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var i = 0; i < b.urunler.length; i += n) satir(b.urunler.sublist(i, math.min(i + n, b.urunler.length))),
                ]),
              ),
            ]),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
        ],
      ),
    );
  }

  /// Web .tz-altkat.t-C: Tümü + alt kategoriler; seçili = koyu dolgu.
  Widget _altSerit(Katalog k, List<Kategori> altlar) {
    final l = <({int? id, String ad})>[(id: null, ad: 'Tümü'), for (final a in altlar) (id: a.id, ad: a.ad)];
    return ColoredBox(
      color: Renk.ic,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: l.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) {
            final o = l[i];
            final on = _secAlt == o.id;
            final sekil = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
            return Semantics(
              button: true,
              selected: on,
              child: Material(
                color: on ? Renk.yazi : Colors.transparent,
                shape: sekil,
                child: Dokun(
                  customBorder: sekil,
                  onTap: () => _altSec(o.id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Center(
                      widthFactor: 1,
                      child: Text(o.ad, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: on ? Renk.yuzey : Renk.soluk)),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Web .tz-bolum: ad + "N ürün" + ince çizgi.
  Widget _bolumBasligi(String ad, int adet) => ColoredBox(
        color: Renk.ic,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 7),
          child: LayoutBuilder(builder: (_, k) => Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: k.maxWidth * .7),
              child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: -.15, color: Renk.yazi)),
            ),
            const SizedBox(width: 8),
            Text('$adet ürün', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Renk.soluk)),
            const SizedBox(width: 12),
            Expanded(child: Container(height: 1, color: Renk.cizgi)),
          ])),
        ),
      );

  /// Web .tz-hh: geçerli Happy Hour kuralları (sunucu katalog katmanı).
  /// [ince]: "Üstte kategori" biçiminde ~29 px (web ile aynı).
  Widget _hhBandi(List<Map<String, dynamic>> l, {bool ince = false}) => Container(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: ince ? 5 : 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: const LinearGradient(colors: [Color(0xFFFEF3C7), Color(0xFFFDE68A)]),
        ),
        child: Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          const Icon(Icons.auto_awesome_rounded, size: 16, color: Color(0xFF78350F)),
          const Text('Happy Hour', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF78350F))),
          for (final a in l)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .6), borderRadius: BorderRadius.circular(99)),
              child: Text('${a['ad']} · ${a['bitis']}’e kadar', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF78350F))),
            ),
        ]),
      );

  Widget _duzenBandi() => Container(
        padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
        decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(14), border: Border.all(color: Renk.marka)),
        child: Row(children: [
          Icon(Icons.edit_outlined, size: 17, color: Renk.marka),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Düzenleme açık. ', style: TextStyle(fontWeight: FontWeight.w800)),
                const TextSpan(text: 'Fiyatını, görselini ya da adını değiştirmek istediğiniz ürüne dokunun.'),
              ]),
              style: TextStyle(fontSize: 13.5, color: Renk.marka),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Renk.marka,
              backgroundColor: Renk.yuzey,
              side: BorderSide(color: Renk.marka),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: _ekAc,
            icon: const Icon(Icons.water_drop_outlined, size: 16),
            label: const Text('Ek ürünler · şurup · süt · shot', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
      );

  /// Web .tz-urun .urz: turuncu zemin, beyaz yazı (açık/koyu temada aynı). [kose]: kartın sağ üst
  /// köşesine yaslı sekme (sol alt yuvarlak; düzenlemede alt iki köşe); değilse satır içi hap (görselsiz düzen).
  Widget _urunRozeti(String metin, {required bool kose}) => Container(
        padding: const EdgeInsets.fromLTRB(10, 4, 9, 4),
        decoration: BoxDecoration(
          color: const Color(0xFFEA580C),
          borderRadius: !kose
              ? BorderRadius.circular(999)
              : _duzenleModu
                  ? const BorderRadius.vertical(bottom: Radius.circular(10))
                  : const BorderRadius.only(bottomLeft: Radius.circular(10)),
        ),
        child: Text(metin, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, height: 1.25, fontWeight: FontWeight.w800, letterSpacing: .42, color: Colors.white)),
      );

  Widget _gorselYedek(double ikon) => Container(color: Renk.ic, alignment: Alignment.center, child: Icon(Icons.local_cafe_outlined, size: ikon, color: Renk.soluk));

  /// İşletme yönetimi › Ekran yönetimi: bu cihazın ekran türü için ayar (yoksa null).
  EkranTuru? get _ekranTuru => _d.oturum?.ekranTuru(MediaQuery.sizeOf(context).width);

  Widget _urunKarti(Urun u, bool alcak, double kartG) {
    assert(() {
      TezgahEkrani.kartKurulum++;
      return true;
    }());
    final tur = _ekranTuru;
    final boyut = tur?.boyut ?? 'oto';
    final gorselsiz = tur?.gorsel == 'gizle';
    // GÖRSEL ORANI (2026-12-27): sabit yükseklik geniş kartta kare ürün fotoğrafını üstten/alttan
    // kesiyordu (büyük boy, 3–4 sütun). Yükseklik kart GENİŞLİĞİyle orantılı; eski sabitler taban.
    final taban = switch (boyut) { 'komp' => alcak ? 46.0 : 52.0, 'normal' => alcak ? 56.0 : 62.0, 'buyuk' => alcak ? 88.0 : 100.0, _ => alcak ? 64.0 : 74.0 };
    // Ürün fotoğrafları kare: büyük boy 1:1 (hiç kesilmez), otomatik ~1:0.85, normal 4:3, kompakt 16:10.
    final oran = switch (boyut) { 'komp' => .62, 'normal' => .75, 'buyuk' => 1.0, _ => .85 } * (alcak ? .88 : 1);
    final gorselY = (kartG.isFinite ? kartG * oran : taban).clamp(taban, alcak ? 320.0 : 440.0).roundToDouble();
    final adY = switch (boyut) { 'komp' => 13.5, 'buyuk' => 17.5, _ => 15.0 }; // 2026-12-27 bir kademe büyük
    final fiyatY = switch (boyut) { 'komp' => 13.0, 'buyuk' => 15.5, _ => 14.0 };
    final eylemY = switch (boyut) { 'komp' => 32.0, 'buyuk' => 46.0, _ => 38.0 };
    final boylar = u.varyantlar;
    final fiyat = boylar.isNotEmpty ? para(boylar.map((v) => v.fiyat).reduce(math.min)) : para(u.fiyat);
    final pasif = !u.mevcut && !_duzenleModu;
    final hhF = _katalog?.hhFiyat(u);
    final gorsel = u.gorsel;

    Widget alt(Widget icerik, VoidCallback? bas) => Expanded(
          child: Material(
            color: Renk.yuzey,
            child: Dokun(onTap: pasif ? null : bas, child: Center(child: icerik)),
          ),
        );

    final eylem = (_duzenleModu || boylar.length <= 1)
        ? [
            alt(
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(_duzenleModu ? Icons.edit_outlined : Icons.add_rounded, size: 15, color: Renk.soluk),
                const SizedBox(width: 5),
                Text(_duzenleModu ? 'Düzenle' : 'Ekle', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.soluk)),
              ]),
              () => _urunDokun(u),
            ),
          ]
        : [
            for (var i = 0; i < boylar.length; i++) ...[
              if (i > 0) Container(width: 1, color: Renk.cizgi),
              alt(
                _boySimgesi(boylar[i].ad) == null
                    // 4+ boy dar kartta ("Adaç" kırılıyordu): tek satır, sığmazsa küçülür.
                    ? FittedBox(fit: BoxFit.scaleDown, child: Text(_kisaBoy(boylar[i].ad), maxLines: 1, softWrap: false, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi)))
                    // Bardak / Fincan: kısaltma ("Bard") yerine simge + tam ad; sığmazsa küçülür.
                    : Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            KategoriSimgesi(_boySimgesi(boylar[i].ad)!, boyut: 15, renk: Renk.yazi),
                            const SizedBox(width: 4),
                            Text(boylar[i].ad, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.yazi)),
                          ]),
                        ),
                      ),
                () => _boyDokun(u, boylar[i]),
              ),
            ],
          ];

    final kart = Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.cizgi)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Material(
            color: Colors.transparent,
            child: Dokun(
              onTap: pasif ? null : () => _urunDokun(u),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  if (gorselsiz) const SizedBox(height: 4) else SizedBox(
                    height: gorselY,
                    child: Stack(fit: StackFit.expand, children: [
                      if (gorsel == null) _gorselYedek(30) else UrunGorseli(gorsel, yedek: _gorselYedek(30), onbellekGenislik: 320),
                      if (!u.mevcut)
                        Positioned(
                          left: 6,
                          top: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: Renk.hata, borderRadius: BorderRadius.circular(999)),
                            child: const Text('Tükendi', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                          ),
                        ),
                      // Ürün etiketi (web .urz): kartın sağ üst köşesine yaslı turuncu sekme; düzenlemede kalem rozetine yer açar.
                      if (u.rozet != null)
                        Positioned(
                          right: _duzenleModu ? 38 : 0,
                          top: 0,
                          left: 12,
                          child: Align(alignment: Alignment.topRight, child: _urunRozeti(u.rozet!, kose: true)),
                        ),
                    ]),
                  ),
                  if (gorselsiz && u.rozet != null) Padding(padding: const EdgeInsets.fromLTRB(9, 2, 9, 0), child: Align(alignment: Alignment.center, child: _urunRozeti(u.rozet!, kose: false))),
                  const SizedBox(height: 5),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    child: Text(u.ad, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: adY, height: 1.25, fontWeight: FontWeight.w800, color: Renk.yazi)),
                  ),
                  if (gorselsiz && !u.mevcut)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      child: Text('Tükendi', textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.hata)),
                    ),
                  const SizedBox(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    child: hhF == null
                        ? Text('$fiyat${boylar.length > 1 ? '’den' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: fiyatY, fontWeight: FontWeight.w700, color: Renk.marka))
                        : Text.rich(
                            TextSpan(children: [
                              TextSpan(text: '${para(hhF.l)} ', style: TextStyle(fontSize: fiyatY - 1.5, fontWeight: FontWeight.w500, color: Renk.soluk, decoration: TextDecoration.lineThrough)),
                              TextSpan(text: '${para(hhF.f)}${boylar.length > 1 ? '’den' : ''} '),
                              const WidgetSpan(
                                alignment: PlaceholderAlignment.middle,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(color: Color(0xFFF59E0B), borderRadius: BorderRadius.all(Radius.circular(6))),
                                  child: Padding(padding: EdgeInsets.symmetric(horizontal: 5, vertical: 1), child: Text('HH', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white))),
                                ),
                              ),
                            ]),
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: fiyatY, fontWeight: FontWeight.w700, color: _turuncuKoyu),
                          ),
                  ),
                ]),
              ),
            ),
          ),
        ),
        Container(height: 1, color: Renk.cizgi),
        SizedBox(height: eylemY, child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: eylem)),
      ]),
    );

    return Opacity(
      opacity: pasif ? .5 : 1,
      child: Stack(children: [
        Positioned.fill(child: kart),
        if (_duzenleModu)
          Positioned(
            right: 6,
            top: 6,
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(color: Renk.marka, shape: BoxShape.circle),
              child: const Icon(Icons.edit_outlined, size: 13, color: Colors.white),
            ),
          ),
        // IntrinsicHeight için ölçü taşıyan görünmez kopya (Positioned.fill boyut vermez).
        IgnorePointer(child: Opacity(opacity: 0, child: kart)),
      ]),
    );
  }

  /* ── sağ panel: sepetler (web .tz-sag) ── */

  Widget _sepetPaneli({VoidCallback? yenile, bool alcak = false}) {
    assert(() {
      TezgahEkrani.sepetKurulum++;
      return true;
    }());
    final s = _aktif;
    void tazele(VoidCallback f) {
      _degis(f);
      yenile?.call();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sekmeler(tazele),
      _musteriAlani(s, tazele, alcak),
      if (_sadakatVar || _indirimVar) _eklerSatiri(s, tazele),
      Expanded(child: _sepetListesi(s, tazele)),
      if (_caprazSerit != null && _caprazSerit!.sepetId == _aktifId && s.satirlar.isNotEmpty) _caprazSeridi(yenile),
      if (_sonSiparis != null) _sonSatiri(),
      if (_fisUyari) _fisUyariSatiri(),
      _altBolum(s, tazele, alcak),
    ]);
  }

  /// Web .tz-ekler: Sadakat (üye · ödül · puan) + İndirim (hazır · elle) düğmeleri.
  Widget _eklerSatiri(_Sepet s, void Function(VoidCallback) tazele) {
    Widget d(IconData ikon, String bas, String alt, bool on, VoidCallback f) => Expanded(
          child: Material(
            color: on ? Renk.markaAcik : Renk.yuzey,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: on ? Renk.marka : Renk.cizgi)),
            child: Dokun(
              borderRadius: BorderRadius.circular(12),
              onTap: f,
              child: SizedBox(
                height: 46,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(children: [
                    Icon(ikon, size: 16, color: on ? Renk.marka : Renk.soluk),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(bas, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.yazi)),
                        Text(alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: on ? Renk.marka : Renk.soluk)),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        );
    final uye = s.uye;
    final odul = uye == null ? null : ((uye['oduller'] as List?) ?? const []).whereType<Map>().where((o) => o['id'] == s.odulId).firstOrNull;
    final kartlar = uye == null
        ? ''
        : [
            for (final k in ((uye['kartlar'] as List?) ?? const []).whereType<Map>())
              if (((k['hedef'] as num?) ?? 0) > 0) '${k['ad']} ${k['damga']}/${k['hedef']}',
          ].join(' · ');
    // 1.2.206 (web .tz-serit, 2026-12-27 Cofil): İndirim yokken Sadakat tek kalınca
    // tüm satıra yayılan kutu yerine ince şerit — solda durum, sağda "Üye bul".
    if (_sadakatVar && !_indirimVar) {
      final on = uye != null;
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
        child: Material(
          key: const ValueKey('tz-sadakat-serit'),
          color: on ? Renk.markaAcik : Renk.ic,
          borderRadius: BorderRadius.circular(12),
          child: Dokun(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _sadakatAc(tazele),
            child: SizedBox(
              height: 42,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 6, 0),
                child: Row(children: [
                  Icon(Icons.card_giftcard_rounded, size: 16, color: on ? Renk.marka : Renk.soluk),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: on ? '${uye['ad']}' : 'Sadakat', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.yazi)),
                        TextSpan(
                          text: '  ${on ? (odul != null ? '${odul['ad']}' : (kartlar.isEmpty ? 'Sadakat üyesi' : kartlar)) : 'ödül · puan'}',
                          style: TextStyle(fontSize: 11.5, color: on ? Renk.marka : Renk.soluk),
                        ),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: on ? Renk.marka : Renk.yuzey,
                      borderRadius: BorderRadius.circular(9),
                      boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1))],
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(on ? 'Değiştir' : 'Üye bul', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: on ? Renk.durumUstu : Renk.marka)),
                      const SizedBox(width: 2),
                      Icon(Icons.chevron_right_rounded, size: 16, color: on ? Renk.durumUstu : Renk.marka),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
      child: Row(children: [
        if (_sadakatVar)
          d(Icons.card_giftcard_rounded, uye == null ? 'Sadakat' : '${uye['ad']}',
              uye == null ? 'Üye bul · ödül · puan' : (odul != null ? '${odul['ad']}' : (kartlar.isEmpty ? 'Sadakat üyesi' : kartlar)), uye != null, () => _sadakatAc(tazele)),
        if (_sadakatVar && _indirimVar) const SizedBox(width: 6),
        if (_indirimVar) d(Icons.percent_rounded, 'İndirim', s.indirim == null ? 'Hazır indirimler' : '${s.indirim!['ad'] ?? ''}', s.indirim != null, () => _indirimAc(tazele)),
      ]),
    );
  }

  /// Web .tz-sekmeler v2 (2026-12-16): kart dili — 12 px köşe, tam ince kenarlık;
  /// en çok 2 sepet (+ yeni), 3. sütunda Siparişler (beyaz zemin, mor kenar,
  /// koyu mor simge kutusu + sayaç; hazırda yeşil).
  Widget _sekmeler(void Function(VoidCallback) tazele) {
    const yk = BorderRadius.all(Radius.circular(12));
    Widget sekme(_Sepet s) {
      final on = s.id == _aktifId;
      return Material(
        color: on ? Renk.yuzey : Renk.ic,
        shape: RoundedRectangleBorder(borderRadius: yk, side: BorderSide(color: on ? Renk.marka : Renk.cizgi)),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          Dokun(
            key: ValueKey('sepet-sekme-${s.id}'),
            onTap: () => tazele(() => _aktifId = s.id),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 24, 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                  Text(_etiket(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: on ? Renk.yazi : Renk.soluk)),
                  Text(s.satirlar.isEmpty ? 'boş' : para(_toplamOf(s)), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: on ? Renk.yazi : Renk.soluk)),
                ]),
              ),
            ),
          ),
          if (_sepetler.length > 1)
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              child: Center(
                child: Tooltip(
                  message: 'Sepeti kapat',
                  child: Material(
                    color: Colors.transparent,
                    child: Dokun(
                      key: ValueKey('sepet-kapat-${s.id}'),
                      borderRadius: BorderRadius.circular(6),
                      onTap: () async {
                        await _sepetiKapat(s);
                        tazele(() {});
                      },
                      child: SizedBox(width: 24, height: 24, child: Icon(Icons.close_rounded, size: 14, color: Renk.soluk)),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
    }

    final hazir = _siparisler.where((x) => x['durum'] == 'hazir').length;
    final acik = _siparisler.where((x) => x['durum'] != 'teslim').length;
    final sayac = hazir > 0 ? hazir : acik;
    final yesil = hazir > 0;
    final siparisler = Material(
      color: Renk.yuzey,
      shape: RoundedRectangleBorder(
        borderRadius: yk,
        side: BorderSide(color: yesil ? Renk.basari : Color.lerp(Renk.cizgi, Renk.marka, .45)!),
      ),
      child: Dokun(
        key: const ValueKey('sepet-siparisler'),
        borderRadius: yk,
        onTap: _siparislerCekmecesi,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(children: [
              Stack(clipBehavior: Clip.none, children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Renk.marka, Color.lerp(Renk.marka, Colors.black, .25)!]),
                  ),
                  child: const Icon(Icons.assignment_turned_in_outlined, size: 17, color: Colors.white),
                ),
                if (sayac > 0)
                  Positioned(
                    top: -6,
                    right: -7,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 18),
                      height: 18,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: yesil ? const Color(0xFF16A34A) : const Color(0xFFF59E0B),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Renk.yuzey, width: 2),
                      ),
                      alignment: Alignment.center,
                      child: Text('$sayac', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white, height: 1)),
                    ),
                  ),
              ]),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('Siparişler', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Renk.yazi)),
                  Text(hazir > 0 ? '$hazir hazır' : (acik > 0 ? '$acik açık' : 'tümü'),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: yesil ? Renk.basari : Renk.soluk)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
    final yeni = Align(
      alignment: Alignment.centerLeft,
      child: Tooltip(
        message: 'Yeni sipariş (sıradaki müşteri)',
        child: CustomPaint(
          painter: _KesikKenar(renk: Renk.marka, yaricap: 12),
          child: Material(
            color: Renk.markaAcik,
            borderRadius: yk,
            child: Dokun(
              borderRadius: yk,
              onTap: () {
                _yeniSepet();
                tazele(() {});
              },
              child: SizedBox(width: 44, height: 44, child: Icon(Icons.add_rounded, size: 18, color: Renk.marka)),
            ),
          ),
        ),
      ),
    );
    final hucreler = <Widget>[
      // Eski oturumdan 2'den fazla sepet geldiyse hepsi görünür kalır (yalnız yenisi açılmaz).
      for (final s in _sepetler) sekme(s),
      if (_sepetler.length < _sepetMax) yeni,
    ];
    while (hucreler.length < 2) {
      hucreler.add(const SizedBox.shrink());
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final h in hucreler) ...[Expanded(child: h), const SizedBox(width: 6)],
          Expanded(child: ConstrainedBox(constraints: const BoxConstraints(minWidth: 136), child: siparisler)),
        ]),
      ),
    );
  }

  /* ───────── ürün bazında kişi adı (web 2026-12-13) ───────── */

  /// Sepetteki önerilecek isimler: müşteri adı + satırlarda kullanılan isimler (tekil).
  List<String> get _kisiListesi {
    final l = <String>[];
    for (final a in [_aktif.musteri, ..._aktif.satirlar.map((x) => x.kisi ?? '')]) {
      final t = a.trim();
      if (t.isNotEmpty && !l.any((y) => _kucuk(y) == _kucuk(t))) l.add(t);
    }
    return l;
  }

  static String _kucuk(String t) => t.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();

  /// Satırın altındaki "İsim" düğmesi — dokun → isim yaz (bardağa/etikete yazılır).
  Widget _kisiCipi(_Satir x, void Function(VoidCallback) tazele) {
    final var_ = (x.kisi ?? '').isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Tooltip(
        message: var_ ? 'Bu ürün ${x.kisi} için — değiştir' : 'Bu ürüne isim yaz (bardağa yazılır)',
        child: Material(
          color: var_ ? Renk.markaAcik : Renk.ic,
          shape: StadiumBorder(side: BorderSide(color: var_ ? Renk.markaKenar : Renk.cizgi)),
          child: Dokun(
            key: ValueKey('kisi-${x.anahtar}'),
            customBorder: const StadiumBorder(),
            onTap: () => _kisiAc(x, tazele),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.person_outline_rounded, size: 13, color: var_ ? Renk.marka : Renk.soluk),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(var_ ? x.kisi! : 'İsim',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: var_ ? Renk.marka : Renk.soluk)),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _kisiAc(_Satir x, void Function(VoidCallback) tazele) async {
    if (_araKilit()) return;
    if (_aktif.odenenAdet(x.anahtar) > 0) {
      context.bildir2('Değiştirilemez', 'Ödemesi alınmış ürünün sahibi değiştirilemez.', hata: true);
      return;
    }
    final oneriler = _kisiListesi;
    final d = TextEditingController(text: x.kisi ?? '');
    final sonuc = await pencereAc<String>(
      context: context,
      builder: (c) {
        void bitir([String? v]) => Navigator.of(c).pop((v ?? d.text).trim());
        return AlertDialog(
          title: const Text('Bu ürün kimin?'),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${x.ad}${x.detay.isNotEmpty ? ' · ${x.detay}' : ''}', style: TextStyle(fontSize: 13, color: Renk.soluk)),
              const SizedBox(height: 10),
              KlavyeliAlan(
                key: const ValueKey('kisi-alan'),
                controller: d,
                autofocus: true,
                maxLength: 40,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => bitir(),
                decoration: const InputDecoration(hintText: 'ör. Can', counterText: '', prefixIcon: Icon(Icons.person_outline_rounded)),
              ),
              if (oneriler.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final o in oneriler)
                    ActionChip(label: Text(o), onPressed: () => bitir(o)),
                ]),
              ],
            ]),
          ),
          actions: [
            if ((x.kisi ?? '').isNotEmpty) TextButton(onPressed: () => bitir(''), child: const Text('İsmi kaldır')),
            TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Vazgeç')),
            FilledButton(onPressed: bitir, child: const Text('Tamam')),
          ],
        );
      },
    );
    EkranKlavyesi.kapat();
    if (sonuc == null || !mounted) return;
    var t = sonuc.length > 40 ? sonuc.substring(0, 40) : sonuc;
    final var_ = _kisiListesi.where((y) => _kucuk(y) == _kucuk(t)).firstOrNull;
    if (var_ != null) t = var_;
    tazele(() => _satirKisi(x, t));
  }

  /// Satırın sahibini değiştirir (web satirKisi); satırlar birleşmez.
  void _satirKisi(_Satir x, String ad) {
    final s = _aktif;
    if (s.odenenAdet(x.anahtar) > 0) return;
    final yeni = ad.isEmpty ? null : ad;
    final p = x.anahtar.split('|');
    final anahtar = [...p.take(4), yeni ?? '', p.length > 5 ? p[5] : _tekil()].join('|');
    _degis(() {
      // Satırlar birleşmez (her adet ayrı); yalnız sahibi değişir.
      final i = s.satirlar.indexOf(x);
      if (i < 0) return;
      s.satirlar[i] = _Satir(
          anahtar: anahtar, urunId: x.urunId, ad: x.ad, gorsel: x.gorsel, varyantId: x.varyantId, secenekler: x.secenekler, detay: x.detay, adet: x.adet, not: x.not, birim: x.birim, kisi: yeni, ikram: x.ikram, ekstra: {...x.ekstra});
      _sec.remove(x.anahtar);
    });
  }

  /// Web .tz-musteri (2026-12-15): sipariş başına ad kaldırıldı (isim ürün satırında);
  /// yerine işletme logosu ortalı + Al-götür / Burada bölmeli düğme.
  Widget _musteriAlani(_Sepet s, void Function(VoidCallback) tazele, bool alcak) {
    final o = _d.oturum;
    final logo = o?.isletmeLogo;
    final isim = o?.isletme ?? '';
    final kare = alcak ? 54.0 : 64.0;
    final harf = Container(
      width: kare,
      height: kare,
      alignment: Alignment.center,
      color: const Color(0x2EFFFFFF),
      child: Text(isim.trim().isEmpty ? 'B' : isim.trim().substring(0, 1).toUpperCase(),
          style: TextStyle(fontSize: alcak ? 24 : 28, fontWeight: FontWeight.w800, color: Colors.white)),
    );
    // Web .tz-logo: marka degradesi, beyaz çerçeveli logo, karşılama + işletme adı.
    // 2026-12-16: canlı kart (parıltı geçişi, nefes alan logo, dönen karşılama).
    final ad = CanliLogoKarti(
      isim: isim,
      kare: kare,
      logo: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xE6FFFFFF), width: 2),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 8, offset: Offset(0, 2))],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: logo == null ? harf : SizedBox(width: kare, height: kare, child: IsletmeLogosu(api: _api, yol: logo, yedek: harf)),
        ),
      ),
    );

    Widget segDugme(String k, IconData ikon, String etiket, {required bool genis}) {
      final on = s.nerede == k;
      final d = DecoratedBox(
        decoration: BoxDecoration(
          color: on ? Renk.yuzey : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: on ? const [BoxShadow(color: Color(0x1F000000), blurRadius: 3, offset: Offset(0, 1))] : null,
        ),
        child: Dokun(
          borderRadius: BorderRadius.circular(9),
          onTap: () => tazele(() => s.nerede = k),
          child: SizedBox(
            height: alcak ? 36 : 40,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: genis ? 0 : 9),
              child: Row(mainAxisSize: genis ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(ikon, size: 15, color: on ? Renk.yazi : Renk.soluk),
                const SizedBox(width: 6),
                Text(etiket, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: on ? Renk.yazi : Renk.soluk)),
              ]),
            ),
          ),
        ),
      );
      return genis ? Expanded(child: d) : d;
    }

    Widget seg({required bool genis}) => Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
          child: Row(mainAxisSize: genis ? MainAxisSize.max : MainAxisSize.min, children: [
            segDugme('burada', Icons.local_cafe_outlined, 'Burada', genis: genis),
            segDugme('paket', Icons.inventory_2_outlined, 'Al-götür', genis: genis),
          ]),
        );

    // Web ile aynı: kart her ekranda tam genişlik, Al-götür/Burada altında.
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [ad, const SizedBox(height: 8), seg(genis: true)]),
    );
  }

  /// Web .tz-sepet: avatar (görsel/fincan) + ad/ayrıntı, kare −/+ düğmeleri, satır tutarı.
  Widget _sepetListesi(_Sepet s, void Function(VoidCallback) tazele) {
    if (s.satirlar.isEmpty) {
      return ListView(padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 36), children: [
        Icon(Icons.local_cafe_outlined, size: 30, color: Renk.soluk),
        const SizedBox(height: 10),
        Text('Sepet şu anda boş', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Renk.yazi)),
        const SizedBox(height: 4),
        Text('Eklemek için soldaki ürünlere dokunun.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.5, color: Renk.soluk)),
      ]);
    }

    Widget kare(IconData ikon, String ipucu, VoidCallback bas) => Tooltip(
          message: ipucu,
          child: Material(
            color: Renk.yuzey,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: Renk.cizgi)),
            child: Dokun(
              borderRadius: BorderRadius.circular(10),
              onTap: bas,
              child: SizedBox(width: 38, height: 38, child: Icon(ikon, size: 15, color: Renk.yazi)),
            ),
          ),
        );

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: s.satirlar.length,
      itemBuilder: (_, i) {
        final x = s.satirlar[i];
        final u = _katalog?.urun(x.urunId);
        final gorsel = x.gorsel ?? u?.gorsel;
        final secN = _secim[x.anahtar] ?? 0;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedContainer(
            duration: Hareket.sure(const Duration(milliseconds: 300)),
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
            decoration: BoxDecoration(
              color: _sonEklenen == x.anahtar || secN > 0 ? Renk.markaAcik : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: secN > 0 ? Border(left: BorderSide(color: Renk.marka, width: 3)) : null,
            ),
            child: Row(children: [
              Expanded(
                child: Dokun(
                  borderRadius: BorderRadius.circular(8),
                  // Satıra dokun = SEÇ (seçerek ödeme); düzenleme kalem düğmesinde.
                  onTap: () => _secDegis(x, tazele),
                  child: Row(children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 42,
                        height: 42,
                        child: gorsel == null ? _gorselYedek(18) : UrunGorseli(gorsel, yedek: _gorselYedek(18), onbellekGenislik: 120),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(x.ad, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi)),
                        if (x.detay.isNotEmpty) Text(x.detay, style: TextStyle(fontSize: 12, height: 1.35, color: Renk.soluk)),
                        if (x.not.isNotEmpty) Text('“${x.not}”', style: TextStyle(fontSize: 12, height: 1.35, fontStyle: FontStyle.italic, color: Renk.soluk)),
                        _kisiCipi(x, tazele),
                      ]),
                    ),
                  ]),
                ),
              ),
              const SizedBox(width: 8),
              // İptal + Düzenle yan yana (2026-12-14): adet yok, her satır tek ürün.
              Row(mainAxisSize: MainAxisSize.min, children: [
                Tooltip(
                  message: 'Ürünü iptal et (sebep sorulur)',
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      if (await _iptalEt(s, [x])) tazele(() {});
                    },
                    icon: Icon(Icons.delete_outline_rounded, size: 15, color: Renk.hata),
                    label: Text('İptal', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Renk.hata)),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor: Renk.hataZemin,
                      side: BorderSide(color: Renk.hataKenar),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                    ),
                  ),
                ),
                if (_ikramAcik && s.odenenAdet(x.anahtar) == 0) ...[
                  const SizedBox(width: 6),
                  Tooltip(
                    message: x.ikram != null ? 'İkramı kaldır (${x.ikram})' : 'İkram et (sebep sorulur)',
                    child: SizedBox(
                      width: 32,
                      height: 32,
                      child: OutlinedButton(
                        key: ValueKey('ikram-${x.anahtar}'),
                        onPressed: s.odenen.isNotEmpty ? null : () => _ikramAc(s, x, tazele),
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(32, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          backgroundColor: x.ikram != null ? Renk.markaAcik : null,
                          side: BorderSide(color: x.ikram != null ? Renk.marka : Renk.cizgi),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                        ),
                        child: Icon(Icons.card_giftcard_rounded, size: 16, color: x.ikram != null ? Renk.marka : Renk.ikinci, semanticLabel: x.ikram != null ? 'İkramı kaldır' : 'İkram et'),
                      ),
                    ),
                  ),
                ],
                if (u != null && (u.varyantlar.length > 1 || u.gruplar.isNotEmpty) && s.odenenAdet(x.anahtar) == 0 && x.ikram == null) ...[
                  const SizedBox(width: 6),
                  Tooltip(
                    message: 'Düzenle (boy, süt, şurup…)',
                    child: SizedBox(
                      width: 32,
                      height: 32,
                      child: OutlinedButton(
                        onPressed: () => _pencere(u, duzenle: x),
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(32, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          side: BorderSide(color: Renk.cizgi),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                        ),
                        child: Icon(Icons.edit_outlined, size: 16, color: Renk.ikinci, semanticLabel: 'Düzenle'),
                      ),
                    ),
                  ),
                ],
              ]),
              const SizedBox(width: 8),
              SizedBox(width: 78, child: _satirFiyati(i, x)),
            ]),
          ),
          if (s.odenenAdet(x.anahtar) > 0)
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 4),
              child: Row(children: [
                Icon(Icons.check_rounded, size: 13, color: Renk.basari),
                const SizedBox(width: 4),
                Text('${s.odenenAdet(x.anahtar)}/${x.adet} ödendi', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.basari)),
              ]),
            ),
          if (secN > 0 && _kalanAdet(x) > 1)
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 6),
              child: Row(children: [
                Text('Seçili ', style: TextStyle(fontSize: 12, color: Renk.marka)),
                kare(Icons.remove_rounded, 'Azalt', () => _secAdet(x, -1, tazele)),
                SizedBox(width: 34, child: Text('$secN/${_kalanAdet(x)}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Renk.marka))),
                kare(Icons.add_rounded, 'Artır', () => _secAdet(x, 1, tazele)),
              ]),
            ),
          _KesikCizgi(renk: Renk.cizgi),
        ]);
      },
    );
  }

  static const _kampanyaRenk = Color(0xFFF97316);

  /// Satırın çapraz kampanyası (hesapla kalemler[i].capraz, sunucu 0.38.85); yoksa null.
  Map<String, dynamic>? _satirCapraz(int i) {
    final c = _satirHesap(i)?['capraz'];
    return c is Map ? c.cast<String, dynamic>() : null;
  }

  /// Satır tutarı (kampanya indirimi düşülmüş; ikram 0).
  int _satirTutari(int i, _Satir x) {
    final h = _satirHesap(i);
    if (h?['ikram'] == true) return 0;
    final birim = (h?['birim_minor'] as num?)?.toInt() ?? x.birim;
    final c = _satirCapraz(i);
    final ind = c != null && c['islem'] == 'indirim' ? ((c['indirim_minor'] as num?)?.toInt() ?? 0) : 0;
    return math.max(0, birim * x.adet - ind);
  }

  /// Kampanya indirimi (ikram hariç; ikram satırı kendi etiketiyle).
  int get _kampanyaIndirim {
    final l = _hesapGecerli?['kalemler'];
    if (l is! List) return 0;
    var t = 0;
    for (final k in l) {
      final c = k is Map ? k['capraz'] : null;
      if (c is Map && c['islem'] == 'indirim' && k['ikram'] != true) t += (c['indirim_minor'] as num?)?.toInt() ?? 0;
    }
    return t;
  }

  /// Sepet satırı tutarı: sunucu hesabı varsa HH (üstü çizili liste + HH) ya da ödül (ikram).
  Widget _satirFiyati(int i, _Satir x) {
    final h = _satirHesap(i);
    final birim = (h?['birim_minor'] as num?)?.toInt() ?? x.birim;
    final liste = (h?['liste_birim_minor'] as num?)?.toInt() ?? birim;
    final ikram = h?['ikram'] == true;
    final hh = h?['hh'] as String?;
    final cp = _satirCapraz(i);
    Widget rozet(String t, Color c) => Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(6)),
          child: Text(t, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white)),
        );
    final ustCizili = TextStyle(fontSize: 11, color: Renk.soluk, decoration: TextDecoration.lineThrough);
    return Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
      if (ikram && cp != null) ...[
        Text(para(birim * x.adet), style: ustCizili),
        Tooltip(message: '${cp['metin'] ?? ''}', child: rozet('İkram · kampanya', _kampanyaRenk)),
      ] else if (cp != null) ...[
        Text(para(birim * x.adet), style: ustCizili),
        Text(para(_satirTutari(i, x)), textAlign: TextAlign.right, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi)),
        Tooltip(message: '${cp['metin'] ?? ''}', child: rozet('Kampanya', _kampanyaRenk)),
      ] else if (ikram) ...[
        Text(para(birim * x.adet), style: ustCizili),
        x.ikram != null ? Tooltip(message: x.ikram!, child: rozet('İkram', Renk.marka)) : rozet('Ödül', Renk.basari),
      ] else ...[
        if (hh != null && liste > birim) Text(para(liste * x.adet), style: ustCizili),
        Text(para(birim * x.adet), textAlign: TextAlign.right, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi)),
        if (hh != null) Tooltip(message: hh, child: rozet('HH', const Color(0xFFF59E0B))),
      ],
    ]);
  }

  /// Web .tz-son: son gönderilen sipariş + para üstü + Fiş · etiket.
  Widget _sonSatiri() {
    final s = _sonSiparis!;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Icon(Icons.check_circle_outline_rounded, size: 18, color: Renk.basari),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: s.baslik, style: const TextStyle(fontWeight: FontWeight.w800)),
              const TextSpan(text: ' gönderildi'),
              if (s.ustu > 0) ...[
                const TextSpan(text: ' · para üstü '),
                TextSpan(text: para(s.ustu), style: const TextStyle(fontWeight: FontWeight.w800)),
              ],
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: Renk.yazi),
          ),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)),
          onPressed: _sonFisEtiket,
          icon: const Icon(Icons.receipt_outlined, size: 15),
          label: const Text('Fiş · etiket', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }

  /// Web .tz-yuy: fiş yazıcısı tanımlı değil uyarısı + Ayarla.
  Widget _fisUyariSatiri() => Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Row(children: [
          const Icon(Icons.print_outlined, size: 15, color: _turuncuKoyu),
          const SizedBox(width: 6),
          const Expanded(child: Text('Fiş yazıcısı tanımlı değil — fiş basılmıyor.', style: TextStyle(fontSize: 12.5, color: _turuncuKoyu))),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: _turuncuKoyu,
              side: const BorderSide(color: _turuncuKoyu),
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              visualDensity: VisualDensity.compact,
            ),
            onPressed: _yaziciPaneliAc,
            child: const Text('Ayarla', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
      );

  /// Web .tz-alt: Toplam (+ Boşalt), Nakit (koyu) / Kart (marka) 56px, diğer yöntemler ızgarası.
  Widget _altBolum(_Sepet s, void Function(VoidCallback) tazele, bool alcak) {
    final bos = s.satirlar.isEmpty;
    final kapali = bos || !_odemeYetkisi || _gonderiliyor;
    Widget anaDugme({required IconData ikon, required String etiket, required Color zemin, required Color yazi, required VoidCallback bas}) {
      final yuvarlak = BorderRadius.circular(12);
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: yuvarlak,
          boxShadow: kapali ? null : const [BoxShadow(color: Color(0x800F172A), blurRadius: 14, spreadRadius: -8, offset: Offset(0, 6))],
        ),
        child: Material(
          color: kapali ? Renk.ic : zemin,
          shape: RoundedRectangleBorder(borderRadius: yuvarlak, side: BorderSide(color: kapali ? Renk.cizgi : Colors.transparent)),
          child: Dokun(
            borderRadius: yuvarlak,
            onTap: kapali ? null : bas,
            child: SizedBox(
              height: alcak ? 52 : 56,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(ikon, size: 20, color: kapali ? Renk.soluk : yazi),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(etiket, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: kapali ? Renk.soluk : yazi)),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    // TEK "Ödeme al" (web 0.36.6 → 0.38.9): tutar / ürün seç / eşit böl penceresi; tamamı ikramsa
    // "İkram olarak gönder". Eski Nakit / Kart / diğer yöntem düğmeleri pencerenin içinde.
    final ikramla = !bos && _hesapGecerli != null && _toplamOf(s) == 0 && !_kismiVar;
    final secimli = _secimSepeti != null;
    final bekliyor = _hesaplaniyor || (secimli && _seciliHesaplaniyor);
    final odemeD = ikramla
        ? anaDugme(ikon: Icons.card_giftcard_rounded, etiket: 'İkram olarak gönder', zemin: Renk.marka, yazi: Colors.white, bas: _ikramGonder)
        : anaDugme(
            ikon: Icons.account_balance_wallet_outlined,
            etiket: bos ? 'Ödeme al' : 'Ödeme al  ${bekliyor ? '…' : para(secimli ? _odenecek : _kalanTutar)}',
            zemin: Renk.marka,
            yazi: Colors.white,
            bas: () => unawaited(_odemeAlAc()),
          );

    return Container(
      padding: EdgeInsets.fromLTRB(12, alcak ? 8 : 10, 12, 12 + MediaQuery.paddingOf(context).bottom),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ..._kirilim(),
        if (_kismiVar)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(color: Renk.basariZemin, borderRadius: BorderRadius.circular(9)),
            child: Text('Alınan ${para(_aktif.alinan)} · Kalan ${para(_kalanTutar)}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Renk.basari)),
          ),
        if (_secAdedi > 0 && !_tumuSecili)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(9)),
            child: Row(children: [
              Expanded(
                child: Text(
                    _seciliHata ?? '$_secAdedi ürün seçili · ${_seciliHesaplaniyor ? '…' : para(_odenecek)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _seciliHata != null ? Renk.uyari : Renk.marka)),
              ),
              TextButton(
                onPressed: () => tazele(_sec.clear),
                style: TextButton.styleFrom(minimumSize: const Size(0, 32), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                child: const Text('Kaldır'),
              ),
            ]),
          ),
        Row(children: [
          Text('Toplam', style: TextStyle(fontSize: 14, color: Renk.yazi)),
          if (!bos) ...[
            const SizedBox(width: 8),
            Dokun(
              borderRadius: BorderRadius.circular(8),
              onTap: () async {
                if (s.alinan > 0 && !await onayla(context, 'Sepet boşaltılsın mı?', _odemeUyarisi(s), onay: 'Devam', tehlikeli: true)) return;
                if (s.alinan > 0) tazele(s.odenen.clear);
                if (await _iptalEt(s, [...s.satirlar], sepet: true)) tazele(() {});
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: Renk.cizgi)),
                child: Text('Boşalt', style: TextStyle(fontSize: 12, color: Renk.soluk)),
              ),
            ),
          ],
          const Spacer(),
          Opacity(
            opacity: _hesaplaniyor ? .55 : 1,
            child: Text(para(_toplamOf(s)), style: TextStyle(fontSize: alcak ? 22 : 26, fontWeight: FontWeight.w800, color: Renk.yazi)),
          ),
        ]),
        if (!_odemeYetkisi) ...[
          SizedBox(height: alcak ? 6 : 8),
          Text('Ödeme alma yetkiniz yok.', style: TextStyle(fontSize: 12.5, color: Renk.hata)),
        ],
        if (_maliMesaj != null) ...[
          SizedBox(height: alcak ? 6 : 8),
          Row(children: [
            const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 8),
            Expanded(child: Text(_maliMesaj!, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.yazi))),
          ]),
        ],
        SizedBox(height: alcak ? 6 : 8),
        KeyedSubtree(key: const ValueKey('tz-odeme-al'), child: odemeD),
      ]),
    );
  }

  /// Web .tz-alt .kir: Happy Hour / ödül / indirim / iskonto kırılımı + kazanım + hata.
  List<Widget> _kirilim() {
    final h = _hesapGecerli;
    int m(String k) => (h?[k] as num?)?.toInt() ?? 0;
    Widget satir(String ad, int t) => Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Row(children: [
            Expanded(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: Renk.soluk))),
            Text('−${para(t)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.basari)),
          ]),
        );
    final odul = (h?['odul'] as Map?)?.cast<String, dynamic>();
    return [
      if (m('hh_minor') > 0) satir('Happy Hour', m('hh_minor')),
      if (_kampanyaIndirim > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Row(children: [
            Expanded(child: Text('Kampanya indirimi', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: Renk.soluk))),
            Text('−${para(_kampanyaIndirim)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFEA580C))),
          ]),
        ),
      if (m('ikram_minor') > 0) satir('${odul?['gerekce'] ?? 'Ödül ürünü'}', m('ikram_minor')),
      if (m('indirim_minor') > 0) satir('${h?['indirim_ad'] ?? 'İndirim'}', m('indirim_minor')),
      if (m('iskonto_minor') > 0) satir('${h?['iskonto_ad'] ?? 'İskonto'}', m('iskonto_minor')),
      if (_kazanim.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(children: [
            Icon(Icons.card_giftcard_rounded, size: 14, color: Renk.marka),
            const SizedBox(width: 6),
            Expanded(child: Text('Ödeyince: $_kazanim damga', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.marka))),
          ]),
        ),
      if (_hesapHata != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(children: [
            Expanded(child: Text(_hesapHata!, style: TextStyle(fontSize: 12.5, color: Renk.uyari))),
            TextButton(
              onPressed: () => _degis(() {
                _aktif.indirim = null;
                _aktif.odulId = null;
                _aktif.puan = 0;
              }),
              child: const Text('İndirim/ödülü kaldır'),
            ),
          ]),
        ),
    ];
  }

  /// Çekmece ANINDA açılır (elde son liste); tazelik arkada gelir ve listeyi günceller.
  Future<void> _siparislerCekmecesi() async {
    unawaited(_siparisYukle());
    await cekmeceAc<void>(context, baslik: 'Tezgâh siparişleri', genislik: 520, icerik: (_) => _SiparisListesi(ekran: this));
  }
}

/* ═════════════ Nakit penceresi ═════════════ */

/// Dönen: alınan tutar (kuruş); 0 = tam tutar / girilmedi; null = vazgeç.
Future<int?> nakitPenceresi(BuildContext context, int toplam) {
  final c = TextEditingController();
  int alinan() => ((double.tryParse(c.text.replaceAll(',', '.').trim()) ?? 0) * 100).round();
  final t = toplam / 100;
  final hizli = <int>{(t / 10).ceil() * 10, (t / 50).ceil() * 50, (t / 100).ceil() * 100, for (final b in const [200, 500, 1000]) if (b >= t) b}
      .where((x) => x * 100 > toplam)
      .toList()
    ..sort();
  return pencereAc<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, yenile) {
        final a = alinan();
        final eksik = a > 0 && a < toplam;
        return AlertDialog(
          title: const Text('Nakit ödeme'),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(para(toplam), textAlign: TextAlign.center, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              TextField(
                controller: c,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Alınan (boş = tam tutar)', border: OutlineInputBorder(), suffixText: '₺'),
                onChanged: (_) => yenile(() {}),
                onSubmitted: (_) {
                  if (!eksik) Navigator.pop(ctx, alinan());
                },
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final h in hizli.take(4))
                  SecimHapi(etiket: '$h ₺', secili: c.text == '$h', bas: () => yenile(() => c.text = '$h')),
              ]),
              const SizedBox(height: 12),
              if (a > 0)
                Text(
                  eksik ? 'Alınan tutar toplamdan az' : 'Para üstü: ${para(a - toplam)}',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: eksik ? Renk.hata : Renk.basari),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 46), backgroundColor: Renk.basari),
              onPressed: eksik ? null : () => Navigator.pop(ctx, alinan()),
              child: const Text('Ödemeyi al', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        );
      },
    ),
  );
}

/* ═════════════ Siparişler çekmecesi ═════════════ */

class _SiparisListesi extends StatefulWidget {
  const _SiparisListesi({required this.ekran});
  final _TezgahEkraniState ekran;

  @override
  State<_SiparisListesi> createState() => _SiparisListesiState();
}

class _SiparisListesiState extends State<_SiparisListesi> {
  int? _islemde;
  Timer? _zaman;

  _TezgahEkraniState get e => widget.ekran;

  @override
  void initState() {
    super.initState();
    e._siparisSurum.addListener(_tazele);
    _zaman = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && context.yoklamaUygun) e._siparisYukle();
    });
  }

  void _tazele() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    e._siparisSurum.removeListener(_tazele);
    _zaman?.cancel();
    super.dispose();
  }

  Future<void> _yap(int id, Future<String?> Function() f) async {
    setState(() => _islemde = id);
    try {
      final ok = await f();
      await e._siparisYukle();
      if (ok != null && mounted) context.bildir2(ok, '');
    } on ApiHata catch (x) {
      if (mounted) context.bildir2('İşlem yapılamadı', x.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _islemde = null);
    }
  }

  Future<String?> _bas(int id, String tur) async {
    final r = (await e._api.post('/api/v1/tezgah/$id/$tur', const <String, dynamic>{}) as Map).cast<String, dynamic>();
    final n = (r['basilan'] as num?)?.toInt() ?? 0;
    // Fiş yazıcısı yoksa sunucu hata değil bilgi döner (2026-12-14).
    if (n == 0 && r['bilgi'] != null) return '${r['bilgi']}';
    return switch (tur) {
      'etiket' => '$n etiket yazıcıya gönderildi',
      'hazirlik' => 'Barista fişi yazıcıya gönderildi',
      _ => 'Fiş yazıcıya gönderildi',
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = e._siparisler;
    final bekleyen = l.where((s) => s['durum'] != 'teslim').toList();
    final teslim = l.where((s) => s['durum'] == 'teslim').take(12).toList();
    if (l.isEmpty && !e._siparisIlk) return const Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5)));
    if (l.isEmpty) return Center(child: Text('Bugün tezgâh siparişi yok.', style: TextStyle(color: Renk.ikinci)));
    return ListView(padding: const EdgeInsets.all(12), children: [
      for (final s in bekleyen) _kart(s),
      if (teslim.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
          child: Text('TESLİM EDİLENLER', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Renk.soluk, letterSpacing: .6)),
        ),
        for (final s in teslim) _kart(s),
      ],
    ]);
  }

  Widget _kart(Map<String, dynamic> s) {
    final id = (s['id'] as num).toInt();
    final durum = '${s['durum']}';
    final mesgul = _islemde == id;
    final renk = switch (durum) { 'hazir' => Renk.basari, 'teslim' => Renk.soluk, _ => Renk.uyari };
    final kalemler = (s['kalemler'] as List? ?? const []).whereType<Map>();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Renk.yuzey,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: durum == 'hazir' ? Renk.basari : Renk.cizgi, width: durum == 'hazir' ? 2 : 1),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('#${s['no']}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(width: 8),
          Expanded(child: Text('${s['musteri'] ?? s['baslik'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: renk.withValues(alpha: .12), borderRadius: BorderRadius.circular(999)),
            child: Text(switch (durum) { 'hazir' => 'Hazır · çağır', 'teslim' => 'Teslim edildi', _ => 'Hazırlanıyor' },
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: renk)),
          ),
        ]),
        // Siparişi giren personel (cihaz hesabı değil) — web tezgâhı ile aynı.
        Text('${s['saat'] ?? ''} · ${s['dakika'] ?? 0} dk${(s['personel'] ?? '').toString().isNotEmpty ? ' · ${s['personel']}' : ''} · ${para((s['toplam_minor'] as num?)?.toInt() ?? 0)}', style: TextStyle(fontSize: 12, color: Renk.soluk)),
        const SizedBox(height: 6),
        for (final k in kalemler)
          Text(
            '${k['adet']}× ${k['ad']}${(k['kisi'] ?? '').toString().isNotEmpty ? ' — ${k['kisi']}' : ''}${(k['detay'] ?? '').toString().isNotEmpty ? ' · ${k['detay']}' : ''}${(k['not'] ?? '').toString().isNotEmpty ? ' “${k['not']}”' : ''}',
            style: TextStyle(fontSize: 13.5, color: Renk.yazi),
          ),
        if ((s['not'] ?? '').toString().isNotEmpty) Text('“${s['not']}”', style: TextStyle(fontSize: 12.5, color: Renk.uyari)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, children: [
          if (e._hazirlamaYetkisi && durum == 'hazirlaniyor')
            FilledButton(
              onPressed: mesgul ? null : () => _yap(id, () async {
                    await e._api.post('/api/v1/tezgah/$id/durum', {'to': 'hazir'});
                    return null;
                  }),
              child: const Text('Hazır'),
            ),
          if (e._hazirlamaYetkisi && durum != 'teslim')
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Renk.basari),
              onPressed: mesgul ? null : () => _yap(id, () async {
                    await e._api.post('/api/v1/tezgah/$id/durum', {'to': 'teslim'});
                    return null;
                  }),
              child: const Text('Teslim edildi'),
            ),
          // web: receipt = fiş ve etiket önizlemesi, printer = bardak etiketini bas
          OutlinedButton.icon(
            onPressed: mesgul ? null : () => e._onizlemeAc(id, '${s['baslik'] ?? '#${s['no']}'}'),
            icon: const Icon(Icons.receipt_outlined, size: 16),
            label: const Text('Fiş · etiket'),
          ),
          OutlinedButton.icon(
            onPressed: mesgul ? null : () => _yap(id, () => _bas(id, 'etiket')),
            icon: const Icon(Icons.local_offer_outlined, size: 16),
            label: const Text('Etiket bas'),
          ),
          // Fişi tekrar bas: yalnız fiş yazıcısı tanımlıysa (yoksa düğme yok, hata yok).
          if (e._yazicilar.any((y) => y['fis'] == true))
            OutlinedButton.icon(
              onPressed: mesgul ? null : () => _yap(id, () => _bas(id, 'fis')),
              icon: const Icon(Icons.print_outlined, size: 16),
              label: const Text('Fiş bas'),
            ),
        ]),
      ]),
    );
  }
}

/// STOK PANELİ (web Panel/Tezgah stok — GET /api/v1/tezgah/stok, salt-okunur).
class _StokPaneli extends StatefulWidget {
  const _StokPaneli();

  @override
  State<_StokPaneli> createState() => _StokPaneliState();
}

class _StokPaneliState extends State<_StokPaneli> {
  List<Map<String, dynamic>>? _kalemler;
  bool _acik = true; // stok eklentisi açık mı
  bool _yalnizUyari = true;
  String? _hata;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    try {
      final r = (await context.api.get('/api/v1/tezgah/stok') as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _acik = r['acik'] == true;
        _kalemler = [for (final k in (r['kalemler'] as List? ?? const [])) (k as Map).cast<String, dynamic>()];
        if (!_kalemler!.any((k) => k['durum'] != 'iyi')) _yalnizUyari = false;
      });
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata = e.mesaj);
    } catch (_) {
      if (mounted) setState(() => _hata = 'Stok alınamadı.');
    }
  }

  String _durumEtiket(String d) => switch (d) {
        'bitti' => 'Bitti',
        'kritik' => 'Kritik',
        'azalan' => 'Azalıyor',
        _ => 'Yeterli',
      };

  Color _durumRenk(String d) => (d == 'bitti' || d == 'kritik') ? Renk.hata : (d == 'azalan' ? Renk.uyari : Renk.basari);

  @override
  Widget build(BuildContext context) {
    if (_hata != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_hata!, style: TextStyle(color: Renk.hata))));
    }
    final k = _kalemler;
    if (k == null) return const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()));
    if (!_acik) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Stok takibi bu işletmede açık değil.', textAlign: TextAlign.center, style: TextStyle(color: Renk.ikinci)),
        ),
      );
    }
    final uyari = k.where((x) => x['durum'] != 'iyi').toList();
    final kritik = k.where((x) => x['durum'] == 'kritik' || x['durum'] == 'bitti').length;
    final liste = _yalnizUyari ? uyari : k;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
        child: Row(children: [
          Expanded(child: Text('$kritik kritik · ${uyari.length - kritik} azalıyor', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.soluk))),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: true, label: Text('Uyarı')), ButtonSegment(value: false, label: Text('Tümü'))],
            selected: {_yalnizUyari},
            onSelectionChanged: (v) => setState(() => _yalnizUyari = v.first),
          ),
        ]),
      ),
      Expanded(
        child: liste.isEmpty
            ? Center(child: Text(_yalnizUyari ? 'Kritik ya da azalan hammadde yok. 👍' : 'Stok kalemi yok.', style: TextStyle(color: Renk.ikinci)))
            : ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                itemCount: liste.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: Renk.cizgi),
                itemBuilder: (_, i) {
                  final x = liste[i];
                  final d = '${x['durum']}';
                  final renk = _durumRenk(d);
                  final miktar = tamSayi(x['miktar_milli']) / 1000;
                  return ListTile(
                    title: Text('${x['ad'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: x['kategori'] != null ? Text('${x['kategori']}') : null,
                    trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: renk.withValues(alpha: .14), borderRadius: BorderRadius.circular(999)),
                        child: Text(_durumEtiket(d), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: renk)),
                      ),
                      const SizedBox(height: 2),
                      Text('${miktar.toStringAsFixed(miktar == miktar.roundToDouble() ? 0 : 1)} ${x['birim'] ?? ''}', style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
                      // Paket karşılığı (2026-12-31): "≈ 7,4 şişe"
                      if ((x['paket'] ?? '').toString().isNotEmpty)
                        Text('${x['paket']}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.basari)),
                    ]),
                  );
                },
              ),
      ),
    ]);
  }
}


/* ───────── kesik çizgiler (web border: dashed) ───────── */

class _KesikCizgi extends StatelessWidget {
  const _KesikCizgi({required this.renk});
  final Color renk;
  @override
  Widget build(BuildContext context) => SizedBox(height: 1, width: double.infinity, child: CustomPaint(painter: _KesikKenar(renk: renk, yaricap: 0, cizgi: true)));
}

class _KesikKenar extends CustomPainter {
  const _KesikKenar({required this.renk, required this.yaricap, this.cizgi = false});
  final Color renk;
  final double yaricap;
  final bool cizgi;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = renk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final yol = Path();
    if (cizgi) {
      yol.moveTo(0, .5);
      yol.lineTo(size.width, .5);
    } else {
      yol.addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(yaricap)).deflate(.5));
    }
    for (final m in yol.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, math.min(d + 4, m.length)), p);
      }
    }
  }

  @override
  bool shouldRepaint(_KesikKenar e) => e.renk != renk || e.yaricap != yaricap;
}

/* ───────── Fiş ve etiket paneli (web çekmece "Fiş ve etiket") ───────── */

class _YaziciPaneli extends StatefulWidget {
  const _YaziciPaneli({required this.api, required this.siradaki});
  final dynamic api;
  final int siradaki;
  @override
  State<_YaziciPaneli> createState() => _YaziciPaneliState();
}

class _YaziciPaneliState extends State<_YaziciPaneli> {
  bool _yukleniyor = true;
  List<Map<String, dynamic>> _l = const [];
  bool _yetki = false;
  bool _destek = false;
  String _isletme = '';
  int? _etiketId;
  int _mod = 2;
  int? _fisId;
  bool _kaydediliyor = false;
  bool _deneniyor = false;
  /// Sunucunun çizdiği örnek bilgi etiketi (deneme baskısıyla aynı, 2026-12-15).
  String? _ornekEtiket;
  double _ornekOran = 384 / 224;

  /// ETİKET TEMASI (2026-12-22): tek kaynak sunucu (tenants.settings.etiket_tema);
  /// web tezgâh + konsol aynı uç. Önizleme = gerçek çıktının PNG'si.
  Map<String, dynamic>? _tema;
  String _temaSecili = 'standart';
  bool _temaYukleniyor = false;
  bool _temaKaydediliyor = false;
  int _temaSira = 0;

  @override
  void initState() {
    super.initState();
    _yukle();
    _temaYukle();
  }

  Future<void> _temaYukle([String? tema]) async {
    final n = ++_temaSira;
    setState(() => _temaYukleniyor = true);
    try {
      final r = (await widget.api.get('/api/v1/tezgah/etiket-tema${tema != null ? '?tema=${Uri.encodeQueryComponent(tema)}' : ''}') as Map).cast<String, dynamic>();
      if (!mounted || n != _temaSira) return;
      setState(() {
        _tema = r;
        if (tema == null) _temaSecili = '${r['kip'] ?? 'standart'}';
      });
    } catch (_) {
      // Eski sunucuda uç yok: bölüm görünmez.
    } finally {
      if (mounted && n == _temaSira) setState(() => _temaYukleniyor = false);
    }
  }

  Future<void> _temaKaydet() async {
    setState(() => _temaKaydediliyor = true);
    try {
      final r = (await widget.api.post('/api/v1/tezgah/etiket-tema', {'kip': _temaSecili}) as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _tema = {...?_tema, ...r};
        _temaSecili = '${r['kip'] ?? _temaSecili}';
      });
      context.bildir2('Etiket teması kaydedildi', 'Bugün: ${r['etkin_ad'] ?? ''}');
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Etiket teması kaydedilemedi', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _temaKaydediliyor = false);
    }
  }

  Widget _temaBolumu() {
    final t = _tema!;
    final secenekler = (t['secenekler'] as List? ?? const []).whereType<Map>().toList();
    final onz = (t['onizleme'] as Map?) ?? const {};
    final oran = (onz['oran'] as num?)?.toDouble() ?? 384 / 224;
    final gorseller = (onz['gorseller'] as List? ?? const []).whereType<Map>().toList();
    final yetki = t['ayarYetkisi'] == true;
    final bugun = '${t['bugun'] ?? 'standart'}';
    final bugunAd = secenekler.where((x) => x['k'] == bugun).firstOrNull?['ad'];
    final kayitli = '${t['kip'] ?? 'standart'}';
    return _bolum(Icons.auto_awesome_outlined, 'Etiket tasarımı',
        'Özel günlere göre süs · bugün basılan: ${t['etkin_ad'] ?? 'Standart'}${bugun != 'standart' && kayitli == 'standart' && bugunAd != null ? ' · Otomatik seçilirse bugün: $bugunAd' : ''}', [
      _izgara([
        for (final x in secenekler)
          (
            ad: '${x['ad']}',
            alt: '${x['tarih'] ?? ''}',
            on: _temaSecili == x['k'],
            // Önizleme herkese açık; kaydetmek yetki ister (2026-12-22).
            bas: () {
              setState(() => _temaSecili = '${x['k']}');
              _temaYukle('${x['k']}');
            },
          ),
      ]),
      const SizedBox(height: 14),
      AnimatedOpacity(
        duration: Hareket.sure(const Duration(milliseconds: 150)),
        opacity: _temaYukleniyor ? .5 : 1,
        child: LayoutBuilder(builder: (_, k) {
          final sutun = k.maxWidth < 420 ? 2 : 3;
          final gen = (k.maxWidth - (sutun - 1) * 10) / sutun;
          return Wrap(spacing: 10, runSpacing: 10, children: [
            for (final g in gorseller)
              SizedBox(
                width: gen,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _etiketYazi('${g['ad'] ?? ''}'),
                  EtiketGorseli('${g['gorsel'] ?? ''}', oran: oran, genislik: gen),
                ]),
              ),
          ]);
        }),
      ),
      const SizedBox(height: 12),
      Row(children: [
        const Spacer(),
        if (yetki)
          SizedBox(
            height: 46,
            child: FilledButton.icon(
              onPressed: _temaKaydediliyor || _temaSecili == kayitli ? null : _temaKaydet,
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 22), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text(_temaKaydediliyor ? 'Kaydediliyor…' : (_temaSecili == kayitli ? 'Kaydedildi' : 'Tasarımı kaydet')),
            ),
          )
        else
          Text('Tasarımı yalnız yönetici değiştirebilir.', style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
      ]),
    ]);
  }

  Future<void> _yukle() async {
    try {
      final r = (await widget.api.get('/api/v1/tezgah/yazici') as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _l = (r['yazicilar'] as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        _yetki = r['ayarYetkisi'] == true;
        _destek = r['etiketDestekli'] == true;
        _isletme = '${r['isletme'] ?? ''}';
        _ornekEtiket = r['ornek_etiket'] as String?;
        _ornekOran = (r['ornek_etiket_oran'] as num?)?.toDouble() ?? 384 / 224;
        final e = _l.where((y) => ((y['etiket'] as num?) ?? 0) > 0).firstOrNull;
        _etiketId = (e?['id'] as num?)?.toInt();
        _mod = ((e?['etiket'] as num?) ?? 2).toInt() == 1 ? 1 : 2;
        _fisId = (_l.where((y) => y['fis'] == true).firstOrNull?['id'] as num?)?.toInt();
        _yukleniyor = false;
      });
    } on ApiHata catch (e) {
      if (!mounted) return;
      setState(() => _yukleniyor = false);
      context.bildir2('Yazıcılar alınamadı', e.mesaj, hata: true);
    }
  }

  Future<void> _kaydet() async {
    setState(() => _kaydediliyor = true);
    try {
      await widget.api.post('/api/v1/tezgah/etiket-ayar', {'printer_id': _etiketId, 'mod': _mod});
      // Fiş yazıcısı (2026-12-14): yalnız değiştiyse; eski sunucuda uç yoksa sessiz geç.
      final eskiFis = (_l.where((y) => y['fis'] == true).firstOrNull?['id'] as num?)?.toInt();
      if (eskiFis != _fisId) {
        try {
          await widget.api.post('/api/v1/tezgah/fis-ayar', {'printer_id': _fisId});
        } on ApiHata catch (e) {
          if (mounted) context.bildir2('Fiş ayarı kaydedilemedi', e.mesaj, hata: true);
        }
      }
      if (mounted) context.bildir2(_etiketId != null ? 'Etiket yazıcısı kaydedildi.' : 'Etiket basımı kapatıldı.', '');
      await _yukle();
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Kaydedilemedi', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _kaydediliyor = false);
    }
  }

  /// Örnek sipariş etiketi (SELF #1 · Örnek Müşteri · Latte …) seçili yazıcıya.
  Future<void> _etiketDene() async {
    setState(() => _deneniyor = true);
    try {
      final r = await widget.api.post('/api/v1/tezgah/etiket-dene', {'printer_id': _etiketId});
      if (mounted) context.bildir2('Deneme etiketi gönderildi', '${(r is Map ? r['yazici'] : null) ?? ''}');
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Deneme etiketi basılamadı', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _deneniyor = false);
    }
  }

  // ───────── Düzen v2 (2026-12-16: "çok dağınık, butonlar dengesiz alt alta") ─────────

  /// Üstteki durum kutusu: simge + başlık + durum hapı + kısa açıklama (eşit boy).
  Widget _durum(IconData ikon, String baslik, String hap, String metin, bool tamam) {
    final renk = tamam ? Renk.basari : const Color(0xFFB45309);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: Renk.yuzey,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Renk.cizgi),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: renk.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
            child: Icon(ikon, size: 18, color: renk),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(baslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi)),
              const SizedBox(height: 2),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: BoxDecoration(color: renk.withValues(alpha: .12), borderRadius: BorderRadius.circular(99)),
                child: Text(hap, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: renk)),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        Text(metin, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.4, color: Renk.soluk)),
      ]),
    );
  }

  /// Bölüm kartı: başlık satırı + gövde.
  Widget _bolum(IconData ikon, String baslik, String alt, List<Widget> govde) => Container(
        margin: const EdgeInsets.only(top: 12),
        decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(16), border: Border.all(color: Renk.cizgi)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Row(children: [
              Icon(ikon, size: 20, color: Renk.marka),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(baslik, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Renk.yazi)),
                  Text(alt, style: TextStyle(fontSize: 12, color: Renk.soluk)),
                ]),
              ),
            ]),
          ),
          Divider(height: 1, color: Renk.cizgi),
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: govde)),
        ]),
      );

  Widget _etiketYazi(String e) => Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 4),
        child: Text(e.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .6, color: Renk.soluk)),
      );

  /// Eşit boylu seçenek ızgarası (radyo göstergeli).
  Widget _izgara(List<({String ad, String? alt, bool on, VoidCallback? bas})> l) => LayoutBuilder(builder: (_, k) {
        final sutun = (k.maxWidth / 190).floor().clamp(1, 4);
        final gen = (k.maxWidth - (sutun - 1) * 8) / sutun;
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final x in l)
            SizedBox(
              width: gen,
              height: 56,
              child: Material(
                color: x.on ? Renk.markaAcik : Renk.ic,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: x.on ? Renk.marka : Renk.cizgi, width: x.on ? 2 : 1)),
                child: Dokun(
                  borderRadius: BorderRadius.circular(12),
                  onTap: x.bas,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(children: [
                      Expanded(
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(x.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Renk.yazi)),
                          if (x.alt != null)
                            Text(x.alt!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: Renk.soluk)),
                        ]),
                      ),
                      Icon(x.on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, size: 20, color: x.on ? Renk.marka : Renk.soluk),
                    ]),
                  ),
                ),
              ),
            ),
        ]);
      });

  /// İki/çok parçalı eşit genişlikte seçim (Otomatik | Elle).
  Widget _parcali(List<({String ad, IconData ikon, bool on, VoidCallback? bas})> l) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.cizgi)),
        child: Row(children: [
          for (final x in l)
            Expanded(
              child: AnimatedContainer(
                duration: Hareket.sure(const Duration(milliseconds: 150)),
                decoration: BoxDecoration(
                  color: x.on ? Renk.yuzey : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  boxShadow: x.on ? const [BoxShadow(color: Color(0x1A0F172A), blurRadius: 4, offset: Offset(0, 1))] : null,
                ),
                child: Dokun(
                  borderRadius: BorderRadius.circular(9),
                  onTap: x.bas,
                  child: SizedBox(
                    height: 40,
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(x.ikon, size: 16, color: x.on ? Renk.marka : Renk.soluk),
                      const SizedBox(width: 6),
                      Text(x.ad, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: x.on ? Renk.yazi : Renk.soluk)),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      );

  bool get _degisti {
    final e = _l.where((y) => ((y['etiket'] as num?) ?? 0) > 0).firstOrNull;
    final eId = (e?['id'] as num?)?.toInt();
    final eMod = ((e?['etiket'] as num?) ?? 2).toInt() == 1 ? 1 : 2;
    final fId = (_l.where((y) => y['fis'] == true).firstOrNull?['id'] as num?)?.toInt();
    return eId != _etiketId || (_etiketId != null && eMod != _mod) || fId != _fisId;
  }

  @override
  Widget build(BuildContext context) {
    if (_yukleniyor) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
    final fis = _l.where((y) => y['fis'] == true).firstOrNull;
    final haz = _l.where((y) => y['hazirlik'] == true).firstOrNull;
    final et = _l.where((y) => ((y['etiket'] as num?) ?? 0) > 0).firstOrNull;
    final etOto = et != null && ((et['etiket'] as num?) ?? 0).toInt() == 2;
    final ornek = ornekKagitlar(_isletme, widget.siradaki);
    final kutular = [
      _durum(Icons.receipt_long_outlined, 'Fiş', fis != null ? 'Otomatik' : 'Kapalı',
          fis != null ? '${fis['ad']} · ödeme alınınca basılır' : (et != null ? 'Fiş basılmaz — yalnız bardak etiketi çıkar.' : 'Ödeme alınınca fiş çıkmaz.'), fis != null || et != null),
      _durum(Icons.local_cafe_outlined, 'Barista', haz != null ? 'Fiş' : 'Ekranda',
          haz != null ? '${haz['ad']} · sipariş alınınca basılır' : 'Siparişler barista ekranında görünür, kâğıt çıkmaz.', true),
      _durum(Icons.local_offer_outlined, 'Bardak etiketi', et == null ? 'Kapalı' : (etOto ? 'Otomatik' : 'Elle'),
          et != null ? '${et['ad']}${etOto ? ' · ödeme alınınca basılır' : ' · Siparişler › yazıcı düğmesi'}' : 'Etiket yazıcısı seçilmedi.', et != null),
    ];
    return ListView(padding: const EdgeInsets.all(16), children: [
      LayoutBuilder(builder: (_, k) {
        if (k.maxWidth < 560) {
          return Column(children: [for (final w in kutular) Padding(padding: const EdgeInsets.only(bottom: 8), child: w)]);
        }
        return IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, w) in kutular.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: w)],
          ]),
        );
      }),
      if (_l.isEmpty)
        Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFFFFF8EB), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFF3C27A))),
          child: Text(
            'Bu işletmede henüz yazıcı tanımlı değil. Kasa yazıcısını (fiş) ve varsa etiket yazıcısını Ayarlar › Yazıcılar bölümünden ekleyin.',
            style: TextStyle(fontSize: 13, height: 1.45, color: Renk.yazi),
          ),
        ),
      if (_destek && _l.isNotEmpty) ...[
        _bolum(Icons.local_offer_outlined, 'Bardak etiketi', 'Hangi yazıcıdan basılacağı; otomatikte ödeme alınınca çıkar', [
          _etiketYazi('Yazıcı'),
          _izgara([
            (ad: 'Kapalı', alt: 'Etiket basılmaz', on: _etiketId == null, bas: _yetki ? () => setState(() => _etiketId = null) : null),
            for (final y in _l)
              (
                ad: '${y['ad']}',
                alt: y['etiket_yazicisi'] == true ? 'Etiket · ${y['olcu'] ?? ''}' : '${y['istasyon'] ?? ''} · ${y['genislik'] ?? 80} mm',
                on: _etiketId == (y['id'] as num).toInt(),
                bas: _yetki ? () => setState(() => _etiketId = (y['id'] as num).toInt()) : null,
              ),
          ]),
          if (_etiketId != null) ...[
            const SizedBox(height: 14),
            _etiketYazi('Basım'),
            _parcali([
              (ad: 'Otomatik', ikon: Icons.bolt_rounded, on: _mod == 2, bas: _yetki ? () => setState(() => _mod = 2) : null),
              (ad: 'Yalnız elle', ikon: Icons.touch_app_outlined, on: _mod == 1, bas: _yetki ? () => setState(() => _mod = 1) : null),
            ]),
          ],
        ]),
        _bolum(Icons.receipt_long_outlined, 'Fiş', 'Ödeme alınınca basılan müşteri fişi', [
          _etiketYazi('Yazıcı'),
          _izgara([
            (ad: 'Fiş basma', alt: 'Yalnız etiket', on: _fisId == null, bas: _yetki ? () => setState(() => _fisId = null) : null),
            for (final y in _l.where((y) => y['etiket_yazicisi'] != true))
              (
                ad: '${y['ad']}',
                alt: '${y['istasyon'] ?? ''} · ${y['genislik'] ?? 80} mm',
                on: _fisId == (y['id'] as num).toInt(),
                bas: _yetki ? () => setState(() => _fisId = (y['id'] as num).toInt()) : null,
              ),
          ]),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          if (_etiketId != null)
            SizedBox(
              height: 46,
              child: OutlinedButton.icon(
                onPressed: _deneniyor ? null : _etiketDene,
                style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                icon: const Icon(Icons.print_outlined, size: 18),
                label: Text(_deneniyor ? 'Gönderiliyor…' : 'Deneme etiketi'),
              ),
            ),
          const Spacer(),
          if (_yetki)
            SizedBox(
              height: 46,
              child: FilledButton.icon(
                onPressed: _kaydediliyor || !_degisti ? null : _kaydet,
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 22), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                icon: const Icon(Icons.check_rounded, size: 18),
                label: Text(_kaydediliyor ? 'Kaydediliyor…' : (_degisti ? 'Kaydet' : 'Kaydedildi')),
              ),
            )
          else
            Text('Ayarları yalnız yönetici değiştirebilir.', style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
        ]),
      ],
      if (_tema != null) _temaBolumu(),
      _bolum(Icons.visibility_outlined, 'Önizleme', 'Örnek sipariş — gerçek çıktı ile aynı', [
        Wrap(spacing: 14, runSpacing: 14, alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.start, children: [
          if (_ornekEtiket != null)
            SizedBox(width: 300, child: EtiketGorseli(_ornekEtiket!, oran: _ornekOran))
          else
            SizedBox(width: 230, child: EtiketKagidi(ornek.etiket)),
          SizedBox(width: 290, child: FisKagidi(ornek.fis)),
          if (haz != null) SizedBox(width: 270, child: HazirlikKagidi(ornek.hazirlik)),
        ]),
        const SizedBox(height: 10),
        Text('Gerçek siparişin fişi ve etiketleri: Siparişler › Fiş · etiket.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Renk.soluk)),
      ]),
    ]);
  }
}

/// TEZGÂH İPTAL PENCERESİ (2026-12-14, web .ipt birebir): çıkarılacak ürünler,
/// hazır sebepler + "Diğer…" serbest yazı. Seçilen sebebi döner (null = vazgeç).
class _IptalPenceresi extends StatefulWidget {
  const _IptalPenceresi({required this.satirlar, required this.sebepler, required this.sepet});
  final List<_Satir> satirlar;
  final List<String> sebepler;
  final bool sepet;

  @override
  State<_IptalPenceresi> createState() => _IptalPenceresiState();
}

class _IptalPenceresiState extends State<_IptalPenceresi> {
  static const _diger = '__diger';
  String _secili = '';
  final _metin = TextEditingController();

  @override
  void dispose() {
    _metin.dispose();
    super.dispose();
  }

  String get _sebep => _secili == _diger ? _metin.text.trim() : _secili;

  Widget _cip(String etiket, String deger, {IconData? ikon}) {
    final on = _secili == deger;
    return Dokun(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _secili = deger),
      child: AnimatedContainer(
        duration: Hareket.sure(const Duration(milliseconds: 150)),
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: on ? Renk.hataZemin : Renk.yuzey,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: on ? Renk.hata : Renk.cizgi, width: 1.5),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (ikon != null) ...[Icon(ikon, size: 15, color: on ? Renk.hata : Renk.ikinci), const SizedBox(width: 6)],
          if (on && ikon == null) ...[Icon(Icons.check_rounded, size: 16, color: Renk.hata), const SizedBox(width: 6)],
          Text(etiket, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: on ? Renk.hata : Renk.yazi)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.satirlar;
    final tutar = l.fold(0, (t, x) => t + x.birim * x.adet);
    final baslik = widget.sepet ? 'Sepeti iptal et' : 'Ürünü iptal et';
    return Dialog(
      backgroundColor: Renk.yuzey,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: Renk.hataZemin, borderRadius: BorderRadius.circular(14)),
                child: Icon(Icons.delete_outline_rounded, color: Renk.hata, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(baslik, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Renk.yazi)),
                  const SizedBox(height: 2),
                  Text('${l.length} ürün · ${para(tutar)} — sebep işletme yönetimi raporuna yazılır',
                      style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
                ]),
              ),
              IconButton(onPressed: () => Navigator.pop(context), icon: Icon(Icons.close_rounded, color: Renk.soluk)),
            ]),
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(border: Border.all(color: Renk.cizgi), borderRadius: BorderRadius.circular(14)),
              child: Column(children: [
                for (final (i, x) in l.take(6).indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: Renk.cizgi))),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(x.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: Renk.yazi)),
                          if (x.detay.isNotEmpty || (x.kisi ?? '').isNotEmpty)
                            Text([if (x.detay.isNotEmpty) x.detay, if ((x.kisi ?? '').isNotEmpty) 'Kişi: ${x.kisi}'].join(' · '),
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Renk.soluk)),
                        ]),
                      ),
                      Text(para(x.birim * x.adet), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi)),
                    ]),
                  ),
                if (l.length > 6)
                  Padding(
                    padding: const EdgeInsets.all(9),
                    child: Text('+ ${l.length - 6} ürün daha', style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
                  ),
              ]),
            ),
            const SizedBox(height: 14),
            Text('İPTAL SEBEBİ', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: .5, color: Renk.soluk)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final n in widget.sebepler) _cip(n, n),
            ]),
            const SizedBox(height: 12),
            // Hazır sebeplere uymayan durumlar için her zaman açık serbest alan (2026-12-16).
            // KlavyeliAlan: fare/dokunma fark etmeksizin tıklayınca ekran klavyesi açılır (macOS dahil).
            KlavyeliAlan(
              key: const ValueKey('iptal-sebep-alan'),
              controller: _metin,
              maxLength: 160,
              minLines: 1,
              maxLines: 3,
              multiline: true,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (v) => setState(() => _secili = v.trim().isEmpty ? (_secili == _diger ? '' : _secili) : _diger),
              decoration: InputDecoration(
                labelText: 'Ya da sebebi kendiniz yazın',
                hintText: 'ör. müşteri soğuk istedi, yanlış ürün girildi',
                prefixIcon: Icon(Icons.edit_outlined, size: 18, color: _secili == _diger ? Renk.hata : Renk.soluk),
                filled: true,
                fillColor: _secili == _diger ? Renk.hataZemin : Renk.yuzey,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _secili == _diger ? Renk.hata : Renk.cizgi, width: 1.5)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.hata, width: 1.5)),
                counterText: '',
              ),
            ),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), side: BorderSide(color: Renk.cizgi, width: 1.5)),
                    child: Text('Vazgeç', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Renk.yazi)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: _sebep.length < 2 ? null : () => Navigator.pop(context, _sebep),
                    style: FilledButton.styleFrom(backgroundColor: Renk.hata, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: Text(widget.sepet ? 'Hepsini iptal et' : 'İptal et', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// TEZGÂH LOGO KARTI — CANLI (2026-12-16, web .tz-logo birebir).
/// Kartın üstünden ara ara ışık geçer, logo yavaşça "nefes alır", arka plandaki
/// daireler süzülür, karşılama yazısı (Günaydın · Hoş geldiniz · Afiyet olsun)
/// 6 sn'de bir kayarak değişir. Yalnız dönüşüm/saydamlık + RepaintBoundary →
/// kasayı yormaz. Sistem "hareketi azalt" diyorsa hepsi durur.
class CanliLogoKarti extends StatefulWidget {
  /// Testte animasyonu zorla çalıştırmak için (varsayılan: testte kapalı).
  @visibleForTesting
  static bool testteCanli = false;

  const CanliLogoKarti({super.key, required this.isim, required this.kare, required this.logo});
  final String isim;
  final double kare;
  final Widget logo;

  @override
  State<CanliLogoKarti> createState() => _CanliLogoKartiState();
}

class _CanliLogoKartiState extends State<CanliLogoKarti> with TickerProviderStateMixin {
  late final AnimationController _dongu = AnimationController(vsync: this, duration: const Duration(seconds: 7));
  late final AnimationController _nefes = AnimationController(vsync: this, duration: const Duration(milliseconds: 2500));
  // Zayıf bilgisayarda süs döngüleri 20 karede (OrtamDongusu); diğerlerinde aynen.
  late final _donguO = OrtamDongusu(_dongu);
  late final _nefesO = OrtamDongusu(_nefes, gidisDonus: true);
  Timer? _selamZaman;
  int _selam = 0;
  bool _hareket = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Testlerde (pumpAndSettle) ve "hareketi azalt" açıkken sonsuz animasyon yok.
    final h = !(MediaQuery.maybeDisableAnimationsOf(context) ?? false) && (CanliLogoKarti.testteCanli || !Platform.environment.containsKey('FLUTTER_TEST'));
    // 1.2.185: üstünde tam sayfa ekran açıkken (TickerMode kapalı) süs döngüleri kare istemez.
    _donguO.baglan(context);
    _nefesO.baglan(context);
    if (h == _hareket && (_donguO.calisiyor || !h)) return;
    _hareket = h;
    if (h) {
      _donguO.baslat();
      _nefesO.baslat();
      _selamZaman ??= Timer.periodic(const Duration(seconds: 6), (_) {
        if (mounted && _donguO.gorunur) setState(() => _selam++);
      });
    } else {
      _donguO.durdur();
      _nefesO.durdur();
      _selamZaman?.cancel();
      _selamZaman = null;
    }
  }

  @override
  void dispose() {
    _selamZaman?.cancel();
    _donguO.durdur();
    _nefesO.durdur();
    _dongu.dispose();
    _nefes.dispose();
    super.dispose();
  }

  /// [kisa]: özel gün teması `metin.kisa` (ör. "Hayırlı Ramazanlar") — saat selamının yerine.
  List<String> _selamlar(String? kisa) {
    final s = DateTime.now().hour;
    return [kisa ?? (s < 5 ? 'İYİ GECELER' : s < 12 ? 'GÜNAYDIN' : s < 18 ? 'İYİ GÜNLER' : 'İYİ AKŞAMLAR'), 'HOŞ GELDİNİZ', 'AFİYET OLSUN'];
  }

  @override
  Widget build(BuildContext context) => OzelGunSerit.temaIle(builder: (_, t) => _kur(t.metinKisa?.replaceAll('i', 'İ').toUpperCase()));

  Widget _kur(String? kisa) {
    final isim = widget.isim;
    final n = isim.trim().length;
    final punto = n <= 16 ? 21.0 : n <= 22 ? 18.0 : n <= 28 ? 16.0 : 14.5;
    final selam = _hareket ? _selamlar(kisa)[_selam % 3] : (kisa ?? 'HOŞ GELDİNİZ');
    // Daire süsü: 9 sn'lik gidiş-dönüş (7 sn'lik döngüden türetilir, ayrı denetleyici gerekmez).
    double orb(double kaydir) => (math.sin((_dongu.value + kaydir) * 2 * math.pi) + 1) / 2;

    // Özel gün teması (alan ust_alt): kartın üstünde kar örtüsü, içinde hafif kar, logoda şapka.
    return OzelGunSerit(tur: SeritTuru.kart, child: Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [Renk.marka, Color.lerp(Renk.marka, Colors.black, .3)!]),
        boxShadow: [BoxShadow(color: Renk.marka.withValues(alpha: .3), blurRadius: 14, offset: const Offset(0, 4))],
      ),
      child: Stack(children: [
        // Süzülen daireler
        Positioned.fill(
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _dongu,
              builder: (_, _) => Stack(clipBehavior: Clip.none, children: [
                Positioned(
                  right: -30,
                  top: -40,
                  child: Transform.translate(
                    offset: Offset(-26 * orb(0), 18 * orb(0)),
                    child: Transform.scale(scale: 1 + .15 * orb(0), child: const SizedBox(width: 130, height: 130, child: DecoratedBox(decoration: BoxDecoration(color: Color(0x14FFFFFF), shape: BoxShape.circle)))),
                  ),
                ),
                Positioned(
                  left: -40,
                  bottom: -60,
                  child: Transform.translate(
                    offset: Offset(20 * orb(.4), -14 * orb(.4)),
                    child: const SizedBox(width: 120, height: 120, child: DecoratedBox(decoration: BoxDecoration(color: Color(0x0FFFFFFF), shape: BoxShape.circle))),
                  ),
                ),
              ]),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
          child: Row(children: [
            RepaintBoundary(
              child: ScaleTransition(
                scale: Tween<double>(begin: 1, end: 1.045).animate(CurvedAnimation(parent: _nefes, curve: Curves.easeInOut)),
                // Logo resmi bir kez boyanır; her karede yalnız ölçeklenir.
                child: RepaintBoundary(child: widget.logo),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  height: 14,
                  child: ClipRect(
                    child: AnimatedSwitcher(
                      duration: Hareket.sure(const Duration(milliseconds: 450)),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (c, a) {
                        final girer = c.key == ValueKey(selam);
                        return FadeTransition(
                          opacity: a,
                          child: SlideTransition(
                            position: Tween<Offset>(begin: Offset(0, girer ? 1 : -1), end: Offset.zero).animate(a),
                            child: c,
                          ),
                        );
                      },
                      child: Text(selam,
                          key: ValueKey(selam),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.5, color: Color(0xBFFFFFFF))),
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(isim,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: punto, fontWeight: FontWeight.w800, color: Colors.white, height: 1.15)),
              ]),
            ),
            SizedBox(
              width: widget.kare - 8,
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _nefes,
                  builder: (_, c) => Transform.translate(
                    offset: Offset(0, -3 * Curves.easeInOut.transform(_nefes.value)),
                    child: Transform.rotate(angle: -.1 * Curves.easeInOut.transform(_nefes.value), child: c),
                  ),
                  child: const Icon(Icons.local_cafe_outlined, size: 22, color: Color(0x8CFFFFFF)),
                ),
              ),
            ),
          ]),
        ),
        // Parıltı: döngünün ilk %28'inde soldan sağa geçer, sonra bekler.
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _dongu,
                builder: (_, _) {
                  final t = (_dongu.value / .28).clamp(0.0, 1.0);
                  if (t >= 1 || !_hareket) return const SizedBox.shrink();
                  final x = -1.6 + 5.2 * Curves.easeInOutCubic.transform(t);
                  return FractionallySizedBox(
                    widthFactor: .38,
                    alignment: Alignment.centerLeft,
                    child: FractionalTranslation(
                      translation: Offset(x, 0),
                      child: Transform(
                        transform: Matrix4.skewX(-.32),
                        alignment: Alignment.center,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: [Color(0x00FFFFFF), Color(0x38FFFFFF), Color(0x00FFFFFF)]),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ]),
    ));
  }
}


/// Sabit yükseklikli yapışkan başlık (web position: sticky).
class _SabitBaslik extends SliverPersistentHeaderDelegate {
  _SabitBaslik(this.boy, this.cocuk);
  final double boy;
  final Widget cocuk;
  @override
  double get minExtent => boy;
  @override
  double get maxExtent => boy;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => SizedBox.expand(child: cocuk);
  @override
  bool shouldRebuild(_SabitBaslik eski) => true;
}

/// Ödeme al penceresinin tezgâh sepetine köprüsü (seçim, sunucu hesabı ve alınan ödemeler ekranla ortak).
class _OdemeAlKopru implements OdemeAlKaynak {
  _OdemeAlKopru(this.e);
  final _TezgahEkraniState e;
  _Sepet get _s => e._aktif;

  @override
  Listenable get degisim => e._hesapBildirim;

  @override
  String get altBaslik {
    final s = _s;
    final et = e._etiket(s);
    final m = s.musteri.trim();
    return [et, if (m.isNotEmpty && m != et) m, '${s.adet} ürün', if (s.nerede == 'paket') 'Al-götür'].join(' · ');
  }

  @override
  List<OdemeAlSatir> get satirlar {
    final s = _s;
    return [
      for (var i = 0; i < s.satirlar.length; i++)
        () {
          final x = s.satirlar[i];
          final h = e._satirHesap(i);
          return OdemeAlSatir(
            anahtar: x.anahtar,
            ad: x.ad,
            detay: x.detay,
            kisi: x.kisi,
            adet: x.adet,
            odenenAdet: s.odenenAdet(x.anahtar),
            birimMinor: (h?['birim_minor'] as num?)?.toInt() ?? x.birim,
            ikram: h?['ikram'] == true,
            elleIkram: x.ikram != null,
          );
        }(),
    ];
  }

  @override
  int get toplam => e._toplamOf(_s);
  @override
  bool get hesaplaniyor => e._hesaplaniyor || e._taze != null;
  @override
  Future<void> hesapBekle() => e._taze ?? Future<void>.value();
  @override
  String? get hesapHata => e._hesapHata;

  @override
  List<OdemeAlParca> get odemeler => [for (final o in _s.odenen) OdemeAlParca.map(o)];
  @override
  Future<bool> odemeEkle(OdemeAlParca p) async {
    final s = _s;
    // MALİ CİHAZ (2026-12-24): ara parça hemen siparişe/cihaza; red → alınmamış.
    if (e._maliAra) return e._araAl(s, p);
    e._degis(() => s.odenen.add(p.sepetMap()));
    return true;
  }

  @override
  String? get sonHata => e._araHata;

  @override
  Future<OdemeAlParca?> odemeSil(int i) async {
    final s = _s;
    if (i < 0 || i >= s.odenen.length) return null;
    final m = s.odenen[i];
    final oid = (m['odeme_id'] as num?)?.toInt();
    if (oid != null && !await e._araGeri(s, oid)) return null;
    final o = OdemeAlParca.map(m);
    e._degis(() => s.odenen.removeAt(i));
    return o;
  }

  @override
  List<({String k, String ad})> get yontemler => e._yontemler;
  @override
  bool get maliDisi => e._maliDisi;

  @override
  Map<String, int> get secim => Map.unmodifiable(e._secim);
  @override
  void secimYaz(Map<String, int> yeni) => e._degis(() {
        e._secim
          ..clear()
          ..addAll(yeni);
      });

  @override
  int? get secimTutari => e._secimSepeti == null || e._seciliHesaplaniyor || e._seciliHata != null ? null : e._odenecek;
  @override
  bool get secimHesaplaniyor => e._seciliHesaplaniyor;
  @override
  String? get secimHata => e._seciliHata;
}
