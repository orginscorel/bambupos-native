import 'dart:async';

import 'package:flutter/material.dart';

import '../app/tema.dart';
import '../core/api.dart';
import 'cerceve.dart';
import 'kasa_kapanisi.dart' show syDugme;
import 'mali_bekleme.dart';
import 'ortak.dart';

/// MUHASEBELEŞTİRME v2 (2026-12-09 işletme kararı) — web Panel/Payments/Muhasebelestirme.vue ile birebir.
/// Tümü › Muhasebeleştirme (Raporlar'ın üstünde). YALNIZ AÇIK İŞ GÜNÜ (dönem seçimi yok).
///   • Üst şerit: başlık + açık iş günü + mali cihaz durumu.
///   • Özet: fişi kesilmemiş, bekleyen tutar, sonradan fişlenen, bugün cihazda kesilen fiş.
///   • Fişi kesilmemiş NAKİT satışlar (kartlı listelenmez): "Mali fiş bas" / "Elle kestim".
///   • Bugün muhasebeleştirilenler (otomatik / elle) + "nasıl çalışır".
class MuhasebeEkrani extends StatefulWidget {
  const MuhasebeEkrani({super.key});

  @override
  State<MuhasebeEkrani> createState() => _MuhasebeEkraniState();
}

String _tl(num m) {
  final s = (m / 100).toStringAsFixed(2).split('.');
  return '₺${s[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')},${s[1]}';
}

String _saat(String? s) {
  final d = DateTime.tryParse(s ?? '')?.toLocal();
  if (d == null) return '—';
  String iki(int v) => v.toString().padLeft(2, '0');
  return '${iki(d.hour)}:${iki(d.minute)}';
}

const _aylar = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
const _gunler = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];

String _gun(String? s) {
  final d = DateTime.tryParse(s ?? '')?.toLocal() ?? DateTime.now();
  return '${d.day} ${_aylar[d.month - 1]} ${_gunler[d.weekday - 1]}';
}

class _MuhasebeEkraniState extends State<MuhasebeEkrani> {
  Map<String, dynamic>? _veri;
  Map<String, dynamic> _durum = const {};
  String? _yukHata;
  bool _yukleniyor = false;
  bool _mesgul = false;
  final Map<int, String> _hata = {};
  final TextEditingController _no = TextEditingController();
  int? _elleAcik;
  Timer? _saatci;

  @override
  void initState() {
    super.initState();
    _yukle();
    _saatci = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!_mesgul) _yukle(sessiz: true);
    });
  }

  @override
  void dispose() {
    _saatci?.cancel();
    _no.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _liste(Object? x) => [for (final e in (x is List ? x : const [])) if (e is Map) e.cast<String, dynamic>()];
  List<Map<String, dynamic>> get _bekleyen => _liste(_veri?['adisyonlar']);
  List<Map<String, dynamic>> get _kesilen => _liste(_veri?['kesilenler']);
  Map<String, dynamic> get _ozet => (_veri?['ozet'] is Map) ? (_veri!['ozet'] as Map).cast<String, dynamic>() : const {};
  int _sayi(Object? v) => (v as num?)?.toInt() ?? 0;
  int _id(Map a) => (a['order_id'] as num).toInt();
  bool get _cihazBagli => _durum['hazir'] == true;
  Map<String, dynamic> get _bugun => (_durum['bugun'] is Map) ? (_durum['bugun'] as Map).cast<String, dynamic>() : const {};

  Future<void> _yukle({bool sessiz = false}) async {
    if (!sessiz && mounted) setState(() => _yukleniyor = true);
    final api = context.api;
    try {
      final r = await api.get('/api/v1/fiscal/fissiz');
      Map<String, dynamic>? d;
      try {
        final x = await api.get('/api/v1/fiscal/durum');
        if (x is Map) d = x.cast<String, dynamic>();
      } catch (_) {/* durum okunamadı: liste yine gösterilir */}
      if (mounted && r is Map) {
        setState(() {
          _veri = r.cast<String, dynamic>();
          if (d != null) _durum = d;
          _yukHata = null;
        });
      }
    } on ApiHata catch (e) {
      if (mounted) setState(() => _yukHata = e.mesaj);
    } catch (_) {
      if (mounted) setState(() => _yukHata = 'Liste yüklenemedi');
    } finally {
      if (mounted) setState(() => _yukleniyor = false);
    }
  }

  /// Tek adisyon: iş açılır, büyük bekleme penceresi gösterilir. true = başarılı.
  Future<bool> _bas(Map<String, dynamic> a) async {
    final id = _id(a);
    setState(() => _hata.remove(id));
    int isId;
    try {
      final r = await context.api.post('/api/v1/fiscal/fissiz/$id/bas', const {});
      isId = ((r as Map)['is_id'] as num).toInt();
    } on ApiHata catch (e) {
      if (mounted) setState(() => _hata[id] = e.mesaj);
      return false;
    }
    if (!mounted) return false;
    final r = await maliBeklemeAc(context,
        odemeIdleri: const [],
        isId: isId,
        tutarMinor: _sayi(a['tutar_minor']),
        yontem: 'Muhasebeleştirme',
        altBaslik: '${a['baslik']}',
        aciklama: 'Adisyonun mali fişi cihazda basılıyor. Ödeme alınmaz; yalnız fiş kesilir.');
    if (!mounted) return false;
    if (r.sonuc == MaliSonuc.basarili) return true;
    if (r.sonuc == MaliSonuc.red) setState(() => _hata[id] = r.mesaj ?? 'Basılamadı');
    return false;
  }

  Future<void> _calis(Future<void> Function() is_) async {
    setState(() => _mesgul = true);
    try {
      await is_();
      await _yukle(sessiz: true);
    } finally {
      if (mounted) setState(() => _mesgul = false);
    }
  }

  Future<void> _tumunuBas() => _calis(() async {
        for (final a in _bekleyen.where((x) => x['basilabilir'] == true).toList()) {
          if (!await _bas(a)) break; // hata/gecikmede dur — kasiyer görsün
        }
      });

  Future<void> _elleKaydet(Map<String, dynamic> a) async {
    final id = _id(a);
    final no = _no.text.trim();
    if (no.isEmpty) return setState(() => _hata[id] = 'Fiş numarasını yazın (ör. Z3-F15).');
    await _calis(() async {
      try {
        await context.api.post('/api/v1/fiscal/fissiz/$id/elle', {'fis_no': no});
        _elleAcik = null;
        _hata.remove(id);
      } on ApiHata catch (e) {
        _hata[id] = e.mesaj;
      }
    });
  }

  /* ───────── parçalar ───────── */

  BoxDecoration get _kartSus => BoxDecoration(color: Renk.yuzey, borderRadius: BorderRadius.circular(14), border: Border.all(color: Kabuk.line));

  Widget _ust(bool dar, int otomatik) {
    final kimlik = Row(children: [
      Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(color: Renk.markaAcik, borderRadius: BorderRadius.circular(12)),
        child: Icon(Icons.receipt_long_rounded, size: 24, color: Renk.marka),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Muhasebeleştirme', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -.3)),
          const SizedBox(height: 3),
          Text.rich(
            TextSpan(children: [
              WidgetSpan(alignment: PlaceholderAlignment.middle, child: Icon(Icons.calendar_today_outlined, size: 13, color: Kabuk.soft)),
              TextSpan(
                  text: ' Açık iş günü · ${_gun(_veri?['is_gunu_basi']?.toString())}'
                      '${_veri?['is_gunu_basi'] != null ? ' · ${_saat(_veri!['is_gunu_basi'].toString())}\'den beri' : ''}'),
            ]),
            style: TextStyle(fontSize: 12.5, color: Kabuk.soft, height: 1.4),
          ),
        ]),
      ),
    ]);
    final cihaz = _durum['aktif'] == true
        ? Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: _cihazBagli ? Renk.basariZemin : Renk.hataZemin, borderRadius: BorderRadius.circular(99)),
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: _cihazBagli ? Renk.basari : Renk.hata, shape: BoxShape.circle)),
              const SizedBox(width: 7),
              Text(_cihazBagli ? 'Mali cihaz bağlı' : 'Mali cihaz bağlı değil',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _cihazBagli ? Renk.basari : Renk.hata)),
            ]),
          )
        : null;
    final yenile = syDugme('Yenile', _yukleniyor || _mesgul ? null : () => _yukle(), ikon: dar ? null : Icons.refresh_rounded, yukseklik: 36);
    final tumu = syDugme(_mesgul ? 'Basılıyor…' : 'Tümünü bas${otomatik > 0 ? ' ($otomatik)' : ''}',
        _mesgul || otomatik == 0 || !_cihazBagli ? null : _tumunuBas,
        birincil: true, ikon: dar ? null : Icons.print_outlined, yukseklik: 36);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: _kartSus,
      child: dar
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              kimlik,
              const SizedBox(height: 12),
              if (cihaz != null) ...[cihaz, const SizedBox(height: 8)],
              Row(children: [yenile, const SizedBox(width: 8), Expanded(child: tumu)]),
            ])
          : Row(children: [
              Expanded(child: kimlik),
              if (cihaz != null) ...[cihaz, const SizedBox(width: 8)],
              yenile,
              const SizedBox(width: 8),
              tumu,
            ]),
    );
  }

  Widget _kpi(double g, bool dar) {
    final bAdet = _sayi(_ozet['bekleyen_adet']);
    final bTutar = _sayi(_ozet['bekleyen_tutar_minor']);
    final ogeler = <(IconData, String, String, String, String, Color, Color, bool)>[
      (Icons.warning_amber_rounded, 'Fişi kesilmemiş', '$bAdet', 'adisyon', 'Nakit ödenmiş, mali fişi yok',
          bAdet > 0 ? Renk.uyari : Kabuk.soft, bAdet > 0 ? Renk.uyariZemin : Renk.ic, bAdet > 0),
      (Icons.payments_outlined, 'Bekleyen tutar', _tl(bTutar), '', 'Fişlenmesi gereken nakit',
          bTutar > 0 ? Renk.uyari : Kabuk.soft, bTutar > 0 ? Renk.uyariZemin : Renk.ic, bTutar > 0),
      (Icons.check_circle_outline_rounded, 'Sonradan fişlenen', '${_sayi(_ozet['kesilen_adet'])}', 'adisyon',
          '${_tl(_sayi(_ozet['kesilen_tutar_minor']))} · otomatik + elle', Renk.basari, Renk.basariZemin, false),
      (Icons.print_outlined, 'Bugün cihazda kesilen', '${_sayi(_bugun['fis'])}', 'fiş', '${_tl(_sayi(_bugun['tutar_minor']))} mali fiş toplamı',
          Renk.marka, Renk.markaAcik, false),
    ];
    Widget kutu((IconData, String, String, String, String, Color, Color, bool) o) => Container(
          padding: EdgeInsets.all(dar ? 12 : 14),
          decoration: BoxDecoration(
            color: Renk.yuzey,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: o.$8 ? Renk.uyariKenar : Kabuk.line),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!dar) ...[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: o.$7, borderRadius: BorderRadius.circular(11)),
                child: Icon(o.$1, size: 20, color: o.$6),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Kabuk.soft)),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(TextSpan(children: [
                    TextSpan(
                        text: o.$3,
                        style: TextStyle(
                            fontSize: dar ? 19 : 22, fontWeight: FontWeight.w800, color: o.$8 ? Renk.uyari : Renk.yazi, letterSpacing: -.3)),
                    if (o.$4.isNotEmpty) TextSpan(text: ' ${o.$4}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Kabuk.soft)),
                  ])),
                ),
                Text(o.$5, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: Kabuk.soft)),
              ]),
            ),
          ]),
        );
    final sutun = g >= 1000 ? 4 : 2;
    final satirlar = <Widget>[];
    for (var i = 0; i < ogeler.length; i += sutun) {
      if (i > 0) satirlar.add(const SizedBox(height: 10));
      satirlar.add(IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var j = i; j < i + sutun && j < ogeler.length; j++) ...[
            if (j > i) const SizedBox(width: 10),
            Expanded(child: kutu(ogeler[j])),
          ],
        ]),
      ));
    }
    return Column(children: satirlar);
  }

  Widget _kart({required String baslik, required String alt, required String rakam, required Widget govde}) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: _kartSus,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Kabuk.line))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(baslik, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(alt, style: TextStyle(fontSize: 12, color: Kabuk.soft)),
                ]),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(color: Renk.ic, borderRadius: BorderRadius.circular(99)),
                child: Text(rakam, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Kabuk.soft)),
              ),
            ]),
          ),
          govde,
        ]),
      );

  Widget _bos(IconData ikon, String? baslik, String metin, {bool yesil = true}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 16),
        child: Column(children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(color: yesil ? Renk.basariZemin : Renk.ic, shape: BoxShape.circle),
            child: Icon(ikon, size: 32, color: yesil ? Renk.basari : Kabuk.soft),
          ),
          const SizedBox(height: 10),
          if (baslik != null) Text(baslik, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(metin, textAlign: TextAlign.center, style: TextStyle(color: Kabuk.soft)),
        ]),
      );

  Widget _avatar(IconData ikon, Color renk, Color zemin) => Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(10)),
        child: Icon(ikon, size: 18, color: renk),
      );

  Widget _bekleyenSatir(Map<String, dynamic> a, bool dar) {
    final id = _id(a);
    final basilir = a['basilabilir'] == true;
    final basDugme = syDugme('Mali fiş bas', _mesgul || !_cihazBagli ? null : () => _calis(() async => _bas(a)),
        birincil: true, ikon: dar ? null : Icons.print_outlined, yukseklik: 36);
    final elleDugme = syDugme(_elleAcik == id ? 'Vazgeç' : 'Elle kestim', _mesgul ? null : () => setState(() {
          _elleAcik = _elleAcik == id ? null : id;
          _no.clear();
        }), yukseklik: 36);
    final bilgi = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${a['baslik']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
      const SizedBox(height: 2),
      Row(children: [
        Icon(Icons.schedule_rounded, size: 12, color: Kabuk.soft),
        const SizedBox(width: 4),
        Text('${_saat(a['kapanis']?.toString())} · Nakit', style: TextStyle(fontSize: 12, color: Kabuk.soft)),
      ]),
      if (!basilir && a['neden'] != null) Text('${a['neden']}', style: TextStyle(fontSize: 11.5, color: Renk.uyari, height: 1.4)),
      if (_hata[id] != null) Text(_hata[id]!, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Renk.hata, height: 1.4)),
    ]);
    final tutar = Text(_tl(_sayi(a['tutar_minor'])), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()]));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          _avatar(Icons.payments_outlined, Renk.basari, Renk.basariZemin),
          const SizedBox(width: 12),
          Expanded(child: bilgi),
          const SizedBox(width: 10),
          tutar,
          if (!dar) ...[
            const SizedBox(width: 12),
            if (basilir) ...[basDugme, const SizedBox(width: 6)],
            elleDugme,
          ],
        ]),
        if (dar) ...[
          const SizedBox(height: 10),
          Row(children: [
            if (basilir) ...[Expanded(child: basDugme), const SizedBox(width: 6)],
            Expanded(child: elleDugme),
          ]),
        ],
        if (_elleAcik == id)
          Container(
            margin: EdgeInsets.only(top: 10, left: dar ? 0 : 50),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Renk.uyariZemin, borderRadius: BorderRadius.circular(10), border: Border.all(color: Renk.uyariKenar)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Cihazdan ${_tl(_sayi(a['tutar_minor']))} tutarında fişi kesin, numarasını yazıp kaydedin.',
                  style: TextStyle(fontSize: 12.5, color: Renk.yazi, height: 1.45)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _no,
                    autofocus: true,
                    maxLength: 30,
                    onSubmitted: (_) => _elleKaydet(a),
                    decoration: const InputDecoration(hintText: 'Fiş no (ör. Z3-F15)', counterText: '', isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                syDugme('Kaydet', _mesgul ? null : () => _elleKaydet(a), birincil: true, yukseklik: 36),
              ]),
            ]),
          ),
      ]),
    );
  }

  Widget _kesilenSatir(Map<String, dynamic> k) {
    final elle = k['yol'] == 'elle';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(children: [
        elle ? _avatar(Icons.edit_outlined, Renk.marka, Renk.markaAcik) : _avatar(Icons.check_rounded, Renk.basari, Renk.basariZemin),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${k['baslik']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('${_saat(k['zaman']?.toString())} · Fiş ${k['fis'] ?? '—'}', style: TextStyle(fontSize: 12, color: Kabuk.soft)),
          ]),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
          decoration: BoxDecoration(color: elle ? Renk.markaAcik : Renk.basariZemin, borderRadius: BorderRadius.circular(99)),
          child: Text(elle ? 'Elle' : 'Otomatik', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: elle ? Renk.marka : Renk.basari)),
        ),
        const SizedBox(width: 12),
        Text(_tl(_sayi(k['tutar_minor'])), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
      ]),
    );
  }

  Widget _satirlar(List<Widget> l) => Column(children: [
        for (var i = 0; i < l.length; i++) ...[if (i > 0) Divider(height: 1, color: Kabuk.line), l[i]],
      ]);

  Widget _bilgi(bool dar) {
    Widget adim(int n, List<InlineSpan> metin) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Renk.markaAcik, shape: BoxShape.circle),
            child: Text('$n', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Renk.marka)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text.rich(TextSpan(children: metin), style: TextStyle(fontSize: 12.5, color: Kabuk.soft, height: 1.5))),
        ]);
    const k = TextStyle(fontWeight: FontWeight.w700);
    final adimlar = [
      adim(1, const [
        TextSpan(text: 'Yalnız nakit', style: k),
        TextSpan(text: ' ödenmiş, fişi kesilmemiş adisyonlar listelenir. Kartlı satışların slibi POS cihazında kesildiği için burada görünmez.'),
      ]),
      adim(2, const [
        TextSpan(text: 'Mali fiş bas', style: k),
        TextSpan(text: ' fişi cihazdan çıkarır; müşteriden yeniden ödeme '),
        TextSpan(text: 'alınmaz', style: k),
        TextSpan(text: '. Mali cihaz bağlı olmalıdır.'),
      ]),
      adim(3, const [
        TextSpan(text: 'Servis/yuvarlama farkı olanlar cihazdan elle kesilir; fiş numarası '),
        TextSpan(text: 'Elle kestim', style: k),
        TextSpan(text: ' ile kaydedilir.'),
      ]),
    ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: Kabuk.line)),
      child: dar
          ? Column(children: [for (var i = 0; i < adimlar.length; i++) ...[if (i > 0) const SizedBox(height: 10), adimlar[i]]])
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var i = 0; i < adimlar.length; i++) ...[if (i > 0) const SizedBox(width: 16), Expanded(child: adimlar[i])],
            ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = MediaQuery.sizeOf(context).width;
    final dar = g < 640;
    final bekleyen = _bekleyen;
    final kesilen = _kesilen;
    final otomatik = bekleyen.where((a) => a['basilabilir'] == true).length;

    final bekleyenKart = _kart(
      baslik: 'Fişi kesilmemiş nakit satışlar',
      alt: 'Kapanmış, nakit ödenmiş ama mali fişi çıkmamış adisyonlar',
      rakam: '${bekleyen.length} · ${_tl(_sayi(_ozet['bekleyen_tutar_minor']))}',
      govde: _veri == null && _yukleniyor
          ? const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          : bekleyen.isEmpty
              ? _bos(Icons.check_circle_outline_rounded, 'Her şey fişlendi', 'Bugün mali fişi eksik nakit satış yok.')
              : _satirlar([for (final a in bekleyen) _bekleyenSatir(a, dar)]),
    );
    final kesilenKart = _kart(
      baslik: 'Bugün muhasebeleştirilenler',
      alt: 'Sonradan mali fişi kesilen adisyonlar',
      rakam: '${kesilen.length} · ${_tl(_sayi(_ozet['kesilen_tutar_minor']))}',
      govde: kesilen.isEmpty
          ? _bos(Icons.receipt_long_outlined, null, 'Bugün sonradan fişlenen adisyon yok.', yesil: false)
          : _satirlar([for (final k in kesilen) _kesilenSatir(k)]),
    );

    return ColoredBox(
      color: Kabuk.sunken,
      child: RefreshIndicator(
        onRefresh: () => _yukle(sessiz: true),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: g >= 1024 ? const EdgeInsets.fromLTRB(22, 18, 22, 28) : const EdgeInsets.fromLTRB(14, 12, 14, 22),
          child: DefaultTextStyle.merge(
            style: TextStyle(fontSize: 13.5, color: Kabuk.ink),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _ust(dar, otomatik),
              const SizedBox(height: 14),
              _kpi(g, dar),
              if (_yukHata != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Renk.hataZemin, borderRadius: BorderRadius.circular(10)),
                  child: Text(_yukHata!, style: TextStyle(color: Renk.hata, fontWeight: FontWeight.w600)),
                ),
              ],
              const SizedBox(height: 14),
              if (g >= 1200)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 3, child: bekleyenKart),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: kesilenKart),
                ])
              else ...[
                bekleyenKart,
                const SizedBox(height: 14),
                kesilenKart,
              ],
              const SizedBox(height: 14),
              _bilgi(dar),
            ]),
          ),
        ),
      ),
    );
  }
}
