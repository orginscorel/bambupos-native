import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/hareket.dart';
import '../core/api.dart';
import '../core/bicim.dart';
import '../core/durum.dart';
import '../core/tema.dart';
import '../ortak/donem.dart';
import '../ortak/grafik.dart';
import '../ortak/form.dart';
import '../ortak/ortak.dart';
import '../ortak/ust_serit.dart';
import 'ozet.dart' show Kpi, KpiDuzeni, MiniDeger;

/// Analiz panosunun hazır dönemleri → sunucu `range=` kodu.
enum AnalizDonemi { bugun, dun, hafta, yedi, otuz, ay, gecenAy, doksan, ozel }

extension AnalizDonemiX on AnalizDonemi {
  String get ad => switch (this) {
        AnalizDonemi.bugun => 'Bugün',
        AnalizDonemi.dun => 'Dün',
        AnalizDonemi.hafta => 'Bu hafta',
        AnalizDonemi.yedi => 'Son 7 gün',
        AnalizDonemi.otuz => 'Son 30 gün',
        AnalizDonemi.ay => 'Bu ay',
        AnalizDonemi.gecenAy => 'Geçen ay',
        AnalizDonemi.doksan => '90 gün',
        AnalizDonemi.ozel => 'Tarih seç',
      };

  String get kod => switch (this) {
        AnalizDonemi.bugun => 'today',
        AnalizDonemi.dun => 'yesterday',
        AnalizDonemi.hafta => 'week',
        AnalizDonemi.yedi => '7d',
        AnalizDonemi.otuz => '30d',
        AnalizDonemi.ay => 'month',
        AnalizDonemi.gecenAy => 'last-month',
        AnalizDonemi.doksan => '90d',
        AnalizDonemi.ozel => '',
      };

  /// Kıyas cümlesi ("önceki 30 güne göre").
  String get kiyas => switch (this) {
        AnalizDonemi.bugun => 'düne göre',
        AnalizDonemi.dun => 'önceki güne göre',
        AnalizDonemi.hafta => 'önceki eşit döneme göre',
        AnalizDonemi.yedi => 'önceki 7 güne göre',
        AnalizDonemi.otuz => 'önceki 30 güne göre',
        AnalizDonemi.ay => 'önceki eşit döneme göre',
        AnalizDonemi.gecenAy => 'önceki eşit döneme göre',
        AnalizDonemi.doksan => 'önceki 90 güne göre',
        AnalizDonemi.ozel => 'önceki eşit döneme göre',
      };
}

/// ANALİZ PANOSU (2026-12-18) — tek istekte (/api/v1/boss/analiz) dönemin
/// bütün grafikleri: önceki dönemle ciro trendi, saat ve haftanın günü,
/// kategori/ürün, ödeme ve kanal karması, kâr-zarar şelalesi + gider kalemleri,
/// günlük net, personel, fire ve işletme türüne özel paneller (sunucu seçer).
/// Salt okur; izin boss.view. Son yanıt önbellekten hemen çizilir.
class AnalizEkrani extends StatefulWidget {
  const AnalizEkrani({super.key, this.ilkDonem = AnalizDonemi.otuz});
  final AnalizDonemi ilkDonem;
  @override
  State<AnalizEkrani> createState() => _AnalizEkraniState();
}

class _AnalizEkraniState extends State<AnalizEkrani> {
  static const _yol = '/api/v1/boss/analiz';

  late AnalizDonemi _d = widget.ilkDonem;
  DateTimeRange? _ozel;
  Map<String, dynamic>? _v;
  Object? _hata;
  bool _yukleniyor = false;
  int _istek = 0;
  final _seciliCip = GlobalKey();

  Map<String, dynamic> get _sorgu => _d == AnalizDonemi.ozel && _ozel != null
      ? {'from': Bicim.iso(_ozel!.start), 'to': Bicim.iso(_ozel!.end)}
      : {'range': _d.kod};

  @override
  void initState() {
    super.initState();
    _onbellek();
    _yukle();
    // Varsayılan dönem (Son 30 gün) şeritte görünür olsun.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _seciliCip.currentContext;
      if (c != null && mounted) Scrollable.ensureVisible(c, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd, duration: Duration.zero);
    });
  }

  void _onbellek() {
    final r = Api.sonYanit(_yol, sorgu: _sorgu);
    _v = r is Map ? Map<String, dynamic>.from(r) : null;
  }

  Future<void> _yukle() async {
    final no = ++_istek;
    setState(() {
      _yukleniyor = true;
      _hata = null;
    });
    try {
      final r = await Uyg.api.get(_yol, sorgu: _sorgu, zamanAsimi: const Duration(seconds: 60));
      if (!mounted || no != _istek) return;
      setState(() {
        _v = r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
        _yukleniyor = false;
      });
    } catch (e) {
      if (!mounted || no != _istek) return;
      setState(() {
        _hata = e is ApiHata && e.yetkiYok
            ? ApiHata(403, 'Analiz panosu için yetkiniz yok. İşletme sahibinden patron görünümü iznini isteyin.')
            : e;
        _yukleniyor = false;
      });
    }
  }

  void _sec(AnalizDonemi d) async {
    if (d == AnalizDonemi.ozel) {
      final simdi = Uyg.isGunu;
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(simdi.year - 3),
        lastDate: simdi,
        initialDateRange: _ozel ?? DateTimeRange(start: simdi.subtract(const Duration(days: 13)), end: simdi),
        helpText: 'Tarih aralığı seçin',
        saveText: 'Uygula',
        cancelText: 'Vazgeç',
        locale: const Locale('tr', 'TR'),
      );
      if (r == null || !mounted) return;
      _ozel = r;
    } else if (d == _d) {
      return;
    }
    setState(() {
      _d = d;
      _onbellek();
    });
    _yukle();
  }

  String get _aralik {
    final dn = _v?.m('donem');
    final a = Bicim.gunCoz(dn?.s('from')), b = Bicim.gunCoz(dn?.s('to'));
    if (a != null && b != null) return Bicim.aralik(a, b);
    if (_d == AnalizDonemi.ozel && _ozel != null) return Bicim.aralik(_ozel!.start, _ozel!.end);
    return _d.ad;
  }

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final v = _v;
    final ust = MediaQuery.paddingOf(context).top;
    // Özet ekranıyla aynı iskelet: tam genişlik lacivert kapak + dönem şeridi + kartlar.
    final liste = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 28),
      children: [
        _AnalizKapak(v: v, donem: _d, aralik: _aralik, yukleniyor: _yukleniyor && v != null),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(
                  height: 46,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (final d in AnalizDonemi.values)
                      DonemCipi(
                        key: d == _d ? _seciliCip : null,
                        yazi: d == AnalizDonemi.ozel && _d == d && _ozel != null ? Bicim.aralik(_ozel!.start, _ozel!.end) : d.ad,
                        aktif: d == _d,
                        ikon: d == AnalizDonemi.ozel ? Icons.date_range_rounded : null,
                        onTap: () => _sec(d),
                      ),
                  ]),
                ),
                const SizedBox(height: 6),
                Text('$_aralik · aşağı çekerek yenileyin', style: TextStyle(color: r.silik, fontSize: 12)),
                const SizedBox(height: 12),
                if (v == null && _hata != null)
                  PaKart(child: HataDurum(hata: _hata!, yenile: _yukle))
                else if (v == null)
                  const _AnalizIskelet()
                else ...[
                  if (_hata != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: PaKart(
                        renk: r.eksi.withValues(alpha: .08),
                        child: Row(children: [
                          Icon(Icons.wifi_off_rounded, color: r.eksi),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text('Güncellenemedi: ${_hata is ApiHata ? (_hata as ApiHata).mesaj : 'beklenmeyen hata'}',
                                style: const TextStyle(fontSize: 13)),
                          ),
                        ]),
                      ),
                    ),
                  _Pano(v: v, donem: _d),
                ],
              ]),
            ),
          ),
        ),
      ],
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: durumStili(koyuUst: true, koyuTema: r.koyu),
      child: Scaffold(
        body: Stack(children: [
          RefreshIndicator(onRefresh: _yukle, color: r.birincil, edgeOffset: ust, child: liste),
          Positioned(top: 0, left: 0, right: 0, height: ust, child: const ColoredBox(color: Marka.gece)),
        ]),
      ),
    );
  }
}

/* ───────────────────────── Pano gövdesi ───────────────────────── */

String _tl(num n) => Bicim.para(n, tam: true);

/// Önceki döneme göre % değişim (1 ondalığa yuvarlı; %0,0 "değişim yok" sayılır).
double? _degisim(int simdi, int onceki) => onceki > 0 ? ((simdi - onceki) * 1000 / onceki).round() / 10 : null;

class _Pano extends StatefulWidget {
  const _Pano({required this.v, required this.donem});
  final Map<String, dynamic> v;
  final AnalizDonemi donem;
  @override
  State<_Pano> createState() => _PanoState();
}

class _PanoState extends State<_Pano> {
  bool _adetle = false;

  @override
  Widget build(BuildContext context) {
    final v = widget.v;
    final k = v.m('kpi');
    final kz = v['karzarar'] is Map ? v.m('karzarar') : null;
    final bos = k.i('ciro_minor') == 0 && k.i('adisyon') == 0;
    var sira = 0;
    Widget b(Widget w) => Padding(padding: const EdgeInsets.only(bottom: 14), child: Belirme(sira: sira++, child: w));

    return LayoutBuilder(builder: (_, kisit) {
      final genis = kisit.maxWidth >= 640;
      Widget ikili(Widget? a, Widget? c) {
        if (a == null && c == null) return const SizedBox.shrink();
        if (a == null || c == null) return b(a ?? c!);
        if (!genis) return Column(children: [b(a), b(c)]);
        return b(IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: a), const SizedBox(width: 14), Expanded(child: c)]),
        ));
      }

      final ozel = v.l('ozel');
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        b(_KpiIzgara(k: k, kz: kz)),
        if (bos) ...[
          b(const PaKart(
            child: BosDurum(
              baslik: 'Bu dönemde satış yok',
              mesaj: 'Başka bir dönem seçin. Satış yapıldıkça trend, saat, ürün ve kâr-zarar grafikleri burada belirir.',
              ikon: Icons.insights_rounded,
            ),
          )),
          if (kz != null && kz.i('gider_minor') > 0) b(_GiderKalemleri(kz)),
        ] else ...[
          if (v.l('trend').length >= 2) b(_Trend(v.l('trend'))),
          ikili(_Saatlik(v.l('saatlik')), v.m('donem').i('gun') >= 7 ? _HaftaninGunu(v.l('haftanin_gunu')) : null),
          b(_Kategoriler(v.l('kategoriler'))),
          ikili(
            _PayKarti('Ödeme yöntemleri', Icons.credit_card_rounded, v.l('odeme'), 'işlem'),
            _PayKarti('Satış kanalları', Icons.alt_route_rounded, v.l('kanallar'), 'sipariş'),
          ),
          b(_Urunler(u: v.m('urunler'), adetle: _adetle, degisti: (x) => setState(() => _adetle = x))),
          if (kz != null) ...[
            b(_KarZarar(kz)),
            ikili(kz.l('gider_kalemleri').isEmpty ? null : _GiderKalemleri(kz), kz.l('gunler').length >= 2 ? _GunlukNet(kz.l('gunler')) : null),
          ] else
            b(const PaKart(
              child: BosDurum(
                baslik: 'Kâr-zarar hesaplanamadı',
                mesaj: 'Ürün maliyetleri ve giderler girildiğinde net kâr burada görünür.',
                ikon: Icons.account_balance_rounded,
              ),
            )),
          ikili(v.l('personel').isEmpty ? null : _Personel(v.l('personel')), v.l('fire').isEmpty ? null : _Fire(v.l('fire'))),
        ],
        if (ozel.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
            child: Row(children: [
              Icon(Icons.auto_awesome_rounded, size: 16, color: context.pa.birincil),
              const SizedBox(width: 6),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('${v.m('tur').s('ad', 'İşletmenize').toUpperCase()} İÇİN',
                      style: TextStyle(color: context.pa.soluk, fontWeight: FontWeight.w800, fontSize: 11.5, letterSpacing: .6)),
                ),
              ),
            ]),
          ),
          for (final p in ozel) b(_OzelPanel(p)),
        ],
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            'Rakamlar web paneldeki raporlarla aynı kaynaktan gelir. Önceki dönem = seçili dönemden hemen önceki eşit uzunluktaki dönem.',
            style: TextStyle(color: context.pa.silik, fontSize: 11.5, height: 1.45),
          ),
        ),
      ]);
    });
  }
}

/* ───────────────────────── Kapak ───────────────────────── */

/// Analiz kapağı — OzetKapak ile aynı dil: tam genişlik gece geçişi, silik
/// ızgara dekoru, gök renkli büyük harf etiketler, Jakarta büyük ciro,
/// dönem çizgisi (önceki dönem kesikli) ve altta üç cam [KapakKutu].
class _AnalizKapak extends StatelessWidget {
  const _AnalizKapak({required this.v, required this.donem, required this.aralik, required this.yukleniyor});
  final Map<String, dynamic>? v;
  final AnalizDonemi donem;
  final String aralik;
  final bool yukleniyor;

  @override
  Widget build(BuildContext context) {
    final ust = MediaQuery.paddingOf(context).top;
    final beyaz70 = Colors.white.withValues(alpha: .72);
    final k = v?.m('kpi');
    final trend = v?.l('trend') ?? const <Map<String, dynamic>>[];
    final ciro = k?.i('ciro_minor');
    final onceki = k?.i('ciro_onceki_minor') ?? 0;
    final tur = v?.m('tur').s('ad') ?? '';
    final gun = v?.m('donem').i('gun') ?? 0;
    final enIyi = Bicim.gunCoz(k?.s('en_iyi_gun'));
    final enIyiCiro = trend.where((t) => t.s('tarih') == k?.s('en_iyi_gun')).firstOrNull?.i('ciro_minor') ?? 0;
    final cizgiVar = trend.length >= 2 && trend.any((t) => t.i('ciro_minor') > 0 || t.i('onceki_minor') > 0);
    final ilk = trend.isEmpty ? null : Bicim.gunCoz(trend.first.s('tarih'));
    final son = trend.isEmpty ? null : Bicim.gunCoz(trend.last.s('tarih'));
    final etiket = TextStyle(color: Colors.white.withValues(alpha: .55), fontSize: 10.5);
    return Container(
      padding: EdgeInsets.fromLTRB(4, ust + 6, 12, 18),
      decoration: const BoxDecoration(gradient: Marka.geceGrad),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Stack(children: [
            const Positioned(right: -20, top: 40, child: IgnorePointer(child: CustomPaint(size: Size(180, 180), painter: IzgaraDekor()))),
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                IconButton(
                  tooltip: 'Geri',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                ),
                const SizedBox(width: 2),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text((tur.isEmpty ? 'BamBumPOS Patron' : tur).toUpperCase(),
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Marka.gok, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1)),
                    Semantics(header: true, child: Text('Analiz panosu', maxLines: 1, overflow: TextOverflow.ellipsis, style: gosterim(20, renk: Colors.white))),
                  ]),
                ),
                const PaMark(boyut: 38),
              ]),
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const SizedBox(height: 8),
                  Row(children: [
                    Icon(Icons.calendar_today_rounded, size: 13, color: beyaz70),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(gun > 1 ? '$aralik · $gun gün' : aralik,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: beyaz70, fontSize: 12.5)),
                    ),
                    if (yukleniyor) ...[
                      const SizedBox(width: 10),
                      Text('Güncelleniyor…', style: TextStyle(color: beyaz70, fontSize: 12, fontWeight: FontWeight.w600)),
                    ],
                  ]),
                  const SizedBox(height: 16),
                  Row(children: [
                    Text('CİRO · ${donem.ad.toUpperCase()}',
                        style: TextStyle(color: Marka.gok.withValues(alpha: .95), fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
                    const Spacer(),
                    if (ciro != null) DegisimRozeti(_degisim(ciro, onceki), koyuZemin: true),
                  ]),
                  const SizedBox(height: 4),
                  if (ciro == null)
                    Container(height: 44, width: 180, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .08), borderRadius: Marka.yaricap))
                  else
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: SayacMetin(deger: ciro, yaz: _tl, stil: gosterim(38, renk: Colors.white)),
                    ),
                  if (ciro != null)
                    Text(onceki > 0 ? 'Önceki dönem ${_tl(onceki)} · ${donem.kiyas}' : 'Önceki dönemde kıyaslanacak satış yok',
                        style: TextStyle(color: beyaz70, fontSize: 12.5)),
                  const SizedBox(height: 10),
                  if (cizgiVar) ...[
                    MiniCizgi(
                      degerler: [for (final t in trend) t.i('ciro_minor').toDouble()],
                      kiyas: [for (final t in trend) t.i('onceki_minor').toDouble()],
                      yukseklik: 60,
                    ),
                    const SizedBox(height: 4),
                    Row(children: [
                      Text(ilk == null ? '' : Bicim.gunAyKisa(ilk), style: etiket),
                      const Spacer(),
                      Container(width: 10, height: 2, color: Colors.white.withValues(alpha: .45)),
                      const SizedBox(width: 4),
                      Text('önceki dönem', style: etiket),
                      const SizedBox(width: 10),
                      Text(son == null ? '' : Bicim.gunAyKisa(son), style: etiket),
                    ]),
                    const SizedBox(height: 12),
                  ],
                  if (k == null)
                    Row(children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(child: Container(height: 72, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: Marka.yaricap))),
                      ],
                    ])
                  else
                    Row(children: [
                      Expanded(
                        child: KapakKutu(
                          ikon: Icons.today_rounded,
                          ad: 'Günlük ort.',
                          deger: k.i('gun_ort_minor'),
                          yaz: (n) => Bicim.paraKisa(n),
                          altYazi: gun > 0 ? '$gun gün' : '',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: KapakKutu(
                          ikon: Icons.emoji_events_rounded,
                          ad: 'En iyi gün',
                          deger: enIyi == null ? 0 : enIyiCiro,
                          yaz: (n) => enIyi == null || ciro == 0 ? '—' : Bicim.paraKisa(n),
                          altYazi: enIyi == null || ciro == 0 ? 'satış yok' : '${Bicim.gunAyKisa(enIyi)} ${Bicim.gunKisa[enIyi.weekday - 1]}',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: KapakKutu(
                          ikon: Icons.receipt_long_rounded,
                          ad: 'Adisyon',
                          deger: k.i('adisyon'),
                          yaz: (n) => Bicim.sayi(n),
                          altYazi: 'ort. ${Bicim.paraKisa(k.i('sepet_minor'))}',
                        ),
                      ),
                    ]),
                ]),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/* ───────────────────────── KPI ───────────────────────── */

/// Özet'teki KPI kutularının aynısı ([Kpi] / [KpiKart] / [KpiDuzeni]).
class _KpiIzgara extends StatelessWidget {
  const _KpiIzgara({required this.k, required this.kz});
  final Map<String, dynamic> k;
  final Map<String, dynamic>? kz;

  @override
  Widget build(BuildContext context) {
    final net = k['net_kar_minor'] is num ? k.i('net_kar_minor') : null;
    final marj = k.d('net_marj');
    final z = kz;
    String para(num n) => _tl(n);
    final kartlar = <Kpi>[
      Kpi('Adisyon', k.i('adisyon'), Bicim.sayi, Icons.receipt_long_rounded,
          degisim: _degisim(k.i('adisyon'), k.i('adisyon_onceki')), alt: k.i('adisyon_onceki') > 0 ? 'Önceki ${Bicim.sayi(k.i('adisyon_onceki'))}' : null),
      Kpi('Ortalama sepet', k.i('sepet_minor'), para, Icons.functions_rounded,
          degisim: _degisim(k.i('sepet_minor'), k.i('sepet_onceki_minor')), alt: k.i('sepet_onceki_minor') > 0 ? 'Önceki ${_tl(k.i('sepet_onceki_minor'))}' : null),
      if (net != null)
        Kpi(net >= 0 ? 'Net kâr' : 'Net zarar', net, para, net >= 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
            alt: marj != null ? 'Net marj ${Bicim.yuzde(marj)}' : null, kotu: net < 0),
      if (k['gider_minor'] is num)
        Kpi('Gider', k.i('gider_minor'), para, Icons.account_balance_wallet_rounded,
            alt: z == null
                ? null
                : z.i('fire_minor') > 0
                    ? 'Fire ${_tl(z.i('fire_minor'))} ayrı'
                    : z.i('sabit_gider_minor') > 0
                        ? 'Sabit ${_tl(z.i('sabit_gider_minor'))}'
                        : null),
      Kpi('İptal', k.i('iptal_adet'), Bicim.sayi, Icons.cancel_rounded,
          alt: k.i('iptal_minor') > 0 ? '${_tl(k.i('iptal_minor'))} tutarında' : 'İptal yok', kotu: k.i('iptal_adet') > 0),
      if (k.i('tezgah_iptal_adet') > 0 || k.i('tezgah_iptal_minor') > 0)
        Kpi('Tezgâh iptali', k.i('tezgah_iptal_adet'), Bicim.sayi, Icons.remove_shopping_cart_rounded,
            alt: '${_tl(k.i('tezgah_iptal_minor'))} · ödeme öncesi', kotu: true),
      if (z != null) Kpi('İndirim + ikram', z.i('indirim_minor') + z.i('ikram_minor'), para, Icons.local_offer_rounded, alt: 'İkram ${_tl(z.i('ikram_minor'))}'),
    ];
    return KpiDuzeni(kartlar, enCokSutun: 3);
  }
}

/* ───────────────────────── Bölüm kartı ───────────────────────── */

class _Bolum extends StatelessWidget {
  const _Bolum({required this.baslik, required this.ikon, required this.child, this.alt, this.sag});
  final String baslik;
  final IconData ikon;
  final String? alt;
  final Widget? sag;
  final Widget child;
  @override
  Widget build(BuildContext context) => PaKart(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          BolumBasligi(baslik, ikon: ikon, alt: alt, sag: sag),
          child,
        ]),
      );
}

DateTime? _tarih(Map<String, dynamic> x) => Bicim.gunCoz(x.s('tarih'));

class _Trend extends StatelessWidget {
  const _Trend(this.t);
  final List<Map<String, dynamic>> t;
  @override
  Widget build(BuildContext context) {
    final hepsiSifir = t.every((x) => x.i('ciro_minor') == 0 && x.i('onceki_minor') == 0);
    final n = [
      for (final x in t)
        Nokta(
          _tarih(x) == null ? x.s('tarih') : Bicim.gunAyKisa(_tarih(x)!),
          x.i('ciro_minor').toDouble(),
          uzun: _tarih(x) == null ? x.s('tarih') : '${Bicim.gunAy(_tarih(x)!)} ${Bicim.gunAdi(_tarih(x)!)} · ${Bicim.sayi(x.i('adisyon'))} adisyon',
        ),
    ];
    return _Bolum(
      baslik: 'Ciro trendi',
      ikon: Icons.show_chart_rounded,
      alt: 'Önceki eşit dönemle · dokunup kaydırın',
      child: hepsiSifir
          ? const BosGrafik(yukseklik: 180)
          : KarsilastirmaGrafik(
              noktalar: n,
              kiyas: [for (final x in t) x.i('onceki_minor').toDouble()],
              yaz: (d) => _tl(d),
              ad: 'Bu dönem',
              kiyasAdi: 'Önceki',
              yukseklik: 180,
              ozet: 'Günlük ciro trendi, ${t.length} gün',
            ),
    );
  }
}

class _Saatlik extends StatelessWidget {
  const _Saatlik(this.s);
  final List<Map<String, dynamic>> s;
  @override
  Widget build(BuildContext context) {
    final saat = {for (final x in s) x.i('saat'): x};
    final dolu = [for (var h = 0; h < 24; h++) if ((saat[h]?.i('ciro_minor') ?? 0) > 0) h];
    if (dolu.isEmpty) {
      return const _Bolum(baslik: 'Saatlik satış', ikon: Icons.schedule_rounded, child: BosGrafik());
    }
    // Satış olmayan gece saatleri kırpılır (en az 8 saat görünür).
    var bas = dolu.first, son = dolu.last;
    while (son - bas < 7) {
      if (bas > 0) bas--;
      if (son - bas < 7 && son < 23) son++;
    }
    final n = [
      for (var h = bas; h <= son; h++)
        Nokta(h.toString().padLeft(2, '0'), (saat[h]?.i('ciro_minor') ?? 0).toDouble(),
            uzun: '${h.toString().padLeft(2, '0')}:00–${((h + 1) % 24).toString().padLeft(2, '0')}:00 · ${saat[h]?.i('adisyon') ?? 0} adisyon'),
    ];
    var tepe = 0;
    for (var i = 1; i < n.length; i++) {
      if (n[i].deger > n[tepe].deger) tepe = i;
    }
    return _Bolum(
      baslik: 'Saatlik satış',
      ikon: Icons.schedule_rounded,
      alt: 'En yoğun ${(bas + tepe).toString().padLeft(2, '0')}:00 · dokunun',
      child: SutunGrafik(noktalar: n, yaz: (d) => _tl(d), vurgu: tepe, yukseklik: 150, ozet: 'Saatlik ciro; en yoğun saat ${(bas + tepe)}:00'),
    );
  }
}

class _HaftaninGunu extends StatelessWidget {
  const _HaftaninGunu(this.g);
  final List<Map<String, dynamic>> g;
  @override
  Widget build(BuildContext context) {
    const uzun = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
    final n = [
      for (final (i, x) in g.take(7).indexed)
        Nokta(x.s('gun', Bicim.gunKisa[i]), x.i('ort_ciro_minor').toDouble(), uzun: '${uzun[i]} ortalaması · ${Bicim.ondalik(x.d('ort_adisyon') ?? 0)} adisyon'),
    ];
    if (n.every((x) => x.deger == 0)) {
      return const _Bolum(baslik: 'Haftanın günleri', ikon: Icons.calendar_view_week_rounded, child: BosGrafik());
    }
    var tepe = 0;
    for (var i = 1; i < n.length; i++) {
      if (n[i].deger > n[tepe].deger) tepe = i;
    }
    return _Bolum(
      baslik: 'Haftanın günleri',
      ikon: Icons.calendar_view_week_rounded,
      alt: 'Gün başına ortalama ciro · en iyi ${uzun[tepe].toLowerCase()}',
      child: SutunGrafik(noktalar: n, yaz: (d) => _tl(d), vurgu: tepe, yukseklik: 150, ozet: 'Haftanın günlerine göre ortalama ciro; en iyi ${uzun[tepe]}'),
    );
  }
}

class _Kategoriler extends StatelessWidget {
  const _Kategoriler(this.k);
  final List<Map<String, dynamic>> k;
  @override
  Widget build(BuildContext context) {
    final d = [for (final x in k) if (x.i('tutar_minor') > 0) Dilim(x.s('ad', '—'), x.i('tutar_minor').toDouble())];
    return _Bolum(
      baslik: 'Kategoriler',
      ikon: Icons.donut_large_rounded,
      alt: 'Ciroya göre pay',
      child: d.isEmpty
          ? const BosGrafik(yukseklik: 140, ikon: Icons.donut_large_rounded)
          : HalkaGrafik(dilimler: d, yaz: (x) => _tl(x), ortaBaslik: 'Ciro', renkler: kategoriRenkleri(context.pa, [for (final x in d) x.etiket])),
    );
  }
}

class _PayKarti extends StatelessWidget {
  const _PayKarti(this.baslik, this.ikon, this.satirlar, this.birim);
  final String baslik;
  final IconData ikon;
  final List<Map<String, dynamic>> satirlar;
  final String birim;
  @override
  Widget build(BuildContext context) => _Bolum(
        baslik: baslik,
        ikon: ikon,
        child: PayCubugu(
          dilimler: [for (final x in satirlar) Dilim(x.s('ad', '—'), x.i('tutar_minor').toDouble(), alt: '${Bicim.sayi(x.i('adet'))} $birim')],
          yaz: (x) => _tl(x),
        ),
      );
}

class _Urunler extends StatelessWidget {
  const _Urunler({required this.u, required this.adetle, required this.degisti});
  final Map<String, dynamic> u;
  final bool adetle;
  final ValueChanged<bool> degisti;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final liste = u.l(adetle ? 'adet' : 'ciro');
    final enAz = u.l('en_az');
    final enCok = liste.map((x) => adetle ? x.i('adet') : x.i('ciro_minor')).fold<int>(0, math.max);
    return _Bolum(
      baslik: 'Ürünler',
      ikon: Icons.star_rounded,
      alt: adetle ? 'En çok satılan (adet)' : 'En çok kazandıran (ciro)',
      sag: Row(mainAxisSize: MainAxisSize.min, children: [
        SecimCipi(yazi: 'Ciro', secili: !adetle, onTap: () => degisti(false)),
        const SizedBox(width: 6),
        SecimCipi(yazi: 'Adet', secili: adetle, onTap: () => degisti(true)),
      ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (liste.isEmpty)
          const BosGrafik(yukseklik: 120, ikon: Icons.local_cafe_rounded)
        else
          for (final (i, x) in liste.indexed)
            CubukSatir(
              sira: i + 1,
              ad: x.s('ad', '—'),
              deger: adetle ? '${Bicim.sayi(x.i('adet'))} adet' : _tl(x.i('ciro_minor')),
              alt: adetle ? _tl(x.i('ciro_minor')) : '${Bicim.sayi(x.i('adet'))} adet',
              oran: enCok <= 0 ? 0 : (adetle ? x.i('adet') : x.i('ciro_minor')) / enCok,
            ),
        if (enAz.isNotEmpty) ...[
          const SizedBox(height: 10),
          Divider(height: 1, color: r.kenar),
          const SizedBox(height: 12),
          Row(children: [
            Icon(Icons.south_rounded, size: 15, color: r.silik),
            const SizedBox(width: 6),
            Semantics(header: true, child: Text('En az satanlar', style: TextStyle(color: r.soluk, fontWeight: FontWeight.w700, fontSize: 13))),
          ]),
          const SizedBox(height: 4),
          for (final x in enAz)
            Semantics(
              container: true,
              excludeSemantics: true,
              label: '${x.s('ad')}: ${x.i('adet')} adet, ${_tl(x.i('ciro_minor'))}',
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Expanded(child: Text(x.s('ad', '—'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.metin, fontSize: 13.5))),
                  Text('${Bicim.sayi(x.i('adet'))} adet', style: TextStyle(color: r.silik, fontSize: 12)),
                  SizedBox(
                    width: 78,
                    child: Text(_tl(x.i('ciro_minor')), textAlign: TextAlign.right, style: TextStyle(color: r.metin, fontWeight: FontWeight.w600, fontSize: 13)),
                  ),
                ]),
              ),
            ),
        ],
      ]),
    );
  }
}

class _KarZarar extends StatelessWidget {
  const _KarZarar(this.kz);
  final Map<String, dynamic> kz;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final net = kz.i('net_kar_minor');
    final kar = net >= 0;
    final eksik = kz.i('maliyetsiz_urun');
    final marj = kz.d('net_marj');
    // Özet › Kâr-zarar kartıyla aynı düzen: renkli büyük harf etiket, sayaçlı tutar,
    // marj satırı; ardından şelale ve MiniDeger satırları.
    return _Bolum(
      baslik: 'Kâr-zarar',
      ikon: Icons.trending_up_rounded,
      alt: 'KDV hariç net satıştan net kâra',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(kar ? 'NET KÂR' : 'NET ZARAR', style: TextStyle(color: kar ? r.arti : r.eksi, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .8)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SayacMetin(deger: net, yaz: _tl, stil: gosterim(28, renk: kar ? r.metin : r.eksi)),
        ),
        if (marj != null) Text('Net kâr marjı ${Bicim.yuzde(marj)}', style: TextStyle(color: r.silik, fontSize: 12)),
        const SizedBox(height: 14),
        SelaleGrafik(
          adimlar: [
            SelaleAdim('Net satış', kz.i('net_satis_minor').toDouble(), toplam: true),
            SelaleAdim('Maliyet', kz.i('smm_minor').toDouble()),
            SelaleAdim('Brüt kâr', kz.i('brut_kar_minor').toDouble(), toplam: true),
            SelaleAdim('Fire', kz.i('fire_minor').toDouble()),
            SelaleAdim('Gider', kz.i('gider_minor').toDouble()),
            SelaleAdim(kar ? 'Net kâr' : 'Net zarar', net.toDouble(), toplam: true),
          ],
          yaz: (d) => Bicim.paraKisa(d),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: MiniDeger(ad: 'Net satış', deger: kz.i('net_satis_minor'), alt: 'KDV ${Bicim.paraKisa(kz.i('kdv_minor'))} hariç')),
          Expanded(
            child: MiniDeger(ad: 'Brüt kâr', deger: kz.i('brut_kar_minor'), alt: kz.d('brut_marj') == null ? null : 'Marj ${Bicim.yuzde(kz.d('brut_marj'))}'),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: MiniDeger(ad: 'Maliyet', deger: kz.i('smm_minor'), renk: r.eksi)),
          Expanded(child: MiniDeger(ad: 'Fire + gider', deger: kz.i('fire_minor') + kz.i('gider_minor'), renk: r.eksi)),
        ]),
        if (kz.i('iade_minor') > 0) ...[
          const SizedBox(height: 10),
          Text('Ciro ${_tl(kz.i('ciro_minor'))} − KDV − iade ${_tl(kz.i('iade_minor'))} = net satış', style: TextStyle(color: r.silik, fontSize: 12)),
        ],
        if (eksik > 0) ...[
          const SizedBox(height: 10),
          Text('$eksik satılan ürünün maliyeti girilmemiş; kâr olduğundan yüksek görünebilir.', style: TextStyle(color: r.silik, fontSize: 12)),
        ],
      ]),
    );
  }
}

class _GiderKalemleri extends StatelessWidget {
  const _GiderKalemleri(this.kz);
  final Map<String, dynamic> kz;
  @override
  Widget build(BuildContext context) {
    final l = kz.l('gider_kalemleri');
    final enCok = l.map((x) => x.i('tutar_minor')).fold<int>(0, math.max);
    return _Bolum(
      baslik: 'Gider kalemleri',
      ikon: Icons.receipt_rounded,
      alt: 'Toplam ${_tl(kz.i('gider_minor'))}${kz.i('sabit_gider_minor') > 0 ? ' · sabit ${_tl(kz.i('sabit_gider_minor'))}' : ''}',
      child: l.isEmpty
          ? const BosGrafik(yukseklik: 100, baslik: 'Bu dönemde gider girilmemiş')
          : Column(children: [
              for (final (i, x) in l.indexed)
                CubukSatir(
                  sira: i + 1,
                  ad: x.s('ad', '—'),
                  deger: _tl(x.i('tutar_minor')),
                  alt: Bicim.yuzde(x.d('pay') ?? 0),
                  oran: enCok <= 0 ? 0 : x.i('tutar_minor') / enCok,
                ),
            ]),
    );
  }
}

class _GunlukNet extends StatelessWidget {
  const _GunlukNet(this.g);
  final List<Map<String, dynamic>> g;
  @override
  Widget build(BuildContext context) {
    final artiGun = g.where((x) => x.i('net_minor') > 0).length;
    final eksiGun = g.where((x) => x.i('net_minor') < 0).length;
    final n = [
      for (final x in g)
        Nokta(_tarih(x) == null ? '' : Bicim.gunAyKisa(_tarih(x)!), x.i('net_minor').toDouble(),
            uzun: _tarih(x) == null ? x.s('tarih') : '${Bicim.gunAy(_tarih(x)!)} ${Bicim.gunAdi(_tarih(x)!)}'),
    ];
    return _Bolum(
      baslik: 'Günlük net',
      ikon: Icons.stacked_bar_chart_rounded,
      alt: '$artiGun kârlı · $eksiGun zararlı gün',
      child: n.every((x) => x.deger == 0)
          ? const BosGrafik(yukseklik: 130)
          : ArtiEksiGrafik(noktalar: n, yaz: (d) => _tl(d), yukseklik: 140, ozet: 'Günlük net kâr; $artiGun gün kâr, $eksiGun gün zarar'),
    );
  }
}

class _Personel extends StatelessWidget {
  const _Personel(this.p);
  final List<Map<String, dynamic>> p;
  @override
  Widget build(BuildContext context) {
    final enCok = p.map((x) => x.i('satis_minor')).fold<int>(0, math.max);
    return _Bolum(
      baslik: 'Personel satışları',
      ikon: Icons.leaderboard_rounded,
      child: Column(children: [
        for (final (i, x) in p.indexed)
          CubukSatir(
            sira: i + 1,
            ad: x.s('ad', '—'),
            deger: _tl(x.i('satis_minor')),
            alt: '${Bicim.sayi(x.i('adisyon'))} adisyon',
            oran: enCok <= 0 ? 0 : x.i('satis_minor') / enCok,
          ),
      ]),
    );
  }
}

class _Fire extends StatelessWidget {
  const _Fire(this.f);
  final List<Map<String, dynamic>> f;
  @override
  Widget build(BuildContext context) {
    final enCok = f.map((x) => x.i('tutar_minor')).fold<int>(0, math.max);
    final toplam = f.fold<int>(0, (a, x) => a + x.i('tutar_minor'));
    return _Bolum(
      baslik: 'Fire sebepleri',
      ikon: Icons.delete_sweep_rounded,
      alt: 'Toplam ${_tl(toplam)}',
      child: Column(children: [
        for (final (i, x) in f.indexed)
          CubukSatir(
            sira: i + 1,
            ad: x.s('ad', '—'),
            deger: _tl(x.i('tutar_minor')),
            alt: '${Bicim.sayi(x.i('adet'))} kez',
            oran: enCok <= 0 ? 0 : x.i('tutar_minor') / enCok,
          ),
      ]),
    );
  }
}

/* ───────────────────────── Türe özel panel ───────────────────────── */

class _OzelPanel extends StatelessWidget {
  const _OzelPanel(this.p);
  final Map<String, dynamic> p;

  static IconData _ikon(String a) => switch (a) {
        'servis' => Icons.room_service_rounded,
        'masalar' => Icons.table_restaurant_rounded,
        'self' => Icons.storefront_rounded,
        'boy' => Icons.local_cafe_rounded,
        'tezgah-iptal' => Icons.remove_shopping_cart_rounded,
        'kar-urun' => Icons.trending_up_rounded,
        'dusuk-marj' => Icons.warning_amber_rounded,
        'olu-stok' => Icons.inventory_2_rounded,
        'ozel-siparis' => Icons.cake_rounded,
        'oyun' => Icons.sports_esports_rounded,
        'istasyon' => Icons.videogame_asset_rounded,
        _ => Icons.insights_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final tip = p.s('tip');
    final satirlar = p.l('satirlar');
    final ikon = _ikon(p.s('anahtar'));
    // KPI paneli Özet'teki gibi kartsız: ikonlu başlık + KPI kutuları.
    if (tip == 'kpi' && p.l('kpi').isNotEmpty) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        BolumBasligi(p.s('baslik', 'Panel'), ikon: ikon, alt: p.s('aciklama').isEmpty ? null : p.s('aciklama')),
        KpiDuzeni([for (final x in p.l('kpi')) Kpi(x.s('ad', '—'), 0, (_) => x.s('deger', '—'), ikon)]),
      ]);
    }
    Widget govde;
    switch (tip) {
      case 'cubuk':
        final enCok = satirlar.map((x) => x.i('deger_minor')).fold<int>(0, math.max);
        govde = Column(children: [
          for (final (i, x) in satirlar.indexed)
            _AltliCubuk(
              sira: i + 1,
              ad: x.s('ad', '—'),
              deger: x['deger_minor'] is num ? _tl(x.i('deger_minor')) : x.s('deger', '—'),
              alt: x.s('alt'),
              oran: enCok <= 0 ? 0 : x.i('deger_minor') / enCok,
            ),
        ]);
      default:
        govde = Column(children: [
          for (final (i, x) in satirlar.indexed) ...[
            if (i > 0) Divider(height: 1, color: r.kenar),
            Semantics(
              container: true,
              excludeSemantics: true,
              label: '${x.s('ad')}: ${x['deger_minor'] is num ? _tl(x.i('deger_minor')) : x.s('deger')}${x.s('alt').isNotEmpty ? ', ${x.s('alt')}' : ''}',
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(x.s('ad', '—'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.metin, fontWeight: FontWeight.w600, fontSize: 13.5)),
                      if (x.s('alt').isNotEmpty) Text(x.s('alt'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.silik, fontSize: 12)),
                    ]),
                  ),
                  const SizedBox(width: 10),
                  Text(x['deger_minor'] is num ? _tl(x.i('deger_minor')) : x.s('deger', '—'),
                      style: TextStyle(color: r.metin, fontWeight: FontWeight.w700, fontSize: 13.5)),
                ]),
              ),
            ),
          ],
        ]);
    }
    final bos = tip == 'kpi' ? p.l('kpi').isEmpty : satirlar.isEmpty;
    return _Bolum(
      baslik: p.s('baslik', 'Panel'),
      ikon: ikon,
      alt: p.s('aciklama').isEmpty ? null : p.s('aciklama'),
      child: bos ? const BosGrafik(yukseklik: 90) : govde,
    );
  }
}

/// Yatay çubuk satırı, alt açıklaması adın altında (uzun "12 adisyon · ort. 48 dk" metinleri için).
class _AltliCubuk extends StatelessWidget {
  const _AltliCubuk({required this.sira, required this.ad, required this.deger, required this.alt, required this.oran});
  final int sira;
  final String ad;
  final String deger;
  final String alt;
  final double oran;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '$sira. $ad, $deger${alt.isNotEmpty ? ', $alt' : ''}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 22, child: Text('$sira', style: TextStyle(color: r.silik, fontWeight: FontWeight.w700, fontSize: 12.5))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.metin, fontWeight: FontWeight.w600, fontSize: 13.5)),
                if (alt.isNotEmpty) Text(alt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.silik, fontSize: 11.5)),
              ]),
            ),
            const SizedBox(width: 8),
            Text(deger, style: TextStyle(color: r.metin, fontWeight: FontWeight.w700, fontSize: 13.5)),
          ]),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 22),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: Stack(children: [
                Container(height: 6, color: r.ic),
                FractionallySizedBox(
                  widthFactor: oran.clamp(0.0, 1.0),
                  child: Container(height: 6, decoration: const BoxDecoration(gradient: LinearGradient(colors: [Marka.mor, Marka.mavi]))),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/* ───────────────────────── İskelet ───────────────────────── */

class _AnalizIskelet extends StatelessWidget {
  const _AnalizIskelet();
  @override
  Widget build(BuildContext context) {
    Widget ikili(double h) => Row(children: [Expanded(child: Iskelet(yukseklik: h)), const SizedBox(width: 10), Expanded(child: Iskelet(yukseklik: h))]);
    return Semantics(
      label: 'Analiz yükleniyor',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ikili(100),
        const SizedBox(height: 10),
        ikili(100),
        const SizedBox(height: 10),
        ikili(100),
        const SizedBox(height: 14),
        const Iskelet(yukseklik: 250),
        const SizedBox(height: 14),
        const Iskelet(yukseklik: 210),
      ]),
    );
  }
}

/* ───────────────────────── Giriş kartları ───────────────────────── */

/// Raporlar sekmesinin başındaki büyük giriş kartı.
class AnalizGirisKarti extends StatelessWidget {
  const AnalizGirisKarti({super.key, required this.onTap, this.kucuk = false});
  final VoidCallback onTap;

  /// true: Özet'teki sade tek satır.
  final bool kucuk;

  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    if (kucuk) {
      return PaKart(
        onTap: onTap,
        etiket: 'Analiz panosu: trend, kâr-zarar ve ürün grafikleri',
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(gradient: Marka.grad, borderRadius: Marka.yaricap),
            child: const Icon(Icons.insights_rounded, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Analiz panosu', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5, color: r.metin)),
              Text('Trend, kâr-zarar, saat ve ürün grafikleri', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: r.silik)),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, color: r.silik),
        ]),
      );
    }
    return Basilir(
      onTap: onTap,
      etiket: 'Analiz panosu: grafikli, işletmenize özel. Açmak için dokunun',
      olcek: .98,
      child: Container(
        decoration: BoxDecoration(gradient: Marka.geceGrad, borderRadius: Marka.yaricap),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          // Sağda sakin, süs amaçlı mini sütunlar (veri değil).
          Positioned(
            right: 54,
            bottom: 0,
            top: 14,
            child: ExcludeSemantics(
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (final (i, h) in const [.35, .55, .42, .7, .62, .9].indexed)
                  Container(
                    width: 7,
                    margin: const EdgeInsets.only(left: 4),
                    child: FractionallySizedBox(
                      heightFactor: h,
                      child: Container(
                        decoration: BoxDecoration(
                          color: (i == 5 ? Marka.gok : Colors.white).withValues(alpha: i == 5 ? .75 : .16),
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), borderRadius: Marka.yaricap, border: Border.all(color: Colors.white.withValues(alpha: .2))),
                child: const Icon(Icons.insights_rounded, color: Colors.white, size: 23),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Analiz panosu', style: gosterim(17, renk: Colors.white)),
                  const SizedBox(height: 2),
                  Text('Grafikli, işletmenize özel',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: .75), fontSize: 12.5, height: 1.3)),
                ]),
              ),
              const SizedBox(width: 8),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: Colors.white, borderRadius: Marka.yaricap),
                child: const Icon(Icons.arrow_forward_rounded, color: Marka.mor, size: 19),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
