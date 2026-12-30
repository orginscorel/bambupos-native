// TEZGÂH SEÇİM PENCERESİ — web Panel/Tezgah/Index.vue "secim" (tzp).
//
// v5 (2026-12-17): solda Boy + Bardak tipi büyük simgeli kutular, sağda en üstte
// isim alanı (ekran klavyeli) ve özellik kartları.
//
// v4.2 (2026-12-16, Cofil "ekstralar karışık / aşağı kaydırma"): başlıkta görsel + ad +
// seçim özeti; gövde tek akış kartlar (Boy, gruplar, Özel istek) çip seçimli,
// kaydırmasız sütun yerleşimi; altta adet − n + ve "Sepete ekle ₺…".
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../app/hareket.dart';

import '../app/tema.dart';
import '../core/bicim.dart';
import '../core/cizim_modu.dart';
import '../core/kategori_simgeleri.dart';
import '../core/modeller.dart';
import 'ekran_klavyesi.dart' show EkranKlavyesi, KlavyeliAlan, KlavyePayi;
import 'alerjen.dart';
import 'capraz_satis.dart';
import 'hazir_not_cipleri.dart';
import 'urun_gorseli.dart';
import 'urun_secimi.dart' show UrunSecimi;
import '../app/dokun.dart';

/// Seçim penceresinin (gövde) build sayısı — test: ekran klavyesi tuşunda artmamalı.
@visibleForTesting
int tezgahSecimBuildSayaci = 0;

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
  List<Urun> capraz = const [],
  ValueNotifier<Set<int>>? caprazSecili,
  bool Function(Urun)? caprazHizli,
  bool caprazMusteri = false,
  String Function(String)? adres,
}) {
  return showGeneralDialog<UrunSecimi>(
    context: context,
    barrierDismissible: true,
    barrierLabel: urun.ad,
    barrierColor: const Color(0x8C0F172A),
    transitionDuration: Hareket.sure(const Duration(milliseconds: 140)),
    pageBuilder: (ctx, _, _) {
      final g = MediaQuery.sizeOf(ctx);
      final dar = g.width < 860;
      // Web .tzp-k.sc-p ile aynı (2026-12-17): küçük/alçak ekranda pencere ekranı kaplar.
      final kucuk = g.width <= 1280 || g.height <= 860;
      final pay = kucuk ? 8.0 : 16.0;
      final pw = math.min(1360.0, g.width - pay * 2);
      final ph = math.min(940.0, g.height - pay * 2);
      final icerik = _TezgahSecim(urun: urun, varyantId: varyantId, secili: secili, adet: adet, not: not, kisi: kisi, duzenle: duzenle, dar: dar, genislik: pw, kategori: kategori, capraz: duzenle ? const [] : capraz, caprazSecili: caprazSecili, caprazHizli: caprazHizli, caprazMusteri: caprazMusteri, adres: adres);
      final kutu = Material(
        color: Renk.yuzey,
        borderRadius: dar ? null : BorderRadius.circular(26),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(top: dar, bottom: dar, child: icerik),
      );
      // EKRAN KLAVYESİ: dar ekranda (tam ekran sayfa) içerik klavyenin üstüne daralır.
      if (dar) return KlavyePayi(dolgu: true, child: kutu);
      // v2 (2026-12-22, Cofil "klavye açılınca aşağıyı öldürüyor, modal küçülüyor"): geniş
      // ekranda pencere BOYU KORUNUR; pencere yalnız odaktaki alan görünecek kadar yukarı
      // kayar, "Sepete ekle" şeridi klavyenin hemen üstünde kalır (TezgahKlavyeKaymasi).
      // Ağaç klavye açık/kapalı aynı (odak kaybolmaz); kayma yalnız Transform — yeniden
      // yerleşim / ölçüm yok.
      return TezgahKlavyeKaymasi(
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
                    // Zayıf Windows'ta (yazılımla çizim) 90 px bulanıklık her karede pahalı: küçülür.
                    boxShadow: CizimModu.zayif
                        ? const [BoxShadow(color: Color(0x660F172A), blurRadius: 28, spreadRadius: -10, offset: Offset(0, 16))]
                        : const [BoxShadow(color: Color(0x8C0F172A), blurRadius: 90, spreadRadius: -30, offset: Offset(0, 40))],
                  ),
                  // İçerik ayrı katman: seçim/yazı boyaması büyük gölgeyi yeniden çizdirmez.
                  child: RepaintBoundary(child: kutu),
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
  const _TezgahSecim({required this.urun, this.varyantId, this.secili, required this.adet, this.not, this.kisi, required this.duzenle, required this.dar, this.genislik = 940, this.kategori, this.capraz = const [], this.caprazSecili, this.caprazHizli, this.caprazMusteri = false, this.adres});
  /// Çapraz satış önerileri (web .cs-pen): SEÇ / BIRAK. Seçilenler [caprazSecili]'de; tezgâh
  /// "Sepete ekle"den sonra ana ürünün ardından ekler (seçeneklinin penceresi sonra açılır).
  final List<Urun> capraz;
  final ValueNotifier<Set<int>>? caprazSecili;
  final bool Function(Urun)? caprazHizli;
  final bool caprazMusteri;
  final String Function(String)? adres;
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

  /// HIZ (2026-12-22, 1.2.183): yazı denetleyicileri pencereyi setState ile YENİDEN KURMAZ —
  /// her ekran klavyesi tuşu eskiden tüm pencereyi (akış ölçümü dahil) baştan çiziyordu.
  /// Yazıya bağlı küçük parçalar (başlık özeti, Not kartı, isim satırı) [ListenableBuilder] ile.
  TextEditingController _yeniKisi(String t) => TextEditingController(text: t);

  /// Başlık özetinin bağlı olduğu yazılar (Not + isimler).
  Listenable get _metinler => Listenable.merge([_not, ..._kisiler]);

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
    // Düzenlemede ya da adetle açılışta isim alanları adetle eşit.
    while (_kisiler.length < _adet) {
      _kisiler.add(_yeniKisi(''));
    }
  }

  @override
  void dispose() {
    _not.dispose();
    _nabizZ?.cancel();
    _secimN.dispose();
    for (final n in _grupN.values) {
      n.dispose();
    }
    for (final k in _kisiler) {
      k.dispose();
    }
    super.dispose();
  }

  bool _tekli(SecenekGrubu g) => g.tekli || g.enCok == 1;

  /* HIZ (2026-12-23, Cofil zayıf Windows): seçim değişince pencere setState ile YENİDEN
     KURULMAZ — yalnız ilgili grup kartı (+ eksik ipucu değişen grup) ve özet/toplam.
     Gruplar [_grupDinle] ile kendi bildiricisini dinler; [_secimN] başlık özeti + alt şerit. */
  final _secimN = ValueNotifier<int>(0);
  final _grupN = <int, ValueNotifier<int>>{};
  static const _boyId = -1;
  ValueNotifier<int> _grupBildirici(int id) => _grupN.putIfAbsent(id, () => ValueNotifier<int>(0));

  void _degisti(Iterable<int> gruplar) {
    for (final id in gruplar) {
      _grupN[id]?.value++;
    }
    _secimN.value++;
  }

  /// Grup kartı yalnız kendi seçimi değişince yeniden kurulur; boyaması da ayrı katmanda.
  Widget _grupDinle(int id, Widget Function() kur) => ListenableBuilder(
        listenable: _grupBildirici(id),
        builder: (_, _) => RepaintBoundary(child: kur()),
      );

  /// Basışta uygulanan seçim: geri alma kapatması döner (parmak kaydırmaya geçerse).
  VoidCallback _anlik(VoidCallback degis) {
    final eski = {for (final e in _secim.entries) e.key: [...e.value]};
    final v = _varyant;
    degis();
    return () {
      if (!mounted) return;
      _secim
        ..clear()
        ..addAll(eski);
      _varyant = v;
      _degisti([..._grupN.keys]);
    };
  }

  void _varyantSec(int id) {
    if (_varyant == id) return;
    _varyant = id;
    _degisti(const [_boyId]);
  }

  void _dokun(SecenekGrubu g, Secenek s) {
    final eskiEksik = _eksik?.id;
    bool uygula() {
      final l = _secim[g.id]!;
      if (l.contains(s.id)) {
        if (_tekli(g) && g.zorunlu) return false;
        l.remove(s.id);
        return true;
      }
      if (_tekli(g)) {
        _secim[g.id] = [s.id];
        return true;
      }
      if (g.enCok != null && g.enCok! > 0 && l.length >= g.enCok!) return false;
      l.add(s.id);
      return true;
    }

    if (!uygula()) return;
    _degisti({g.id, ?eskiEksik, ?_eksik?.id});
  }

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

  /// SERVİS: Burada / Take Away (2026-12-19, web 0.38.0). Seçenekleri yalnız Burada + Take Away
  /// olan grup "Bardak tipi" yerine "Servis" olarak en üstte; ikon yoksa ada bakılır.
  /// Geçiş yapılmamış işletmede eski "Servis · …" (Bardak tipi) aynen kalır.
  /// v9 (2026-12-19, web 0.38.2): servis grubu yalnız seçenek ikonuyla tanınır — tüm
  /// seçeneklerin ikonu burada / paket / kurye olmalı (ada bakılmaz; ikon yoksa eski davranış).
  static bool _taSecenek(Secenek s) => s.ikon == 'paket' || s.ikon == 'burada' || s.ikon == 'kurye';
  SecenekGrubu? get _servisGrubu => u.gruplar.where((g) => g.secenekler.isNotEmpty && g.secenekler.every(_taSecenek)).firstOrNull;

  /// Eksik zorunlu grup (v9): kırmızı yok; ana düğmeye basınca kart iki kez marka nabzı atar
  /// ve görünür alana kaydırılır.
  final _grupAnahtar = <int, GlobalKey>{};
  GlobalKey _anahtar(int id) => _grupAnahtar.putIfAbsent(id, GlobalKey.new);
  int? _nabizId;
  int _nabizSayac = 0;
  Timer? _nabizZ;

  void _eksikGoster() {
    final g = _eksik;
    if (g == null) return;
    _nabizZ?.cancel();
    setState(() {
      _nabizId = g.id;
      _nabizSayac++;
    });
    _nabizZ = Timer(const Duration(milliseconds: 1300), () {
      if (mounted) setState(() => _nabizId = null);
    });
    final c = _grupAnahtar[g.id]?.currentContext;
    // "nearest": önce altta kalıyorsa alta, sonra üstte kalıyorsa üste hizalar; görünürse kımıldamaz.
    if (c != null) {
      Scrollable.ensureVisible(c, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      Scrollable.ensureVisible(c, duration: Hareket.sure(const Duration(milliseconds: 280)), curve: Curves.easeOutCubic, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    }
  }

  /// Grup kartını anahtarla sarar; nabızdayken marka çerçeve + 0,65 sn × 2 halka.
  Widget _nabizli(int id, double r, Widget child) {
    final Widget ic = _nabizId != id
        ? child
        : TweenAnimationBuilder<double>(
            key: ValueKey('nabiz-$_nabizSayac'),
            tween: Tween(begin: 0, end: 2),
            duration: Hareket.sure(const Duration(milliseconds: 1300)),
            builder: (_, t, c) {
              final f = t >= 2 ? 1.0 : t % 1;
              final a = f < .7 ? .45 * (1 - f / .7) : 0.0;
              // Halka kartın arkasında (yalnız 8 px dışarı taşan kısmı görünür); çerçeve önde.
              return DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(r),
                  boxShadow: [BoxShadow(color: Renk.marka.withValues(alpha: a), spreadRadius: 8 * math.min(1, f / .7))],
                ),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(r), border: Border.all(color: Renk.marka.withValues(alpha: .55))),
                  child: c,
                ),
              );
            },
            child: child,
          );
    return KeyedSubtree(key: _anahtar(id), child: ic);
  }
  SecenekGrubu? get _kartGrubu => _servisGrubu ?? _bardakGrubu;
  String _grupAdi(SecenekGrubu g) => g == _servisGrubu ? 'Servis' : tezgahGrupAdi(g.ad);

  /// Sol sütuna giden kısa gruplar: buz, sıcaklık (2026-12-17, web ile birebir).
  static bool _solGrup(SecenekGrubu g) {
    final a = g.ad.toLowerCase();
    // 2026-12-21 (web birebir): seçeneklerinde buz geçen grup (Standart bardak / Buzlu bardak) da solda.
    return a.contains('buz') || a.contains('sıcak') || a.contains('ısı') || a.contains('ılık') || a.contains('derece') ||
        g.secenekler.any((s) => s.ad.toLowerCase().contains('buz'));
  }

  List<SecenekGrubu> get _solGruplar => [
        for (final g in [...u.gruplar.where((g) => g.zorunlu), ...u.gruplar.where((g) => !g.zorunlu)])
          if (g != _kartGrubu && g.secenekler.isNotEmpty && _solGrup(g)) g,
      ];

  List<SecenekGrubu> get _akisGruplari {
    final b = _kartGrubu;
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
    tezgahSecimBuildSayaci++;
    final dar = widget.dar;
    final Widget govde;
    if (dar) {
      govde = ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 14), children: [
        _isimAlani(),
        const SizedBox(height: 24), // isim alanı ile gruplar arası ek boşluk (2026-12-19)
        ..._solBloklar(dar: true),
        for (final x in _ogeler) ...[_kart(x, _Olcu.rahat), const SizedBox(height: 10)],
        _solNot(),
      ]);
    } else {
      _alcak = MediaQuery.sizeOf(context).height <= 800;
      final sag = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 22), child: _isimAlani()),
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
                  padding: EdgeInsets.all(_alcak ? 10 : 14),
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
      if (widget.capraz.isNotEmpty && widget.caprazSecili != null) _caprazBolum(),
      _alt(dar),
    ]);
  }

  /* ÇAPRAZ SATIŞ (2026-12-20, web .cs-pen birebir): önerilen ürünler SEÇ / BIRAK (en çok 1);
     seçilenler "Sepete ekle" ile ana ürünün ardından eklenir. */
  Widget _caprazBolum() => Container(
        key: const ValueKey('tz-capraz'),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
        decoration: BoxDecoration(color: Renk.ic, border: Border(top: BorderSide(color: Renk.cizgi))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            const Expanded(child: CaprazBaslik(baslik: 'Çapraz satış önerileri', aciklama: 'seçilenler ürünle birlikte eklenir')),
            if (widget.caprazMusteri && MediaQuery.sizeOf(context).width >= 1100) ...[
              Icon(Icons.desktop_windows_outlined, size: 13, color: Renk.soluk),
              const SizedBox(width: 4),
              Text('müşteri ekranında', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Renk.soluk)),
            ],
          ]),
          const SizedBox(height: 8),
          ValueListenableBuilder<Set<int>>(
            valueListenable: widget.caprazSecili!,
            builder: (_, sec, _) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final o in widget.capraz) ...[
                  CaprazKarti(
                    key: ValueKey('tz-capraz-${o.id}'),
                    urun: o,
                    secili: sec.contains(o.id),
                    teklif: caprazTeklif(u, o),
                    ek: sec.contains(o.id) && !(widget.caprazHizli?.call(o) ?? true) ? 'seçenek sonra' : null,
                    adres: widget.adres,
                    bas: () {
                      final n = widget.caprazSecili!;
                      n.value = sec.contains(o.id) ? ({...n.value}..remove(o.id)) : {...n.value, o.id};
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ]),
            ),
          ),
        ]),
      );

  /// Alçak ekran (≤800 px): sol kutular daha sıkı (web @media max-height: 800px).
  bool _alcak = false;

  /// Not (v9, web .v7-not): yalnız uzayan yazı alanı (160 karakter); 120'yi geçince n/160.
  Widget _solNot() => ListenableBuilder(
        listenable: _not,
        child: _solNotAlani(),
        builder: (_, alan) {
          final n = _not.text.length;
          return _v7Kart(
            ikon: (r) => Icon(Icons.chat_bubble_outline_rounded, size: 15, color: r),
            ad: 'Not',
            sag: n > 120 ? '$n/160' : null,
            dolu: _not.text.trim().isNotEmpty,
            altBosluk: 0,
            child: alan,
          );
        },
      );

  Widget _solNotAlani() {
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
       KlavyeliAlan(
        key: const ValueKey('tz-not'),
        controller: _not,
        maxLength: 160,
        minLines: 1,
        maxLines: 4,
        multiline: true,
        textCapitalization: TextCapitalization.sentences,
        style: TextStyle(fontSize: 14, height: 1.35, color: Renk.yazi),
        decoration: InputDecoration(
          counterText: '',
          isDense: true,
          filled: true,
          fillColor: Renk.yuzey,
          hintText: _kartGrubu != null ? 'Not yazın — bardağa ve barista ekranına' : 'Not yazın — barista ekranına',
          hintStyle: TextStyle(fontSize: 13.5, color: Renk.soluk),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: const BorderSide(color: Color(0x120F172A))),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: const BorderSide(color: Color(0x120F172A))),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: BorderSide(color: Renk.marka, width: 2)),
        ),
       ),
       // Hazır notlar (2026-12-20): işletme tanımladıysa çip; yoksa hiçbir şey.
       HazirNotCipleri(controller: _not, kapsam: 'urun', enCok: 160, ust: 6),
      ]);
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

  /// HIZ (2026-12-23): her tuşta yalnız çerçeve/rozet/sil düğmesi yeniden kurulur; yazı
  /// alanı (TextField ağacı) önceki bardakların adı (ipucu) değişmedikçe aynı kalır.
  Widget _isimSatiri(int i, {required bool buyuk}) {
    Widget kur() => RepaintBoundary(
          child: ListenableBuilder(
            listenable: _kisiler[i],
            child: _isimYazisi(i, buyuk: buyuk),
            builder: (_, alan) => _isimSatiriIc(i, alan!, buyuk: buyuk),
          ),
        );
    if (i == 0) return kur();
    return ListenableBuilder(listenable: Listenable.merge(_kisiler.take(i).toList()), builder: (_, _) => kur());
  }

  Widget _isimYazisi(int i, {required bool buyuk}) {
    final onceki = i > 0 ? _etkinAd(i - 1) : null; // ipucu: "Mehmet (aynı)"
    return KlavyeliAlan(
            key: ValueKey(i == 0 ? 'tz-isim' : 'tz-isim-$i'),
            controller: _kisiler[i],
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
          );
  }

  Widget _isimSatiriIc(int i, Widget alan, {required bool buyuk}) {
    final c = _kisiler[i];
    final dolu = c.text.trim().isNotEmpty;
    final h = buyuk ? 52.0 : 44.0;
    final rozet = buyuk ? 40.0 : 32.0;
    return Container(
      height: h,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: Renk.yuzey,
        borderRadius: BorderRadius.circular(buyuk ? 16 : 13),
        border: Border.all(color: dolu ? Renk.marka : Renk.cizgi, width: dolu ? 1.6 : 1),
        boxShadow: const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: Row(children: [
        Container(
          width: rozet,
          height: rozet,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: dolu ? Renk.marka : Renk.markaAcik, borderRadius: BorderRadius.circular(buyuk ? 12 : 10)),
          child: buyuk
              ? Icon(Icons.person_outline_rounded, size: 23, color: dolu ? Colors.white : Renk.marka)
              : Text('${i + 1}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: dolu ? Colors.white : Renk.marka)),
        ),
        const SizedBox(width: 10),
        Expanded(child: alan),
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

  /// Sol sütun v7 (2026-12-19, web aside.v5-sol.v7): Servis (Burada / Take Away) en üstte iki
  /// yan yana düğme; Boy tek boyda başlık satırında "Standart · fiyat", çok boyda kompakt
  /// düğme dizisi; Buz/sıcaklık ikonlu dizi (kısa adlar); Not çipleri.
  List<Widget> _solBloklar({required bool dar}) {
    final sg = _servisGrubu;
    final b = sg == null ? _bardakGrubu : null;
    final enBuyuk = u.varyantlar.length;
    Widget boyIkon(Color r) => _icecek ? _BoyIkon(boyut: 15, renk: r) : KategoriSimgesi(_tur, boyut: 16, renk: r);
    final boyAd = _icecek ? 'Boy' : 'Porsiyon';
    return [
      if (sg != null)
        _grupDinle(sg.id, () => _v7Kart(
          grupId: sg.id,
          ikon: (r) => _TaSimge('burada', boyut: 16, renk: r),
          ad: 'Servis',
          sag: _secim[sg.id]!.isEmpty ? 'seçin' : null,
          dolu: _secim[sg.id]!.isNotEmpty,
          eksik: _eksik?.id == sg.id,
          child: LayoutBuilder(builder: (_, k) {
            final uc = sg.secenekler.length >= 3;
            final ara = uc ? 8.0 : 10.0;
            final n = uc ? 3 : 2;
            final w = (k.maxWidth - ara * (n - 1)) / n;
            // Dar kapta (web @container) üçlü karolar küçülür, yan yana kalır.
            final (h, ik, yz) = !uc
                ? (dar ? 92.0 : 96.0, 38.0, 17.5)
                : k.maxWidth < 260
                    ? (76.0, 28.0, 13.5)
                    : k.maxWidth < 330
                        ? (84.0, 32.0, 15.0)
                        : (dar ? 92.0 : 96.0, 38.0, 16.5);
            return Wrap(spacing: ara, runSpacing: ara, children: [
              for (final o in sg.secenekler)
                SizedBox(
                  width: w,
                  child: _ServisKaro(
                    key: ValueKey('tz-sec-${o.id}'),
                    ad: o.ad,
                    fiyat: o.fiyat > 0 ? '+${para(o.fiyat)}' : null,
                    ipucu: _svBaslik(o),
                    simge: _svIkon(o, sg),
                    on: _secim[sg.id]!.contains(o.id),
                    yukseklik: h,
                    ikonBoy: ik,
                    yazi: yz,
                    kucuk: uc && k.maxWidth < 330,
                    bas: () => _anlik(() => _dokun(sg, o)),
                  ),
                ),
            ]);
          }),
        )),
      if (u.varyantlar.length > 1)
        _grupDinle(_boyId, () => _v7Kart(
          ikon: boyIkon,
          ad: boyAd,
          sag: 'birini seçin',
          dolu: true,
          child: _v7Dizi([
            for (final (i, v) in u.varyantlar.indexed)
              _v7Dugme(
                ValueKey('tz-boy-${v.id}'),
                dik: true,
                simge: _icecek ? _boySimge(v.ad, i, enBuyuk) : (on) => KategoriSimgesi(_tur, boyut: 16.0 + 5.0 * (enBuyuk <= 1 ? 1 : i / (enBuyuk - 1)), renk: on ? Colors.white : Renk.marka),
                ad: v.ad,
                alt: para(v.fiyat),
                on: _varyant == v.id,
                bas: () => _varyantSec(v.id),
              ),
          ]),
        ))
      else
        _v7Kart(
          ikon: boyIkon,
          ad: boyAd,
          sagW: Row(key: const ValueKey('tz-boy-standart'), mainAxisSize: MainAxisSize.min, children: [
            Text('Standart', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.soluk)),
            Text(' · ', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.soluk)),
            Text(para(u.varyantlar.firstOrNull?.fiyat ?? u.kanalFiyati('pickup')),
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
          dolu: true,
        ),
      if (b != null)
        _grupDinle(b.id, () => _v7Kart(
          grupId: b.id,
          ikon: (r) => Icon(Icons.local_cafe_outlined, size: 15, color: r),
          ad: 'Bardak tipi',
          sag: _secim[b.id]!.isEmpty ? _kural(b) : 'fiyat aynı',
          dolu: _secim[b.id]!.isNotEmpty,
          eksik: _eksik?.id == b.id,
          child: _v7Dizi([
            for (final s in b.secenekler)
              _v7Dugme(
                ValueKey('tz-sec-${s.id}'),
                dik: true,
                simge: (on) => KategoriSimgesi(_bardakSimgesi(s.ad), boyut: 20, renk: on ? Colors.white : Renk.marka),
                ad: _bardakAdi(s.ad),
                alt: s.fiyat > 0 ? '+${para(s.fiyat)}' : _bardakAlt(s.ad),
                on: _secim[b.id]!.contains(s.id),
                bas: () => _dokun(b, s),
              ),
          ]),
        )),
      for (final g in _solGruplar)
        _grupDinle(g.id, () => _v7Kart(
          grupId: g.id,
          ikon: (r) => Icon(_grupIkon(g.ad), size: 15, color: r),
          ad: tezgahGrupAdi(g.ad),
          sag: _kural(g),
          dolu: _secim[g.id]!.isNotEmpty,
          eksik: _eksik?.id == g.id,
          child: _v7Dizi([
            for (final s in g.secenekler)
              _v7Dugme(
                ValueKey('tz-sec-${s.id}'),
                dik: true,
                simge: (on) => _SecenekIkon(s.ad, grup: g.ad, boyut: 22, renk: on ? Colors.white : Renk.marka),
                ad: _kisaSecenek(s.ad, g.ad),
                alt: s.fiyat > 0 ? '+${para(s.fiyat)}' : null,
                alerjen: Alerjen.listesi(s.ham['allergens']),
                on: _secim[g.id]!.contains(s.id),
                bas: () => _dokun(g, s),
              ),
          ]),
        )),
    ];
  }

  /// v9 servis ikonu: kurye → koli; paket → kapaklı bardak; yerinde → adında "bardak" ya da grup
  /// soğuksa bardak, "tabak"/sunumda tabak, "Burada" mağaza, değilse fincan.
  static String _svIkon(Secenek o, SecenekGrubu g) {
    if (o.ikon == 'kurye') return 'kurye';
    if (o.ikon == 'paket') return 'takeaway';
    final a = o.ad.trim().toLowerCase();
    final ga = g.ad.toLowerCase();
    if (a == 'burada') return 'burada';
    if (a.contains('bardak')) return 'bardak';
    if (a.contains('tabak') || ga.contains('sunum')) return 'tabak';
    return ga.contains('soğuk') ? 'bardak' : 'fincan';
  }

  /// Uzun basınca açıklama (web title).
  static String _svBaslik(Secenek o) => o.dusum != null
      ? (o.dusum!.isEmpty ? '${o.ad}: stoktan ambalaj düşmez, yalnız reçete' : '${o.ad}: ${o.dusum!.join(' + ')} stoktan düşer')
      : o.ikon == 'kurye'
      ? 'Paket servis: Take Away malzemesi + paket ambalajı düşer'
      : o.ikon == 'paket'
          ? 'Take Away: bardak + kapak stoktan düşer'
          : '${o.ad}: yalnız reçete düşer';

  /// Buz grubunda "Normal buz" → "Normal" (dizide kısa); diğer gruplarda ad aynen.
  static String _kisaSecenek(String ad, String grup) {
    final a = ad.trim();
    if (grup.toLowerCase().contains('buz') && RegExp(r' buz$', caseSensitive: false).hasMatch(a)) return a.substring(0, a.length - 4);
    return a;
  }

  /// v7 grup kartı (web .v7-k): gömük zemin, 16 köşe; başlık 28 px simge + ad + sağda ipucu.
  Widget _v7Kart({int? grupId, required Widget Function(Color) ikon, required String ad, String? sag, Widget? sagW, Widget? child, bool dolu = false, bool eksik = false, double altBosluk = 10}) {
    final kart = Container(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
        decoration: BoxDecoration(
          color: Renk.ic,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.transparent),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: dolu ? Renk.marka : Renk.yuzey, borderRadius: BorderRadius.circular(9)),
              child: ikon(dolu ? Colors.white : Renk.soluk),
            ),
            const SizedBox(width: 9),
            Expanded(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: Renk.yazi))),
            const SizedBox(width: 8),
            if (sagW != null)
              sagW
            else if (sag != null)
              eksik ? _secinHap(sag) : Text(sag, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.soluk)),
          ]),
          if (child != null) ...[const SizedBox(height: 9), child],
        ]),
      );
    return Padding(
      padding: EdgeInsets.only(bottom: altBosluk),
      child: grupId == null ? kart : _nabizli(grupId, 16, kart),
    );
  }

  /// Eksik zorunlu grup ipucu (v9): gri hap, kırmızı yok.
  Widget _secinHap(String s) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0x140F172A))),
        child: Text(s, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.soluk)),
      );

  /// Düğme dizisi (web .v7-seg): beyaz zemin, 4 px iç boşluk; ikili ya da en az 78 px'lik eşit sütunlar.
  Widget _v7Dizi(List<Widget> l, {bool iki = false}) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(13), border: Border.all(color: const Color(0x120F172A))),
        child: LayoutBuilder(builder: (_, k) {
          final n = iki ? 2 : math.max(1, math.min(l.length, ((k.maxWidth + 4) / (78 + 4)).floor()));
          final w = (k.maxWidth - 4 * (n - 1)) / n;
          return Wrap(spacing: 4, runSpacing: 4, children: [for (final x in l) SizedBox(width: w, child: x)]);
        }),
      );

  /// Dizi düğmesi (web .v7-s): yatayda simge + ad/alt, dikeyde (dik) üst üste; seçili → marka geçişli.
  Widget _v7Dugme(Key key, {required Widget Function(bool on) simge, required String ad, required String? alt, required bool on, required VoidCallback bas, bool dik = false, List<Alerjen> alerjen = const []}) {
    final marka2 = Color.lerp(Renk.marka, const Color(0xFF8B5CF6), .22)!;
    final yazi = TextStyle(fontSize: 13.5, height: 1.15, fontWeight: FontWeight.w800, color: on ? Colors.white : Renk.yazi);
    final altS = TextStyle(fontSize: 11, height: 1.2, fontWeight: FontWeight.w700, color: on ? Colors.white : Renk.soluk);
    final Widget ic = dik
        ? Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
            SizedBox(height: 22, child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: simge(on)))),
            const SizedBox(height: 1),
            Text(ad, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: yazi),
            if (alt != null) Text(alt, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: altS),
            for (final a in alerjen) Padding(padding: const EdgeInsets.only(top: 3), child: AlerjenHapi(a, boyut: 10, secili: on)),
          ])
        : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            simge(on),
            const SizedBox(width: 9),
            Flexible(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: yazi),
                if (alt != null) Text(alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: altS),
              ]),
            ),
          ]);
    // HIZ (2026-12-23): seçim BASIŞTA (pointer down) uygulanır; dalga/geçiş animasyonu yok.
    return _AnlikDokun(
      key: key,
      bas: () => _anlik(bas),
      child: Semantics(
        button: true,
        selected: on,
        child: Container(
          constraints: BoxConstraints(minHeight: dik ? 58 : 52),
          padding: dik ? const EdgeInsets.symmetric(horizontal: 4, vertical: 6) : const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: on ? LinearGradient(colors: [Renk.marka, marka2], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
            borderRadius: BorderRadius.circular(10),
            boxShadow: on ? [BoxShadow(color: Renk.marka.withValues(alpha: .5), blurRadius: 14, spreadRadius: -8, offset: const Offset(0, 6))] : null,
          ),
          child: ic,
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

  ({String anahtar, _Olcu o, List<List<int>> kolonlar})? _akisOnbellek;

  Widget _akis(BuildContext ctx, BoxConstraints k, bool dar) {
    final ogeler = _ogeler;
    // v5 (2026-12-17, işletme: "3 sütun sıkışık, seçenekler küçülmüş"): en çok 2 sütun, rahat ölçü;
    // sığmazsa önce kart boşlukları daralır (çipler aynı boyda), yine sığmazsa akış kayar.
    final adaylar = dar ? const [(_Olcu.rahat, 1)] : const [(_Olcu.rahat, 2)];
    final temel = DefaultTextStyle.of(ctx).style;
    final olcek = MediaQuery.textScalerOf(ctx);
    const ustBos = 4.0, altBos = 12.0, yanBos = 16.0;
    final yuk = (k.maxHeight.isFinite ? k.maxHeight : 4000) - ustBos - altBos;
    // HIZ (2026-12-22): ölçüm (her seçenek için TextPainter) yalnız ölçü değişince — çip
    // dokunuşu / yazı / klavye açılışı yeniden ölçtürmez. Ürün pencere boyunca sabit.
    final anahtar = '$dar|${k.maxWidth}|${k.maxHeight}|${olcek.scale(100)}|${temel.fontSize}|${temel.fontFamily}';
    final onceki = _akisOnbellek;
    final List<List<int>> kolonlar;
    final _Olcu o;
    if (onceki != null && onceki.anahtar == anahtar) {
      o = onceki.o;
      kolonlar = onceki.kolonlar;
    } else {
      var secilen = adaylar.last.$1;
      var kl = <List<int>>[List.generate(ogeler.length, (i) => i)];
      for (final (o, c) in adaylar) {
        final kolW = (k.maxWidth - yanBos * 2 - o.izgara * (c - 1)) / c;
        final h = [for (final x in ogeler) _kartBoyu(x, o, kolW, temel, olcek) + o.kartArasi];
        final bol = c > 1 ? _akBol(h, c) : [List.generate(ogeler.length, (i) => i)];
        secilen = o;
        kl = bol;
        final enUzun = bol.map((p) => p.fold<double>(0, (t, i) => t + h[i])).reduce(math.max) - o.kartArasi;
        if (enUzun <= yuk + 1) break;
      }
      o = secilen;
      kolonlar = kl;
      _akisOnbellek = (anahtar: anahtar, o: o, kolonlar: kolonlar);
    }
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
      return _grupDinle(_boyId, () => _bolum(
        o,
        ikon: _BoyIkon(boyut: o.baslikH * .55, renk: Colors.white),
        ad: 'Boy',
        sag: 'birini seçin',
        dolu: true,
        cipler: [
          for (final v in u.varyantlar)
            _cip(o, ValueKey('tz-boy-${v.id}'), v.ad, v.fiyat, arti: false, on: _varyant == v.id, bas: () => _varyantSec(v.id)),
        ],
      ));
    }
    if (x is SecenekGrubu) {
      return _grupDinle(x.id, () {
      final sec = _secim[x.id]!;
      final tek = _tekli(x);
      return _nabizli(x.id, o.kartR, _bolum(
        o,
        cipEnAz: _grupEn(x, o, DefaultTextStyle.of(context).style, MediaQuery.textScalerOf(context)),
        ikon: Icon(_grupIkon(x.ad), size: o.baslikH * .58),
        ad: _grupAdi(x),
        sag: !tek && sec.isNotEmpty ? '${sec.length}${(x.enCok ?? 0) > 0 ? ' / ${x.enCok}' : ''} seçili' : _kural(x),
        sayac: !tek && sec.isNotEmpty,
        dolu: sec.isNotEmpty,
        eksik: _eksik?.id == x.id,
        cipler: [
          for (final s in x.secenekler)
            _cip(o, ValueKey('tz-sec-${s.id}'), s.ad, s.fiyat, on: sec.contains(s.id), kutu: !tek, alerjen: Alerjen.listesi(s.ham['allergens']), bas: () => _dokun(x, s)),
        ],
      ));
      });
    }
    // NOT (2026-12-17, işletme: "özel istek yerine NOT; seçmeli değil, yazmalı — önemli bir durum varsa").
    return ListenableBuilder(listenable: _not, builder: (_, _) => _bolum(
      o,
      ikon: Icon(Icons.edit_note_rounded, size: o.baslikH * .62),
      ad: 'Not',
      sag: _kartGrubu != null ? 'bardağa ve barista ekranına yazılır' : 'barista ekranına yazılır',
      dolu: _not.text.trim().isNotEmpty,
      cipler: const [],
      alt: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
       KlavyeliAlan(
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
       HazirNotCipleri(controller: _not, kapsam: 'urun', enCok: 160, ust: 8),
      ]),
    ));
  }

  Widget _bolum(_Olcu o, {required Widget ikon, required String ad, required String sag, required List<Widget> cipler, Widget? alt, bool dolu = false, bool eksik = false, bool sayac = false, double cipEnAz = _cipEnAz}) {
    final ikonZemin = dolu ? Renk.marka : Renk.yuzey;
    return Container(
      padding: EdgeInsets.fromLTRB(o.kartYan, o.kartUst, o.kartYan, o.kartAlt),
      decoration: BoxDecoration(
        color: Renk.ic,
        borderRadius: BorderRadius.circular(o.kartR),
        border: Border.all(color: Colors.transparent),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: o.baslikH,
          child: Row(children: [
            Container(
              width: o.baslikH,
              height: o.baslikH,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ikonZemin,
                borderRadius: BorderRadius.circular(o.baslikH * .32),
                boxShadow: const [BoxShadow(color: Color(0x140F172A), blurRadius: 2, offset: Offset(0, 1))],
              ),
              child: IconTheme(data: IconThemeData(color: dolu ? Colors.white : Renk.soluk), child: ikon),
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
                : eksik
                    ? _secinHap(sag)
                    : Text(sag, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Renk.soluk)),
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

  Widget _cip(_Olcu o, Key key, String ad, int fiyat, {required bool on, required VoidCallback bas, bool kutu = false, bool hap = false, bool arti = true, List<Alerjen> alerjen = const []}) {
    final h = hap ? o.notH : o.cipH;
    final r = hap ? h / 2 : o.cipR;
    final marka2 = Color.lerp(Renk.marka, const Color(0xFF8B5CF6), .22)!;
    // HIZ (2026-12-23): seçim BASIŞTA (pointer down) uygulanır; dalga/geçiş animasyonu yok.
    return _AnlikDokun(
      key: key,
      bas: () => _anlik(bas),
      child: Semantics(
        button: true,
        selected: on,
        child: Container(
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
              Container(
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
              if (fiyat > 0 || alerjen.isNotEmpty)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  if (fiyat > 0)
                    Text('${arti ? '+' : ''}${para(fiyat)}',
                        style: TextStyle(fontSize: o.fiyatYazi, height: 1.2, fontWeight: FontWeight.w800, color: on ? Colors.white.withValues(alpha: .9) : Renk.basari, fontFeatures: const [FontFeature.tabularFigures()])),
                  for (final a in alerjen) Padding(padding: EdgeInsets.only(left: fiyat > 0 || a != alerjen.first ? 4 : 0), child: AlerjenHapi(a, boyut: o.fiyatYazi * .86, secili: on)),
                ]),
            ])),
          ]),
        ),
      ),
    );
  }

  late final List<Alerjen> _alerjen = Alerjen.listesi(u.ham['allergens']);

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
            ListenableBuilder(
              listenable: Listenable.merge([_metinler, _secimN]),
              builder: (_, _) => Text(_ozet, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.marka)),
            ),
            if (_alerjen.isNotEmpty) ...[
              const SizedBox(height: 4),
              AlerjenSeridi(_alerjen, baslik: 'İçerir', boyut: 12.5, tekSatir: true),
            ],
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
          child: Dokun(
            borderRadius: BorderRadius.circular(r),
            onTap: bas,
            child: SizedBox(width: boyut, height: boyut, child: Icon(ikon, size: 22, color: Renk.yazi)),
          ),
        ),
      );

  Widget _alt(bool dar) {
    final kayma = _KlavyeKaymaBilgi.of(context);
    final serit = ListenableBuilder(
      listenable: _secimN,
      builder: (_, _) => RepaintBoundary(child: _altSerit(dar, kayma?.seritAnahtari)),
    );
    if (kayma == null) return serit;
    // Ekran klavyesi açıkken şerit klavyenin hemen üstüne kayar (yalnız Transform).
    return ValueListenableBuilder<double>(
      valueListenable: kayma.serit,
      child: serit,
      builder: (_, y, c) => Transform.translate(offset: Offset(0, -y), child: c),
    );
  }

  Widget _altSerit(bool dar, Key? anahtar) {
    final eksik = _eksik;
    final marka2 = Color.lerp(Renk.marka, const Color(0xFF8B5CF6), .25)!;
    return Container(
      key: anahtar,
      padding: EdgeInsets.fromLTRB(18, 12, 18, dar ? 10 : 14),
      decoration: BoxDecoration(
        color: Renk.yuzey,
        boxShadow: const [BoxShadow(color: Color(0x590F172A), blurRadius: 24, spreadRadius: -18, offset: Offset(0, -10))],
      ),
      child: Row(children: [
        // 2026-12-26: sepetteki satır düzeltilirken adet kutusu yok (web ile aynı).
        if (!widget.duzenle) ...[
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
        ],
        Expanded(
          child: Container(
            height: 54,
            decoration: BoxDecoration(
              color: eksik != null ? const Color(0xFF94A3B8) : null,
              gradient: eksik != null ? null : LinearGradient(colors: [Renk.marka, marka2], begin: Alignment.topLeft, end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(16),
              boxShadow: eksik != null ? null : [BoxShadow(color: Renk.marka.withValues(alpha: .5), blurRadius: 24, spreadRadius: -12, offset: const Offset(0, 12))],
            ),
            child: Material(
              color: Colors.transparent,
              child: Dokun(
                key: const ValueKey('tz-secim-ekle'),
                borderRadius: BorderRadius.circular(16),
                onTap: eksik != null ? _eksikGoster : _onayla,
                child: Center(
                  child: eksik != null
                      ? Text('${_grupAdi(eksik)} seçin', style: TextStyle(fontSize: dar ? 16 : 18, fontWeight: FontWeight.w800, color: Colors.white))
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
  const _SecenekIkon(this.ad, {this.grup = '', required this.renk, this.boyut = 30});
  final String ad, grup;
  final Color renk;
  final double boyut;

  @override
  Widget build(BuildContext context) {
    final a = ad.toLowerCase();
    final List<Rect> kupler;
    var cizgi = false;
    // Buz grubunda "Standart" = buzsuz servis (web birebir, 2026-12-21).
    if (a.contains('buzsuz') || a.contains('buz yok') || ((grup.toLowerCase().contains('buz') || grup.toLowerCase().contains('bardak')) && a.contains('standart'))) {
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
      return Icon(i, size: boyut * 28 / 30, color: renk);
    }
    return CustomPaint(size: Size.square(boyut), painter: _KupBoyaci(kupler, cizgi, renk));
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

/// Servis tipi simgesi (web BS.burada / BS.paket, lucide store / package).
class _TaSimge extends StatelessWidget {
  const _TaSimge(this.tur, {required this.boyut, required this.renk});
  final String tur;
  final double boyut;
  final Color renk;

  static const _yol = {
    'burada': '<path d="m2 7 4.41-4.41A2 2 0 0 1 7.83 2h8.34a2 2 0 0 1 1.42.59L22 7"/><path d="M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8"/><path d="M15 22v-4a2 2 0 0 0-2-2h-2a2 2 0 0 0-2 2v4"/><path d="M2 7h20"/><path d="M22 7v3a2 2 0 0 1-2 2 2.7 2.7 0 0 1-2.4-1.4A2.7 2.7 0 0 1 15.2 12 2.7 2.7 0 0 1 12 10.6 2.7 2.7 0 0 1 8.8 12a2.7 2.7 0 0 1-2.4-1.4A2.7 2.7 0 0 1 4 12a2 2 0 0 1-2-2V7"/>',
    'paket': '<path d="M11 21.73a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16V8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73z"/><path d="M12 22V12"/><path d="m3.3 7 7.7 4.73a2 2 0 0 0 2 0L20.7 7"/><path d="m7.5 4.27 9 5.15"/>',
  };

  @override
  Widget build(BuildContext context) => SvgPicture.string(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000000" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${_yol[tur]}</svg>',
        width: boyut,
        height: boyut,
        colorFilter: ColorFilter.mode(renk, BlendMode.srcIn),
      );
}

/// v9 servis karosu (web .v8-k): alt yazısız; seçilmemiş beyaz + 1,5 px ince kenar, seçili
/// 140° marka→mor degrade + sağ üstte beyaz onay dairesi; basınca 0,975; uzun basınca açıklama.
class _ServisKaro extends StatefulWidget {
  const _ServisKaro({super.key, required this.ad, required this.fiyat, required this.ipucu, required this.simge, required this.on, required this.yukseklik, required this.ikonBoy, required this.yazi, required this.kucuk, required this.bas});
  final String ad, ipucu, simge;
  final String? fiyat;
  final bool on, kucuk;
  final double yukseklik, ikonBoy, yazi;
  /// Basışta seçer; geri alma kapatması döner (parmak kaydırmaya geçerse).
  final VoidCallback Function() bas;

  @override
  State<_ServisKaro> createState() => _ServisKaroDurum();
}

class _ServisKaroDurum extends State<_ServisKaro> {
  bool _basili = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final r = w.kucuk ? 14.0 : 16.0;
    final marka2 = Color.lerp(Renk.marka, const Color(0xFF8B5CF6), .28)!;
    final renk = w.on ? Colors.white : Renk.marka;
    return Tooltip(
      message: w.ipucu,
      triggerMode: TooltipTriggerMode.longPress,
      child: Semantics(
        button: true,
        selected: w.on,
        label: w.ad,
        // HIZ (2026-12-23): seçim basışta; basılı küçülme ≤60 ms, zayıf cihazda anında.
        child: _AnlikDokun(
          bas: w.bas,
          basili: (b) {
            if (mounted && b != _basili) setState(() => _basili = b);
          },
          child: AnimatedScale(
            scale: _basili ? .975 : 1,
            duration: Hareket.sure(CizimModu.zayif ? Duration.zero : const Duration(milliseconds: 60)),
            child: Container(
              height: w.yukseklik,
              padding: EdgeInsets.symmetric(horizontal: w.kucuk ? 4 : 8),
              decoration: BoxDecoration(
                color: w.on ? null : Renk.yuzey,
                gradient: w.on ? LinearGradient(colors: [Renk.marka, marka2], begin: const Alignment(-.8, -1), end: const Alignment(.8, 1)) : null,
                borderRadius: BorderRadius.circular(r),
                border: w.on ? null : Border.all(color: const Color(0x170F172A), width: 1.5),
                boxShadow: w.on
                    ? [BoxShadow(color: Renk.marka.withValues(alpha: .85), blurRadius: 22, spreadRadius: -10, offset: const Offset(0, 10))]
                    : const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 2, offset: Offset(0, 1))],
              ),
              child: Stack(children: [
                Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    _SvSimge(w.simge, boyut: w.ikonBoy, renk: renk),
                    SizedBox(height: w.kucuk ? 6 : 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(w.ad, maxLines: 1, style: TextStyle(fontSize: w.yazi, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -.15, color: w.on ? Colors.white : Renk.yazi)),
                    ),
                    if (w.fiyat != null) Text(w.fiyat!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: w.on ? Colors.white : Renk.soluk)),
                  ]),
                ),
                if (w.on)
                  Positioned(
                    top: w.kucuk ? 6 : 8,
                    right: w.kucuk ? 2 : 0,
                    child: Container(
                      width: w.kucuk ? 20 : 22,
                      height: w.kucuk ? 20 : 22,
                      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x330F172A), blurRadius: 6, offset: Offset(0, 2))]),
                      child: Icon(Icons.check_rounded, size: 14, color: Renk.marka),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// v9 servis ikonları (web SV_FINCAN / SV_BARDAK / SV_TABAK / SV_TAKEAWAY / SV_KURYE / SV_BURADA, 40×40).
class _SvSimge extends StatelessWidget {
  const _SvSimge(this.tur, {required this.boyut, required this.renk});
  final String tur;
  final double boyut;
  final Color renk;

  static const _yol = {
    'fincan': '<path d="M8 15h20v7a9 9 0 0 1-9 9h-2a9 9 0 0 1-9-9z"/><path d="M28 17.5h2.5a4 4 0 0 1 0 8H27"/><path d="M5 34.5h26"/><path d="M14 6.5c-1.3 1.5 1.3 3 0 4.5M19.5 6.5c-1.3 1.5 1.3 3 0 4.5"/>',
    'bardak': '<path d="M10 7h20l-2.6 25.2a2 2 0 0 1-2 1.8H14.6a2 2 0 0 1-2-1.8z"/><path d="M11.2 17h17.6"/><path d="M23 7l3.5-4.5H30"/><path d="M16 22.5h3.5v3.5H16z"/>',
    'tabak': '<ellipse cx="20" cy="24" rx="15" ry="6.5"/><ellipse cx="20" cy="22.5" rx="7.5" ry="2.8"/><path d="M12 12.5h16M14.5 8.5h11"/>',
    'takeaway': '<path d="M11 13h18l-2.3 20.2a2 2 0 0 1-2 1.8h-9.4a2 2 0 0 1-2-1.8z"/><path d="M9.5 9h21v4h-21z"/><path d="M13.5 9l1.3-4h10.4l1.3 4"/><path d="M12 21h16"/>',
    'kurye': '<path d="M5.5 13.5 20 6.5l14.5 7v14L20 34.5l-14.5-7z"/><path d="M5.5 13.5 20 20.5l14.5-7"/><path d="M20 20.5v14"/><path d="m12.8 10 14.5 7.1v5.4"/>',
    'burada': '<path d="M6 15.5 9 7h22l3 8.5"/><path d="M6 15.5c0 2.2 1.8 4 4 4s4-1.8 4-4c0 2.2 1.8 4 4 4h0c2.2 0 4-1.8 4-4 0 2.2 1.8 4 4 4s4-1.8 4-4c0 2.2 1.8 4 4 4"/><path d="M8 19.3V33h24V19.3"/><path d="M16.5 33v-7.5h7V33"/><path d="M5 33h30"/>',
  };

  @override
  Widget build(BuildContext context) => SvgPicture.string(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 40 40" fill="none" stroke="#000000" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">${_yol[tur] ?? _yol['fincan']}</svg>',
        width: boyut,
        height: boyut,
        colorFilter: ColorFilter.mode(renk, BlendMode.srcIn),
      );
}

/// ANINDA DOKUNUŞ (2026-12-23, Cofil zayıf Windows: "seçili görünüm gecikmeli geliyor").
/// InkWell.onTap parmak kalkınca, kaydırma içindeki GestureDetector.onTapDown 100 ms sonra
/// çalışır; bu sarmalayıcı seçimi BASIŞ karesinde uygular. Parmak basılıyken kaydırma eşiğini
/// aşarsa (kaydırma niyeti) ya da işaretçi iptal olursa seçim geri alınır.
class _AnlikDokun extends StatefulWidget {
  const _AnlikDokun({super.key, required this.bas, required this.child, this.basili});
  /// Seçimi uygular, geri alma kapatmasını döndürür.
  final VoidCallback Function() bas;
  final ValueChanged<bool>? basili;
  final Widget child;

  @override
  State<_AnlikDokun> createState() => _AnlikDokunDurum();
}

class _AnlikDokunDurum extends State<_AnlikDokun> {
  int? _isaretci;
  Offset _ilk = Offset.zero;
  VoidCallback? _geri;

  void _bitir() {
    _isaretci = null;
    _geri = null;
    widget.basili?.call(false);
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (_isaretci != null) return;
            if (e.kind == PointerDeviceKind.mouse && e.buttons != kPrimaryMouseButton) return;
            _isaretci = e.pointer;
            _ilk = e.position;
            _geri = widget.bas();
            widget.basili?.call(true);
          },
          onPointerMove: (e) {
            if (e.pointer != _isaretci || _geri == null) return;
            if ((e.position - _ilk).distance > (e.kind == PointerDeviceKind.mouse ? kPrecisePointerPanSlop : kTouchSlop)) {
              _geri!();
              _bitir();
            }
          },
          onPointerUp: (e) {
            if (e.pointer == _isaretci) _bitir();
          },
          onPointerCancel: (e) {
            if (e.pointer != _isaretci) return;
            _geri?.call();
            _bitir();
          },
          child: widget.child,
        ),
      );
}

/* ───────── KLAVYE KAYMASI (2026-12-22, 1.2.183) ─────────
   Cofil: "seçenek penceresinde ekran klavyesi açılınca aşağıyı komple öldürüyor ve
   modalı küçültüyor". Eskiden pencere KlavyePayi(dolgu) ile klavyenin üstünde kalan
   alana SIKIŞIYORDU (1366×768'de ~420 px): gövde ezilir, her animasyon karesinde tüm
   pencere yeniden yerleşir ve akış yeniden ölçülürdü.
   Şimdi: pencere boyu aynı kalır. Klavye açılınca (ya da klavye açıkken odak başka
   alana geçince) iki kayma hesaplanır:
     • yukarı (T): odaktaki alan "Sepete ekle" şeridinin üstünde görünecek kadar,
       en çok pencerenin altı klavyenin üstüne gelene kadar;
     • şerit (F = taşma − T): "Sepete ekle" şeridi klavyenin hemen üstünde, her zaman
       dokunulabilir.
   Kaymalar yalnız Transform (yerleşim / build yok); klavye kapanınca eski hâl.
   ANINDA (2026-12-23, Cofil): kayma animasyonsuz — klavye açılır açılmaz (aynı ölçüm
   karesinde) pencere ve şerit yerine oturur; ara kare yok. */
class TezgahKlavyeKaymasi extends StatefulWidget {
  const TezgahKlavyeKaymasi({super.key, required this.child});
  final Widget child;

  @override
  State<TezgahKlavyeKaymasi> createState() => _TezgahKlavyeKaymasiState();
}

class _KlavyeKaymaBilgi extends InheritedWidget {
  const _KlavyeKaymaBilgi({required this.durum, required super.child});
  final _TezgahKlavyeKaymasiState durum;

  static _TezgahKlavyeKaymasiState? of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<_KlavyeKaymaBilgi>()?.durum;

  @override
  bool updateShouldNotify(_KlavyeKaymaBilgi eski) => !identical(eski.durum, durum);
}

class _TezgahKlavyeKaymasiState extends State<TezgahKlavyeKaymasi> {
  /// "Sepete ekle" şeridinin ek yukarı kayması (px).
  final serit = ValueNotifier<double>(0);
  final seritAnahtari = GlobalKey(debugLabel: 'tz-alt');

  double _t = 0;
  bool _planli = false;

  /// Pencerenin şu anki yukarı kayması (test).
  double get yukari => _t;

  @override
  void initState() {
    super.initState();
    EkranKlavyesi.yukseklik.addListener(_planla);
    FocusManager.instance.addListener(_odak);
  }

  @override
  void dispose() {
    EkranKlavyesi.yukseklik.removeListener(_planla);
    FocusManager.instance.removeListener(_odak);
    serit.dispose();
    super.dispose();
  }

  void _odak() {
    if (EkranKlavyesi.yukseklik.value > 0) _planla();
  }

  void _git(double t, double f) {
    var degisti = false;
    if ((t - _t).abs() >= .5) {
      setState(() => _t = t);
      degisti = true;
    }
    if ((f - serit.value).abs() >= .5) {
      serit.value = f;
      degisti = true;
    }
    // Kare dışında kaydırıldı: bir sonraki kare çizilene kadar ölçüler kaymayı içermez.
    if (degisti && SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle) {
      _cizilmedi = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _cizilmedi = false);
    }
  }

  bool _cizilmedi = false;

  void _planla() {
    if (!mounted || _planli) return;
    // Klavye paneli ölçüsünü kare sonunda (post-frame) yazar: yerleşim o an temiz, hemen
    // hesaplanır → kayma bir SONRAKİ karede (klavyenin ilk göründüğü karenin ardından) oturur.
    // 2026-12-23: kare dışında (idle: dokunuş/odak olayı, klavye yüksekliği önceden biliniyor)
    // yerleşim bir önceki kareden temiz — hemen hesapla: kayma klavyeyle AYNI karede.
    // Bu karede zaten kaydırıldıysa (henüz çizilmedi) ölçüler eski: kare sonuna bırak.
    final faz = SchedulerBinding.instance.schedulerPhase;
    if (faz == SchedulerPhase.postFrameCallbacks || (faz == SchedulerPhase.idle && !_cizilmedi)) {
      _uygula();
      return;
    }
    _planli = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _planli = false;
      _uygula();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _uygula() {
    if (!mounted) return;
    final h = EkranKlavyesi.yukseklik.value;
    if (h <= 0) return _git(0, 0);
    final c = _odaktaki();
    // Alan kendi kaydırmasında görünür olsun (anında). Kaydırma olduysa alanın konumu bir
    // sonraki karede kesinleşir: hemen hesap + sonraki karede (gerekirse) düzeltme.
    if (c != null) {
      try {
        Scrollable.ensureVisible(c, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
        Scrollable.ensureVisible(c, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
      } catch (_) {}
    }
    _hesapla();
    WidgetsBinding.instance.addPostFrameCallback((_) => _hesapla());
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  BuildContext? _odaktaki() {
    bool bende(BuildContext? c) => c != null && c.mounted && c.findAncestorStateOfType<_TezgahKlavyeKaymasiState>() == this;
    final c = FocusManager.instance.primaryFocus?.context;
    if (bende(c)) return c;
    // Odak henüz uygulanmadı (dokunuşun mikro görevi): klavyenin bağlandığı alan.
    final b = EkranKlavyesi.bagliAlan;
    return bende(b) ? b : null;
  }

  void _hesapla() {
    if (!mounted) return;
    final h = EkranKlavyesi.yukseklik.value;
    if (h <= 0) return _git(0, 0);
    final ekranH = MediaQuery.sizeOf(context).height;
    final klavyeUst = ekranH - h;
    final sb = seritAnahtari.currentContext?.findRenderObject() as RenderBox?;
    if (sb == null || !sb.hasSize) return;
    final seritH = sb.size.height;
    // Kaymasız konum: ölçülen konuma şu anki kaymalar geri eklenir.
    final pencereAlt = sb.localToGlobal(Offset(0, seritH)).dy + _t + serit.value;
    final tasma = math.max(0.0, pencereAlt - klavyeUst);
    if (tasma <= 0) return _git(0, 0);
    var t = tasma; // odak yoksa (ya da bu pencerede değilse) pencerenin altı klavyenin üstüne
    final c = _odaktaki();
    final ab = c?.findRenderObject() as RenderBox?;
    if (ab != null && ab.hasSize && ab.attached) {
      final ust = ab.localToGlobal(Offset.zero).dy + _t;
      final alt = ust + ab.size.height;
      final sinir = klavyeUst - seritH - 10; // alan şeridin üstünde kalsın
      t = (alt - sinir).clamp(0.0, tasma);
      if (ust - t < 8) t = math.max(0.0, ust - 8); // alanın üstü ekrandan taşmasın
    }
    _git(t, tasma - t);
  }

  @override
  Widget build(BuildContext context) => _KlavyeKaymaBilgi(
        durum: this,
        child: Transform.translate(offset: Offset(0, -_t), child: widget.child),
      );
}
