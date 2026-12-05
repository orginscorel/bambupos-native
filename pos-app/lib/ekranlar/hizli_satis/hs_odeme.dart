// HIZLI SATIŞ ÖDEME PENCERELERİ — web OdemePenceresi.vue (nakit v2 + kart/diğer onayı)
// ve ParcaliPenceresi.vue (parçalı: kasiyer tutarı yazar, yönteme dokunur).
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/tema.dart';
import '../../core/bicim.dart';
import '../tezgah_pencereleri.dart' show tezgahPencere;
import 'hs_modeller.dart';
import 'hs_ortak.dart';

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

/* ═════════════════ NAKİT v2 ═════════════════ */

/// Nakit penceresi. Dönüş: null = vazgeç, 0 = tam tutar (üstü yok), >0 = alınan para (kuruş).
Future<int?> hsNakitPenceresi(BuildContext context, int toplam) => tezgahPencere<int>(
      context,
      baslik: 'Nakit ile ödeme',
      altBaslik: 'Ödenecek ${para(toplam)}',
      genislik: 860,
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

  @override
  Widget build(BuildContext context) {
    final oneriler = hsBanknotOnerileri(widget.toplam);
    final dokum = hsParaUstuDokum(_ustu);
    final sol = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      HsTutarKutusu(etiket: 'Ödenecek', deger: para(widget.toplam)),
      const SizedBox(height: 10),
      Text('Alınan para — yazıp Enter · boşsa tam tutar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.soluk)),
      const SizedBox(height: 4),
      TextField(
        controller: _c,
        focusNode: _odak,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')), LengthLimitingTextInputFormatter(9)],
        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
        textAlign: TextAlign.right,
        onChanged: (_) => setState(() => _hata = ''),
        decoration: InputDecoration(
          prefixText: _eklenen > 0 ? '${para(_eklenen)} + ' : null,
          hintText: _eklenen > 0 ? '0' : hsTutarYaz(widget.toplam),
          suffixText: '₺',
          border: const OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 8),
      Material(
        color: Renk.basariZemin,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            _sifirla();
            _bitir();
          },
          child: Container(
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.basariKenar)),
            child: Row(children: [
              Icon(Icons.check_rounded, color: Renk.basari),
              const SizedBox(width: 8),
              Text('Tam tutar alındı', style: TextStyle(fontWeight: FontWeight.w700, color: Renk.basari)),
              const Spacer(),
              Text(para(widget.toplam), style: TextStyle(fontWeight: FontWeight.w800, color: Renk.basari)),
            ]),
          ),
        ),
      ),
      if (oneriler.isNotEmpty) ...[
        const SizedBox(height: 8),
        Row(children: [
          for (final t in oneriler)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () => Navigator.pop(context, t * 100),
                  child: Text('$t ₺', style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ),
        ]),
      ],
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final b in _banknotlar)
          ActionChip(
            label: Text('+$b ₺', style: const TextStyle(fontWeight: FontWeight.w800)),
            onPressed: () => _banknot(b),
          ),
      ]),
      const SizedBox(height: 8),
      HsTusTakimi(bas: _tus, yukseklik: 48),
    ]);
    final sag = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      HsTutarKutusu(etiket: 'Alınan', deger: para(_tam ? widget.toplam : _alinan), buyuk: false),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _eksik > 0 ? Renk.hataZemin : Renk.basariZemin,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _eksik > 0 ? Renk.hataKenar : Renk.basariKenar),
        ),
        child: Column(children: [
          Text(_eksik > 0 ? 'EKSİK' : 'PARA ÜSTÜ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .8, color: Renk.soluk)),
          FittedBox(
            child: Text(para(_eksik > 0 ? _eksik : _ustu),
                style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: _eksik > 0 ? Renk.hata : Renk.basari)),
          ),
        ]),
      ),
      if (dokum.isNotEmpty) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('Verilecek', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.soluk)),
          for (final k in dokum)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: k.kupur < 500 ? Renk.uyariZemin : Renk.ic, borderRadius: BorderRadius.circular(8)),
              child: Text('${k.adet}× ${k.kupur >= 100 ? '${k.kupur ~/ 100} ₺' : '${k.kupur} kr'}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            ),
        ]),
      ],
      if (_hata.isNotEmpty) ...[const SizedBox(height: 8), hsUyari(_hata)],
      const SizedBox(height: 10),
      Text('Enter bitir · + tutarı ekle · Del sıfırla · Esc vazgeç', style: TextStyle(fontSize: 12, color: Renk.soluk)),
      if (_eklenen > 0)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: _sifirla, icon: const Icon(Icons.undo_rounded, size: 16), label: const Text('Alınanı sıfırla')),
        ),
      const SizedBox(height: 10),
      hsDugme(_ustu > 0 ? 'Üstü ${para(_ustu)} · Bitir' : 'Satışı bitir', _eksik > 0 ? null : _bitir, ikon: Icons.check_rounded, renk: Renk.basari, yukseklik: 54),
    ]);
    return LayoutBuilder(builder: (_, k) {
      final genis = k.maxWidth >= 640;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: genis
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: sol), const SizedBox(width: 16), Expanded(child: sag)])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [sol, const SizedBox(height: 14), sag]),
      );
    });
  }
}

/* ═════════════════ KART / DİĞER YÖNTEM ONAYI ═════════════════ */

/// "Tutarı banka POS cihazından çekin" — yanlış dokunuşta satış kapanmasın diye tek onay.
Future<bool> hsKartOnayPenceresi(BuildContext context, {required String yontemAd, required int toplam, String? yontem}) async =>
    await tezgahPencere<bool>(
      context,
      baslik: '$yontemAd ile ödeme',
      genislik: 440,
      govde: (ctx) => Focus(
        autofocus: true,
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent && _enter(e)) {
            Navigator.pop(ctx, true);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(hsYontemIkon(yontem ?? ''), size: 30, color: Renk.marka),
              const SizedBox(width: 10),
              Expanded(child: HsTutarKutusu(etiket: 'Tutar', deger: para(toplam))),
            ]),
            const SizedBox(height: 12),
            Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Tutarı banka POS cihazından çekin; onay fişi çıkınca '),
                const TextSpan(text: 'Enter', style: TextStyle(fontWeight: FontWeight.w800)),
                const TextSpan(text: "'a basın ya da "),
                const TextSpan(text: 'Ödeme alındı', style: TextStyle(fontWeight: FontWeight.w800)),
                const TextSpan(text: "'ya dokunun."),
              ]),
              style: TextStyle(fontSize: 14, color: Renk.ikinci, height: 1.4),
            ),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: hsDugme('Vazgeç', () => Navigator.pop(ctx, false), ikincil: true)),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: hsDugme('Ödeme alındı · Bitir', () => Navigator.pop(ctx, true), ikon: Icons.check_rounded)),
            ]),
          ]),
        ),
      ),
    ) ??
    false;

/* ═════════════════ PARÇALI ═════════════════ */

/// Parçalı ödeme: tutarı yaz (varsayılan kalan) → yönteme dokun. En çok 6 ödeme.
/// Kişi başı bölme / ürün seçerek ödeme yok (işletme kuralı).
Future<List<HsOdeme>?> hsParcaliPenceresi(BuildContext context, {required int toplam, required List<({String k, String ad})> yontemler}) =>
    tezgahPencere<List<HsOdeme>>(
      context,
      baslik: 'Parçalı ödeme',
      altBaslik: 'Toplam ${para(toplam)} · tutarı yazın, yönteme dokunun',
      genislik: 900,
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

  @override
  Widget build(BuildContext context) {
    final girilen = hsKurus(_c.text);
    Widget ozet(String e, int v, {Color? renk}) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: renk?.withValues(alpha: .1) ?? Renk.ic, borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Renk.soluk)),
              FittedBox(child: Text(para(v), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: renk ?? Renk.yazi))),
            ]),
          ),
        );
    final sol = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        ozet('Toplam', widget.toplam),
        const SizedBox(width: 6),
        ozet('Ödenen', _odenen),
        const SizedBox(width: 6),
        ozet(_kalan == 0 ? 'Tamamlandı' : 'Kalan', _kalan, renk: _kalan == 0 ? Renk.basari : Renk.uyari),
      ]),
      const SizedBox(height: 10),
      Text('Bu parçanın tutarı', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.soluk)),
      const SizedBox(height: 4),
      TextField(
        controller: _c,
        focusNode: _odak,
        enabled: _kalan > 0,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')), LengthLimitingTextInputFormatter(10)],
        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
        textAlign: TextAlign.right,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(hintText: '0,00', suffixText: '₺', border: OutlineInputBorder()),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, children: [
        ActionChip(label: const Text('Kalanın tamamı'), onPressed: _kalan == 0 ? null : () => setState(() => _tutar(hsTutarYaz(_kalan)))),
        for (final n in const [2, 3, 4])
          ActionChip(
            label: Text(n == 2 ? '½' : (n == 3 ? '⅓' : '¼')),
            onPressed: _kalan == 0 ? null : () => setState(() => _tutar(hsTutarYaz((_kalan / n).ceil()))),
          ),
      ]),
      const SizedBox(height: 8),
      IgnorePointer(
        ignoring: _kalan == 0,
        child: Opacity(
          opacity: _kalan == 0 ? .4 : 1,
          child: HsTusTakimi(yukseklik: 46, bas: (t) => setState(() => _tutar(hsTusUygula(_c.text, t, enCok: 10)))),
        ),
      ),
    ]);
    final sag = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('Yöntem seçin — tutar eklenir', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.soluk)),
      const SizedBox(height: 6),
      LayoutBuilder(builder: (_, k) {
        final g = (k.maxWidth - 6) / 2;
        return Wrap(spacing: 6, runSpacing: 6, children: [
          for (final y in widget.yontemler)
            SizedBox(
              width: g,
              height: 56,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: y.k == 'cash' ? Renk.basari : (y.k == _yontem ? Renk.marka : Renk.markaKoyu),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _kalan == 0 || girilen <= 0 || _dolu ? null : () => _ekle(y.k),
                icon: Icon(hsYontemIkon(y.k), size: 20),
                label: Text(y.ad, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
        ]);
      }),
      if (_dolu && _kalan > 0) ...[const SizedBox(height: 6), hsUyari('En çok $hsEnCokOdeme ödeme eklenebilir. Bir ödemeyi kaldırıp tutarını büyütün.')],
      const SizedBox(height: 12),
      Text('Alınan ödemeler', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.soluk)),
      const SizedBox(height: 6),
      if (_l.isEmpty)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(10)),
          child: Text('Henüz ödeme eklenmedi. Tutarı yazıp yönteme dokunun.', style: TextStyle(color: Renk.soluk)),
        ),
      for (var i = 0; i < _l.length; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(border: Border.all(color: Renk.cizgi), borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            CircleAvatar(radius: 12, backgroundColor: Renk.markaAcik, child: Text('${i + 1}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Renk.marka))),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: _ad(_l[i].method), style: const TextStyle(fontWeight: FontWeight.w700)),
                if (_l[i].tendered != null) TextSpan(text: '  verilen ${para(_l[i].tendered!)}', style: TextStyle(fontSize: 12, color: Renk.soluk)),
              ])),
            ),
            Text(para(_l[i].amount), style: const TextStyle(fontWeight: FontWeight.w800)),
            IconButton(tooltip: 'Kaldır', onPressed: () => _kaldir(i), icon: Icon(Icons.close_rounded, size: 18, color: Renk.soluk)),
          ]),
        ),
      if (_paraUstu > 0) HsTutarKutusu(etiket: 'Para üstü', deger: para(_paraUstu), renk: Renk.basari, buyuk: false),
      const SizedBox(height: 12),
      hsDugme(_kalan == 0 ? 'Satışı bitir (Enter)' : 'Satışı bitir', _kalan == 0 && _l.isNotEmpty ? _bitir : null, ikon: Icons.check_rounded, renk: Renk.basari, yukseklik: 54),
    ]);
    return LayoutBuilder(builder: (_, k) {
      final genis = k.maxWidth >= 640;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: genis
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: sol), const SizedBox(width: 16), Expanded(child: sag)])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [sol, const SizedBox(height: 14), sag]),
      );
    });
  }
}
