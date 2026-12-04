// Kafe tezgâhı: SADAKAT ve İNDİRİM pencereleri (2026-12-04) — web
// Panel/Tezgah/Index.vue "SADAKAT" / "İNDİRİM" pencereleri birebir.
//
// Pencereler yalnız SEÇİM yapar (üye, ödül, puan, indirim). Tutarı sunucu
// /api/v1/tezgah/hesapla ile hesaplar; ödeme /tezgah/tamamla aynı seçimi uygular.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../app/tema.dart';
import '../core/api.dart';
import '../core/bicim.dart';

typedef TzSadakatSecim = ({Map<String, dynamic>? uye, int? odulId, int puan});

Widget _kabuk(BuildContext context, {required String baslik, required String alt, required List<Widget> govde, required Widget alt2}) {
  return Dialog(
    insetPadding: const EdgeInsets.all(24),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    backgroundColor: Renk.yuzey,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 540, maxHeight: MediaQuery.sizeOf(context).height - 48),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(baslik, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Renk.yazi)),
                Text(alt, style: TextStyle(fontSize: 13, color: Renk.soluk)),
              ]),
            ),
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded), tooltip: 'Kapat'),
          ]),
        ),
        Divider(height: 1, color: Renk.cizgi),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: govde),
          ),
        ),
        Divider(height: 1, color: Renk.cizgi),
        Padding(padding: const EdgeInsets.all(12), child: alt2),
      ]),
    ),
  );
}

Widget _girdi(TextEditingController c, String ipucu, {TextInputType? tur, bool gizli = false, ValueChanged<String>? gonder, bool odak = false}) => SizedBox(
      height: 46,
      child: TextField(
        controller: c,
        autofocus: odak,
        obscureText: gizli,
        keyboardType: tur,
        onSubmitted: gonder,
        style: TextStyle(fontSize: 15, color: Renk.yazi),
        decoration: InputDecoration(
          hintText: ipucu,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgi)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Renk.cizgi)),
        ),
      ),
    );

Widget _dugme(String etiket, VoidCallback? bas, {bool ikincil = false, Color? renk}) => SizedBox(
      height: 46,
      child: FilledButton(
        onPressed: bas,
        style: FilledButton.styleFrom(
          backgroundColor: ikincil ? Renk.ic : Renk.marka,
          foregroundColor: ikincil ? (renk ?? Renk.yazi) : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        child: Text(etiket),
      ),
    );

int _tam(Object? v) => (v as num?)?.toInt() ?? 0;

/// Sadakat: üye bul/oluştur, kart damgaları, hazır ödül seçimi, puan.
Future<TzSadakatSecim?> tezgahSadakatPenceresi(
  BuildContext context,
  Api api, {
  required String sepet,
  required String musteri,
  Map<String, dynamic>? uye,
  int? odulId,
  int puan = 0,
  String kazanim = '',
}) =>
    showDialog<TzSadakatSecim>(
      context: context,
      builder: (_) => _SadakatPenceresi(api: api, sepet: sepet, musteri: musteri, uye: uye, odulId: odulId, puan: puan, kazanim: kazanim),
    );

class _SadakatPenceresi extends StatefulWidget {
  const _SadakatPenceresi({required this.api, required this.sepet, required this.musteri, this.uye, this.odulId, this.puan = 0, this.kazanim = ''});
  final Api api;
  final String sepet, musteri, kazanim;
  final Map<String, dynamic>? uye;
  final int? odulId;
  final int puan;

  @override
  State<_SadakatPenceresi> createState() => _SadakatPenceresiState();
}

class _SadakatPenceresiState extends State<_SadakatPenceresi> {
  late Map<String, dynamic>? _uye = widget.uye;
  late int? _odul = widget.odulId;
  late int _puan = widget.puan;
  final _q = TextEditingController();
  final _ad = TextEditingController();
  final _tel = TextEditingController();
  late final _puanTl = TextEditingController(text: widget.puan > 0 ? (widget.puan / 100).toStringAsFixed(2) : '');
  bool _araniyor = false, _yok = false;
  String? _hata;

  @override
  void dispose() {
    for (final c in [_q, _ad, _tel, _puanTl]) {
      c.dispose();
    }
    super.dispose();
  }

  void _kapat() => Navigator.pop<TzSadakatSecim>(context, (uye: _uye, odulId: _uye == null ? null : _odul, puan: _uye == null ? 0 : _puan));

  Future<void> _ara() async {
    final q = _q.text.trim();
    if (q.length < 3 || _araniyor) return;
    setState(() {
      _araniyor = true;
      _hata = null;
      _yok = false;
    });
    try {
      final r = (await widget.api.get('/api/v1/sadakat/uye-ara?q=${Uri.encodeQueryComponent(q)}') as Map).cast<String, dynamic>();
      final u = (r['uye'] as Map?)?.cast<String, dynamic>();
      setState(() {
        if (u != null) {
          _uye = u;
          _odul = null;
          _puan = 0;
        } else {
          _yok = true;
          final rakam = RegExp(r'^[\d\s+()-]+$').hasMatch(q);
          _tel.text = rakam ? q : '';
          _ad.text = rakam ? widget.musteri : q;
        }
      });
    } on ApiHata catch (e) {
      setState(() => _hata = e.mesaj);
    } finally {
      if (mounted) setState(() => _araniyor = false);
    }
  }

  Future<void> _olustur() async {
    if (_araniyor) return;
    setState(() {
      _araniyor = true;
      _hata = null;
    });
    try {
      final r = (await widget.api.post('/api/v1/sadakat/uye', {'ad': _ad.text.trim(), 'telefon': _tel.text.trim()}) as Map).cast<String, dynamic>();
      setState(() {
        _uye = (r['uye'] as Map?)?.cast<String, dynamic>();
        _odul = null;
        _puan = 0;
        _yok = false;
      });
    } on ApiHata catch (e) {
      setState(() => _hata = e.mesaj);
    } finally {
      if (mounted) setState(() => _araniyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = _uye;
    final govde = <Widget>[];
    if (u == null) {
      govde.addAll([
        Row(children: [
          Expanded(child: _girdi(_q, 'Telefon ya da kart kodu (QR okutun)', tur: TextInputType.phone, gonder: (_) => _ara(), odak: true)),
          const SizedBox(width: 8),
          _dugme(_araniyor ? 'Aranıyor…' : 'Bul', _araniyor ? null : _ara),
        ]),
        if (_yok) ...[
          const SizedBox(height: 12),
          Text('Kayıtlı üye yok. Tek dokunuşla oluşturun:', style: TextStyle(fontSize: 13, color: Renk.soluk)),
          const SizedBox(height: 8),
          _girdi(_ad, 'Ad soyad'),
          const SizedBox(height: 8),
          _girdi(_tel, 'Telefon', tur: TextInputType.phone),
          const SizedBox(height: 8),
          _dugme('Üye yap ve bağla', _araniyor ? null : _olustur),
        ],
      ]);
    } else {
      final kartlar = [for (final k in (u['kartlar'] as List? ?? const []).whereType<Map>()) if (_tam(k['hedef']) > 0) k];
      final oduller = [for (final o in (u['oduller'] as List? ?? const []).whereType<Map>()) o];
      final puanMinor = _tam(u['puan_minor']);
      govde.addAll([
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Text('${u['ad'] ?? ''}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Renk.yazi)),
            const SizedBox(width: 10),
            Expanded(child: Text('${u['telefon'] ?? ''}', style: TextStyle(fontSize: 13, color: Renk.soluk))),
            TextButton(onPressed: () => setState(() => _uye = null), child: const Text('Kaldır')),
          ]),
        ),
        for (final k in kartlar)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(children: [
              Expanded(child: Text('${k['ad']}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi))),
              Wrap(spacing: 4, runSpacing: 4, children: [
                for (var n = 1; n <= _tam(k['hedef']); n++)
                  Container(
                    width: 13,
                    height: 13,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: n <= _tam(k['damga']) ? Renk.marka : null,
                      border: Border.all(color: n <= _tam(k['damga']) ? Renk.marka : Renk.cizgi, width: 2),
                    ),
                  ),
              ]),
              const SizedBox(width: 8),
              Text('${_tam(k['damga']).clamp(0, _tam(k['hedef']))}/${_tam(k['hedef'])}', style: TextStyle(fontSize: 12, color: Renk.soluk)),
            ]),
          ),
        if (oduller.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Ödüller', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Renk.soluk)),
        ],
        for (final o in oduller)
          Builder(builder: (_) {
            final id = _tam(o['id']);
            final hazir = o['hazir'] == true && o['hak_bitti'] != true;
            final on = _odul == id;
            final alt = o['hak_bitti'] == true
                ? 'Hakkı doldu'
                : hazir
                    ? (on ? 'Bu siparişte kullanılacak' : 'Hazır — kullanmak için dokunun')
                    : '${_tam(o['kalan'])} damga kaldı';
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Opacity(
                opacity: hazir ? 1 : .55,
                child: Material(
                  color: on ? Renk.markaAcik : Renk.yuzey,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: on ? Renk.marka : Renk.cizgi)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: hazir ? () => setState(() => _odul = on ? null : id) : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(children: [
                        Icon(on ? Icons.check_circle_rounded : Icons.card_giftcard_rounded, size: 18, color: on ? Renk.marka : Renk.soluk),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${o['ad']}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: on ? Renk.marka : Renk.yazi)),
                            Text(alt + (o['kural'] != null ? ' · ${o['kural']}' : ''), style: TextStyle(fontSize: 12, color: Renk.soluk)),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            );
          }),
        if (puanMinor > 0) ...[
          const SizedBox(height: 12),
          Row(children: [
            Text('Puan: ${para(puanMinor)}', style: TextStyle(fontSize: 13, color: Renk.yazi)),
            const SizedBox(width: 8),
            Expanded(child: _girdi(_puanTl, 'Kullanılacak ₺', tur: const TextInputType.numberWithOptions(decimal: true))),
            const SizedBox(width: 8),
            _dugme('Uygula', () {
              final m = ((double.tryParse(_puanTl.text.replaceAll(',', '.')) ?? 0) * 100).round();
              setState(() => _puan = m.clamp(0, puanMinor));
            }),
          ]),
        ],
        if (widget.kazanim.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Bu sipariş ödenince: ${widget.kazanim} damga', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Renk.marka)),
        ],
      ]);
    }
    if (_hata != null) {
      govde.addAll([const SizedBox(height: 10), Text(_hata!, style: TextStyle(fontSize: 12.5, color: Renk.hata))]);
    }
    return _kabuk(context, baslik: 'Sadakat', alt: widget.sepet, govde: govde, alt2: _dugme('Tamam', _kapat));
  }
}

/// İndirim: hazır tanımlar + (eklenti açıksa) elle yüzde/tutar + onay PIN'i.
/// Dönüş: yeni indirim haritası; `{}` = kaldır; null = vazgeç.
Future<Map<String, dynamic>?> tezgahIndirimPenceresi(
  BuildContext context, {
  required String sepet,
  required List<Map<String, dynamic>> indirimler,
  required bool manuel,
  required double onayEsigi,
  Map<String, dynamic>? mevcut,
}) =>
    showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _IndirimPenceresi(sepet: sepet, indirimler: indirimler, manuel: manuel, onayEsigi: onayEsigi, mevcut: mevcut),
    );

class _IndirimPenceresi extends StatefulWidget {
  const _IndirimPenceresi({required this.sepet, required this.indirimler, required this.manuel, required this.onayEsigi, this.mevcut});
  final String sepet;
  final List<Map<String, dynamic>> indirimler;
  final bool manuel;
  final double onayEsigi;
  final Map<String, dynamic>? mevcut;

  @override
  State<_IndirimPenceresi> createState() => _IndirimPenceresiState();
}

class _IndirimPenceresiState extends State<_IndirimPenceresi> {
  bool _yuzde = true, _pinGerek = false;
  final _deger = TextEditingController();
  final _neden = TextEditingController();
  late final _pin = TextEditingController(text: '${widget.mevcut?['onay_pin'] ?? ''}');

  @override
  void dispose() {
    for (final c in [_deger, _neden, _pin]) {
      c.dispose();
    }
    super.dispose();
  }

  String? get _pinDeger => _pin.text.trim().isEmpty ? null : _pin.text.trim();

  void _hazir(Map<String, dynamic> p) {
    if (p['onay'] == true && _pinDeger == null) {
      setState(() => _pinGerek = true);
      return;
    }
    Navigator.pop(context, {'preset_id': _tam(p['id']), 'ad': '${p['ad']} (${p['etiket']})', 'onay_pin': _pinDeger});
  }

  void _elle() {
    final d = double.tryParse(_deger.text.replaceAll(',', '.')) ?? 0;
    if (d <= 0) return;
    if (_yuzde && d > widget.onayEsigi && _pinDeger == null && !_pinGerek) {
      setState(() => _pinGerek = true);
      return;
    }
    final neden = _neden.text.trim();
    Navigator.pop(context, {
      'type': _yuzde ? 'percent' : 'amount',
      'value': _yuzde ? d.clamp(0, 100) : (d * 100).round(),
      'reason': neden.isEmpty ? 'Tezgâh indirimi' : neden,
      'onay_pin': _pinDeger,
      'ad': '${neden.isEmpty ? 'İndirim' : neden} (${_yuzde ? '%${_deger.text}' : para((d * 100).round())})',
    });
  }

  @override
  Widget build(BuildContext context) {
    final govde = <Widget>[
      if (widget.indirimler.isNotEmpty)
        LayoutBuilder(builder: (_, k) {
          final n = (k.maxWidth / 150).floor().clamp(1, 4);
          final g = (k.maxWidth - 8 * (n - 1)) / n;
          return Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in widget.indirimler)
              SizedBox(
                width: g,
                child: Material(
                  color: widget.mevcut?['preset_id'] == p['id'] ? Renk.markaAcik : Renk.yuzey,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: widget.mevcut?['preset_id'] == p['id'] ? Renk.marka : Renk.cizgi)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _hazir(p),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${p['ad']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Renk.yazi)),
                        Text('${p['etiket']}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Renk.marka)),
                        if (p['onay'] == true) Text('Onay ister', style: TextStyle(fontSize: 11, color: Renk.uyari)),
                      ]),
                    ),
                  ),
                ),
              ),
          ]);
        }),
      if (widget.manuel) ...[
        if (widget.indirimler.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Divider(height: 1, color: Renk.cizgi)),
        SegmentedButton<bool>(
          segments: const [ButtonSegment(value: true, label: Text('% Yüzde')), ButtonSegment(value: false, label: Text('₺ Tutar'))],
          selected: {_yuzde},
          showSelectedIcon: false,
          onSelectionChanged: (v) => setState(() => _yuzde = v.first),
        ),
        const SizedBox(height: 8),
        _girdi(_deger, _yuzde ? 'Oran (ör. 10)' : 'Tutar (ör. 25)', tur: const TextInputType.numberWithOptions(decimal: true)),
        const SizedBox(height: 8),
        _girdi(_neden, 'Gerekçe (ör. tanıdık, gecikme)'),
        const SizedBox(height: 8),
        _dugme('Elle indirim uygula', _elle),
      ],
      if (_pinGerek || _pin.text.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text("Yönetici onay PIN'i", style: TextStyle(fontSize: 13, color: Renk.soluk)),
        const SizedBox(height: 6),
        _girdi(_pin, '••••', tur: TextInputType.number, gizli: true),
      ],
      if (_pinGerek) ...[
        const SizedBox(height: 6),
        Text('Bu indirim yönetici onayı istiyor — PIN girip tekrar seçin.', style: TextStyle(fontSize: 12.5, color: Renk.uyari)),
      ],
    ];
    return _kabuk(
      context,
      baslik: 'İndirim',
      alt: '${widget.sepet} · tek indirim uygulanır',
      govde: govde,
      alt2: widget.mevcut != null
          ? _dugme('İndirimi kaldır', () => Navigator.pop(context, <String, dynamic>{}), ikincil: true, renk: Renk.hata)
          : _dugme('Kapat', () => Navigator.pop(context)),
    );
  }
}

/* ───────── HESABI BÖL (2026-12-05) — web "Hesabı böl" birebir ─────────
   urun : her birim bir kişiye → kişi başı AYRI SEPET (kendi indirimi/sadakati/ödemesi).
   odeme: tek sipariş, N ödeme (eşit ya da tutarla: "300 nakit, kalanı kart"). */
typedef TzBolSatir = ({String anahtar, String ad, String detay, int adet, int birim, bool hh});
typedef TzBolSonuc = ({String mod, Map<String, List<int>> sahip, List<String> adlar, int kisi, List<Map<String, dynamic>> odemeler});

Future<TzBolSonuc?> tezgahBolPenceresi(
  BuildContext context, {
  required String sepet,
  required int toplam,
  required List<TzBolSatir> satirlar,
  required List<({String k, String ad})> yontemler,
}) =>
    showDialog<TzBolSonuc>(context: context, builder: (_) => _BolPenceresi(sepet: sepet, toplam: toplam, satirlar: satirlar, yontemler: yontemler));

class _BolPenceresi extends StatefulWidget {
  const _BolPenceresi({required this.sepet, required this.toplam, required this.satirlar, required this.yontemler});
  final String sepet;
  final int toplam;
  final List<TzBolSatir> satirlar;
  final List<({String k, String ad})> yontemler;

  @override
  State<_BolPenceresi> createState() => _BolPenceresiState();
}

class _BolPenceresiState extends State<_BolPenceresi> {
  late String _mod = widget.satirlar.fold<int>(0, (t, x) => t + x.adet) > 1 ? 'urun' : 'esit';
  int _kisi = 2;
  late final Map<String, List<int>> _sahip = {for (final x in widget.satirlar) x.anahtar: List.filled(x.adet, 0)};
  final _adlar = List.generate(8, (_) => TextEditingController());
  final _tutar = List.generate(8, (_) => TextEditingController());
  final _alinan = List.generate(8, (_) => TextEditingController());
  late final List<String> _yontem = List.filled(8, widget.yontemler.where((y) => y.k != 'cash').firstOrNull?.k ?? 'cash');

  @override
  void initState() {
    super.initState();
    for (final c in [..._adlar, ..._tutar]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [..._adlar, ..._tutar, ..._alinan]) {
      c.dispose();
    }
    super.dispose();
  }

  int _kur(String t) => ((double.tryParse(t.replaceAll(',', '.')) ?? 0) * 100).round();
  String _ad(int i) => _adlar[i].text.trim().isNotEmpty ? _adlar[i].text.trim() : (_mod == 'tutar' ? 'Ödeme ${i + 1}' : 'Kişi ${i + 1}');
  int _adet(int k) => _sahip.values.fold(0, (t, l) => t + l.where((o) => o == k).length);

  List<int> get _paylar {
    if (_mod == 'tutar') {
      final l = [for (var i = 0; i < _kisi - 1; i++) math.max(0, _kur(_tutar[i].text))];
      return [...l, widget.toplam - l.fold<int>(0, (t, x) => t + x)];
    }
    final taban = widget.toplam ~/ _kisi, art = widget.toplam - taban * _kisi;
    return [for (var i = 0; i < _kisi; i++) taban + (i < art ? 1 : 0)];
  }

  bool get _hazir => _mod == 'urun' ? List.generate(_kisi, _adet).every((n) => n > 0) : _paylar.every((p) => p > 0);

  void _kisiDegis(int n) => setState(() {
        _kisi = n.clamp(2, 8);
        for (final l in _sahip.values) {
          for (var j = 0; j < l.length; j++) {
            if (l[j] >= _kisi) l[j] = 0;
          }
        }
      });

  void _bitir() {
    if (!_hazir) return;
    final p = _paylar;
    Navigator.pop<TzBolSonuc>(context, (
      mod: _mod == 'urun' ? 'urun' : 'odeme',
      sahip: _sahip,
      adlar: [for (var i = 0; i < _kisi; i++) _adlar[i].text.trim()],
      kisi: _kisi,
      odemeler: [
        for (var i = 0; i < _kisi; i++)
          {
            'method': _yontem[i],
            'amount_minor': p[i],
            'tendered_minor': _yontem[i] == 'cash' && _kur(_alinan[i].text) > 0 ? math.max(_kur(_alinan[i].text), p[i]) : null,
          },
      ],
    ));
  }

  Widget _secim(String deger, String etiket) {
    final on = _mod == deger;
    return Expanded(
      child: Material(
        color: on ? Renk.yuzey : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        elevation: on ? 1 : 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => setState(() => _mod = deger),
          child: SizedBox(height: 40, child: Center(child: Text(etiket, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: on ? Renk.yazi : Renk.soluk)))),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final govde = <Widget>[
      Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [_secim('urun', 'Ürün seçerek'), _secim('esit', 'Eşit böl'), _secim('tutar', 'Tutarla')]),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: Text(_mod == 'tutar' ? 'Ödeme sayısı (ör. 300 ₺ nakit + kalanı kart)' : 'Kişi sayısı', style: TextStyle(fontSize: 13.5, color: Renk.soluk))),
        IconButton.outlined(onPressed: () => _kisiDegis(_kisi - 1), icon: const Icon(Icons.remove_rounded)),
        SizedBox(width: 32, child: Text('$_kisi', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Renk.yazi))),
        IconButton.outlined(onPressed: () => _kisiDegis(_kisi + 1), icon: const Icon(Icons.add_rounded)),
      ]),
      const SizedBox(height: 8),
    ];
    if (_mod == 'urun') {
      govde.addAll([
        Text('Her ürünün kime ait olduğuna dokunun. Her kişi ayrı hesap olur: kendi indirimi, sadakat kartı, ödeme yöntemi ve fişi.',
            style: TextStyle(fontSize: 12.5, color: Renk.soluk)),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (var i = 0; i < _kisi; i++) SizedBox(width: 110, child: _girdi(_adlar[i], 'Kişi ${i + 1}')),
        ]),
        for (final x in widget.satirlar)
          for (var j = 0; j < x.adet; j++)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Renk.cizgi))),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(x.ad, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Renk.yazi)),
                    Text([para(x.birim), if (x.hh) 'HH', if (x.detay.isNotEmpty) x.detay, if (x.adet > 1) '${j + 1}/${x.adet}'].join(' · '),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: Renk.soluk)),
                  ]),
                ),
                Wrap(spacing: 4, runSpacing: 4, children: [
                  for (var k = 0; k < _kisi; k++)
                    SizedBox(
                      height: 34,
                      child: OutlinedButton(
                        onPressed: () => setState(() => _sahip[x.anahtar]![j] = k),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(36, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          backgroundColor: _sahip[x.anahtar]![j] == k ? Renk.marka : null,
                          foregroundColor: _sahip[x.anahtar]![j] == k ? Colors.white : Renk.soluk,
                          side: BorderSide(color: _sahip[x.anahtar]![j] == k ? Renk.marka : Renk.cizgi),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                        ),
                        child: Text(_adlar[k].text.trim().isEmpty ? '${k + 1}' : _adlar[k].text.trim().characters.take(6).toString(),
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      ),
                    ),
                ]),
              ]),
            ),
        if (!_hazir) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Her kişiye en az bir ürün atayın.', style: TextStyle(fontSize: 12.5, color: Renk.uyari))),
      ]);
    } else {
      final p = _paylar;
      govde.add(Text(
          'Tek sipariş, $_kisi ödeme${_mod == 'tutar' ? ' — tutarı yazın, son ödeme kalanı alır' : ''}. İndirim ve sadakat tüm siparişe uygulanır.',
          style: TextStyle(fontSize: 12.5, color: Renk.soluk)));
      for (var i = 0; i < _kisi; i++) {
        govde.add(Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: Renk.cizgi)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(_ad(i) + (_mod == 'tutar' && i == _kisi - 1 ? ' · kalan' : ''), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Renk.yazi))),
              if (_mod == 'tutar' && i < _kisi - 1)
                SizedBox(width: 130, child: _girdi(_tutar[i], 'Tutar ₺', tur: const TextInputType.numberWithOptions(decimal: true)))
              else
                Text(para(p[i]), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p[i] > 0 ? Renk.yazi : Renk.uyari)),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final y in widget.yontemler)
                ChoiceChip(
                  label: Text(y.k == 'cash' ? 'Nakit' : (y.k == 'credit_card' ? 'Kart' : y.ad)),
                  selected: _yontem[i] == y.k,
                  onSelected: (_) => setState(() => _yontem[i] = y.k),
                ),
            ]),
            if (_yontem[i] == 'cash') ...[
              const SizedBox(height: 8),
              _girdi(_alinan[i], 'Alınan (boş = tam)', tur: const TextInputType.numberWithOptions(decimal: true)),
            ],
          ]),
        ));
      }
      if (!_hazir) govde.add(Padding(padding: const EdgeInsets.only(top: 8), child: Text('Yazılan tutarlar toplamı aşıyor ya da birinin payı 0 — tutarları düzeltin.', style: TextStyle(fontSize: 12.5, color: Renk.uyari))));
    }
    return _kabuk(context,
        baslik: 'Hesabı böl',
        alt: '${widget.sepet} · ${para(widget.toplam)}',
        govde: govde,
        alt2: _dugme(_mod == 'urun' ? '$_kisi ayrı hesap aç' : '$_kisi ödemeyi al ve gönder', _hazir ? _bitir : null));
  }
}
