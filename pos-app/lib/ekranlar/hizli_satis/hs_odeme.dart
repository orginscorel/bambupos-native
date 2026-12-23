// HIZLI SATIŞ ÖDEME PENCERELERİ — web OdemePenceresi.vue (nakit v2 + kart/diğer onayı)
// ve ParcaliPenceresi.vue (parçalı: kasiyer tutarı yazar, yönteme dokunur).
// Görünüm web .od-* / .pr-* ölçüleriyle birebir (round 3).
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../core/bicim.dart';
import 'hs_modeller.dart';
import 'hs_ortak.dart';
import '../../app/dokun.dart';

IconData hsYontemIkon(String k) => switch (k) {
      'cash' => Icons.payments_outlined,
      'credit_card' || 'debit_card' => Icons.credit_card_rounded,
      'meal_card' => Icons.receipt_long_outlined,
      'transfer' => Icons.account_balance_outlined,
      'qr' => Icons.qr_code_2_rounded,
      'gift_card' => Icons.card_giftcard_rounded,
      _ => Icons.payment_rounded,
    };

bool _arti(KeyEvent e) => e.character == '+' || e.logicalKey == LogicalKeyboardKey.numpadAdd;
bool _enter(KeyEvent e) => e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter;

const _tabular = [FontFeature.tabularFigures()];

/// Web .od-tut: inset kutu, solda etiket, sağda büyük tutar.
Widget _odTut(String etiket, String deger) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
      // Win7 (Flutter 3.19): IntrinsicHeight içinde baseline hizası assert verir → alta hiza.
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(etiket, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Renk.ikinci)),
        const Spacer(),
        Text(deger, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: _tabular)),
      ]),
    );

/* ═════════════════ NAKİT v2 ═════════════════ */

/// Nakit penceresi. Dönüş: null = vazgeç, 0 = tam tutar (üstü yok), >0 = alınan para (kuruş).
Future<int?> hsNakitPenceresi(BuildContext context, int toplam) => hsPencere<int>(
      context,
      baslik: 'Nakit ile ödeme',
      genislik: HsBoy.xl,
      govde: (_) => _Nakit(toplam: toplam),
    );

class _Nakit extends StatefulWidget {
  const _Nakit({required this.toplam});
  final int toplam;

  @override
  State<_Nakit> createState() => _NakitState();
}

class _NakitState extends State<_Nakit> {
  final _c = TextEditingController();
  late final _odak = FocusNode(onKeyEvent: _tusOlay);
  int _eklenen = 0;
  String _hata = '';

  static const _banknotlar = [5, 10, 20, 50, 100, 200];
  static const _banknotRenk = {
    5: Color(0xFFEDE9FE),
    10: Color(0xFFFEE2E2),
    20: Color(0xFFDCFCE7),
    50: Color(0xFFFFEDD5),
    100: Color(0xFFDBEAFE),
    200: Color(0xFFFCE7F3),
  };

  @override
  void dispose() {
    _c.dispose();
    _odak.dispose();
    super.dispose();
  }

  int get _alinan => _eklenen + hsKurus(_c.text);
  bool get _tam => _alinan == 0;
  int get _ustu => math.max(0, _alinan - widget.toplam);
  int get _eksik => _alinan > 0 && _alinan < widget.toplam ? widget.toplam - _alinan : 0;

  KeyEventResult _tusOlay(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    if (_enter(e)) {
      _bitir();
      return KeyEventResult.handled;
    }
    if (_arti(e)) {
      setState(() {
        _eklenen += hsKurus(_c.text);
        _c.clear();
      });
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.delete) {
      _sifirla();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _yaz(String t) {
    _c.text = t;
    _c.selection = TextSelection.collapsed(offset: t.length);
  }

  void _tus(String t) {
    setState(() => _hata = '');
    _yaz(hsTusUygula(_c.text, t));
    _odak.requestFocus();
  }

  void _banknot(int tl) {
    setState(() {
      _eklenen += hsKurus(_c.text) + tl * 100;
      _c.clear();
      _hata = '';
    });
    _odak.requestFocus();
  }

  void _sifirla() {
    setState(() {
      _eklenen = 0;
      _c.clear();
      _hata = '';
    });
    _odak.requestFocus();
  }

  void _bitir() {
    if (_tam) {
      Navigator.pop(context, 0);
      return;
    }
    if (_alinan < widget.toplam) {
      setState(() => _hata = 'Alınan para toplamdan ${para(widget.toplam - _alinan)} eksik.');
      return;
    }
    Navigator.pop(context, _alinan);
  }

  Widget _izgara(int sutun, double aralik, List<Widget> l) => hsIzgara(sutun: sutun, aralik: aralik, cocuklar: l);

  Widget _dugme(Widget c, VoidCallback bas, {double h = 46, Color? zemin}) => SizedBox(
        height: h,
        child: Material(
          color: zemin ?? Renk.yuzey,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: Renk.cizgi)),
          child: Dokun(borderRadius: BorderRadius.circular(10), onTap: bas, child: Center(child: c)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final oneriler = hsBanknotOnerileri(widget.toplam);
    final dokum = hsParaUstuDokum(_ustu);
    return LayoutBuilder(builder: (context, k) {
      final dar = k.maxWidth < 700;
      final sol = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        _odTut('Ödenecek', para(widget.toplam)),
        const SizedBox(height: 10),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Alınan para '),
            TextSpan(text: '— yazıp Enter · boşsa tam tutar', style: TextStyle(fontWeight: FontWeight.w500, color: Renk.ikinci)),
          ]),
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.yazi),
        ),
        const SizedBox(height: 5),
        hsBuyukKutu(
          _c,
          odak: _odak,
          yukseklik: 62,
          yazi: 30,
          vurgulu: true,
          enCok: 9,
          onEk: _eklenen > 0 ? '${para(_eklenen)} +' : null,
          ipucu: _eklenen > 0 ? '0' : hsTutarYaz(widget.toplam),
          degis: (_) => setState(() => _hata = ''),
        ),
        const SizedBox(height: 10),
        Material(
          color: Renk.basariZemin,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Renk.basari, width: 2)),
          child: Dokun(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              _sifirla();
              _bitir();
            },
            child: SizedBox(
              height: 48,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  Icon(Icons.check_rounded, size: 18, color: Renk.basari),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Tam tutar alındı', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Renk.basari))),
                  Text(para(widget.toplam), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Renk.basari, fontFeatures: _tabular)),
                ]),
              ),
            ),
          ),
        ),
        if (oneriler.isNotEmpty) ...[
          const SizedBox(height: 10),
          _izgara(dar ? 2 : 4, 6, [
            for (final t in oneriler)
              _dugme(Text('${hsBinlik(t)} ₺', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: Renk.yazi, fontFeatures: _tabular)), () => Navigator.pop(context, t * 100)),
          ]),
        ],
        const SizedBox(height: 10),
        _izgara(6, 6, [
          for (final b in _banknotlar)
            _dugme(FittedBox(child: Text('+$b ₺', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF1F2937)))), () => _banknot(b),
                h: 42, zemin: _banknotRenk[b]),
        ]),
        if (!dar) ...[
          const SizedBox(height: 10),
          HsTuslar(bas: _tus, yukseklik: 50, aralik: 6, kose: 10),
        ],
      ]);
      final sag = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: dar ? MainAxisSize.min : MainAxisSize.max, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('Alınan', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Renk.ikinci)),
            const Spacer(),
            Text(para(_tam ? widget.toplam : _alinan), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: Renk.yazi, fontFeatures: _tabular)),
          ]),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(color: _eksik > 0 ? Renk.hataZemin : Renk.basariZemin, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(_eksik > 0 ? 'Eksik' : 'Para üstü', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _eksik > 0 ? Renk.hata : Renk.basari)),
            Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                child: Text(para(_eksik > 0 ? _eksik : _ustu),
                    style: TextStyle(fontSize: dar ? 40 : 52, height: 1.05, letterSpacing: -1, fontWeight: FontWeight.w800, color: _eksik > 0 ? Renk.hata : Renk.basari, fontFeatures: _tabular)),
              ),
            ),
          ]),
        ),
        if (dokum.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Verilecek', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.ikinci)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in dokum)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: k.kupur < 500 ? Renk.ic : Renk.yuzey,
                  borderRadius: BorderRadius.circular(k.kupur < 500 ? 999 : 8),
                  border: Border.all(color: Renk.cizgi),
                ),
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '${k.adet}× ', style: const TextStyle(fontWeight: FontWeight.w800)),
                  TextSpan(text: k.kupur >= 100 ? '${k.kupur ~/ 100} ₺' : '${k.kupur} kr'),
                ]), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Renk.yazi)),
              ),
          ]),
        ],
        if (_hata.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(_hata, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Renk.hata)),
        ],
        if (dar) const SizedBox(height: 10) else const Spacer(),
        Wrap(spacing: 12, runSpacing: 8, children: [
          for (final (t, a) in const [('Enter', 'bitir'), ('+', 'tutarı ekle'), ('Del', 'sıfırla'), ('Esc', 'vazgeç')])
            Row(mainAxisSize: MainAxisSize.min, children: [hsKbd(t), const SizedBox(width: 4), Text(a, style: TextStyle(fontSize: 12, color: Renk.ikinci))]),
        ]),
        if (_eklenen > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(onPressed: _sifirla, icon: const Icon(Icons.undo_rounded, size: 14), label: const Text('Alınanı sıfırla', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
          ),
      ]);
      return hsGovde(
        icerik: dar
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [sol, const SizedBox(height: 18), sag])
            : IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(flex: 115, child: sol),
                  const SizedBox(width: 18),
                  Expanded(flex: 100, child: sag),
                ]),
              ),
        alt: [
          hsAltDugme('Vazgeç', () => Navigator.pop(context), birincil: false, buyuk: dar),
          hsAltDugme('${_ustu > 0 ? 'Üstü ${para(_ustu)} · Bitir' : 'Satışı bitir'} (Enter)', _eksik > 0 ? null : _bitir, ikon: Icons.check_rounded, buyuk: dar),
        ],
      );
    });
  }
}

/// 1000 → "1.000" (web toLocaleString('tr-TR')).
String hsBinlik(int n) {
  final s = '$n';
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return b.toString();
}

/* ═════════════════ KART / DİĞER YÖNTEM ONAYI ═════════════════ */

/// "Tutarı banka POS cihazından çekin" — yanlış dokunuşta satış kapanmasın diye tek onay.
Future<bool> hsKartOnayPenceresi(BuildContext context, {required String yontemAd, required int toplam, String? yontem}) async =>
    await hsPencere<bool>(
      context,
      baslik: '$yontemAd ile ödeme',
      genislik: HsBoy.sm,
      govde: (ctx) => Focus(
        autofocus: true,
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent && _enter(e)) {
            Navigator.pop(ctx, true);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: hsGovde(
          icerik: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _odTut('Tutar', para(toplam)),
            const SizedBox(height: 12),
            Text.rich(
              const TextSpan(children: [
                TextSpan(text: 'Tutarı banka POS cihazından çekin; onay fişi çıkınca '),
                TextSpan(text: 'Enter', style: TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: "'a basın ya da "),
                TextSpan(text: 'Ödeme alındı', style: TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: "'ya dokunun."),
              ]),
              style: TextStyle(fontSize: 13, color: Renk.ikinci, height: 1.35),
            ),
          ]),
          alt: [
            hsAltDugme('Vazgeç', () => Navigator.pop(ctx, false), birincil: false),
            hsAltDugme('Ödeme alındı · Bitir (Enter)', () => Navigator.pop(ctx, true), ikon: Icons.check_rounded),
          ],
        ),
      ),
    ) ??
    false;

/* ═════════════════ PARÇALI ═════════════════ */

/// Parçalı ödeme: tutarı yaz (varsayılan kalan) → yönteme dokun. En çok 6 ödeme.
/// Kişi başı bölme / ürün seçerek ödeme yok (işletme kuralı).
Future<List<HsOdeme>?> hsParcaliPenceresi(BuildContext context, {required int toplam, required List<({String k, String ad})> yontemler}) =>
    hsPencere<List<HsOdeme>>(
      context,
      baslik: 'Parçalı ödeme',
      genislik: HsBoy.xl,
      govde: (_) => _Parcali(toplam: toplam, yontemler: yontemler),
    );

class _Parcali extends StatefulWidget {
  const _Parcali({required this.toplam, required this.yontemler});
  final int toplam;
  final List<({String k, String ad})> yontemler;

  @override
  State<_Parcali> createState() => _ParcaliState();
}

class _ParcaliState extends State<_Parcali> {
  late final _c = TextEditingController(text: hsTutarYaz(widget.toplam));
  late final _odak = FocusNode(onKeyEvent: _tusOlay);
  List<HsOdeme> _l = const [];
  late String _yontem = widget.yontemler.firstOrNull?.k ?? 'cash';

  @override
  void initState() {
    super.initState();
    _sec();
  }

  @override
  void dispose() {
    _c.dispose();
    _odak.dispose();
    super.dispose();
  }

  int get _odenen => _l.fold(0, (t, o) => t + o.amount);
  int get _kalan => math.max(0, widget.toplam - _odenen);
  int get _paraUstu => _l.fold(0, (t, o) => t + (o.tendered != null ? o.tendered! - o.amount : 0));
  bool get _dolu => _l.length >= hsEnCokOdeme;

  String _ad(String k) => widget.yontemler.where((y) => y.k == k).firstOrNull?.ad ?? k;

  void _sec() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _odak.requestFocus();
        _c.selection = TextSelection(baseOffset: 0, extentOffset: _c.text.length);
      });

  KeyEventResult _tusOlay(FocusNode _, KeyEvent e) {
    if (e is KeyDownEvent && _enter(e)) {
      _kalan == 0 ? _bitir() : _ekle();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _tutar(String t) {
    _c.text = t;
    _c.selection = TextSelection.collapsed(offset: t.length);
  }

  void _ekle([String? y]) {
    final yontem = y ?? _yontem;
    final yeni = hsParcaEkle(_l, toplam: widget.toplam, yontem: yontem, girilen: hsKurus(_c.text));
    setState(() {
      _yontem = yontem;
      _l = yeni;
      _c.text = _kalan > 0 ? hsTutarYaz(_kalan) : '';
    });
    _sec();
  }

  void _kaldir(int i) {
    setState(() {
      _l = [..._l]..removeAt(i);
      _c.text = hsTutarYaz(_kalan);
    });
    _sec();
  }

  void _bitir() {
    if (_kalan != 0 || _l.isEmpty) return;
    Navigator.pop(context, _l);
  }

  Widget _ozet(String e, int v, {bool kalan = false}) {
    final tamam = kalan && v == 0;
    final zemin = kalan ? (tamam ? Renk.basariZemin : Renk.uyariZemin) : Renk.ic;
    final renk = kalan ? (tamam ? Renk.basari : Renk.uyari) : Renk.yazi;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: tamam ? Renk.basari : Renk.ikinci)),
          const SizedBox(height: 2),
          FittedBox(child: Text(para(v), style: TextStyle(fontSize: kalan ? 18 : 16, fontWeight: FontWeight.w800, color: renk, fontFeatures: _tabular))),
        ]),
      ),
    );
  }

  Widget _bol(Widget c, VoidCallback? bas) => SizedBox(
        height: 42,
        child: Opacity(
          opacity: bas == null ? .45 : 1,
          child: Material(
            color: Renk.yuzey,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: Renk.cizgi)),
            child: Dokun(
              borderRadius: BorderRadius.circular(10),
              onTap: bas,
              child: Center(child: DefaultTextStyle.merge(style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi), child: c)),
            ),
          ),
        ),
      );

  Widget _yontemDugme(({String k, String ad}) y, bool etkin) {
    final renk = y.k == 'cash' ? Renk.basari : (y.k == 'credit_card' ? Renk.marka : Renk.yazi);
    final kenar = y.k == 'cash' ? Renk.basari.withValues(alpha: .45) : (y.k == 'credit_card' ? Renk.marka.withValues(alpha: .45) : Renk.cizgi);
    return Opacity(
      opacity: etkin ? 1 : .45,
      child: Material(
        color: Renk.yuzey,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: kenar, width: 2)),
        child: Dokun(
          borderRadius: BorderRadius.circular(12),
          onTap: etkin ? () => _ekle(y.k) : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(children: [
                Icon(hsYontemIkon(y.k), size: 20, color: renk),
                const SizedBox(width: 10),
                Expanded(child: Text(y.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: renk))),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final girilen = hsKurus(_c.text);
    final etkin = _kalan > 0 && girilen > 0 && !_dolu;
    final baslik = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.ikinci);
    return LayoutBuilder(builder: (context, k) {
      final dar = k.maxWidth < 700;
      final sol = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          _ozet('Toplam', widget.toplam),
          const SizedBox(width: 6),
          _ozet('Ödenen', _odenen),
          const SizedBox(width: 6),
          _ozet(_kalan == 0 ? 'Tamamlandı' : 'Kalan', _kalan, kalan: true),
        ]),
        const SizedBox(height: 10),
        Text('Bu parçanın tutarı', style: baslik),
        const SizedBox(height: 5),
        hsBuyukKutu(_c, odak: _odak, yukseklik: 58, yazi: 28, ipucu: '0,00', etkin: _kalan > 0, otomatikOdak: false, degis: (_) => setState(() {})),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(flex: 16, child: _bol(const Text('Kalanın tamamı', textAlign: TextAlign.center), _kalan == 0 ? null : () => setState(() => _tutar(hsTutarYaz(_kalan))))),
          for (final n in const [2, 3, 4]) ...[
            const SizedBox(width: 6),
            Expanded(
              flex: 10,
              child: _bol(
                FittedBox(
                  child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                    Text('1/$n'),
                    const SizedBox(width: 4),
                    Text('$n kişi', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Renk.ikinci)),
                  ]),
                ),
                _kalan == 0 ? null : () => setState(() => _tutar(hsTutarYaz((_kalan / n).ceil()))),
              ),
            ),
          ],
        ]),
        if (!dar) ...[
          const SizedBox(height: 10),
          HsTuslar(yukseklik: 48, aralik: 6, kose: 10, yazi: 19, etkin: _kalan > 0, bas: (t) => setState(() => _tutar(hsTusUygula(_c.text, t, enCok: 10)))),
        ],
      ]);
      final sag = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: dar ? MainAxisSize.min : MainAxisSize.max, children: [
        Text('Yöntem seçin — tutar eklenir', style: baslik),
        const SizedBox(height: 10),
        hsIzgara(sutun: 2, aralik: 8, cocuklar: [for (final y in widget.yontemler) _yontemDugme(y, etkin)]),
        if (_dolu && _kalan > 0) ...[const SizedBox(height: 8), hsUyari('En çok $hsEnCokOdeme ödeme eklenebilir. Bir ödemeyi kaldırıp tutarını büyütün.')],
        const SizedBox(height: 10),
        Text('Alınan ödemeler', style: baslik),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 120),
          child: Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.cizgi)),
            child: _l.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 22),
                    child: Text('Henüz ödeme eklenmedi. Tutarı yazıp yönteme dokunun.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Renk.ikinci)),
                  )
                : Column(mainAxisSize: MainAxisSize.min, children: [
                    for (var i = 0; i < _l.length; i++)
                      Container(
                        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
                        child: Row(children: [
                          Container(
                            width: 22,
                            height: 22,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: Renk.ic, shape: BoxShape.circle),
                            child: Text('${i + 1}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Renk.ikinci)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(_ad(_l[i].method), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi)),
                              if (_l[i].tendered != null) Text('verilen ${para(_l[i].tendered!)}', style: TextStyle(fontSize: 11.5, color: Renk.ikinci)),
                            ]),
                          ),
                          Text(para(_l[i].amount), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Renk.yazi, fontFeatures: _tabular)),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 30,
                            height: 30,
                            child: IconButton(tooltip: 'Kaldır', padding: EdgeInsets.zero, onPressed: () => _kaldir(i), icon: Icon(Icons.close_rounded, size: 15, color: Renk.hata)),
                          ),
                        ]),
                      ),
                  ]),
          ),
        ),
        if (_paraUstu > 0) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: Renk.basariZemin, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Text('Para üstü', style: TextStyle(fontWeight: FontWeight.w700, color: Renk.basari)),
              const Spacer(),
              Text(para(_paraUstu), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: Renk.basari, fontFeatures: _tabular)),
            ]),
          ),
        ],
      ]);
      return hsGovde(
        icerik: dar
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [sol, const SizedBox(height: 18), sag])
            : IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: sol), const SizedBox(width: 18), Expanded(child: sag)]),
              ),
        alt: [
          hsAltDugme('Vazgeç', () => Navigator.pop(context), birincil: false, buyuk: dar),
          hsAltDugme(_kalan == 0 ? 'Satışı bitir (Enter)' : 'Satışı bitir', _kalan == 0 && _l.isNotEmpty ? _bitir : null, ikon: Icons.check_rounded, buyuk: dar),
        ],
      );
    });
  }
}
