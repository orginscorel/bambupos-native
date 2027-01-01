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
import '../../ortak/ust_serit.dart' show KapakKutusu;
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
    Widget ayrac() => Divider(height: 1, color: r.kenar);
    final gecikmisAdet = vade.where((f) => f.s('durum') == 'gecikti').length;

    return [
      if (_hata != null)
        b(BilgiNotu('Güncellenemedi: ${_hata is ApiHata ? (_hata as ApiHata).mesaj : _hata}', ikon: Icons.wifi_off_rounded, renk: r.eksi)),
      b(_AlisKapagi(k: k, aylar: v.l('aylar'), gecikmisAdet: gecikmisAdet)),
      if (TedarikDurum.yaz)
        b(Row(children: [
          Expanded(child: GradDugme(yazi: 'Fatura ekle', ikon: Icons.document_scanner_rounded, onTap: () => faturaEkleBaslat(context))),
          if (TedarikDurum.durum.value?.b('islem') ?? false) ...[
            const SizedBox(width: 10),
            Expanded(child: YumusakDugme(yazi: 'Stok işlemi', ikon: Icons.playlist_add_check_rounded, yukseklik: 54, onTap: () => git(context, const StokEkrani()))),
          ],
        ])),
      b(IkiliIzgara(children: [
        BaglantiKutusu(
          ikon: Icons.receipt_long_rounded,
          ad: 'Faturalar',
          alt: k.i('irsaliye') > 0 ? '${k.i('irsaliye')} irsaliye bekliyor' : '${k.i('bu_ay_adet')} bu ay',
          renk: Marka.mor,
          onTap: () => git(context, const FaturalarEkrani()),
        ),
        BaglantiKutusu(
          ikon: Icons.storefront_rounded,
          ad: 'Tedarikçiler',
          alt: '${k.i('tedarikci')} tedarikçi',
          renk: Marka.kehribar,
          onTap: () => git(context, const TedarikcilerEkrani()),
        ),
        BaglantiKutusu(
          ikon: Icons.inventory_2_rounded,
          ad: 'Stok',
          alt: 'Değer ${Bicim.paraKisa(k.i('stok_deger_minor'))}',
          renk: Marka.zumrut,
          onTap: () => git(context, const StokEkrani()),
        ),
        BaglantiKutusu(
          ikon: Icons.swap_horiz_rounded,
          ad: 'Transferler',
          alt: '${depolar.length} depo arası',
          renk: Marka.mavi,
          onTap: () => git(context, const TransferlerEkrani()),
        ),
      ])),
      if (vade.isNotEmpty)
        b(PaKart(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            BolumBasligi(
              'Vadesi yaklaşan / geçen',
              ikon: Icons.event_busy_rounded,
              alt: '7 gün içinde ya da gecikmiş',
              sag: tumu(() => git(context, const FaturalarEkrani(durum: 'acik'))),
            ),
            for (final (i, f) in vade.take(6).indexed) ...[if (i > 0) ayrac(), FaturaKarti(f, gruplu: true)],
          ]),
        )),
      b(PaKart(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          BolumBasligi('Son faturalar', ikon: Icons.receipt_long_rounded, sag: tumu(() => git(context, const FaturalarEkrani()))),
          if (son.isEmpty)
            BosDurum(
              baslik: 'Henüz alış faturası yok',
              mesaj: TedarikDurum.yaz ? 'İlk faturanızı fotoğrafını çekerek ekleyin.' : null,
              ikon: Icons.receipt_long_rounded,
            ),
          for (final (i, f) in son.indexed) ...[if (i > 0) ayrac(), FaturaKarti(f, gruplu: true)],
        ]),
      )),
      if (kritik.isNotEmpty)
        b(PaKart(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            BolumBasligi(
              'Kritik stok',
              ikon: Icons.warning_amber_rounded,
              alt: '${k.i('kritik')} kritik · ${k.i('dusuk')} düşük',
              sag: tumu(() => git(context, const StokEkrani(uyari: true))),
            ),
            for (final (i, s) in kritik.indexed) ...[if (i > 0) ayrac(), StokSatiri(s, gruplu: true)],
          ]),
        )),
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
        b(PaKart(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const BolumBasligi('Depolar', ikon: Icons.warehouse_rounded, alt: 'Stok değeri son alış fiyatıyla'),
            for (final (i, d) in depolar.indexed) ...[
              if (i > 0) ayrac(),
              Basilir(
                onTap: () => git(context, StokEkrani(depo: d.i('id'))),
                olcek: .98,
                etiket: '${d.s('ad')}, ${Bicim.para(d.i('deger_minor'))}',
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: Marka.mavi.withValues(alpha: r.koyu ? .22 : .1), borderRadius: Marka.yaricap),
                      child: const Icon(Icons.warehouse_rounded, size: 20, color: Marka.mavi),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(d.s('ad'), style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: r.metin)),
                        Text('${Bicim.sayi(d.i('kalem'))} kalem', style: TextStyle(fontSize: 12.5, color: r.silik)),
                      ]),
                    ),
                    Text(Bicim.para(d.i('deger_minor'), tam: true), style: gosterim(15, renk: r.metin)),
                    Icon(Icons.chevron_right_rounded, color: r.silik),
                  ]),
                ),
              ),
            ],
          ]),
        )),
    ];
  }
}

/// Lacivert kapak (Özet kapağının dili): BU AY ALIŞ + 6 aylık çubuk +
/// yarı saydam gösterge kutuları (açık borç · vadesi geçmiş · kritik stok).
class _AlisKapagi extends StatelessWidget {
  const _AlisKapagi({required this.k, required this.aylar, required this.gecikmisAdet});
  final Map<String, dynamic> k;
  final List<Map<String, dynamic>> aylar;
  final int gecikmisAdet;
  @override
  Widget build(BuildContext context) {
    final beyaz70 = Colors.white.withValues(alpha: .72);
    final degerler = [for (final a in aylar) a.i('tutar_minor').toDouble()];
    final onceki = degerler.length >= 2 ? degerler[degerler.length - 2] : 0.0;
    final buAy = k.i('bu_ay_minor');
    final degisim = onceki > 0 ? double.parse(((buAy - onceki) * 100 / onceki).toStringAsFixed(1)) : null;
    return TedarikKapak(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const KapakEtiketi('Alış · bu ay'),
          const Spacer(),
          DegisimRozeti(degisim, tersi: true, koyuZemin: true),
        ]),
        const SizedBox(height: 4),
        Semantics(
          label: 'Bu ay alış ${Bicim.para(buAy)}',
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: SayacMetin(deger: buAy, yaz: (n) => Bicim.para(n, tam: true), stil: gosterim(38, renk: Colors.white)),
          ),
        ),
        Text(
          '${k.i('bu_ay_adet')} fatura · ${k.i('tedarikci')} tedarikçi${onceki > 0 ? ' · geçen ay ${Bicim.paraKisa(onceki)}' : ''}',
          style: TextStyle(color: beyaz70, fontSize: 12.5),
        ),
        if (aylar.isNotEmpty) ...[
          const SizedBox(height: 12),
          ExcludeSemantics(
            child: SizedBox(
              height: 92,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: Hareket.kapali(context) ? 1 : 0, end: 1),
                duration: const Duration(milliseconds: 600),
                curve: Hareket.giris,
                builder: (_, t, _) => CustomPaint(
                  size: Size.infinite,
                  painter: _AyCubugu(degerler: degerler, etiketler: [for (final a in aylar) a.s('ay')], t: t),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: KapakKutusu(
              ikon: Icons.account_balance_wallet_rounded,
              ad: 'Açık borç',
              deger: k.i('acik_minor'),
              yaz: (n) => Bicim.paraKisa(n),
              altYazi: 'Faturalar ›',
              onTap: () => git(context, const FaturalarEkrani(durum: 'acik')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: KapakKutusu(
              ikon: Icons.error_rounded,
              ad: 'Gecikmiş',
              deger: k.i('gecikmis_minor'),
              yaz: (n) => Bicim.paraKisa(n),
              altYazi: k.i('gecikmis_minor') > 0 ? (gecikmisAdet > 0 ? '$gecikmisAdet fatura' : 'Ödeme bekliyor') : 'Gecikme yok',
              onTap: () => git(context, const FaturalarEkrani(durum: 'gecikti')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: KapakKutusu(
              ikon: Icons.inventory_2_rounded,
              ad: 'Kritik stok',
              deger: k.i('kritik'),
              yaz: (n) => '${Bicim.sayi(n)} kalem',
              altYazi: '+${k.i('dusuk')} düşük',
              onTap: () => git(context, const StokEkrani(uyari: true)),
            ),
          ),
        ]),
      ]),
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
