// TERAZİ BAĞLANTISI penceresi — web TeraziPenceresi.vue birebir: canlı okuma,
// bağla / başka port / kes, terazi tipi hazırları, gelişmiş seri port ayarları,
// açıklama notları. Ayar web ile aynı biçimde saklanır (bbp_terazi_v1).
//
// Uygulamada henüz seri port sürücüsü yok (lib/core/usb*.dart yalnız cihaz listeler
// ve yazıcıya yazar) → varsayılan terazi [HsElleTerazi] (destek yok) ve pencere
// açıklayıcı durumu gösterir. Sürücü eklenince aynı pencere canlı çalışır.
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../app/tema.dart';
import 'hs_ortak.dart';
import 'hs_terazi.dart';
import '../../app/dokun.dart';

/// Tercih anahtarı (web localStorage ile aynı ad).
const hsTeraziAyarAnahtari = 'bbp_terazi_v1';

/// Saklanan ayarı çöz (yoksa / bozuksa varsayılan).
HsTeraziAyar hsTeraziAyarOku(String? ham) {
  if (ham == null || ham.isEmpty) return const HsTeraziAyar();
  try {
    return HsTeraziAyar.jsondan(jsonDecode(ham));
  } catch (_) {
    return const HsTeraziAyar();
  }
}

String hsTeraziAyarYaz(HsTeraziAyar a) => jsonEncode(a.json());

/// [ayar] verilmezse terazinin kendi ayarı (HsTeraziOkuyucu) ya da varsayılan.
/// Her değişiklikte [kaydet] çağrılır (ekran tercihe yazar).
Future<void> hsTeraziPenceresi(BuildContext context, {required HsTerazi terazi, HsTeraziAyar? ayar, ValueChanged<HsTeraziAyar>? kaydet}) =>
    hsPencere<void>(
      context,
      baslik: 'Terazi bağlantısı',
      genislik: HsBoy.lg,
      ust: true,
      govde: (_) => _TeraziPenceresi(terazi: terazi, ayar: ayar ?? (terazi is HsTeraziOkuyucu ? terazi.ayar : const HsTeraziAyar()), kaydet: kaydet),
    );

class _TeraziPenceresi extends StatefulWidget {
  const _TeraziPenceresi({required this.terazi, required this.ayar, this.kaydet});
  final HsTerazi terazi;
  final HsTeraziAyar ayar;
  final ValueChanged<HsTeraziAyar>? kaydet;

  @override
  State<_TeraziPenceresi> createState() => _TeraziPenceresiState();
}

class _TeraziPenceresiState extends State<_TeraziPenceresi> {
  late HsTeraziAyar _a = widget.ayar;
  bool _gelismis = false;
  bool _baglaniyor = false;

  HsTerazi get _t => widget.terazi;

  @override
  void initState() {
    super.initState();
    _t.addListener(_yenile);
  }

  @override
  void dispose() {
    _t.removeListener(_yenile);
    super.dispose();
  }

  void _yenile() {
    if (mounted) setState(() {});
  }

  void _degis(HsTeraziAyar a) {
    setState(() => _a = a);
    final t = _t;
    if (t is HsTeraziOkuyucu) t.ayar = a;
    widget.kaydet?.call(a);
  }

  Future<void> _bagla() async {
    setState(() => _baglaniyor = true);
    try {
      await _t.bagla();
    } finally {
      if (mounted) setState(() => _baglaniyor = false);
    }
  }

  String get _kg {
    final g = _t.gram;
    if (g == null) return '—';
    final s = (g / 1000).toStringAsFixed(3).replaceAll('.', ',');
    return s;
  }

  Widget _canli() {
    final bagli = _t.bagli;
    final sabit = bagli && _t.sabit;
    final kenar = sabit ? Renk.basari : (bagli ? Renk.uyari : Renk.cizgi);
    final nokta = sabit ? Renk.basari : (bagli ? Renk.uyari : Renk.soluk);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: Renk.zemin, borderRadius: BorderRadius.circular(16), border: Border.all(color: kenar, width: 2)),
      child: Column(children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: nokta, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Text(
            _baglaniyor ? 'Bağlanıyor…' : (bagli ? (_t.sabit ? 'Bağlı · ağırlık sabit' : 'Bağlı · ağırlık oynuyor') : 'Bağlı değil'),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.ikinci),
          ),
        ]),
        const SizedBox(height: 8),
        Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text(_kg, style: TextStyle(fontSize: 48, height: 1.1, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: const [FontFeature.tabularFigures()])),
          const SizedBox(width: 6),
          Text('kg', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Renk.ikinci)),
        ]),
        const SizedBox(height: 8),
        Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
          if (!bagli)
            hsAltDugme(_baglaniyor ? 'Bağlanıyor…' : 'Teraziyi bağla', _baglaniyor ? null : _bagla, ikon: Icons.usb_rounded, buyuk: true)
          else ...[
            hsAltDugme('Başka port seç', _bagla, birincil: false),
            hsAltDugme('Bağlantıyı kes', _t.kes, birincil: false),
          ],
        ]),
        if (_t.hata.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(_t.hata, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.hata)),
        ],
        if (bagli) ...[
          const SizedBox(height: 8),
          if (_t.hamSatir.isNotEmpty)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text('Son gelen: ', style: TextStyle(fontSize: 12, color: Renk.ikinci)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(6)),
                child: Text(_t.hamSatir, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Renk.yazi, fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ])
          else
            Text('Henüz veri gelmedi — teraziye bir şey koyun. Gelmiyorsa aşağıdan terazi tipini değiştirin.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Renk.ikinci)),
        ],
      ]),
    );
  }

  Widget _secim<T>(String etiket, T deger, List<(T, String)> l, ValueChanged<T> sec) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(etiket, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Renk.ikinci)),
        const SizedBox(height: 4),
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(10), border: Border.all(color: Renk.cizgi)),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: l.any((e) => e.$1 == deger) ? deger : l.first.$1,
              isExpanded: true,
              isDense: true,
              borderRadius: BorderRadius.circular(10),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 14, fontWeight: FontWeight.w600, color: Renk.yazi),
              items: [for (final (v, a) in l) DropdownMenuItem<T>(value: v, child: Text(a, maxLines: 1, overflow: TextOverflow.ellipsis))],
              onChanged: (v) {
                if (v != null) sec(v);
              },
            ),
          ),
        ),
      ]);

  Widget _gelismisIzgara(bool dar) {
    final l = [
      _secim<int>('Hız (baud)', _a.baud, [for (final b in const [1200, 2400, 4800, 9600, 19200, 38400, 57600, 115200]) (b, '$b')], (v) => _degis(_a.kopya(baud: v))),
      _secim<int>('Veri biti', _a.veriBit, const [(7, '7'), (8, '8')], (v) => _degis(_a.kopya(veriBit: v))),
      _secim<String>('Eşlik (parity)', _a.parity, const [('none', 'Yok'), ('even', 'Çift (even)'), ('odd', 'Tek (odd)')], (v) => _degis(_a.kopya(parity: v))),
      _secim<int>('Dur biti', _a.stopBit, const [(1, '1'), (2, '2')], (v) => _degis(_a.kopya(stopBit: v))),
      _secim<String>('Okuma şekli', _a.istek, const [
        ('', 'Terazi sürekli gönderir'),
        ('W', 'Kasa sorar: W'),
        ('ENQ', 'Kasa sorar: ENQ'),
        ('P', 'Kasa sorar: P'),
        ('S', 'Kasa sorar: S'),
      ], (v) => _degis(_a.kopya(istek: v))),
      _secim<int>('Noktasız sayıda ondalık', _a.ondalik, const [(3, '3 (01234 → 1,234 kg)'), (2, '2'), (0, '0 (gram)')], (v) => _degis(_a.kopya(ondalik: v))),
    ];
    return hsIzgara(sutun: dar ? 1 : 2, aralik: 10, cocuklar: l);
  }

  Widget _notlar() {
    TextSpan b(String s) => TextSpan(text: s, style: TextStyle(fontWeight: FontWeight.w700, color: Renk.yazi));
    final maddeler = <List<InlineSpan>>[
      [const TextSpan(text: 'Terazi kasaya '), b('RS-232 ya da USB kablo'), const TextSpan(text: ' ile bağlanır. USB-seri dönüştürücünün sürücüsü kurulu olmalı.')],
      [const TextSpan(text: 'İzin bir kez verilir; sonraki açılışlarda terazi '), b('kendiliğinden bağlanır'), const TextSpan(text: '.')],
      [const TextSpan(text: 'Tartılı ürüne dokununca ağırlık teraziden gelir; sabitlenince '), b('Enter'), const TextSpan(text: ' ile sepete eklenir.')],
      [
        b('Etiketli terazi'),
        const TextSpan(text: ' kullanıyorsanız kablo gerekmez: terazinin bastığı barkodu okutun (27/28/29 ile başlayan, ürünün '),
        b('Terazi PLU kodu'),
        const TextSpan(text: ' ile eşleşir).'),
      ],
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final m in maddeler)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 7, right: 9, left: 4), child: Container(width: 4, height: 4, decoration: BoxDecoration(color: Renk.ikinci, shape: BoxShape.circle))),
              Expanded(child: Text.rich(TextSpan(children: m), style: TextStyle(fontSize: 13, height: 1.4, color: Renk.ikinci))),
            ]),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dar = MediaQuery.sizeOf(context).width < 480;
    final baslik = TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Renk.yazi);
    final icerik = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (!_t.destek) ...[
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Renk.uyariZemin, borderRadius: BorderRadius.circular(12)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.info_outline_rounded, size: 18, color: Renk.yazi),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  const TextSpan(text: 'Bu cihazda '),
                  const TextSpan(text: 'seri port terazi okuyucu yok', style: TextStyle(fontWeight: FontWeight.w700)),
                  const TextSpan(text: '; kablolu teraziden canlı ağırlık okunamaz. Tartı penceresinde ağırlığı '),
                  const TextSpan(text: 'elle yazın', style: TextStyle(fontWeight: FontWeight.w700)),
                  const TextSpan(text: ' ya da hazır gramaj seçin. Etiketli terazi kullanıyorsanız '),
                  const TextSpan(text: 'terazinin bastığı barkodu', style: TextStyle(fontWeight: FontWeight.w700)),
                  const TextSpan(text: ' okutun.'),
                ]),
                style: TextStyle(fontSize: 14, height: 1.4, color: Renk.yazi),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        _notlar(),
      ] else ...[
        _canli(),
        const SizedBox(height: 14),
        Text('Terazi tipi', style: baslik),
        const SizedBox(height: 8),
        for (final h in hsTeraziHazir) ...[
          Builder(builder: (_) {
            final sec = _a.istek == h.ayar.istek && _a.veriBit == h.ayar.veriBit && _a.parity == h.ayar.parity;
            return Material(
              color: sec ? Renk.markaAcik : Renk.yuzey,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: sec ? Renk.marka : Renk.cizgi)),
              child: Dokun(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _degis(_a.kopya(baud: h.ayar.baud, veriBit: h.ayar.veriBit, parity: h.ayar.parity, stopBit: h.ayar.stopBit, istek: h.ayar.istek)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Text(h.ad, style: TextStyle(fontSize: 13.5, fontWeight: sec ? FontWeight.w700 : FontWeight.w400, color: Renk.yazi)),
                ),
              ),
            );
          }),
          const SizedBox(height: 6),
        ],
        const SizedBox(height: 8),
        Dokun(
          onTap: () => setState(() => _gelismis = !_gelismis),
          child: Row(children: [
            Icon(_gelismis ? Icons.arrow_drop_down_rounded : Icons.arrow_right_rounded, size: 20, color: Renk.yazi),
            Text('Gelişmiş ayarlar', style: baslik),
          ]),
        ),
        if (_gelismis) ...[const SizedBox(height: 8), _gelismisIzgara(dar)],
        const SizedBox(height: 14),
        _notlar(),
      ],
    ]);
    return hsGovde(icerik: icerik, alt: [hsAltDugme('Tamam', () => Navigator.pop(context), buyuk: true)]);
  }
}
