// TEZGÂH SEÇİM PENCERESİ — web Panel/Tezgah/Index.vue "secim" (tzp).
//
// v5 (2026-12-17): solda Boy + Bardak tipi büyük simgeli kutular, sağda en üstte
// isim alanı (ekran klavyeli) ve özellik kartları.
//
// v4.2 (2026-12-16, Cofil "ekstralar karışık / aşağı kaydırma"): başlıkta görsel + ad +
// seçim özeti; gövde tek akış kartlar (Boy, gruplar, Özel istek) çip seçimli,
// kaydırmasız sütun yerleşimi; altta adet − n + ve "Sepete ekle ₺…".
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../app/hareket.dart';

import '../app/tema.dart';
import '../core/bicim.dart';
import '../core/kategori_simgeleri.dart';
import '../core/modeller.dart';
import 'ekran_klavyesi.dart' show KlavyeliAlan, KlavyePayi;
import 'urun_gorseli.dart';
import 'urun_secimi.dart' show UrunSecimi;

/// Web NOTLAR ile aynı hazır özel istekler.
const tezgahNotlari = ['Az buzlu', 'Ekstra sıcak', 'Ilık', 'Az şekerli', 'Kapaklı', 'Pipetsiz'];

Future<UrunSecimi?> tezgahSecimiAc(
  BuildContext context,
  Urun urun, {
  int? varyantId,
  List<int>? secili,
  int adet = 1,
  String? not,
  String? kisi,
  bool duzenle = false,
  ({String simge, String ad})? kategori,
}) {
  return showGeneralDialog<UrunSecimi>(
    context: context,
    barrierDismissible: true,
    barrierLabel: urun.ad,
    barrierColor: const Color(0x8C0F172A),
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder: (ctx, _, _) {
      final g = MediaQuery.sizeOf(ctx);
      final dar = g.width < 860;
      // Web .tzp-k.sc-p ile aynı (2026-12-17): küçük/alçak ekranda pencere ekranı kaplar.
      final kucuk = g.width <= 1280 || g.height <= 860;
      final pay = kucuk ? 8.0 : 16.0;
      final pw = math.min(1360.0, g.width - pay * 2);
      final ph = math.min(940.0, g.height - pay * 2);
      final icerik = _TezgahSecim(urun: urun, varyantId: varyantId, secili: secili, adet: adet, not: not, kisi: kisi, duzenle: duzenle, dar: dar, genislik: pw, kategori: kategori);
      final kutu = Material(
        color: Renk.yuzey,
        borderRadius: dar ? null : BorderRadius.circular(26),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(top: dar, bottom: dar, child: icerik),
      );
      // EKRAN KLAVYESİ (2026-12-17): isim / Not'a dokununca açılan klavye pencerenin
      // üstüne binmez — pencere klavyenin üstünde kalan alana küçülür, odaktaki alan
      // görünür alana kayar (KlavyePayi; ağaç her durumda aynı kalır, odak kaybolmaz).
      if (dar) return KlavyePayi(dolgu: true, child: kutu);
      return KlavyePayi(
        dolgu: true,
        child: LayoutBuilder(
          builder: (_, k) => Align(
            alignment: Alignment.center,
            child: Padding(
              padding: EdgeInsets.all(pay),
              // SABİT BOYUT (2026-12-05): pencere en çok seçenekli ürünün boyunda sabit —
              // az seçenekli üründe de aynı büyüklük, iç içe/dengesiz alt kısım yok.
              child: SizedBox(
                width: pw,
                height: math.min(ph, k.maxHeight - pay * 2),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    boxShadow: const [BoxShadow(color: Color(0x8C0F172A), blurRadius: 90, spreadRadius: -30, offset: Offset(0, 40))],
                  ),
                  child: kutu,
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (_, a, _, c) => pencereGecisi(a, c, (a, c) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: .98, end: 1.0).animate(a), child: c),
    )),
  );
}

/// "Servis · sıcak / soğuk" (ambalaj grubu) seçim penceresinde "Bardak tipi" görünür (2026-12-16 işletme).
String tezgahGrupAdi(String ad) => ad.startsWith('Servis · ') ? 'Bardak tipi' : ad;

class _TezgahSecim extends StatefulWidget {
  const _TezgahSecim({required this.urun, this.varyantId, this.secili, required this.adet, this.not, this.kisi, required this.duzenle, required this.dar, this.genislik = 940, this.kategori});
  final Urun urun;
  /// Ürünün kategorisi (simge anahtarı + ad): içecek / yiyecek ayrımı için.
  final ({String simge, String ad})? kategori;
  final int? varyantId;
  final List<int>? secili;
  final int adet;
  final String? not;
  final String? kisi;
  final bool duzenle;
  final bool dar;
  /// Pencere genişliği (geniş ekranda sağ sütun hesabı — LayoutBuilder yerine,
  /// gövde IntrinsicHeight ile içeriğe göre kısalabilsin).
  final double genislik;

  @override
  State<_TezgahSecim> createState() => _TezgahSecimDurum();
}

class _TezgahSecimDurum extends State<_TezgahSecim> {
  Urun get u => widget.urun;
  int? _varyant;
  final _secim = <int, List<int>>{};
  late int _adet = widget.adet;
  late final _not = TextEditingController(text: widget.not ?? '');
  /// Adet başına müşteri adı (1. bardak, 2. bardak…); boş olan bir öncekinin adını alır.
  late final List<TextEditingController> _kisiler = [_yeniKisi(widget.kisi ?? '')];

  TextEditingController _yeniKisi(String t) => TextEditingController(text: t)..addListener(() => setState(() {}));

  /// Adet değişince isim alanı sayısı eşitlenir (silinen alanın yazısı kaybolur).
  void _adetAyarla(int n) => setState(() {
        _adet = n;
        while (_kisiler.length < n) {
          _kisiler.add(_yeniKisi(''));
        }
        while (_kisiler.length > n) {
          _kisiler.removeLast().dispose();
        }
      });

  /// i. bardağın geçerli adı: kendisi, boşsa en yakın öncekinin adı; hiç yoksa null.
  String? _etkinAd(int i) {
    for (var j = i; j >= 0; j--) {
      final t = _kisiler[j].text.trim();
      if (t.isNotEmpty) return t;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    final vs = u.varyantlar;
    _varyant = widget.varyantId ?? (vs.isEmpty ? null : (vs.where((v) => v.varsayilan).firstOrNull ?? vs.first).id);
    for (final g in u.gruplar) {
      _secim[g.id] = widget.secili != null
          ? [for (final s in g.secenekler) if (widget.secili!.contains(s.id)) s.id]
          : [for (final s in g.secenekler) if (s.varsayilan) s.id];
    }
    _not.addListener(() => setState(() {}));
    // Düzenlemede ya da adetle açılışta isim alanları adetle eşit.
    while (_kisiler.length < _adet) {
      _kisiler.add(_yeniKisi(''));
    }
  }

  @override
  void dispose() {
    _not.dispose();
    for (final k in _kisiler) {
      k.dispose();
    }
    super.dispose();
  }

  bool _tekli(SecenekGrubu g) => g.tekli || g.enCok == 1;

  void _dokun(SecenekGrubu g, Secenek s) => setState(() {
        final l = _secim[g.id]!;
        if (l.contains(s.id)) {
          if (_tekli(g) && g.zorunlu) return;
          l.remove(s.id);
          return;
        }
        if (_tekli(g)) {
          _secim[g.id] = [s.id];
          return;
        }
        if (g.enCok != null && g.enCok! > 0 && l.length >= g.enCok!) return;
        l.add(s.id);
      });

  /// Grup fiyatı: seçilen ücretli seçenekler pahalıdan ucuza; ilk free_limit ücretsiz.
  int _grupFiyati(SecenekGrubu g) {
    final f = [for (final s in g.secenekler) if (_secim[g.id]!.contains(s.id) && !s.varsayilan) s.fiyat]..sort((a, b) => b.compareTo(a));
    return f.skip(g.ucretsizLimit).fold(0, (t, x) => t + x);
  }

  int get _birim {
    final v = u.varyantlar.where((x) => x.id == _varyant).firstOrNull;
    return (v?.fiyat ?? u.kanalFiyati('pickup')) + u.gruplar.fold(0, (t, g) => t + _grupFiyati(g));
  }

  SecenekGrubu? get _eksik => u.gruplar.where((g) {
        final n = _secim[g.id]!.length;
        return (g.zorunlu && g.secenekler.isNotEmpty && n < math.max(1, g.enAz)) || n < g.enAz;
      }).firstOrNull;

  String _kural(SecenekGrubu g) {
    if (g.zorunlu && _tekli(g)) return 'birini seçin';
    final p = <String>[
      if (!_tekli(g) && (g.enCok ?? 0) > 0) 'en çok ${g.enCok}',
      if (g.ucretsizLimit > 0) '${g.ucretsizLimit} tanesi ücretsiz',
    ];
    return p.isEmpty ? 'isteğe bağlı' : p.join(' · ');
  }

  String get _ozet {
    final v = u.varyantlar.where((x) => x.id == _varyant).firstOrNull;
    final sec = [
      for (final g in u.gruplar)
        for (final s in g.secenekler)
          if (_secim[g.id]!.contains(s.id) && !s.varsayilan) s.ad,
    ];
    final n = _not.text.trim();
    final p = [if (v != null) v.ad, ...sec, if (n.isNotEmpty) '“$n”'];
    final adlar = {for (var i = 0; i < _kisiler.length; i++) ?_etkinAd(i)}.toList();
    final o = p.isEmpty ? 'Standart hazırlanır' : p.join(' · ');
    return adlar.isEmpty ? o : '${adlar.join(', ')} için · $o';
  }

  void _onayla() {
    if (_eksik != null) return;
    final v = u.varyantlar.where((x) => x.id == _varyant).firstOrNull;
    final n = _not.text.trim();
    Navigator.pop(
      context,
      UrunSecimi(
        varyantId: _varyant,
        secenekler: [for (final g in u.gruplar) ..._secim[g.id]!],
        adet: _adet,
        not: n.isEmpty ? null : n,
        birimFiyat: _birim,
        etiket: v != null && u.varyantlar.length > 1 ? '${u.ad} (${v.ad})' : u.ad,
        kisi: _etkinAd(0),
        kisiler: _adet > 1 ? [for (var i = 0; i < _adet; i++) _etkinAd(i)] : null,
      ),
    );
  }

  /* ───────── görünüm: v4.2 (web .ak birebir, 2026-12-16) ─────────
     Tek akış: Boy · zorunlu gruplar · isteğe bağlılar · Özel istek. Her biri yumuşak
     gri bir kart, seçenekler çip. Kaydırmasız: rahat 2 sütun → sıkı 2 → sıkı 3 → en
     sıkı 3 denenir, ilk sığan alınır; kartlar sütunlara en uzun sütun en kısa olacak
     biçimde dağıtılır (ilk kart hep ilk sütunda). Dar ekranda tek sütun + kaydırma. */

  /// v5 (2026-12-17): "Servis · …" (Bardak tipi) grubu sol sütunda büyük kutularla.
  SecenekGrubu? get _bardakGrubu => u.gruplar.where((g) => g.ad.startsWith('Servis · ') && g.secenekler.isNotEmpty).firstOrNull;

  /// Sol sütuna giden kısa gruplar: buz, sıcaklık (2026-12-17, web ile birebir).
  static bool _solGrup(SecenekGrubu g) {
    final a = g.ad.toLowerCase();
    return a.contains('buz') || a.contains('sıcak') || a.contains('ısı') || a.contains('ılık') || a.contains('derece');
  }

  List<SecenekGrubu> get _solGruplar => [
        for (final g in [...u.gruplar.where((g) => g.zorunlu), ...u.gruplar.where((g) => !g.zorunlu)])
          if (g != _bardakGrubu && g.secenekler.isNotEmpty && _solGrup(g)) g,
      ];

  List<SecenekGrubu> get _akisGruplari {
    final b = _bardakGrubu;
    final l = u.gruplar.where((g) => g != b && !_solGrup(g));
    return [...l.where((g) => g.zorunlu), ...l.where((g) => !g.zorunlu)];
  }

  /// Sağ akış öğeleri: grup (SecenekGrubu), 'not'. (Boy ve Bardak tipi sol sütunda.)
  List<Object> get _ogeler => [..._akisGruplari];

  /// K/O/B yoksa Boy "Standart" (tek, seçili) gösterilir; her üründe sol sütun olur
  /// (2026-12-17, işletme isteği, web ile birebir). Yalnız görünüm: menü verisi değişmez.
  bool get _solVar => true;

  static const _yiyecekTurleri = {'tatli', 'pasta', 'kurabiye', 'firin', 'simit', 'sandvic', 'kahvalti', 'salata', 'dondurma', 'atistirmalik', 'yemek', 'diger'};

  /// İçecek mi? Bardak tipi / buz-sıcaklık grubu varsa ya da adı içecek türündeyse.
  /// Değilse (tatlı vb.) "Standart" bardak değil ürüne uygun simgeyle gösterilir (2026-12-17).
  // Isıtma yiyecekte de olur: içecek kararını yalnız bardak tipi / buz grubu ve kategori verir.
  bool get _icecek => _bardakGrubu != null || u.gruplar.any((g) => g.ad.toLowerCase().contains('buz')) || !_yiyecekTurleri.contains(_tur);

  /// Ürün türü: önce kategori (sunucu simgesi, sonra adı), yoksa ürün adı ("Su böreği" su sayılmasın).
  String get _tur {
    final k = widget.kategori;
    if (k != null) {
      if (kategoriSimgeleri.containsKey(k.simge) && k.simge != 'diger') return k.simge;
      final t = kategoriSimgeTahmin(k.ad);
      if (t != 'diger') return t;
    }
    return kategoriSimgeTahmin(u.ad);
  }

  /* ───────── v5 YERLEŞİM (2026-12-17, işletme: "en baştaki gibi: solda Boy, Bardak tipi
     da büyük-orta-küçük tarzı solda; sağda en üstte isim alanı, altında özellikler;
     modern ve simgeli") ─────────
     Geniş: sol sütun (Boy + Bardak tipi, büyük simgeli kutular) | sağ (İsim + özellik kartları).
     Dar (telefon): tek sütun kayar — İsim, Boy, Bardak tipi, özellikler. */
  @override
  Widget build(BuildContext context) {
    final dar = widget.dar;
    final Widget govde;
    if (dar) {
      govde = ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 14), children: [
        _isimAlani(),
        const SizedBox(height: 12),
        ..._solBloklar(dar: true),
        for (final x in _ogeler) ...[_kart(x, _Olcu.rahat), const SizedBox(height: 10)],
        _kart('not', _Olcu.rahat),
      ]);
    } else {
      _alcak = MediaQuery.sizeOf(context).height <= 800;
      final sag = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 10), child: _isimAlani()),
        if (_ogeler.isNotEmpty) Expanded(child: LayoutBuilder(builder: (ctx, k) => _akis(ctx, k, false))),
      ]);
      govde = !_solVar
          ? sag
          : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                // Sol biraz dar, ağırlık sağda (2026-12-17, web .v5 clamp(320px, 33%, 440px)).
                // v6 (2026-12-19, web .v5-sol.v6): beyaz zemin, her grup kendi kartında; Not grupların hemen altında.
                width: (widget.genislik * .33).clamp(320.0, 440.0),
                decoration: BoxDecoration(color: Renk.yuzey, border: Border(right: BorderSide(color: Renk.cizgi))),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16, _alcak ? 10 : 14, 14, _alcak ? 10 : 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    ..._solBloklar(dar: false),
                    _solNot(),
                  ]),
                ),
              ),
              Expanded(child: sag),
            ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _ust(dar),
      Expanded(child: govde),
      _alt(dar),
    ]);
  }

  /// Alçak ekran (≤800 px): sol kutular daha sıkı (web @media max-height: 800px).
  bool _alcak = false;

  Widget _solNot() {
    final dolu = _not.text.trim().isNotEmpty;
    return _v6Kart(
      ikon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
      ad: 'Not',
      sag: _bardakGrubu != null ? 'bardağa ve barista ekranına' : 'barista ekranına',
      dolu: dolu,
      altBosluk: 0,
      child: KlavyeliAlan(
        key: const ValueKey('tz-not'),
        controller: _not,
        maxLength: 160,
        minLines: 2,
        maxLines: 4,
        multiline: true,
        textCapitalization: TextCapitalization.sentences,
        style: TextStyle(fontSize: 14.5, height: 1.35, color: Renk.yazi),
        decoration: InputDecoration(
          counterText: '',
          isDense: true,
          filled: true,
          fillColor: Renk.yuzey,
          hintText: 'Alerji, şekersiz, sıcak olmasın…',
          hintStyle: TextStyle(fontSize: 13.5, color: Renk.soluk),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0x0F0F172A))),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0x0F0F172A))),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.marka, width: 2)),
        ),
      ),
    );
  }

  /// İSİM ALANI: dokununca POS bilgisayarında ekran klavyesi açılır (KlavyeliAlan).
  /// Adet > 1: her bardak için ayrı ad (2026-12-17); boş bırakılan bir öncekinin adını alır.
  Widget _isimAlani() {
    if (_kisiler.length == 1) return _isimSatiri(0, buyuk: true);
    final satirlar = <Widget>[
      for (var i = 0; i < _kisiler.length; i++) _isimSatiri(i, buyuk: false),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.only(left: 2, bottom: 6),
        child: Row(children: [
          Icon(Icons.groups_2_outlined, size: 18, color: Renk.marka),
          const SizedBox(width: 7),
          Text('${_kisiler.length} bardak · her birine ad', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Renk.yazi)),
          const Spacer(),
          Text('boş bırakılan öncekinin adını alır', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Renk.soluk)),
        ]),
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 96),
        child: SingleChildScrollView(
          child: LayoutBuilder(builder: (_, k) {
            // 4 bardağa kadar tek satır: isimler seçenekleri aşağı itmez (2026-12-17).
            final n = math.min(_kisiler.length, 4);
            final w = (k.maxWidth - 8 * (n - 1)) / n;
            return Wrap(spacing: 8, runSpacing: 8, children: [for (final x in satirlar) SizedBox(width: w, child: x)]);
          }),
        ),
      ),
    ]);
  }

  Widget _isimSatiri(int i, {required bool buyuk}) {
    final c = _kisiler[i];
    final dolu = c.text.trim().isNotEmpty;
    final onceki = i > 0 ? _etkinAd(i - 1) : null; // ipucu: "Mehmet (aynı)"
    final h = buyuk ? 52.0 : 44.0;
    final rozet = buyuk ? 40.0 : 32.0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      height: h,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: Renk.yuzey,
        borderRadius: BorderRadius.circular(buyuk ? 16 : 13),
        border: Border.all(color: dolu ? Renk.marka : Renk.cizgi, width: dolu ? 1.6 : 1),
        boxShadow: const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: Row(children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: rozet,
          height: rozet,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: dolu ? Renk.marka : Renk.markaAcik, borderRadius: BorderRadius.circular(buyuk ? 12 : 10)),
          child: buyuk
              ? Icon(Icons.person_outline_rounded, size: 23, color: dolu ? Colors.white : Renk.marka)
              : Text('${i + 1}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: dolu ? Colors.white : Renk.marka)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: KlavyeliAlan(
            key: ValueKey(i == 0 ? 'tz-isim' : 'tz-isim-$i'),
            controller: c,
            maxLength: 40,
            textCapitalization: TextCapitalization.words,
            style: TextStyle(fontSize: buyuk ? 16 : 15, fontWeight: FontWeight.w700, color: Renk.yazi),
            decoration: InputDecoration(
              counterText: '',
              isDense: true,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              hintText: buyuk
                  ? (_bardakGrubu != null ? 'Müşteri adı — bardağa yazılır' : 'Müşteri adı')
                  : onceki != null
                      ? '$onceki (aynı)'
                      : '${i + 1}. bardak',
              hintStyle: TextStyle(fontSize: buyuk ? 15 : 14, fontWeight: FontWeight.w500, color: Renk.soluk),
            ),
          ),
        ),
        if (dolu)
          IconButton(
            tooltip: 'Adı sil',
            visualDensity: VisualDensity.compact,
            onPressed: c.clear,
            icon: Icon(Icons.close_rounded, size: 19, color: Renk.soluk),
          ),
      ]),
    );
  }

  /// Sol sütun v6 (2026-12-19, web aside.v5-sol.v6): sağdaki grup kartlarıyla aynı dil —
  /// her grup kendi kartında (başlık simgesi + sağda ipucu), kompakt dikey kutular;
  /// tek boyda dev düğme yerine sade "Standart · fiyat" satırı.
  List<Widget> _solBloklar({required bool dar}) {
    final b = _bardakGrubu;
    final enBuyuk = u.varyantlar.length;
    final boyIkon = _icecek ? _BoyIkon(boyut: 16, renk: Colors.white) : KategoriSimgesi(_tur, boyut: 17, renk: Colors.white);
    final boyAd = _icecek ? 'Boy' : 'Porsiyon';
    return [
      if (u.varyantlar.length > 1)
        _v6Kart(
          ikon: boyIkon,
          ad: boyAd,
          sag: 'birini seçin',
          dolu: true,
          child: _v6Izgara([
            for (final (i, v) in u.varyantlar.indexed)
              _v6Kutu(
                ValueKey('tz-boy-${v.id}'),
                simge: _icecek ? _boySimge(v.ad, i, enBuyuk) : (on) => KategoriSimgesi(_tur, boyut: 20.0 + 6.0 * (enBuyuk <= 1 ? 1 : i / (enBuyuk - 1)), renk: on ? Colors.white : Renk.marka),
                ad: v.ad,
                alt: para(v.fiyat),
                on: _varyant == v.id,
                bas: () => setState(() => _varyant = v.id),
              ),
          ]),
        )
      else
        _v6Kart(
          ikon: boyIkon,
          ad: boyAd,
          sag: _icecek ? 'tek boy' : 'tek porsiyon',
          dolu: true,
          child: Container(
            key: const ValueKey('tz-boy-standart'),
            height: 48,
            padding: const EdgeInsets.fromLTRB(10, 0, 14, 0),
            decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0x0F0F172A))),
            child: Row(children: [
              SizedBox(
                width: 30,
                child: Center(child: _icecek ? _BoyIkon(boyut: 22, renk: Renk.marka) : KategoriSimgesi(_tur, boyut: 22, renk: Renk.marka)),
              ),
              const SizedBox(width: 9),
              Expanded(child: Text('Standart', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi))),
              Text(para(u.varyantlar.firstOrNull?.fiyat ?? u.kanalFiyati('pickup')),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
          ),
        ),
      if (b != null)
        _v6Kart(
          ikon: const Icon(Icons.local_cafe_outlined, size: 17),
          ad: 'Bardak tipi',
          sag: _secim[b.id]!.isEmpty ? _kural(b) : 'fiyat aynı',
          dolu: _secim[b.id]!.isNotEmpty,
          eksik: _eksik?.id == b.id,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _v6Izgara([
              for (final s in b.secenekler)
                _v6Kutu(
                  ValueKey('tz-sec-${s.id}'),
                  simge: (on) => KategoriSimgesi(_bardakSimgesi(s.ad), boyut: 24, renk: on ? Colors.white : Renk.marka),
                  ad: _bardakAdi(s.ad),
                  alt: s.fiyat > 0 ? '+${para(s.fiyat)}' : _bardakAlt(s.ad),
                  on: _secim[b.id]!.contains(s.id),
                  bas: () => _dokun(b, s),
                ),
            ]),
            // İşletme (2026-12-17): ambalaj stoğu bu seçime göre düşer — kartın içinde, sade satır.
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.inventory_2_outlined, size: 14, color: Renk.uyari)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Stok kontrolünün doğru işlenmesi için lütfen hatalı seçim yapmayınız.',
                      style: TextStyle(fontSize: 12, height: 1.35, fontWeight: FontWeight.w600, color: _eksik?.id == b.id ? Renk.uyari : Renk.soluk)),
                ),
              ]),
            ),
          ]),
        ),
      for (final g in _solGruplar)
        _v6Kart(
          ikon: Icon(_grupIkon(g.ad), size: 17),
          ad: tezgahGrupAdi(g.ad),
          sag: _kural(g),
          dolu: _secim[g.id]!.isNotEmpty,
          eksik: _eksik?.id == g.id,
          child: _v6Izgara([
            for (final s in g.secenekler)
              _v6Kutu(
                ValueKey('tz-sec-${s.id}'),
                simge: (on) => _SecenekIkon(s.ad, grup: g.ad, renk: on ? Colors.white : Renk.marka),
                ad: s.ad,
                alt: s.fiyat > 0 ? '+${para(s.fiyat)}' : null,
                on: _secim[g.id]!.contains(s.id),
                bas: () => _dokun(g, s),
              ),
          ]),
        ),
    ];
  }

  /// v6 grup kartı (web .v6-k): gömük zemin, 18 köşe; eksik zorunlu grupta uyarı çerçevesi.
  Widget _v6Kart({required Widget ikon, required String ad, required String sag, required Widget child, bool dolu = false, bool eksik = false, double altBosluk = 12}) {
    return Padding(
      padding: EdgeInsets.only(bottom: altBosluk),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Renk.ic,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: eksik ? Renk.uyari.withValues(alpha: .4) : Colors.transparent),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: eksik ? Renk.uyari : (dolu ? Renk.marka : Renk.yuzey), borderRadius: BorderRadius.circular(10)),
              child: IconTheme(data: IconThemeData(color: dolu || eksik ? Colors.white : Renk.soluk), child: ikon),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Renk.yazi))),
            const SizedBox(width: 8),
            Text(sag, style: TextStyle(fontSize: 12, fontWeight: eksik ? FontWeight.w800 : FontWeight.w700, color: eksik ? Renk.uyari : Renk.soluk)),
          ]),
          const SizedBox(height: 10),
          child,
        ]),
      ),
    );
  }

  /// Kutular (web .v6-kt): en az 112 px'lik eşit sütunlar, 8 px aralık.
  Widget _v6Izgara(List<Widget> l) => LayoutBuilder(builder: (_, k) {
        final n = math.max(1, ((k.maxWidth + 8) / (112 + 8)).floor());
        final w = (k.maxWidth - 8 * (n - 1)) / n;
        return Wrap(spacing: 8, runSpacing: 8, children: [for (final x in l) SizedBox(width: w, child: x)]);
      });

  /// v6 kutu (web .v6-t): dikey, kompakt (en az 78 px); seçili → marka geçişli.
  Widget _v6Kutu(Key key, {required Widget Function(bool on) simge, required String ad, required String? alt, required bool on, required VoidCallback bas}) {
    final marka2 = Color.lerp(Renk.marka, const Color(0xFF8B5CF6), .22)!;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(14),
        onTap: bas,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          constraints: const BoxConstraints(minHeight: 78),
          padding: const EdgeInsets.fromLTRB(6, 9, 6, 8),
          decoration: BoxDecoration(
            color: on ? null : Renk.yuzey,
            gradient: on ? LinearGradient(colors: [Renk.marka, marka2], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
            borderRadius: BorderRadius.circular(14),
            border: on ? null : Border.all(color: const Color(0x0F0F172A)),
            boxShadow: on
                ? [BoxShadow(color: Renk.marka.withValues(alpha: .5), blurRadius: 18, spreadRadius: -8, offset: const Offset(0, 8))]
                : const [BoxShadow(color: Color(0x120F172A), blurRadius: 2, offset: Offset(0, 1))],
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
            SizedBox(height: 26, child: Center(child: simge(on))),
            const SizedBox(height: 2),
            Text(ad,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, height: 1.15, fontWeight: FontWeight.w800, color: on ? Colors.white : Renk.yazi)),
            if (alt != null) ...[
              const SizedBox(height: 2),
              Text(alt,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, height: 1.2, fontWeight: FontWeight.w700, color: on ? Colors.white.withValues(alpha: .9) : Renk.soluk)),
            ],
          ]),
        ),
      ),
    );
  }

  /// Boy simgesi: çayda Bardak/Fincan kendi simgesi; K/O/B'de boya göre büyüyen bardak.
  Widget Function(bool) _boySimge(String ad, int i, int n) {
    final a = ad.toLowerCase();
    if (a.contains('fincan') || a.contains('bardak') || a.contains('karton')) {
      return (on) => KategoriSimgesi(_bardakSimgesi(ad), boyut: 24, renk: on ? Colors.white : Renk.marka);
    }
    final b = n <= 1 ? 24.0 : 17.0 + 8.0 * i / (n - 1);
    return (on) => _BoyIkon(boyut: b, renk: on ? Colors.white : Renk.marka);
  }

  static String _bardakSimgesi(String ad) {
    final a = ad.toLowerCase();
    if (a.contains('fincan')) return 'fincan';
    if (a.contains('karton')) return 'karton-bardak';
    if (a.contains('plastik')) return 'plastik-bardak';
    if (a.contains('pipet')) return 'pipetli-bardak';
    return 'cam-bardak';
  }

  /// "Karton bardakta" → "Karton bardak", "Fincanda" → "Fincan".
  static String _bardakAdi(String ad) {
    final t = ad.trim();
    final kes = RegExp(r'(da|de|ta|te)$', caseSensitive: false).hasMatch(t) && t.length > 4 ? t.substring(0, t.length - 2) : t;
    return kes.isEmpty ? t : kes[0].toUpperCase() + kes.substring(1);
  }

  /// Kutunun alt satırı: neyin düştüğü (stok) kısaca.
  static String _bardakAlt(String ad) {
    final a = ad.toLowerCase();
    if (a.contains('karton')) return 'bardak + kapak';
    if (a.contains('plastik')) return 'kapak + pipet';
    if (a.contains('pipet')) return 'pipet';
    return 'ambalajsız';
  }

  Widget _akis(BuildContext ctx, BoxConstraints k, bool dar) {
    final ogeler = _ogeler;
    // v5 (2026-12-17, işletme: "3 sütun sıkışık, seçenekler küçülmüş"): en çok 2 sütun, rahat ölçü;
    // sığmazsa önce kart boşlukları daralır (çipler aynı boyda), yine sığmazsa akış kayar.
    final adaylar = dar ? const [(_Olcu.rahat, 1)] : const [(_Olcu.rahat, 2)];
    final temel = DefaultTextStyle.of(ctx).style;
    final olcek = MediaQuery.textScalerOf(ctx);
    const ustBos = 4.0, altBos = 12.0, yanBos = 16.0;
    final yuk = (k.maxHeight.isFinite ? k.maxHeight : 4000) - ustBos - altBos;
    var secilen = adaylar.last.$1;
    var kolonlar = <List<int>>[List.generate(ogeler.length, (i) => i)];
    for (final (o, c) in adaylar) {
      final kolW = (k.maxWidth - yanBos * 2 - o.izgara * (c - 1)) / c;
      final h = [for (final x in ogeler) _kartBoyu(x, o, kolW, temel, olcek) + o.kartArasi];
      final bol = c > 1 ? _akBol(h, c) : [List.generate(ogeler.length, (i) => i)];
      secilen = o;
      kolonlar = bol;
      final enUzun = bol.map((p) => p.fold<double>(0, (t, i) => t + h[i])).reduce(math.max) - o.kartArasi;
      if (enUzun <= yuk + 1) break;
    }
    final o = secilen;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(yanBos, 0, yanBos, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var j = 0; j < kolonlar.length; j++) ...[
          if (j > 0) SizedBox(width: o.izgara),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < kolonlar[j].length; i++) ...[
                if (i > 0) SizedBox(height: o.kartArasi),
                _kart(ogeler[kolonlar[j][i]], o),
              ],
            ]),
          ),
        ],
      ]),
    );
  }

  /// Web akBol: öğeleri c sütuna dağıt, en uzun sütunu en kısa yap. Az öğede tam arama,
  /// çokta büyükten küçüğe açgözlü. Sütun içinde ürün sırası korunur.
  static List<List<int>> _akBol(List<double> h, int c) {
    final n = h.length;
    var enIyi = List.filled(n, 0);
    var enIyiH = double.infinity;
    if (math.pow(c, n - 1) <= 60000) {
      final atama = List.filled(n, 0);
      final top = List.filled(c, 0.0);
      void dene(int i) {
        if (i == n) {
          final m = top.reduce(math.max);
          if (m < enIyiH - .5) {
            enIyiH = m;
            enIyi = [...atama];
          }
          return;
        }
        for (var k = 0; k < c; k++) {
          if (i == 0 && k > 0) break;
          if (top[k] + h[i] >= enIyiH) continue;
          atama[i] = k;
          top[k] += h[i];
          dene(i + 1);
          top[k] -= h[i];
        }
      }

      dene(0);
    } else {
      final top = List.filled(c, 0.0);
      top[0] = h[0];
      final sira = [for (var i = 1; i < n; i++) i]..sort((x, y) => h[y].compareTo(h[x]));
      for (final i in sira) {
        var k = 0;
        for (var j = 1; j < c; j++) {
          if (top[j] < top[k]) k = j;
        }
        enIyi[i] = k;
        top[k] += h[i];
      }
    }
    final kol = List.generate(c, (_) => <int>[]);
    for (var i = 0; i < n; i++) {
      kol[enIyi[i]].add(i);
    }
    return kol.where((p) => p.isNotEmpty).toList();
  }

  double _yaziW(String t, double fs, FontWeight w, TextStyle temel, TextScaler olcek) {
    final tp = TextPainter(text: TextSpan(text: t, style: temel.copyWith(fontSize: fs, fontWeight: w)), textDirection: TextDirection.ltr, textScaler: olcek, maxLines: 1)..layout();
    final g = tp.width;
    tp.dispose();
    return g;
  }

  double _cipW(String ad, int fiyat, bool kutu, _Olcu o, TextStyle temel, TextScaler olcek, {bool hap = false}) {
    var w = o.cipYan * 2 +
        math.max(_yaziW(ad, hap ? o.notYazi : o.yazi, FontWeight.w700, temel, olcek), fiyat > 0 ? _yaziW('+${para(fiyat)}', o.fiyatYazi, FontWeight.w800, temel, olcek) : 0);
    if (kutu) w += 18 + o.cipIc;
    return w + 2;
  }

  /// Satırlara sarma benzetimi → toplam yükseklik.
  static double _sarH(List<double> wler, double genislik, double satirH) {
    if (wler.isEmpty) return 0;
    var satir = 1;
    var x = 0.0;
    for (final w in wler) {
      final ww = math.min(w, genislik);
      if (x > 0 && x + _cipAra + ww > genislik) {
        satir++;
        x = ww;
      } else {
        x += (x > 0 ? _cipAra : 0) + ww;
      }
    }
    return satir * satirH + (satir - 1) * _cipAra;
  }

  static const _cipAra = 7.0;
  static const _cipEnAz = 150.0;
  static int _sutunSayisi(double w, [double enAz = _cipEnAz]) => math.max(1, ((w + _cipAra) / (math.min(enAz, w) + _cipAra)).floor());

  /// Grup düğme genişliği: en uzun seçenek adı sığsın, grup içinde hepsi eşit (web grupDugmeEn).
  double _grupEn(SecenekGrubu g, _Olcu o, TextStyle temel, TextScaler olcek) {
    var en = 0.0;
    for (final s in g.secenekler) {
      en = math.max(en, _yaziW(s.ad, o.yazi, FontWeight.w700, temel, olcek));
    }
    return (en + o.cipYan * 2 + 2 + (_tekli(g) ? 0 : 18 + o.cipIc)).clamp(_cipEnAz, 320.0);
  }

  double _kartBoyu(Object x, _Olcu o, double kolW, TextStyle temel, TextScaler olcek) {
    final ic = kolW - o.kartYan * 2 - 2;
    double govde;
    if (x == 'boy') {
      govde = _sarH([for (final v in u.varyantlar) _cipW(v.ad, v.fiyat, false, o, temel, olcek)], ic, o.cipH);
    } else if (x is SecenekGrubu) {
      final n = _sutunSayisi(ic, _grupEn(x, o, temel, olcek));
      final satir = (x.secenekler.length / n).ceil();
      govde = satir * o.cipH + math.max(0, satir - 1) * _cipAra;
    } else {
      govde = 74; // Not: 2 satırlık yazı alanı
    }
    return o.kartUst + o.baslikH + o.kartIc + govde + o.kartAlt + 2;
  }

  Widget _kart(Object x, _Olcu o) {
    if (x == 'boy') {
      return _bolum(
        o,
        ikon: _BoyIkon(boyut: o.baslikH * .55, renk: Colors.white),
        ad: 'Boy',
        sag: 'birini seçin',
        dolu: true,
        cipler: [
          for (final v in u.varyantlar)
            _cip(o, ValueKey('tz-boy-${v.id}'), v.ad, v.fiyat, arti: false, on: _varyant == v.id, bas: () => setState(() => _varyant = v.id)),
        ],
      );
    }
    if (x is SecenekGrubu) {
      final sec = _secim[x.id]!;
      final tek = _tekli(x);
      return _bolum(
        o,
        cipEnAz: _grupEn(x, o, DefaultTextStyle.of(context).style, MediaQuery.textScalerOf(context)),
        ikon: Icon(_grupIkon(x.ad), size: o.baslikH * .58),
        ad: tezgahGrupAdi(x.ad),
        sag: !tek && sec.isNotEmpty ? '${sec.length}${(x.enCok ?? 0) > 0 ? ' / ${x.enCok}' : ''} seçili' : _kural(x),
        sayac: !tek && sec.isNotEmpty,
        dolu: sec.isNotEmpty,
        eksik: _eksik?.id == x.id,
        cipler: [
          for (final s in x.secenekler)
            _cip(o, ValueKey('tz-sec-${s.id}'), s.ad, s.fiyat, on: sec.contains(s.id), kutu: !tek, bas: () => _dokun(x, s)),
        ],
      );
    }
    // NOT (2026-12-17, işletme: "özel istek yerine NOT; seçmeli değil, yazmalı — önemli bir durum varsa").
    final dolu = _not.text.trim().isNotEmpty;
    return _bolum(
      o,
      ikon: Icon(Icons.edit_note_rounded, size: o.baslikH * .62),
      ad: 'Not',
      sag: _bardakGrubu != null ? 'bardağa ve barista ekranına yazılır' : 'barista ekranına yazılır',
      dolu: dolu,
      cipler: const [],
      alt: KlavyeliAlan(
        key: const ValueKey('tz-not'),
        controller: _not,
        maxLength: 160,
        minLines: 1,
        maxLines: 3,
        multiline: true,
        textCapitalization: TextCapitalization.sentences,
        style: TextStyle(fontSize: 14.5, height: 1.35, color: Renk.yazi),
        decoration: InputDecoration(
          counterText: '',
          isDense: true,
          filled: true,
          fillColor: Renk.yuzey,
          hintText: 'Önemli bir durum varsa yazın (alerji, şekersiz, sıcak olmasın…)',
          hintStyle: TextStyle(fontSize: 14, color: Renk.soluk),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Renk.cizgi)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Renk.cizgi)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Renk.marka, width: 2)),
        ),
      ),
    );
  }

  Widget _bolum(_Olcu o, {required Widget ikon, required String ad, required String sag, required List<Widget> cipler, Widget? alt, bool dolu = false, bool eksik = false, bool sayac = false, double cipEnAz = _cipEnAz}) {
    final ikonZemin = eksik ? Renk.uyari : (dolu ? Renk.marka : Renk.yuzey);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: EdgeInsets.fromLTRB(o.kartYan, o.kartUst, o.kartYan, o.kartAlt),
      decoration: BoxDecoration(
        color: eksik ? Color.alphaBlend(Renk.uyari.withValues(alpha: .06), Renk.ic) : Renk.ic,
        borderRadius: BorderRadius.circular(o.kartR),
        border: Border.all(color: eksik ? Renk.uyari.withValues(alpha: .55) : Colors.transparent),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: o.baslikH,
          child: Row(children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: o.baslikH,
              height: o.baslikH,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ikonZemin,
                borderRadius: BorderRadius.circular(o.baslikH * .32),
                boxShadow: const [BoxShadow(color: Color(0x140F172A), blurRadius: 2, offset: Offset(0, 1))],
              ),
              child: IconTheme(data: IconThemeData(color: dolu || eksik ? Colors.white : Renk.soluk), child: ikon),
            ),
            const SizedBox(width: 9),
            Expanded(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.2, color: Renk.yazi))),
            const SizedBox(width: 8),
            sayac
                ? Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(999)),
                    child: Text(sag, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.marka)),
                  )
                : Text(sag, style: TextStyle(fontSize: 11.5, fontWeight: eksik ? FontWeight.w800 : FontWeight.w700, color: eksik ? Renk.uyari : Renk.soluk)),
          ]),
        ),
        SizedBox(height: o.kartIc),
        // Eşit boy düğmeler (2026-12-17, işletme: "seçeneklerin boyları aynı olsun").
        if (cipler.isNotEmpty)
          LayoutBuilder(builder: (_, k) {
            final n = _sutunSayisi(k.maxWidth, cipEnAz);
            final w = (k.maxWidth - _cipAra * (n - 1)) / n;
            return Wrap(spacing: _cipAra, runSpacing: _cipAra, children: [for (final c in cipler) SizedBox(width: w, child: c)]);
          }),
        if (alt != null) ...[if (cipler.isNotEmpty) const SizedBox(height: _cipAra), alt],
      ]),
    );
  }

  Widget _cip(_Olcu o, Key key, String ad, int fiyat, {required bool on, required VoidCallback bas, bool kutu = false, bool hap = false, bool arti = true}) {
    final h = hap ? o.notH : o.cipH;
    final r = hap ? h / 2 : o.cipR;
    final marka2 = Color.lerp(Renk.marka, const Color(0xFF8B5CF6), .22)!;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(r),
        onTap: bas,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: h,
          padding: EdgeInsets.symmetric(horizontal: o.cipYan),
          decoration: BoxDecoration(
            color: on ? null : Renk.yuzey,
            gradient: on ? LinearGradient(colors: [Renk.marka, marka2], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
            borderRadius: BorderRadius.circular(r),
            border: on ? null : Border.all(color: const Color(0x0F0F172A)),
            boxShadow: on
                ? [BoxShadow(color: Renk.marka.withValues(alpha: .45), blurRadius: 18, spreadRadius: -8, offset: const Offset(0, 8))]
                : const [BoxShadow(color: Color(0x120F172A), blurRadius: 2, offset: Offset(0, 1))],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (kutu) ...[
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: on ? Colors.white : null,
                  borderRadius: BorderRadius.circular(6),
                  border: on ? null : Border.all(color: const Color(0x8C64748B), width: 1.5),
                ),
                child: on ? Icon(Icons.check_rounded, size: 13, color: Renk.marka) : null,
              ),
              SizedBox(width: o.cipIc),
            ],
            // Fiyat adın ALTINDA (2026-12-17, işletme: "yanına yerine altına, daha az yer kaplar").
            Flexible(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: hap ? o.notYazi : o.yazi, height: 1.15, fontWeight: FontWeight.w700, color: on ? Colors.white : Renk.yazi)),
              if (fiyat > 0)
                Text('${arti ? '+' : ''}${para(fiyat)}',
                    style: TextStyle(fontSize: o.fiyatYazi, height: 1.2, fontWeight: FontWeight.w800, color: on ? Colors.white.withValues(alpha: .9) : Renk.basari, fontFeatures: const [FontFeature.tabularFigures()])),
            ])),
          ]),
        ),
      ),
    );
  }

  Widget _ust(bool dar) {
    final gs = dar ? 40.0 : 44.0;
    final gorsel = u.gorsel;
    final yedek = Container(color: Renk.ic, child: Icon(Icons.local_cafe_outlined, size: 26, color: Renk.soluk));
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.alphaBlend(Renk.marka.withValues(alpha: .07), Renk.yuzey), Renk.yuzey],
        ),
      ),
      child: Row(children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            boxShadow: const [BoxShadow(color: Color(0x590F172A), blurRadius: 16, spreadRadius: -8, offset: Offset(0, 6))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(width: gs, height: gs, child: gorsel == null ? yedek : UrunGorseli(gorsel, yedek: yedek, onbellekGenislik: 160)),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(u.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: dar ? 17 : 18, fontWeight: FontWeight.w800, letterSpacing: -.2, color: Renk.yazi)),
            const SizedBox(height: 1),
            Text(_ozet, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.marka)),
          ]),
        ),
        const SizedBox(width: 8),
        _kutuDugme(Icons.close_rounded, 'Kapat', () => Navigator.pop(context), boyut: 40, zemin: Renk.ic, kenarsiz: true, r: 12),
      ]),
    );
  }

  Widget _kutuDugme(IconData ikon, String ipucu, VoidCallback? bas, {double boyut = 50, Color? zemin, bool kenarsiz = false, double r = 12}) => Tooltip(
        message: ipucu,
        child: Material(
          color: zemin ?? Renk.yuzey,
          elevation: kenarsiz && zemin == null ? 1 : 0,
          shadowColor: const Color(0x330F172A),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r), side: kenarsiz ? BorderSide.none : BorderSide(color: Renk.cizgi)),
          child: InkWell(
            borderRadius: BorderRadius.circular(r),
            onTap: bas,
            child: SizedBox(width: boyut, height: boyut, child: Icon(ikon, size: 22, color: Renk.yazi)),
          ),
        ),
      );

  Widget _alt(bool dar) {
    final eksik = _eksik;
    final marka2 = Color.lerp(Renk.marka, const Color(0xFF8B5CF6), .25)!;
    return Container(
      padding: EdgeInsets.fromLTRB(18, 12, 18, dar ? 10 : 14),
      decoration: BoxDecoration(
        color: Renk.yuzey,
        boxShadow: const [BoxShadow(color: Color(0x590F172A), blurRadius: 24, spreadRadius: -18, offset: Offset(0, -10))],
      ),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(16)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            _kutuDugme(Icons.remove_rounded, 'Azalt', () => _adetAyarla(math.max(1, _adet - 1)), boyut: 46, kenarsiz: true),
            SizedBox(width: 44, child: Text('$_adet', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Renk.yazi))),
            _kutuDugme(Icons.add_rounded, 'Artır', () => _adetAyarla(math.min(30, _adet + 1)), boyut: 46, kenarsiz: true),
          ]),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 54,
            decoration: BoxDecoration(
              color: eksik != null ? const Color(0xFF94A3B8) : null,
              gradient: eksik != null ? null : LinearGradient(colors: [Renk.marka, marka2], begin: Alignment.topLeft, end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(16),
              boxShadow: eksik != null ? null : [BoxShadow(color: Renk.marka.withValues(alpha: .5), blurRadius: 24, spreadRadius: -12, offset: const Offset(0, 12))],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const ValueKey('tz-secim-ekle'),
                borderRadius: BorderRadius.circular(16),
                onTap: eksik != null ? null : _onayla,
                child: Center(
                  child: eksik != null
                      ? Text('${tezgahGrupAdi(eksik.ad)} seçin', style: TextStyle(fontSize: dar ? 16 : 18, fontWeight: FontWeight.w800, color: Colors.white))
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          // Dar telefonda (fiyat geniş) taşmasın: gerekirse orantılı küçülür.
                          child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.add_rounded, size: 22, color: Colors.white),
                          const SizedBox(width: 8),
                          Text(widget.duzenle ? 'Güncelle' : 'Sepete ekle', style: TextStyle(fontSize: dar ? 16 : 18, fontWeight: FontWeight.w800, letterSpacing: -.2, color: Colors.white)),
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(9)),
                            child: Text(para(_birim * _adet), style: TextStyle(fontSize: dar ? 16 : 18, fontWeight: FontWeight.w800, color: Colors.white)),
                          ),
                        ])),
                        ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Seçenek penceresi ölçü kademeleri (web .ak / .ak.sik / .ak.sik.dar).
class _Olcu {
  const _Olcu({
    required this.cipH,
    required this.cipYan,
    required this.cipIc,
    required this.cipR,
    required this.yazi,
    required this.fiyatYazi,
    required this.notH,
    required this.notYazi,
    required this.kartUst,
    required this.kartAlt,
    required this.kartYan,
    required this.kartIc,
    required this.kartR,
    required this.kartArasi,
    required this.izgara,
    required this.baslikH,
  });
  final double cipH, cipYan, cipIc, cipR, yazi, fiyatYazi, notH, notYazi;
  final double kartUst, kartAlt, kartYan, kartIc, kartR, kartArasi, izgara, baslikH;

  static const rahat = _Olcu(cipH: 50, cipYan: 13, cipIc: 7, cipR: 13, yazi: 14, fiyatYazi: 12, notH: 38, notYazi: 13, kartUst: 12, kartAlt: 14, kartYan: 14, kartIc: 10, kartR: 18, kartArasi: 12, izgara: 12, baslikH: 32);
}

IconData _grupIkon(String ad) {
  if (ad.startsWith('Servis · ')) return Icons.local_cafe_outlined; // Bardak tipi
  final a = ad.toLowerCase();
  if (a.contains('süt')) return Icons.local_drink_outlined;
  if (a.contains('shot') || a.contains('espresso')) return Icons.coffee_outlined;
  if (a.contains('şurup')) return Icons.liquor_outlined;
  if (a.contains('sos') || a.contains('krema')) return Icons.water_drop_outlined;
  if (a.contains('buz')) return Icons.ac_unit_rounded;
  if (a.contains('şeker')) return Icons.view_in_ar_outlined;
  if (a.contains('ısıt') || a.contains('sıcak')) return Icons.local_fire_department_outlined;
  return Icons.star_outline_rounded;
}

/// Web IK.boy: kapaklı bardak (M6 7h12l-1.4 13a2 2 0 0 1-2 1.8H9.4a2 2 0 0 1-2-1.8Z + M5 4h14v3H5z).
class _BoyIkon extends StatelessWidget {
  const _BoyIkon({required this.boyut, required this.renk});
  final double boyut;
  final Color renk;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(boyut), painter: _BardakCizer(renk));
}

class _BardakCizer extends CustomPainter {
  _BardakCizer(this.renk);
  final Color renk;

  @override
  void paint(Canvas c, Size s) {
    final k = s.width / 24;
    final p = Paint()
      ..color = renk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * k
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final govde = Path()
      ..moveTo(6 * k, 7 * k)
      ..lineTo(18 * k, 7 * k)
      ..lineTo(16.6 * k, 20 * k)
      ..quadraticBezierTo(16.4 * k, 21.8 * k, 14.6 * k, 21.8 * k)
      ..lineTo(9.4 * k, 21.8 * k)
      ..quadraticBezierTo(7.6 * k, 21.8 * k, 7.4 * k, 20 * k)
      ..close();
    c.drawPath(govde, p);
    c.drawRect(Rect.fromLTWH(5 * k, 4 * k, 14 * k, 3 * k), p);
  }

  @override
  bool shouldRepaint(_BardakCizer o) => o.renk != renk;
}

/// Buz / sıcaklık seçeneği simgesi (web secenekSimgesi birebir): Normal buz iki küp,
/// Az buz tek küp, Ekstra buz üç küp, Buzsuz üstü çizili küp; sıcaklıkta alev/termometre.
class _SecenekIkon extends StatelessWidget {
  const _SecenekIkon(this.ad, {this.grup = '', required this.renk});
  final String ad, grup;
  final Color renk;

  @override
  Widget build(BuildContext context) {
    final a = ad.toLowerCase();
    final List<Rect> kupler;
    var cizgi = false;
    if (a.contains('buzsuz') || a.contains('buz yok')) {
      kupler = const [Rect.fromLTWH(6, 6, 12, 12)];
      cizgi = true;
    } else if (a.contains('buz') && (a.contains('ekstra') || a.contains('bol') || a.contains('çok'))) {
      kupler = const [Rect.fromLTWH(3, 11, 9, 9), Rect.fromLTWH(12, 11, 9, 9), Rect.fromLTWH(7.5, 2, 9, 9)];
    } else if (a.contains('buz') && a.contains('az')) {
      kupler = const [Rect.fromLTWH(7, 8, 10, 10)];
    } else if (a.contains('buz') || grup.toLowerCase().contains('buz')) {
      kupler = const [Rect.fromLTWH(3, 8, 9, 9), Rect.fromLTWH(12, 8, 9, 9)];
    } else {
      final IconData i = a.contains('ılık')
          ? Icons.thermostat_rounded
          : a.contains('sıcak')
              ? Icons.local_fire_department_outlined
              : a.contains('soğuk')
                  ? Icons.ac_unit_rounded
                  : Icons.local_fire_department_outlined; // "Normal" sıcaklık
      return Icon(i, size: 28, color: renk);
    }
    return CustomPaint(size: const Size(30, 30), painter: _KupBoyaci(kupler, cizgi, renk));
  }
}

class _KupBoyaci extends CustomPainter {
  _KupBoyaci(this.kupler, this.cizgi, this.renk);
  final List<Rect> kupler;
  final bool cizgi;
  final Color renk;

  @override
  void paint(Canvas c, Size s) {
    final k = s.width / 24;
    final p = Paint()
      ..color = renk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6 * k
      ..strokeCap = StrokeCap.round;
    for (final r in kupler) {
      final rr = Rect.fromLTWH(r.left * k, r.top * k, r.width * k, r.height * k);
      c.drawRRect(RRect.fromRectAndRadius(rr, Radius.circular(1.6 * k)), p);
      c.drawLine(Offset(rr.left + rr.width * .3, rr.top + rr.height * .3), Offset(rr.left + rr.width * .55, rr.top + rr.height * .55), p);
    }
    if (cizgi) c.drawLine(Offset(3 * k, 3 * k), Offset(21 * k, 21 * k), p);
  }

  @override
  bool shouldRepaint(_KupBoyaci o) => o.renk != renk || o.cizgi != cizgi || o.kupler != kupler;
}
