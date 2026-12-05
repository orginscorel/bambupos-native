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
import 'hizli_satis/hs_api.dart';
import 'hizli_satis/hs_iade.dart';
import 'hizli_satis/hs_modeller.dart';
import 'hizli_satis/hs_odeme.dart';
import 'hizli_satis/hs_onay.dart';
import 'hizli_satis/hs_ortak.dart';
import 'hizli_satis/hs_pencereler.dart';
import 'hizli_satis/hs_tarti.dart';
import 'hizli_satis/hs_terazi.dart';
import 'hizli_satis/hs_urun_formu.dart';
import 'ortak.dart';
import 'urun_gorseli.dart';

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

  Map<String, dynamic>? _kampanya;
  String _kampanyaImza = '';
  bool _kampanyaBekliyor = false;
  Timer? _kampanyaZaman;

  bool _islem = false;
  String? _maliMesaj;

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
    WidgetsBinding.instance.addPostFrameCallback((_) => _musteriBaslat());
    _yukle();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_tusDinle);
    _kampanyaZaman?.cancel();
    _okZaman?.cancel();
    _okSinyal?.cancel();
    _musteri.bosalt();
    _ara.dispose();
    _odak.dispose();
    _satirKaydir.dispose();
    _surum.dispose();
    super.dispose();
  }

  /* ───────── yükleme ───────── */

  Future<void> _yukle() async {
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
    await _katalogYukle();
    _kampanyaHesapla();
    _okuyucuBildir();
  }

  Future<void> _katalogYukle() async {
    try {
      final k = await _hs.katalog();
      if (!mounted) return;
      setState(() {
        _urunler = k.urunler;
        _kategoriler = k.kategoriler;
        _reyonlar = k.reyonlar;
        _hizli = k.hizli;
        _skt = {for (final s in k.skt) s.urunId: s};
        _sktSira = [for (final s in k.skt) s.urunId];
        if (_ilkYukleme && _hizli.isNotEmpty && _kat == null) _kat = 'hizli';
        _ilkYukleme = false;
      });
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
      if (_satirKaydir.hasClients) _satirKaydir.animateTo(_satirKaydir.position.maxScrollExtent, duration: Hareket.kisa, curve: Curves.easeOut);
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
      final var_ = l.where((s) => s.urun.id == u.id && s.gram == null && s.birimMinor == null && s.cesitli == null).firstOrNull;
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

  Future<List<HsDara>?> _daraDuzenle() async {
    final l = await hsDaraPenceresi(context,
        api: _hs, mevcut: _daralar, ambalajUrunleri: _urunler.where((u) => u.stokTakip && !u.tartili).toList());
    if (l != null && mounted) setState(() => _daralar = l);
    return l;
  }

  /// Tartı penceresi; [satir] verilirse yeniden tartar.
  Future<void> _tartiAc(HsUrun u, {HsSatir? satir}) async {
    final r = await hsTartiPenceresi(
      context,
      urun: u,
      daralar: _daralar,
      terazi: _terazi,
      baslangicDara: satir != null ? satir.dara : _daraOku(),
      yenidenTart: satir != null,
      birim: _ayar.tartiBirim,
      gramajlar: _ayar.gramajlar,
      daraSecildi: _daraYaz,
      daraDuzenle: _ayar.daraDuzenle ? _daraDuzenle : null,
    );
    if (r == null || !mounted) {
      _odakla();
      return;
    }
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
        if (n <= 0) {
          _aktif.satirlar.remove(s);
        } else {
          s.qty = math.min(999, n);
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
            not: x.gram != null ? hsKg(x.gram!) : null,
          ),
      ],
      indirim: _kampanyaMinor + _indirimMinor,
    );
  }

  Future<void> _musteriBaslat() async {
    final o = _d.oturum;
    if (o == null || !_musteri.destekli) return;
    final logo = o.isletmeLogo;
    _musteri.marka(o.isletme, logo == null ? null : (logo.startsWith('http') ? logo : _d.api.taban.resolve(logo).toString()), o.musteriEkrani);
    await _musteri.otomatikAc(_d.tercihOku(MusteriEkrani.otomatikTercih));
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
    final r = await hsUrunFormu(context, api: _hs, urun: u, barkod: barkod, reyonlar: _reyonlar, varsayilanKat: _kat is int ? _kat as int : null, fiyatYetki: _ayar.fiyatYetki);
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
    _ekle(u, adet: c.n);
  }

  Future<int?> _sayiSor(String baslik, String ilk, {bool ondalik = false, String? ipucu, String? not}) => pencereAc<int>(
        context: context,
        builder: (ctx) {
          final c = TextEditingController(text: ilk)..selection = TextSelection(baseOffset: 0, extentOffset: ilk.length);
          void tamam() {
            final v = ondalik ? hsKurusOku(c.text) : int.tryParse(c.text.trim());
            if (v != null && (ondalik ? v >= 0 : v > 0)) Navigator.pop(ctx, v);
          }

          return AlertDialog(
            title: Text(baslik),
            content: SizedBox(
              width: 320,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TextField(
                  controller: c,
                  autofocus: true,
                  keyboardType: TextInputType.numberWithOptions(decimal: ondalik),
                  inputFormatters: [FilteringTextInputFormatter.allow(ondalik ? RegExp(r'[0-9.,]') : RegExp(r'[0-9]'))],
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  decoration: InputDecoration(hintText: ipucu, suffixText: ondalik ? '₺' : null, border: const OutlineInputBorder()),
                  onSubmitted: (_) => tamam(),
                ),
                if (not != null) ...[const SizedBox(height: 8), hsUyari(not, hata: false)],
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
              FilledButton(onPressed: tamam, child: const Text('Tamam')),
            ],
          );
        },
      );

  Future<void> _adetYaz(HsSatir s) async {
    final n = await _sayiSor('${s.ad} — adet', '${s.qty}');
    if (n != null) _degis(() => s.qty = math.min(999, n));
    _odakla();
  }

  Future<void> _fiyatYaz(HsSatir s) async {
    final m = await _sayiSor('${s.ad} — birim fiyat', hsTutarYaz(s.birimFiyat),
        ondalik: true, not: _ayar.fiyatDegistir ? null : 'Fiyat değiştirme yetkiniz yok; satışta yönetici onayı (PIN) istenecek.');
    if (m != null) {
      _degis(() => s.birimMinor = m == s.urun.fiyat ? null : m);
      _zararUyar(s);
    }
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

  /// Web maliBekle: ~90 sn /payments/{id}/query yoklaması; red/iptalde satış iptal, sepet kalır.
  Future<bool> _maliBekle(int siparisId, List<int> idler) async {
    final kalan = [...idler];
    final bitis = DateTime.now().add(const Duration(seconds: 90));
    setState(() => _maliMesaj = 'Mali cihazda ödeme bekleniyor…');
    try {
      while (kalan.isNotEmpty && DateTime.now().isBefore(bitis)) {
        await Future<void>.delayed(const Duration(milliseconds: 2500));
        for (final id in [...kalan]) {
          try {
            final r = await _hs.odemeSorgu(id);
            if (r.durum == 'succeeded') {
              kalan.remove(id);
            } else if (r.durum == 'failed' || r.durum == 'cancelled') {
              try {
                await _hs.maliIptal(siparisId);
              } on ApiHata catch (_) {}
              if (mounted) context.bildir2('Ödeme alınamadı', '${r.mesaj ?? 'Mali cihaz işlemi reddetti'}. Satış iptal edildi, sepet duruyor.', hata: true);
              return false;
            }
          } on ApiHata catch (_) {
            // geçici hata → beklemeye devam
          }
        }
      }
      if (kalan.isNotEmpty && mounted) context.bildir2('Mali cihaz yanıtı gecikti', 'Ödemeyi Kasa › Sorgula ile kontrol edin.', hata: true);
      return true;
    } finally {
      if (mounted) setState(() => _maliMesaj = null);
    }
  }

  Future<void> _sonucGoster(HsSatisSonuc v) async {
    final kapat = Timer(Duration(milliseconds: v.paraUstu > 0 ? 6000 : 2500), () {
      if (mounted) Navigator.of(context, rootNavigator: true).maybePop();
    });
    await pencereAc<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: InkWell(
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

  /* ───────── çizim ───────── */

  List<HsUrun> get _gorunen => hsGorunen(_urunler, _ara.text, _kat, hizli: _hizli, sktSira: _sktSira);

  bool get _aramaVar => hsCarpanAyir(_ara.text).q.isNotEmpty;

  String get _baslik {
    if (_aramaVar) return 'Arama sonuçları';
    if (_kat == 'hizli') return 'Hızlı ürünler';
    if (_kat == 'skt') return "SKT'si yaklaşan ürünler — önce bunları satın";
    if (_kat == null) return 'Tüm ürünler';
    return '${_kategoriler.where((k) => hsI(k['id']) == _kat).firstOrNull?['ad'] ?? 'Ürünler'}';
  }

  void _katSec(Object? k) {
    setState(() {
      _kat = k;
      _ara.clear();
    });
    _odakla();
  }

  /// Kategori öğeleri: (etiket, kimlik, adet, ikon, alt yazı).
  List<({String ad, Object? id, int adet, IconData? ikon, String? alt})> get _katOgeleri => [
        (ad: 'Tümü', id: null, adet: _urunler.length, ikon: Icons.apps_rounded, alt: null),
        if (_hizli.isNotEmpty) (ad: 'Hızlı', id: 'hizli', adet: _hizli.length, ikon: Icons.bolt_rounded, alt: null),
        if (_ayar.sonKullanma && _sktSira.isNotEmpty) (ad: 'SKT yaklaşan', id: 'skt', adet: _sktSira.length, ikon: Icons.event_busy_outlined, alt: '${_sktSira.length} ürün · 7 gün'),
        for (final k in _kategoriler) (ad: '${k['ad'] ?? ''}', id: hsI(k['id']), adet: hsI(k['adet'], _urunler.where((u) => u.kategoriId == hsI(k['id'])).length), ikon: null, alt: null),
      ];

  Widget _solMenuOgesi(({String ad, Object? id, int adet, IconData? ikon, String? alt}) o) {
    final secili = _kat == o.id && !_aramaVar;
    final r = o.id is int ? _renk(o.id as int) : Renk.marka;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Material(
        color: secili ? Renk.markaAcik : Colors.transparent,
        borderRadius: koseYuvarlak,
        child: InkWell(
          borderRadius: koseYuvarlak,
          onTap: () => _katSec(o.id),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(borderRadius: koseYuvarlak, border: Border.all(color: secili ? Renk.markaKenar : Renk.cizgi)),
            child: Row(children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: o.ikon == null ? r.withValues(alpha: .14) : (secili ? Renk.markaKenar : Renk.ic), borderRadius: BorderRadius.circular(9)),
                child: o.ikon != null
                    ? Icon(o.ikon, size: 18, color: o.id == 'skt' ? Renk.hata : (secili ? Renk.marka : Renk.ikinci))
                    : Text(o.ad.isEmpty ? '?' : o.ad.characters.first.toUpperCase(), style: TextStyle(fontWeight: FontWeight.w800, color: r)),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(o.ad,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, height: 1.15, fontWeight: secili ? FontWeight.w700 : FontWeight.w600, color: secili ? Renk.marka : Renk.yazi)),
                  if (o.alt != null) Text(o.alt!, style: TextStyle(fontSize: 11, color: Renk.soluk)),
                ]),
              ),
              if (o.adet > 0 && o.alt == null) Text('${o.adet}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.soluk)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _ustDugme(String etiket, IconData ikon, VoidCallback? bas, {bool secili = false, String? ipucu}) => Tooltip(
        message: ipucu ?? etiket,
        child: Padding(
          padding: const EdgeInsets.only(left: 6),
          child: SecimHapi(etiket: etiket, ikon: ikon, secili: secili, bas: bas ?? () {}),
        ),
      );

  Widget _okuyucuRozeti() {
    final son = _okuyucuSon;
    final durum = son == null ? 'yok' : (DateTime.now().difference(son).inMinutes < 30 ? 'aktif' : 'bekliyor');
    final r = durum == 'aktif' ? Renk.basari : (durum == 'bekliyor' ? Renk.uyari : Renk.soluk);
    return Tooltip(
      message: durum == 'aktif' ? 'Barkod okuyucu çalışıyor' : (durum == 'bekliyor' ? 'Okuyucu bir süredir okutmadı' : 'Henüz okuyucuyla okutma yok'),
      child: Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: r, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text('Okuyucu', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.ikinci)),
        ]),
      ),
    );
  }

  Widget _aramaKutusu(bool genis) {
    final c = hsCarpanAyir(_ara.text);
    return TextField(
      controller: _ara,
      focusNode: _odak,
      autofocus: true,
      textInputAction: TextInputAction.done,
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _araEnter(),
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      decoration: InputDecoration(
        isDense: true,
        hintText: genis ? 'Barkod okutun ya da ürün adı yazın · 5* = 5 adet' : 'Barkod / ürün ara · 5* = 5 adet',
        prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
        suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
          if (c.n > 1)
            Container(
              margin: const EdgeInsets.only(right: 4),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: Renk.marka, borderRadius: BorderRadius.circular(999)),
              child: Text('× ${c.n}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
            ),
          if (_okunuyor) const Padding(padding: EdgeInsets.all(10), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))),
          if (_ara.text.isNotEmpty)
            IconButton(
                onPressed: () {
                  _ara.clear();
                  setState(() {});
                  _odakla();
                },
                icon: const Icon(Icons.close_rounded, size: 18)),
        ]),
        border: const OutlineInputBorder(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final genis = MediaQuery.sizeOf(context).width >= 900;
    final gorunen = _gorunen;
    final ust = Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: Renk.yuzey, border: Border(bottom: BorderSide(color: Renk.cizgi))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (genis) ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: SizedBox(width: 560, child: _aramaKutusu(true))) else Expanded(child: _aramaKutusu(false)),
          if (genis) ...[
            _okuyucuRozeti(),
            const Spacer(),
            if (_ayar.urunEkle || _ayar.urunDuzenle) _ustDugme(_duzenle ? 'Bitti' : 'Ürünler', _duzenle ? Icons.check_rounded : Icons.edit_outlined, () => setState(() => _duzenle = !_duzenle), secili: _duzenle, ipucu: 'Ürün ekle / düzenle'),
            _ustDugme('Son satışlar', Icons.receipt_long_outlined, _sonSatislar, ipucu: 'Son satışlar ve iade (F9)'),
            if (_musteri.destekli) _ustDugme('Müşteri ekranı', Icons.connected_tv_outlined, _musteriDegistir, secili: _musteri.acik.value, ipucu: 'Müşteri ekranı (F10)'),
          ] else
            PopupMenuButton<String>(
              tooltip: 'Diğer',
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (k) => switch (k) {
                'urun' => setState(() => _duzenle = !_duzenle),
                'son' => _sonSatislar(),
                'ekran' => _musteriDegistir(),
                _ => null,
              },
              itemBuilder: (_) => [
                if (_ayar.urunEkle || _ayar.urunDuzenle) PopupMenuItem(value: 'urun', child: Text(_duzenle ? 'Ürün düzenlemeyi bitir' : 'Ürün ekle / düzenle')),
                const PopupMenuItem(value: 'son', child: Text('Son satışlar ve iade')),
                if (_musteri.destekli) const PopupMenuItem(value: 'ekran', child: Text('Müşteri ekranı')),
              ],
            ),
        ]),
        if (!genis) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 38,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final o in _katOgeleri)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: SecimHapi(etiket: o.ad, ikon: o.ikon, vurgu: o.id == 'skt' ? Renk.hata : null, secili: _kat == o.id && !_aramaVar, bas: () => _katSec(o.id)),
                ),
            ]),
          ),
        ],
      ]),
    );

    final izgara = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_fiyatSor)
        Container(
          color: Renk.uyariZemin,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            Icon(Icons.price_check_rounded, color: Renk.uyari),
            const SizedBox(width: 8),
            Expanded(child: Text('Fiyat sorgulama: ürünü okutun ya da dokunun — sepete eklenmez.', style: TextStyle(fontWeight: FontWeight.w700, color: Renk.uyari))),
            TextButton(onPressed: _fiyatSorDegistir, child: const Text('Kapat')),
          ]),
        ),
      if (_duzenle)
        Container(
          color: Renk.markaAcik,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(children: [
            Icon(Icons.edit_outlined, size: 18, color: Renk.marka),
            const SizedBox(width: 8),
            Expanded(child: Text('Düzenleme modu: ürüne dokunun.', style: TextStyle(fontWeight: FontWeight.w700, color: Renk.marka))),
            if (_ayar.urunEkle) TextButton.icon(onPressed: () => _urunFormu(null), icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Yeni ürün')),
            TextButton(onPressed: () => setState(() => _duzenle = false), child: const Text('Bitti')),
          ]),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        child: Row(children: [
          Expanded(child: Text(_baslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
          Text('${gorunen.length} ürün', style: TextStyle(fontSize: 12.5, color: Renk.soluk, fontWeight: FontWeight.w600)),
        ]),
      ),
      Expanded(
        child: _yukleniyor
            ? const Center(child: CircularProgressIndicator())
            : gorunen.isEmpty
                ? _bosDurum()
                : GridView.builder(
                    padding: const EdgeInsets.all(10),
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: genis ? 190 : 200, mainAxisExtent: _ayar.yuzGramGoster ? 160 : 146, crossAxisSpacing: 8, mainAxisSpacing: 8),
                    itemCount: gorunen.length,
                    itemBuilder: (_, i) => _urunKarti(gorunen[i]),
                  ),
      ),
    ]);

    final govde = genis
        ? Column(children: [
            ust,
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  width: 196,
                  decoration: BoxDecoration(color: Renk.yuzey, border: Border(right: BorderSide(color: Renk.cizgi))),
                  child: ListView(padding: const EdgeInsets.all(8), children: [for (final o in _katOgeleri) _solMenuOgesi(o)]),
                ),
                Expanded(child: izgara),
                Container(
                  width: MediaQuery.sizeOf(context).width >= 1200 ? 430 : 390,
                  decoration: BoxDecoration(color: Renk.yuzey, border: Border(left: BorderSide(color: Renk.cizgi))),
                  child: _sepetPaneli(),
                ),
              ]),
            ),
          ])
        : Column(children: [
            ust,
            Expanded(child: izgara),
            Material(
              color: Renk.marka,
              child: InkWell(
                onTap: _sepetCekmecesi,
                child: SafeArea(
                  top: false,
                  child: Container(
                    height: 58,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(children: [
                      const Icon(Icons.shopping_basket_outlined, color: Colors.white),
                      const SizedBox(width: 10),
                      Text('${_aktif.ad} · ${_aktif.adet}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
                      const Spacer(),
                      Text(para(_toplam), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Colors.white)),
                      const Icon(Icons.keyboard_arrow_up_rounded, color: Colors.white),
                    ]),
                  ),
                ),
              ),
            ),
          ]);

    return Stack(children: [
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
                  const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3)),
                  const SizedBox(height: 6),
                  Text(_maliMesaj!, style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text('Müşteri kartını/ödemeyi cihazda tamamlasın', style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
                ]),
              ),
            ),
          ),
        ),
      ],
    ]);
  }

  Future<void> _sepetCekmecesi() async {
    await cekmeceAc<void>(context,
        baslik: 'Sepet',
        icerik: (ctx) => ValueListenableBuilder<int>(
              valueListenable: _surum,
              builder: (_, _, _) => _sepetPaneli(once: () => Navigator.pop(ctx)),
            ));
    _odakla();
  }

  Widget _bosDurum() {
    final q = hsCarpanAyir(_ara.text).q;
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(q.isEmpty ? 'Bu bölümde ürün yok.' : '“$q” ile eşleşen ürün yok.', style: TextStyle(color: Renk.ikinci)),
        if (_ayar.urunEkle) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => _urunFormu(null, barkod: RegExp(r'^\d{4,}$').hasMatch(q) ? q : ''),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Yeni ürün ekle'),
          ),
        ],
      ]),
    );
  }

  Widget _rozet(String metin, Color renk) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: renk.withValues(alpha: .12), borderRadius: BorderRadius.circular(6)),
        child: Text(metin, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: renk)),
      );

  Widget _urunKarti(HsUrun u) {
    final sk = _ayar.sonKullanma && !_duzenle ? _skt[u.id] : null;
    final pasif = !u.satista || u.stokBitti;
    return Opacity(
      opacity: pasif ? .5 : 1,
      child: Material(
        color: Renk.yuzey,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _urunTikla(u),
          child: Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: _duzenle ? Renk.markaKenar : Renk.cizgi)),
            padding: const EdgeInsets.all(8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: u.gorsel == null ? _renk(u.id).withValues(alpha: .14) : Renk.ic, borderRadius: BorderRadius.circular(8)),
                    clipBehavior: Clip.antiAlias,
                    child: u.gorsel == null
                        ? Center(
                            child: Text(u.ad.isEmpty ? '?' : u.ad.characters.first.toUpperCase(),
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _renk(u.id))))
                        : UrunGorseli(u.gorsel!),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(u.ad, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.25)),
                  ),
                  if (_duzenle) Icon(Icons.edit_rounded, size: 16, color: Renk.marka) else if (u.tartili) Icon(Icons.scale_outlined, size: 16, color: Renk.soluk),
                ]),
              ),
              if (sk != null || !u.satista || u.stokBitti)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Wrap(spacing: 4, children: [
                    if (sk != null) _rozet(hsSktYazi(sk), sk.gun < 0 ? Renk.hata : Renk.uyari),
                    if (!u.satista) _rozet('Tükendi', Renk.hata) else if (u.stokBitti) _rozet('Stok yok', Renk.soluk),
                  ]),
                ),
              Text('${para(u.fiyat)}${u.birimEki}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Renk.marka)),
              if (_ayar.yuzGramGoster && u.tartili && u.fiyat > 0)
                Text('100 g ${para(hsYuzGramFiyat(u.fiyat))}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.ikinci)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _satir(HsSatir x) {
    final vurgu = _sonEklenen == x.uid;
    return AnimatedContainer(
      duration: Hareket.kisa,
      color: vurgu ? Renk.markaAcik : (x.ozelFiyat ? const Color(0x1AA855F7) : Colors.transparent),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(x.ad, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
              if (x.zararina) ...[const SizedBox(width: 5), Tooltip(message: 'Satış fiyatı alış maliyetinin altında', child: _rozet('Zararına', Renk.hata))],
            ]),
            const SizedBox(height: 2),
            if (x.gram != null)
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _tartiAc(x.urun, satir: x),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(border: Border.all(color: Renk.markaKenar), borderRadius: BorderRadius.circular(6)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.scale_outlined, size: 13, color: Renk.marka),
                      const SizedBox(width: 3),
                      Text(hsKg(x.gram!), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Renk.marka)),
                    ]),
                  ),
                ),
                Text('× ${para(x.urun.fiyat)}/kg${x.dara != null ? ' · dara ${x.dara!.gram} g' : ''}${x.tutarMinor != null ? ' · ₺ ile' : ''}',
                    style: TextStyle(fontSize: 12, color: Renk.ikinci)),
              ])
            else if (x.cesitli != null)
              Text('Barkodsuz · KDV %${x.cesitli!.kdv} · ${para(x.birimFiyat)}', style: TextStyle(fontSize: 12, color: Renk.ikinci))
            else
              InkWell(
                onTap: () => _fiyatYaz(x),
                child: Text('${para(x.birimFiyat)} / adet${x.ozelFiyat ? ' (özel)' : ''}',
                    style: TextStyle(fontSize: 12, color: x.ozelFiyat ? const Color(0xFF9333EA) : Renk.ikinci, decoration: TextDecoration.underline, decorationStyle: TextDecorationStyle.dotted)),
              ),
          ]),
        ),
        if (x.gram == null) ...[
          IconButton(visualDensity: VisualDensity.compact, onPressed: () => _adet(x, -1), icon: const Icon(Icons.remove_rounded, size: 18)),
          InkWell(
            onTap: () => _adetYaz(x),
            child: Container(
              constraints: const BoxConstraints(minWidth: 30),
              alignment: Alignment.center,
              child: Text('${x.qty}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            ),
          ),
          IconButton(visualDensity: VisualDensity.compact, onPressed: () => _adet(x, 1), icon: const Icon(Icons.add_rounded, size: 18)),
        ],
        SizedBox(width: 76, child: Text(para(x.tutar), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w800))),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: 'Sil',
          onPressed: () => _degis(() => _aktif.satirlar.remove(x)),
          icon: Icon(Icons.delete_outline_rounded, size: 18, color: Renk.hata),
        ),
      ]),
    );
  }

  Widget _sepetPaneli({VoidCallback? once}) {
    final s = _aktif;
    final bos = s.satirlar.isEmpty || _islem;
    final kartK = _kartK;
    final diger = _ayar.yontemler.where((y) => y.k != 'cash' && y.k != kartK).toList();
    final kmp = _kampanyaGecerli;
    void eylem(VoidCallback f) {
      once?.call();
      f();
    }

    Widget arac(String e, IconData i, VoidCallback f, {bool secili = false}) => Expanded(
          child: TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 6),
              foregroundColor: secili ? Renk.marka : Renk.ikinci,
              backgroundColor: secili ? Renk.markaAcik : null,
            ),
            onPressed: f,
            child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(i, size: 19), Text(e, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700), maxLines: 1)]),
          ),
        );

    Widget ozetSatir(String a, String b, {Color? renk, VoidCallback? kaldir}) => Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Row(children: [
            Expanded(child: Text(a, style: TextStyle(color: renk ?? Renk.ikinci, fontWeight: renk != null ? FontWeight.w600 : null))),
            if (kaldir != null) InkWell(onTap: kaldir, child: Padding(padding: const EdgeInsets.all(2), child: Icon(Icons.close_rounded, size: 15, color: Renk.soluk))),
            Text(b, style: TextStyle(color: renk ?? Renk.ikinci, fontWeight: FontWeight.w700)),
          ]),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        height: 50,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
        child: Row(children: [
          Expanded(
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(vertical: 6), children: [
              for (final x in _sepetler)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: SecimHapi(
                    ikon: Icons.shopping_basket_outlined,
                    etiket: x.id == _aktifId ? '${x.ad} · ${x.adet} ürün' : '${x.ad} · ${para(x.araToplam)}',
                    secili: x.id == _aktifId,
                    bas: () => _degis(() => _aktifId = x.id),
                    kapat: _sepetler.length > 1 ? () => _sepetiKapat(x) : null,
                  ),
                ),
            ]),
          ),
          IconButton(tooltip: 'Yeni sepet (müşteri bekletme)', onPressed: _yeniSepet, icon: const Icon(Icons.add_rounded)),
          IconButton(tooltip: 'Sepeti temizle', onPressed: s.satirlar.isEmpty ? null : _sepetiTemizle, icon: Icon(Icons.delete_sweep_outlined, color: s.satirlar.isEmpty ? null : Renk.hata)),
        ]),
      ),
      Expanded(
        child: s.satirlar.isEmpty
            ? Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.qr_code_scanner_rounded, size: 40, color: Renk.soluk),
                  const SizedBox(height: 8),
                  Text('Barkod okutun ya da ürüne dokunun.', style: TextStyle(color: Renk.ikinci)),
                ]),
              )
            : ListView.separated(
                controller: once == null ? _satirKaydir : null,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                itemCount: s.satirlar.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: Renk.cizgi),
                itemBuilder: (_, i) => _satir(s.satirlar[i]),
              ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: Renk.cizgi))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            arac('Barkodsuz F6', Icons.add_box_outlined, _cesitli),
            arac('Fiyat gör F3', Icons.price_check_rounded, () => eylem(_fiyatSorDegistir), secili: _fiyatSor),
            arac('İndirim F7', Icons.percent_rounded, _indirim, secili: s.indirim != null),
            arac('Kupon', Icons.confirmation_number_outlined, _kupon, secili: s.kupon != null),
          ]),
          const SizedBox(height: 4),
          if (_kampanyaMinor > 0 || _indirimMinor > 0 || s.kupon != null) ...[
            ozetSatir('Ara toplam', para(s.araToplam)),
            for (final k in hsL(kmp?['satirlar'])) ozetSatir('${k['ad'] ?? 'Kampanya'}', '−${para(hsI(k['tutar_minor']))}', renk: Renk.basari),
            if (s.kupon != null && kmp?['kupon_gecersiz'] == true)
              InkWell(onTap: _kupon, child: hsUyari('Kupon “${s.kupon}” geçersiz — düzeltin ya da kaldırın.'))
            else if (s.kupon != null)
              ozetSatir('Kupon ${s.kupon}', '', renk: Renk.basari, kaldir: () => _degis(() => s.kupon = null)),
            if (s.indirim != null)
              ozetSatir(
                'İndirim${s.indirim!.yuzde ? ' %${s.indirim!.deger.toString().replaceAll('.', ',')}' : ''}${s.indirim!.sebep.isNotEmpty ? ' · ${s.indirim!.sebep}' : ''}',
                '−${para(_indirimMinor)}',
                renk: Renk.basari,
                kaldir: () => _degis(() => s.indirim = null),
              ),
            const SizedBox(height: 2),
          ],
          Row(children: [
            Text('Toplam', style: TextStyle(fontSize: 14, color: Renk.ikinci)),
            if (_kampanyaBekliyor) const Padding(padding: EdgeInsets.only(left: 8), child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2))),
            const Spacer(),
            Text(para(_toplam), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            if (_nakitVar)
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 56), backgroundColor: Renk.basari),
                  onPressed: bos ? null : () => eylem(() => _ode('cash')),
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('Nakit F1', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
            if (kartK != null) ...[
              if (_nakitVar) const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
                  onPressed: bos ? null : () => eylem(() => _ode(kartK)),
                  icon: const Icon(Icons.credit_card_rounded),
                  label: Text('${_yontemAdi(kartK)} F2', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 6),
          Row(children: [
            if (_ayar.veresiye) ...[
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: bos ? null : () => eylem(_veresiye),
                  icon: const Icon(Icons.menu_book_outlined, size: 18),
                  label: const Text('Veresiye', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: bos || _ayar.yontemler.isEmpty ? null : () => eylem(_parcali),
                icon: const Icon(Icons.call_split_rounded, size: 18),
                label: const Text('Parçalı F4', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
          if (diger.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final y in diger)
                  OutlinedButton.icon(
                    onPressed: bos ? null : () => eylem(() => _ode(y.k)),
                    icon: Icon(hsYontemIkon(y.k), size: 16),
                    label: Text(y.ad),
                  ),
              ]),
            ),
        ]),
      ),
    ]);
  }
}
