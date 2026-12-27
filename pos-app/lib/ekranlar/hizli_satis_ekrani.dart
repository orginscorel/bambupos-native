import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/hareket.dart';
import '../app/tema.dart';
import '../core/api.dart';
import '../core/bicim.dart';
import '../core/durum.dart';
import '../core/musteri_ekrani.dart';
import 'cerceve.dart' show kabukTumuAc;
import 'hizli_satis/hs_api.dart';
import 'hizli_satis/hs_gorsel.dart';
import 'hizli_satis/hs_iade.dart';
import 'hizli_satis/hs_modeller.dart';
import 'hizli_satis/hs_odeme.dart';
import 'hizli_satis/hs_okuyucu.dart';
import 'mali_bekleme.dart';
import 'hizli_satis/hs_onay.dart';
import 'hizli_satis/hs_ortak.dart';
import 'hizli_satis/hs_pencereler.dart';
import 'hizli_satis/hs_porsiyon.dart';
import 'hizli_satis/hs_tarti.dart';
import 'hizli_satis/hs_terazi.dart';
import 'hizli_satis/hs_terazi_penceresi.dart';
import 'hizli_satis/hs_urun_formu.dart';
import 'kabuk.dart' show ekranIstegi, ozelSiparisAcik, PosEkrani;
import 'ozel_siparis/os_api.dart';
import 'ozel_siparis/os_panel.dart';
import 'ortak.dart';
import 'ozel_gun_katmani.dart';
import '../app/dokun.dart';
import '../core/gorsel_onbellek.dart';

/// HIZLI SATIŞ (web Panel/HizliSatis/Index.vue birebir) — market / manav / bakkal,
/// kuruyemişçi, tekel, büfe, tatlıcı. Yalnız işletme türünün akışı 'hizli_satis' ise.
///  - Barkod: yerel katalog → ek/koli barkodu → terazi barkodu (27/28/29+PLU+gram) → sunucu;
///    "5*kod" = 5 adet; bulunamazsa (yetki varsa) "hemen ekle" ürün formu.
///  - Tartı v2: kg/g, ₺ ile (tutar_minor), hazır gramaj, dara (+ düzenleme), terazi soyutlaması.
///  - Çoklu sepet, satır adet/fiyat, sepet indirimi, kupon, kampanya (sunucuda), barkodsuz ürün,
///    fiyat sorgu, son satışlar + iade, veresiye, nakit v2, kart onayı, parçalı (tutar yazarak),
///    mali cihaz (İnPOS GMP3) beklemesi, yönetici PIN onayı, müşteri ekranı, F tuşları.
/// Uçlar: /api/v1/hizli-satis/* (hs_api.dart).
class HizliSatisEkrani extends StatefulWidget {
  const HizliSatisEkrani({super.key, this.terazi});

  /// Kasaya bağlı terazi (seri port sürücüsü eklenince); yoksa elle giriş.
  final HsTerazi? terazi;

  @override
  State<HizliSatisEkrani> createState() => _HizliSatisEkraniState();
}

const _renkler = [Color(0xFFF97316), Color(0xFF16A34A), Color(0xFF0EA5E9), Color(0xFFA855F7), Color(0xFFE11D48), Color(0xFFCA8A04), Color(0xFF0D9488), Color(0xFF6366F1)];
Color _renk(int id) => _renkler[id.abs() % _renkler.length];

class _HizliSatisEkraniState extends State<HizliSatisEkrani> {
  late final UygulamaDurumu _d = context.durum;
  late final HsApi _hs = HsApi(_d.api);
  late final OsApi _os = OsApi(_d.api);
  late final HsTerazi _terazi = widget.terazi ?? HsElleTerazi();
  final _musteri = MusteriEkrani.ornek;

  /// Telefon çekmecesi (sepet) her değişimde yeniden çizilsin.
  final _surum = ValueNotifier<int>(0);

  HsAyarlar _ayar = HsAyarlar.bos;
  List<HsDara> _daralar = const [];
  List<HsUrun> _urunler = const [];
  List<Map<String, dynamic>> _kategoriler = const [];
  List<({int id, String ad})> _reyonlar = const [];
  List<int> _hizli = const [];
  Map<int, HsSkt> _skt = const {};
  List<int> _sktSira = const [];
  bool _yukleniyor = true;
  bool _ilkYukleme = true;
  Object? _kat; // null = Tümü, 'hizli', 'skt', int = kategori

  final List<HsSepet> _sepetler = [HsSepet(1)];
  int _aktifId = 1;
  String? _sonEklenen;
  final _satirKaydir = ScrollController();

  final _ara = TextEditingController();
  late final _odak = FocusNode(onKeyEvent: _araTus);
  bool _okunuyor = false;
  bool _fiyatSor = false;
  bool _duzenle = false;

  /// Sol kategori paneli açık mı. Tablet/masaüstünde KALICI (kategori seçilince ve
  /// aramada kapanmaz, "Gizle" ile elle kapanır); telefonda seçimde kapanır (dar ekran).
  bool _katPanel = true;

  /// Son çizimde telefon genişliği mi (< 640 px).
  bool _telefon = false;

  Map<String, dynamic>? _kampanya;
  String _kampanyaImza = '';
  bool _kampanyaBekliyor = false;
  Timer? _kampanyaZaman;

  bool _islem = false;
  String? _maliMesaj;

  /// Özel sipariş (pastane): yakın teslimler + sayılar (GET ozel-siparisler/ozet).
  ({OsOzet ozet, List<OzelSiparis> yakin})? _osVeri;
  Timer? _osZaman;

  // Odak dışı okutma tamponu + okuyucu algılama (web tusDinle / okuyucuIzle).
  String _tampon = '';
  DateTime _sonTus = DateTime(2000);
  String _okTampon = '';
  DateTime _okIlk = DateTime(2000);
  DateTime _okSon = DateTime(2000);
  int _okBekleyen = 0;
  Timer? _okZaman;
  Timer? _okSinyal;
  DateTime? _okuyucuSon;
  String? _okSonKod;
  int _okOturum = 0;

  HsSepet get _aktif => _sepetler.firstWhere((s) => s.id == _aktifId, orElse: () => _sepetler.first);
  String get _depo => 'hizli_satis_sepet_${_d.oturum?.operatorId ?? 0}';
  bool get _gramTuru => _ayar.tartiBirim == 'g';

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _surum.value++;
  }

  @override
  void initState() {
    super.initState();
    _geriYukle();
    HardwareKeyboard.instance.addHandler(_tusDinle);
    final s = _d.tercihOku('hs_okuyucu_son');
    _okuyucuSon = s == null ? null : DateTime.fromMillisecondsSinceEpoch(int.tryParse(s) ?? 0);
    _okSinyal = Timer.periodic(const Duration(seconds: 120), (_) => _okuyucuBildir());
    _osZaman = Timer.periodic(const Duration(seconds: 90), (_) => _osYukle());
    WidgetsBinding.instance.addPostFrameCallback((_) => _musteriBaslat());
    _yukle();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_tusDinle);
    _kampanyaZaman?.cancel();
    _okZaman?.cancel();
    _okSinyal?.cancel();
    _osZaman?.cancel();
    _musteri.bosalt();
    _ara.dispose();
    _odak.dispose();
    _satirKaydir.dispose();
    _surum.dispose();
    super.dispose();
  }

  /* ───────── yükleme ───────── */

  /* HIZLI AÇILIŞ (2026-12-16): ayarlar ve ürünler AYNI ANDA istenir; ürünler önce
     diskteki son listeden anında çizilir, sunucu yanıtı gelince tazelenir. */
  Future<void> _yukle() async {
    final katF = _katalogYukle(onbellekIlk: true);
    try {
      final a = await _hs.ayarlar();
      if (!mounted) return;
      setState(() {
        _ayar = a;
        _daralar = a.daralar;
      });
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Satış ayarları alınamadı', e.mesaj, hata: true);
    }
    await katF;
    _kampanyaHesapla();
    _okuyucuBildir();
    unawaited(_osYukle());
  }

  /* ───────── özel sipariş (pastane) ───────── */

  bool get _osAcik {
    final o = _d.oturum;
    return _ayar.ham['ozel_siparis'] == true || (o != null && ozelSiparisAcik(o));
  }

  /// +18 işaretleri: hizli-satis/ayarlar, yoksa oturumdaki işletme türü paketi.
  List<String> get _urunIsaretleri {
    final a = _ayar.urunIsaretleri;
    if (a.isNotEmpty) return a;
    return HsAyarlar({'urun_isaretleri': _d.oturum?.isletmeTuru['urun_isaretleri']}).urunIsaretleri;
  }

  Future<void> _osYukle() async {
    if (!_osAcik) return;
    try {
      final r = await _os.ozet();
      if (mounted) setState(() => _osVeri = r);
    } on ApiHata catch (_) {}
  }

  /// Sepetlerdeki özel sipariş satırlarının sipariş kimlikleri.
  Set<int> get _osSepette => {
        for (final sp in _sepetler)
          for (final x in sp.satirlar)
            if (x.ozel != null) x.ozel!.id,
      };

  Future<void> _osPanel() async {
    final r = await osPanelPenceresi(
      context,
      api: _os,
      ilk: _osVeri,
      sepette: _osSepette,
      ozetDegisti: (o) {
        if (mounted) setState(() => _osVeri = (ozet: o, yakin: _osVeri?.yakin ?? const []));
      },
    );
    if (!mounted) return;
    unawaited(_osYukle());
    if (r == null) {
      _odakla();
      return;
    }
    if (r.tur == 'liste') {
      ekranIstegi.value = PosEkrani.ozelSiparis;
      return;
    }
    final s = r.siparis;
    if (s != null && r.tutar > 0) _osSepeteEkle(s, r.tur, r.tutar);
    _odakla();
  }

  /// Özel sipariş kapora / kalan satırı (çeşitli satır, KDV %10, adet 1).
  void _osSepeteEkle(OzelSiparis s, String tur, int tutar) {
    if (_osSepette.contains(s.id)) {
      context.bildir2('Zaten sepette', '${s.kalemAdi} sepette bekliyor.', hata: true);
      return;
    }
    final ad = tur == 'kapora' ? '${s.kalemAdi} · kapora' : '${s.kalemAdi} · ${s.musteriAd}';
    final x = HsSatir(
      uid: _uid(),
      urun: HsUrun.cesitli(ad: ad, fiyat: tutar, kdv: '10'),
      birimMinor: tutar,
      cesitli: (ad: ad, kdv: '10'),
      ozel: (id: s.id, tur: tur),
    );
    _degis(() {
      _aktif.satirlar.add(x);
      _vurgula(x.uid);
    });
    hsBip(true);
  }

  /// Satış gerçekten tamamlandıktan sonra (mali onay dahil) özel sipariş ödemelerini işler.
  Future<void> _osOdemeleri(int orderId, List<({int id, String tur, int tutar})> l) async {
    for (final o in l) {
      try {
        await _os.odeme(o.id, orderId: orderId, tutar: o.tutar, tur: o.tur);
      } on ApiHata catch (e) {
        if (mounted) context.bildir2('Özel sipariş ödemesi işlenemedi', 'Kayıt ${o.id} · ${osHataMetni(e)}', hata: true);
      }
    }
    unawaited(_osYukle());
  }

  String get _katalogDepo => 'hs_katalog_${_d.oturum?.subeId ?? 0}';

  void _katalogKoy(HsKatalog k) {
    setState(() {
        _urunler = k.urunler;
        _kategoriler = k.kategoriler;
        _reyonlar = k.reyonlar;
        _hizli = k.hizli;
        _skt = {for (final s in k.skt) s.urunId: s};
        _sktSira = [for (final s in k.skt) s.urunId];
        if (_ilkYukleme && _hizli.isNotEmpty && _kat == null) _kat = 'hizli';
        _ilkYukleme = false;
        _yukleniyor = false;
      });
  }

  Future<void> _katalogYukle({bool onbellekIlk = false}) async {
    if (onbellekIlk) {
      try {
        final ham = await _d.onbellekOku(_katalogDepo);
        if (ham != null && mounted && _urunler.isEmpty) _katalogKoy(HsKatalog(ham));
      } catch (_) {}
    }
    try {
      final ham = await _hs.katalogHam();
      if (!mounted) return;
      final k = HsKatalog(ham);
      _katalogKoy(k);
      unawaited(_d.onbellekYaz(_katalogDepo, ham));
      // Kalıcı görsel önbelleği (1.2.208): kalkan görsel silinir, yeni görsel bir kez iner.
      unawaited(GorselOnbellek.esitle(k.urunler.map((u) => u.gorsel), kume: 'hizli'));
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Ürünler yüklenemedi', e.mesaj, hata: true);
    } finally {
      if (mounted) setState(() => _yukleniyor = false);
    }
  }

  /* ───────── sepetler ───────── */

  void _geriYukle() {
    try {
      final ham = _d.tercihOku(_depo);
      if (ham == null) return;
      final v = hsJ(jsonDecode(ham));
      final l = [for (final s in hsL(v['s'])) HsSepet.jsondan(s)];
      if (l.isEmpty) return;
      hsSepetleriNumarala(l);
      _sepetler
        ..clear()
        ..addAll(l);
      final a = hsI(v['a'], l.first.id);
      _aktifId = l.any((s) => s.id == a) ? a : l.first.id;
    } catch (_) {}
  }

  void _sakla() {
    unawaited(_d.tercihYaz(_depo, jsonEncode({'s': [for (final s in _sepetler) s.json()], 'a': _aktifId})));
  }

  void _degis(VoidCallback f) {
    setState(f);
    _sakla();
    _kampanyaHesapla();
    _musteriYayinla();
  }

  void _odakla() {
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) _odak.requestFocus();
  }

  void _yeniSepet() => _degis(() {
        final id = _sepetler.map((s) => s.id).fold(0, math.max) + 1;
        _sepetler.add(HsSepet(id));
        hsSepetleriNumarala(_sepetler);
        _aktifId = id;
      });

  Future<void> _sepetiKapat(HsSepet s, {bool sor = true}) async {
    if (sor && s.satirlar.isNotEmpty && !await onayla(context, '${s.ad} içindeki ürünler silinsin mi?', '', onay: 'Sil', tehlikeli: true)) return;
    _degis(() {
      _sepetler.remove(s);
      if (_sepetler.isEmpty) _sepetler.add(HsSepet(1));
      hsSepetleriNumarala(_sepetler);
      if (!_sepetler.any((x) => x.id == _aktifId)) _aktifId = _sepetler.first.id;
    });
  }

  Future<void> _sepetiTemizle() async {
    final s = _aktif;
    if (s.satirlar.isEmpty) return;
    if (!await onayla(context, 'Sepet temizlensin mi?', '', onay: 'Temizle', tehlikeli: true)) return;
    _degis(() {
      s.satirlar.clear();
      s.indirim = null;
      s.kupon = null;
    });
    _odakla();
  }

  /* ───────── ekleme ───────── */

  void _vurgula(String uid) {
    _sonEklenen = uid;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_satirKaydir.hasClients) Hareket.kaydir(_satirKaydir, _satirKaydir.position.maxScrollExtent, sure: Hareket.kisa, egri: Curves.easeOut);
    });
    Timer(const Duration(milliseconds: 900), () {
      if (mounted && _sonEklenen == uid) setState(() => _sonEklenen = null);
    });
  }

  String _uid() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(1 << 16)}';

  Future<void> _ekle(HsUrun u, {int? gram, int adet = 1, HsDara? dara, int? tutar}) async {
    if (_fiyatSor) {
      setState(() => _fiyatSor = false);
      final ekle = await hsFiyatSorPenceresi(context, urun: u, adet: adet, yuzGram: _ayar.yuzGramGoster);
      if (ekle && mounted) await _ekle(u, adet: adet);
      _odakla();
      return;
    }
    if (!u.satista) {
      context.bildir2('${u.ad} satışa kapalı', 'Ürün tükendi olarak işaretli.', hata: true);
      hsBip(false);
      return;
    }
    if (gram == null && u.tartili) {
      await _tartiAc(u);
      return;
    }
    final l = _aktif.satirlar;
    if (gram == null) {
      final var_ = l.where((s) => s.urun.id == u.id && s.gram == null && s.birimMinor == null && s.cesitli == null && !s.porsiyon).firstOrNull;
      if (var_ != null) {
        _degis(() {
          var_.qty = math.min(999, var_.qty + adet);
          _vurgula(var_.uid);
        });
        hsBip(true);
        _odakla();
        return;
      }
    }
    final sk = _ayar.sonKullanma ? _skt[u.id] : null;
    if (sk != null && sk.gun < 0) {
      context.bildir2('${u.ad}: SKT geçti', "${sk.lot != null ? '${sk.lot} lotunun' : 'Bir partinin'} SKT'si geçti (${sk.skt}). Elinizdekinin tarihini kontrol edin.", hata: true);
    }
    final s = HsSatir(uid: _uid(), urun: u, qty: gram == null ? math.min(999, adet) : 1, gram: gram, dara: gram != null ? dara : null, tutarMinor: gram != null ? tutar : null);
    _degis(() {
      l.add(s);
      _vurgula(s.uid);
    });
    hsBip(true);
    _zararUyar(s);
    _odakla();
  }

  void _zararUyar(HsSatir s) {
    if (s.zararina) context.bildir2('Zararına satış', '${s.urun.ad}: satış fiyatı alış maliyetinin altında — zararına satılıyor.', hata: true);
  }

  HsDara? _daraOku() {
    final h = _d.tercihOku('bbp_terazi_dara');
    if (h == null) {
      // Kuruyemişçi / tatlıcı ilk kullanım: listedeki ilk dara seçili gelsin.
      return _gramTuru && _daralar.isNotEmpty ? _daralar.first : null;
    }
    try {
      final o = hsJ(jsonDecode(h));
      final g = hsI(o['g']);
      return g > 0 ? HsDara(ad: '${o['ad'] ?? ''}', gram: g, urunId: hsIn(o['u'])) : null;
    } catch (_) {
      final g = int.tryParse(h) ?? 0;
      return g > 0 ? HsDara(ad: '', gram: g) : null;
    }
  }

  void _daraYaz(HsDara? d) => unawaited(_d.tercihYaz('bbp_terazi_dara', jsonEncode({'g': d?.gram ?? 0, 'ad': d?.ad ?? '', 'u': d?.urunId})));

  /// Ürün başına dara hafızası (web bbp_urun_dara_v1): her tartılı ürün en son
  /// kullanılan darayı hatırlar → bir kez seçilir, sonra hep otomatik gelir.
  static const _urunDaraAnahtar = 'bbp_urun_dara_v1';
  Map<String, dynamic> _urunDaraHarita() {
    try {
      return Map<String, dynamic>.of(hsJ(jsonDecode(_d.tercihOku(_urunDaraAnahtar) ?? '{}')));
    } catch (_) {
      return {};
    }
  }

  /// TARTI v5 (web bbp_urun_son_gram_v1): ürünün son tartılan gramajı → "son" kısayolu.
  static const _sonGramAnahtar = 'bbp_urun_son_gram_v1';
  Map<String, dynamic> _sonGramHarita() {
    try {
      return Map<String, dynamic>.of(hsJ(jsonDecode(_d.tercihOku(_sonGramAnahtar) ?? '{}')));
    } catch (_) {
      return {};
    }
  }

  void _sonGramYaz(HsUrun u, int gram) {
    if (u.id <= 0 || gram <= 0) return;
    final h = _sonGramHarita()..['${u.id}'] = gram;
    if (h.length > 400) h.remove(h.keys.first);
    unawaited(_d.tercihYaz(_sonGramAnahtar, jsonEncode(h)));
  }

  ({HsDara? dara, bool otomatik}) _urunDaraOku(HsUrun u) {
    final k = _urunDaraHarita()['${u.id}'];
    if (k is Map) {
      final g = hsI(k['g']);
      return (dara: g > 0 ? HsDara(ad: '${k['ad'] ?? ''}', gram: g, urunId: hsIn(k['u'])) : null, otomatik: true);
    }
    return (dara: _daraOku(), otomatik: false);
  }

  void _urunDaraYaz(HsUrun u, HsDara? d) {
    if (u.id <= 0) return;
    final h = _urunDaraHarita()..['${u.id}'] = {'g': d?.gram ?? 0, 'ad': d?.ad ?? '', 'u': d?.urunId};
    unawaited(_d.tercihYaz(_urunDaraAnahtar, jsonEncode(h)));
  }

  Future<List<HsDara>?> _daraDuzenle() async {
    final l = await hsDaraPenceresi(context,
        api: _hs, mevcut: _daralar, ambalajUrunleri: _urunler.where((u) => u.stokTakip && !u.tartili).toList());
    if (l != null && mounted) setState(() => _daralar = l);
    return l;
  }

  /// Tartı penceresi; [satir] verilirse yeniden tartar.
  Future<void> _tartiAc(HsUrun u, {HsSatir? satir}) async {
    final dm = satir != null ? (dara: satir.dara, otomatik: false) : _urunDaraOku(u);
    final r = await hsTartiPenceresi(
      context,
      urun: u,
      daralar: _daralar,
      terazi: _terazi,
      teraziBagla: _ayar.terazi ? _teraziAc : null,
      baslangicDara: dm.dara,
      daraOtomatik: dm.otomatik,
      yenidenTart: satir != null,
      birim: _ayar.tartiBirim,
      gramajlar: _ayar.gramajlar,
      daraSecildi: (d) {
        _daraYaz(d);
        _urunDaraYaz(u, d);
      },
      daraDuzenle: _ayar.daraDuzenle ? _daraDuzenle : null,
      sonGram: hsI(_sonGramHarita()['${u.id}']),
    );
    if (r == null || !mounted) {
      _odakla();
      return;
    }
    _urunDaraYaz(u, r.dara);
    if (r.tutar == null) _sonGramYaz(u, r.gram); // ağırlıkla tartıldıysa hatırla (web sonGramYaz)
    if (satir != null) {
      _degis(() {
        satir
          ..gram = r.gram
          ..birimMinor = null
          ..dara = r.dara
          ..tutarMinor = r.tutar;
        _vurgula(satir.uid);
      });
      hsBip(true);
      _odakla();
    } else {
      await _ekle(u, gram: r.gram, dara: r.dara, tutar: r.tutar);
    }
  }

  /* ───────── barkod ───────── */

  Future<void> _barkodCoz(String kod, [int n = 1]) async {
    kod = kod.trim();
    if (kod.isEmpty) return;
    final y = hsYerelBarkod(_urunler, kod, n);
    if (y != null) {
      if (y.carpan > 1) context.bildir2(y.urun.ad, 'Koli: ${y.adet} adet eklendi.');
      await _ekle(y.urun, gram: y.gram, adet: y.adet);
      return;
    }
    setState(() => _okunuyor = true);
    try {
      final v = await _hs.barkod(kod);
      if (!mounted) return;
      if (v != null) {
        await _ekle(v.urun, gram: v.gram, adet: v.adet * (v.gram != null ? 1 : n));
        return;
      }
      hsBip(false);
      if (_ayar.urunEkle) {
        context.bildir2('$kod barkodlu ürün yok', 'Hemen ekleyebilirsiniz.', hata: true);
        await _urunFormu(null, barkod: kod);
      } else {
        context.bildir2('$kod barkodlu ürün bulunamadı', '', hata: true);
      }
    } on ApiHata catch (e) {
      hsBip(false);
      if (mounted) context.bildir2('Barkod okunamadı', hsHataMetni(e), hata: true);
    } finally {
      if (mounted) setState(() => _okunuyor = false);
      _odakla();
    }
  }

  Future<void> _araEnter() async {
    final c = hsCarpanAyir(_ara.text);
    if (c.q.isEmpty) return;
    if (RegExp(r'^\d{4,}$').hasMatch(c.q)) {
      _ara.clear();
      setState(() {});
      await _barkodCoz(c.q, c.n);
      return;
    }
    final kodla = _urunler.where((u) => u.kod == c.q || u.barkod == c.q).firstOrNull;
    final g = kodla != null ? [kodla] : _gorunen;
    if (g.length == 1) {
      _ara.clear();
      setState(() {});
      await _ekle(g.first, adet: c.n);
    }
  }

  /// Arama kutusu boşken: + / − son satırın adedi (tartılıda yeniden tart), Delete son satırı siler.
  KeyEventResult _araTus(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || _ara.text.isNotEmpty) return KeyEventResult.ignored;
    final l = _aktif.satirlar;
    if (l.isEmpty) return KeyEventResult.ignored;
    final s = l.where((x) => x.uid == _sonEklenen).firstOrNull ?? l.last;
    final arti = e.character == '+' || e.logicalKey == LogicalKeyboardKey.numpadAdd;
    final eksi = e.character == '-' || e.logicalKey == LogicalKeyboardKey.numpadSubtract;
    if (arti || eksi) {
      if (s.gram != null) {
        _tartiAc(s.urun, satir: s);
      } else {
        _adet(s, arti ? 1 : -1);
      }
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.delete) {
      _degis(() => l.remove(s));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _adet(HsSatir s, int d) => _degis(() {
        final n = s.qty + d;
        if (s.ozel != null && n > 0) return; // özel sipariş satırı tek adet
        if (n <= 0) {
          _aktif.satirlar.remove(s);
        } else {
          s.qty = math.min(s.porsiyon ? hsEnCokPorsiyon : 999, n);
          _vurgula(s.uid);
        }
      });

  /* ───────── klavye: F tuşları + odak dışı okutma ───────── */

  bool get _ustte => mounted && (ModalRoute.of(context)?.isCurrent ?? true);

  bool _tusDinle(KeyEvent e) {
    if (e is! KeyDownEvent || !mounted) return false;
    _okuyucuIzle(e);
    if (!_ustte) return false;
    final k = e.logicalKey;
    final f = <LogicalKeyboardKey, VoidCallback>{
      LogicalKeyboardKey.f1: () => _ode('cash'),
      LogicalKeyboardKey.f2: () {
        final y = _kartK;
        if (y != null) _ode(y);
      },
      LogicalKeyboardKey.f3: _fiyatSorDegistir,
      LogicalKeyboardKey.f4: _parcali,
      LogicalKeyboardKey.f6: _cesitli,
      LogicalKeyboardKey.f7: _indirim,
      LogicalKeyboardKey.f9: _sonSatislar,
      LogicalKeyboardKey.f10: _musteriDegistir,
    }[k];
    if (f != null) {
      f();
      return true;
    }
    final odak = FocusManager.instance.primaryFocus;
    if (odak == _odak || odak?.context?.widget is EditableText) return false;
    final simdi = DateTime.now();
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      final kod = _tampon;
      _tampon = '';
      if (kod.length >= 4) {
        _barkodCoz(kod);
        return true;
      }
      return false;
    }
    final ch = e.character;
    if (ch != null && ch.length == 1 && RegExp(r'[0-9A-Za-z\-.]').hasMatch(ch)) {
      if (simdi.difference(_sonTus).inMilliseconds > 60) _tampon = '';
      _tampon += ch;
      _sonTus = simdi;
    }
    return false;
  }

  /// Okuyucu algılama: tuşlar arası ort. < 35 ms ve ≥ 6 karakter + Enter.
  void _okuyucuIzle(KeyEvent e) {
    final t = DateTime.now();
    if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final kod = _okTampon;
      final ort = kod.length > 1 ? _okSon.difference(_okIlk).inMilliseconds / (kod.length - 1) : 999;
      _okTampon = '';
      if (kod.length >= 6 && ort < 35) {
        _okuyucuSon = t;
        _okSonKod = kod;
        _okOturum++;
        unawaited(_d.tercihYaz('hs_okuyucu_son', '${t.millisecondsSinceEpoch}'));
        _okBekleyen++;
        _okZaman?.cancel();
        _okZaman = Timer(const Duration(seconds: 4), _okuyucuBildir);
      }
      return;
    }
    final ch = e.character;
    if (ch != null && ch.length == 1) {
      if (t.difference(_okSon).inMilliseconds > 80) {
        _okTampon = '';
        _okIlk = t;
      }
      _okTampon += ch;
      _okSon = t;
    }
  }

  String get _cihazAnahtar {
    var a = _d.tercihOku('hs_cihaz');
    if (a == null || !RegExp(r'^[A-Za-z0-9-]{8,64}$').hasMatch(a)) {
      a = 'k-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}-${math.Random().nextInt(1 << 30).toRadixString(36)}';
      unawaited(_d.tercihYaz('hs_cihaz', a));
    }
    return a;
  }

  Future<void> _okuyucuBildir() async {
    final n = _okBekleyen;
    _okBekleyen = 0;
    try {
      await _hs.okuyucu(_cihazAnahtar, math.min(500, n));
    } catch (_) {
      _okBekleyen += n;
    }
  }

  /* ───────── kampanya (sunucuda) ───────── */

  void _kampanyaHesapla() {
    _kampanyaZaman?.cancel();
    final s = _aktif;
    final imza = s.imza;
    if ((!_ayar.kampanyaVar && s.kupon == null) || s.satirlar.isEmpty) {
      _kampanya = null;
      _kampanyaImza = imza;
      _kampanyaBekliyor = false;
      return;
    }
    _kampanyaBekliyor = true;
    _kampanyaZaman = Timer(const Duration(milliseconds: 180), () async {
      try {
        final v = await _hs.hesapla(s.satirlar, s.kupon);
        if (!mounted || imza != _aktif.imza) return;
        setState(() {
          _kampanya = v;
          _kampanyaImza = imza;
        });
      } catch (_) {
        if (mounted && imza == _aktif.imza) {
          setState(() {
            _kampanya = null;
            _kampanyaImza = imza;
          });
        }
      } finally {
        if (mounted && imza == _aktif.imza) {
          setState(() => _kampanyaBekliyor = false);
          _musteriYayinla();
        }
      }
    });
  }

  Map<String, dynamic>? get _kampanyaGecerli => _kampanyaImza == _aktif.imza ? _kampanya : null;
  int get _kampanyaMinor => hsI(_kampanyaGecerli?['toplam_minor']);
  int get _indirimMinor => indirimTutari(_aktif.araToplam - _kampanyaMinor, _aktif.indirim);
  int get _toplam => math.max(0, _aktif.araToplam - _kampanyaMinor - _indirimMinor);

  Future<void> _kampanyaBekle() async {
    final bas = DateTime.now();
    while (_kampanyaBekliyor && DateTime.now().difference(bas).inMilliseconds < 3000) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /* ───────── müşteri ekranı ───────── */

  void _musteriYayinla() {
    final s = _aktif;
    if (s.satirlar.isEmpty) {
      _musteri.bosalt();
      return;
    }
    _musteri.yayinla(
      kalemler: [
        for (final x in s.satirlar)
          MusteriEkranKalem(
            ad: x.ad,
            adet: x.gram != null ? 1 : x.qty,
            birim: x.gram != null ? x.tutar : x.birimFiyat,
            tutar: x.tutar,
            not: x.gram != null ? hsKg(x.gram!) : x.porsiyonYazi,
          ),
      ],
      indirim: _kampanyaMinor + _indirimMinor,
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
    _musteri.marka(o.isletme, logo == null ? null : (logo.startsWith('http') ? logo : _d.api.taban.resolve(logo).toString()), o.musteriEkrani);
    _musteriYayinla();
  }

  Future<void> _musteriDegistir() async {
    if (!_musteri.destekli) {
      context.bildir2('Müşteri ekranı', 'Bu cihazda müşteri ekranı desteklenmiyor.', hata: true);
      return;
    }
    if (_musteri.acik.value) {
      await _musteri.kapat();
      unawaited(_d.tercihYaz(MusteriEkrani.otomatikTercih, '0'));
      if (mounted) setState(() {});
      return;
    }
    if (Platform.isAndroid && !await _musteri.ikinciEkranVar()) {
      if (mounted) context.bildir2('İkinci ekran bulunamadı', 'Müşteri ekranı çift ekranlı cihazlarda açılır.', hata: true);
      return;
    }
    await _musteri.ac();
    unawaited(_d.tercihYaz(MusteriEkrani.otomatikTercih, '1'));
    _musteriYayinla();
    if (mounted) setState(() {});
  }

  /* ───────── araçlar ───────── */

  void _fiyatSorDegistir() {
    setState(() => _fiyatSor = !_fiyatSor);
    if (_fiyatSor) context.bildir2('Fiyat sorgulama', 'Ürünü okutun ya da dokunun — sepete eklenmez.');
    _odakla();
  }

  Future<void> _cesitli() async {
    final r = await hsCesitliPenceresi(context, sonKdv: _d.tercihOku('bbp_cesitli_kdv') ?? '20');
    if (r == null || !mounted) {
      _odakla();
      return;
    }
    unawaited(_d.tercihYaz('bbp_cesitli_kdv', r.kdv));
    final s = HsSatir(uid: _uid(), urun: HsUrun.cesitli(ad: r.ad, fiyat: r.fiyat, kdv: r.kdv), qty: r.qty, birimMinor: r.fiyat, cesitli: (ad: r.ad, kdv: r.kdv));
    _degis(() {
      _aktif.satirlar.add(s);
      _vurgula(s.uid);
    });
    hsBip(true);
    _odakla();
  }

  Future<void> _indirim() async {
    if (_aktif.satirlar.isEmpty) {
      context.bildir2('İndirim', 'Önce sepete ürün ekleyin.', hata: true);
      return;
    }
    final r = await hsIndirimPenceresi(context, taban: _aktif.araToplam - _kampanyaMinor, mevcut: _aktif.indirim);
    if (r != null) _degis(() => _aktif.indirim = r.indirim);
    _odakla();
  }

  Future<void> _kupon() async {
    final r = await hsKuponPenceresi(context, mevcut: _aktif.kupon);
    if (r != null) _degis(() => _aktif.kupon = (r.kod?.trim().isEmpty ?? true) ? null : r.kod!.trim());
    _odakla();
  }

  String _yontemAdi(String k) =>
      _ayar.yontemler.where((y) => y.k == k).firstOrNull?.ad ?? const {'cash': 'Nakit', 'credit_card': 'Kredi kartı', 'on_account': 'Veresiye'}[k] ?? k;

  Future<void> _sonSatislar() async {
    final r = await hsSonSatislarPenceresi(context, api: _hs, iadeYetki: _ayar.iade, yontemAdi: _yontemAdi);
    if (r != null) unawaited(_katalogYukle());
    _odakla();
  }

  Future<void> _urunFormu(HsUrun? u, {String barkod = ''}) async {
    if (u == null && !_ayar.urunEkle) return;
    if (u != null && !_ayar.urunDuzenle) return;
    final r = await hsUrunFormu(context, api: _hs, urun: u, barkod: barkod, reyonlar: _reyonlar, varsayilanKat: _kat is int ? _kat as int : null, fiyatYetki: _ayar.fiyatYetki, isaretler: _urunIsaretleri, porsiyon: _ayar.porsiyon);
    if (r == null || !mounted) {
      _odakla();
      return;
    }
    setState(() {
      final i = _urunler.indexWhere((x) => x.id == r.id);
      _urunler = i >= 0 ? ([..._urunler]..[i] = r) : [r, ..._urunler];
    });
    context.bildir2(u == null ? '${r.ad} eklendi' : '${r.ad} güncellendi', '');
    unawaited(_katalogYukle());
    if (u == null && !_duzenle) {
      await _ekle(r);
    } else {
      _odakla();
    }
  }

  void _urunTikla(HsUrun u) {
    if (_duzenle) {
      _urunFormu(u);
      return;
    }
    final c = hsCarpanAyir(_ara.text);
    if (c.n > 1) {
      _ara.clear();
      setState(() {});
    }
    // Börekçi: porsiyonlu üründe önce "Kilo ile / Porsiyon" sorulur (barkod/terazi
    // etiketiyle gelen satış eskisi gibi doğrudan kilo — _ekle yolu).
    if (_ayar.porsiyonlu(u) && u.satista && !_fiyatSor) {
      _porsiyonSor(u, adet: c.n);
      return;
    }
    _ekle(u, adet: c.n);
  }

  Future<void> _porsiyonSor(HsUrun u, {int adet = 1}) async {
    final r = await hsPorsiyonPenceresi(context, urun: u, adet: adet);
    if (r == null || !mounted) {
      _odakla();
      return;
    }
    if (r.kilo) {
      await _tartiAc(u);
    } else {
      _porsiyonEkle(u, r.adet);
    }
  }

  /// Porsiyon satırı: aynı ürünün (fiyatı değişmemiş) porsiyon satırı varsa adet artar.
  void _porsiyonEkle(HsUrun u, int adet) {
    final l = _aktif.satirlar;
    final var_ = l.where((s) => s.porsiyon && s.urun.id == u.id && s.birimMinor == null).firstOrNull;
    if (var_ != null) {
      _degis(() {
        var_.qty = math.min(hsEnCokPorsiyon, var_.qty + adet);
        _vurgula(var_.uid);
      });
    } else {
      final s = HsSatir(uid: _uid(), urun: u, qty: adet.clamp(1, hsEnCokPorsiyon), porsiyon: true);
      _degis(() {
        l.add(s);
        _vurgula(s.uid);
      });
      _zararUyar(s);
    }
    hsBip(true);
    _odakla();
  }

  /* ───────── ödeme ───────── */

  String? get _kartK =>
      _ayar.yontemler.where((y) => y.k == 'credit_card').firstOrNull?.k ?? _ayar.yontemler.where((y) => y.k == 'debit_card').firstOrNull?.k;
  bool get _nakitVar => _ayar.yontemler.any((y) => y.k == 'cash');

  Future<bool> _odemeHazir() async {
    if (_aktif.satirlar.isEmpty || _islem) return false;
    await _kampanyaBekle();
    if (!mounted) return false;
    if (_aktif.kupon != null && _kampanyaGecerli?['kupon_gecersiz'] == true) {
      context.bildir2('Kupon geçersiz', 'Kupon “${_aktif.kupon}” geçersiz. Kuponu kaldırın ya da düzeltin.', hata: true);
      return false;
    }
    return true;
  }

  Future<void> _ode(String yontem) async {
    if (!_ayar.yontemler.any((y) => y.k == yontem) || !await _odemeHazir() || !mounted) return;
    final toplam = _toplam;
    int? alinan;
    if (yontem == 'cash') {
      final r = await hsNakitPenceresi(context, toplam);
      if (r == null) {
        _odakla();
        return;
      }
      alinan = r > 0 ? r : null;
    } else {
      if (!await hsKartOnayPenceresi(context, yontemAd: _yontemAdi(yontem), toplam: toplam, yontem: yontem)) {
        _odakla();
        return;
      }
    }
    await _gonder([(method: yontem, amount: toplam, tendered: alinan)]);
  }

  Future<void> _parcali() async {
    if (!await _odemeHazir() || !mounted) return;
    final l = await hsParcaliPenceresi(context, toplam: _toplam, yontemler: _ayar.yontemler);
    if (l == null || l.isEmpty) {
      _odakla();
      return;
    }
    await _gonder(l);
  }

  Future<void> _veresiye() async {
    if (!_ayar.veresiye || !await _odemeHazir() || !mounted) return;
    final r = await hsVeresiyePenceresi(context,
        api: _hs, toplam: _toplam, nakitVar: _nakitVar, listeYetki: _ayar.veresiyeListe, ekleYetki: _ayar.veresiyeEkle);
    if (r == null) {
      _odakla();
      return;
    }
    await _gonder(r.pesin > 0 && _nakitVar ? [(method: 'cash', amount: r.pesin, tendered: null)] : const [], cariId: r.cari.id);
  }

  Future<void> _gonder(List<HsOdeme> odemeler, {int? cariId, String? pin}) async {
    if (_islem) return;
    final sepet = _aktif;
    setState(() => _islem = true);
    HsSatisSonuc? v;
    String? onay;
    final sktSatilan = {
      for (final s in sepet.satirlar)
        if (s.cesitli == null && _ayar.sonKullanma && _skt.containsKey(s.urun.id)) s.urun.id: '${s.urun.ad} (${hsSktYazi(_skt[s.urun.id]!)})',
    };
    try {
      v = await _hs.tamamla(
        sepet: sepet,
        odemeler: odemeler,
        cariId: cariId,
        onayPin: pin,
        anahtar: 'hs${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(1 << 20)}',
      );
    } on HsOnayGerekli catch (e) {
      onay = e.mesaj;
    } on ApiHata catch (e) {
      if (mounted) context.bildir2('Satış tamamlanamadı', hsHataMetni(e), hata: true);
    } finally {
      if (mounted) setState(() => _islem = false);
    }
    if (!mounted) return;
    if (onay != null) {
      final p = await hsOnayPenceresi(context, api: _hs, mesaj: onay, islem: sepet.indirim != null ? 'indirim' : 'fiyat');
      if (p != null && mounted) await _gonder(odemeler, cariId: cariId, pin: p);
      _odakla();
      return;
    }
    if (v == null) {
      _odakla();
      return;
    }
    if (v.maliBekleyen.isNotEmpty && !await _maliBekle(v.id, v.maliBekleyen)) {
      _odakla();
      return;
    }
    if (!mounted) return;
    final ozeller = [
      for (final s in sepet.satirlar)
        if (s.ozel != null) (id: s.ozel!.id, tur: s.ozel!.tur, tutar: s.tutar),
    ];
    if (ozeller.isNotEmpty) unawaited(_osOdemeleri(v.id, ozeller));
    _degis(() {
      sepet.satirlar.clear();
      sepet.indirim = null;
      sepet.kupon = null;
      if (_sepetler.length > 1) {
        _sepetler.remove(sepet);
        hsSepetleriNumarala(_sepetler);
        if (!_sepetler.any((x) => x.id == _aktifId)) _aktifId = _sepetler.first.id;
      }
    });
    _musteri.odendi(v.toplam);
    if (sktSatilan.isNotEmpty) context.bildir2("SKT'li ürün satıldı", sktSatilan.values.join(', '));
    unawaited(_katalogYukle());
    await _sonucGoster(v);
    _musteriYayinla();
    _odakla();
  }

  /// Mali cihaz bekleme penceresi (bekleniyor → başarılı / hata); red/iptalde satış iptal, sepet kalır.
  Future<bool> _maliBekle(int siparisId, List<int> idler) async {
    final r = await maliBeklemeAc(context, odemeIdleri: idler);
    if (r.sonuc == MaliSonuc.red) {
      try {
        await _hs.maliIptal(siparisId);
      } on ApiHata catch (_) {}
      return false;
    }
    return true;
  }

  Future<void> _sonucGoster(HsSatisSonuc v) async {
    final kapat = Timer(Duration(milliseconds: v.paraUstu > 0 ? 6000 : 2500), () {
      if (mounted) Navigator.of(context, rootNavigator: true).maybePop();
    });
    await pencereAc<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: Dokun(
          onTap: () => Navigator.pop(ctx),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.check_circle_rounded, size: 56, color: Renk.basari),
              const SizedBox(height: 8),
              Text('Satış tamamlandı · #${v.id}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(para(v.toplam), style: TextStyle(fontSize: 15, color: Renk.ikinci)),
              if (v.paraUstu > 0) ...[
                const SizedBox(height: 14),
                Text('PARA ÜSTÜ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Renk.soluk, letterSpacing: .8)),
                Text(para(v.paraUstu), style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: Renk.basari)),
              ],
              if (v.veresiye > 0) ...[
                const SizedBox(height: 10),
                Text('Veresiye: ${para(v.veresiye)}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Renk.uyari)),
              ],
            ]),
          ),
        ),
      ),
    );
    kapat.cancel();
  }

  /// Okuyucu test penceresi (web okp).
  Future<void> _okuyucuAc() async {
    await hsOkuyucuPenceresi(context, sonOkutma: _okuyucuSon, sonKod: _okSonKod, oturumOkutma: _okOturum, okundu: (_) {
      // Okutma genel dinleyicide de algılanır (_okuyucuIzle); yalnız ekranı tazele.
      if (mounted) setState(() {});
    });
    if (mounted) setState(() {});
    _odakla();
  }

  /// Terazi bağlantısı penceresi (web TeraziPenceresi).
  Future<void> _teraziAc() async {
    await hsTeraziPenceresi(context,
        terazi: _terazi,
        ayar: hsTeraziAyarOku(_d.tercihOku(hsTeraziAyarAnahtari)),
        kaydet: (a) => unawaited(_d.tercihYaz(hsTeraziAyarAnahtari, hsTeraziAyarYaz(a))));
    _odakla();
  }

  /* ───────── çizim (web Index.vue şablonu + scoped CSS birebir) ───────── */

  List<HsUrun> get _gorunen => hsGorunen(_urunler, _ara.text, _kat, hizli: _hizli, sktSira: _sktSira);

  bool get _aramaVar => hsCarpanAyir(_ara.text).q.isNotEmpty;

  String get _baslik {
    if (_aramaVar) return 'Arama sonuçları';
    if (_kat == 'hizli') return 'Hızlı ürünler';
    if (_kat == 'skt') return "SKT'si yaklaşan ürünler — önce bunları satın";
    if (_kat == null) return 'Tüm ürünler';
    return '${_kategoriler.where((k) => hsI(k['id']) == _kat).firstOrNull?['ad'] ?? 'Ürünler'}';
  }

  /// Web katSec: kategori seçilince panel kapanır, ürünler tüm genişliği kullanır.
  void _katSec(Object? k) {
    setState(() {
      _kat = k;
      _ara.clear();
      if (_telefon) _katPanel = false;
    });
    _odakla();
  }

  /// Sol panel öğeleri (web .hs-kp-k): Tümü · Hızlı · SKT yaklaşan · kategoriler.
  List<_KatOge> get _katOgeleri => [
        _KatOge('Tümü', null, '${_urunler.length} ürün', ikon: Icons.grid_view_rounded, zemin: Renk.markaAcik, renk: Renk.marka),
        if (_hizli.isNotEmpty)
          _KatOge('Hızlı', 'hizli', '${_hizli.length} ürün', ikon: Icons.auto_awesome_outlined, zemin: const Color(0xFFFEF3C7), renk: const Color(0xFFB45309)),
        if (_ayar.sonKullanma && _sktSira.isNotEmpty)
          _KatOge('SKT yaklaşan', 'skt', '${_sktSira.length} ürün · 7 gün', ikon: Icons.calendar_today_outlined, zemin: const Color(0xFFFDECEB), renk: const Color(0xFFB42318)),
        for (final k in _kategoriler)
          () {
            final id = hsI(k['id']);
            final r = _hexRenk(k['renk']) ?? _renk(id);
            final ad = '${k['ad'] ?? ''}';
            final ikon = '${k['ikon'] ?? ''}'.trim();
            return _KatOge(ad, id, '${hsI(k['adet'], _urunler.where((u) => u.kategoriId == id).length)} ürün',
                gorsel: hsGorselMi(k['gorsel']), harf: ikon.isNotEmpty ? ikon : _basHarf(ad), zemin: r.withValues(alpha: 0x22 / 255), renk: r);
          }(),
      ];

  Widget _kpSatir(_KatOge o) {
    final sec = _kat == o.id && !_aramaVar;
    final yazi = sec ? Colors.white : Renk.yazi;
    return Material(
      color: sec ? Renk.marka : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: Dokun(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _katSec(o.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(children: [
            _katAvatar(o, sec),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.3, color: yazi)),
                Text(o.alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, height: 1.3, color: sec ? Colors.white : Renk.ikinci)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  /// Web .hs-kat-g: 36 px yuvarlak; görsel ya da simge / baş harf (renk + 22 saydamlık).
  Widget _katAvatar(_KatOge o, bool sec) => Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(shape: BoxShape.circle, color: sec ? Colors.white.withValues(alpha: .92) : (o.gorsel != null ? Renk.ic : o.zemin)),
        child: o.gorsel != null
            ? hsGorselCiz(o.gorsel!, yedek: Text(_basHarf(o.ad), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: o.renk)))
            : o.ikon != null
                ? Icon(o.ikon, size: 20, color: o.renk)
                : Text(o.harf ?? '?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: o.renk)),
      );

  /// Web .hs-ust-btn: 48 px, köşe 12, kenarlı; etiket yalnız geniş ekranda (2xl).
  Widget _ustBtn({required Widget ikon, required String ipucu, String? etiket, VoidCallback? bas, Color? zemin, Color? kenar, Color? renk, List<Widget> ek = const []}) {
    final r = BorderRadius.circular(12);
    return Tooltip(
      message: ipucu,
      child: Material(
        color: zemin ?? Renk.yuzey,
        shape: RoundedRectangleBorder(borderRadius: r, side: BorderSide(color: kenar ?? Renk.cizgi)),
        child: Dokun(
          borderRadius: r,
          onTap: bas,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48, maxHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: IconTheme.merge(
                data: IconThemeData(size: 18, color: renk ?? Renk.yazi),
                child: DefaultTextStyle.merge(
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: renk ?? Renk.yazi),
                  child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                    ikon,
                    ...ek,
                    if (etiket != null) ...[const SizedBox(width: 6), Text(etiket)],
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String get _okuyucuDurum {
    final son = _okuyucuSon;
    if (son == null) return 'yok';
    return DateTime.now().difference(son).inMinutes < 30 ? 'aktif' : 'bekliyor';
  }

  String _okuyucuOnce() {
    final son = _okuyucuSon;
    if (son == null) return 'henüz okutma yok';
    final dk = DateTime.now().difference(son).inMinutes;
    if (dk < 1) return 'az önce';
    if (dk < 60) return '$dk dk önce';
    final sa = dk ~/ 60;
    return sa < 24 ? '$sa sa önce' : '${sa ~/ 24} gün önce';
  }

  Widget _okuyucuBtn(double w) {
    final d = _okuyucuDurum;
    final nokta = d == 'aktif' ? const Color(0xFF12B76A) : (d == 'bekliyor' ? const Color(0xFFF79009) : const Color(0xFF98A2B3));
    return _ustBtn(
      ikon: HsBarkodIkon(boyut: 18, renk: Renk.yazi),
      ipucu: 'Barkod okuyucu: ${d == 'aktif' ? 'aktif' : d == 'bekliyor' ? 'son okutma ${_okuyucuOnce()}' : 'henüz okutma yok'} — test etmek için dokunun',
      kenar: d == 'aktif' ? const Color(0xFFABEFC6) : null,
      bas: _okuyucuAc,
      ek: [
        const SizedBox(width: 6),
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: nokta,
            boxShadow: d == 'aktif' ? const [BoxShadow(color: Color(0x2E12B76A), spreadRadius: 3)] : null,
          ),
        ),
        if (w >= 1280) ...[const SizedBox(width: 6), Text(d == 'aktif' ? 'Okuyucu aktif' : d == 'bekliyor' ? 'Okuyucu' : 'Okuyucu ?')],
      ],
    );
  }

  Widget _teraziBtn(bool yazili) => ListenableBuilder(
        listenable: _terazi,
        builder: (_, _) {
          final t = _terazi;
          final g = t.gram;
          final renk = !t.bagli ? null : (t.sabit ? Renk.basari : Renk.uyari);
          return _ustBtn(
            ikon: const Icon(Icons.balance_rounded),
            ipucu: 'Terazi bağlantısı',
            etiket: t.bagli ? '${g == null ? '—' : hsKgSayi(g)} kg' : (yazili ? 'Terazi' : null),
            kenar: renk,
            renk: renk,
            bas: _teraziAc,
          );
        },
      );

  /// Web .hs input[type=search]: 48 px, köşe 12; solda birincil renkte barkod simgesi.
  Widget _aramaKutusu() {
    final c = hsCarpanAyir(_ara.text);
    final r = BorderRadius.circular(12);
    return SizedBox(
      height: 48,
      child: TextField(
        controller: _ara,
        focusNode: _odak,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onChanged: (v) => setState(() {
          if (_telefon && RegExp('[A-Za-zÇĞİÖŞÜçğıöşü]').hasMatch(v)) _katPanel = false;
        }),
        onSubmitted: (_) => _araEnter(),
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: Renk.yazi),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: Renk.yuzey,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          hintText: 'Barkod okutun ya da ürün adı yazın · 5* = 5 adet',
          hintStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: Renk.soluk),
          prefixIcon: Padding(padding: const EdgeInsets.only(left: 12, right: 8), child: HsBarkodIkon(boyut: 20, renk: Renk.marka)),
          prefixIconConstraints: const BoxConstraints(minWidth: 44),
          suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
            if (c.n > 1)
              Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: Renk.marka, borderRadius: BorderRadius.circular(8)),
                child: Text('× ${c.n}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
              ),
            if (_okunuyor)
              Padding(padding: const EdgeInsets.only(right: 12), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Renk.marka))),
            if (_ara.text.isNotEmpty && !_okunuyor)
              IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    _ara.clear();
                    setState(() {});
                    _odakla();
                  },
                  icon: Icon(Icons.close_rounded, size: 18, color: Renk.soluk)),
          ]),
          border: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: Renk.cizgi)),
          enabledBorder: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: Renk.cizgi)),
          focusedBorder: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: Renk.marka, width: 1.5)),
        ),
      ),
    );
  }

  PopupMenuItem<String> _menuOge(String k, IconData i, String b, String a) => PopupMenuItem<String>(
        value: k,
        height: 52,
        child: Row(children: [
          Icon(i, size: 18, color: Renk.yazi),
          const SizedBox(width: 12),
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(b, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi)),
            Text(a, style: TextStyle(fontSize: 12, color: Renk.ikinci)),
          ]),
        ]),
      );

  /// Özel sipariş düğmesi: pasta simgesi + (geciken + bugün) rozeti; geciken varsa kırmızı.
  Widget _osBtn(bool yazili) {
    final o = _osVeri?.ozet ?? osBosOzet;
    final n = o.geciken + o.bugun;
    final gec = o.geciken > 0;
    final ipucu = [
      'Özel siparişler',
      if (o.geciken > 0) '${o.geciken} geciken',
      if (o.bugun > 0) '${o.bugun} bugün',
      if (o.yarin > 0) '${o.yarin} yarın',
    ].join(' · ');
    return _ustBtn(
      ikon: const Icon(Icons.cake_outlined),
      ipucu: ipucu,
      etiket: yazili ? 'Özel sipariş' : null,
      kenar: gec ? Renk.hata.withValues(alpha: .45) : null,
      bas: _osPanel,
      ek: [
        n > 0
            ? Container(
                margin: const EdgeInsets.only(left: 6),
                constraints: const BoxConstraints(minWidth: 20),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: gec ? Renk.hata : Renk.marka, borderRadius: BorderRadius.circular(999)),
                child: Text('$n', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.white)),
              )
            : const SizedBox.shrink(),
      ],
    );
  }

  /// Web üst sıra v6: Menü · arama · Okuyucu · Terazi · Son satışlar · Diğer ⋯ · Kilitle.
  Widget _ustSira(double w) {
    final yazili = w >= 1536;
    final duzenYetki = _ayar.urunEkle || _ayar.urunDuzenle;
    final kilit = _d.oturum?.operatorVar == true;
    final menu = _ustBtn(ikon: const Icon(Icons.grid_view_rounded), ipucu: 'Menü — diğer ekranlar', etiket: yazili ? 'Menü' : null, bas: kabukTumuAc);
    if (w < 640) {
      // Telefon: web satırı taşıyordu; arama geniş kalsın, diğerleri menüde.
      return Row(children: [
        menu,
        const SizedBox(width: 8),
        Expanded(child: _aramaKutusu()),
        if (_osAcik) ...[const SizedBox(width: 8), _osBtn(false)],
        const SizedBox(width: 8),
        PopupMenuButton<String>(
          tooltip: 'Diğer',
          onSelected: (k) => switch (k) {
            'okuyucu' => _okuyucuAc(),
            'terazi' => _teraziAc(),
            'urun' => setState(() => _duzenle = !_duzenle),
            'son' => _sonSatislar(),
            'ekran' => _musteriDegistir(),
            'kilit' => _d.kilitle(),
            _ => null,
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'okuyucu', child: Text('Barkod okuyucu (${_okuyucuDurum == 'aktif' ? 'aktif' : _okuyucuOnce()})')),
            if (_ayar.terazi) const PopupMenuItem(value: 'terazi', child: Text('Terazi bağlantısı')),
            if (duzenYetki) PopupMenuItem(value: 'urun', child: Text(_duzenle ? 'Ürün düzenlemeyi bitir' : 'Ürün ekle / düzenle')),
            const PopupMenuItem(value: 'son', child: Text('Son satışlar')),
            if (_musteri.destekli) const PopupMenuItem(value: 'ekran', child: Text('Müşteri ekranı')),
            if (kilit) const PopupMenuItem(value: 'kilit', child: Text('Ekranı kilitle')),
          ],
          child: _ustBtn(ikon: const Icon(Icons.more_vert_rounded), ipucu: 'Diğer'),
        ),
      ]);
    }
    // v6 (web ile aynı): seyrek araçlar "Diğer" menüsünde; yazılı düğmeler.
    final yz = w >= 1280;
    final dugmeler = <Widget>[
      _okuyucuBtn(w),
      if (_ayar.terazi) _teraziBtn(yazili),
      if (_osAcik) _osBtn(yazili),
      _ustBtn(ikon: const Icon(Icons.history_rounded), ipucu: 'Son satışlar — iade, fiş tekrar (F9)', etiket: yz ? 'Son satışlar' : null, bas: _sonSatislar),
      if (_duzenle)
        _ustBtn(
          ikon: const Icon(Icons.check_rounded),
          ipucu: 'Düzenlemeyi bitir',
          etiket: 'Bitti',
          zemin: Renk.marka,
          kenar: Renk.marka,
          renk: Colors.white,
          bas: () => setState(() => _duzenle = false),
        ),
      PopupMenuButton<String>(
        tooltip: 'Diğer araçlar',
        position: PopupMenuPosition.under,
        offset: const Offset(0, 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        onSelected: (k) => switch (k) {
          'urun' => setState(() => _duzenle = !_duzenle),
          'yeni' => _urunFormu(null),
          'ekran' => _musteriDegistir(),
          'terazi' => _teraziAc(),
          'okuyucu' => _okuyucuAc(),
          _ => null,
        },
        itemBuilder: (_) => [
          if (duzenYetki) _menuOge('urun', Icons.edit_outlined, _duzenle ? 'Düzenlemeyi bitir' : 'Ürün ekle / düzenle', 'Fiyat, barkod, stok'),
          if (_ayar.urunEkle) _menuOge('yeni', Icons.add_rounded, 'Yeni ürün', 'Hızlıca ürün tanımla'),
          if (_musteri.destekli) _menuOge('ekran', Icons.desktop_windows_outlined, 'Müşteri ekranı', 'İkinci ekranda sepet · F10'),
          if (_ayar.terazi) _menuOge('terazi', Icons.balance_rounded, 'Terazi bağlantısı', _terazi.bagli ? 'Bağlı' : 'Bağlı değil'),
          _menuOge('okuyucu', Icons.barcode_reader, 'Barkod okuyucu testi', 'Okuyucu çalışıyor mu?'),
        ],
        child: IgnorePointer(child: _ustBtn(ikon: const Icon(Icons.more_horiz_rounded), ipucu: 'Diğer araçlar', etiket: yz ? 'Diğer' : null)),
      ),
      if (kilit)
        _ustBtn(
          ikon: const Icon(Icons.lock_outline_rounded),
          ipucu: 'Ekranı kilitle — geri dönmek için PIN gerekir',
          etiket: yz ? 'Kilitle' : null,
          zemin: Renk.hataZemin,
          kenar: Renk.hata.withValues(alpha: .35),
          renk: Renk.hata,
          bas: _d.kilitle,
        ),
    ];
    return Row(children: [
      menu,
      const SizedBox(width: 8),
      Expanded(child: _aramaKutusu()),
      for (final d in dugmeler) ...[const SizedBox(width: 8), d],
    ]);
  }

  /// Web .hs-kbar: "← Kategoriler" / "‹ Gizle" · başlık · adet · (SKT bağlantısı).
  Widget _kbar(int adet) {
    final acik = _katPanel;
    final r = BorderRadius.circular(11);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 42),
      child: Row(children: [
        Material(
          color: acik ? Renk.yuzey : Renk.markaAcik,
          shape: RoundedRectangleBorder(borderRadius: r, side: BorderSide(color: acik ? Renk.cizgi : Renk.marka)),
          child: Dokun(
            borderRadius: r,
            onTap: () => setState(() => _katPanel = !acik),
            child: Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(acik ? Icons.chevron_left_rounded : Icons.arrow_back_rounded, size: 17, color: acik ? Renk.ikinci : Renk.marka),
                const SizedBox(width: 6),
                Text(acik ? 'Gizle' : 'Kategoriler', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: acik ? Renk.ikinci : Renk.marka)),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(child: Text(_baslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Renk.yazi))),
        const SizedBox(width: 10),
        Text('$adet ürün', style: TextStyle(fontSize: 12.5, color: Renk.ikinci)),
        if (_ayar.sonKullanma && _kat == 'skt' && !_aramaVar) ...[
          const Spacer(),
          Dokun(
            onTap: () => ekranIstegi.value = PosEkrani.skt,
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Text('Barkod, lot ve satılanlar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF5047CE))),
              Icon(Icons.chevron_right_rounded, size: 14, color: Color(0xFF5047CE)),
            ]),
          ),
        ],
      ]),
    );
  }

  /// Web .hs-kp: 210 px, kenarlı yuvarlak kutu (telefonda tam genişlik).
  Widget _katPaneli({double? genislik}) => Container(
        width: genislik,
        decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.cizgi)),
        child: ListView(
          padding: const EdgeInsets.all(6),
          children: [
            for (final o in _katOgeleri) Padding(padding: const EdgeInsets.only(bottom: 4), child: _kpSatir(o)),
          ],
        ),
      );

  /// Web ürün ızgarası: surface-alt kutu, minmax(124px, 1fr), aralık 7; satır yüksekliği içeriğe göre.
  Widget _izgara(List<HsUrun> gorunen, {required bool telefon}) {
    final kutu = BoxDecoration(color: Renk.zemin, borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.cizgi));
    Widget icerik;
    if (_yukleniyor) {
      icerik = LayoutBuilder(builder: (_, c) {
        final n = math.max(1, ((c.maxWidth - 16 + 7) / 131).floor());
        return Padding(
          padding: const EdgeInsets.all(8),
          child: Wrap(spacing: 7, runSpacing: 7, children: [
            for (var i = 0; i < 12; i++)
              Container(width: (c.maxWidth - 16 - 7 * (n - 1)) / n, height: 170, decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12))),
          ]),
        );
      });
    } else if (gorunen.isEmpty) {
      icerik = _bosDurum();
    } else {
      icerik = LayoutBuilder(builder: (_, c) {
        // KART v7 (web): en az 132 px (büyük ekranda 158), görsel 16:10.
        final ic = c.maxWidth - 16;
        final buyuk = MediaQuery.sizeOf(context).width >= 1600;
        final ara = buyuk ? 10.0 : 8.0;
        final enAz = buyuk ? 158.0 : 132.0;
        final n = c.maxWidth <= 480 ? 2 : math.max(1, ((ic + ara) / (enAz + ara)).floor());
        final hucre = (ic - ara * (n - 1)) / n;
        final satir = (gorunen.length / n).ceil();
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(8, 8, 8, telefon ? 84 : 8),
          itemCount: satir,
          itemBuilder: (_, i) => Padding(
            padding: EdgeInsets.only(bottom: i == satir - 1 ? 0 : ara),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var j = 0; j < n; j++) ...[
                  if (j > 0) SizedBox(width: ara),
                  Expanded(child: i * n + j < gorunen.length ? _urunKarti(gorunen[i * n + j], gorselH: hucre * 10 / 16, buyuk: buyuk) : const SizedBox.shrink()),
                ],
              ]),
            ),
          ),
        );
      });
    }
    return Container(
      decoration: kutu,
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_duzenle) _duzenSeridi(),
        Expanded(child: icerik),
      ]),
    );
  }

  /// Web .hs-duzen-serit.
  Widget _duzenSeridi() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: Renk.markaAcik, border: Border(bottom: BorderSide(color: Renk.cizgi))),
        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 8, children: [
          Icon(Icons.edit_outlined, size: 16, color: Renk.yazi),
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'Ürün düzenleme açık. ', style: TextStyle(fontWeight: FontWeight.w700)),
              const TextSpan(text: 'Değiştirmek istediğiniz ürüne dokunun'),
              if (_ayar.urunEkle) const TextSpan(text: ' ya da yeni ürün ekleyin'),
              const TextSpan(text: '.'),
            ]),
            style: TextStyle(fontSize: 13.5, color: Renk.yazi),
          ),
          if (_ayar.urunEkle)
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              onPressed: () => _urunFormu(null),
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Yeni ürün'),
            ),
        ]),
      );

  /// Masaüstü / tablet / telefon düzeni (web lg = 1024 px: üstünde sepet sağda, altında alt çubuk).
  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final genis = w >= 1024;
    final telefon = w < 640;
    _telefon = telefon;
    final gorunen = _gorunen;
    final p = w >= 640 ? 16.0 : 12.0;

    final sol = Padding(
      padding: EdgeInsets.all(p),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        OzelGunSerit(tur: SeritTuru.ekranUst, ustBosluk: p, child: _ustSira(w)),
        const SizedBox(height: 12),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_katPanel) telefon ? Expanded(child: _katPaneli()) : _katPaneli(genislik: 210),
            if (_katPanel && !telefon) const SizedBox(width: 12),
            if (!(_katPanel && telefon))
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _kbar(gorunen.length),
                  const SizedBox(height: 8),
                  Expanded(child: _izgara(gorunen, telefon: !genis)),
                ]),
              ),
          ]),
        ),
      ]),
    );

    final govde = genis
        ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: sol),
            Container(
              width: (w * .32).clamp(380.0, 470.0),
              decoration: BoxDecoration(color: Renk.yuzey, border: Border(left: BorderSide(color: Renk.cizgi))),
              child: _sepetPaneli(genis: true),
            ),
          ])
        : Stack(children: [
            Positioned.fill(child: sol),
            Positioned(left: 12, right: 12, bottom: 12, child: _mobilCubuk()),
          ]);

    return ColoredBox(
      color: Renk.yuzey,
      child: Stack(children: [
        Positioned.fill(child: govde),
        if (_maliMesaj != null) ...[
          const Positioned.fill(child: ModalBarrier(dismissible: false, color: Color(0x660F172A))),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: Center(
              child: Material(
                elevation: 12,
                borderRadius: BorderRadius.circular(14),
                color: Renk.yuzey,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3, color: Renk.yazi)),
                    const SizedBox(height: 4),
                    Text(_maliMesaj!, style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text('Müşteri kartını/ödemeyi cihazda tamamlasın', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: Renk.yazi.withValues(alpha: .7))),
                  ]),
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  /// Web .hs-mobil-bar: birincil renkte yüzen çubuk "Sepet · N   ₺toplam".
  Widget _mobilCubuk() => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 30, spreadRadius: -12, offset: Offset(0, 12))],
        ),
        child: Material(
        color: Renk.marka,
        borderRadius: BorderRadius.circular(14),
        child: Dokun(
          borderRadius: BorderRadius.circular(14),
          onTap: _sepetCekmecesi,
          child: SizedBox(
            height: 54,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(children: [
                const Icon(Icons.shopping_cart_outlined, size: 18, color: Colors.white),
                const SizedBox(width: 8),
                Text('Sepet · ${_aktif.adet}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
                const Spacer(),
                Text(para(_toplam), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Colors.white, fontFeatures: [FontFeature.tabularFigures()])),
              ]),
            ),
          ),
        ),
      ),
      );

  /// Web: dar ekranda sepet tam ekran açılır (.hs-sag.acik), sağ üstte × ile kapanır.
  Future<void> _sepetCekmecesi() async {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.transparent,
      transitionDuration: Hareket.sure(const Duration(milliseconds: 250)),
      transitionBuilder: (_, a, _, c) => SlideTransition(position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOut)), child: c),
      pageBuilder: (ctx, _, _) => Material(
        color: Renk.yuzey,
        child: SafeArea(
          child: ValueListenableBuilder<int>(
            valueListenable: _surum,
            builder: (_, _, _) => _sepetPaneli(genis: false, kapat: () => Navigator.pop(ctx)),
          ),
        ),
      ),
    );
    _odakla();
  }

  Widget _bosDurum() {
    final q = hsCarpanAyir(_ara.text).q;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.inventory_2_outlined, size: 28, color: Renk.ikinci),
          const SizedBox(height: 8),
          Text(q.isEmpty ? 'Bu bölümde ürün yok.' : '“$q” ile eşleşen ürün yok.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: Renk.ikinci)),
          if (_ayar.urunEkle) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () => _urunFormu(null, barkod: RegExp(r'^\d{4,}$').hasMatch(q) ? q : ''),
              icon: const Icon(Icons.add_rounded, size: 16),
              label: Text(_urunler.isEmpty ? 'İlk ürünü ekle' : 'Yeni ürün ekle'),
            ),
          ],
        ]),
      ),
    );
  }

  /// Web .hs-urun (KART v5): üstte 66 px görsel bandı (rozetler içinde), altta ortalı ad + fiyat.
  Widget _urunKarti(HsUrun u, {double gorselH = 66, bool buyuk = false}) {
    final sk = _ayar.sonKullanma && !_duzenle ? _skt[u.id] : null;
    final yok = !u.satista && !_duzenle;
    final bitti = u.stokBitti && !_duzenle;
    final soluk = yok || bitti;
    final r = _renk(u.id);
    final harf = Container(
      alignment: Alignment.center,
      color: r.withValues(alpha: 0x1f / 255),
      child: Text(_basHarf(u.ad), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: r)),
    );
    Widget gorsel = u.gorsel != null ? hsGorselCiz(u.gorsel!, yedek: harf) : harf;
    if (soluk && (u.gorsel != null || bitti)) gorsel = ColorFiltered(colorFilter: _griFiltre, child: gorsel);
    final porsiyonlu = _ayar.porsiyonlu(u);
    final yg = _ayar.yuzGramGoster && !porsiyonlu && u.tartili && u.fiyat > 0 ? '100 g ${para(hsYuzGramFiyat(u.fiyat))}' : null;
    final kose = BorderRadius.circular(14);
    return Opacity(
      opacity: soluk ? .55 : 1,
      child: Material(
        color: Renk.yuzey,
        shape: RoundedRectangleBorder(borderRadius: kose, side: BorderSide(color: _duzenle ? Renk.marka : Renk.cizgi)),
        clipBehavior: Clip.antiAlias,
        child: Dokun(
          onTap: () => _urunTikla(u),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: gorselH,
              child: Stack(fit: StackFit.expand, children: [
                ColoredBox(color: Renk.zemin, child: gorsel),
                if (u.tartili)
                  Positioned(
                    right: 5,
                    top: 5,
                    child: Tooltip(
                      message: 'Tartılı ürün — tartı penceresi açılır',
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: const BoxDecoration(color: Color(0xFF8B5E3C), shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x4D000000), blurRadius: 3, offset: Offset(0, 1))]),
                        child: const Icon(Icons.balance_rounded, size: 13, color: Colors.white),
                      ),
                    ),
                  ),
                if (sk != null)
                  Positioned(
                    left: 5,
                    top: 5,
                    child: Tooltip(
                      message: 'SKT ${sk.skt}${sk.lot != null ? ' · lot ${sk.lot}' : ''} · rafta ${sk.kalan}',
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: .94),
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 3, offset: Offset(0, 1))]),
                        child: Text(hsSktYazi(sk),
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, height: 1.4, color: sk.gun < 0 ? const Color(0xFFB42318) : const Color(0xFFB54708))),
                      ),
                    ),
                  ),
                if (u.yas18)
                  Positioned(right: 5, bottom: 5, child: _yas18Rozet(u.yas18Ipucu)),
                if (soluk)
                  Container(
                    color: const Color(0x80475569),
                    alignment: Alignment.center,
                    child: Text(u.satista ? 'STOK YOK' : 'TÜKENDİ',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .66, color: Colors.white)),
                  ),
                if (_duzenle)
                  Positioned(
                    left: 6,
                    top: 6,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(color: Renk.marka, borderRadius: BorderRadius.circular(8)),
                      child: const Icon(Icons.edit_outlined, size: 13, color: Colors.white),
                    ),
                  ),
              ]),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(7, 6, 7, 7),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Tooltip(
                    message: u.ad,
                    child: Text(u.ad,
                        maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: buyuk ? 14 : 13, fontWeight: FontWeight.w700, height: 1.2, color: Renk.yazi)),
                  ),
                  const SizedBox(height: 1),
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: para(u.fiyat)),
                      if (u.birimEki.isNotEmpty) TextSpan(text: '\u200A${u.birimEki}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Renk.ikinci)),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: buyuk ? 17.5 : 16, fontWeight: FontWeight.w800, height: 1.25, color: bitti ? Renk.ikinci : Renk.marka, fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                  if (yg != null) ...[
                    const SizedBox(height: 1),
                    Text(yg, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.2, color: Color(0xFF64748B))),
                  ],
                  if (porsiyonlu) ...[
                    const SizedBox(height: 2),
                    _porsiyonFiyatSatiri(u.porsiyonMinor!, buyuk: buyuk, soluk: bitti),
                  ],
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  /// Börekçi kartı: kg fiyatının altında "Porsiyon ₺110" (sığmazsa kısalır).
  Widget _porsiyonFiyatSatiri(int fiyat, {bool buyuk = false, bool soluk = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: soluk ? Renk.ic : Renk.uyariZemin, borderRadius: BorderRadius.circular(6)),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: 'Porsiyon ', style: TextStyle(fontSize: buyuk ? 11.5 : 11, fontWeight: FontWeight.w600, color: Renk.ikinci)),
            TextSpan(text: para(fiyat), style: TextStyle(fontSize: buyuk ? 13 : 12.5, fontWeight: FontWeight.w800, color: soluk ? Renk.ikinci : Renk.uyari)),
          ]),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(height: 1.3, fontFeatures: [FontFeature.tabularFigures()]),
        ),
      );

  /// Küçük kırmızı "+18" rozeti (tütün / alkol).
  Widget _yas18Rozet(String ipucu, {bool kucuk = false}) => Tooltip(
        message: ipucu,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: kucuk ? 4 : 5, vertical: kucuk ? 0 : 1),
          decoration: BoxDecoration(
            color: const Color(0xFFDC2626),
            borderRadius: BorderRadius.circular(5),
            boxShadow: kucuk ? null : const [BoxShadow(color: Color(0x40000000), blurRadius: 3, offset: Offset(0, 1))],
          ),
          child: Text('+18', style: TextStyle(fontSize: kucuk ? 10 : 10.5, fontWeight: FontWeight.w800, height: kucuk ? 16 / 10 : 1.4, color: Colors.white)),
        ),
      );

  /// Web .hs-satir: sıra no · ad (+ Zararına) · altında adet adımlayıcı + kesik çizgili birim fiyat
  /// ya da tartı çipi · sağda tutar ve sil.
  Widget _satir(HsSatir x, int i) {
    final vurgu = _sonEklenen == x.uid;
    return AnimatedContainer(
      duration: Hareket.sure(const Duration(milliseconds: 400)),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
      decoration: BoxDecoration(color: vurgu ? Renk.markaAcik : Renk.markaAcik.withValues(alpha: 0), border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Row(children: [
        SizedBox(width: 18, child: Text('${i + 1}', textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.soluk))),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(x.gorunenAd, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Renk.yazi))),
              if (x.cesitli == null && x.urun.yas18) ...[const SizedBox(width: 6), _yas18Rozet(x.urun.yas18Ipucu, kucuk: true)],
              if (x.zararina) ...[
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Satış fiyatı alış maliyetinin altında',
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: BoxDecoration(color: Renk.hataZemin, borderRadius: BorderRadius.circular(5)),
                    child: Text('Zararına', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, height: 16 / 10.5, color: Renk.hata)),
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 4),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, runSpacing: 4, children: [
              if (x.gram != null) ...[
                Tooltip(
                  message: 'Yeniden tart',
                  child: Material(
                    color: Renk.bilgiZemin,
                    borderRadius: BorderRadius.circular(8),
                    child: Dokun(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _tartiAc(x.urun, satir: x),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.balance_rounded, size: 12, color: Renk.bilgi),
                          const SizedBox(width: 4),
                          Text('${hsKgSayi(x.gram!)} kg', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.bilgi)),
                        ]),
                      ),
                    ),
                  ),
                ),
                Text('× ${para(x.urun.fiyat)}/kg${x.dara != null && x.dara!.gram > 0 ? ' · dara ${x.dara!.gram} g' : ''}', style: TextStyle(fontSize: 11.5, color: Renk.ikinci)),
              ] else if (x.ozel != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(6)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.cake_outlined, size: 12, color: Renk.marka),
                    const SizedBox(width: 4),
                    Text(x.ozel!.tur == 'kapora' ? 'Özel sipariş · kapora' : 'Özel sipariş · teslim',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.marka)),
                  ]),
                ),
              ] else ...[
                _adetKutusu(x),
                if (x.cesitli == null) _fiyatKutusu(x) else Text('× ${para(x.birimFiyat)}', style: TextStyle(fontSize: 11.5, color: Renk.ikinci)),
                if (x.porsiyon && MediaQuery.sizeOf(context).width >= 640) Text('/ porsiyon', style: TextStyle(fontSize: 11.5, color: Renk.ikinci)),
              ],
            ]),
          ]),
        ),
        const SizedBox(width: 10),
        Text(para(x.tutar), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi, fontFeatures: const [FontFeature.tabularFigures()])),
        const SizedBox(width: 10),
        SizedBox(
          width: 30,
          height: 30,
          child: IconButton(
            padding: EdgeInsets.zero,
            tooltip: 'Sil',
            style: IconButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
            onPressed: () => _degis(() => _aktif.satirlar.remove(x)),
            icon: Icon(Icons.delete_outline_rounded, size: 17, color: Renk.hata),
          ),
        ),
      ]),
    );
  }

  /// Web .hs-adet: kenarlı adımlayıcı (28 px düğmeler, 40 px yazılabilir kutu).
  Widget _adetKutusu(HsSatir x) {
    Widget dugme(IconData i, String ipucu, int d) => SizedBox(
          width: 28,
          height: 28,
          child: Dokun(onTap: () => _adet(x, d), child: Tooltip(message: ipucu, child: Icon(i, size: 14, color: Renk.yazi))),
        );
    return Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: Renk.cizgi)),
      clipBehavior: Clip.antiAlias,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        dugme(Icons.remove_rounded, 'Azalt', -1),
        Container(
          width: 40,
          height: 28,
          decoration: BoxDecoration(border: Border.symmetric(vertical: BorderSide(color: Renk.cizgi))),
          child: _SatirKutu(
            key: ValueKey('adet-${x.uid}'),
            deger: '${x.qty}',
            stil: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.yazi),
            hizala: TextAlign.center,
            ondalik: false,
            barkod: (k) => _barkodCoz(k).then((_) => _odakla()),
            bitti: (v) {
              final n = int.tryParse(v.trim());
              if (n != null && n > 0) _degis(() => x.qty = math.min(x.porsiyon ? hsEnCokPorsiyon : 999, n));
              _odakla();
            },
          ),
        ),
        dugme(Icons.add_rounded, 'Artır', 1),
      ]),
    );
  }

  /// Web .hs-fiyat: 78 px, kesik çizgili; elle değişmişse uyarı renginde.
  Widget _fiyatKutusu(HsSatir x) {
    final renk = x.ozelFiyat ? Renk.uyari : Renk.ikinci;
    return CustomPaint(
      painter: _KesikKenar(x.ozelFiyat ? Renk.uyari : Renk.cizgiKoyu, 8),
      child: SizedBox(
        width: 78,
        height: 28,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Tooltip(
            message: _ayar.fiyatDegistir ? 'Birim fiyat' : 'Birim fiyat — değiştirirseniz satışta yönetici onayı (PIN) istenir',
            child: _SatirKutu(
              key: ValueKey('fiyat-${x.uid}-${x.birimFiyat}'),
              deger: hsTutarYaz(x.birimFiyat),
              stil: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: renk, fontFeatures: const [FontFeature.tabularFigures()]),
              hizala: TextAlign.right,
              ondalik: true,
              barkod: (k) => _barkodCoz(k).then((_) => _odakla()),
              bitti: (v) {
                final m = hsKurusOku(v);
                if (m != null && m >= 0 && m != x.birimFiyat) {
                  _degis(() => x.birimMinor = m == x.listeFiyat && x.gram == null ? null : m);
                  _zararUyar(x);
                }
                _odakla();
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Web .hs-arac: 4 sütun kenarlı araç düğmesi (simge üstte, sağ üstte kbd).
  Widget _arac(String etiket, IconData ikon, VoidCallback? bas, {String? kbd, bool sec = false, required String ipucu, required bool kbdGoster}) {
    final renk = sec ? Renk.marka : Renk.yazi;
    final r = BorderRadius.circular(10);
    return Expanded(
      child: Opacity(
        opacity: bas == null ? .5 : 1,
        child: Tooltip(
          message: ipucu,
          child: Material(
            color: sec ? Renk.markaAcik : Renk.yuzey,
            shape: RoundedRectangleBorder(borderRadius: r, side: BorderSide(color: sec ? Renk.marka : Renk.cizgi)),
            child: Dokun(
              borderRadius: r,
              onTap: bas,
              child: Stack(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 7, 4, 6),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Icon(ikon, size: 18, color: renk),
                    const SizedBox(height: 3),
                    Text(etiket, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: renk)),
                  ]),
                ),
                if (kbd != null && kbdGoster)
                  Positioned(
                    right: 4,
                    top: 3,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(4)),
                      child: Text(kbd, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Renk.ikinci)),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// Web .hs-ode: 52 px (diğer yöntemler 42 px), köşe 12; nakit yeşil, kart birincil, diğerleri kenarlı.
  Widget _odeBtn(String etiket, IconData ikon, VoidCallback? bas, {String? kbd, String tur = 'diger', bool kucuk = false, required bool kbdGoster}) {
    final (zemin, renk) = switch (tur) {
      'nakit' => (Renk.basari, Colors.white),
      'kart' => (Renk.marka, Colors.white),
      _ => (Renk.zemin, Renk.yazi),
    };
    final r = BorderRadius.circular(12);
    return Opacity(
      opacity: bas == null ? .45 : 1,
      child: Material(
        color: zemin,
        shape: RoundedRectangleBorder(borderRadius: r, side: tur == 'diger' ? BorderSide(color: Renk.cizgi) : BorderSide.none),
        child: Dokun(
          borderRadius: r,
          onTap: bas,
          child: SizedBox(
            height: kucuk ? 42 : 52,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: kucuk ? 8 : 10),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(ikon, size: kucuk ? 16 : 18, color: renk),
                SizedBox(width: kucuk ? 8 : 8),
                Flexible(
                  child: Text(etiket,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: kucuk ? 13 : 15, fontWeight: kucuk ? FontWeight.w700 : FontWeight.w800, color: renk)),
                ),
                if (kbd != null && kbdGoster) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(color: tur == 'diger' ? Renk.ic : const Color(0x26000000), borderRadius: BorderRadius.circular(5)),
                    child: Text(kbd, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: renk)),
                  ),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// Web .hs-sp: 32 px hap; seçili birincil + adet çipi, dolu (seçili değil) uyarı zemini.
  Widget _sepetHapi(HsSepet x) {
    final sec = x.id == _aktifId;
    final dolu = x.satirlar.isNotEmpty;
    final zemin = sec ? Renk.marka : (dolu ? Renk.uyariZemin : Renk.yuzey);
    final kenar = sec ? Renk.marka : (dolu ? Renk.uyari.withValues(alpha: .45) : Renk.cizgi);
    final yazi = sec ? Colors.white : Renk.yazi;
    return Tooltip(
      message: '${x.ad}${dolu ? ' — ${x.adet} ürün · ${para(x.araToplam)}' : ' — boş'}',
      child: Material(
        color: zemin,
        shape: StadiumBorder(side: BorderSide(color: kenar)),
        child: Dokun(
          customBorder: const StadiumBorder(),
          onTap: () => _degis(() => _aktifId = x.id),
          child: Container(
            height: 32,
            padding: EdgeInsets.only(left: 11, right: _sepetler.length > 1 ? 6 : 11),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(x.ad, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: yazi)),
              if (dolu) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                  decoration: BoxDecoration(
                    color: sec ? Colors.white.withValues(alpha: .22) : (dolu ? Colors.white.withValues(alpha: .7) : Renk.ic),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(sec ? '${x.adet} ürün' : para(x.araToplam),
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: sec ? Colors.white : Renk.uyari, fontFeatures: const [FontFeature.tabularFigures()])),
                ),
              ],
              if (_sepetler.length > 1) ...[
                const SizedBox(width: 4),
                Dokun(
                  customBorder: const CircleBorder(),
                  onTap: () => _sepetiKapat(x),
                  child: SizedBox(width: 18, height: 18, child: Center(child: Text('×', style: TextStyle(fontSize: 14, height: 1, color: sec ? Colors.white : Renk.soluk)))),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _sepetPaneli({required bool genis, VoidCallback? kapat}) {
    final s = _aktif;
    final bos = s.satirlar.isEmpty || _islem;
    final kartK = _kartK;
    final diger = _ayar.yontemler.where((y) => y.k != 'cash' && y.k != kartK).toList();
    final kmp = _kampanyaGecerli;
    final kbdGoster = genis;
    final aracKbd = MediaQuery.sizeOf(context).width > 1280;
    void eylem(VoidCallback f) {
      kapat?.call();
      f();
    }

    Widget kare(IconData i, String ipucu, VoidCallback? bas, {Color? renk}) => Tooltip(
          message: ipucu,
          child: Opacity(
            opacity: bas == null ? .35 : 1,
            child: Material(
              color: Colors.transparent,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9), side: BorderSide(color: Renk.cizgi)),
              child: Dokun(borderRadius: BorderRadius.circular(9), onTap: bas, child: SizedBox(width: 32, height: 32, child: Icon(i, size: 16, color: renk ?? Renk.hata))),
            ),
          ),
        );

    // ÖDEME v6: iki büyük düğme (NAKİT / KART); Veresiye · Parçalı · Diğer ▾.
    Widget buyukOde(String e, IconData ik, Color zemin, VoidCallback? bas, String kbd) => Opacity(
          opacity: bas == null ? .45 : 1,
          child: Material(
            color: zemin,
            elevation: bas == null ? 0 : 3,
            shadowColor: const Color(0x59101828),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: Dokun(
              borderRadius: BorderRadius.circular(14),
              onTap: bas,
              child: SizedBox(
                height: 64,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(ik, size: 22, color: Colors.white),
                  const SizedBox(width: 8),
                  Text(e, style: const TextStyle(fontSize: 19, letterSpacing: .6, fontWeight: FontWeight.w800, color: Colors.white)),
                  if (kbdGoster) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: const Color(0x26000000), borderRadius: BorderRadius.circular(5)),
                      child: Text(kbd, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white)),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        );
    final anaOde = <Widget>[
      if (_nakitVar) buyukOde('NAKİT', Icons.payments_outlined, Renk.basari, bos ? null : () => eylem(() => _ode('cash')), 'F1'),
      if (kartK != null) buyukOde('KART', Icons.credit_card_rounded, Renk.marka, bos ? null : () => eylem(() => _ode(kartK)), 'F2'),
    ];
    final altOde = <Widget>[
      if (_ayar.veresiye) _odeBtn('Veresiye', Icons.person_outline_rounded, bos ? null : () => eylem(_veresiye), kucuk: true, kbdGoster: false),
      if (_ayar.yontemler.length > 1) _odeBtn('Parçalı', Icons.call_split_rounded, bos ? null : () => eylem(_parcali), kbd: 'F4', kucuk: true, kbdGoster: kbdGoster),
      if (diger.isNotEmpty)
        PopupMenuButton<String>(
          tooltip: 'Diğer ödeme yöntemleri',
          enabled: !bos,
          position: PopupMenuPosition.over,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          onSelected: (k) => eylem(() => _ode(k)),
          itemBuilder: (_) => [
            for (final y in diger)
              PopupMenuItem<String>(
                value: y.k,
                height: 46,
                child: Row(children: [
                  Icon(hsYontemIkon(y.k), size: 18, color: Renk.yazi),
                  const SizedBox(width: 12),
                  Text(y.ad, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi)),
                ]),
              ),
          ],
          child: IgnorePointer(child: _odeBtn('Diğer', Icons.more_horiz_rounded, bos ? null : () {}, kucuk: true, kbdGoster: false)),
        ),
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Sepetler v3: tek ince satır — hap düğmeler + "+" + temizle.
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 76),
              child: SingleChildScrollView(
                child: Wrap(spacing: 5, runSpacing: 5, children: [
                  for (final x in _sepetler) _sepetHapi(x),
                  Tooltip(
                    message: 'Yeni sepet — müşteriyi beklet',
                    child: Dokun(
                      customBorder: const CircleBorder(),
                      onTap: _yeniSepet,
                      child: CustomPaint(
                        painter: _KesikKenar(Renk.marka, 16),
                        child: SizedBox(width: 32, height: 32, child: Icon(Icons.add_rounded, size: 16, color: Renk.marka)),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 6),
          kare(Icons.delete_outline_rounded, 'Sepeti temizle', s.satirlar.isEmpty ? null : _sepetiTemizle),
          if (kapat != null) ...[const SizedBox(width: 6), kare(Icons.close_rounded, 'Kapat', kapat, renk: Renk.hata)],
        ]),
      ),
      Expanded(
        child: s.satirlar.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    HsBarkodIkon(boyut: 34, renk: Renk.soluk),
                    const SizedBox(height: 8),
                    Text('Barkod okutun', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Renk.yazi)),
                    const SizedBox(height: 4),
                    Text('Okutulan ürün sepete otomatik eklenir. Tartılı ürünler için terazi barkodu da okunur.',
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Renk.ikinci)),
                  ]),
                ),
              )
            : ListView.builder(
                controller: kapat == null ? _satirKaydir : null,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                itemCount: s.satirlar.length,
                itemBuilder: (_, i) => _satir(s.satirlar[i], i),
              ),
      ),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            _arac('Barkodsuz', Icons.sell_outlined, () => eylem(_cesitli), kbd: 'F6', ipucu: 'Barkodsuz ürün sat (F6)', kbdGoster: aracKbd),
            const SizedBox(width: 6),
            _arac('Fiyat gör', Icons.search_rounded, () => eylem(_fiyatSorDegistir), kbd: 'F3', sec: _fiyatSor, ipucu: 'Fiyat gör — sepete eklemeden (F3)', kbdGoster: aracKbd),
            const SizedBox(width: 6),
            _arac('İndirim', Icons.percent_rounded, s.satirlar.isEmpty ? null : () => eylem(_indirim), kbd: 'F7', sec: s.indirim != null, ipucu: 'Sepet indirimi (F7)', kbdGoster: aracKbd),
            const SizedBox(width: 6),
            _arac('Kupon', Icons.card_giftcard_outlined, () => eylem(_kupon), sec: s.kupon != null, ipucu: 'Kampanya kuponu', kbdGoster: aracKbd),
          ]),
          const SizedBox(height: 8),
          if (_kampanyaMinor > 0 || _indirimMinor > 0 || s.kupon != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
              child: DefaultTextStyle.merge(
                style: TextStyle(fontSize: 13, color: Renk.ikinci),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Text('Ara toplam ${para(s.araToplam)}'),
                    if (_kampanyaBekliyor) Padding(padding: const EdgeInsets.only(left: 8), child: SizedBox(width: 11, height: 11, child: CircularProgressIndicator(strokeWidth: 2, color: Renk.soluk))),
                    const Spacer(),
                    if (_indirimMinor > 0)
                      Dokun(
                        onTap: () => eylem(_indirim),
                        child: Text.rich(TextSpan(children: [
                          TextSpan(text: 'İndirim${s.indirim?.yuzde == true ? ' %${s.indirim!.deger.toString().replaceAll('.', ',')}' : ''} '),
                          TextSpan(text: '−${para(_indirimMinor)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        ]), style: TextStyle(color: Renk.hata, fontWeight: FontWeight.w600)),
                      ),
                  ]),
                  for (final k in hsL(kmp?['satirlar']))
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(children: [
                        Icon(Icons.card_giftcard_outlined, size: 13, color: Renk.basari),
                        const SizedBox(width: 5),
                        Expanded(child: Text('${k['ad'] ?? 'Kampanya'}', style: TextStyle(color: Renk.basari, fontWeight: FontWeight.w600))),
                        Text('−${para(hsI(k['tutar_minor']))}', style: TextStyle(color: Renk.basari, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  if (s.kupon != null && kmp?['kupon_gecersiz'] == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Dokun(
                        onTap: () => eylem(_kupon),
                        child: Text('Kupon “${s.kupon}” geçersiz — değiştir', style: TextStyle(color: Renk.hata, fontWeight: FontWeight.w600)),
                      ),
                    ),
                ]),
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(14)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('Toplam', style: TextStyle(fontSize: 20, height: 1.15, fontWeight: FontWeight.w800, color: Renk.yazi)),
                if (s.satirlar.isNotEmpty) Text('${s.adet} ürün', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Renk.ikinci)),
              ]),
              const SizedBox(width: 12),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(para(_toplam),
                      style: TextStyle(
                          fontSize: (MediaQuery.sizeOf(context).width * .03).clamp(28.0, 38.0),
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.7,
                          color: Renk.basari,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                ),
              ),
            ]),
          ),
          if (anaOde.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(children: [
              for (final (i, w) in anaOde.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: w)],
            ]),
          ],
          if (altOde.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(children: [
              for (final (i, w) in altOde.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: w)],
            ]),
          ],
        ]),
      ),
    ]);
  }
}

/// Kategori paneli öğesi.
class _KatOge {
  const _KatOge(this.ad, this.id, this.alt, {this.ikon, this.gorsel, this.harf, required this.zemin, required this.renk});
  final String ad;
  final Object? id;
  final String alt;
  final IconData? ikon;
  final String? gorsel;
  final String? harf;
  final Color zemin;
  final Color renk;
}

String _basHarf(String ad) {
  final t = ad.trim();
  if (t.isEmpty) return '?';
  final c = t.characters.first;
  return c == 'i' ? 'İ' : c.toUpperCase();
}

Color? _hexRenk(Object? v) {
  final s = '${v ?? ''}'.replaceAll('#', '').trim();
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(s)) return null;
  return Color(int.parse('FF$s', radix: 16));
}

String? hsGorselMi(Object? v) {
  final s = '${v ?? ''}'.trim();
  return s.isEmpty || s == 'null' ? null : s;
}

const _griFiltre = ColorFilter.matrix([
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0, 0, 0, 1, 0,
]);

/// Kesik çizgili kenar (web border: 1px dashed).
class _KesikKenar extends CustomPainter {
  _KesikKenar(this.renk, this.yaricap);
  final Color renk;
  final double yaricap;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = renk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final yol = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(.5), Radius.circular(yaricap)));
    for (final m in yol.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 6) {
        canvas.drawPath(m.extractPath(d, math.min(d + 3, m.length)), p);
      }
    }
  }

  @override
  bool shouldRepaint(_KesikKenar o) => o.renk != renk || o.yaricap != yaricap;
}

/// Satır içi yazılabilir kutu (adet / birim fiyat): odakta tümü seçilir, Enter ya da
/// odak kaybında [bitti] çağrılır (web @change).
class _SatirKutu extends StatefulWidget {
  const _SatirKutu({super.key, required this.deger, required this.stil, required this.hizala, required this.ondalik, required this.bitti, this.barkod});
  final String deger;
  final TextStyle stil;
  final TextAlign hizala;
  final bool ondalik;
  final ValueChanged<String> bitti;
  /// Kutu seçiliyken okuyucu okuttuysa (≥ 8 rakam): kutu eski değerine döner, barkod buraya gider.
  final ValueChanged<String>? barkod;

  @override
  State<_SatirKutu> createState() => _SatirKutuState();
}

class _SatirKutuState extends State<_SatirKutu> {
  late final _c = TextEditingController(text: widget.deger);
  final _o = FocusNode();
  bool _degisti = false;

  @override
  void initState() {
    super.initState();
    _o.addListener(() {
      if (_o.hasFocus) {
        _c.selection = TextSelection(baseOffset: 0, extentOffset: _c.text.length);
      } else if (_degisti) {
        _degisti = false;
        if (_barkodMu(_c.text)) return;
        widget.bitti(_c.text);
      }
    });
  }

  /// Sepet kutusuna okutma (2026-12-05, web ile aynı): adet/fiyat kutusu seçiliyken okuyucu
  /// barkodu kutuya yazıyordu (adet 999). Uzun rakam dizisi = barkod → kutu eski değerine döner.
  final _barkodRe = RegExp(r'\d{8,}');
  bool _barkodMu(String v) {
    final m = _barkodRe.firstMatch(v);
    if (m == null || widget.barkod == null) return false;
    _c.text = widget.deger;
    _degisti = false;
    _o.unfocus();
    widget.barkod!(m.group(0)!);
    return true;
  }

  @override
  void didUpdateWidget(_SatirKutu eski) {
    super.didUpdateWidget(eski);
    if (!_o.hasFocus && eski.deger != widget.deger) _c.text = widget.deger;
  }

  @override
  void dispose() {
    _c.dispose();
    _o.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
        child: TextField(
          controller: _c,
          focusNode: _o,
          textAlign: widget.hizala,
          style: widget.stil,
          keyboardType: TextInputType.numberWithOptions(decimal: widget.ondalik),
          inputFormatters: [FilteringTextInputFormatter.allow(widget.ondalik ? RegExp(r'[0-9.,]') : RegExp(r'[0-9]'))],
          onChanged: (_) => _degisti = true,
          onSubmitted: (v) {
            _degisti = false;
            if (_barkodMu(v)) return;
            widget.bitti(v);
          },
          decoration: const InputDecoration(isDense: true, filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: EdgeInsets.zero),
        ),
      );
}

/// Web AppIcon "barcode": köşeli tarama çerçevesi + dikey çizgiler.
class HsBarkodIkon extends StatelessWidget {
  const HsBarkodIkon({super.key, this.boyut = 18, required this.renk});
  final double boyut;
  final Color renk;

  @override
  Widget build(BuildContext context) => SizedBox(width: boyut, height: boyut, child: CustomPaint(painter: _BarkodCiz(renk)));
}

class _BarkodCiz extends CustomPainter {
  _BarkodCiz(this.renk);
  final Color renk;

  @override
  void paint(Canvas canvas, Size s) {
    final k = s.width / 24;
    final p = Paint()
      ..color = renk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * k
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // Köşeler (lucide scan-barcode).
    canvas.drawPath(Path()..moveTo(3 * k, 7 * k)..lineTo(3 * k, 5 * k)..arcToPoint(Offset(5 * k, 3 * k), radius: Radius.circular(2 * k))..lineTo(7 * k, 3 * k), p);
    canvas.drawPath(Path()..moveTo(17 * k, 3 * k)..lineTo(19 * k, 3 * k)..arcToPoint(Offset(21 * k, 5 * k), radius: Radius.circular(2 * k))..lineTo(21 * k, 7 * k), p);
    canvas.drawPath(Path()..moveTo(21 * k, 17 * k)..lineTo(21 * k, 19 * k)..arcToPoint(Offset(19 * k, 21 * k), radius: Radius.circular(2 * k))..lineTo(17 * k, 21 * k), p);
    canvas.drawPath(Path()..moveTo(7 * k, 21 * k)..lineTo(5 * k, 21 * k)..arcToPoint(Offset(3 * k, 19 * k), radius: Radius.circular(2 * k))..lineTo(3 * k, 17 * k), p);
    for (final x in [8.0, 12.0, 17.0]) {
      canvas.drawLine(Offset(x * k, 7 * k), Offset(x * k, 17 * k), p);
    }
    canvas.drawLine(Offset(13.5 * k, 7 * k), Offset(13.5 * k, 17 * k), p..strokeWidth = 1.2 * k);
  }

  @override
  bool shouldRepaint(_BarkodCiz o) => o.renk != renk;
}
