import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/hareket.dart';
import '../../core/api.dart';
import '../../core/bicim.dart';
import '../../core/durum.dart';
import '../../core/tema.dart';
import '../../ortak/form.dart';
import '../../ortak/grafik.dart';
import '../../ortak/ortak.dart';
import '../kabuk.dart' show git;
import 'fatura_ekle.dart';
import 'faturalar.dart';
import 'stok.dart';
import 'tedarik_ortak.dart';
import 'tedarikciler.dart';

/// STOK & TEDARİK MERKEZİ: GET /api/v1/tedarik/ozet
/// Bu ay alış + 6 aylık çubuk, borç/gecikme/kritik stok/stok değeri,
/// vadesi yaklaşan, son faturalar, kritik stok, borçlu tedarikçiler, depolar.
class TedarikMerkezi extends StatefulWidget {
  const TedarikMerkezi({super.key});
  @override
  State<TedarikMerkezi> createState() => _TedarikMerkeziState();
}

class _TedarikMerkeziState extends State<TedarikMerkezi> {
  static const _yol = '/api/v1/tedarik/ozet';
  Map<String, dynamic>? _v;
  Object? _hata;

  @override
  void initState() {
    super.initState();
    final o = Api.sonYanit(_yol);
    if (o is Map) _v = Map<String, dynamic>.from(o);
    TedarikDurum.tazele.addListener(_yukle);
    TedarikDurum.durum.addListener(_durumDegisti);
    _yukle();
    TedarikDurum.yukle();
  }

  @override
  void dispose() {
    TedarikDurum.tazele.removeListener(_yukle);
    TedarikDurum.durum.removeListener(_durumDegisti);
    super.dispose();
  }

  void _durumDegisti() {
    if (mounted) setState(() {});
  }

  Future<void> _yukle() async {
    setState(() => _hata = null);
    try {
      final r = await Uyg.api.get(_yol);
      if (!mounted) return;
      setState(() => _v = r is Map ? Map<String, dynamic>.from(r) : {});
    } catch (e) {
      if (!mounted) return;
      setState(() => _hata = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    return PaSayfa(
      baslik: 'Stok & Tedarik',
      alt: 'Alış faturaları, tedarikçi borçları, stok',
      geri: true,
      yenile: () async {
        await Future.wait([_yukle(), TedarikDurum.yukle()]);
      },
      children: [
        if (v == null && _hata != null)
          PaKart(
            child: _hata is ApiHata && ((_hata as ApiHata).kod == 404 || (_hata as ApiHata).yetkiYok)
                ? BosDurum(
                    baslik: (_hata as ApiHata).yetkiYok ? 'Bu bölümü görme yetkiniz yok' : 'Stok eklentisi işletmenizde açık değil',
                    mesaj: 'İşletme sahibi panelden açabilir.',
                    ikon: Icons.extension_off_rounded,
                  )
                : HataDurum(hata: _hata!, yenile: _yukle),
          )
        else if (v == null)
          const Column(children: [
            Iskelet(yukseklik: 200),
            SizedBox(height: 14),
            Iskelet(yukseklik: 54),
            SizedBox(height: 14),
            Iskelet(yukseklik: 220),
          ])
        else
          ..._govde(context, v),
      ],
    );
  }

  List<Widget> _govde(BuildContext context, Map<String, dynamic> v) {
    final r = context.pa;
    final k = v.m('kpi');
    final vade = v.l('vade');
    final son = v.l('son');
    final kritik = v.l('kritik');
    final borclular = v.l('borclular');
    final depolar = v.l('depolar');
    var sira = 0;
    Widget b(Widget w) => Padding(padding: const EdgeInsets.only(bottom: 14), child: Belirme(sira: sira++, child: w));
    Widget tumu(VoidCallback f) => PaMetinDugme(yazi: 'Tümü', sonIkon: Icons.chevron_right_rounded, kucuk: true, onTap: f);
    final gecikmisAdet = vade.where((f) => f.s('durum') == 'gecikti').length;

    return [
      if (_hata != null)
        b(BilgiNotu('Güncellenemedi: ${_hata is ApiHata ? (_hata as ApiHata).mesaj : _hata}', ikon: Icons.wifi_off_rounded, renk: r.eksi)),
      b(_AlisKapagi(k: k, aylar: v.l('aylar'))),
      b(_HizliEylemler(yaz: TedarikDurum.yaz)),
      b(LayoutBuilder(builder: (_, c) {
        const ara = 10.0;
        final sutun = c.maxWidth >= 600 ? 4 : 2;
        final w = (c.maxWidth - ara * (sutun - 1)) / sutun;
        final kartlar = [
          _KpiKutu(
            ikon: Icons.account_balance_wallet_rounded,
            ad: 'Açık borç',
            deger: Bicim.para(k.i('acik_minor'), tam: true),
            alt: k.i('irsaliye') > 0 ? '${k.i('irsaliye')} irsaliye faturasız' : 'Ödenmemiş faturalar',
            onTap: () => git(context, const FaturalarEkrani(durum: 'acik')),
          ),
          _KpiKutu(
            ikon: Icons.error_rounded,
            ad: 'Vadesi geçmiş',
            deger: Bicim.para(k.i('gecikmis_minor'), tam: true),
            alt: k.i('gecikmis_minor') > 0 ? (gecikmisAdet > 0 ? '$gecikmisAdet fatura gecikti' : 'Ödeme bekliyor') : 'Gecikme yok',
            kotu: k.i('gecikmis_minor') > 0,
            onTap: () => git(context, const FaturalarEkrani(durum: 'gecikti')),
          ),
          _KpiKutu(
            ikon: Icons.inventory_2_rounded,
            ad: 'Kritik stok',
            deger: Bicim.sayi(k.i('kritik')),
            alt: '${k.i('dusuk')} kalem düşük',
            kotu: k.i('kritik') > 0,
            onTap: () => git(context, const StokEkrani(uyari: true)),
          ),
          _KpiKutu(
            ikon: Icons.warehouse_rounded,
            ad: 'Stok değeri',
            deger: Bicim.para(k.i('stok_deger_minor'), tam: true),
            alt: '${depolar.length} depo',
            onTap: () => git(context, const StokEkrani()),
          ),
        ];
        return Wrap(spacing: ara, runSpacing: ara, children: [for (final x in kartlar) SizedBox(width: w, child: x)]);
      })),
      if (vade.isNotEmpty)
        b(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          BolumBasligi(
            'Vadesi yaklaşan / geçen',
            ikon: Icons.event_busy_rounded,
            alt: '7 gün içinde ya da gecikmiş',
            sag: tumu(() => git(context, const FaturalarEkrani(durum: 'acik'))),
          ),
          for (final f in vade.take(6)) Padding(padding: const EdgeInsets.only(bottom: 8), child: FaturaKarti(f)),
        ])),
      b(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        BolumBasligi('Son faturalar', ikon: Icons.receipt_long_rounded, sag: tumu(() => git(context, const FaturalarEkrani()))),
        if (son.isEmpty)
          PaKart(
            child: BosDurum(
              baslik: 'Henüz alış faturası yok',
              mesaj: TedarikDurum.yaz ? 'İlk faturanızı fotoğrafını çekerek ekleyin.' : null,
              ikon: Icons.receipt_long_rounded,
            ),
          ),
        for (final f in son) Padding(padding: const EdgeInsets.only(bottom: 8), child: FaturaKarti(f)),
      ])),
      if (kritik.isNotEmpty)
        b(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          BolumBasligi(
            'Kritik stok',
            ikon: Icons.warning_amber_rounded,
            alt: '${k.i('kritik')} kritik · ${k.i('dusuk')} düşük',
            sag: tumu(() => git(context, const StokEkrani(uyari: true))),
          ),
          SatirGrubu([for (final s in kritik) StokSatiri(s)]),
        ])),
      if (borclular.isNotEmpty)
        b(PaKart(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            BolumBasligi('En çok borçlu olunan', ikon: Icons.storefront_rounded, sag: tumu(() => git(context, const TedarikcilerEkrani()))),
            for (final (i, t) in borclular.indexed)
              Basilir(
                onTap: () => git(context, TedarikciDetayEkrani(id: t.i('id'), ad: t.s('ad'))),
                olcek: .98,
                child: CubukSatir(
                  sira: i + 1,
                  ad: t.s('ad'),
                  deger: Bicim.para(t.i('kalan_minor'), tam: true),
                  alt: t.i('gecikmis_minor') > 0 ? '${Bicim.paraKisa(t.i('gecikmis_minor'))} gecikti' : null,
                  oran: t.i('kalan_minor') / math.max(1, borclular.map((e) => e.i('kalan_minor')).reduce(math.max)),
                  renk: t.i('gecikmis_minor') > 0 ? Marka.gul : Marka.mor,
                ),
              ),
          ]),
        )),
      if (depolar.isNotEmpty)
        b(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const BolumBasligi('Depolar', ikon: Icons.warehouse_rounded, alt: 'Stok değeri son alış fiyatıyla'),
          SatirGrubu([
            for (final d in depolar)
              Satir(
                baslik: d.s('ad'),
                alt: '${Bicim.sayi(d.i('kalem'))} kalem',
                ikon: Icons.warehouse_rounded,
                ikonRenk: Marka.mavi,
                sag: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(Bicim.para(d.i('deger_minor'), tam: true), style: gosterim(15, renk: r.metin)),
                  Icon(Icons.chevron_right_rounded, color: r.silik),
                ]),
                onTap: () => git(context, StokEkrani(depo: d.i('id'))),
              ),
          ]),
        ])),
    ];
  }
}

/// Lacivert kapak: bu ay alış + 6 aylık çubuk grafik.
class _AlisKapagi extends StatelessWidget {
  const _AlisKapagi({required this.k, required this.aylar});
  final Map<String, dynamic> k;
  final List<Map<String, dynamic>> aylar;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    const beyaz70 = Color(0xB3FFFFFF);
    final degerler = [for (final a in aylar) a.i('tutar_minor').toDouble()];
    final onceki = degerler.length >= 2 ? degerler[degerler.length - 2] : 0.0;
    final buAy = k.i('bu_ay_minor');
    final degisim = onceki > 0 ? double.parse(((buAy - onceki) * 100 / onceki).toStringAsFixed(1)) : null;
    return Semantics(
      container: true,
      label: 'Bu ay alış ${Bicim.para(buAy)}, ${k.i('bu_ay_adet')} fatura',
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        decoration: BoxDecoration(gradient: Marka.geceGrad, borderRadius: Marka.yaricap, border: r.koyu ? Border.all(color: r.kenar) : null),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.shopping_cart_rounded, color: Marka.gok, size: 18),
            const SizedBox(width: 6),
            const Expanded(child: Text('Bu ay alış', style: TextStyle(color: beyaz70, fontSize: 13, fontWeight: FontWeight.w500))),
            DegisimRozeti(degisim, tersi: true, koyuZemin: true),
          ]),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: SayacMetin(deger: buAy, yaz: (n) => Bicim.para(n, tam: true), stil: gosterim(34, renk: Colors.white)),
          ),
          Text(
            '${k.i('bu_ay_adet')} fatura · ${k.i('tedarikci')} tedarikçi${onceki > 0 ? ' · geçen ay ${Bicim.paraKisa(onceki)}' : ''}',
            style: const TextStyle(color: beyaz70, fontSize: 12.5),
          ),
          if (aylar.isNotEmpty) ...[
            const SizedBox(height: 14),
            ExcludeSemantics(
              child: SizedBox(
                height: 96,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: Hareket.kapali(context) ? 1 : 0, end: 1),
                  duration: const Duration(milliseconds: 600),
                  curve: Hareket.giris,
                  builder: (_, t, _) => CustomPaint(
                    size: Size.infinite,
                    painter: _AyCubugu(
                      degerler: degerler,
                      etiketler: [for (final a in aylar) a.s('ay')],
                      t: t,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

class _AyCubugu extends CustomPainter {
  _AyCubugu({required this.degerler, required this.etiketler, required this.t});
  final List<double> degerler;
  final List<String> etiketler;
  final double t;

  @override
  void paint(Canvas c, Size s) {
    final n = degerler.length;
    if (n == 0) return;
    const altPay = 18.0, ustPay = 16.0;
    final enBuyuk = degerler.fold<double>(0, math.max);
    final h = s.height - altPay - ustPay;
    final adim = s.width / n;
    final w = math.min(34.0, adim * .56);
    for (var i = 0; i < n; i++) {
      final son = i == n - 1;
      final x = adim * i + (adim - w) / 2;
      final bh = enBuyuk <= 0 ? 0.0 : math.max(3.0, h * degerler[i] / enBuyuk * t);
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(x, ustPay + h - bh, w, bh),
        topLeft: const Radius.circular(5),
        topRight: const Radius.circular(5),
        bottomLeft: const Radius.circular(2),
        bottomRight: const Radius.circular(2),
      );
      final p = Paint();
      if (son) {
        p.shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Marka.gok, Marka.mavi]).createShader(rect.outerRect);
      } else {
        p.color = Colors.white.withValues(alpha: .16);
      }
      c.drawRRect(rect, p);
      // Ay etiketi
      final tp = TextPainter(
        text: TextSpan(
          text: etiketler[i],
          style: TextStyle(fontFamily: 'Poppins', fontSize: 11, color: Colors.white.withValues(alpha: son ? .95 : .6), fontWeight: son ? FontWeight.w600 : FontWeight.w400),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(c, Offset(adim * i + (adim - tp.width) / 2, s.height - tp.height));
      // Son ayın değeri çubuğun üstünde
      if (son && degerler[i] > 0 && t > .9) {
        final dp = TextPainter(
          text: TextSpan(text: Bicim.paraKisa(degerler[i]), style: const TextStyle(fontFamily: 'Poppins', fontSize: 10.5, color: Colors.white, fontWeight: FontWeight.w700)),
          textDirection: TextDirection.ltr,
        )..layout();
        final dx = (adim * i + (adim - dp.width) / 2).clamp(0.0, s.width - dp.width);
        dp.paint(c, Offset(dx, ustPay + h - bh - dp.height - 2));
      }
    }
  }

  @override
  bool shouldRepaint(_AyCubugu o) => o.t != t || o.degerler != degerler;
}

class _HizliEylemler extends StatelessWidget {
  const _HizliEylemler({required this.yaz});
  final bool yaz;
  @override
  Widget build(BuildContext context) {
    final eylemler = <(IconData, String, Widget)>[
      (Icons.receipt_long_rounded, 'Faturalar', const FaturalarEkrani()),
      (Icons.storefront_rounded, 'Tedarikçiler', const TedarikcilerEkrani()),
      (Icons.inventory_2_rounded, 'Stok', const StokEkrani()),
      (Icons.swap_horiz_rounded, 'Transferler', const TransferlerEkrani()),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (yaz) ...[
        GradDugme(yazi: 'Fatura ekle', ikon: Icons.document_scanner_rounded, onTap: () => faturaEkleBaslat(context)),
        const SizedBox(height: 10),
      ],
      Row(children: [
        for (final (i, (ikon, ad, sayfa)) in eylemler.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: _EylemKutusu(ikon: ikon, ad: ad, onTap: () => git(context, sayfa))),
        ],
      ]),
    ]);
  }
}

class _EylemKutusu extends StatelessWidget {
  const _EylemKutusu({required this.ikon, required this.ad, required this.onTap});
  final IconData ikon;
  final String ad;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    return Basilir(
      onTap: onTap,
      etiket: ad,
      child: Container(
        height: 74,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        decoration: BoxDecoration(color: r.kart, borderRadius: Marka.yaricap, border: Border.all(color: r.kenar)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(ikon, color: r.birincil, size: 22),
          const SizedBox(height: 6),
          FittedBox(fit: BoxFit.scaleDown, child: Text(ad, maxLines: 1, style: TextStyle(color: r.metin, fontSize: 12, fontWeight: FontWeight.w600))),
        ]),
      ),
    );
  }
}

class _KpiKutu extends StatelessWidget {
  const _KpiKutu({required this.ikon, required this.ad, required this.deger, this.alt, this.kotu = false, this.onTap});
  final IconData ikon;
  final String ad;
  final String deger;
  final String? alt;
  final bool kotu;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final r = context.pa;
    final renk = kotu ? r.eksi : r.birincil;
    return PaKart(
      padding: const EdgeInsets.all(14),
      etiket: '$ad: $deger${alt != null ? ', $alt' : ''}',
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 74),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(ikon, size: 17, color: renk),
            const SizedBox(width: 6),
            Expanded(child: Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.soluk, fontSize: 12.5, fontWeight: FontWeight.w600))),
          ]),
          const SizedBox(height: 8),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(deger, style: gosterim(21, renk: kotu ? r.eksi : r.metin))),
          if (alt != null) ...[
            const SizedBox(height: 2),
            Text(alt!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.silik, fontSize: 11.5)),
          ],
        ]),
      ),
    );
  }
}

/* ═════════════════════════ Giriş kartları ═════════════════════════ */

/// Daha fazla sekmesindeki belirgin giriş kartı (bölüm görünürse).
class TedarikGirisKarti extends StatelessWidget {
  const TedarikGirisKarti({super.key});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: TedarikDurum.durum,
      builder: (context, d, _) {
        if (d == null) return const SizedBox.shrink();
        final r = context.pa;
        final o = Api.sonYanit('/api/v1/tedarik/ozet');
        final k = o is Map ? Map<String, dynamic>.from(o).m('kpi') : const <String, dynamic>{};
        final gec = k.i('gecikmis_minor');
        final parcalar = k.isEmpty
            ? <(String, bool)>[('Alış faturaları, tedarikçi borçları, stok', false)]
            : <(String, bool)>[
                ('Açık borç ${Bicim.paraKisa(k.i('acik_minor'))}', false),
                if (gec > 0) ('${Bicim.paraKisa(gec)} gecikti', true),
                if (k.i('kritik') > 0) ('${k.i('kritik')} kritik stok', false),
              ];
        final alt = parcalar.map((e) => e.$1).join(' · ');
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Container(
            decoration: BoxDecoration(color: r.kart, borderRadius: Marka.yaricap, border: Border.all(color: r.kenar)),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              Basilir(
                onTap: () => git(context, const TedarikMerkezi()),
                olcek: .98,
                etiket: 'Stok ve Tedarik. $alt',
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
                  child: Row(children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(gradient: Marka.grad, borderRadius: Marka.yaricap),
                      child: const Icon(Icons.local_shipping_rounded, color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Stok & Tedarik', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: r.metin)),
                        Text.rich(
                          TextSpan(children: [
                            for (final (i, (y, kotu)) in parcalar.indexed) ...[
                              if (i > 0) const TextSpan(text: ' · '),
                              TextSpan(text: y, style: kotu ? TextStyle(color: r.eksi, fontWeight: FontWeight.w600) : null),
                            ],
                          ]),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: r.silik),
                        ),
                      ]),
                    ),
                    Icon(Icons.chevron_right_rounded, color: r.silik),
                  ]),
                ),
              ),
              if (d.b('yaz')) ...[
                Divider(height: 1, color: r.kenar),
                Basilir(
                  onTap: () => faturaEkleBaslat(context),
                  olcek: .98,
                  etiket: 'Fatura ekle',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(children: [
                      Icon(Icons.document_scanner_rounded, color: r.birincil, size: 20),
                      const SizedBox(width: 10),
                      Expanded(child: Text('Fatura ekle', style: TextStyle(color: r.birincil, fontWeight: FontWeight.w600, fontSize: 14))),
                      Text(d.b('okuma') ? 'Fotoğrafla okut' : 'Elle gir', style: TextStyle(color: r.silik, fontSize: 12)),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
        );
      },
    );
  }
}

/// Özet sekmesindeki kompakt kart: açık borç, gecikmiş, kritik stok.
/// Veri [yukle] ile (Özet ekranı yenilenirken) çekilir; kart yalnız çizer.
class TedarikOzetKarti extends StatefulWidget {
  const TedarikOzetKarti({super.key});

  static const _yol = '/api/v1/tedarik/ozet';
  static final _kpi = ValueNotifier<Map<String, dynamic>?>(null);
  static bool _suruyor = false;

  static Map<String, dynamic>? _onbellek() {
    final o = Api.sonYanit(_yol);
    return o is Map ? Map<String, dynamic>.from(o).m('kpi') : null;
  }

  /// Yetkiyi ve özet KPI'larını tazeler (bölüm gizliyse yalnız yetki).
  static Future<void> yukle() async {
    if (_suruyor) return;
    _suruyor = true;
    try {
      await TedarikDurum.yukle();
      if (!TedarikDurum.gorunur) return;
      final r = await Uyg.api.get(_yol);
      if (r is Map) _kpi.value = Map<String, dynamic>.from(r).m('kpi');
    } catch (_) {
    } finally {
      _suruyor = false;
    }
  }

  @override
  State<TedarikOzetKarti> createState() => _TedarikOzetKartiState();
}

class _TedarikOzetKartiState extends State<TedarikOzetKarti> {
  Map<String, dynamic>? get _k => TedarikOzetKarti._kpi.value ?? TedarikOzetKarti._onbellek();

  @override
  void initState() {
    super.initState();
    TedarikOzetKarti._kpi.addListener(_degisti);
    TedarikDurum.durum.addListener(_degisti);
  }

  @override
  void dispose() {
    TedarikOzetKarti._kpi.removeListener(_degisti);
    TedarikDurum.durum.removeListener(_degisti);
    super.dispose();
  }

  void _degisti() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final k = _k;
    if (!TedarikDurum.gorunur || k == null) return const SizedBox.shrink();
    final r = context.pa;
    final gec = k.i('gecikmis_minor');
    Widget deger(String ad, String d, {Color? renk}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: r.silik, fontSize: 11.5)),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(d, style: gosterim(16.5, renk: renk ?? r.metin))),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: PaKart(
        onTap: () => git(context, const TedarikMerkezi()),
        etiket: 'Stok ve tedarik: açık borç ${Bicim.para(k.i('acik_minor'))}, gecikmiş ${Bicim.para(gec)}, ${k.i('kritik')} kritik stok',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          BolumBasligi(
            'Stok & Tedarik',
            ikon: Icons.local_shipping_rounded,
            alt: 'Bu ay ${Bicim.paraKisa(k.i('bu_ay_minor'))} alış · ${k.i('bu_ay_adet')} fatura',
            sag: Icon(Icons.chevron_right_rounded, color: r.silik),
          ),
          Row(children: [
            deger('Açık borç', Bicim.para(k.i('acik_minor'), tam: true)),
            deger('Vadesi geçmiş', Bicim.para(gec, tam: true), renk: gec > 0 ? r.eksi : null),
            deger('Kritik stok', Bicim.sayi(k.i('kritik')), renk: k.i('kritik') > 0 ? r.uyari : null),
          ]),
        ]),
      ),
    );
  }
}
